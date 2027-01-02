import 'dart:async';
import 'dart:convert';

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fqapp/models/chapter_ideas.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/models/text_replacement_rule.dart';
import 'package:fqapp/pages/reader_page.dart';
import 'package:fqapp/services/chapter_text_formatter.dart';
import 'package:fqapp/services/reader_preferences.dart';
import 'package:fqapp/services/reader_underline_store.dart';
import 'package:fqapp/services/text_replacement_store.dart';
import 'package:fqapp/widgets/reader/reader_configurable_tips.dart';
import 'package:fqapp/widgets/reader/reader_page_curl.dart';
import 'package:fqapp/widgets/reader/reader_page_ripple.dart';
import 'package:fqapp/widgets/reader/reader_paged_view.dart';
import 'package:fqapp/widgets/reader/reader_status_bar.dart';
import 'support/fakes.dart';
import 'support/pump_until.dart';
import 'support/reader_settings_nav.dart';

class _DelayedUnderlines extends ReaderUnderlineStore {
  final ready = Completer<void>();

  @override
  Future<Map<String, ReaderUnderline>> load(
    String bookId,
    String chapterId,
  ) async {
    if (chapterId != 'c-2') return {};
    await ready.future;
    final mark = ReaderUnderline(
      bookId: bookId,
      chapterId: chapterId,
      paraIndex: 2,
      blockIndex: 2,
      text: '第二章的第2段，山中的回信。',
    );
    return {mark.key: mark};
  }

