import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';

import 'comic_decode_pool.dart';
import 'comic_region.dart';
import 'comic_trim.dart';
import '../reader/eink_image_provider.dart';

/// Bucket physical pixels so tiny desktop resizes reuse the same decoder key.
({int width, int height}) comicDecodeSize(
  Size box,
  double dpr, {
  required bool paged,
  required bool zoomed,
  required int quality,
}) {
  final scale = quality / 100;
  int bucket(double pixels, int ceiling) =>
      pixels.isFinite ? ((pixels / 64).ceil() * 64).clamp(1, ceiling) : ceiling;
  final w = (2048 * scale).round(), h = (8192 * scale).round();
  final reserve = paged ? 1.5 : 1.0;
  return (
    width: zoomed ? w : bucket(box.width * dpr * reserve * scale, w),
    height: zoomed || !paged
        ? h
        : bucket(box.height * dpr * reserve * scale, h),
  );
}

class ComicZoomDetail extends InheritedWidget {
  const ComicZoomDetail({
    required this.high,
    this.transform,
    required super.child,
    super.key,
  });
  final bool high;
  final (double, Offset)? transform;
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ComicZoomDetail>()?.high ??
      false;
  @override
  bool updateShouldNotify(ComicZoomDetail oldWidget) =>
      high != oldWidget.high || (high && transform != oldWidget.transform);
}

/// The old frame belongs to this tile only. Never carry it to a different
/// page, or into/out of e-ink. A failed detail upgrade keeps readable text.
class ComicFrame extends StatefulWidget {
  const ComicFrame({
    super.key,
    required this.pool,
    required this.provider,
    required this.chapter,
    required this.placeholder,
    required this.error,
    this.regionPath,
    this.onlineRegion = false,
    this.regionFailed,
    this.ready,
    this.failed,
  });
  final ComicDecodePool pool;
  final ImageProvider<Object> provider;
  final int chapter;
  final String? regionPath;
  final bool onlineRegion;
  final VoidCallback? regionFailed;
  final Widget placeholder;
  final WidgetBuilder error;
  final void Function(int, int)? ready;
  final ValueChanged<Object>? failed;
  @override
  State<ComicFrame> createState() => _ComicFrameState();
}

class _ComicFrameState extends State<ComicFrame> {
  ImageInfo? _frame;
  ComicDecodePool? _owner;
  VoidCallback? _cancel;
  bool _error = false;
  Timer? _debounce;
  int _attempt = 0;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_cancel == null && !(_debounce?.isActive ?? false)) _load();
  }

  @override
  void didUpdateWidget(ComicFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.provider;
    final current = widget.provider;
    final same = old is EinkImageProvider && current is EinkImageProvider
        ? old.inner == current.inner
        : old == current;
    if (!same || oldWidget.pool != widget.pool) {
      _debounce?.cancel();
      if (_frame == null) {
        _load();
      } else {
        _debounce = Timer(const Duration(milliseconds: 100), _load);
      }
    }
  }

  void _release(ImageInfo? old) {
    if (old != null) {
      final owner = _owner!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        owner.releaseFrame(old);
      });
    }
  }

  void _load() {
    _debounce?.cancel();
    if (Scrollable.recommendDeferredLoadingForContext(context)) {
      _debounce = Timer(const Duration(milliseconds: 60), _load);
      return;
    }
    _cancel?.call();
    final attempt = ++_attempt;
    _error = false;
    var reported = false;
    _cancel = widget.pool.request(
      widget.provider,
      createLocalImageConfiguration(context, size: Size.infinite),
      widget.chapter,
      ImageStreamListener(
        (info, _) {
          if (!mounted || attempt != _attempt) {
            info.dispose();
            return;
          }
          _release(_frame);
          _owner = widget.pool..retainFrame(info);
          setState(() {
            _frame = info;
            _error = false;
          });
          if (!reported) {
            reported = true;
            final w = info.image.width, h = info.image.height;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && attempt == _attempt) widget.ready?.call(w, h);
            });
          }
        },
        onError: (e, s) {
          if (!mounted || attempt != _attempt || _frame != null) return;
          setState(() => _error = true);
          widget.failed?.call(e);
        },
      ),
    );
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _cancel?.call();
    if (_frame != null) _owner!.releaseFrame(_frame!);
    _frame = null;
    _owner = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final frame = _frame;
    if (frame == null) {
      return _error ? widget.error(context) : widget.placeholder;
    }
    final image = frame.image;
    if (image.height > image.width * 5 || image.width > image.height * 5) {
      final base = CustomPaint(
        painter: ComicRegionPainter(image),
        size: Size.infinite,
      );
      if (widget.regionPath == null) return base;
      return _DetailLayer(
        frame: widget,
        image: Size(image.width.toDouble(), image.height.toDouble()),
        base: base,
      );
    }
    if (ComicTrimScope.of(context) && widget.provider is! ComicRegionProvider) {
      return ComicTrimmedImage(image: image);
    }
    return RawImage(
      image: image,
      fit: BoxFit.contain,
      width: double.infinity,
      height: double.infinity,
    );
  }
}

