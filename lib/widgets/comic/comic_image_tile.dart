import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_lucide/flutter_lucide.dart';

import '../../models/chapter_media.dart';
import '../../services/app_theme.dart';
import '../../services/chapter_illustration_download.dart';
import '../../services/chapter_offline_images.dart';
import '../home/home_design.dart';
import '../reader/heif_illustration_provider.dart';
import '../reader/eink_image_provider.dart';
import 'comic_decode_pool.dart';
import 'comic_frame.dart';

/// Default provider for one comic page: memory-only.
///
/// Comic URLs carry the per-launch loopback capability in their path, so
/// they must never go through a disk-persisted image cache: a cached entry
/// would keep the capability alive past the launch that issued it.
/// [NetworkImage] only feeds Flutter's in-memory [ImageCache], and
/// [ResizeImage] with [ResizeImagePolicy.fit] keeps the old 2048×8192
/// decode bound as an aspect-preserving max box (the old
/// `CachedNetworkImageProvider` maxWidth/maxHeight semantics; the
/// `exact` default would stretch to 2048×8192).
@visibleForTesting
ImageProvider<Object> defaultComicImageProvider(
  ComicImage image, {
  bool? useHeifBridge,
  int quality = 100,
}) => _comicProvider(
  image,
  (2048 * quality / 100).round(),
  (8192 * quality / 100).round(),
  useHeifBridge,
);

ImageProvider<Object> comicPreviewProvider(
  ComicImage image, {
  bool? useHeifBridge,
}) => _comicProvider(image, 240, 320, useHeifBridge);

@visibleForTesting
String comicRequestKey(ComicImage image) {
  final keys = image.headers.keys.toList()..sort();
  final key = jsonEncode([
    image.url,
    for (final k in keys) [k, image.headers[k]],
  ]);
  return 'comic:${sha256.convert(utf8.encode(key))}';
}

Future<Uint8List> _fetchComicPage(ComicImage image) async {
  final client = http.Client();
  try {
    return await downloadChapterIllustration(
      client,
      image.url,
      headers: image.headers,
    );
  } on IllustrationHttpFailure catch (error) {
    throw NetworkImageLoadException(
      statusCode: error.statusCode,
      uri: Uri(scheme: 'comic', path: 'page'),
    );
  } finally {
    client.close();
  }
}

ImageProvider<Object> _comicProvider(
  ComicImage image,
  int width,
  int height,
  bool? useHeifBridge, {
  ComicDecodePool? onlinePool,
  int chapter = 0,
  String? onlineKey,
}) {
  final path = image.localPath;
  final bridge = useHeifBridge ?? Platform.isWindows;
  if (bridge || onlinePool != null) {
    // Offline pages and loopback URLs can be extensionless. Sniff the bytes
    // just as download verification does. Never use the poster disk cache,
    // nor expose a capability in the provider's debug label.
    final key = onlineKey ?? comicRequestKey(image);
    return HeifIllustrationProvider(
      key,
      allowHeifBridge: bridge,
      maxWidth: width,
      maxHeight: height,
      loader: (_) async {
        if (path != null) {
          final file = File(path);
          if (await file.length() > ChapterOfflineImages.maxImageBytes) {
            throw const FormatException('插图超过大小上限');
          }
          return file.readAsBytes();
        }
        if (onlinePool == null) return _fetchComicPage(image);
        return onlinePool.regionBytes.load(
          key,
          chapter,
          () => _fetchComicPage(image),
        );
      },
    );
  }
  return ResizeImage(
    path == null
        ? NetworkImage(
            image.url,
            headers: image.headers.isEmpty ? null : image.headers,
          )
        : FileImage(File(path)),
    width: width,
    height: height,
    policy: ResizeImagePolicy.fit,
  );
}

/// One comic page with loading / error placeholders in the home palette.
///
/// 墨水屏下图片会在 [ImageProvider] 外面再包一层 [EinkImageProvider]（灰度
/// + 抖动），与阅读器插图同一套处理；占位与 chrome 走 [HomePalette]，墨水屏
/// 自动退化成纯黑白。
class ComicImageTile extends StatefulWidget {
  final ComicImage image;
  final int pageNumber;
  final ImageProvider<Object> Function(ComicImage image)? providerFactory;
  final void Function(int width, int height)? onReady;
  final VoidCallback? onFailure;
  final Future<ComicImage?> Function(bool automatic)? refresh;
  final VoidCallback? onTap;
  final int quality;
  final ComicDecodePool? pool;
  final int chapter;
  final bool paged, fullDetail;
  final VoidCallback? onLongPress;

