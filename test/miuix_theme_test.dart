import 'package:flutter_miuix/miuix.dart'
    show
        MiuixArrowPreference,
        MiuixCard,
        MiuixGlassNavigationBar,
        MiuixGlassTopAppBar,
        MiuixLayerBackdrop,
        MiuixLayerBackdropCapture,
        MiuixSmallTitle,
        MiuixSwitch;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fqapp/models/backup_extras.dart';
import 'package:fqapp/pages/appearance_page.dart';
import 'package:fqapp/pages/mine_page.dart';
import 'package:fqapp/pages/theme_page.dart';
import 'package:fqapp/services/app_style_tokens.dart';
import 'package:fqapp/services/app_theme.dart';
import 'package:fqapp/services/app_theme_style.dart';
import 'package:fqapp/services/appearance_preferences.dart';
import 'package:fqapp/services/sync/sync_document.dart';
import 'package:fqapp/widgets/app_ui/app_ui_scope.dart';
import 'package:fqapp/widgets/home/classic_home_feed_states.dart';
import 'package:fqapp/widgets/home/home_design.dart';
import 'package:fqapp/widgets/mine/miuix_mine_page.dart';
import 'package:fqapp/widgets/miuix/miuix_shell_dock.dart';
import 'package:fqapp/widgets/settings/settings_adaptive.dart';
import 'package:fqapp/widgets/settings/settings_widgets.dart';
import 'package:fqapp/widgets/shell_dock.dart';
import 'package:fqapp/widgets/wenku/wenku_ui.dart';

