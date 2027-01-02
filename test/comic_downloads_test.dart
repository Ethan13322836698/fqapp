import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/models/chapter_media.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/services/api_client.dart';
import 'package:fqapp/services/comic_download_store.dart';
import 'package:fqapp/services/comic_downloads.dart';
import 'package:fqapp/services/download_manager.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late ComicDownloadStore store;

  final item = MediaItem(
    id: 'same-id',
    title: '漫画',
    cover: '',
    author: '',
    badge: '',
    ep: '',
    kind: 'manga',
    source: 'plugin-a',
  );

  setUp(() async {
    root = await Directory.systemTemp.createTemp('comic-downloads-');
    store = ComicDownloadStore(directoryResolver: () async => root);
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  Future<void> waitFor(FutureOr<bool> Function() condition) async {
    final stopwatch = Stopwatch()..start();
    while (!await condition()) {
      if (stopwatch.elapsed > const Duration(seconds: 3)) {
        throw StateError('Timed out waiting for comic download state');
      }
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
  }

  ComicDownloads downloads({
    required ComicImageLoader imageLoader,
    bool checkHeaders = false,
  }) => ComicDownloads(
    store: store,
    imageLoader: imageLoader,
    clientFactory: () => MockClient((request) async {
      if (checkHeaders) expect(request.headers['x-capability'], 'memory-only');
      return MockClient.pngResponse(request: request);
    }),
  );

  test(
    'download hints hide signed URLs but retain registration and comic context',
    () {
      expect(
        comicDownloadError(
          const ApiException(
            '漫画加载失败 https://images.test/_session/a?signature=s',
          ),
        ),
        '漫画下载失败，请稍后重试',
      );
      expect(
        comicDownloadError(const ApiException('漫画章节获取失败，请重试本章')),
        '漫画章节获取失败，请重试本章',
      );
      expect(
        comicDownloadError(StateError('device_register: HTTP 403')),
        contains('设备注册请求被拒绝'),
      );
    },
  );

  test(
    'a completed task does not suppress repair of an evicted page',
    () async {
      final chapter = Chapter(itemId: 'evicted', title: '第一话', volumeName: '');
      var loads = 0;
      final fetched = <String>[];
      final engine = ComicDownloads(
        store: store,
        imageLoader: (_, _, _) async {
          loads++;
          return const [
            ComicImage(url: 'https://images.test/first'),
            ComicImage(url: 'https://images.test/second'),
          ];
        },
        clientFactory: () => MockClient((request) async {
          fetched.add(request.url.path);
          return MockClient.pngResponse(request: request);
        }),
      );
      await engine.enqueue(item, [chapter]);
      await waitFor(
        () => engine.value.single.status == ComicDownloadStatus.completed,
      );
      final initial = await store.chapter(item, chapter.itemId);
      await File(initial.images.last.localPath!).delete();
      await engine.enqueue(item, [chapter]);
      await waitFor(
        () =>
            loads == 2 &&
            engine.value.single.status == ComicDownloadStatus.completed,
      );
      expect((await store.chapter(item, chapter.itemId)).complete, isTrue);
      expect(fetched, ['/first', '/second', '/second']);
    },
  );

  test('cancelling an old run cannot discard the queued replacement', () async {
    final chapter = Chapter(itemId: 'pending', title: '第一话', volumeName: '');
    final old = Completer<List<ComicImage>>();
    var loads = 0;
    final engine = downloads(
      imageLoader: (_, _, _) async {
        if (++loads == 1) return old.future;
        return const [ComicImage(url: 'https://example.test/new')];
      },
    );
    await engine.enqueue(item, [chapter]);
    final cancel = engine.cancelAndWait(item, chapter);
    await engine.enqueue(item, [chapter]);
    old.complete(const []);
    await cancel;
    await waitFor(
      () => engine.value.single.status == ComicDownloadStatus.completed,
    );
    expect(loads, 2);
    expect((await store.chapter(item, chapter.itemId)).complete, isTrue);
  });

  test(
    'a chapter revision replaces the old file set even if it was complete',
    () async {
      Chapter version(String v) =>
          Chapter(itemId: 'updated', title: '第一话', volumeName: '', version: v);
      final engine = downloads(
        imageLoader: (_, chapter, _) async => [
          const ComicImage(url: 'https://example.test/1'),
          if (chapter.version == 'v2')
            const ComicImage(url: 'https://example.test/2'),
        ],
      );
      await engine.enqueue(item, [version('v1')]);
      await waitFor(
        () => engine.value.single.status == ComicDownloadStatus.completed,
      );
      final old = await store.chapter(item, 'updated');
      expect(old.completeFor(''), isTrue);
      expect(old.completeFor('v2'), isFalse);
      expect(
        (await store.summary(item, chapters: [version('v2')]))!.completed,
        isEmpty,
      );
      await engine.enqueue(item, [version('v2')]);
      await waitFor(
        () => engine.value.single.status == ComicDownloadStatus.completed,
      );
      final updated = await store.chapter(item, 'updated');
      expect(updated.completeFor('v2'), isTrue);
      expect(updated.images, hasLength(2));
    },
  );

  test('batch retry and pause respect the source of a comic', () async {
    final chapters = [
      for (var i = 0; i < 2; i++)
        Chapter(itemId: 'chapter-$i', title: '第$i话', volumeName: ''),
    ];
    final gate = Completer<List<ComicImage>>();
    final engine = downloads(
      imageLoader: (book, _, _) {
        if (book.source == item.source) throw StateError('offline');
        return gate.future;
      },
    );
    addTearDown(() async {
      if (!gate.isCompleted) gate.complete(const []);
      await engine.clearAllAndWait();
    });
    await engine.enqueue(item, chapters);
    await waitFor(
      () => engine.value.every(
        (entry) => entry.status == ComicDownloadStatus.failed,
      ),
    );
    await engine.enqueue(item.copyWith(source: 'plugin-b'), chapters);
    final manager = DownloadManager(comics: engine, includeGlobalNovels: false);
    final first = manager.tasks.singleWhere(
      (task) => task.comicItem?.source == item.source,
    );
    var notices = 0;
    engine.addListener(() => notices++);
    await manager.resume(first);
    expect(notices, 0);
    await manager.retry(first);
    expect(notices, 1);
    expect(
      engine.value
          .take(2)
          .every(
            (entry) =>
                entry.error == null &&
                entry.status == ComicDownloadStatus.waiting,
          ),
      isTrue,
    );
    manager.pause(first);
    expect(notices, 2);
    expect(engine.value.map((entry) => entry.status), [
      ComicDownloadStatus.paused,
      ComicDownloadStatus.paused,
      ComicDownloadStatus.downloading,
      ComicDownloadStatus.downloading,
    ]);
    await manager.resume(first);
    expect(notices, 3);
    engine.pauseAll();
    expect(notices, 4);
    expect(
      engine.value.every((entry) => entry.status == ComicDownloadStatus.paused),
      isTrue,
    );
  });

  test(
    'persists verified page files, catalogue order, and source-scoped books',
    () async {
      final chapter = Chapter(
        itemId: 'chapter-1',
        title: '第一话',
        volumeName: '',
      );
      await store.saveCatalogue(item, [chapter]);
      final pages = await store.chapter(item, chapter.itemId);
      await pages.prepare(1, 'chapter-version');
      await pages.put(0, MockClient.pngResponse().bodyBytes);

      final reopened = await store.chapter(item, chapter.itemId);
      expect(reopened.complete, isTrue);
      expect(reopened.bytes, greaterThan(0));
      expect(reopened.images.single.localPath, endsWith('0.img'));
      expect((await store.summary(item))?.completed, {chapter.itemId});

      final otherSource = item.copyWith(source: 'plugin-b');
      expect(await store.summary(otherSource), isNull);
      final persistent = await root
          .list(recursive: true)
          .where((entry) => entry is File && entry.path.endsWith('.json'))
          .cast<File>()
          .map((file) => file.readAsString())
          .toList();
      final text = persistent.join('\n');
      expect(text, isNot(contains('http://')));
      expect(text, isNot(contains('x-capability')));
    },
  );

  test(
    'batches pages, retries failures, and keeps URL credentials out of disk',
    () async {
      final chapter = Chapter(
        itemId: 'chapter-2',
        title: '第二话',
        volumeName: '',
      );
      var attempts = 0;
      final engine = downloads(
        checkHeaders: true,
        imageLoader: (_, _, _) async {
          attempts++;
          if (attempts == 1) {
            throw StateError(
              'temporary network failure https://images.test/_session/private?signature=secret',
            );
          }
          return const [
            ComicImage(
              url:
                  'https://example.test/_session/private/page.png?signature=secret',
              headers: {'x-capability': 'memory-only'},
            ),
            ComicImage(
              url:
                  'https://example.test/_session/private/page-2.png?signature=secret',
              headers: {'x-capability': 'memory-only'},
            ),
          ];
        },
      );
      await engine.enqueue(item, [chapter]);
      await waitFor(
        () => engine.value.single.status == ComicDownloadStatus.failed,
      );
      expect(engine.value.single.error, '加载失败，请稍后重试');

      engine.resume(item, chapter);
      await waitFor(
        () => engine.value.single.status == ComicDownloadStatus.completed,
      );
      expect(engine.value.single.completedPages, 2);
      expect((await store.summary(item))?.completed, {chapter.itemId});

      final persistentFiles = await root
          .list(recursive: true)
          .where((entry) => entry is File && entry.path.endsWith('.json'))
          .cast<File>()
          .map((file) => file.readAsString())
          .toList();
      final persistentText = persistentFiles.join('\n');
      expect(persistentText, isNot(contains('_session')));
      expect(persistentText, isNot(contains('signature')));
      expect(persistentText, isNot(contains('x-capability')));
    },
  );

  test(
    'pausing preserves completed pages and resumes remaining pages',
    () async {
      final chapter = Chapter(
        itemId: 'chapter-3',
        title: '第三话',
        volumeName: '',
      );
      final secondPageStarted = Completer<void>();
      final secondPageGate = Completer<void>();
      var attempts = 0;
      var secondPageRequests = 0;
      final engine = ComicDownloads(
        store: store,
        imageLoader: (_, _, _) async {
          attempts++;
          return const [
            ComicImage(url: 'https://example.test/1.png'),
            ComicImage(url: 'https://example.test/2.png'),
          ];
        },
        clientFactory: () => MockClient((request) async {
          if (request.url.path.endsWith('2.png')) {
            secondPageRequests++;
            if (secondPageRequests == 1) {
              secondPageStarted.complete();
              await secondPageGate.future;
            }
          }
          return MockClient.pngResponse(request: request);
        }),
      );
      await engine.enqueue(item, [chapter]);
      await secondPageStarted.future;
      engine.pause(item, chapter);
      secondPageGate.complete();
      await waitFor(
        () => engine.value.single.status == ComicDownloadStatus.paused,
      );
      final pausedPages = await store.chapter(item, chapter.itemId);
      expect(pausedPages.has(0), isTrue);
      expect(pausedPages.has(1), isFalse);

      engine.resume(item, chapter);
      await waitFor(
        () => engine.value.single.status == ComicDownloadStatus.completed,
      );
      expect(attempts, 2);
      expect(secondPageRequests, 2);
      final completedPages = await store.chapter(item, chapter.itemId);
      expect(completedPages.has(0), isTrue);
      expect(completedPages.complete, isTrue);
    },
  );

  test('clearing cancels image lookup and prevents cache writeback', () async {
    final chapter = Chapter(itemId: 'chapter-4', title: '第四话', volumeName: '');
    final lookupStarted = Completer<void>();
    final engine = downloads(
      imageLoader: (_, _, request) {
        lookupStarted.complete();
        return request.whenCancelled.then((_) => throw StateError('cancelled'));
      },
    );
    await engine.enqueue(item, [chapter]);
    await waitFor(
      () => engine.value.single.status == ComicDownloadStatus.downloading,
    );
    await lookupStarted.future;

    final clearing = engine.removeBookAndWait(item);
    await clearing;

    expect(await store.summary(item), isNull);
    expect(engine.value, isEmpty);
  });

  test('cancel interrupts an in-flight chapter lookup', () async {
    final chapter = Chapter(itemId: 'chapter-5', title: '第五话', volumeName: '');
    final lookupStarted = Completer<void>();
    final engine = downloads(
      imageLoader: (_, _, request) {
        lookupStarted.complete();
        return request.whenCancelled.then((_) => throw StateError('cancelled'));
      },
    );
    await engine.enqueue(item, [chapter]);
    await lookupStarted.future;

    await engine.cancelAndWait(item, chapter);

    expect(engine.value, isEmpty);
    expect(await store.summary(item), isNull);
  });
  test(
    'integrity check repairs only a same-length damaged middle page',
    () async {
      final chapter = Chapter(itemId: 'damaged', title: '第一话', volumeName: '');
      final requests = <String>[];
      final engine = ComicDownloads(
        store: store,
        imageLoader: (_, _, _) async => [
          for (var i = 0; i < 3; i++) ComicImage(url: 'https://images.test/$i'),
        ],
        clientFactory: () => MockClient((request) async {
          requests.add(request.url.path);
          return MockClient.pngResponse(request: request);
        }),
      );
      await engine.enqueue(item, [chapter]);
      await waitFor(
        () => engine.value.single.status == ComicDownloadStatus.completed,
      );
      final pages = await store.chapter(item, chapter.itemId);
      final file = File(pages.images[1].localPath!);
      final data = await file.readAsBytes();
      data[0] ^= 1;
      await file.writeAsBytes(data);
      final missing = <String, int>{};
      final newer = Chapter(
        itemId: 'damaged',
        title: '第一话',
        volumeName: '',
        version: '2',
      );
      final summary = await store.summary(
        item,
        chapters: [newer],
        verifyPages: true,
        onIncomplete: (id, n) => missing[id] = n,
      );
      expect(missing, {'damaged': 1});
      expect(summary?.completed, isEmpty);
      expect((await store.chapter(item, chapter.itemId)).complete, isFalse);
      expect(
        (await store.summary(item, chapters: [newer]))?.completed,
        isEmpty,
      );
      await engine.enqueue(item, [newer]);
      await waitFor(
        () =>
            requests.length >= 4 &&
            engine.value.single.status == ComicDownloadStatus.completed,
      );
      expect(requests, ['/0', '/1', '/2', '/1']);
      expect(
        (await store.chapter(item, chapter.itemId, verifyPages: true)).complete,
        isTrue,
      );
    },
  );

  test(
    'stale signed page refreshes once and transient retry keeps fresh headers',
    () async {
      final chapter = Chapter(itemId: 'expires', title: '第一话', volumeName: '');
      var manifests = 0;
      final requests = <String>[];
      final engine = ComicDownloads(
        store: store,
        imageLoader: (_, _, _) async {
          manifests++;
          return [
            for (var i = 0; i < 3; i++)
              ComicImage(
                url: 'https://images.test/$manifests/$i',
                headers: {'x-version': '$manifests'},
              ),
          ];
        },
        clientFactory: () => MockClient((request) async {
          requests.add(request.url.path);
          expect(request.headers['x-version'], request.url.pathSegments.first);
          if (requests.length == 2) return http.Response('', 403);
          if (requests.length == 4) return http.Response('', 503);
          return MockClient.pngResponse(request: request);
        }),
      );
      await engine.enqueue(item, [chapter]);
      await waitFor(
        () => engine.value.single.status == ComicDownloadStatus.completed,
      );
      expect(manifests, 2);
      expect(requests, ['/1/0', '/1/1', '/2/1', '/2/2', '/2/2']);
    },
  );

  test(
    'never retries throttled images or merges a changed page count',
    () async {
      for (final code in [429, 410]) {
        final chapter = Chapter(
          itemId: 'status-$code',
          title: '第一话',
          volumeName: '',
        );
        var manifests = 0;
        var requests = 0;
        final engine = ComicDownloads(
          store: store,
          imageLoader: (_, _, _) async {
            manifests++;
            return [
              for (var i = 0; i < manifests; i++)
                ComicImage(url: 'https://images.test/$i'),
            ];
          },
          clientFactory: () => MockClient((request) async {
            requests++;
            return http.Response('', code);
          }),
        );
        await engine.enqueue(item, [chapter]);
        await waitFor(
          () => engine.value.single.status == ComicDownloadStatus.failed,
        );
        expect(manifests, code == 429 ? 1 : 2);
        expect(requests, 1);
        expect((await store.chapter(item, chapter.itemId)).complete, isFalse);
      }
    },
  );

  test('retry of a failed stale revision loads the current version', () async {
    Chapter version(String v) =>
        Chapter(itemId: 'changed', title: '第一话', volumeName: '', version: v);
    final engine = downloads(
      imageLoader: (_, chapter, _) async {
        if (chapter.version == 'old') throw StateError('old');
        return const [ComicImage(url: 'https://images.test/new')];
      },
    );
    await engine.enqueue(item, [version('old')]);
    await waitFor(
      () => engine.value.single.status == ComicDownloadStatus.failed,
    );
    engine.resume(item, version('new'));
    await waitFor(
      () => engine.value.single.status == ComicDownloadStatus.completed,
    );
    expect((await store.chapter(item, 'changed')).completeFor('new'), isTrue);
  });
}