  const ComicImageTile({
    super.key,
    required this.image,
    required this.pageNumber,
    this.providerFactory,
    this.onReady,
    this.onFailure,
    this.refresh,
    this.onTap,
    this.quality = 100,
    this.pool,
    this.chapter = 0,
    this.paged = false,
    this.fullDetail = false,
    this.onLongPress,
  });

  @override
  State<ComicImageTile> createState() => _ComicImageTileState();
}

class _ComicImageTileState extends State<ComicImageTile> {
  ImageProvider<Object>? _provider;
  ImageStream? _stream;
  ImageStreamListener? _listener;
  bool get _managed => widget.pool != null && widget.providerFactory == null;
  int _attempt = 0;
  bool _retrying = false;
  bool _decoded = false;
  bool _longPage = false, _regionFailed = false;
  late ComicImage _source = widget.image;
  String? _digest;
  String? get _onlineKey {
    if (!Platform.isAndroid || _source.localPath != null || !_managed) {
      return null;
    }
    return _digest ??= comicRequestKey(_source);
  }

  @override
  void initState() {
    super.initState();
    einkModeNotifier.addListener(_onEinkChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_provider == null && !_managed) _resolve();
  }

  @override
  void didUpdateWidget(covariant ComicImageTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    final factoryChanged =
        oldWidget.providerFactory != widget.providerFactory ||
        oldWidget.quality != widget.quality ||
        oldWidget.pool != widget.pool;
    if (oldWidget.image != widget.image && _source != widget.image) {
      _source = widget.image;
      _digest = null;
      // The viewport keys each page by generation and index. A manifest
      // refresh updates future loads without blanking a decoded frame.
      if (_decoded && widget.refresh != null && !factoryChanged) return;
      _resolve();
    } else if (factoryChanged) {
      _resolve();
    }
  }

  void _onEinkChanged() {
    if (!mounted) return;
    setState(() {
      _resolve();
    });
  }

  ImageProvider<Object> _createProvider() {
    final base =
        widget.providerFactory?.call(_source) ??
        defaultComicImageProvider(_source, quality: widget.quality);
    // 墨水屏：先转灰度抖动再交给屏幕，避免面板自己量化出彩色噪点。
    return einkModeNotifier.value ? EinkImageProvider(base) : base;
  }

  // Image passes width/height = double.infinity, so Flutter resolves with
  // Size.infinite; matching it shares one ImageCache entry and evicts
  // EinkImageKey cleanly in e-ink mode.
  ImageConfiguration _imageConfiguration() =>
      createLocalImageConfiguration(context, size: Size.infinite);

