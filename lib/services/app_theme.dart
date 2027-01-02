import 'dart:ui' show PlatformDispatcher;

import 'package:animations/animations.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_miuix/miuix.dart' as miuix;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_style_tokens.dart';
import 'appearance_preferences.dart';
import 'app_theme_style.dart';
import 'theme_package.dart';

/// Persisted theme-mode preference key: 'theme_mode' = 'light'|'dark'|'system'.
/// 墨水屏是第四种外观，单独存 [einkModeKey]。
const themeModeKey = 'theme_mode';

/// Brand seed color for the whole app (also used by the player slider and
/// the detail page's accent text).
const appSeedColor = Color(0xFFEF5038);

/// Global theme-mode notifier; the settings page writes it, MaterialApp
/// rebuilds with the new mode.
final ValueNotifier<ThemeMode> themeModeNotifier = ValueNotifier(
  ThemeMode.system,
);

const themeTransitionEnabledKey = 'theme_transition_enabled';

/// Device-local preference; e-ink and reduced motion override it without
/// changing the saved choice.
final ValueNotifier<bool> themeTransitionEnabledNotifier = ValueNotifier(true);

/// Persisted e-ink mode key: 'eink_mode' = bool.
/// #15/#9：墨水屏模式（设置 → 外观 → 主题模式的第四项）。开启时全应用
/// 纯黑白、无毛玻璃、无过渡动画，避免墨水屏量化灰阶 / 残影。切回其它
/// 主题即恢复。
const einkModeKey = 'eink_mode';

/// Global e-ink mode notifier; the settings page writes it, MaterialApp
/// rebuilds with the e-ink theme.
final ValueNotifier<bool> einkModeNotifier = ValueNotifier(false);

/// Persisted OLED pure-black key: 'oled_mode' = bool.
/// OLED 模式：大面积底色用纯黑省电；卡片 / 弹层等交互表面保持近黑 + 描边，
/// 避免纯黑把文字、图标和纯黑海报一起吞掉。只在深色外观下生效（跟随系统
/// 时看系统亮度），与墨水屏互斥。
const oledModeKey = 'oled_mode';

/// Global OLED mode notifier; the settings page writes it, MaterialApp
/// rebuilds with the pure-black palette.
final ValueNotifier<bool> oledModeNotifier = ValueNotifier(false);

/// Settings and quick actions share one appearance preference and persistence path.
Future<void> setAppAppearance({
  required ThemeMode mode,
  bool eink = false,
}) async {
  einkModeNotifier.value = eink;
  themeModeNotifier.value = mode;
  // E-ink cannot display the OLED palette; retain the existing mutual exclusion.
  if (eink) oledModeNotifier.value = false;
  final sp = await SharedPreferences.getInstance();
  final modeSaved = await sp.setString(themeModeKey, mode.name);
  final einkSaved = await sp.setBool(einkModeKey, eink);
  final oledSaved = eink ? await sp.setBool(oledModeKey, false) : true;
  if (!modeSaved || !einkSaved || !oledSaved) {
    throw StateError('Appearance preference was not saved');
  }
}

/// 当前外观实际是不是深色：墨水屏恒为浅色（纯黑白），跟随系统时取系统亮度。
/// [systemBrightness] 供设置页传入 `MediaQuery.platformBrightnessOf(context)`，
/// 这样系统切换深浅色时页面会跟着重建；其余调用方省略即可。
bool isDarkAppearance({Brightness? systemBrightness}) {
  if (einkModeNotifier.value) return false;
  switch (themeModeNotifier.value) {
    case ThemeMode.light:
      return false;
    case ThemeMode.dark:
      return true;
    case ThemeMode.system:
      return (systemBrightness ??
              PlatformDispatcher.instance.platformBrightness) ==
          Brightness.dark;
  }
}