/// Paint only intersecting source rows/columns. The codec still decodes one
/// bounded bitmap. Never allocate a surface as tall as the laid-out strip.
class ComicRegionPainter extends CustomPainter {
  ComicRegionPainter(this.image);
  final ui.Image image;
  @override
  void paint(Canvas canvas, Size size) {
    final w = image.width.toDouble(), h = image.height.toDouble();
    final scale = math.min(size.width / w, size.height / h);
    if (scale <= 0 || !scale.isFinite) return;
    final target = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: w * scale,
      height: h * scale,
    );
    final visible = target.intersect(canvas.getLocalClipBounds());
    if (visible.isEmpty) return;
    final src = visible.shift(-target.topLeft);
    canvas.drawImageRect(
      image,
      Rect.fromLTRB(
        src.left / scale,
        src.top / scale,
        src.right / scale,
        src.bottom / scale,
      ),
      visible,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(ComicRegionPainter oldDelegate) =>
      image != oldDelegate.image;
}

class _DetailLayer extends StatefulWidget {
  const _DetailLayer({
    required this.frame,
    required this.image,
    required this.base,
  });
  final ComicFrame frame;
  final Size image;
  final Widget base;
  @override
  State<_DetailLayer> createState() => _DetailLayerState();
}

class _DetailLayerState extends State<_DetailLayer> {
  Timer? _settle;
  ({Rect source, Rect target})? _region;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ComicZoomDetail.of(context);
    MediaQuery.sizeOf(context);
    _schedule();
  }

  @override
  void didUpdateWidget(_DetailLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image != widget.image ||
        oldWidget.frame.regionPath != widget.frame.regionPath ||
        oldWidget.frame.onlineRegion != widget.frame.onlineRegion) {
      _region = null;
      _schedule();
    }
  }

  void _schedule() {
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 140), () {
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox;
      if (!box.attached || !box.hasSize) return;
      final screen = MediaQuery.sizeOf(context);
      final visible = Rect.fromPoints(
        box.globalToLocal(Offset.zero),
        box.globalToLocal(screen.bottomRight(Offset.zero)),
      );
      final next = comicRegion(box.size, widget.image, visible);
      if (next != _region) setState(() => _region = next);
    });
  }

  @override
  void dispose() {
    _settle?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final frame = widget.frame;
    final region = _region;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.base,
        if (region != null)
          Positioned.fromRect(
            rect: region.target,
            child: IgnorePointer(
              child: ComicFrame(
                key: ValueKey((
                  frame.regionPath,
                  frame.onlineRegion,
                  region.source,
                )),
                pool: frame.pool,
                chapter: frame.chapter,
                provider: ComicRegionProvider(
                  frame.regionPath!,
                  region.source,
                  online: frame.onlineRegion ? frame.pool.regionBytes : null,
                ),
                placeholder: const SizedBox.shrink(),
                error: (_) => const SizedBox.shrink(),
                failed: (_) => frame.regionFailed?.call(),
              ),
            ),
          ),
      ],
    );
  }
}