  void _resolve() {
    final attempt = ++_attempt;
    _longPage = _regionFailed = false;
    _retrying = false;
    _removeListener();
    if (_managed) {
      _decoded = false;
      _provider = null;
      return;
    }
    _provider = _createProvider();
    _decoded = false;
    _listener = ImageStreamListener(
      (info, synchronous) {
        final width = info.image.width;
        final height = info.image.height;
        info.dispose(); // This listener owns its ImageInfo clone, not Image's.
        if (attempt != _attempt || _decoded) return;
        _decoded = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && attempt == _attempt) {
            widget.onReady?.call(width, height);
          }
        });
      },
      onError: (Object error, StackTrace? stack) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || attempt != _attempt) return;
          widget.onFailure?.call();
          if (widget.refresh != null &&
              error is NetworkImageLoadException &&
              const {401, 403, 404, 410}.contains(error.statusCode)) {
            _retry(automatic: true);
          }
        });
      },
    );
    _stream = _provider!.resolve(_imageConfiguration());
    _stream!.addListener(_listener!);
  }

  void _removeListener() {
    if (_stream != null && _listener != null) {
      _stream!.removeListener(_listener!);
    }
    _stream = null;
    _listener = null;
  }

  Future<void> _retry({bool automatic = false}) async {
    if (_retrying) return;
    final attempt = _attempt;
    final provider = _provider;
    final configuration = _imageConfiguration();
    setState(() => _retrying = true);
    final fresh = await widget.refresh?.call(automatic);
    if (!mounted || attempt != _attempt) return;
    if (automatic && fresh == null) {
      setState(() => _retrying = false);
      return;
    }
    try {
      // 内存图片缓存没有落盘层：只清内存缓存就足以强制重新拉取。
      await provider?.evict(configuration: configuration);
    } catch (_) {
      // A cache cleanup failure should not suppress an explicit network retry.
    }
    if (!mounted || attempt != _attempt || !identical(provider, _provider)) {
      return;
    }
    setState(() {
      final oldKey = _onlineKey;
      if (oldKey != null) widget.pool?.regionBytes.discard(oldKey);
      if (fresh != null) {
        _source = fresh;
        _digest = null;
      }
      _resolve();
    });
  }

  @override
  void dispose() {
    einkModeNotifier.removeListener(_onEinkChanged);
    _removeListener();
    super.dispose();
  }

  bool _visibleDetail = false;
  int _visibilityTicket = 0;

  Widget _frame(HomePalette palette) {
    final zoomed = ComicZoomDetail.of(context);
    final ticket = ++_visibilityTicket;
    if (zoomed && !widget.fullDetail) {
      final screen = MediaQuery.sizeOf(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || ticket != _visibilityTicket) return;
        final box = context.findRenderObject() as RenderBox;
        if (!box.attached || !box.hasSize) return;
        final rect = Rect.fromPoints(
          box.localToGlobal(Offset.zero),
          box.localToGlobal(box.size.bottomRight(Offset.zero)),
        );
        final visible = rect.overlaps(Offset.zero & screen);
        if (visible != _visibleDetail) setState(() => _visibleDetail = visible);
      });
    } else {
      _visibleDetail = false;
    }
    final high = widget.fullDetail || (zoomed && _visibleDetail);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final ink = einkModeNotifier.value;
    final onlineKey = _onlineKey;
    final region =
        high &&
        !widget.fullDetail &&
        !ink &&
        Platform.isAndroid &&
        _longPage &&
        !_regionFailed &&
        (_source.localPath != null ||
            (onlineKey != null &&
                widget.pool!.regionBytes.read(onlineKey) != null));
    return LayoutBuilder(
      builder: (context, box) {
        final target = comicDecodeSize(
          box.biggest,
          dpr,
          paged: widget.paged,
          zoomed: high && !region,
          quality: widget.quality,
        );
        final provider = _comicProvider(
          _source,
          target.width,
          target.height,
          null,
          onlineKey: onlineKey,
          onlinePool: onlineKey == null ? null : widget.pool,
          chapter: widget.chapter,
        );
        return ComicFrame(
          key: ValueKey((_attempt, ink)),
          pool: widget.pool!,
          chapter: widget.chapter,
          regionPath: region ? (_source.localPath ?? onlineKey) : null,
          onlineRegion: region && onlineKey != null,
          regionFailed: () {
            if (mounted) setState(() => _regionFailed = true);
          },
          provider: ink ? EinkImageProvider(provider) : provider,
          ready: (w, h) {
            if (!_decoded) {
              _decoded = true;
              _longPage = h > w * 5 || w > h * 5;
              widget.onReady?.call(w, h);
            }
          },
          failed: (error) {
            widget.onFailure?.call();
            if (widget.refresh != null &&
                error is NetworkImageLoadException &&
                const {401, 403, 404, 410}.contains(error.statusCode)) {
              _retry(automatic: true);
            }
          },
          placeholder: _loadingPlaceholder(palette),
          error: (_) => _errorPlaceholder(palette),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    return Semantics(
      label: '第 ${widget.pageNumber} 页漫画',
      button: widget.onTap != null,
      child: GestureDetector(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: _managed
            ? _frame(palette)
            : Image(
                key: ValueKey(_attempt),
                image: _provider!,
                fit: BoxFit.contain,
                width: double.infinity,
                height: double.infinity,
                gaplessPlayback: false,
                frameBuilder: (context, child, frame, synchronous) =>
                    frame != null ? child : _loadingPlaceholder(palette),
                errorBuilder: (context, error, stack) =>
                    _errorPlaceholder(palette),
              ),
      ),
    );
  }

  Widget _loadingPlaceholder(HomePalette palette) => ColoredBox(
    key: ValueKey('comic-image-placeholder-${widget.pageNumber}'),
    color: palette.soft,
    child: Center(
      child: SingleChildScrollView(
        primary: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 墨水屏：转圈动画会留残影，换成一个静态占位图标。
            if (palette.eink)
              Icon(LucideIcons.image, size: 24, color: palette.muted)
            else
              SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: palette.ink,
                ),
              ),
            const SizedBox(height: 8),
            Text(
              '正在加载第 ${widget.pageNumber} 页',
              style: TextStyle(fontSize: 13, color: palette.muted),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _errorPlaceholder(HomePalette palette) => ColoredBox(
    key: ValueKey('comic-image-error-${widget.pageNumber}'),
    color: palette.soft,
    child: Center(
      child: SingleChildScrollView(
        primary: false,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(LucideIcons.image_off, size: 24, color: palette.muted),
              const SizedBox(height: 8),
              Text(
                '第 ${widget.pageNumber} 页加载失败',
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.ink),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: _retrying ? null : _retry,
                style: TextButton.styleFrom(
                  foregroundColor: palette.accentText,
                ),
                icon: const Icon(LucideIcons.refresh_cw, size: 16),
                label: Text(_retrying ? '正在重试' : '重试图片'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