  @override
  Future<List<ReaderRangeUnderline>> loadRanges(
    String bookId,
    String chapterId,
  ) async => [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('fqapp/reader');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    messenger.setMockMethodCallHandler(channel, (_) async => null);
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  const screenSize = Size(400, 800);
  const safePadding = EdgeInsets.only(top: 32, bottom: 24);
  final fullRect = Offset.zero & screenSize;
  const screenKey = ValueKey('reader-test-screen');
  final overlayFinder = find.byKey(
    const ValueKey('reader-full-page-turn-overlay'),
  );
  final surfaceFinder = find.byKey(const ValueKey('reader-page-surface'));

  Future<void> pumpFullPageReader(
    WidgetTester tester, {
    required ReaderPageTurnStyle style,
    Size size = screenSize,
    int chapterCount = 2,
    int paragraphsPerChapter = 60,
    Map<String, Object> preferences = const {},
    ChapterTextLoader? chapterLoader,
    ChapterIdeasLoader? ideasLoader,
    ReaderUnderlineStore? underlineStore,
    MemoryChapterCache? chapterCache,
    List<TextReplacementRule> rules = const [],
    bool disableAnimations = false,
  }) async {
    if (disableAnimations) {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
    }
    SharedPreferences.setMockInitialValues({
      'reader_page_mode': 'paged',
      'reader_page_turn_style': style.name,
      'reader_info_mode': 'detailed',
      'reader_show_reading_info': true,
      ...preferences,
    });
    final replacements = TextReplacementStore();
    if (rules.isNotEmpty) {
      await replacements.save(enabled: true, rules: rules);
    }
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final chapters = [
      for (var i = 0; i < chapterCount; i++)
        Chapter(
          itemId: 'c-${i + 1}',
          title: '第${i + 1}章 山中来信',
          volumeName: '正文',
        ),
    ];
    await pumpReaderWidget(
      tester,
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(padding: safePadding, viewPadding: safePadding),
          child: RepaintBoundary(key: screenKey, child: child),
        ),
        home: ReaderPage(
          bookId: 'full-page-turn-test',
          title: '整页翻页测试',
          chapters: chapters,
          startIndex: 0,
          readerStore: MemoryReaderStore(),
          chapterCache: chapterCache ?? MemoryChapterCache(),
          ideasLoader: ideasLoader,
          underlineStore: underlineStore,
          replacementStore: replacements,
          chapterLoader:
              chapterLoader ??
              (chapter) async => List.generate(
                paragraphsPerChapter,
                // Different line lengths distinguish chapters even in the test font.
                (index) => chapter.itemId == 'c-2'
                    ? '${chapter.title} 第$index段：雨停了。'
                    : '${chapter.title} 第$index段：清晨的风从窗边吹来，带着山间草木的清香，林舟推开木窗望向远山。',
              ).join('\n\n'),
        ),
      ),
    );
    await pumpReaderAndSettle(tester);
  }

  for (final style in [
    ReaderPageTurnStyle.slide,
    ReaderPageTurnStyle.cover,
    ReaderPageTurnStyle.curl,
  ]) {
    testWidgets('${style.label}自定义页眉与状态栏共存时双向跨章保持安全区', (tester) async {
      await pumpFullPageReader(
        tester,
        style: style,
        size: const Size(800, 400),
        paragraphsPerChapter: 2,
        preferences: {
          'reader_show_system_status_bar': true,
          'reader_style_v1': jsonEncode(readerChapterTipsPreset),
        },
      );
      final body = tester.getRect(surfaceFinder);
      final header = find.byWidgetPredicate(
        (w) => w is ReaderConfigurableTips && w.header,
      );
      for (final direction in [1, -1]) {
        final turn = tester
            .state<ReaderPagedViewState>(find.byType(ReaderPagedView))
            .turnPage(direction);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        for (final chapter in [0, 1]) {
          final sheet = find
              .descendant(
                of: overlayFinder,
                matching: find.byWidgetPredicate(
                  (w) =>
                      w is ReaderConfigurableTips &&
                      w.header &&
                      w.chapterIndex == chapter,
                ),
              )
              .first;
          expect(tester.getRect(sheet).top, safePadding.top);
          expect(tester.getRect(sheet).bottom, body.top);
        }
        await pumpReaderAndSettle(tester);
        await turn;
        expect(overlayFinder, findsNothing);
        expect(
          tester.widget<ReaderConfigurableTips>(header).chapterIndex,
          direction == 1 ? 1 : 0,
        );
        expect(tester.getRect(surfaceFinder), body);
      }
    });

    testWidgets('${style.label}翻页前后和动画中自定义页眉都在状态栏下方', (tester) async {
      await pumpFullPageReader(
        tester,
        style: style,
        preferences: {
          'reader_show_system_status_bar': true,
          'reader_style_v1': jsonEncode(readerChapterTipsPreset),
        },
      );
      final header = find.byWidgetPredicate(
        (w) => w is ReaderConfigurableTips && w.header,
      );
      final body = tester.getRect(surfaceFinder);
      expect(tester.getRect(header).top, safePadding.top);
      expect(body.top, tester.getRect(header).bottom);
      final gesture = await tester.startGesture(
        body.centerRight - const Offset(20, 0),
      );
      await gesture.moveBy(const Offset(-40, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(-120, 0));
      await tester.pump();
      // The curl also paints a reflected copy of the outgoing sheet on
      // the back. Check the front of each page by its logical index.
      for (final index in [0, 1]) {
        final sheet = find
            .descendant(
              of: overlayFinder,
              matching: find.byWidgetPredicate(
                (w) =>
                    w is ReaderConfigurableTips &&
                    w.header &&
                    w.pageIndex == index,
              ),
            )
            .first;
        expect(tester.getRect(sheet).top, safePadding.top);
        expect(tester.getRect(sheet).bottom, body.top);
      }
      await gesture.cancel();
      await pumpReaderAndSettle(tester);
      expect(overlayFinder, findsNothing);
      expect(
        tester.widget<ReaderPagedView>(find.byType(ReaderPagedView)).pageIndex,
        0,
      );
      expect(tester.getRect(header).top, safePadding.top);
      expect(tester.getRect(surfaceFinder), body);
      final retry = await tester.startGesture(
        body.centerRight - const Offset(20, 0),
      );
      await retry.moveBy(const Offset(-40, 0));
      await tester.pump();
      await retry.moveBy(const Offset(-270, 0));
      await retry.up();
      await pumpReaderAndSettle(tester);
      expect(overlayFinder, findsNothing);
      expect(tester.getRect(surfaceFinder), body);
      expect(tester.getRect(header).top, safePadding.top);
      expect(
        tester.widget<ReaderPagedView>(find.byType(ReaderPagedView)).pageIndex,
        1,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('仿真翻页将页眉、正文与页脚整页一起卷动，结束后恢复单状态栏', (tester) async {
    await pumpFullPageReader(tester, style: ReaderPageTurnStyle.curl);

    final bodyRect = tester.getRect(surfaceFinder);
    expect(bodyRect.top, greaterThan(safePadding.top));
    expect(bodyRect.bottom, lessThan(screenSize.height - safePadding.bottom));
    expect(overlayFinder, findsNothing);
    expect(find.byType(ReaderStatusBar), findsOneWidget);

    final gesture = await tester.startGesture(bodyRect.center);
    await gesture.moveBy(const Offset(-40, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-120, 0));
    await tester.pump();

    expect(overlayFinder, findsOneWidget);
    expect(tester.getRect(overlayFinder), fullRect);
    final curlFinder = find.descendant(
      of: overlayFinder,
      matching: find.byType(ReaderPageCurl),
    );
    expect(curlFinder, findsOneWidget);
    expect(tester.getRect(curlFinder), fullRect);

    final overlayStatusBars = tester
        .widgetList<ReaderStatusBar>(
          find.descendant(
            of: overlayFinder,
            matching: find.byType(ReaderStatusBar),
          ),
        )
        .toList();
    expect(overlayStatusBars.map((bar) => bar.pageIndex), containsAll([0, 1]));
    expect(
      find.descendant(of: overlayFinder, matching: find.text('整页翻页测试')),
      findsWidgets,
    );

    await gesture.up();
    await pumpReaderAndSettle(tester);

    expect(overlayFinder, findsNothing);
    expect(find.byType(ReaderPageCurl), findsNothing);
    final settledStatus = tester.widget<ReaderStatusBar>(
      find.byType(ReaderStatusBar),
    );
    expect(settledStatus.pageIndex, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('覆盖翻页时旧页含页眉页脚一起移开，露出静止的新页', (tester) async {
    await pumpFullPageReader(tester, style: ReaderPageTurnStyle.cover);

    final bodyRect = tester.getRect(surfaceFinder);
    expect(overlayFinder, findsNothing);

    final gesture = await tester.startGesture(
      bodyRect.centerRight - const Offset(20, 0),
    );
    await gesture.moveBy(const Offset(-160, 0));
    await tester.pump();

    expect(overlayFinder, findsOneWidget);
    expect(tester.getRect(overlayFinder), fullRect);

    final bars = find.descendant(
      of: overlayFinder,
      matching: find.byType(ReaderStatusBar),
    );
    expect(bars, findsNWidgets(2));
    final outgoingRect = tester.getRect(bars.at(0));
    final incomingRect = tester.getRect(bars.at(1));
    expect(tester.widget<ReaderStatusBar>(bars.at(0)).pageIndex, 0);
    expect(tester.widget<ReaderStatusBar>(bars.at(1)).pageIndex, 1);
    expect(outgoingRect.left, closeTo(-160, 1.0));
    expect(incomingRect.left, closeTo(0, 1.0));

    final headers = find.descendant(
      of: overlayFinder,
      matching: find.text('整页翻页测试'),
    );
    expect(headers, findsNWidgets(2));
    expect(tester.getTopLeft(headers.at(0)).dx, closeTo(20 - 160, 1.0));
    expect(tester.getTopLeft(headers.at(1)).dx, closeTo(20, 1.0));

    await gesture.moveBy(const Offset(-160, 0));
    await gesture.up();
    await pumpReaderAndSettle(tester);

    expect(overlayFinder, findsNothing);
    expect(
      tester.widget<ReaderStatusBar>(find.byType(ReaderStatusBar)).pageIndex,
      1,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('平移翻页时新旧两页的页眉、正文与页脚同步水平平移', (tester) async {
    await pumpFullPageReader(tester, style: ReaderPageTurnStyle.slide);

    final bodyRect = tester.getRect(surfaceFinder);
    expect(overlayFinder, findsNothing);

    final gesture = await tester.startGesture(
      bodyRect.centerRight - const Offset(20, 0),
    );
    await gesture.moveBy(const Offset(-160, 0));
    await tester.pump();

    expect(overlayFinder, findsOneWidget);
    expect(tester.getRect(overlayFinder), fullRect);

    final bars = find.descendant(
      of: overlayFinder,
      matching: find.byType(ReaderStatusBar),
    );
    expect(bars, findsNWidgets(2));
    final outgoingRect = tester.getRect(bars.at(0));
    final incomingRect = tester.getRect(bars.at(1));
    expect(tester.widget<ReaderStatusBar>(bars.at(0)).pageIndex, 0);
    expect(tester.widget<ReaderStatusBar>(bars.at(1)).pageIndex, 1);
    expect(outgoingRect.left, closeTo(-160, 4.0));
    expect(incomingRect.left, closeTo(screenSize.width - 160, 4.0));

    final headers = find.descendant(
      of: overlayFinder,
      matching: find.text('整页翻页测试'),
    );
    expect(headers, findsNWidgets(2));
    expect(tester.getTopLeft(headers.at(0)).dx, closeTo(-160 + 20, 4.0));
    expect(
      tester.getTopLeft(headers.at(1)).dx,
      closeTo(screenSize.width - 160 + 20, 4.0),
    );

    await gesture.moveBy(const Offset(-160, 0));
    await gesture.up();
    await pumpReaderAndSettle(tester);

    expect(overlayFinder, findsNothing);
    expect(
      tester.widget<ReaderStatusBar>(find.byType(ReaderStatusBar)).pageIndex,
      1,
    );
    expect(tester.takeException(), isNull);
  });

  for (final style in ReaderPageTurnStyle.values) {
    if (style == ReaderPageTurnStyle.none) continue;
    testWidgets('系统关闭动画时${style.label}双向跨章首帧保留旧页', (tester) async {
      if (style.usesPageShader) {
        await tester.runAsync(() => ReaderPageRipple.preload(style));
      }
      await pumpFullPageReader(
        tester,
        style: style,
        paragraphsPerChapter: 2,
        disableAnimations: true,
      );
      final screen = find.byKey(screenKey);
      final pager = find.byType(ReaderPagedView);
      final status = find.byType(ReaderStatusBar);
      for (final direction in [1, -1]) {
        final before = tester
            .renderObject<RenderRepaintBoundary>(screen)
            .toImageSync();
        addTearDown(before.dispose);
        final oldIndex = tester.widget<ReaderStatusBar>(status).chapterIndex;
        final turn = tester
            .state<ReaderPagedViewState>(pager)
            .turnPage(direction);
        // Check the frame before the pager's post-frame notification reaches
        // the full-page overlay. The next pump already paints the animation.
        await tester.pump();
        final incoming = tester.widget<ReaderPagedView>(pager);
        expect(incoming.chapterTurn?.direction, direction);
        expect(overlayFinder, findsOneWidget);
        expect(tester.getRect(overlayFinder), fullRect);
        await expectLater(screen, matchesReferenceImage(before));

        await tester.pump(const Duration(milliseconds: 80));
        expect(overlayFinder, findsOneWidget);
        final active = incoming.fullPageTurnController?.state;
        expect(active, isA<ReaderFullPageChapterTurn>());
        expect((active as ReaderFullPageChapterTurn).style, style);
        // Shader snapshots finish on the raster thread outside the fake clock.
        if (style.usesPageShader) {
          var paintedShader = false;
          for (
            var frame = 0;
            frame < 180 && overlayFinder.evaluate().isNotEmpty;
            frame++
          ) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump(const Duration(milliseconds: 50));
            if (active.animation.value > 0 && active.animation.value < 1) {
              // A failed shader capture still completes via FadeTransition.
              tester.element(find.byType(ReaderPageRipple)).visitChildElements((
                child,
              ) {
                if (child.widget is CustomPaint) paintedShader = true;
              });
            }
          }
          expect(paintedShader, isTrue, reason: '${style.label} 应实际绘制着色器');
        }
        await pumpReaderAndSettle(tester);
        await turn;
        expect(overlayFinder, findsNothing);
        expect(
          tester.widget<ReaderStatusBar>(status).chapterIndex,
          oldIndex + direction,
        );
      }
    });
  }

  testWidgets('跨章等待加载期间和新章首帧都保留完整旧页', (tester) async {
    final next = Completer<String>();
    await pumpFullPageReader(
      tester,
      style: ReaderPageTurnStyle.curl,
      disableAnimations: true,
      chapterLoader: (chapter) async =>
          chapter.itemId == 'c-1' ? '第一章的末页。' : next.future,
    );
    final screen = find.byKey(screenKey);
    final before = tester
        .renderObject<RenderRepaintBoundary>(screen)
        .toImageSync();
    addTearDown(before.dispose);
    final pager = find.byType(ReaderPagedView);
    final turn = tester.state<ReaderPagedViewState>(pager).turnPage(1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(pager, findsNothing);
    await expectLater(screen, matchesReferenceImage(before));

    next.complete('第二章的正文终于加载完成了。');
    // Stop on the first frame that mounts the incoming pager.
    await pumpUntilFound(tester, pager);
    expect(tester.widget<ReaderPagedView>(pager).chapterTurn?.direction, 1);
    await expectLater(screen, matchesReferenceImage(before));
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.byType(ReaderPageCurl), findsOneWidget);
    await pumpReaderAndSettle(tester);
    await turn;
    expect(overlayFinder, findsNothing);
    expect(find.textContaining('第二章的正文终于加载完成了'), findsOneWidget);
  });

  testWidgets('负亮度下跨章慢加载的等待帧与翻页前保持一致', (tester) async {
    final next = Completer<String>();
    await pumpFullPageReader(
      tester,
      style: ReaderPageTurnStyle.curl,
      preferences: const {'reader_negative_brightness': 0.45},
      chapterLoader: (chapter) async =>
          chapter.itemId == 'c-1' ? '第一章的末页。' : next.future,
    );
    final screen = find.byKey(screenKey);
    final before = tester
        .renderObject<RenderRepaintBoundary>(screen)
        .toImageSync();
    addTearDown(before.dispose);
    final pager = find.byType(ReaderPagedView);
    final turn = tester.state<ReaderPagedViewState>(pager).turnPage(1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(pager, findsNothing);
    await expectLater(screen, matchesReferenceImage(before));
    next.complete('第二章的正文。');
    await pumpUntilFound(tester, pager);
    await expectLater(screen, matchesReferenceImage(before));
    await pumpReaderAndSettle(tester);
    await turn;
    expect(overlayFinder, findsNothing);
  });

  testWidgets('跨章动画中刷新长章缓存不卸载分页器或重播旧页', (tester) async {
    final cache = MemoryChapterCache();
    cache.content['full-page-turn-test'] = {'c-2': '第二章的旧缓存。'};
    final refresh = Completer<String>();
    await pumpFullPageReader(
      tester,
      style: ReaderPageTurnStyle.curl,
      preferences: const {'reader_neighbor_chapter_prefetch_count': 0},
      chapterCache: cache,
      chapterLoader: (chapter) async =>
          chapter.itemId == 'c-1' ? '第一章的末页。' : refresh.future,
    );
    final pager = find.byType(ReaderPagedView);
    final turn = tester.state<ReaderPagedViewState>(pager).turnPage(1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final incoming = tester.state<ReaderPagedViewState>(pager);
    final controller = tester
        .widget<ReaderPagedView>(pager)
        .fullPageTurnController!;
    final animation = (controller.state as ReaderFullPageChapterTurn).animation;
    final before = animation.value;
    expect(before, inExclusiveRange(0, 1));
    refresh.complete('第二章刷新的新正文。\n${'山中的回信，正在分片排版。\n' * 1800}');
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.state<ReaderPagedViewState>(pager), same(incoming));
    expect(animation.value, greaterThan(before));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(overlayFinder, findsNothing);
    expect(pager, findsOneWidget);
    await pumpReaderAndSettle(tester);
    await turn;
    expect(tester.state<ReaderPagedViewState>(pager), same(incoming));
    expect(find.textContaining('第二章刷新的新正文'), findsOneWidget);
    expect(overlayFinder, findsNothing);
  });

  testWidgets('跨章连翻遇到延迟段评和划线时保留排队操作', (tester) async {
    final ideas = Completer<ChapterIdeas>();
    final underlines = _DelayedUnderlines();
    await pumpFullPageReader(
      tester,
      style: ReaderPageTurnStyle.curl,
      preferences: const {'reader_neighbor_chapter_prefetch_count': 0},
      chapterLoader: (chapter) async => chapter.itemId == 'c-1'
          ? '第一章的末页。'
          : parseChapterContent(
              List.generate(
                60,
                (i) => '<p idx="$i">第二章的第$i段，山中的回信。</p>',
              ).join(),
            ).toCacheText(),
      ideasLoader: (id) async =>
          id == 'c-1' ? ChapterIdeas.empty : ideas.future,
      underlineStore: underlines,
    );
    final pager = find.byType(ReaderPagedView);
    final state = tester.state<ReaderPagedViewState>(pager);
    final turn = state.turnPage(1);
    unawaited(state.turnPage(1));
    await tester.pump();
    await pumpUntilFound(tester, pager);
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.state<ReaderPagedViewState>(pager).pendingTurnDirections, [
      1,
    ]);
    ideas.complete(
      const ChapterIdeas(paragraphs: [ParagraphIdeas(paraIndex: 1, count: 17)]),
    );
    underlines.ready.complete();
    await pumpReaderAndSettle(tester);
    await turn;
    expect(tester.takeException(), isNull);
    final current = tester.widget<ReaderPagedView>(pager);
    expect(current.pageIndex, 1);
    expect(
      current.layout.blocks.any((block) => block.bubbleCount == 17),
      isTrue,
    );
    expect(
      current.layout.blocks.any(
        (block) => block.paraIndex == 2 && block.underlined,
      ),
      isTrue,
    );
    expect(overlayFinder, findsNothing);
  });

  testWidgets('跨章分片排版中刷新缓存后自动恢复并显示新正文', (tester) async {
    final cache = MemoryChapterCache();
    // Legacy plain-text caches trigger an illustration refresh after loading.
    cache.content['full-page-turn-test'] = {
      'c-2': List.filled(1800, '长章节正在分片排版，等待插图刷新。').join('\n'),
    };
    final refresh = Completer<String>();
    var refreshing = false;
    await pumpFullPageReader(
      tester,
      style: ReaderPageTurnStyle.curl,
      disableAnimations: true,
      preferences: const {'reader_neighbor_chapter_prefetch_count': 0},
      chapterCache: cache,
      chapterLoader: (chapter) async {
        if (chapter.itemId == 'c-1') return '第一章的末页。';
        refreshing = true;
        return refresh.future;
      },
    );
    final pager = find.byType(ReaderPagedView);
    final turn = tester.state<ReaderPagedViewState>(pager).turnPage(1);
    await pumpUntilFound(tester, overlayFinder);
    expect(overlayFinder, findsOneWidget);
    expect(pager, findsNothing);
    expect(refreshing, isTrue);

    refresh.complete('缓存刷新后的新正文。');
    await pumpUntilFound(tester, pager);
    expect(pager, findsOneWidget);
    expect(tester.widget<ReaderPagedView>(pager).chapterTurn?.direction, 1);
    await pumpReaderAndSettle(tester);
    await turn;
    expect(overlayFinder, findsNothing);
    expect(find.textContaining('缓存刷新后的新正文'), findsOneWidget);
  });

  testWidgets('跨章等待时切换滚动，再切回分页不会重播旧章动画', (tester) async {
    final next = Completer<String>();
    await pumpFullPageReader(
      tester,
      style: ReaderPageTurnStyle.curl,
      disableAnimations: true,
      chapterLoader: (chapter) async =>
          chapter.itemId == 'c-1' ? '第一章的末页。' : next.future,
    );
    final pager = find.byType(ReaderPagedView);
    final turn = tester.state<ReaderPagedViewState>(pager).turnPage(1);
    await tester.pump();
    expect(pager, findsNothing);
    await tester.tapAt(fullRect.center);
    await pumpReaderAndSettle(tester);
    await tester.tap(find.byKey(const ValueKey('reader-settings')));
    await pumpReaderAndSettle(tester);
    await openReaderSettingsCategory(tester, 'turn');
    // The settings sheet batches changes before previewing them in the reader.
    const previewDelay = Duration(milliseconds: 120);
    await tester.tap(find.byKey(const ValueKey('reader-mode-scroll')));
    await tester.pump(previewDelay);
    // Give joined scrolling enough height to keep chapter 2 at the top.
    next.complete('第二章的滚动正文。\n${'山中的回信。\n' * 60}');
    await pumpReaderAndSettle(tester);
    await turn;
    expect(pager, findsNothing);
    final status = find.byType(ReaderStatusBar);
    expect(tester.widget<ReaderStatusBar>(status).chapterIndex, 1);
    expect(find.textContaining('第二章的滚动正文'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('reader-turn-curl')));
    await tester.pump(previewDelay);
    await pumpUntilFound(tester, pager);
    expect(pager, findsOneWidget);
    expect(tester.widget<ReaderPagedView>(pager).chapterTurn, isNull);
    expect(overlayFinder, findsNothing);
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.byType(ReaderPageCurl), findsNothing);
    await closeReaderSettingsSheet(tester);
    await pumpReaderAndSettle(tester);
    expect(tester.widget<ReaderStatusBar>(status).chapterIndex, 1);
    expect(find.textContaining('第二章的滚动正文'), findsOneWidget);
  });

  testWidgets('跨章等待时启动滚动式自动阅读，停止后不重播旧章', (tester) async {
    final next = Completer<String>();
    await pumpFullPageReader(
      tester,
      style: ReaderPageTurnStyle.curl,
      preferences: const {
        'reader_auto_read_page_mode': 'scroll',
        'reader_scroll_chapter_mode': 'replace',
      },
      chapterLoader: (chapter) async =>
          chapter.itemId == 'c-1' ? '第一章的末页。' : next.future,
    );
    final pager = find.byType(ReaderPagedView);
    final turn = tester.state<ReaderPagedViewState>(pager).turnPage(1);
    await tester.pump();
    await tester.tapAt(fullRect.center);
    await pumpReaderAndSettle(tester);
    await tester.tap(find.byKey(const ValueKey('reader-classic-auto-entry')));
    await tester.pump();
    next.complete('第二章自动阅读。\n${'山中的回信。\n' * 60}');
    await pumpUntilFound(tester, find.textContaining('第二章自动阅读'));
    await turn;
    expect(find.textContaining('第二章自动阅读'), findsOneWidget);
    expect(pager, findsNothing);
    await tester.binding.handlePopRoute();
    await pumpUntilFound(tester, pager);
    expect(tester.widget<ReaderPagedView>(pager).chapterTurn, isNull);
    expect(overlayFinder, findsNothing);
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.byType(ReaderPageCurl), findsNothing);
    await pumpReaderAndSettle(tester);
    expect(find.textContaining('第二章自动阅读'), findsOneWidget);
  });

  for (final disabled in [false, true]) {
    testWidgets('替换清空新章时移除旧页，停用后恢复新章（系统关闭动画 $disabled）', (tester) async {
      const body = '这一章的正文会被清空。';
      await pumpFullPageReader(
        tester,
        style: ReaderPageTurnStyle.curl,
        disableAnimations: disabled,
        chapterLoader: (chapter) async =>
            chapter.itemId == 'c-1' ? '第一章的末页。' : body,
        rules: const [
          TextReplacementRule(id: 'empty', pattern: body, replacement: ''),
        ],
      );
      final pager = find.byType(ReaderPagedView);
      final turn = tester.state<ReaderPagedViewState>(pager).turnPage(1);
      await completeReaderIo(tester, () => turn);
      await pumpReaderAndSettle(tester);
      expect(find.text('本章正文已被替换规则清空'), findsOneWidget);
      expect(overlayFinder, findsNothing);
      expect(find.textContaining('第一章的末页'), findsNothing);

      await tester.tap(find.text('停用正文替换'));
      await pumpReaderAndSettle(tester);
      expect(tester.widget<ReaderPagedView>(pager).chapterTurn, isNull);
      expect(find.textContaining(body), findsOneWidget);
      expect(overlayFinder, findsNothing);
    });
  }

  for (final (label, style, preferences) in [
    ('无动画', ReaderPageTurnStyle.none, <String, Object>{}),
    (
      '立即翻页',
      ReaderPageTurnStyle.curl,
      <String, Object>{'reader_instant_swipe_turn': true},
    ),
    (
      '墨水屏纸色',
      ReaderPageTurnStyle.curl,
      <String, Object>{'reader_theme_preset': 'eink'},
    ),
  ]) {
    testWidgets('$label跨章首帧直接显示新页', (tester) async {
      await pumpFullPageReader(
        tester,
        style: style,
        paragraphsPerChapter: 2,
        preferences: preferences,
      );
      final pager = tester.state<ReaderPagedViewState>(
        find.byType(ReaderPagedView),
      );
      final turn = pager.turnPage(1);
      await tester.pump();
      expect(overlayFinder, findsNothing);
      expect(
        tester
            .widget<ReaderStatusBar>(find.byType(ReaderStatusBar))
            .chapterIndex,
        1,
      );
      await pumpReaderAndSettle(tester);
      await turn;
      expect(overlayFinder, findsNothing);
    });
  }

  testWidgets('跨章仿真翻页时旧章与新章页眉/页脚整页一起卷动', (tester) async {
    await pumpFullPageReader(
      tester,
      style: ReaderPageTurnStyle.curl,
      paragraphsPerChapter: 2,
    );

    final pager = tester.state<ReaderPagedViewState>(
      find.byType(ReaderPagedView),
    );
    unawaited(pager.turnPage(1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    expect(overlayFinder, findsOneWidget);
    expect(tester.getRect(overlayFinder), fullRect);
    final curlFinder = find.descendant(
      of: overlayFinder,
      matching: find.byType(ReaderPageCurl),
    );
    expect(curlFinder, findsOneWidget);
    expect(tester.getRect(curlFinder), fullRect);
    expect(
      find.descendant(of: overlayFinder, matching: find.text('第1章 山中来信')),
      findsWidgets,
    );
    // Header + chapter heading inside the incoming page both show the new title.
    expect(
      find.descendant(of: overlayFinder, matching: find.text('第2章 山中来信')),
      findsNWidgets(2),
    );
    final overlayStatusBars = tester
        .widgetList<ReaderStatusBar>(
          find.descendant(
            of: overlayFinder,
            matching: find.byType(ReaderStatusBar),
          ),
        )
        .toList();
    expect(
      overlayStatusBars.map((bar) => bar.chapterIndex),
      containsAll([0, 1]),
    );

    await pumpReaderAndSettle(tester);

    expect(overlayFinder, findsNothing);
    final settledStatus = tester.widget<ReaderStatusBar>(
      find.byType(ReaderStatusBar),
    );
    expect(settledStatus.chapterIndex, 1);
    expect(tester.takeException(), isNull);
  });
}
