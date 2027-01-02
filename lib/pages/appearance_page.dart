import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/app_theme.dart';
import '../services/app_theme_style.dart';
import '../services/appearance_preferences.dart';
import '../services/renderer_capabilities.dart';
import '../services/theme_launcher_icon.dart';
import '../widgets/liquid_theme_reveal.dart';
import '../widgets/home/home_design.dart';
import '../widgets/expressive/expressive_button_group.dart';
import '../widgets/settings/settings_presentation.dart';
import '../widgets/settings/settings_widgets.dart';
import 'theme_editor_page.dart';
import 'resume_settings_page.dart';
import 'theme_page.dart';

/// The mode selects a workspace, while the style store owns the actual
/// selection. Opening custom controls never installs a blank theme.
class AppearancePage extends StatefulWidget {
  const AppearancePage({super.key, this.store});
  final AppThemeStyleStore? store;

  @override
  State<AppearancePage> createState() => _AppearancePageState();
}

class _AppearancePageState extends State<AppearancePage> {
  static const _modeKey = 'appearance_built_in';
  static const _icons = {
    'theme': '跟随主题',
    'default': '默认',
    'archive': '档案',
    'study': '书斋',
    'minimal': '极简',
  };
  AppThemeStyleStore get store => widget.store ?? AppThemeStyleStore.instance;
  final prefs = AppearancePreferences.instance;
  bool _builtIn = false;
  bool _expanded = false;
  bool _busy = false;
  bool? _supportsIcons;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    await store.load();
    try {
      final storage = await SharedPreferences.getInstance();
      if (mounted && !_busy && store.selectedId == null) {
        setState(
          () => _builtIn =
              store.lastPackageId != null || storage.get(_modeKey) == true,
        );
      }
    } catch (_) {
      // The selected package remains available if this local hint is missing.
    }
    final supported = await ThemeLauncherIconService.isSupported();
    if (supported) await ThemeLauncherIconService.currentIcon();
    if (mounted) setState(() => _supportsIcons = supported);
  }

  void _error(String message) {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      _error('设置未能保存，请重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _switchMode(bool builtIn) => _run(() async {
    final storage = await SharedPreferences.getInstance();
    if (!mounted ||
        einkModeNotifier.value ||
        builtIn == (_builtIn && store.selectedId == null)) {
      return;
    }
    if (builtIn && store.selectedId != null) {
      if (!await store.select(store.value)) {
        throw StateError('Built-in selection');
      }
    } else if (!builtIn && store.selectedId == null) {
      final id = store.lastPackageId;
      if (id != null) {
        if (!await store.selectPackage(id)) {
          throw StateError('Package selection');
        }
      }
    }
    if (mounted) setState(() => _builtIn = builtIn);
    if (!await storage.setBool(_modeKey, builtIn)) throw StateError('Mode');
  });

  Future<void> _display(ThemeMode value) => _run(() async {
    LiquidThemeReveal.setOrigin(context);
    await setAppAppearance(mode: value);
  });

  Future<void> _edit([Brightness? background]) async {
    if (einkModeNotifier.value) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ThemeEditorPage(
          store: store,
          baseStyle: store.value,
          package: store.selectedPackage,
          backgroundMode: background,
        ),
      ),
    );
  }

  Future<void> _manage() async {
    final before = store.selectedId;
    final style = store.value;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => ThemePage(store: store)));
    if (!mounted) return;
    if (store.selectedId != null ||
        before != store.selectedId ||
        style != store.value) {
      final builtIn = store.selectedId == null;
      setState(() => _builtIn = builtIn);
      await _run(() async {
        final storage = await SharedPreferences.getInstance();
        if (!await storage.setBool(_modeKey, builtIn)) throw StateError('Mode');
      });
    }
  }

  Future<void> _choose<T extends Object>(
    String title,
    T current,
    Map<T, String> options,
    Future<void> Function(T) save, {
    bool retryCurrent = false,
  }) async {
    final result = await showModalBottomSheet<T>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 19,
                  ),
                ),
              ),
              for (final entry in options.entries)
                ListTile(
                  key: ValueKey('appearance-option-${entry.key}'),
                  title: Text(
                    entry.value,
                    style: TextStyle(
                      fontFamily:
                          title == '界面字体' &&
                              !['theme', 'system'].contains(entry.key)
                          ? entry.key.toString()
                          : null,
                    ),
                  ),
                  selected: current == entry.key,
                  trailing: current == entry.key
                      ? const Icon(Icons.check_rounded)
                      : null,
                  onTap: () => Navigator.pop(context, entry.key),
                ),
            ],
          ),
        ),
      ),
    );
    if (mounted && result != null && (retryCurrent || current != result)) {
      await _run(() => save(result));
    }
  }

  Future<void> _chooseSeed() async {
    final next = await pickExpressiveSeed(context, AppTheme.expressiveSeed);
    if (!mounted || next == null || next == AppTheme.expressiveSeed) return;
    await _run(() => prefs.setExpressiveSeed(next));
  }

  Future<void> _icon() async {
    if (_supportsIcons != true) {
      _error('当前设备不支持切换桌面图标');
      return;
    }
    await _choose(
      '切换图标',
      store.iconOverride ?? 'theme',
      _icons,
      (icon) async {
        if (!await store.setLauncherOverride(icon == 'theme' ? null : icon)) {
          _error('图标切换失败，请检查系统权限');
        }
      },
      retryCurrent:
          ThemeLauncherIconService.activeIcon.value !=
          store.desiredLauncherIcon,
    );
  }

  @override
  Widget build(BuildContext context) =>
      SettingsSurfaceTheme(child: Builder(builder: _buildContent));

  Widget _buildContent(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      store,
      ThemeLauncherIconService.activeIcon,
      prefs,
      themeModeNotifier,
      einkModeNotifier,
      effectsMode,
      lowRamDevice,
      softwareGpuRenderingNotifier,
    ]),
    builder: (context, _) {
      final palette = HomePalette.of(context);
      final ink = palette.eink;
      final lite = useLightEffects || ink || MediaQuery.highContrastOf(context);
      final builtIn = ink || (_builtIn && store.selectedId == null);
      final presentation = store.selectedPackage?.presentation(
        Theme.of(context).brightness,
      );
      final fonts = AppearancePreferences.fontOptions;
      final font = prefs.systemFontUnavailable
          ? '已用默认字体，重新选择可重试'
          : fonts[prefs.font]!;
      final iconName = ThemeLauncherIconService.activeIcon.value;
      final iconMismatch =
          _supportsIcons == true && iconName != store.desiredLauncherIcon;
      final padding = MediaQuery.paddingOf(context);
      final accent = ink ? palette.ink : Theme.of(context).colorScheme.primary;
      return SettingsPresentation(
        child: SettingsScaffold(
          title: '外观',
          body: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              16 + padding.left,
              10,
              16 + padding.right,
              24 + padding.bottom,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!ink) ...[
                  CurrentThemeCard(
                    selectedStyle: store.value,
                    selectedPackage: store.selectedPackage,
                    eink: false,
                    compact: true,
                  ),
                  const SizedBox(height: 14),
                  SettingsGroupCard(
                    showDividers: false,
                    children: [
                      _Segments<bool>(
                        title: '主题模式',
                        value: builtIn,
                        options: const {
                          false: (LucideIcons.palette, '自定义'),
                          true: (LucideIcons.layout_grid, '内置'),
                        },
                        onSelect: _switchMode,
                      ),
                      _Segments<ThemeMode>(
                        title: '显示模式',
                        value: themeModeNotifier.value,
                        options: const {
                          ThemeMode.system: (LucideIcons.contrast, '跟随'),
                          ThemeMode.light: (LucideIcons.sun, '日间'),
                          ThemeMode.dark: (LucideIcons.moon, '夜间'),
                        },
                        onSelect: _display,
                      ),
                      const SizedBox(height: 14),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],
                SettingsGroupCard(
                  indent: 48,
                  children: [
                    if (ink)
                      SettingsRow(
                        icon: LucideIcons.book_open,
                        title: '墨水屏模式',
                        subtitle: '切换到跟随系统以恢复彩色外观',
                        onTap: () => _display(ThemeMode.system),
                      ),
                    if (ink)
                      SettingsRow(
                        icon: Icons.swap_vert,
                        title: '悬浮滚动按钮',
                        subtitle: '点按上下滚动，拖动贴边。适用于首页、书评、书架和搜索结果',
                        trailing: SettingsSwitch(
                          semanticLabel: '悬浮滚动按钮',
                          value: prefs.einkScroll,
                          onChanged: (v) => _run(() => prefs.setEinkScroll(v)),
                        ),
                        onTap: () =>
                            _run(() => prefs.setEinkScroll(!prefs.einkScroll)),
                      ),
                    if (builtIn &&
                        !ink &&
                        store.value == AppThemeStyle.expressive &&
                        prefs.systemAccent != null)
                      SettingsRow(
                        icon: Icons.color_lens_rounded,
                        title: '系统动态取色',
                        subtitle: prefs.expressiveSeed == null
                            ? '关闭后使用品牌色'
                            : '关闭后使用自选主题色',
                        trailing: SettingsSwitch(
                          semanticLabel: '系统动态取色',
                          value: prefs.useSystemColor,
                          onChanged: (v) =>
                              _run(() => prefs.setUseSystemColor(v)),
                        ),
                        onTap: () => _run(
                          () => prefs.setUseSystemColor(!prefs.useSystemColor),
                        ),
                      ),
                    if (builtIn &&
                        !ink &&
                        store.value == AppThemeStyle.expressive &&
                        !prefs.hasSystemColor)
                      SettingsRow(
                        key: const ValueKey('expressive-seed'),
                        title: '主题色',
                        icon: Icons.palette_rounded,
                        subtitle: prefs.expressiveSeed == null
                            ? '使用品牌色'
                            : '根据所选颜色生成浅色和深色配色',
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (prefs.expressiveSeed != null)
                              IconButton(
                                tooltip: '恢复品牌色',
                                icon: const Icon(Icons.restore_rounded),
                                onPressed: () =>
                                    _run(() => prefs.setExpressiveSeed(null)),
                              ),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: AppTheme.expressiveSeed,
                                border: Border.all(color: palette.line),
                              ),
                              child: const SizedBox.square(dimension: 28),
                            ),
                          ],
                        ),
                        onTap: _chooseSeed,
                      ),
                    if (builtIn)
                      for (final style in AppThemeStyle.values)
                        SettingsRow(
                          title: style.label,
                          subtitle: style.description,
                          icon: switch (style) {
                            AppThemeStyle.classic => LucideIcons.layout_grid,
                            AppThemeStyle.archive => LucideIcons.square_library,
                            AppThemeStyle.minimal =>
                              LucideIcons.panels_top_left,
                            AppThemeStyle.study => LucideIcons.book_open,
                            AppThemeStyle.expressive =>
                              Icons.auto_awesome_rounded,
                            AppThemeStyle.miuix => LucideIcons.layers,
                          },
                          trailing: Semantics(
                            selected: store.value == style,
                            child: Icon(
                              store.value == style
                                  ? Icons.check_circle_rounded
                                  : Icons.circle_outlined,
                              size: 20,
                              color: store.value == style
                                  ? accent
                                  : palette.line,
                            ),
                          ),
                          onTap: () => _run(() async {
                            if (!await store.select(style)) {
                              throw StateError('Theme selection');
                            }
                          }),
                        )
                    else ...[
                      _Option(
                        icon: LucideIcons.swatch_book,
                        title: '主题管理',
                        value: '已安装 ${store.themes.length} 项',
                        onTap: _manage,
                      ),
                      _Option(
                        icon: LucideIcons.palette,
                        title: '自定义颜色',
                        value: '日间与夜间配色',
                        onTap: () => _edit(),
                      ),
                      SettingsRow(
                        icon: LucideIcons.image,
                        title: '自定义背景',
                        trailing: Icon(
                          _expanded
                              ? LucideIcons.chevron_up
                              : LucideIcons.chevron_down,
                          size: 18,
                          color: palette.muted,
                        ),
                        onTap: () => setState(() => _expanded = !_expanded),
                      ),
                      if (_expanded)
                        for (final brightness in [
                          Brightness.light,
                          Brightness.dark,
                        ])
                          ColoredBox(
                            color: palette.canvas.withValues(alpha: .6),
                            child: _Option(
                              icon: brightness == Brightness.light
                                  ? LucideIcons.sun
                                  : LucideIcons.moon,
                              title: brightness == Brightness.light
                                  ? '日间背景'
                                  : '夜间背景',
                              value:
                                  presentation?.background(brightness).path ==
                                      null
                                  ? '未设置'
                                  : '已设置',
                              onTap: () => _edit(brightness),
                            ),
                          ),
                    ],
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
                  child: Text(
                    '通用外观',
                    style: TextStyle(
                      color: palette.muted,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                SettingsGroupCard(
                  indent: 48,
                  children: [
                    _Option(
                      title: '组件材质',
                      icon: LucideIcons.layers,
                      value: lite ? '轻量显示 · 已暂停玻璃效果' : prefs.material.label,
                      onTap: () => _choose('组件材质', prefs.material, {
                        for (final m in ComponentMaterial.values) m: m.label,
                      }, prefs.setMaterial),
                    ),
                    SettingsRow(
                      title: '切换图标',
                      icon: LucideIcons.app_window,
                      subtitle: _supportsIcons == false
                          ? '当前设备不支持切换桌面图标'
                          : iconMismatch
                          ? '图标未同步，点按可重试'
                          : null,
                      enabled: _supportsIcons != false,
                      trailing:
                          _supportsIcons == true &&
                              iconName == 'default' &&
                              !ink
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(9),
                                  child: Image.asset(
                                    'assets/images/app_logo.webp',
                                    width: 30,
                                    height: 30,
                                  ),
                                ),
                                if (!isMaterialSettings(palette)) ...[
                                  const SizedBox(width: 6),
                                  Icon(
                                    LucideIcons.chevron_right,
                                    size: 18,
                                    color: palette.muted,
                                  ),
                                ],
                              ],
                            )
                          : null,
                      value:
                          _supportsIcons == true &&
                              (iconName != 'default' || ink)
                          ? _icons[iconName]
                          : null,
                      showChevron: _supportsIcons == true,
                      onTap: _icon,
                    ),
                    _Option(
                      icon: LucideIcons.a_large_small,
                      title: '字体大小',
                      value: '${_factor(prefs.scale)} 倍',
                      onTap: () => _choose('字体大小', prefs.scale, {
                        for (final scale in AppearancePreferences.scales)
                          scale: '${_factor(scale)} 倍',
                      }, prefs.setScale),
                    ),
                    _Option(
                      icon: LucideIcons.type,
                      title: '界面字体',
                      value: font,
                      onTap: () => _choose(
                        '界面字体',
                        prefs.font,
                        fonts,
                        prefs.setFont,
                        retryCurrent: prefs.systemFontUnavailable,
                      ),
                    ),
                    SettingsRow(
                      key: const ValueKey('appearance-resume-card'),
                      title: '续读卡片',
                      subtitle: '卡片样式、自动收起与展示行为',
                      icon: LucideIcons.book_open,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const ResumeSettingsPage(),
                        ),
                      ),
                    ),
                    if (prefs.supportsPredictiveBackSetting)
                      SettingsRow(
                        title: '预测性返回动画',
                        icon: Icons.swipe_right_rounded,
                        subtitle: ink ? '墨水屏模式下已暂停' : '侧滑返回时，跟随手势预览上一个页面',
                        enabled: !ink,
                        trailing: SettingsSwitch(
                          semanticLabel: '预测性返回动画',
                          value: !ink && prefs.predictiveBack,
                          onChanged: ink
                              ? null
                              : (v) => _run(() => prefs.setPredictiveBack(v)),
                        ),
                        onTap: ink
                            ? null
                            : () => _run(
                                () => prefs.setPredictiveBack(
                                  !prefs.predictiveBack,
                                ),
                              ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  static String _factor(int scale) =>
      (scale / 100).toStringAsFixed(scale % 10 == 0 ? 1 : 2);
}

/// Prefer a right-aligned value. Large text and long imported font names
/// use the full line below the title to avoid squeezing the label.
class _Option extends StatelessWidget {
  const _Option({
    required this.icon,
    required this.title,
    required this.value,
    required this.onTap,
  });
  final IconData icon;
  final String title, value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final wrap =
        MediaQuery.textScalerOf(context).scale(14) > 17 ||
        value.length > 8 ||
        MediaQuery.sizeOf(context).width < 350;
    return SettingsRow(
      icon: icon,
      title: title,
      subtitle: wrap ? value : null,
      value: wrap ? null : value,
      onTap: onTap,
    );
  }
}

class _Segments<T> extends StatelessWidget {
  const _Segments({
    required this.title,
    required this.value,
    required this.options,
    required this.onSelect,
  });
  final String title;
  final T value;
  final Map<T, (IconData, String)> options;
  final ValueChanged<T> onSelect;
  @override
  Widget build(BuildContext context) {
    final p = HomePalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final contrast = MediaQuery.highContrastOf(context);
    final accent = p.custom == null && !p.isStudy && !p.dark
        ? p.accentText
        : scheme.primary;
    final expressive = p.isExpressive && !p.eink;
    final radius = p.isArchive ? 4.0 : 12.0;
    final big = MediaQuery.textScalerOf(context).scale(15) > 20;
    Widget button(T option, IconData icon, String label) {
      final selected = value == option;
      final color = selected ? (contrast ? p.surface : accent) : p.muted;
      return Expanded(
        child: Semantics(
          selected: selected,
          button: true,
          inMutuallyExclusiveGroup: true,
          child: Material(
            color: selected
                ? (contrast ? p.ink : p.surface)
                : Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radius - 2),
              side: selected
                  ? BorderSide(color: p.line, width: .6)
                  : BorderSide.none,
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: ValueKey('appearance-$option'),
              onTap: () => onSelect(option),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 40),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 6,
                      horizontal: 2,
                    ),
                    child: Wrap(
                      spacing: 6,
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (!big) Icon(icon, size: 17, color: color),
                        Text(
                          label,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                            fontSize: 14,
                            color: color,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: p.ink,
              fontSize: 15,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 9),
          if (expressive && !big)
            ExpressiveButtonGroup(
              background: p.canvas,
              segments: [
                for (final option in options.entries)
                  ExpressiveSegment(
                    key: ValueKey('appearance-${option.key}'),
                    label: option.value.$2,
                    icon: option.value.$1,
                    selected: value == option.key,
                    onTap: () => onSelect(option.key),
                  ),
              ],
            )
          else
            DecoratedBox(
              decoration: BoxDecoration(
                color: p.canvas,
                borderRadius: BorderRadius.circular(radius),
              ),
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: Row(
                  children: [
                    for (final option in options.entries)
                      button(option.key, option.value.$1, option.value.$2),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
