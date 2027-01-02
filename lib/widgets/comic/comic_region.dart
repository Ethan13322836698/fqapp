import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

/// Map a clipped, transformed tile back to normalized source coordinates.
/// Include a small margin to keep the last sharp rows visible during a pan.
({Rect source, Rect target})? comicRegion(Size box, Size image, Rect viewport) {
  if (box.isEmpty || image.isEmpty || !box.isFinite || !image.isFinite) {
    return null;
  }
  final fit = applyBoxFit(BoxFit.contain, image, box);
  final page = Alignment.center.inscribe(fit.destination, Offset.zero & box);
  final overlap = page.intersect(viewport);
  if (overlap.isEmpty) return null;
  final target = overlap.inflate(24).intersect(page);
  final relative = target.shift(-page.topLeft);
  return (
    source: Rect.fromLTRB(
      relative.left / page.width,
      relative.top / page.height,
      relative.right / page.width,
      relative.bottom / page.height,
    ),
    target: target,
  );
}

/// One transient detail layer. The base frame remains visible while decoding.
class ComicRegionProvider extends ImageProvider<ComicRegionProvider> {
  const ComicRegionProvider(this.path, this.source);
  final String path;
  final Rect source;
  static const _channel = MethodChannel('fqapp/comic-region');

  @override
  Future<ComicRegionProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    ComicRegionProvider key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final data = await _channel.invokeMethod<Uint8List>('decode', {
      'path': path,
      'rect': [source.left, source.top, source.right, source.bottom],
    });
    if (data == null || data.isEmpty) {
      throw const FormatException('Region unavailable');
    }
    return decode(await ui.ImmutableBuffer.fromUint8List(data));
  }

  @override
  bool operator ==(Object other) =>
      other is ComicRegionProvider &&
      other.path == path &&
      other.source == source;
  @override
  int get hashCode => Object.hash(path, source);
}
