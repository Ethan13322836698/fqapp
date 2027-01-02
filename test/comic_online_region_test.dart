import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/models/chapter_media.dart';
import 'package:fqapp/widgets/comic/comic_decode_pool.dart';
import 'package:fqapp/widgets/comic/comic_image_tile.dart';
import 'package:fqapp/widgets/comic/comic_region.dart';
import 'package:fqapp/widgets/comic/comic_region_bytes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final jpeg = Uint8List.fromList([255, 216, 255, 1]);
  const url = 'https://example.invalid/capability';
  final key = comicRequestKey(
    const ComicImage(url: url, headers: {'x': 'a', 'y': 'b'}),
  );

  test('request headers isolate compressed sources without exposing URLs', () {
    expect(
      key,
      comicRequestKey(
        const ComicImage(url: url, headers: {'y': 'b', 'x': 'a'}),
      ),
    );
    expect(
      key,
      isNot(
        comicRequestKey(
          const ComicImage(url: url, headers: {'x': 'b', 'y': 'a'}),
        ),
      ),
    );
    expect(key, isNot(contains('capability')));
  });

  test(
    'different sizes share one JPEG download and a discarded flight cannot replace a retry',
    () async {
      final pool = ComicDecodePool();
      addTearDown(pool.close);
      final store = pool.regionBytes;
      final first = Completer<Uint8List>();
      final old = store.load(key, 0, () => first.future);
      expect(
        store.load(key, 0, () => throw StateError('duplicate')),
        same(old),
      );
      store.discard(key);
      await store.load(key, 0, () async => jpeg);
      first.complete(Uint8List.fromList([255, 216, 255, 2]));
      await old;
      expect(
        await store.load(key, 0, () => throw StateError('duplicate')),
        same(jpeg),
      );
      pool.moveTo(2);
      expect(store.bytes, 0);
    },
  );

  test('pressure, background and close prevent late repopulation', () async {
    final pool = ComicDecodePool();
    addTearDown(pool.close);
    final store = pool.regionBytes;
    await store.load(key, 0, () async => jpeg);
    expect(store.bytes, jpeg.length);
    pool.pause(true);
    expect(store.bytes, 0);
    pool.pause(false);
    final pending = store.load(key, 0, () async => jpeg);
    pool.pressure();
    await pending;
    expect(store.bytes, 0);
    await store.load(key, 0, () async => jpeg);
    expect(store.bytes, 0);
    pool.moveTo(1);
    final last = store.load(key, 1, () async => jpeg);
    pool.close();
    await last;
    expect(store.bytes, 0);
    await expectLater(store.load(key, 1, () async => jpeg), throwsStateError);
  });

  test(
    'oversized or non-JPEG data still reaches base decoder but is never retained',
    () async {
      final store = ComicRegionBytes(() {});
      for (final data in [
        Uint8List(4),
        Uint8List(ComicRegionBytes.maxPage + 1)..setAll(0, jpeg),
      ]) {
        expect(await store.load(key, 0, () async => data), same(data));
        expect(store.bytes, 0);
      }
      final full = Uint8List(ComicRegionBytes.maxPage)..setAll(0, jpeg);
      await store.load('a', 0, () async => full);
      await store.load('b', 0, () async => full);
      expect(store.read('a'), isNull);
      expect(store.bytes, full.length);
    },
  );

  test(
    'online region channel only receives bytes and bounds, never a URL or local path',
    () async {
      final store = ComicRegionBytes(() {});
      await store.load(key, 0, () async => jpeg);
      final provider = ComicRegionProvider(
        key,
        const Rect.fromLTWH(0, 0, 1, .25),
        online: store,
      );
      const channel = MethodChannel('fqapp/comic-region');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      Future<void> attempt() async {
        final done = Completer<void>();
        final stream = provider.resolve(ImageConfiguration.empty);
        final listener = ImageStreamListener(
          (i, _) => fail('Unexpected frame'),
          onError: (e, s) => done.complete(),
        );
        stream.addListener(listener);
        await done.future;
        stream.removeListener(listener);
        await provider.evict();
      }

      await attempt();
      expect(calls.single.arguments, {
        'bytes': jpeg,
        'rect': [0.0, 0.0, 1.0, .25],
      });
      store.clear();
      await attempt();
      expect(calls, hasLength(1));
    },
  );
}