/// OLED 纯黑当前是否生效：开关打开并且外观确实处于深色。深色以外的外观
/// 忽略该开关，阅读页 / 首页色板都按它取纯黑白板。
bool oledActive({Brightness? systemBrightness}) =>
    oledModeNotifier.value &&
    isDarkAppearance(systemBrightness: systemBrightness);

/// No page transition: e-ink screens ghost on every animated frame, so
/// route changes must swap instantly instead of sliding / fading.
class _NoPageTransitionBuilder extends PageTransitionsBuilder {
  const _NoPageTransitionBuilder();

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

class _DesktopAxisBuilder extends PageTransitionsBuilder {
  const _DesktopAxisBuilder();
  static const _axis = SharedAxisPageTransitionsBuilder(
    transitionType: SharedAxisTransitionType.horizontal,
  );

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return _axis.buildTransitions(
      route,
      context,
      animation,
      secondaryAnimation,
      child,
    );
  }
}

ThemeMode themeModeFromName(String? name) {
  switch (name) {
    case 'light':
      return ThemeMode.light;
    case 'dark':
      return ThemeMode.dark;
    default:
      return ThemeMode.system;
  }
}

/// Unified design system and theme factory for fqapp.
class AppTheme {
  static const Color accent = Color(0xFFEF5038);
  static const Color accentStrong = Color(0xFFC73D29);
  static const Color accentDark = Color(0xFFF05E47);
  static const Color studyAccent = Color(0xFF3E6A72);
  static const Color studyAccentDark = Color(0xFF7FA9B0);
  static const Color miuixAccent = Color(0xFF1D6BE8);
  static const Color miuixAccentVibrant = Color(0xFF3482FF);
  static const Color miuixAccentDark = Color(0xFF5294FF);

