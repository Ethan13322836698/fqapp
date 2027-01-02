import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fqapp/models/book_comment.dart';
import 'package:fqapp/models/chapter_ideas.dart';
import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/pages/reader_page.dart';
import 'package:fqapp/widgets/wenku/wenku_segments.dart';
import 'package:fqapp/services/app_theme.dart';
import 'package:fqapp/services/app_theme_style.dart';
import 'package:fqapp/services/chapter_text_formatter.dart';
import 'package:fqapp/services/reader_config_values.dart';
import 'package:fqapp/services/reader_menu_settings.dart';
import 'package:fqapp/services/reader_preferences.dart';
import 'package:fqapp/services/reader_tap_zones.dart';
import 'package:fqapp/services/text_replacement_store.dart';
import 'package:fqapp/widgets/app_ui/app_ui_scope.dart';
import 'package:fqapp/widgets/reader/reader_configurable_tips.dart';
import 'package:fqapp/widgets/reader/reader_paged_view.dart';
import 'package:fqapp/widgets/reader/settings/reader_settings_widgets.dart';
import 'package:fqapp/widgets/system_insets_scope.dart';
import 'support/fakes.dart';
import 'support/reader_settings_nav.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('fqapp/reader');
  final calls = <MethodCall>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    calls.clear();
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  List<bool> immersiveRequests() => calls
      .where((call) => call.method == 'setImmersive')
      .map((call) => call.arguments['enabled'] as bool)
      .toList();

  Future<void> openQuickSettings(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpReaderWidget(tester, MaterialApp(home: _reader()));
    await pumpReaderAndSettle(tester);
    await tester.tapAt(tester.getRect(_surface).center);
    await pumpReaderAndSettle(tester);
    await tester.tap(find.byKey(const ValueKey('reader-more-settings-entry')));
    await pumpReaderAndSettle(tester);
    expect(find.text('翻页与点击区域').hitTestable(), findsOneWidget);
  }

  for (final legacy in [null, false, true]) {
    testWidgets('导航栏默认可用，旧设置 $legacy 不再强制隐藏', (tester) async {
      SharedPreferences.setMockInitialValues({
        'reader_show_system_navigation_bar': ?legacy,
        'reader_show_system_status_bar': false,
      });
      await pumpReaderWidget(tester, MaterialApp(home: _reader()));
      await pumpReaderAndSettle(tester);
      final first = calls.singleWhere((call) => call.method == 'setImmersive');
      expect(first.arguments['showNavigationBar'], isTrue);
      expect(first.arguments['showStatusBar'], isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pumpReaderAndSettle(tester);
      final resumed = calls.lastWhere((call) => call.method == 'setImmersive');
      expect(resumed.arguments['enabled'], isTrue);
      expect(resumed.arguments['showNavigationBar'], isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  testWidgets('选择沉浸阅读后，打开菜单临时显示导航栏，收起后恢复偏好', (tester) async {
    await const ReaderPreferences(
      showSystemStatusBar: false,
      showSystemNavigationBar: false,
    ).save();
    await pumpReaderWidget(tester, MaterialApp(home: _reader()));
    await pumpReaderAndSettle(tester);

    for (final visible in [true, false]) {
      await tester.tapAt(tester.getRect(_surface).center);
      await pumpReaderAndSettle(tester);
      final latest = calls.lastWhere((call) => call.method == 'setImmersive');
      expect(latest.arguments['showNavigationBar'], visible);
      expect(latest.arguments['showStatusBar'], isFalse);
      expect((await ReaderPreferences.load()).showSystemNavigationBar, isFalse);
    }
    expect(
      calls
          .where((call) => call.method == 'setImmersive')
          .map((call) => call.arguments['showNavigationBar']),
      [false, true, false],
    );
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('沉浸模式从菜单进入目录不重复显隐导航栏，返回正文只隐藏一次', (tester) async {
    await const ReaderPreferences(showSystemNavigationBar: false).save();
    await pumpReaderWidget(tester, MaterialApp(home: _reader()));
    await pumpReaderAndSettle(tester);
    await tester.tapAt(tester.getRect(_surface).center);
    await pumpReaderAndSettle(tester);
    expect(
      calls
          .lastWhere((call) => call.method == 'setImmersive')
          .arguments['showNavigationBar'],
      isTrue,
    );
    calls.clear();
    await tester.tap(find.byKey(const ValueKey('reader-catalogue-entry')));
    await pumpReaderAndSettle(tester);
    expect(
      find.byKey(const ValueKey('reader-directory-scroll')),
      findsOneWidget,
    );
    expect(immersiveRequests(), isEmpty);
    await tester.binding.handlePopRoute();
    await pumpReaderAndSettle(tester);
    expect(immersiveRequests(), [true]);
    expect(
      calls
          .singleWhere((call) => call.method == 'setImmersive')
          .arguments['showNavigationBar'],
      isFalse,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  for (final (name, preferences, icons) in [
    ('日间', const ReaderPreferences(), Brightness.dark),
    (
      '夜间',
      const ReaderPreferences(themePreset: ReaderThemePreset.dark),
      Brightness.light,
    ),
    (
      '自定义深色纸张',
      const ReaderPreferences(customBackgroundColor: 0xff121212),
      Brightness.light,
    ),
  ]) {
    testWidgets('三键导航图标与$name背景保持对比', (tester) async {
      await preferences.save();
      await pumpReaderWidget(tester, MaterialApp(home: _reader()));
      await pumpReaderAndSettle(tester);
      final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
        find
            .ancestor(
              of: _surface,
              matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
            )
            .first,
      );
      final color = region.value.systemNavigationBarColor!;
      expect(color.computeLuminance() > 0.179, icons == Brightness.dark);
      expect(region.value.systemNavigationBarIconBrightness, icons);
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  testWidgets('沉浸模式直接打开全书搜索时导航栏保持可见，退出后恢复', (tester) async {
    await const ReaderPreferences(showSystemNavigationBar: false).save();
    await pumpReaderWidget(tester, MaterialApp(home: _reader()));
    await pumpReaderAndSettle(tester);
    await tester.tapAt(tester.getRect(_surface).center);
    await pumpReaderAndSettle(tester);
    calls.clear();
    await tester.tap(find.byKey(const ValueKey('reader-full-search-entry')));
    await pumpReaderAndSettle(tester);
    expect(
      find.byKey(const ValueKey('reader-full-search-field')),
      findsOneWidget,
    );
    expect(immersiveRequests(), isEmpty);
    await tester.binding.handlePopRoute();
    await pumpReaderAndSettle(tester);
    expect(immersiveRequests(), [true]);
    expect(
      calls
          .singleWhere((e) => e.method == 'setImmersive')
          .arguments['showNavigationBar'],
      isFalse,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  for (final action in ['收起菜单', '重开菜单', '退出阅读页']) {
    testWidgets('目录加载期间$action，缓存返回后不再弹出目录或唤起导航栏', (tester) async {
      await const ReaderPreferences(showSystemNavigationBar: false).save();
      final cache = _DelayedDirectoryCache();
      await pumpReaderWidget(tester, MaterialApp(home: _reader(cache: cache)));
      await pumpReaderAndSettle(tester);
      final center = tester.getRect(_surface).center;
      await tester.tapAt(center);
      await pumpReaderAndSettle(tester);
      calls.clear();
      await tester.tap(find.byKey(const ValueKey('reader-catalogue-entry')));
      await tester.pump();
      expect(cache.requested, isTrue);
      expect(immersiveRequests(), isEmpty);
      await tester.tapAt(center);
      await pumpReaderAndSettle(tester);
      expect(immersiveRequests(), [true]);
      if (action == '重开菜单') {
        await tester.tapAt(center);
        await pumpReaderAndSettle(tester);
      } else if (action == '退出阅读页') {
        await tester.pumpWidget(const SizedBox.shrink());
      }
      calls.clear();
      cache.result.complete({});
      await pumpReaderAndSettle(tester);
      expect(
        find.byKey(const ValueKey('reader-directory-scroll')),
        findsNothing,
      );
      if (action == '重开菜单') {
        expect(
          find.byKey(const ValueKey('reader-full-search-entry')).hitTestable(),
          findsOneWidget,
        );
      }
      expect(immersiveRequests(), isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  testWidgets('全书搜索等待读取时关闭菜单，迟到的结果不再打开搜索', (tester) async {
    await const ReaderPreferences(showSystemNavigationBar: false).save();
    final store = _FailingReplacementStore();
    await pumpReaderWidget(
      tester,
      MaterialApp(home: _reader(replacementStore: store)),
    );
    await pumpReaderAndSettle(tester);
    final center = tester.getRect(_surface).center;
    await tester.tapAt(center);
    await pumpReaderAndSettle(tester);
    store.pending = Completer<void>();
    calls.clear();
    await tester.tap(find.byKey(const ValueKey('reader-full-search-entry')));
    await tester.pump();
    expect(immersiveRequests(), isEmpty);
    await tester.tapAt(center);
    await pumpReaderAndSettle(tester);
    expect(immersiveRequests(), [true]);
    calls.clear();
    store.pending!.complete();
    await pumpReaderAndSettle(tester);
    expect(
      find.byKey(const ValueKey('reader-full-search-field')),
      findsNothing,
    );
    expect(immersiveRequests(), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('系统栏选项保留点击区域与其他偏好，设置面板不隐藏导航栏', (tester) async {
    await const ReaderPreferences(
      showSystemNavigationBar: true,
      tapZones: fullscreenReaderTapZones,
      fontSize: 22,
    ).save();
    await openQuickSettings(tester);
    expect(immersiveRequests(), [true]);

    expect(
      calls
          .singleWhere((call) => call.method == 'setImmersive')
          .arguments['avoidCutout'],
      isFalse,
    );
    expect(find.byType(SwitchListTile), findsNothing);
    expect(find.text('刘海与挖孔'), findsNothing);
    expect(find.text('横屏与平板分栏'), findsNothing);
    expect(find.byType(TextFormField), findsNothing);
    await tester.tap(find.text('屏幕与显示'));
    await pumpReaderAndSettle(tester);
    await tester.tap(find.text('刘海与挖孔'));
    await pumpReaderAndSettle(tester);
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<String>, '避开'));
    await pumpReaderAndSettle(tester);
    expect((await ReaderMenuSettings.load()).avoidCutout, isTrue);
    expect(
      calls
          .lastWhere((call) => call.method == 'setImmersive')
          .arguments['avoidCutout'],
      isTrue,
    );
    await tester.tap(find.byTooltip('关闭屏幕与显示'));
    await pumpReaderAndSettle(tester);

    Future<void> change(String label, bool status, bool navigation) async {
      await tester.tap(find.text(label));
      await pumpReaderAndSettle(tester);
      final request = calls.lastWhere((call) => call.method == 'setImmersive');
      expect(request.arguments['enabled'], isTrue);
      expect(request.arguments['showStatusBar'], status);
      expect(request.arguments['showNavigationBar'], isTrue);
      expect(
        find.text('收起菜单后隐藏系统导航栏，打开菜单可恢复'),
        navigation ? findsNothing : findsOneWidget,
      );
      expect(request.arguments['avoidCutout'], isTrue);
      final saved = await ReaderPreferences.load();
      expect(saved.showSystemStatusBar, status);
      expect(saved.showSystemNavigationBar, navigation);
      expect(saved.tapZones, fullscreenReaderTapZones);
      expect(saved.fontSize, 22);
    }

    await change('沉浸阅读', false, false);
    calls.clear();
    await tester.tap(find.text('沉浸阅读'));
    await pumpReaderAndSettle(tester);
    expect(immersiveRequests(), isEmpty);
    await change('仅状态栏', true, false);
    await change('全部显示', true, true);
    await change('仅导航栏', false, true);
    await change('沉浸阅读', false, false);
    calls.clear();
    await tester.tap(find.byTooltip('关闭更多设置'));
    await pumpReaderAndSettle(tester);
    expect(immersiveRequests(), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpReaderAndSettle(tester);
    calls.clear();
    await pumpReaderWidget(tester, MaterialApp(home: _reader()));
    await pumpReaderAndSettle(tester);
    final restored = calls.singleWhere((call) => call.method == 'setImmersive');
    expect(restored.arguments['showStatusBar'], isFalse);
    expect(restored.arguments['showNavigationBar'], isFalse);
    expect(restored.arguments['avoidCutout'], isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('从更多设置转入 AI 快捷方式释放系统栏，返回阅读页重新隐藏', (tester) async {
    await const ReaderPreferences(showSystemStatusBar: false).save();
    await openQuickSettings(tester);
    expect(immersiveRequests(), [true]);
    final ai = find.descendant(
      of: find.byKey(const ValueKey('reader-menu-更多设置')),
      matching: find.text('AI'),
    );
    await tester.ensureVisible(ai);
    await pumpReaderAndSettle(tester);
    await tester.tap(ai);
    await pumpReaderAndSettle(tester);
    expect(immersiveRequests(), [true, false]);
    await tester.binding.handlePopRoute();
    await pumpReaderAndSettle(tester);
    expect(immersiveRequests(), [true, false, true]);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('大点击边距不能阻断菜单或左右两侧翻页', (tester) async {
    await const ReaderMenuSettings().update({'pageTouchClick': 399}).save();
    await const ReaderPreferences(
      fontSize: 28,
      tapZones: oneHandReaderTapZones,
    ).save();
    await openQuickSettings(tester);
    await tester.tap(find.byTooltip('关闭更多设置'));
    await pumpReaderAndSettle(tester);
    final rect = tester.getRect(_surface);
    await tester.tapAt(rect.center);
    await pumpReaderAndSettle(tester);
    for (final (x, expected) in [(0.01, 0), (0.2, 1), (0.8, 2)]) {
      await tester.tapAt(Offset(rect.left + rect.width * x, rect.center.dy));
      await pumpReaderAndSettle(tester);
      expect(
        tester.widget<ReaderPagedView>(find.byType(ReaderPagedView)).pageIndex,
        expected,
      );
    }
    expect((await ReaderMenuSettings.load()).integer('pageTouchClick'), 399);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('非 Android 保留点击区域入口，隐藏无原生支持的系统栏快捷设置', (tester) async {
    await openQuickSettings(tester);
    expect(find.text('沉浸阅读'), findsNothing);
    expect(find.text('系统状态栏'), findsNothing);
    expect(find.text('底部导航栏'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('自定义页眉下可独立切换四种系统栏模式', (tester) async {
    await const ReaderPreferences(
      style: ReaderConfigValues(readerChapterTipsPreset),
    ).save();
    await openQuickSettings(tester);
    expect(find.text('关闭自定义页眉信息后可显示状态栏'), findsNothing);
    expect(
      calls
          .lastWhere((c) => c.method == 'setImmersive')
          .arguments['showStatusBar'],
      isTrue,
    );
    for (final (label, status, navigation) in [
      ('仅导航栏', false, true),
      ('仅状态栏', true, false),
      ('沉浸阅读', false, false),
      ('全部显示', true, true),
    ]) {
      await tester.tap(find.text(label));
      await pumpReaderAndSettle(tester);
      final request = calls.lastWhere((c) => c.method == 'setImmersive');
      expect(request.arguments['showStatusBar'], status);
      final saved = await ReaderPreferences.load();
      expect(saved.showSystemStatusBar, status);
      expect(saved.showSystemNavigationBar, navigation);
      expect(saved.style.integer('headerMode'), 1);
      expect(saved.style.flag('tipsConfigured'), isTrue);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('翻页面板可取消或保存九宫格，两侧点击实际前进且不释放系统栏', (tester) async {
    final custom = [...defaultReaderTapZones]
      ..first = ReaderTapZoneAction.bookmark;
    await ReaderPreferences(
      showSystemStatusBar: false,
      fontSize: 28,
      tapZones: custom,
    ).save();
    await openQuickSettings(tester);
    await tester.tap(find.text('翻页与点击区域'));
    await pumpReaderAndSettle(tester);
    expect(find.text('平移'), findsOneWidget);
    expect(find.text('水墨消散'), findsNothing);
    await tester.tap(find.text('翻页方式'));
    await pumpReaderAndSettle(tester);
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<String>, '覆盖'));
    await pumpReaderAndSettle(tester);
    expect(
      (await ReaderPreferences.load()).pageTurnStyle,
      ReaderPageTurnStyle.cover,
    );
    expect(find.text('自定义'), findsWidgets);
    expect(find.byType(TextFormField), findsNothing);
    await tester.tap(find.text('按键与触摸'));
    await pumpReaderAndSettle(tester);
    expect(find.byType(TextFormField), findsNWidgets(4));
    await tester.tap(find.text('按键与触摸'));
    await pumpReaderAndSettle(tester);

    Future<void> edit() async {
      await tester.tap(find.text('点击区域'));
      await pumpReaderAndSettle(tester);
      expect(find.text('添加书签'), findsOneWidget);
      await tester.tap(find.text('单手模式'));
      await pumpReaderAndSettle(tester);
    }

    await edit();
    await tester.tap(find.byTooltip('关闭'));
    await pumpReaderAndSettle(tester);
    expect((await ReaderPreferences.load()).tapZones, custom);
    await edit();
    await tester.tap(find.text('完成'));
    await pumpReaderAndSettle(tester);
    expect(find.text('单手模式'), findsOneWidget);
    final saved = await ReaderPreferences.load();
    expect(saved.tapZones, oneHandReaderTapZones);
    expect(saved.pageTurnStyle, ReaderPageTurnStyle.cover);
    expect(saved.showSystemStatusBar, isFalse);
    await tester.tap(find.byTooltip('关闭翻页设置'));
    await pumpReaderAndSettle(tester);
    expect(immersiveRequests(), [true]);
    final rect = tester.getRect(_surface);
    await tester.tapAt(rect.center);
    await pumpReaderAndSettle(tester);
    ReaderPagedView pager() =>
        tester.widget<ReaderPagedView>(find.byType(ReaderPagedView));
    expect(pager().layout.pages.length, greaterThanOrEqualTo(3));
    expect(pager().pageIndex, 0);
    for (final x in [0.15, 0.85]) {
      final before = pager().pageIndex;
      await tester.tapAt(Offset(rect.left + x * rect.width, rect.center.dy));
      await pumpReaderAndSettle(tester);
      expect(pager().pageIndex, before + 1);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('自动旋转与屏幕方向共用设置，重进阅读页恢复竖屏', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final toggle = find.byKey(const ValueKey('reader-auto-rotate'));
    final navigator = GlobalKey<NavigatorState>();
    await pumpReaderWidget(
      tester,
      MaterialApp(navigatorKey: navigator, home: const Scaffold()),
    );

    Future<void> openSettings() async {
      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => _reader()),
      );
      await pumpReaderAndSettle(tester);
      await tester.tapAt(tester.getRect(_surface).center);
      await pumpReaderAndSettle(tester);
      await tester.tap(find.byKey(const ValueKey('reader-settings')));
      await pumpReaderAndSettle(tester);
      await openReaderSettingsCategory(tester, 'page');
      expect(toggle.hitTestable(), findsOneWidget);
      expect(immersiveRequests(), [true]);
    }

    Iterable<int?> orientations() => calls
        .where((call) => call.method == 'setReaderOrientation')
        .map((call) => call.arguments['orientation'] as int?);

    await openSettings();
    expect(tester.widget<ReaderSettingsSwitchRow>(toggle).value, isTrue);
    expect(orientations(), [0]);
    await tester.tap(toggle);
    await pumpReaderAndSettle(tester);
    expect(orientations(), [0, 1]);
    expect((await ReaderMenuSettings.load()).text('screenOrientation'), '1');
    await closeReaderSettingsSheet(tester);
    expect(immersiveRequests(), [true]);
    navigator.currentState!.pop();
    await pumpReaderAndSettle(tester);
    final owner = calls.firstWhere((call) => call.method == 'setImmersive');
    for (final method in ['setReaderOrientation', 'stop']) {
      final request = calls.lastWhere((call) => call.method == method);
      expect(request.arguments['session'], owner.arguments['session']);
    }

    calls.clear();
    await openSettings();
    expect(orientations(), [1]);
    expect(tester.widget<ReaderSettingsSwitchRow>(toggle).value, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pumpReaderAndSettle(tester);
    expect(orientations(), [1, 1]);
    await tester.tap(toggle);
    await pumpReaderAndSettle(tester);
    expect(orientations().last, 0);
    expect((await ReaderMenuSettings.load()).text('screenOrientation'), '0');
    await closeReaderSettingsSheet(tester);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('system confirmation focus loss keeps reader bars owned', (
    tester,
  ) async {
    const events = MethodChannel('fqapp/reader/events');
    messenger.setMockMethodCallHandler(events, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(events, null));
    var snapshots = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method != 'start') return null;
      final snapshot = snapshots++;
      return {
        'timestamp': DateTime(
          2026,
          12,
          13,
          21,
          16 + snapshot,
        ).millisecondsSinceEpoch,
        'battery': 64 - snapshot,
        'systemBrightness': 0.4 + snapshot * 0.1,
      };
    });
    SharedPreferences.setMockInitialValues({
      'reader_show_system_status_bar': false,
    });
    await pumpReaderWidget(tester, MaterialApp(home: _reader()));
    await pumpReaderAndSettle(tester);
    expect(immersiveRequests(), [true]);
    expect(find.text('21:16'), findsOneWidget);
    expect(find.text('64%'), findsOneWidget);
    calls.clear();

    // Android's immersive confirmation is a focused system window. Flutter
    // reports inactive while the activity remains visible, then resumed when
    // the user acknowledges it. Releasing bars here dismisses the confirmation
    // before its button can receive a complete gesture and recreates it later.
    for (var i = 0; i < 3; i++) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(calls.where((call) => call.method == 'suspend'), isEmpty);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pumpReaderAndSettle(tester);
      expect(immersiveRequests(), isEmpty);
      expect(calls.where((call) => call.method == 'start'), hasLength(i + 1));
      expect(find.text('21:${17 + i}'), findsOneWidget);
      expect(find.text('${63 - i}%'), findsOneWidget);
    }

    // Switching away from system brightness must use the snapshot obtained
    // after the shade closes, rather than the value from before focus loss.
    await tester.tapAt(tester.getRect(_surface).center);
    await pumpReaderAndSettle(tester);
    await tester.tap(find.byKey(const ValueKey('reader-settings')));
    await pumpReaderAndSettle(tester);
    await openReaderSettingsCategory(tester, 'page');
    final followSystem = find.byKey(const ValueKey('reader-follow-system'));
    await tester.ensureVisible(followSystem);
    await tester.tap(followSystem);
    await pumpReaderAndSettle(tester);
    expect((await ReaderPreferences.load()).brightness, closeTo(0.7, 0.001));
    expect(immersiveRequests(), isEmpty);
    await closeReaderSettingsSheet(tester);

    // Actual backgrounding still releases ownership, including Android's
    // inactive -> hidden -> paused sequence, and reacquires once on return.
    calls.clear();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(calls.where((call) => call.method == 'suspend'), hasLength(1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pumpReaderAndSettle(tester);
    expect(immersiveRequests(), [true]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'reader opened while inactive acquires bars without focus churn',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await pumpReaderWidget(tester, MaterialApp(home: _reader()));
      await pumpReaderAndSettle(tester);
      expect(immersiveRequests(), [true]);
      calls.clear();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pumpReaderAndSettle(tester);
      expect(immersiveRequests(), isEmpty);
      expect(calls.where((call) => call.method == 'suspend'), isEmpty);
      expect(calls.where((call) => call.method == 'start'), hasLength(1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('status bar switch applies and persists both choices', (
    tester,
  ) async {
    // 默认显示状态栏：先关再开。
    for (final visible in [false, true]) {
      await pumpReaderWidget(tester, MaterialApp(home: _reader()));
      await pumpReaderAndSettle(tester);
      await tester.tapAt(tester.getRect(_surface).center);
      await pumpReaderAndSettle(tester);
      await tester.tap(find.byKey(const ValueKey('reader-settings')));
      await pumpReaderAndSettle(tester);
      // 状态栏/导航栏开关在「屏幕」分类里。
      await openReaderSettingsCategory(tester, 'page');
      final row = find
          .ancestor(of: find.text('系统状态栏'), matching: find.byType(Row))
          .first;
      final toggle = find.descendant(
        of: row,
        matching: find.byType(AppGlassSwitch),
      );
      await tester.ensureVisible(toggle);
      expect(tester.widget<AppGlassSwitch>(toggle).value, !visible);
      await tester.tap(toggle);
      await pumpReaderAndSettle(tester);
      expect(tester.widget<AppGlassSwitch>(toggle).value, visible);
      await closeReaderSettingsSheet(tester);
      final request = calls.lastWhere((call) => call.method == 'setImmersive');
      expect(request.arguments['enabled'], isTrue);
      expect(request.arguments['showStatusBar'], visible);
      expect((await ReaderPreferences.load()).showSystemStatusBar, visible);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpReaderAndSettle(tester);
    }
  });

  testWidgets(
    'saved system status bar stays visible after resume and navigation',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'reader_show_system_status_bar': true,
      });
      final navigator = GlobalKey<NavigatorState>();
      await pumpReaderWidget(
        tester,
        MaterialApp(navigatorKey: navigator, home: _reader()),
      );
      await pumpReaderAndSettle(tester);

      void expectStatusBarVisible() {
        final request = calls.lastWhere(
          (call) => call.method == 'setImmersive',
        );
        expect(request.arguments['enabled'], isTrue);
        expect(request.arguments['showStatusBar'], isTrue);
      }

      expectStatusBarVisible();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pumpReaderAndSettle(tester);
      expectStatusBarVisible();
      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Scaffold()),
      );
      await pumpReaderAndSettle(tester);
      expect(immersiveRequests().last, isFalse);
      navigator.currentState!.pop();
      await pumpReaderAndSettle(tester);
      expectStatusBarVisible();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('system bars follow reader route and foreground ownership', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    await pumpReaderWidget(
      tester,
      MaterialApp(navigatorKey: navigator, home: const Scaffold()),
    );
    navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => _reader()),
    );
    await pumpReaderAndSettle(tester);
    expect(immersiveRequests(), [true]);
    final viewport = tester.getRect(_surface);
    final layout = tester
        .widget<ReaderPagedView>(find.byType(ReaderPagedView))
        .layout;
    for (var i = 0; i < 2; i++) {
      await tester.tapAt(viewport.center);
      await pumpReaderAndSettle(tester);
      expect(tester.getRect(_surface), viewport);
      expect(
        tester.widget<ReaderPagedView>(find.byType(ReaderPagedView)).layout,
        same(layout),
      );
    }
    expect(immersiveRequests(), [true]);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(calls.any((call) => call.method == 'suspend'), isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pumpReaderAndSettle(tester);
    expect(immersiveRequests().last, isTrue);

    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Other page')),
      ),
    );
    await pumpReaderAndSettle(tester);
    expect(immersiveRequests().last, isFalse);
    calls.clear();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pumpReaderAndSettle(tester);
    expect(immersiveRequests(), isNot(contains(true)));
    navigator.currentState!.pop();
    await pumpReaderAndSettle(tester);
    expect(immersiveRequests().last, isTrue);
    navigator.currentState!.pop();
    await pumpReaderAndSettle(tester);
    expect(calls.any((call) => call.method == 'stop'), isTrue);
    final count = immersiveRequests().length;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pumpReaderAndSettle(tester);
    expect(immersiveRequests(), hasLength(count));
  });

  testWidgets('theme preview does not resend an unchanged immersive request', (
    tester,
  ) async {
    await pumpReaderWidget(tester, MaterialApp(home: _reader()));
    await pumpReaderAndSettle(tester);
    expect(immersiveRequests(), [true]);
    calls.clear();

    await tester.tapAt(tester.getRect(_surface).center);
    await pumpReaderAndSettle(tester);
    await tester.tap(find.byKey(const ValueKey('reader-settings')));
    await pumpReaderAndSettle(tester);
    await openReaderSettingsCategory(tester, 'theme');
    final darkTheme = find.byKey(const ValueKey('reader-theme-dark'));
    await tester.ensureVisible(darkTheme);
    await tester.tap(darkTheme);
    await pumpReaderAndSettle(tester);
    await closeReaderSettingsSheet(tester);
    await pumpReaderAndSettle(tester);

    expect(immersiveRequests(), isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final showStatusBar in [false, true]) {
    testWidgets(
      'paragraph-ideas sheet preserves status bar choice $showStatusBar (#57)',
      (tester) async {
        await ReaderPreferences(
          showSystemStatusBar: showStatusBar,
          showSystemNavigationBar: false,
        ).save();
        final navigator = GlobalKey<NavigatorState>();
        await pumpReaderWidget(
          tester,
          MaterialApp(navigatorKey: navigator, home: const Scaffold()),
        );
        navigator.currentState!.push(
          MaterialPageRoute<void>(builder: (_) => _readerWithIdeas()),
        );
        await pumpReaderAndSettle(tester);
        expect(immersiveRequests(), isNot(contains(false)));
        expect(immersiveRequests().last, isTrue);

        // Open the ideas sheet via the paragraph bubble.
        await tester.tap(find.text('42'));
        await pumpReaderAndSettle(tester);
        expect(find.text('这段太真实了'), findsOneWidget);
        // The sheet pushes a route; immersive must NOT be released.
        expect(immersiveRequests(), isNot(contains(false)));
        expect(immersiveRequests().last, isTrue);

        // Close the sheet; immersive stays on with no transient release:
        // the close used to flash the status bar for a frame (#57).
        navigator.currentState!.pop();
        await pumpReaderAndSettle(tester);
        expect(find.text('这段太真实了'), findsNothing);
        expect(immersiveRequests(), isNot(contains(false)));
        expect(immersiveRequests().last, isTrue);
        expect(
          calls
              .where((call) => call.method == 'setImmersive')
              .map((call) => call.arguments['showNavigationBar']),
          [false, true, false],
        );
        expect(tester.takeException(), isNull);
        expect(
          calls
              .where((call) => call.method == 'setImmersive')
              .map((call) => call.arguments['showStatusBar']),
          everyElement(showStatusBar),
        );
      },
    );
  }

  testWidgets('e-ink ideas sheet uses a transparent barrier (#57)', (
    tester,
  ) async {
    einkModeNotifier.value = true;
    addTearDown(() => einkModeNotifier.value = false);
    await pumpReaderWidget(tester, MaterialApp(home: _readerWithIdeas()));
    await pumpReaderAndSettle(tester);

    // A fully transparent barrierColor makes the bottom-sheet route build
    // a plain (colorless) ModalBarrier for hit-testing; any visible dim
    // goes through an AnimatedModalBarrier whose animation ends at the
    // barrier color.
    Color? animatedBarrierColor() {
      final animated = tester.widgetList<AnimatedModalBarrier>(
        find.byType(AnimatedModalBarrier),
      );
      if (animated.isEmpty) return null;
      return animated.single.color.value;
    }

    bool hasDismissibleBarrier() {
      final barriers = tester.widgetList<ModalBarrier>(
        find.byType(ModalBarrier),
      );
      return barriers.any((barrier) => barrier.dismissible);
    }

    await tester.tap(find.text('42'));
    await pumpReaderAndSettle(tester);
    expect(find.text('这段太真实了'), findsOneWidget);
    // Transparent: no animated dim barrier, but the dismissible
    // (tap-outside-to-close) barrier is still there.
    expect(animatedBarrierColor(), isNull);
    expect(hasDismissibleBarrier(), isTrue);

    // Dismiss via the barrier, then reopen without e-ink: the dimmed
    // scrim returns.
    await tester.tapAt(const Offset(200, 100));
    await pumpReaderAndSettle(tester);
    expect(find.text('这段太真实了'), findsNothing);
    einkModeNotifier.value = false;
    await pumpReaderAndSettle(tester);
    await tester.tap(find.text('42'));
    await pumpReaderAndSettle(tester);
    expect(animatedBarrierColor(), Colors.black.withValues(alpha: 0.4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty reader does not hide system navigation', (tester) async {
    await pumpReaderWidget(tester, MaterialApp(home: _reader(empty: true)));
    await pumpReaderAndSettle(tester);
    expect(find.text('暂无可阅读章节'), findsOneWidget);
    expect(immersiveRequests(), isNot(contains(true)));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final mode in ['paged', 'scroll']) {
    testWidgets(
      '$mode paints full background but keeps content below a cutout',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'reader_page_mode': mode,
          'reader_show_reading_info': false,
          'reader_show_system_status_bar': true,
        });
        await tester.binding.setSurfaceSize(const Size(390, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await pumpReaderWidget(
          tester,
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                padding: EdgeInsets.zero,
                viewPadding: EdgeInsets.zero,
                displayFeatures: const [
                  ui.DisplayFeature(
                    bounds: Rect.fromLTWH(170, 8, 50, 32),
                    type: ui.DisplayFeatureType.cutout,
                    state: ui.DisplayFeatureState.unknown,
                  ),
                ],
              ),
              child: child!,
            ),
            home: _reader(),
          ),
        );
        await pumpReaderAndSettle(tester);
        expect(
          tester.getRect(find.byType(Scaffold)),
          const Rect.fromLTWH(0, 0, 390, 800),
        );
        final viewport = tester.getRect(_surface);
        expect(viewport.top, greaterThanOrEqualTo(40));
        await tester.tapAt(viewport.center);
        await pumpReaderAndSettle(tester);
        expect(
          tester.getRect(find.byTooltip('返回书籍')).top,
          greaterThanOrEqualTo(40),
        );
        expect(tester.getRect(_surface), viewport);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  for (final mode in ReaderPageMode.values) {
    testWidgets('$mode 自定义页眉下切换状态栏、旋转和重进保持正文位置', (tester) async {
      await ReaderPreferences(
        pageMode: mode,
        scrollChapterMode: ReaderScrollChapterMode.replace,
        showSystemStatusBar: true,
        style: const ReaderConfigValues(readerChapterTipsPreset),
      ).save();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.reset);
      final store = MemoryReaderStore();
      void setInset(double top) {
        tester.view.viewPadding = FakeViewPadding(top: top);
        tester.view.padding = FakeViewPadding(top: top);
      }

      setInset(32);
      Future<void> open() async {
        await pumpReaderWidget(
          tester,
          MaterialApp(home: _reader(store: store)),
        );
        await pumpReaderAndSettle(tester);
      }

      await open();
      final paged = mode == ReaderPageMode.paged;
      final paragraph = find.byKey(const ValueKey('reader-paragraph-12'));
      if (paged) {
        await tester.tapAt(Offset(330, tester.getRect(_surface).center.dy));
      } else {
        tester
            .widget<ListView>(
              find.byKey(const ValueKey('reader-paragraph-list')),
            )
            .controller!
            // Start inside a known line, not in the gap between paragraphs.
            .jumpTo(
              tester.getRect(paragraph).top - tester.getRect(_surface).top + 4,
            );
      }
      await pumpReaderAndSettle(tester);
      await tester.pump(const Duration(milliseconds: 600));
      await pumpReaderAndSettle(tester);
      final anchor = store.entry!['textOffset'] as int;
      expect(anchor, greaterThan(0));
      void checkPosition() {
        expect(store.entry!['textOffset'], anchor);
        if (paged) {
          final view = tester.widget<ReaderPagedView>(
            find.byType(ReaderPagedView),
          );
          expect(view.layout.pages[view.pageIndex].start, anchor);
        } else {
          final line = tester.getRect(paragraph);
          final top = tester.getRect(_surface).top;
          expect(line.top, lessThanOrEqualTo(top + 0.01));
          expect(line.bottom, greaterThan(top));
        }
      }

      final original = tester.getRect(_surface);
      await tester.tapAt(original.center);
      await pumpReaderAndSettle(tester);
      await tester.tap(
        find.byKey(const ValueKey('reader-more-settings-entry')),
      );
      await pumpReaderAndSettle(tester);
      for (final (label, top) in [('仅导航栏', 0.0), ('全部显示', 32.0)]) {
        await tester.tap(find.text(label));
        await pumpReaderAndSettle(tester);
        expect(
          calls
              .lastWhere((c) => c.method == 'setImmersive')
              .arguments['showStatusBar'],
          top > 0,
        );
        setInset(top);
        await pumpReaderAndSettle(tester);
        expect(tester.getRect(_surface).top, original.top - 32 + top);
        checkPosition();
      }
      await tester.tap(find.byTooltip('关闭更多设置'));
      await pumpReaderAndSettle(tester);
      tester.view.physicalSize = const Size(800, 390);
      await pumpReaderAndSettle(tester);
      expect(tester.getRect(_surface).width, greaterThan(original.width));
      checkPosition();
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpReaderAndSettle(tester);
      await open();
      checkPosition();
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('$mode 自定义页眉与系统状态栏共存，横竖屏安全区只扣一次', (tester) async {
      await ReaderPreferences(
        pageMode: mode,
        showSystemStatusBar: true,
        showSystemNavigationBar: mode == ReaderPageMode.paged,
        style: const ReaderConfigValues(readerChapterTipsPreset),
      ).save();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.reset);
      await pumpReaderWidget(
        tester,
        MaterialApp(
          builder: (context, child) {
            final data = MediaQuery.of(context);
            final landscape = data.size.width > data.size.height;
            final padding = landscape
                ? const EdgeInsets.only(top: 24, right: 48)
                : const EdgeInsets.only(top: 32);
            return MediaQuery(
              data: data.copyWith(
                padding: padding,
                viewPadding: padding,
                displayFeatures: [
                  ui.DisplayFeature(
                    bounds: landscape
                        ? const Rect.fromLTWH(8, 160, 28, 28)
                        : const Rect.fromLTWH(145, 0, 100, 40),
                    type: ui.DisplayFeatureType.cutout,
                    state: ui.DisplayFeatureState.unknown,
                  ),
                ],
              ),
              child: child!,
            );
          },
          home: _reader(),
        ),
      );
      final header = find.byWidgetPredicate(
        (w) => w is ReaderConfigurableTips && w.header,
      );
      for (final landscape in [false, true]) {
        if (landscape) tester.view.physicalSize = const Size(800, 390);
        await pumpReaderAndSettle(tester);
        final bar = tester.getRect(header);
        final body = tester.getRect(_surface);
        expect(bar.top, landscape ? 24 : 40);
        expect(bar.left, landscape ? 36 : 0);
        expect(
          bar.right,
          landscape ? (mode == ReaderPageMode.paged ? 752 : 800) : 390,
        );
        expect(bar.height, greaterThan(0));
        expect(body.top, bar.bottom);
        expect(body.left, bar.left);
        expect(body.right, bar.right);
        if (mode == ReaderPageMode.paged) {
          final view = tester.widget<ReaderPagedView>(
            find.byType(ReaderPagedView),
          );
          expect(view.layout.spec.viewport, body.size);
        }
        expect(
          calls
              .lastWhere((c) => c.method == 'setImmersive')
              .arguments['showStatusBar'],
          isTrue,
        );
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  testWidgets('横屏侧边三键导航不遮挡正文或菜单', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 390));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const side = EdgeInsets.only(right: 48);
    await pumpReaderWidget(
      tester,
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(padding: side, viewPadding: side),
          child: child!,
        ),
        home: _reader(),
      ),
    );
    await pumpReaderAndSettle(tester);
    final viewport = tester.getRect(_surface);
    expect(viewport.right, lessThanOrEqualTo(752));
    await tester.tapAt(viewport.center);
    await pumpReaderAndSettle(tester);
    expect(
      tester.getRect(find.byKey(const ValueKey('reader-settings'))).right,
      lessThanOrEqualTo(752),
    );
    expect(tester.getRect(_surface), viewport);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  for (final bottom in [24.0, 48.0]) {
    for (final mode in ['paged', 'scroll']) {
      testWidgets('$mode keeps content and controls above a $bottom inset', (
        tester,
      ) async {
        SharedPreferences.setMockInitialValues({
          'reader_page_mode': mode,
          'reader_show_reading_info': false,
        });
        await tester.binding.setSurfaceSize(const Size(390, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final padding = EdgeInsets.only(top: 32, bottom: bottom);
        await pumpReaderWidget(
          tester,
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(padding: padding, viewPadding: padding),
              child: child!,
            ),
            home: _reader(),
          ),
        );
        await pumpReaderAndSettle(tester);
        final viewport = tester.getRect(_surface);
        expect(viewport.top, greaterThanOrEqualTo(32));
        expect(viewport.bottom, lessThanOrEqualTo(800 - bottom));
        await tester.tapAt(viewport.center);
        await pumpReaderAndSettle(tester);
        final settings = tester.getRect(
          find.byKey(const ValueKey('reader-settings')),
        );
        expect(settings.bottom, lessThanOrEqualTo(800 - bottom));
        expect(tester.getRect(_surface), viewport);
        // 新版顶栏没有收起钮：点正文区即可收起菜单。
        await tester.tapAt(viewport.center);
        await pumpReaderAndSettle(tester);
        expect(tester.getRect(_surface), viewport);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }

  testWidgets(
    'popping reader releases system bars on frame 0 and preserves predictive back canPop',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final navigator = GlobalKey<NavigatorState>();
      await pumpReaderWidget(
        tester,
        MaterialApp(navigatorKey: navigator, home: const Scaffold()),
      );
      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => _reader()),
      );
      await pumpReaderAndSettle(tester);
      expect(immersiveRequests(), [true]);

      // Normal reading keeps PopScope.canPop == true for Android predictive back.
      final popScope = tester.widget<PopScope<Object?>>(
        find.byType(PopScope<Object?>),
      );
      expect(popScope.canPop, isTrue);

      calls.clear();
      navigator.currentState!.pop();
      // Frame 0 (before the reverse transition finishes and before dispose/stop):
      await tester.pump();
      expect(immersiveRequests(), [false]);
      expect(calls.where((call) => call.method == 'stop'), isEmpty);

      await pumpReaderAndSettle(tester);
      expect(calls.where((call) => call.method == 'stop'), hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'reader inside StableSystemInsetsScope stays immersive (0 bottom) while underlying bar stays steady',
    (tester) async {
      await const ReaderPreferences(
        showSystemNavigationBar: false,
        fontSize: 26,
        showReadingInfo: false,
      ).save();
      await tester.binding.setSurfaceSize(const Size(390, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = SystemBottomInsetController(connectPlatform: false);
      addTearDown(controller.dispose);
      final navigator = GlobalKey<NavigatorState>();
      final rawBottom = ValueNotifier<double>(48);
      addTearDown(rawBottom.dispose);

      await pumpReaderWidget(
        tester,
        ValueListenableBuilder<double>(
          valueListenable: rawBottom,
          builder: (_, bottom, _) => MediaQuery(
            data: MediaQueryData(
              size: const Size(390, 800),
              devicePixelRatio: 2.0,
              padding: EdgeInsets.only(top: 32, bottom: bottom),
              viewPadding: EdgeInsets.only(top: 32, bottom: bottom),
            ),
            child: StableSystemInsetsScope(
              controller: controller,
              child: MaterialApp(
                navigatorKey: navigator,
                home: Scaffold(
                  bottomNavigationBar: SafeArea(
                    key: const ValueKey('detail-bottom-bar'),
                    top: false,
                    child: const SizedBox(height: 56),
                  ),
                  body: const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        tester.getSize(find.byKey(const ValueKey('detail-bottom-bar'))).height,
        56 + 48,
      );

      // Push reader and simulate Android hiding the navigation bar (raw -> 0).
      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => _reader()),
      );
      await tester.pump();
      rawBottom.value = 0;
      await pumpReaderAndSettle(tester);

      // Reader itself opts out via RawSystemInsets and keeps full bottom edge.
      final viewport = tester.getRect(_surface);
      expect(viewport.bottom, greaterThan(800 - 48));

      await tester.tapAt(Offset(viewport.right - 50, viewport.center.dy));
      await pumpReaderAndSettle(tester);
      final pager = find.byType(ReaderPagedView);
      final before = tester.widget<ReaderPagedView>(pager);
      expect(before.pageIndex, greaterThan(0));
      void expectStablePage() {
        final current = tester.widget<ReaderPagedView>(pager);
        expect(tester.getRect(_surface), viewport);
        expect(current.pageIndex, before.pageIndex);
        expect(current.layout.pages.length, before.layout.pages.length);
        final page = current.layout.pages[current.pageIndex];
        final original = before.layout.pages[before.pageIndex];
        expect((page.start, page.end), (original.start, original.end));
      }

      // During the menu transition the raw inset may still be zero.
      await tester.tapAt(viewport.center);
      await pumpReaderAndSettle(tester);
      expect(
        tester.getRect(find.byKey(const ValueKey('reader-settings'))).bottom,
        lessThanOrEqualTo(800 - 48),
      );
      expectStablePage();
      rawBottom.value = 48;
      await pumpReaderAndSettle(tester);
      expectStablePage();
      await tester.tapAt(viewport.center);
      await pumpReaderAndSettle(tester);
      expectStablePage();
      rawBottom.value = 0;
      await pumpReaderAndSettle(tester);
      expectStablePage();

      // Pop back while Android has NOT restored the nav bar yet (raw still 0).
      navigator.currentState!.pop();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester.getSize(find.byKey(const ValueKey('detail-bottom-bar'))).height,
        56 + 48,
      );
      await pumpReaderAndSettle(tester);
      // Even after Android restores nav bar (raw -> 48), height stays identical!
      rawBottom.value = 48;
      await tester.pump();
      expect(
        tester.getSize(find.byKey(const ValueKey('detail-bottom-bar'))).height,
        56 + 48,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'failed full-search store load does not leak _readerPanelOpen or delay system bar release',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final styleStore = AppThemeStyleStore(
        missingStyle: AppThemeStyle.classic,
      );
      final replacementStore = _FailingReplacementStore();
      final navigator = GlobalKey<NavigatorState>();
      await pumpReaderWidget(
        tester,
        AppUiScope(
          store: styleStore,
          child: MaterialApp(
            navigatorKey: navigator,
            home: _reader(replacementStore: replacementStore),
          ),
        ),
      );
      await pumpReaderAndSettle(tester);
      expect(immersiveRequests(), [true]);

      // Fail the next store load triggered by full-book search.
      replacementStore.failLoad = true;
      // Tap center to show classic controls -> More -> Full search (fails in load()).
      await tester.tapAt(tester.getRect(_surface).center);
      await pumpReaderAndSettle(tester);
      await tester.tap(find.byKey(const ValueKey('reader-classic-more')));
      await pumpReaderAndSettle(tester);
      await tester.tap(
        find.byKey(const ValueKey('classic-reader-full-search')),
      );
      await pumpReaderAndSettle(tester);
      expect(find.text('替换设置暂时无法读取，请重试'), findsOneWidget);

      // Pushing a normal route now must immediately release system bars.
      calls.clear();
      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Scaffold()),
      );
      await pumpReaderAndSettle(tester);
      expect(immersiveRequests(), [false]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'opening book details from reader classic more restores system bars immediately',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final styleStore = AppThemeStyleStore(
        missingStyle: AppThemeStyle.classic,
      );
      final navigator = GlobalKey<NavigatorState>();
      await pumpReaderWidget(
        tester,
        AppUiScope(
          store: styleStore,
          child: MaterialApp(navigatorKey: navigator, home: _reader()),
        ),
      );
      await pumpReaderAndSettle(tester);
      expect(immersiveRequests(), [true]);

      await tester.tapAt(tester.getRect(_surface).center);
      await pumpReaderAndSettle(tester);
      await tester.tap(find.byKey(const ValueKey('reader-classic-more')));
      await pumpReaderAndSettle(tester);

      calls.clear();
      await tester.tap(find.byKey(const ValueKey('classic-reader-details')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(immersiveRequests(), [false]);

      // Pop detail route back to reader -> immersive turns back on cleanly.
      navigator.currentState!.pop();
      await pumpReaderAndSettle(tester);
      expect(immersiveRequests().last, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}

final _surface = find.byKey(const ValueKey('reader-page-surface'));

const _ideasHtml =
    '<header><div class="tt-title">第一章</div></header><article>'
    '<p idx="0">第一段话。</p><p></p>'
    '<p idx="1">第二段话。</p>'
    '</article>';

ChapterIdeas _ideasWithBubble() => ChapterIdeas.fromPayload(const {
  'code': 0,
  'data': {
    'data': {
      '0': {
        'count': 42,
        'bubble_data': {
          '0': {'channel': 43, 'count': 0},
          '1': {'channel': 0, 'count': 42},
          '3': {'channel': 0, 'count': 42},
        },
        'infos': [],
      },
    },
  },
});

ReaderPage _readerWithIdeas() => ReaderPage(
  bookId: 'system-bars-ideas',
  title: '段评测试',
  chapters: [Chapter(itemId: 'c1', title: '第一章', volumeName: '正文')],
  startIndex: 0,
  readerStore: MemoryReaderStore(),
  chapterCache: MemoryChapterCache(),
  chapterLoader: (_) async => parseChapterContent(_ideasHtml).toCacheText(),
  ideasLoader: (_) async => _ideasWithBubble(),
  commentResolver: (_, paragraph, _) async => const BookCommentPage(
    comments: [BookComment(id: 'x', text: '这段太真实了')],
  ),
);

class _DelayedDirectoryCache extends MemoryChapterCache {
  final result = Completer<Set<String>>();
  bool requested = false;

  @override
  Future<Set<String>> cachedChapterIds(String bookId) {
    requested = true;
    return result.future;
  }
}

ReaderPage _reader({
  MemoryReaderStore? store,
  MemoryChapterCache? cache,
  bool empty = false,
  TextReplacementStore? replacementStore,
}) => ReaderPage(
  bookId: 'system-bars-test',
  title: '安全区测试',
  chapters: empty ? [] : [Chapter(itemId: 'c1', title: '第一章', volumeName: '')],
  startIndex: 0,
  readerStore: store ?? MemoryReaderStore(),
  chapterCache: cache ?? MemoryChapterCache(),
  replacementStore: replacementStore,
  chapterLoader: (_) async =>
      List.generate(45, (index) => '第 $index 段阅读正文。').join('\n\n'),
);

class _FailingReplacementStore extends TextReplacementStore {
  bool failLoad = false;
  Completer<void>? pending;

  @override
  Future<void> load() async {
    if (failLoad) throw StateError('load failed');
    await pending?.future;
  }
}
