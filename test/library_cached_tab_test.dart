import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/pages/cached_library_page.dart';
import 'package:fqapp/pages/comic_reader_page.dart';
import 'package:fqapp/pages/library_page.dart';
import 'package:fqapp/pages/audio_page.dart';
import 'package:fqapp/pages/player_page.dart';
import 'package:fqapp/services/audio_download_store.dart';
import 'package:fqapp/pages/library_cached_view.dart';
import 'package:fqapp/pages/reader_page.dart';
import 'package:fqapp/services/app_style_tokens.dart';
import 'package:fqapp/services/app_theme.dart';
import 'package:fqapp/services/cached_library.dart';
import 'package:fqapp/services/chapter_cache_store.dart';
import 'package:fqapp/services/drama_feature_preferences.dart';
import 'package:fqapp/services/library_store.dart';
import 'package:fqapp/services/reader_bookmark_store.dart';
import 'package:fqapp/services/reader_underline_store.dart';
import 'package:fqapp/services/secure_key_provider.dart';
import 'package:fqapp/services/shelf_group_store.dart';
import 'package:fqapp/services/shelf_store.dart';
import 'package:fqapp/services/shelf_view_store.dart';
import 'package:fqapp/widgets/tab_swipe_area.dart';
import 'package:fqapp/widgets/classic_shell_dock.dart';
import 'package:fqapp/services/app_theme_style.dart';
import 'package:fqapp/widgets/home/home_chip.dart';
import 'package:fqapp/widgets/shelf/shelf_kind_filter.dart';