  /// Pure black-on-white theme for e-ink (#15/#9). No tonal / seed palette,
  /// no grey scale except black-on-white, no ripple, no page transition.
  /// Dark mode is intentionally not honoured here: inverted e-ink pages
  /// ghost badly and the issue asks for #FFFFFF surface / #000000 text.
  static ThemeData _createEinkTheme() {
    const scheme = ColorScheme(
      brightness: Brightness.light,
      primary: Colors.black,
      onPrimary: Colors.white,
      primaryContainer: Colors.white,
      onPrimaryContainer: Colors.black,
      secondary: Colors.black,
      onSecondary: Colors.white,
      secondaryContainer: Colors.white,
      onSecondaryContainer: Colors.black,
      tertiary: Colors.black,
      onTertiary: Colors.white,
      surface: Colors.white,
      onSurface: Colors.black,
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Colors.white,
      surfaceContainer: Colors.white,
      surfaceContainerHigh: Colors.white,
      surfaceContainerHighest: Colors.white,
      onSurfaceVariant: Colors.black,
      outline: Colors.black,
      outlineVariant: Colors.black,
      error: Colors.black,
      onError: Colors.white,
      errorContainer: Colors.white,
      onErrorContainer: Colors.black,
    );
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: Colors.white,
      canvasColor: Colors.white,
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      hoverColor: Colors.transparent,
      focusColor: Colors.transparent,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: _NoPageTransitionBuilder(),
          TargetPlatform.iOS: _NoPageTransitionBuilder(),
          TargetPlatform.macOS: _NoPageTransitionBuilder(),
          TargetPlatform.windows: _NoPageTransitionBuilder(),
          TargetPlatform.linux: _NoPageTransitionBuilder(),
          TargetPlatform.fuchsia: _NoPageTransitionBuilder(),
        },
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: Colors.black,
          letterSpacing: -0.2,
        ),
        iconTheme: IconThemeData(size: 22, color: Colors.black),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Colors.black, width: 0.6),
        ),
        clipBehavior: Clip.antiAlias,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: Colors.black, width: 0.6),
        ),
        titleTextStyle: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: Colors.black,
        ),
        contentTextStyle: const TextStyle(
          fontSize: 14,
          color: Colors.black,
          height: 1.4,
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.white,
        modalBackgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        dragHandleColor: Colors.black,
        dragHandleSize: Size(36, 4),
      ),
      dividerTheme: const DividerThemeData(
        color: Colors.black,
        thickness: 0.6,
        space: 1,
      ),
      // The popup menu is a surface like any other; on e-ink that means white
      // with a black hairline, and it keeps the light theme's rounding so the
      // control does not change shape between devices.
      popupMenuTheme: const PopupMenuThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shadowColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
          side: BorderSide(color: Colors.black, width: 0.6),
        ),
      ),
      listTileTheme: const ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        dense: false,
        titleTextStyle: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w500,
          color: Colors.black,
        ),
        subtitleTextStyle: TextStyle(fontSize: 12.5, color: Colors.black),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        backgroundColor: Colors.black,
        contentTextStyle: const TextStyle(fontSize: 13, color: Colors.white),
      ),
    );
  }

  static ThemeData createTheme(
    Brightness brightness, {
    bool einkMode = false,
    bool oledMode = false,
    AppThemeStyle style = AppThemeStyle.archive,
    ThemePackage? package,
  }) {
    var base = _createBaseTheme(
      brightness,
      einkMode: einkMode,
      oledMode: oledMode,
      style: package?.baseStyle ?? style,
    );
    if (einkMode) return base;
    final appearance = AppearancePreferences.instance;
    if (appearance.supportsPredictiveBackSetting &&
        !appearance.predictiveBack) {
      // Use Flutter's normal Android transition without its gesture observer.
      base = base.copyWith(
        pageTransitionsTheme: PageTransitionsTheme(
          builders: {
            ...base.pageTransitionsTheme.builders,
            TargetPlatform.android: const FadeForwardsPageTransitionsBuilder(),
          },
        ),
      );
    }
    if (package == null) {
      if (style != AppThemeStyle.expressive) return _controls(base);
      final colors = base.colorScheme;
      // Preserve the Android transition preference and Cupertino's edge gesture.
      return _controls(
        base.copyWith(
          dividerTheme: DividerThemeData(
            color: colors.outlineVariant.withValues(alpha: .65),
            thickness: .5,
          ),
          popupMenuTheme: PopupMenuThemeData(
            color: colors.surfaceContainerHigh,
            surfaceTintColor: Colors.transparent,
            elevation: 3,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(
                color: colors.outlineVariant.withValues(alpha: .55),
                width: .5,
              ),
            ),
          ),
          bottomSheetTheme: base.bottomSheetTheme.copyWith(
            modalBackgroundColor: colors.surfaceContainerLow,
            surfaceTintColor: Colors.transparent,
            dragHandleColor: colors.onSurfaceVariant.withValues(alpha: .55),
            dragHandleSize: const Size(36, 4),
          ),
          dialogTheme: base.dialogTheme.copyWith(
            surfaceTintColor: Colors.transparent,
            actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          ),
          snackBarTheme: base.snackBarTheme.copyWith(
            elevation: 2,
            closeIconColor: colors.onInverseSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          pageTransitionsTheme: PageTransitionsTheme(
            builders: {
              ...base.pageTransitionsTheme.builders,
              TargetPlatform.windows: const _DesktopAxisBuilder(),
              TargetPlatform.linux: const _DesktopAxisBuilder(),
            },
          ),
        ),
      );
    }
    final themed = package
        .colors(brightness)
        .apply(base, radius: package.radius);
    final presentation = package.presentation(brightness);
    final typography = presentation.typography.apply(themed);
    return _controls(
      typography.copyWith(
        extensions: [
          ...typography.extensions.values.where((e) => e is! ThemePresentation),
          presentation,
        ],
      ),
    );
  }

  // Resolve control geometry after loading the package so custom themes keep
  // their own radii, fonts and accent colours. Explicit widget styles win.
  static ThemeData _controls(ThemeData theme) {
    final scheme = theme.colorScheme;
    final tokens = theme.extension<AppStyleTokens>()!;
    final radius = BorderRadius.circular(tokens.panelRadius.clamp(6.0, 20.0));
    final shape = RoundedRectangleBorder(borderRadius: radius);
    final button = ButtonStyle(
      shape: WidgetStatePropertyAll(shape),
      animationDuration: const Duration(milliseconds: 150),
    );
    final textAccent =
        theme.extension<ThemeColors>() == null &&
            scheme.brightness == Brightness.light &&
            !tokens.isStudy &&
            !tokens.isExpressive &&
            !tokens.isMiuix
        ? accentStrong
        : scheme.primary;
    final secondary = button.copyWith(
      // Value equality prevents a fresh AnimatedTheme on every app rebuild.
      foregroundColor: WidgetStateProperty<Color?>.fromMap({
        WidgetState.disabled: null,
        WidgetState.any: textAccent,
      }),
    );
    return theme.copyWith(
      hoverColor: scheme.onSurface.withValues(alpha: .055),
      focusColor: scheme.primary.withValues(alpha: .16),
      highlightColor: scheme.primary.withValues(alpha: .08),
      splashColor: scheme.primary.withValues(alpha: .11),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: textAccent,
        selectionColor: scheme.primary.withValues(alpha: .24),
        selectionHandleColor: textAccent,
      ),
      inputDecorationTheme: theme.inputDecorationTheme.copyWith(
        border: OutlineInputBorder(borderRadius: radius),
        hintStyle: theme.textTheme.bodyMedium?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
      filledButtonTheme: tokens.isExpressive
          ? theme.filledButtonTheme
          : FilledButtonThemeData(style: button),
      outlinedButtonTheme: tokens.isExpressive
          ? theme.outlinedButtonTheme
          : OutlinedButtonThemeData(style: secondary),
      textButtonTheme: tokens.isExpressive
          ? theme.textButtonTheme
          : TextButtonThemeData(style: secondary),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.primary.withValues(alpha: .14),
        borderRadius: radius,
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 450),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        textStyle: theme.textTheme.bodySmall?.copyWith(color: scheme.surface),
        decoration: BoxDecoration(
          color: scheme.onSurface,
          borderRadius: BorderRadius.circular(8),
        ),
      ),
    );
  }

  // Keep only the two palettes for the current wallpaper. Many secondary
  // routes construct a fresh theme, and seed generation is relatively costly.
  static final _schemes = <Brightness, ColorScheme>{};
  static Color? _lastSeed;
  static Color get expressiveSeed {
    final prefs = AppearancePreferences.instance;
    return prefs.hasSystemColor
        ? prefs.systemAccent!
        : prefs.expressiveSeed ?? appSeedColor;
  }

  static ColorScheme expressiveScheme(Brightness brightness) {
    final seed = expressiveSeed;
    if (_lastSeed != seed) {
      _schemes.clear();
      _lastSeed = seed;
    }
    return _schemes.putIfAbsent(
      brightness,
      () => ColorScheme.fromSeed(
        brightness: brightness,
        seedColor: seed,
        // Keep the seed hue recognizable for wallpaper and brand colors.
        dynamicSchemeVariant: DynamicSchemeVariant.vibrant,
      ),
    );
  }

  static ThemeData _expressiveTheme(Brightness brightness, bool oled) {
    const variant = StyleVariant.material3Expressive;
    const tokens = AppStyleTokens.expressive();
    final palette = expressiveScheme(brightness);
    final scheme = oled
        ? palette.copyWith(
            surface: const Color(0xFF0C0C0E),
            surfaceContainerLowest: Colors.black,
            surfaceContainerLow: const Color(0xFF121215),
            surfaceContainer: const Color(0xFF17171A),
            surfaceContainerHigh: const Color(0xFF1F1F23),
            surfaceContainerHighest: const Color(0xFF27272C),
          )
        : palette;
    final canvas = oled ? Colors.black : scheme.surfaceContainer;
    return ThemeData(
      extensions: const [tokens],
      useMaterial3: true,
      colorScheme: scheme,
      typography: Typography.material2025(
        platform: defaultTargetPlatform,
        colorScheme: scheme,
      ),
      scaffoldBackgroundColor: canvas,
      canvasColor: canvas,
      appBarTheme: AppBarTheme(
        backgroundColor: canvas,
        foregroundColor: scheme.onSurface,
        centerTitle: false,
        scrolledUnderElevation: 0,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surface,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.panelRadius),
        ),
      ),
      // ListTile 自带文字动画，切换主题时两端的 inherit 必须保持一致。
      listTileTheme: ListTileThemeData(
        titleTextStyle: Typography.englishLike2025.bodyLarge!.copyWith(
          inherit: true,
          color: scheme.onSurface,
        ),
        subtitleTextStyle: Typography.englishLike2025.bodyMedium!.copyWith(
          inherit: true,
          color: scheme.onSurfaceVariant,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: TextStyle(color: scheme.onInverseSurface),
        actionTextColor: scheme.inversePrimary,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      filledButtonTheme: const FilledButtonThemeData(variant: variant),
      outlinedButtonTheme: const OutlinedButtonThemeData(variant: variant),
      textButtonTheme: const TextButtonThemeData(variant: variant),
      elevatedButtonTheme: const ElevatedButtonThemeData(variant: variant),
      iconButtonTheme: const IconButtonThemeData(variant: variant),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        variant: variant,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainer,
        indicatorColor: scheme.secondaryContainer,
        indicatorShape: const StadiumBorder(),
      ),
    );
  }

  static final _miuixCache = <Brightness, miuix.MiuixColors>{};
  static Color? _lastMiuixSeed;

  /// KernelSU 风格 Miuix 配色：开启系统动态取色或自选主题色时通过 `miuixColorsFromSeed`
  /// 生成 Monet 色板，否则使用原版 `lightColorScheme()` / `darkColorScheme()`。
  static miuix.MiuixColors miuixColors(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final prefs = AppearancePreferences.instance;
    final seed = prefs.hasSystemColor
        ? prefs.systemAccent
        : prefs.expressiveSeed;
    if (seed == null) {
      return isDark ? miuix.darkColorScheme() : miuix.lightColorScheme();
    }
    if (_lastMiuixSeed != seed) {
      _miuixCache.clear();
      _lastMiuixSeed = seed;
    }
    return _miuixCache.putIfAbsent(
      brightness,
      () => miuix.miuixColorsFromSeed(
        seed: seed,
        paletteStyle: miuix.MiuixThemePaletteStyle.tonalSpot,
        dark: isDark,
      ),
    );
  }

  static ThemeData _miuixTheme(Brightness brightness, bool oled) {
    const tokens = AppStyleTokens.miuix();
    final isDark = brightness == Brightness.dark;
    final prefs = AppearancePreferences.instance;
    final monet = prefs.hasSystemColor || prefs.expressiveSeed != null;
    final mc = miuixColors(brightness);
    final primary = monet
        ? mc.primary
        : (isDark ? miuixAccentDark : miuixAccent);
    final onPrimary = monet
        ? mc.onPrimary
        : (isDark ? const Color(0xFF0A192F) : mc.onPrimary);
    final canvas = oled ? Colors.black : mc.surface;
    final surface = oled ? const Color(0xFF0C0C0E) : mc.surfaceContainer;
    final surfaceContainerLow = oled
        ? const Color(0xFF121215)
        : (isDark ? const Color(0xFF1A1A1C) : const Color(0xFFFAFAFA));
    final surfaceContainer = oled
        ? const Color(0xFF17171A)
        : mc.surfaceContainerHigh;
    final surfaceContainerHigh = oled
        ? const Color(0xFF1F1F23)
        : mc.surfaceContainerHighest;
    final surfaceContainerHighest = oled
        ? const Color(0xFF27272C)
        : (isDark ? const Color(0xFF3A3A3D) : mc.dividerLine);
    final ink = mc.onSurface;
    final muted = isDark ? const Color(0xFF959595) : const Color(0xFF666666);
    final line = oled ? const Color(0xFF2E2E34) : mc.dividerLine;

    final scheme = ColorScheme(
      brightness: brightness,
      primary: primary,
      onPrimary: onPrimary,
      primaryContainer: mc.tertiaryContainer,
      onPrimaryContainer: monet
          ? mc.onTertiaryContainer
          : (isDark ? mc.onPrimaryVariant : const Color(0xFF14489E)),
      secondary: monet
          ? mc.primaryVariant
          : (isDark ? const Color(0xFF70A7FF) : mc.primary),
      onSecondary: onPrimary,
      secondaryContainer: mc.tertiaryContainer,
      onSecondaryContainer: monet
          ? mc.onTertiaryContainer
          : (isDark ? mc.onPrimaryVariant : primary),
      tertiary: isDark ? mc.sliderKeyPointForeground : mc.primary,
      onTertiary: onPrimary,
      tertiaryContainer: mc.tertiaryContainer,
      onTertiaryContainer: mc.onTertiaryContainer,
      surface: surface,
      onSurface: ink,
      surfaceContainerLowest: oled
          ? Colors.black
          : (isDark ? mc.surface : mc.background),
      surfaceContainerLow: surfaceContainerLow,
      surfaceContainer: surfaceContainer,
      surfaceContainerHigh: surfaceContainerHigh,
      surfaceContainerHighest: surfaceContainerHighest,
      onSurfaceVariant: muted,
      outline: mc.outline,
      outlineVariant: oled ? const Color(0xFF3F3F47) : line,
      error: mc.error,
      onError: mc.onError,
      errorContainer: mc.errorContainer,
      onErrorContainer: mc.onErrorContainer,
    );

    return ThemeData(
      extensions: const [tokens],
      colorScheme: scheme,
      useMaterial3: true,
      scaffoldBackgroundColor: canvas,
      canvasColor: canvas,
      appBarTheme: AppBarTheme(
        backgroundColor: canvas,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: ink,
          letterSpacing: -0.2,
        ),
        iconTheme: IconThemeData(size: 22, color: ink),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: miuix.MiuixSquircleBorder(
          cornerRadius: tokens.panelRadius,
          side: oled ? BorderSide(color: line, width: 0.6) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: miuix.MiuixSquircleBorder(
          cornerRadius: 24,
          side: oled ? BorderSide(color: line, width: 0.6) : BorderSide.none,
        ),
        titleTextStyle: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: ink,
        ),
        contentTextStyle: TextStyle(fontSize: 14, color: muted, height: 1.45),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        modalBackgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        dragHandleColor: isDark
            ? const Color(0xFF4F4F54)
            : const Color(0xFFD0D0D0),
        dragHandleSize: const Size(36, 4),
      ),
      dividerTheme: DividerThemeData(color: line, thickness: 0.5, space: 1),
      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: isDark ? 0 : 4,
        shadowColor: Colors.black.withValues(alpha: 0.08),
        shape: miuix.MiuixSquircleBorder(
          cornerRadius: 16,
          side: oled || isDark
              ? BorderSide(color: line, width: 0.6)
              : BorderSide.none,
        ),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        dense: false,
        titleTextStyle: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w500,
          color: ink,
        ),
        subtitleTextStyle: TextStyle(fontSize: 12.5, color: muted),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: const miuix.MiuixSquircleBorder(cornerRadius: 14),
        backgroundColor: isDark
            ? const Color(0xFF2C2C30)
            : const Color(0xFF262629),
        contentTextStyle: const TextStyle(fontSize: 13, color: Colors.white),
        closeIconColor: Colors.white,
      ),
    );
  }

  static ThemeData _createBaseTheme(
    Brightness brightness, {
    bool einkMode = false,
    bool oledMode = false,
    AppThemeStyle style = AppThemeStyle.archive,
  }) {
    final tokens = AppStyleTokens.forStyle(style);
    if (einkMode) {
      return _createEinkTheme().copyWith(extensions: [tokens]);
    }
    final isDark = brightness == Brightness.dark;
    // OLED 纯黑只在深色下成立；浅色模式忽略该开关。
    final oled = oledMode && isDark;
    if (tokens.isExpressive) return _expressiveTheme(brightness, oled);
    if (tokens.isMiuix) return _miuixTheme(brightness, oled);
    final study = style == AppThemeStyle.study;
    // 书斋主色黛青；其余主题保持品牌橙。
    final primary = study
        ? (isDark ? studyAccentDark : studyAccent)
        : (isDark ? accentDark : accent);
    // 浅色画布与 HomePalette.canvas 同取档案纸 #F4F3EF（2026-11 首页重做）。
    // 只设 body 色的页面 AppBar（取 canvas）与 body 必须同色，否则拼成两截；
    // 深色 / OLED / 墨水屏本来就与 HomePalette.canvas 一致。
    final minimal = style == AppThemeStyle.minimal;
    final canvas = oled
        ? Colors.black
        : minimal
        ? (isDark ? const Color(0xFF111113) : const Color(0xFFF2F3F5))
        : study
        ? (isDark ? const Color(0xFF151E20) : const Color(0xFFF5F1E8))
        : style == AppThemeStyle.classic
        ? (isDark ? const Color(0xFF151517) : const Color(0xFFF6F6F6))
        : (isDark ? const Color(0xFF191919) : const Color(0xFFF4F3EF));
    final surface = oled
        ? const Color(0xFF0C0C0E)
        : minimal
        ? (isDark ? const Color(0xFF1B1B1E) : Colors.white)
        : study
        ? (isDark ? const Color(0xFF202C2E) : const Color(0xFFFBF8F2))
        : (isDark ? const Color(0xFF242427) : Colors.white);
    final surfaceContainerLow = oled
        ? const Color(0xFF121215)
        : minimal
        ? (isDark ? const Color(0xFF161619) : const Color(0xFFF7F8FA))
        : (isDark ? const Color(0xFF1C1C1F) : const Color(0xFFF7F5F0));
    final surfaceContainer = oled
        ? const Color(0xFF17171A)
        : minimal
        ? (isDark ? const Color(0xFF202024) : const Color(0xFFECEEF2))
        : (isDark ? const Color(0xFF242428) : const Color(0xFFF2EFE9));
    final surfaceContainerHigh = oled
        ? const Color(0xFF1F1F23)
        : minimal
        ? (isDark ? const Color(0xFF28282D) : const Color(0xFFE5E7EB))
        : (isDark ? const Color(0xFF2C2C32) : const Color(0xFFEBE7DF));
    final ink = minimal
        ? (isDark ? const Color(0xFFF4F4F5) : const Color(0xFF111827))
        : study
        ? (isDark ? const Color(0xFFEEE9E0) : const Color(0xFF2B2A27))
        : (isDark ? const Color(0xFFF5F1EB) : const Color(0xFF262522));
    final muted = minimal
        ? (isDark ? const Color(0xFF9A9AA2) : const Color(0xFF636A77))
        : study
        ? (isDark ? const Color(0xFFA8A39B) : const Color(0xFF6B655F))
        : (isDark ? const Color(0xFFA7A39E) : const Color(0xFF706C66));
    final line = oled
        ? (minimal ? const Color(0xFF27272C) : const Color(0xFF2E2E34))
        : minimal
        ? (isDark ? const Color(0xFF2C2C31) : const Color(0xFFE5E7EB))
        : study
        ? (isDark ? const Color(0xFF34383A) : const Color(0xFFE4DDD0))
        : (isDark ? const Color(0xFF333336) : const Color(0xFFE8E4DE));

    final scheme = ColorScheme(
      brightness: brightness,
      primary: primary,
      onPrimary: study && !isDark ? Colors.white : const Color(0xFF190D0A),
      primaryContainer: study
          ? (isDark ? const Color(0xFF19383F) : const Color(0xFFD7E9EB))
          : isDark
          ? const Color(0xFF381C17)
          : const Color(0xFFFFECE8),
      onPrimaryContainer: study
          ? (isDark ? const Color(0xFFCAECEF) : const Color(0xFF133237))
          : isDark
          ? const Color(0xFFFFDAD4)
          : const Color(0xFF410002),
      secondary: isDark ? const Color(0xFFE5806B) : const Color(0xFFD3513B),
      onSecondary: Colors.white,
      secondaryContainer: isDark
          ? const Color(0xFF33201C)
          : const Color(0xFFFFECE5),
      onSecondaryContainer: isDark
          ? const Color(0xFFFFDAD2)
          : const Color(0xFF3C0E07),
      tertiary: isDark ? const Color(0xFF7DB3EC) : const Color(0xFF4A90D9),
      onTertiary: Colors.white,
      surface: surface,
      onSurface: ink,
      surfaceContainerLowest: oled
          ? Colors.black
          : (isDark ? const Color(0xFF0F0F11) : Colors.white),
      surfaceContainerLow: surfaceContainerLow,
      surfaceContainer: surfaceContainer,
      surfaceContainerHigh: surfaceContainerHigh,
      surfaceContainerHighest: oled
          ? const Color(0xFF27272C)
          : (isDark ? const Color(0xFF34343A) : const Color(0xFFE4DFD6)),
      onSurfaceVariant: muted,
      outline: oled
          ? const Color(0xFF8A867F)
          : (isDark ? const Color(0xFF7A7670) : const Color(0xFF9E9A92)),
      // 描边比卡片底色亮一档：纯黑画布上仍能看出卡片 / 弹层边界。
      outlineVariant: oled ? const Color(0xFF3F3F47) : line,
      error: isDark ? const Color(0xFFFFB4AB) : const Color(0xFFBA1A1A),
      onError: isDark ? const Color(0xFF690005) : Colors.white,
      errorContainer: isDark
          ? const Color(0xFF93000A)
          : const Color(0xFFFFDAD6),
      onErrorContainer: isDark
          ? const Color(0xFFFFDAD6)
          : const Color(0xFF410002),
    );

    return ThemeData(
      extensions: [tokens],
      colorScheme: scheme,
      useMaterial3: true,
      scaffoldBackgroundColor: canvas,
      canvasColor: canvas,
      appBarTheme: AppBarTheme(
        backgroundColor: canvas,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: ink,
          letterSpacing: -0.2,
        ),
        iconTheme: IconThemeData(size: 22, color: ink),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: line, width: 0.6),
        ),
        clipBehavior: Clip.antiAlias,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: line, width: 0.6),
        ),
        titleTextStyle: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: ink,
        ),
        contentTextStyle: TextStyle(fontSize: 14, color: muted, height: 1.4),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        modalBackgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        dragHandleColor: line,
        dragHandleSize: const Size(36, 4),
      ),
      dividerTheme: DividerThemeData(color: line, thickness: 0.6, space: 1),
      // `PopupMenuButton` reads its shape from here, so the popup menus take
      // the same fill, hairline and corner radius as the cards around them.
      // `DropdownButton` does not: it draws its own menu with a 2dp radius and
      // no theme lookup at all, which is why the dropdowns need the shared
      // `AppDropdown` wrapper instead of a theme entry.
      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shadowColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: line, width: 0.6),
        ),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        dense: false,
        titleTextStyle: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w500,
          color: ink,
        ),
        subtitleTextStyle: TextStyle(fontSize: 12.5, color: muted),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        backgroundColor: isDark
            ? const Color(0xFF2C2C30)
            : const Color(0xFF2C2825),
        contentTextStyle: const TextStyle(fontSize: 13, color: Colors.white),
        closeIconColor: Colors.white,
      ),
    );
  }
}
