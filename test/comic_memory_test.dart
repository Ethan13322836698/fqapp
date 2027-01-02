import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/services/renderer_capabilities.dart';
import 'package:fqapp/services/app_theme.dart';
import 'package:fqapp/widgets/comic/comic_decode_pool.dart';
import 'package:fqapp/widgets/comic/comic_frame.dart';
import 'package:fqapp/widgets/comic/comic_region.dart';
import 'package:fqapp/widgets/comic/comic_idle_trim.dart';

class _Page extends ImageProvider<_Page> {
  _Page(this.future);
  final Future<ui.Image> future;
  int starts = 0;
  @override
  Future<_Page> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);
  @override
  ImageStreamCompleter loadImage(_Page key, ImageDecoderCallback decode) {
    starts++;
    return OneFrameImageStreamCompleter(
      future.then((image) => ImageInfo(image: image.clone())),
    );
  }
}

class _BufferedPage extends ImageProvider<_BufferedPage> {
  _BufferedPage(this.bytes);
  final Future<ui.ImmutableBuffer> bytes;
  @override
  Future<_BufferedPage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);
  @override
  ImageStreamCompleter loadImage(
    _BufferedPage key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: bytes.then((buffer) => decode(buffer)),
    scale: 1,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ui.Image image;
  setUpAll(() async {
    image = await createTestImage(width: 40, height: 80, cache: false);
  });
  tearDownAll(() => image.dispose());
  tearDown(() => lowRamDevice.value = false);
  test(
    'region clips a transformed long page without including letterboxing',
    () {
      const box = Size(400, 2000);
      const image = Size(100, 1000);
      final crop = comicRegion(
        box,
        image,
        const Rect.fromLTWH(0, 1900, 400, 300),
      )!;
      expect(crop.target, const Rect.fromLTRB(100, 1876, 300, 2000));
      expect(crop.source, const Rect.fromLTRB(0, .938, 1, 1));
      expect(
        comicRegion(box, image, const Rect.fromLTWH(0, 0, 90, 80)),
        isNull,
      );
      expect(
        comicRegion(box, image, const Rect.fromLTWH(0, 2010, 400, 80)),
        isNull,
      );
      expect(comicRegion(Size.zero, image, Offset.zero & box), isNull);
    },
  );

  testWidgets(
    'duplicate pages share one flight but release independent leases',
    (t) async {
      final pool = ComicDecodePool();
      final gate = Completer<ui.Image>();
      final page = _Page(gate.future);
      var count = 0;
      final listener = ImageStreamListener((info, _) {
        count++;
        info.dispose();
      });
      final leave = pool.request(page, ImageConfiguration.empty, 0, listener);
      final second = pool.request(page, ImageConfiguration.empty, 0, listener);
      expect(pool.pending, 1);
      await t.pump();
      final third = pool.request(page, ImageConfiguration.empty, 0, listener);
      leave();
      leave();
      second();
      expect(pool.active, 1);
      expect(pool.joined, 2);
      gate.complete(image);
      await t.pump();
      expect(page.starts, 1);
      expect(count, 1);
      expect(pool.bytes, 12800);
      third();
      pool.close();
    },
  );

  testWidgets('a cleared epoch never joins a stale flight', (t) async {
    final pool = ComicDecodePool();
    final gate = Completer<ui.Image>();
    final page = _Page(gate.future);
    final listener = ImageStreamListener((i, _) => i.dispose());
    final a = pool.request(page, ImageConfiguration.empty, 0, listener);
    await t.pump();
    pool.clear();
    final b = pool.request(page, ImageConfiguration.empty, 0, listener);
    await t.pump();
    expect(page.starts, 2);
    a();
    gate.complete(image);
    await t.pump();
    expect(pool.bytes, 12800);
    b();
    pool.close();
  });

  test('fast scrolling respects lower pressure and preview budgets', () {
    final pool = ComicDecodePool(), preview = ComicDecodePool(preview: true);
    pool.setFast(true);
    preview.setFast(true);
    expect(pool.budget, 16 * ComicDecodePool.mib);
    expect(preview.budget, ComicDecodePool.mib);
    pool.pressure();
    expect(pool.budget, 12 * ComicDecodePool.mib);
    pool.setFast(false);
    expect(pool.budget, 12 * ComicDecodePool.mib);
    pool.moveTo(1);
    expect(pool.budget, 36 * ComicDecodePool.mib);
    pool.close();
    preview.close();
  });

  testWidgets('idle trim is delayed, cancelled on reentry and rate limited', (
    t,
  ) async {
    var calls = 0;
    final trim = ComicIdleTrim(() async {
      calls++;
    });
    const large = 48 * ComicDecodePool.mib;
    const idle = Duration(seconds: 4);
    trim.open();
    trim.close(12 * ComicDecodePool.mib);
    await t.pump(idle);
    expect(calls, 0);
    trim.open();
    trim.open();
    trim.close(large);
    await t.pump(idle);
    expect(calls, 0);
    trim.close(large);
    await t.pump(const Duration(seconds: 1));
    trim.open();
    await t.pump(idle);
    expect(calls, 0);
    trim.close(large);
    await t.pump(idle);
    expect(calls, Platform.isLinux ? 1 : 0);
    trim.open();
    trim.close(large);
    await t.pump(idle);
    expect(calls, Platform.isLinux ? 1 : 0);
  });

  testWidgets('replacing a pool retires the frame against its original owner', (
    t,
  ) async {
    final a = ComicDecodePool(), b = ComicDecodePool();
    final page = _Page(Future.value(image));
    Future<void> show(ComicDecodePool pool) async {
      await t.pumpWidget(
        ComicFrame(
          pool: pool,
          provider: page,
          chapter: 0,
          placeholder: const SizedBox(),
          error: (_) => const SizedBox(),
        ),
      );
      await t.pump(const Duration(milliseconds: 150));
      await t.pump();
    }

    await show(a);
    expect(a.frames, 1);
    await show(b);
    expect(a.frameBytes, 0);
    expect(b.frames, 1);
    await t.pumpWidget(const SizedBox());
    expect(b.frames, 0);
    a.close();
    b.close();
  });

  testWidgets('a late download is discarded before starting the codec', (
    t,
  ) async {
    final pool = ComicDecodePool();
    final gate = Completer<ui.ImmutableBuffer>();
    final buffer = await t.runAsync(
      () => ui.ImmutableBuffer.fromUint8List(Uint8List(4)),
    );
    final leave = pool.request(
      _BufferedPage(gate.future),
      ImageConfiguration.empty,
      0,
      ImageStreamListener(
        (i, _) => fail('cancelled page was displayed'),
        onError: (e, s) => fail('cancelled page reported a failure'),
      ),
    );
    await t.pump();
    expect(pool.active, 1);
    leave();
    gate.complete(buffer!);
    await t.pump();
    expect(pool.skipped, 1);
    expect(pool.active, 0);
    expect(pool.bytes, 0);
    pool.close();
  });

  test('decode sizes follow physical width, spread, fit and zoom', () {
    ({int width, int height}) target(
      double width, {
      bool zoom = false,
      bool page = true,
    }) => comicDecodeSize(
      Size(width, 640),
      2,
      paged: page,
      zoomed: zoom,
      quality: 100,
    );
    expect(target(320), (width: 960, height: 1920));
    expect(target(160), (width: 512, height: 1920));
    expect(target(160), target(161));
    expect(target(320, page: false), (width: 640, height: 8192));
    expect(target(320, zoom: true), (width: 2048, height: 8192));
  });

  testWidgets(
    'low RAM limits decoders, drops stale queued work and clears on pressure',
    (t) async {
      lowRamDevice.value = true;
      final pool = ComicDecodePool();
      expect(pool.budget, 24 * ComicDecodePool.mib);
      final first = Completer<ui.Image>();
      final slow = _Page(first.future);
      final stale = _Page(Future.value(image));
      final listener = ImageStreamListener((info, _) => info.dispose());
      final leave = pool.request(slow, ImageConfiguration.empty, 0, listener);
      final cancel = pool.request(stale, ImageConfiguration.empty, 0, listener);
      await t.pump();
      expect(pool.active, 1);
      expect(pool.pending, 1);
      cancel();
      pool.pressure();
      first.complete(image);
      await t.pump();
      expect(stale.starts, 0);
      expect(pool.bytes, 0);
      expect(pool.budget, 12 * ComicDecodePool.mib);
      leave();
      pool.close();
    },
  );

  testWidgets(
    'chapter window reuses recent pages and background releases cached frames',
    (t) async {
      final pool = ComicDecodePool();
      final page = _Page(Future.value(image));
      final listener = ImageStreamListener((info, _) => info.dispose());
      Future<void> read() async {
        final leave = pool.request(page, ImageConfiguration.empty, 0, listener);
        await t.pump();
        leave();
      }

      await read();
      expect(pool.bytes, 40 * 80 * 4);
      expect(PaintingBinding.instance.imageCache.containsKey(page), false);
      pool.moveTo(1);
      await read();
      expect(page.starts, 1);
      expect(pool.hits, 1);
      pool.moveTo(2);
      expect(pool.bytes, 0);
      pool.moveTo(0);
      pool.pause(true);
      final leave = pool.request(page, ImageConfiguration.empty, 0, listener);
      await t.pump();
      expect(page.starts, 1);
      pool.pause(false);
      await t.pump();
      expect(page.starts, 2);
      pool.pause(true);
      expect(pool.bytes, 0);
      leave();
      pool.close();
      expect(pool.budget, 0);
    },
  );

  testWidgets('high resolution upgrade retains previous frame until ready', (
    t,
  ) async {
    final pool = ComicDecodePool();
    final next = Completer<ui.Image>();
    Future<void> show(_Page page) async {
      await t.pumpWidget(
        ComicFrame(
          pool: pool,
          provider: page,
          chapter: 0,
          placeholder: const SizedBox(),
          error: (_) => const SizedBox(),
        ),
      );
      await t.pump();
    }

    await show(_Page(Future.value(image)));
    final high = await t.runAsync(
      () => createTestImage(width: 80, height: 160, cache: false),
    );
    await show(_Page(next.future));
    await t.pump(const Duration(milliseconds: 150));
    int width() => t.widget<RawImage>(find.byType(RawImage)).image!.width;
    expect(width(), 40);
    expect(pool.frames, 1);
    expect(pool.frameBytes, 40 * 80 * 4);
    next.complete(high!);
    await t.pump();
    await t.pump();
    expect(width(), 80);
    expect(pool.frames, 1);
    expect(pool.frameBytes, 80 * 160 * 4);
    pool.clear();
    expect(pool.bytes, 0);
    expect(pool.frames, 1);
    await t.pumpWidget(const SizedBox());
    expect(pool.frames, 0);
    expect(pool.frameBytes, 0);
    pool.close();
    high.dispose();
  });

  test('long region paints the bottom rows and preserves clipping', () async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawColor(const Color(0xff0000ff), BlendMode.src);
    canvas.drawRect(
      const Rect.fromLTWH(0, 990, 10, 10),
      Paint()..color = const Color(0xffff0000),
    );
    final picture = recorder.endRecording();
    final original = await picture.toImage(10, 1000);
    picture.dispose();
    final out = ui.PictureRecorder();
    final viewport = Canvas(out)
      ..clipRect(const Rect.fromLTWH(0, 0, 10, 20))
      ..translate(0, -980);
    ComicRegionPainter(original).paint(viewport, const Size(10, 1000));
    final crop = out.endRecording();
    final result = await crop.toImage(10, 20);
    final data = (await result.toByteData())!;
    expect(data.getUint32(0), 0x0000ffff);
    expect(data.getUint32(199 * 4), 0xff0000ff);
    result.dispose();
    crop.dispose();
    original.dispose();
  });

  testWidgets('obsolete running frames cannot refill a closed pool', (t) async {
    final pool = ComicDecodePool();
    final gate = Completer<ui.Image>();
    var count = 0;
    final receive = ImageStreamListener((frame, _) {
      count++;
      frame.dispose();
    });
    for (int i = 0; i < 6; i++) {
      pool.request(_Page(gate.future), ImageConfiguration.empty, 0, receive);
    }
    await t.pump();
    expect(pool.active, 2);
    expect(pool.pending, 4);
    pool.close();
    expect(pool.draining, 2);
    gate.complete(image);
    await t.pump();
    expect(pool.active, 0);
    expect(pool.bytes, 0);
    expect(count, 0);
    expect(pool.draining, 0);
    expect(pool.lateFrames, 2);
  });

  testWidgets('thumbnails never displace a full page, even on low RAM', (
    t,
  ) async {
    lowRamDevice.value = true;
    final pages = ComicDecodePool();
    final preview = ComicDecodePool(preview: true);
    final page = _Page(Future.value(image));
    final receive = ImageStreamListener((frame, _) => frame.dispose());
    final a = pages.request(page, ImageConfiguration.empty, 0, receive);
    final b = preview.request(page, ImageConfiguration.empty, 0, receive);
    await t.pump();
    a();
    b();
    expect(page.starts, 2);
    expect(preview.budget, ComicDecodePool.mib);
    preview.close();
    expect(pages.bytes, greaterThan(0));
    pages.close();
  });

  testWidgets(
    'a failed HD fetch leaves the original visible and a new page cannot inherit it',
    (t) async {
      final pool = ComicDecodePool();
      final upgrade = Completer<ui.Image>();
      final next = Completer<ui.Image>();
      Future<void> show(int page, _Page provider) async {
        await t.pumpWidget(
          ComicFrame(
            key: ValueKey(page),
            pool: pool,
            provider: provider,
            chapter: 0,
            placeholder: const SizedBox(),
            error: (_) => const SizedBox(),
          ),
        );
        await t.pump();
      }

      await show(1, _Page(Future.value(image)));
      await show(1, _Page(upgrade.future));
      await t.pump(const Duration(milliseconds: 120));
      upgrade.completeError(StateError('unavailable'));
      await t.pump();
      expect(find.byType(RawImage), findsOneWidget);
      await show(2, _Page(next.future));
      expect(find.byType(RawImage), findsNothing);
      next.complete(image);
      await t.pump();
      await t.pumpWidget(const SizedBox());
      pool.close();
    },
  );

  testWidgets(
    'ink switch discards previous color frames and preserves unrelated cache limits',
    (t) async {
      final original = einkModeNotifier.value;
      final limit = PaintingBinding.instance.imageCache.maximumSizeBytes;
      final pool = ComicDecodePool();
      addTearDown(() {
        pool.close();
        einkModeNotifier.value = original;
      });
      final leave = pool.request(
        _Page(Future.value(image)),
        ImageConfiguration.empty,
        0,
        ImageStreamListener((info, _) => info.dispose()),
      );
      await t.pump();
      leave();
      expect(pool.bytes, greaterThan(0));
      einkModeNotifier.value = !original;
      expect(pool.bytes, 0);
      expect(PaintingBinding.instance.imageCache.maximumSizeBytes, limit);
    },
  );
}