import 'support/app_ui_host.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.resetStatic();
    SharedPreferences.setMockInitialValues({});
    einkModeNotifier.value = false;
    oledModeNotifier.value = false;
    themeModeNotifier.value = ThemeMode.light;
  });

  tearDown(() {
    einkModeNotifier.value = false;
    oledModeNotifier.value = false;
    themeModeNotifier.value = ThemeMode.system;
    SharedPreferences.resetStatic();
  });

  test('miuix is strictly optional and preserves existing defaults', () async {
    expect(AppThemeStyle.fromStorage(null), AppThemeStyle.archive);
    expect(AppThemeStyle.fromStorage('unknown'), AppThemeStyle.archive);
    expect(AppThemeStyle.fromStorage('miuix'), AppThemeStyle.miuix);

    final defaultStore = AppThemeStyleStore(
      missingStyle: AppThemeStyle.classic,
    );
    addTearDown(defaultStore.dispose);
    await defaultStore.load();
    expect(defaultStore.value, AppThemeStyle.classic);

    expect(await defaultStore.select(AppThemeStyle.miuix), isTrue);
    expect(defaultStore.value, AppThemeStyle.miuix);
    expect(defaultStore.selectedLabel, 'Miuix');

    final restored = AppThemeStyleStore(missingStyle: AppThemeStyle.classic);
    addTearDown(restored.dispose);
    await restored.load();
    expect(restored.value, AppThemeStyle.miuix);
  });

  test('miuix tokens and themes support light, dark, OLED and e-ink', () {
    final light = AppTheme.createTheme(
      Brightness.light,
      style: AppThemeStyle.miuix,
    );
    expect(light.extension<AppStyleTokens>()?.style, AppThemeStyle.miuix);
    expect(light.extension<AppStyleTokens>()?.isMiuix, isTrue);
    expect(light.extension<AppStyleTokens>()?.panelRadius, 16);
    expect(light.scaffoldBackgroundColor, const Color(0xFFF7F7F7));
    expect(light.colorScheme.surface, Colors.white);
    expect(light.colorScheme.primary, AppTheme.miuixAccent);

    final dark = AppTheme.createTheme(
      Brightness.dark,
      style: AppThemeStyle.miuix,
    );
    expect(dark.scaffoldBackgroundColor, Colors.black);
    expect(dark.colorScheme.surface, const Color(0xFF242424));
    expect(dark.colorScheme.primary, AppTheme.miuixAccentDark);

    final oled = WenkuTheme.create(
      Brightness.dark,
      oled: true,
      style: AppThemeStyle.miuix,
    );
    expect(oled.scaffoldBackgroundColor, Colors.black);
    expect(oled.colorScheme.surface, isNot(Colors.black));

    final eink = WenkuTheme.create(
      Brightness.dark,
      eink: true,
      oled: true,
      style: AppThemeStyle.miuix,
    );
    expect(eink.brightness, Brightness.light);
    expect(eink.scaffoldBackgroundColor, Colors.white);
    expect(eink.colorScheme.onSurface, Colors.black);
  });

  for (final brightness in Brightness.values) {
    testWidgets('Miuix 主题主要按钮使用官方 Miuix 主色与白字 ($brightness)', (tester) async {
      final expectedBg = AppTheme.miuixColors(brightness).primary;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.createTheme(brightness, style: AppThemeStyle.miuix),
          home: Scaffold(
            body: ListView(
              children: [
                ClassicHomeFeedError(
                  headline: '故事还在路上',
                  message: '暂时无法加载推荐',
                  detail: '网络连接失败',
                  onRetry: () async {},
                ),
                SettingsAction(
                  label: '保存',
                  style: SettingsActionStyle.filled,
                  onPressed: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final label in ['重试', '保存']) {
        final text = find.text(label);
        final foreground = DefaultTextStyle.of(
          tester.element(text),
        ).style.color!;
        final background = tester
            .widget<Material>(
              find.ancestor(of: text, matching: find.byType(Material)).first,
            )
            .color!;
        expect(background, expectedBg, reason: '$label ($brightness)');
        expect(foreground, Colors.white, reason: '$label ($brightness)');
      }
    });
  }

  testWidgets('MiuixSwitch renders only for Miuix and toggles cleanly', (
    tester,
  ) async {
    var value = false;
    var changes = 0;
    const key = ValueKey('miuix-switch');

    Future<void> pumpStyle(AppThemeStyle style, {bool disabled = false}) =>
        tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.createTheme(Brightness.light, style: style),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, update) => SettingsSwitch(
                  switchKey: key,
                  semanticLabel: '测试开关',
                  value: value,
                  onChanged: disabled
                      ? null
                      : (next) => update(() {
                          value = next;
                          changes++;
                        }),
                ),
              ),
            ),
          ),
        );

    await pumpStyle(AppThemeStyle.classic);
    await tester.pumpAndSettle();
    expect(find.byType(MiuixSwitch), findsNothing);
    expect(find.byType(Switch), findsOneWidget);

    await pumpStyle(AppThemeStyle.miuix);
    await tester.pumpAndSettle();
    expect(find.byType(MiuixSwitch), findsOneWidget);
    expect(find.byType(Switch), findsNothing);

    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
    expect(value, isTrue);
    expect(changes, 1);

    await pumpStyle(AppThemeStyle.miuix, disabled: true);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(key), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(changes, 1);
  });

  testWidgets('MiuixShellDock renders only for Miuix and routes tabs', (
    tester,
  ) async {
    final selections = <int>[];
    final store = AppThemeStyleStore()..value = AppThemeStyle.miuix;
    addTearDown(store.dispose);

    await tester.pumpWidget(
      AppUiHost(
        store: store,
        home: Scaffold(
          body: const SizedBox.expand(),
          bottomNavigationBar: ShellDock(
            selectedIndex: 0,
            onSelected: selections.add,
            showDrama: true,
            overVideo: false,
            staticMaterial: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MiuixShellDock), findsOneWidget);
    expect(find.byType(MiuixGlassNavigationBar), findsOneWidget);

    for (final label in ['首页', '短剧', '书架', '我的']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(selections, [0, 1, 2, 3]);

    // Switching back to classic removes MiuixShellDock completely.
    store.value = AppThemeStyle.classic;
    await tester.pumpAndSettle();
    expect(find.byType(MiuixShellDock), findsNothing);
  });

  test('ThemeBackup and SyncDocument round-trip miuix with v1 fallback', () {
    final backup = ThemeBackup(
      themeMode: 'system',
      appThemeStyle: 'miuix',
      packages: [
        {
          'version': 1,
          'id': 'custom.miuix',
          'name': '澎湃蓝',
          'baseStyle': 'miuix',
          'tokens': {
            'radius': 16,
            'light': {
              'accent': 0xFF1D6BE8,
              'background': 0xFFF7F7F7,
              'card': 0xFFFFFFFF,
              'text': 0xFF000000,
              'muted': 0xFF666666,
            },
            'dark': {
              'accent': 0xFF5294FF,
              'background': 0xFF101012,
              'card': 0xFF242424,
              'text': 0xFFF2F2F2,
              'muted': 0xFF959595,
            },
          },
        },
      ],
    );
    final encoded = backup.toJson();
    expect(encoded['appThemeStyle'], 'classic');
    expect(encoded['appThemeStyleV2'], 'miuix');
    final encodedPkg = (encoded['packages'] as List).single as Map;
    expect(encodedPkg['baseStyle'], 'classic');
    expect(encodedPkg['baseStyleV2'], 'miuix');

    final decoded = ThemeBackup.fromJson(encoded);
    expect(decoded.appThemeStyle, 'miuix');
    expect(decoded.packages.single['baseStyle'], 'miuix');

    final doc = SyncDocument();
    doc.change(
      'th|meta',
      {'appThemeStyle': 'miuix'},
      actor: '0123456789abcdef0123456789abcdef',
      wall: 1000,
    );
    final rawDoc = doc.toJson();
    final roundTripped = SyncDocument.fromJson(rawDoc);
    expect(
      roundTripped.records['th|meta']!.single.value!['appThemeStyle'],
      'miuix',
    );
  });

  testWidgets('ThemePage and AppearancePage allow selecting optional Miuix', (
    tester,
  ) async {
    final store = AppThemeStyleStore(missingStyle: AppThemeStyle.classic);
    addTearDown(store.dispose);
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      AppUiHost(
        store: store,
        home: ThemePage(store: store),
      ),
    );
    await tester.pumpAndSettle();

    expect(store.value, AppThemeStyle.classic);
    final sizes = [
      for (final style in AppThemeStyle.values)
        tester.getSize(find.byKey(ValueKey('theme-choice-${style.name}'))),
    ];
    for (final size in sizes.skip(1)) {
      expect(size, sizes.first);
    }
    final miuixCard = find.byKey(const ValueKey('theme-choice-miuix'));
    expect(miuixCard.hitTestable(), findsOneWidget);
    await tester.tap(miuixCard);
    await tester.pumpAndSettle();
    expect(store.value, AppThemeStyle.miuix);
    expect(AppUiScope.isMiuix(tester.element(miuixCard)), isTrue);
    expect(HomePalette.of(tester.element(miuixCard)).isMiuix, isTrue);

    await tester.pumpWidget(
      AppUiHost(
        store: store,
        home: AppearancePage(store: store),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Miuix'), findsWidgets);
    expect(find.text('系统动态取色'), findsNothing);
    expect(find.text('主题色'), findsNothing);
  });

  test(
    'miuix ignores Monet seed and keeps fixed flutter_miuix palette',
    () async {
      await AppearancePreferences.instance.setExpressiveSeed(
        const Color(0xFF00AA55),
      );
      addTearDown(() => AppearancePreferences.instance.setExpressiveSeed(null));

      final light = AppTheme.createTheme(
        Brightness.light,
        style: AppThemeStyle.miuix,
      );
      final dark = AppTheme.createTheme(
        Brightness.dark,
        style: AppThemeStyle.miuix,
      );
      expect(light.colorScheme.primary, AppTheme.miuixAccent);
      expect(dark.colorScheme.primary, AppTheme.miuixAccentDark);
      expect(
        AppTheme.miuixColors(Brightness.light).primary,
        const Color(0xFF3482FF),
      );
      expect(
        AppTheme.miuixColors(Brightness.dark).primary,
        const Color(0xFF277AF7),
      );
    },
  );

  testWidgets(
    'MiuixShellDock forwards MiuixLayerBackdrop into MiuixGlassNavigationBar',
    (tester) async {
      final store = AppThemeStyleStore()..value = AppThemeStyle.miuix;
      final backdrop = MiuixLayerBackdrop();
      addTearDown(store.dispose);
      addTearDown(backdrop.dispose);

      await tester.pumpWidget(
        AppUiHost(
          store: store,
          home: Scaffold(
            extendBody: true,
            body: MiuixLayerBackdropCapture(
              backdrop: backdrop,
              child: const ColoredBox(
                color: Color(0xFFF7F7F7),
                child: SizedBox.expand(),
              ),
            ),
            bottomNavigationBar: ShellDock(
              selectedIndex: 0,
              onSelected: (_) {},
              showDrama: true,
              overVideo: false,
              staticMaterial: false,
              miuixBackdrop: backdrop,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final nav = tester.widget<MiuixGlassNavigationBar>(
        find.byType(MiuixGlassNavigationBar),
      );
      expect(nav.backdrop, same(backdrop));
      expect(nav.defaultWindowInsetsPadding, isTrue);
      expect(nav.selectedColor, isNull);
      expect(nav.unselectedColor, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('MinePage renders KernelSU MiuixMinePage only in Miuix style', (
    tester,
  ) async {
    final store = AppThemeStyleStore()..value = AppThemeStyle.miuix;
    addTearDown(store.dispose);

    await tester.pumpWidget(AppUiHost(store: store, home: const MinePage()));
    await tester.pumpAndSettle();

    expect(find.byType(MiuixMinePage), findsOneWidget);
    expect(find.byType(MiuixGlassTopAppBar), findsOneWidget);
    expect(find.byType(MiuixCard), findsWidgets);
    expect(find.byType(MiuixSmallTitle), findsWidgets);
    expect(find.byType(MiuixArrowPreference), findsWidgets);
    expect(find.byKey(const ValueKey('classic-mine-settings')), findsOneWidget);
    expect(tester.takeException(), isNull);

    store.value = AppThemeStyle.classic;
    await tester.pumpAndSettle();
    expect(find.byType(MiuixMinePage), findsNothing);
  });
}
