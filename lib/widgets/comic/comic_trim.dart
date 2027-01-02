import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// Keep the logical page and the original viewer untouched.
class ComicTrimScope extends InheritedWidget {
  const ComicTrimScope({
    required this.enabled,
    required this.onScale,
    required super.child,
    super.key,
  });
  final bool enabled;
  final ValueChanged<double> onScale;
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ComicTrimScope>()?.enabled ??
      false;
  @override
  bool updateShouldNotify(ComicTrimScope oldWidget) =>
      enabled != oldWidget.enabled;
}

/// Only trim contiguous, opaque, near-white margins on both sides of an
/// axis. A single dark sample stops the scan. Preserve two samples as bleed.
Rect comicTrimBounds(Uint8List rgba, int w, int h) {
  const whole = Rect.fromLTWH(0, 0, 1, 1);
  if (w < 32 || h < 32 || rgba.length != w * h * 4) return whole;
  int left = w, right = 0, top = h, bottom = 0;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = (y * w + x) * 4;
      if (rgba[i + 3] < 250) return whole;
      if (rgba[i] >= 245 && rgba[i + 1] >= 245 && rgba[i + 2] >= 245) continue;
      left = math.min(left, x);
      right = math.max(right, x + 1);
      top = math.min(top, y);
      bottom = math.max(bottom, y + 1);
    }
  }
  if (right - left < w * .55 || bottom - top < h * .55) return whole;
  (double, double) range(int start, int end, int length) {
    final border = math.min(start, length - end);
    if (border < 4 || border < length * .025) return (0, 1);
    return (
      math.min((start - 2) / length, .12),
      math.max((end + 2) / length, .88),
    );
  }

  final x = range(left, right, w), y = range(top, bottom, h);
  return Rect.fromLTRB(x.$1, y.$1, x.$2, y.$2);
}

Future<Rect> _measure(ui.Image image) async {
  final scale = math.min(1.0, 192 / math.max(image.width, image.height));
  final w = (image.width * scale).ceil(), h = (image.height * scale).ceil();
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    image,
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    Paint()..filterQuality = FilterQuality.medium,
  );
  final picture = recorder.endRecording();
  try {
    final sample = await picture.toImage(w, h);
    try {
      final bytes = await sample.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (bytes != null) {
        return comicTrimBounds(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
          w,
          h,
        );
      }
    } finally {
      sample.dispose();
    }
  } finally {
    picture.dispose();
  }
  return const Rect.fromLTWH(0, 0, 1, 1);
}

class ComicTrimmedImage extends StatefulWidget {
  const ComicTrimmedImage({super.key, required this.image});
  final ui.Image image;
  @override
  State<ComicTrimmedImage> createState() => _ComicTrimmedImageState();
}

class _ComicTrimmedImageState extends State<ComicTrimmedImage> {
  Rect? crop;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(ComicTrimmedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image != widget.image) _schedule();
  }

  void _schedule() {
    timer?.cancel();
    crop = null;
    final image = widget.image;
    timer = Timer(const Duration(milliseconds: 160), () async {
      try {
        final result = await _measure(image);
        if (!mounted || widget.image != image) return;
        context.getInheritedWidgetOfExactType<ComicTrimScope>()?.onScale(
          result.height / result.width,
        );
        if (result != const Rect.fromLTWH(0, 0, 1, 1)) {
          setState(() => crop = result);
        }
      } catch (_) {
        // A renderer without pixel readback keeps the original frame.
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => crop == null
      ? RawImage(
          image: widget.image,
          fit: BoxFit.contain,
          width: double.infinity,
          height: double.infinity,
        )
      : CustomPaint(
          painter: _TrimPainter(widget.image, crop!),
          size: Size.infinite,
        );
}

class _TrimPainter extends CustomPainter {
  _TrimPainter(this.image, this.crop);
  final ui.Image image;
  final Rect crop;
  @override
  void paint(Canvas canvas, Size size) {
    final src = Rect.fromLTRB(
      crop.left * image.width,
      crop.top * image.height,
      crop.right * image.width,
      crop.bottom * image.height,
    );
    final fit = applyBoxFit(BoxFit.contain, src.size, size);
    canvas.drawImageRect(
      image,
      src,
      Alignment.center.inscribe(fit.destination, Offset.zero & size),
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(_TrimPainter oldDelegate) =>
      oldDelegate.image != image || oldDelegate.crop != crop;
}