import 'support/fakes.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const secure = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  late Directory root;
  late _WidgetChapterCache novels;
  late _WidgetCachedLibrary library;
  late HiveAudioDownloadStore audio;

  setUp(() async {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      secure,
      (_) => throw PlatformException(code: 'unavailable'),
    );
    SecureKeyProvider.instance.resetForTest();
    setSingleChapterPrefs({
      'shelfLayout': 'list',
      'reader_show_swipe_guide': false,
    });
    ShelfViewStore.instance.resetForTest();
    root = await Directory.systemTemp.createTemp('library-cached-tab-');
    Hive.init(root.path);
    await LibraryStore.instance.init();
    await ShelfStore.instance.init();
    await ShelfGroupStore.instance.init();
    novels = _WidgetChapterCache();
    await novels.books();
    audio = HiveAudioDownloadStore(directoryResolver: () async => root);
    await audio.warmUp();
    library = _WidgetCachedLibrary(novels, audio);
    ReaderUnderlineStore.hiveReady = false;
    ReaderBookmarkStore.hiveReady = false;
    DramaFeaturePreferences.instance.enabled.value = true;
  });

  tearDown(() async {
    await ShelfGroupStore.instance.whenIdle();
    await Hive.close();
    await root.delete(recursive: true);
    binding.defaultBinaryMessenger.setMockMethodCallHandler(secure, null);
    SecureKeyProvider.instance.resetForTest();
    ReaderUnderlineStore.hiveReady = true;
    ReaderBookmarkStore.hiveReady = true;
    DramaFeaturePreferences.instance.enabled.value = true;
  });

  testWidgets('首次扫描缓存期间下拉不显示第二个圆环或排队重扫', (tester) async {
    final gate = Completer<void>();
    library.waitForLoad = gate.future;
    await pumpReaderWidget(
      tester,
      MaterialApp(
        home: Scaffold(body: LibraryCachedView(library: library)),
      ),
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, 360),
      1000,
    );
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(RefreshProgressIndicator), findsNothing);
    }
    gate.complete();
    await pumpReaderAndSettle(tester);
    expect(library.loads, 1);
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, 360),
      1000,
    );
    await pumpReaderAndSettle(tester);
    expect(library.loads, 2);
    await pumpReaderWidget(tester, const SizedBox.shrink());
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
    }
    await pumpReaderAndSettle(
      tester,
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 5),
    );
  }

  Future<void> seed() async {
    await novels.saveBook(
      CachedBook(
        id: 'cached',
        title: '离线小说',
        chapters: [
          Chapter(itemId: 'missing', title: '第一章', volumeName: ''),
          Chapter(itemId: 'available', title: '第二章', volumeName: ''),
        ],
      ),
    );
    await novels.write(
      bookId: 'cached',
      chapterId: 'available',
      title: '第二章',
      text: '第二章\n这是一段本地缓存的小说正文。',
      pinned: true,
    );
    library.replace(
      CachedLibrarySnapshot([
        CachedContent(
          item: MediaItem(
            id: 'cached',
            title: '离线小说',
            cover: '',
            author: '',
            badge: '',
            ep: '',
            kind: 'book',
          ),
          chapters: novels.memory.catalogs['cached']!.chapters,
          cachedIds: {'available'},
          bytes: 64,
        ),
      ]),
    );
  }

  Widget app({
    required bool classic,
    VoidCallback? browse,
    NavigatorObserver? observer,
    MemoryReaderStore? store,
  }) => MaterialApp(
    navigatorObservers: [?observer],
    theme: ThemeData(
      extensions: [
        if (classic)
          const AppStyleTokens.classic()
        else
          const AppStyleTokens.archive(),
      ],
    ),
    home: LibraryPage(
      cacheStore: novels,
      cachedLibrary: library,
      readerStore: store ?? MemoryReaderStore(),
      onBrowse: browse,
      chapterCountLoader: (_) async => 2,
    ),
  );

  Finder cachedChip(String kind) => find.descendant(
    of: find.byType(LibraryCachedView),
    matching: find.byKey(Key('library-shelf-kind-$kind')),
  );

  CachedContent entry(String kind, String title, int bytes) => CachedContent(
    item: MediaItem(
      id: kind,
      title: title,
      cover: '',
      author: '',
      badge: '',
      ep: '',
      kind: kind,
    ),
    chapters: [Chapter(itemId: kind, title: '已缓存章节', volumeName: '')],
    cachedIds: {kind},
    bytes: bytes,
  );

  testWidgets('M3 缓存支持窄屏大字号及书籍分类清空操作', (t) async {
    t.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(320, 840);
    addTearDown(t.view.reset);
    addTearDown(() => t.pumpWidget(const SizedBox.shrink()));
    library.replace(CachedLibrarySnapshot([entry('book', '已缓存书籍', 200)]));
    await pumpReaderWidget(
      t,
      MaterialApp(
        theme: AppTheme.createTheme(
          Brightness.dark,
          style: AppThemeStyle.expressive,
        ),
        builder: (ctx, child) => MediaQuery(
          data: MediaQuery.of(
            ctx,
          ).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: Scaffold(body: LibraryCachedView(library: library)),
      ),
    );
    await settle(t);
    await t.tap(cachedChip('book'));
    await settle(t);
    expect(find.text('清空小说'), findsOneWidget);
    expect(find.text('清空全部缓存'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('横竖屏已缓存最后一行和底栏只保留一份间距', (t) async {
    t.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(800, 390)
      ..viewPadding = const FakeViewPadding(top: 24, bottom: 24)
      ..padding = const FakeViewPadding(top: 24, bottom: 24);
    addTearDown(t.view.reset);
    addTearDown(() => t.pumpWidget(const SizedBox.shrink()));

    library.replace(
      CachedLibrarySnapshot([
        for (int i = 0; i < 12; i++)
          CachedContent(
            item: MediaItem(
              id: 'c$i',
              title: '已缓存书籍$i',
              cover: '',
              author: '作者$i',
              badge: '',
              ep: '',
              kind: 'book',
            ),
            chapters: [Chapter(itemId: 'c$i', title: '章节', volumeName: '')],
            cachedIds: {'c$i'},
            bytes: 1200,
          ),
      ]),
    );
    await pumpReaderWidget(
      t,
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.createTheme(
          Brightness.light,
          style: AppThemeStyle.classic,
        ),
        home: Scaffold(
          extendBody: true,
          body: LibraryPage(
            cacheStore: novels,
            cachedLibrary: library,
            readerStore: MemoryReaderStore(),
            chapterCountLoader: (_) async => 2,
          ),
          bottomNavigationBar: ClassicShellDock(
            selectedIndex: 2,
            onSelected: (_) {},
            overVideo: false,
          ),
        ),
      ),
    );
    await settle(t);
    await t.tap(find.text('已缓存'));
    await settle(t);

    final pos = Scrollable.of(t.element(find.text('已缓存书籍0').first)).position;
    for (final size in [const Size(800, 390), const Size(390, 844)]) {
      t.view.physicalSize = size;
      await settle(t);
      for (int j = 0; j < 3; j++) {
        pos.jumpTo(pos.maxScrollExtent);
        await settle(t);
      }
      final last = find.byKey(const ValueKey('cached-book:c11:'));
      final dock = t.getTopLeft(find.byType(ClassicShellDock)).dy;
      expect(dock - t.getBottomLeft(last).dy, closeTo(24, 1));
      expect(t.takeException(), isNull);
    }
  });

  for (final classic in [false, true]) {
    testWidgets(
      '${classic ? 'classic' : 'archive'} exposes a peer tab, empty-link switch, swipe and browse action',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
        var browsed = 0;
        await pumpReaderWidget(
          tester,
          app(classic: classic, browse: () => browsed++),
        );
        await settle(tester);
        expect(find.text('书架'), findsWidgets);
        expect(find.text('浏览历史'), findsOneWidget);
        expect(find.text('收藏'), findsOneWidget);
        expect(find.text('已缓存'), findsOneWidget);
        expect(find.text('查看已缓存'), findsOneWidget);
        expect(find.text('查看离线缓存'), findsNothing);
        await tester.tap(find.byKey(const Key('shelf-cached-books-button')));
        await settle(tester);
        expect(find.byType(LibraryCachedView), findsOneWidget);
        expect(find.text('暂无已缓存内容'), findsOneWidget);
        await tester.tap(cachedChip('video'));
        await pumpReaderAndSettle(tester);
        expect(find.text('暂无已缓存的短剧'), findsOneWidget);
        expect(cachedChip('all'), findsOneWidget);
        await tester.tap(cachedChip('all'));
        await pumpReaderAndSettle(tester);
        await tester.tap(find.byKey(const Key('cached-browse-button')));
        expect(browsed, 1);
        await tester.drag(find.byType(TabSwipeArea), const Offset(300, 0));
        await settle(tester);
        expect(find.text('暂无收藏内容'), findsOneWidget);
        await tester.tap(find.text('浏览历史'));
        await settle(tester);
        expect(find.text('未找到相关内容'), findsOneWidget);
        await tester.ensureVisible(find.text('已缓存'));
        await tester.tap(find.text('已缓存'));
        await settle(tester);
        expect(find.text('暂无已缓存内容'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await pumpReaderWidget(tester, const SizedBox.shrink());
      },
    );

    testWidgets(
      '${classic ? 'classic' : 'archive'} filters groups with inline sizes and resets on tab return',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
        const groups = {
          'book': '小说',
          'video': '短剧',
          'manju': '漫剧',
          'audio': '听书',
        };
        library.replace(
          CachedLibrarySnapshot([
            for (final kind in groups.keys) entry(kind, '缓存$kind', 25),
          ]),
        );
        await pumpReaderWidget(tester, app(classic: classic));
        await settle(tester);
        await tester.ensureVisible(find.text('已缓存'));
        await tester.tap(find.text('已缓存'));
        await settle(tester);
        final filter = find.descendant(
          of: find.byType(LibraryCachedView),
          matching: find.byType(ShelfKindFilter),
        );
        final chips = find.descendant(
          of: filter,
          matching: find.byType(HomeChip),
        );
        expect(tester.widgetList<HomeChip>(chips).map((chip) => chip.label), [
          '全部',
          '小说',
          '漫画',
          '短剧',
          '漫剧',
          '听书',
        ]);
        expect(tester.widget<HomeChip>(cachedChip('all')).selected, isTrue);
        for (final group in groups.entries) {
          expect(
            find.byKey(ValueKey('cached-${group.key}:${group.key}:')),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: find.byKey(ValueKey('cached-${group.key}:${group.key}:')),
              matching: find.textContaining(' · 25 B'),
            ),
            findsOneWidget,
          );
          expect(find.text(group.value), findsNWidgets(2));
        }
        for (final kind in groups.keys) {
          await tester.tap(cachedChip(kind));
          await pumpReaderAndSettle(tester);
          expect(tester.widget<HomeChip>(cachedChip(kind)).selected, isTrue);
          expect(tester.widget<HomeChip>(cachedChip('all')).selected, isFalse);
          for (final group in groups.entries) {
            expect(
              find.byKey(ValueKey('cached-${group.key}:${group.key}:')),
              group.key == kind ? findsOneWidget : findsNothing,
            );
            expect(
              find.text(group.value),
              group.key == kind ? findsNWidgets(2) : findsOneWidget,
            );
          }
          expect(
            find.descendant(
              of: find.byKey(ValueKey('cached-$kind:$kind:')),
              matching: find.textContaining(' · 25 B'),
            ),
            findsOneWidget,
          );
          expect(find.text('1 项 · 25 B'), findsOneWidget);
        }
        await tester.tap(cachedChip('manga'));
        await pumpReaderAndSettle(tester);
        expect(find.text('暂无已缓存的漫画'), findsOneWidget);
        for (final kind in groups.keys) {
          expect(find.byKey(ValueKey('cached-$kind:$kind:')), findsNothing);
        }
        expect(chips, findsNWidgets(6));
        await tester.tap(cachedChip('all'));
        await pumpReaderAndSettle(tester);
        for (final kind in groups.keys) {
          expect(find.byKey(ValueKey('cached-$kind:$kind:')), findsOneWidget);
        }
        await tester.tap(cachedChip('video'));
        await pumpReaderAndSettle(tester);
        await tester.ensureVisible(find.text('浏览历史'));
        await tester.tap(find.text('浏览历史'));
        await settle(tester);
        await tester.ensureVisible(find.text('已缓存'));
        await tester.tap(find.text('已缓存'));
        await settle(tester);
        expect(tester.widget<HomeChip>(cachedChip('all')).selected, isTrue);
        for (final kind in groups.keys) {
          expect(find.byKey(ValueKey('cached-$kind:$kind:')), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'delete confirmation updates entries and inline sizes; store changes refresh the visible tab',
    (tester) async {
      await tester.runAsync(seed);
      library.replace(
        CachedLibrarySnapshot([
          ...library.snapshot.entries,
          entry('audio', '保留的听书', 36),
        ]),
      );
      await pumpReaderWidget(tester, app(classic: false));
      await settle(tester);
      await tester.tap(find.text('已缓存'));
      await settle(tester);
      await tester.tap(cachedChip('book'));
      await pumpReaderAndSettle(tester);
      expect(find.byKey(const ValueKey('cached-book:cached:')), findsOneWidget);
      expect(find.text('已缓存 1 章 · 64 B'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('delete-cached-book:cached:')),
      );
      await pumpReaderAndSettle(tester);
      await tester.tap(find.text('取消'));
      await pumpReaderAndSettle(tester);
      expect(find.byKey(const ValueKey('cached-book:cached:')), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('delete-cached-book:cached:')),
      );
      await pumpReaderAndSettle(tester);
      await tester.tap(find.text('删除').last);
      await settle(tester);
      expect(find.byKey(const ValueKey('cached-book:cached:')), findsNothing);
      expect(find.text('已缓存 1 章 · 64 B'), findsNothing);
      expect(find.text('暂无已缓存的小说'), findsOneWidget);
      expect(tester.widget<HomeChip>(cachedChip('book')).selected, isTrue);
      expect(find.text('保留的听书'), findsNothing);
      await tester.tap(cachedChip('all'));
      await pumpReaderAndSettle(tester);
      expect(find.byKey(const ValueKey('cached-audio:audio:')), findsOneWidget);
      expect(find.text('已缓存 1 章 · 36 B'), findsOneWidget);
      await tester.runAsync(seed);
      await settle(tester);
      expect(find.byKey(const ValueKey('cached-book:cached:')), findsOneWidget);
      expect(find.text('已缓存 1 章 · 64 B'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await pumpReaderWidget(tester, const SizedBox.shrink());
    },
  );

  testWidgets('standalone cache manager reports the combined inventory', (
    tester,
  ) async {
    library.replace(
      CachedLibrarySnapshot([
        entry('book', '离线小说', 64),
        entry('audio', '离线听书', 36),
      ]),
    );
    await pumpReaderWidget(
      tester,
      MaterialApp(home: CachedLibraryPage(library: library)),
    );
    await settle(tester);

    expect(find.text('下载管理'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('library-cached-summary')),
      findsOneWidget,
    );
    expect(find.text('全部缓存 · 2 项 · 100 B'), findsOneWidget);
    expect(find.byKey(const ValueKey('cached-book:book:')), findsOneWidget);
    expect(find.byKey(const ValueKey('cached-audio:audio:')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await pumpReaderWidget(tester, const SizedBox.shrink());
  });

  testWidgets(
    'a verified novel opens without another scan and refreshes on return',
    (tester) async {
      await tester.runAsync(seed);
      final pending = Completer<({CachedBook book, int index})?>();
      novels.start = pending.future;
      await pumpReaderWidget(tester, app(classic: false));
      await settle(tester);
      await tester.tap(find.text('已缓存'));
      await settle(tester);
      final scans = library.loads;
      final idLookups = novels.idLookups;
      final row = find.byKey(const ValueKey('cached-book:cached:'));
      await tester.tap(row);
      await tester.tap(row);
      pending.complete((book: novels.memory.catalogs['cached']!, index: 1));
      await settle(tester);
      expect(novels.verifications, 1);
      expect(find.byType(ReaderPage, skipOffstage: false), findsOneWidget);
      expect(novels.checkedBook, 'cached');
      expect(novels.checkedIds, {'available'});
      expect(library.loads, scans);
      expect(novels.idLookups, idLookups);
      final reader = tester.widget<ReaderPage>(find.byType(ReaderPage));
      expect(reader.startIndex, 1);
      expect(reader.bookId, 'cached');
      expect(reader.localOnly, isTrue);
      expect(find.textContaining('这是一段本地缓存的小说正文。'), findsWidgets);
      Navigator.of(tester.element(find.byType(ReaderPage))).pop();
      await settle(tester);
      expect(library.loads, scans + 1);
      expect(tester.takeException(), isNull);
      await pumpReaderWidget(tester, const SizedBox.shrink());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
    },
  );

  testWidgets('a change while verifying a novel discards the stale start', (
    tester,
  ) async {
    await tester.runAsync(seed);
    final pending = Completer<({CachedBook book, int index})?>();
    novels.start = pending.future;
    await pumpReaderWidget(
      tester,
      MaterialApp(home: CachedLibraryPage(library: library)),
    );
    await pumpReaderAndSettle(tester);
    await tester.tap(find.byKey(const ValueKey('cached-book:cached:')));
    await tester.pump();
    expect(novels.checkedBook, 'cached');
    expect(library.loads, 1);
    library.replace(const CachedLibrarySnapshot([]));
    pending.complete((book: novels.memory.catalogs['cached']!, index: 1));
    await pumpReaderAndSettle(tester);
    expect(
      library.loads,
      2,
      reason: 'The failed tap already refreshed the list.',
    );
    expect(find.byType(ReaderPage), findsNothing);
    expect(find.text('缓存已失效，请重新下载'), findsOneWidget);
    expect(find.byKey(const ValueKey('cached-book:cached:')), findsNothing);
  });

  testWidgets(
    'a missing start triggers reconciliation before opening the repaired entry',
    (tester) async {
      await tester.runAsync(seed);
      final previous = library.snapshot.entries.single;
      library.replace(
        CachedLibrarySnapshot([
          CachedContent(
            item: previous.item,
            chapters: previous.chapters,
            cachedIds: {'missing', 'available'},
            bytes: 128,
          ),
        ]),
      );
      await pumpReaderWidget(
        tester,
        MaterialApp(home: CachedLibraryPage(library: library)),
      );
      await pumpReaderAndSettle(tester);
      // A file disappeared without a notification. Only a scan sees the repair.
      library.snapshot = CachedLibrarySnapshot([previous]);
      await tester.tap(find.byKey(const ValueKey('cached-book:cached:')));
      await settle(tester);
      expect(novels.checkedIds, {'missing', 'available'});
      expect(library.loads, 2);
      final reader = tester.widget<ReaderPage>(find.byType(ReaderPage));
      expect(reader.localOnly, isTrue);
      expect(reader.startIndex, 1);
      expect(find.textContaining('这是一段本地缓存的小说正文。'), findsWidgets);
    },
  );

  testWidgets('a partial inventory is reconciled before opening a book', (
    tester,
  ) async {
    await tester.runAsync(seed);
    library.replace(
      CachedLibrarySnapshot(library.snapshot.entries, failedKinds: {'漫画'}),
    );
    await pumpReaderWidget(
      tester,
      MaterialApp(home: CachedLibraryPage(library: library)),
    );
    await pumpReaderAndSettle(tester);
    library.snapshot = const CachedLibrarySnapshot([]);
    await tester.tap(find.byKey(const ValueKey('cached-book:cached:')));
    await pumpReaderAndSettle(tester);
    expect(novels.checkedBook, isNull);
    expect(library.loads, 2);
    expect(find.byType(ReaderPage), findsNothing);
    expect(find.text('缓存已失效，请重新下载'), findsOneWidget);
  });

  for (final kind in ['video', 'manju']) {
    testWidgets('墨水屏下点击 $kind 缓存不重扫，恢复后打开原播放器和对应集号', (tester) async {
      final observer = _CaptureEntry();
      library.replace(
        CachedLibrarySnapshot([
          CachedContent(
            item: MediaItem(
              id: 'series',
              title: '离线剧集',
              cover: '',
              author: '',
              badge: '',
              ep: '',
              kind: kind,
            ),
            chapters: [
              Chapter(itemId: 'missing', title: '第一集', volumeName: ''),
              Chapter(itemId: 'cached', title: '第二集', volumeName: ''),
            ],
            cachedIds: {'cached'},
            bytes: 16,
          ),
        ]),
      );
      await pumpReaderWidget(tester, app(classic: false, observer: observer));
      await settle(tester);
      await tester.tap(find.text('已缓存'));
      await settle(tester);
      addTearDown(() => einkModeNotifier.value = false);
      einkModeNotifier.value = true;
      await settle(tester);
      final scans = library.loads;
      await tester.tap(find.byKey(ValueKey('cached-$kind:series:')));
      await settle(tester);
      expect(observer.entry, isNull);
      expect(library.loads, scans);
      expect(find.text(DramaFeaturePreferences.hiddenReason), findsOneWidget);
      einkModeNotifier.value = false;
      await settle(tester);
      await tester.tap(find.byKey(ValueKey('cached-$kind:series:')));
      await settle(tester);
      final page = observer.entry as PlayerPage;
      expect(page.kind, kind);
      expect(page.startIndex, 1);
      expect(page.eps[page.startIndex].itemId, 'cached');
      expect(page.store, same(library.videos));
      await pumpReaderWidget(tester, const SizedBox.shrink());
    });
  }

  for (final scenario in [
    (id: 'last', kind: 'manga', expected: 2),
    (id: 'missing', kind: 'manga', expected: 1),
    (id: 'last', kind: 'book', expected: 1),
  ]) {
    testWidgets('已缓存漫画按章节 ID 续读或回退 ${scenario.kind}/${scenario.id}', (
      tester,
    ) async {
      library.replace(
        CachedLibrarySnapshot([
          CachedContent(
            item: MediaItem(
              id: 'comic',
              title: '离线漫画',
              cover: '',
              author: '',
              badge: '',
              ep: '',
              kind: 'manga',
            ),
            chapters: [
              for (final id in ['missing', 'first', 'last'])
                Chapter(itemId: id, title: id, volumeName: ''),
            ],
            cachedIds: {'first', 'last'},
            bytes: 20,
          ),
        ]),
      );
      final observer = _CaptureEntry();
      final store = MemoryReaderStore(
        entry: {
          'id': 'manga:comic',
          'kind': scenario.kind,
          'chapterId': scenario.id,
          'episode': 0,
          'positionUnit': 'comic-page',
          'position': 1.5,
        },
      );
      await pumpReaderWidget(
        tester,
        app(classic: false, observer: observer, store: store),
      );
      await settle(tester);
      await tester.tap(find.text('已缓存'));
      await settle(tester);
      await tester.tap(
        find.byKey(ValueKey('cached-${library.snapshot.entries.single.key}')),
      );
      await settle(tester);
      final page = observer.entry as ComicReaderPage;
      expect(page.offlineOnly, isTrue);
      expect(page.startIndex, scenario.expected);
      expect(page.readerStore, same(store));
      await pumpReaderWidget(tester, const SizedBox.shrink());
    });
  }
  for (final scenario in [
    (id: 'b', tone: 'voice', resume: true),
    (id: 'b', tone: 'another', resume: false),
    (id: 'missing', tone: 'voice', resume: false),
  ]) {
    testWidgets(
      'cached audio checks chapter ${scenario.id} and tone ${scenario.tone}',
      (tester) async {
        library.replace(
          CachedLibrarySnapshot([
            CachedContent(
              item: MediaItem(
                id: 'sound',
                title: '有声书',
                cover: '',
                author: '',
                badge: '',
                ep: '',
                kind: 'audio',
              ),
              chapters: [
                for (final id in ['a', 'b', 'missing'])
                  Chapter(itemId: id, title: id, volumeName: ''),
              ],
              cachedIds: {'a', 'b'},
              bytes: 4,
              toneId: 'voice',
            ),
          ]),
        );
        final observer = _CaptureEntry();
        await pumpReaderWidget(
          tester,
          app(
            classic: false,
            observer: observer,
            store: MemoryReaderStore(
              entry: {
                'id': 'audio:sound',
                'kind': 'audio',
                'chapterId': scenario.id,
                'toneId': scenario.tone,
                'position': 37.5,
              },
            ),
          ),
        );
        await settle(tester);
        await tester.tap(find.text('已缓存'));
        await settle(tester);
        await tester.tap(
          find.byKey(const ValueKey('cached-audio:sound:voice')),
        );
        await settle(tester);
        final page = observer.entry as AudioPage;
        expect(page.startIndex, scenario.resume ? 1 : 0);
        expect(page.resumeSession, scenario.resume);
        expect(page.resumePausedSession, scenario.resume);
        expect(page.sourceLoaderToneId, 'voice');
        await pumpReaderWidget(tester, const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'audio opens the original player with local-only source and saved tone',
    (tester) async {
      final file = File('${root.path}/audio.m4a');
      await tester.runAsync(() async {
        await file.writeAsBytes([1, 2, 3, 4]);
        await audio.saveChapter(
          CachedAudioChapter(
            bookId: 'sound',
            itemId: 'cached-audio',
            toneId: 'tone-a',
            title: '第二章',
            index: 1,
            keyHex: '',
            bytes: 4,
            filePath: file.path,
            cachedAt: 1,
          ),
        );
      });
      library.replace(
        CachedLibrarySnapshot([
          CachedContent(
            item: MediaItem(
              id: 'sound',
              title: '离线听书',
              cover: '',
              author: '',
              badge: '',
              ep: '',
              kind: 'audio',
            ),
            chapters: [
              Chapter(itemId: 'missing', title: '第一章', volumeName: ''),
              Chapter(itemId: 'cached-audio', title: '第二章', volumeName: ''),
            ],
            cachedIds: {'cached-audio'},
            bytes: 4,
            toneId: 'tone-a',
          ),
        ]),
      );
      final observer = _CaptureEntry();
      await pumpReaderWidget(tester, app(classic: false, observer: observer));
      await settle(tester);
      await tester.tap(find.text('已缓存'));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('cached-audio:sound:tone-a')));
      await settle(tester);
      final page = observer.entry as AudioPage;
      expect(page.startIndex, 1);
      expect(page.initialToneId, 'tone-a');
      expect(page.downloadStore, same(audio));
      expect(await page.voicesLoader!(), isEmpty);
      final source = await tester.runAsync(
        () => page.sourceLoader!('cached-audio', toneId: 'other-tone'),
      );
      expect(source!.toneId, 'tone-a');
      expect(Uri.parse(source.url), file.uri);
      await tester.runAsync(() async {
        await file.writeAsBytes([1]);
        await expectLater(page.sourceLoader!('cached-audio'), throwsStateError);
        await file.delete();
        await expectLater(page.sourceLoader!('cached-audio'), throwsStateError);
        await expectLater(page.sourceLoader!('missing'), throwsStateError);
        // The download key contains only the chapter and tone; the cache
        // may have been replaced by another book after this snapshot.
        await file.writeAsBytes([1, 2, 3, 4]);
        await audio.saveChapter(
          CachedAudioChapter(
            bookId: 'other',
            itemId: 'cached-audio',
            toneId: 'tone-a',
            title: '另一本书',
            index: 1,
            keyHex: '',
            bytes: 4,
            filePath: file.path,
            cachedAt: 2,
          ),
        );
        await expectLater(page.sourceLoader!('cached-audio'), throwsStateError);
      });
      await pumpReaderWidget(tester, const SizedBox.shrink());
    },
  );

  testWidgets('cache tab stays selected when the drama feature is toggled', (
    tester,
  ) async {
    await pumpReaderWidget(tester, app(classic: false));
    await settle(tester);
    await tester.tap(find.text('已缓存'));
    await settle(tester);
    DramaFeaturePreferences.instance.enabled.value = false;
    await settle(tester);
    expect(find.text('收藏'), findsNothing);
    expect(find.text('暂无已缓存内容'), findsOneWidget);
    DramaFeaturePreferences.instance.enabled.value = true;
    await settle(tester);
    expect(find.text('收藏'), findsOneWidget);
    expect(find.text('暂无已缓存内容'), findsOneWidget);
    await pumpReaderWidget(tester, const SizedBox.shrink());
  });

  testWidgets('kept-alive classic cache tab scans only when visible', (
    tester,
  ) async {
    await pumpReaderWidget(tester, app(classic: true));
    await settle(tester);
    await tester.tap(find.byKey(const Key('shelf-cached-books-button')));
    await settle(tester);
    await tester.ensureVisible(find.text('浏览历史'));
    await tester.tap(find.text('浏览历史'));
    await settle(tester);
    final loads = library.loads;
    library.replace(const CachedLibrarySnapshot([]));
    await settle(tester);
    expect(library.loads, loads);
    await tester.ensureVisible(find.text('已缓存'));
    await tester.tap(find.text('已缓存'));
    await settle(tester);
    expect(library.loads, greaterThan(loads));
    await pumpReaderWidget(tester, const SizedBox.shrink());
  });
}

// Storage reconciliation has real-file coverage in cached_library_test. Keep
// widget navigation in the fake clock, without scheduling disk flushes there.
class _WidgetCachedLibrary extends CachedLibrary {
  _WidgetCachedLibrary(ChapterCacheStore novels, HiveAudioDownloadStore audio)
    : super(novels: novels, audio: audio, videos: MemoryDramaDownloadStore());

  CachedLibrarySnapshot snapshot = const CachedLibrarySnapshot([]);
  int loads = 0;
  Future<void>? waitForLoad;
  final ValueNotifier<int> _changes = ValueNotifier<int>(0);
  @override
  Listenable get changes => _changes;

  void replace(CachedLibrarySnapshot value) {
    snapshot = value;
    _changes.value++;
  }

  @override
  Future<CachedLibrarySnapshot> load() async {
    loads++;
    if (waitForLoad != null) await waitForLoad;
    return snapshot;
  }

  @override
  Future<void> remove(CachedContent entry) async => replace(
    CachedLibrarySnapshot(
      snapshot.entries.where((e) => e.key != entry.key).toList(),
    ),
  );
}

class _WidgetChapterCache extends ChapterCacheStore {
  final memory = MemoryChapterCache();
  Future<({CachedBook book, int index})?>? start;
  String? checkedBook;
  Set<String>? checkedIds;
  int idLookups = 0;

  int verifications = 0;

  @override
  Future<({CachedBook book, int index})?> verifiedBookStart(
    String bookId, {
    required Set<String> expectedIds,
    required bool reversed,
  }) async {
    verifications++;
    checkedBook = bookId;
    checkedIds = expectedIds;
    return start;
  }

  @override
  Future<String?> read({required String bookId, required String chapterId}) =>
      memory.read(bookId: bookId, chapterId: chapterId);

  @override
  Future<void> write({
    required String bookId,
    required String chapterId,
    required String title,
    required String text,
    bool pinned = false,
  }) => memory.write(
    bookId: bookId,
    chapterId: chapterId,
    title: title,
    text: text,
    pinned: pinned,
  );

  @override
  Future<void> saveBook(CachedBook book) => memory.saveBook(book);

  @override
  Future<Set<String>> cachedChapterIds(String bookId) {
    idLookups++;
    return memory.cachedChapterIds(bookId);
  }

  @override
  Future<CachedBook?> cachedBook(String bookId) => memory.cachedBook(bookId);

  @override
  Future<CachedBook?> savedCatalogue(String bookId) =>
      memory.savedCatalogue(bookId);
}

// Capture the route's real destination without starting a native media plugin
// in this navigation fixture. Playback itself has existing player coverage.
class _CaptureEntry extends NavigatorObserver {
  Widget? entry;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute == null || route is! MaterialPageRoute) return;
    entry = route.builder(navigator!.context);
    scheduleMicrotask(() => navigator!.pop());
  }
}
