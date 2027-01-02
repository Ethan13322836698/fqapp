import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_miuix/miuix.dart' show MiuixBackdrop;
import 'package:material_ui/material_ui.dart';

import '../services/shell_layout.dart';
import '../l10n/app_localizations.dart';
import '../services/app_theme.dart';
import '../services/app_style_tokens.dart';
import '../services/frame_stats.dart';
import '../services/renderer_capabilities.dart';
import '../services/theme_package.dart';
import 'classic_shell_dock.dart';
import 'app_ui/app_ui_scope.dart';
import 'expressive/expressive_navigation.dart';
import 'home/home_design.dart';
import 'minimal_shell_dock.dart';
import 'miuix/miuix_shell_dock.dart';
import 'theme_package_dock.dart';
import 'wenku/src/easy_glass.dart';
import 'wenku/wenku_ui.dart';

/// 主壳层底部导航：上游 Wenku8 `HomeShell` 的 `GlassDock` + `DockUnderlay`，
/// 入口换成 fqapp 的首页 / 短剧 / 书架 / 我的。
class ShellDock extends StatelessWidget {
  const ShellDock({
    super.key,
    this.layout = const ShellLayout(),
    required this.selectedIndex,
    required this.onSelected,
    required this.overVideo,
    required this.staticMaterial,
    this.miuixBackdrop,
    this.animating = false,
    this.showDrama = true,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  /// 短剧推荐频道背后是全屏视频流：dock 按深色外观绘制。
  final bool overVideo;

  /// 背后每帧都在变（视频流）或是 OLED 纯黑画布时，不跑实时折射/模糊，
  /// 改用上游轻量模式的同色底板。
  final bool staticMaterial;

  final MiuixBackdrop? miuixBackdrop;
  final bool animating;
  final bool showDrama;
  final ShellLayout layout;

  List<int> get _tabs => layout.visibleIds(showDrama);
  int get _displayIndex =>
      _tabs.indexOf(selectedIndex).clamp(0, _tabs.length - 1);
  void _selectDisplayIndex(int index) => onSelected(_tabs[index]);

  List<GlassDockItem> _localizedItems(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return [
      GlassDockItem(CupertinoIcons.house, l10n.navHome),
      GlassDockItem(
        CupertinoIcons.play,
        l10n.navDrama,
        symbol: ArchiveSymbol.play,
      ),
      GlassDockItem(
        CupertinoIcons.book,
        l10n.navBookshelf,
        symbol: ArchiveSymbol.shelf,
      ),
      GlassDockItem(CupertinoIcons.person_crop_circle, l10n.navMine),
    ];
  }

  static const _lightweight = PerformancePreferences(
    enabled: true,
    effects: {
      PerformanceEffect.motion,
      PerformanceEffect.animatedIcons,
      PerformanceEffect.shelf3d,
    },
  );

  @override
  Widget build(BuildContext context) {
    // Record the dock build time for debug frame diagnostics.
    // release 下 enabled 恒假，连 Stopwatch 都不创建。
    if (!FrameStats.enabled) return _buildShell(context);
    final watch = Stopwatch()..start();
    final result = _buildShell(context);
    FrameStats.mark(
      'dock build ${watch.elapsedMicroseconds ~/ 1000}ms '
      'anim=$animating static=$staticMaterial overVideo=$overVideo',
    );
    return result;
  }

  Widget _buildShell(BuildContext context) {
    final presentation = Theme.of(context).extension<ThemePresentation>();
    final tokens = AppStyleTokens.of(context);
    final configured = presentation?.dock;
    final expressive = AppUiScope.isExpressive(context);
    final docked = expressive || tokens.isMinimal;
    final floating = layout.floating ?? configured?.floating ?? !docked;
    final opaque =
        !PerformanceScope.of(context).blur ||
        MediaQuery.highContrastOf(context) ||
        oledActive() ||
        usesSoftwareGpuRendering;
    // Keep each built-in dock's native gestures whenever its shape supports
    // the requested appearance. A custom package owns its nav icons.
    if (!einkModeNotifier.value &&
        (presentation != null || (layout.customDock && floating == docked))) {
      return ThemePackageDock(
        layout: layout,
        spec: ThemeDockSpec(
          floating: floating,
          opacity: opaque
              ? 1
              : layout.opacity ??
                    configured?.opacity ??
                    (docked
                        ? 1.0
                        : Theme.of(context).brightness == Brightness.dark
                        ? .72
                        : .82),
          bottomInset: layout.bottomInset ?? configured?.bottomInset ?? 0,
          position: configured?.position ?? 'center',
        ),
        navigation: presentation?.navigation ?? const ThemeNavigationSpec(),
        selectedIndex: selectedIndex,
        onSelected: onSelected,
        showDrama: showDrama,
        overVideo: overVideo,
      );
    }
    if (expressive) {
      final palette = HomePalette.of(context);
      final l10n = AppLocalizations.of(context);
      final scheme = Theme.of(context).colorScheme;
      final video = overVideo && !palette.eink;
      final surface = video ? Colors.black : palette.canvas;
      final labels = [
        l10n.navHome,
        l10n.navDrama,
        l10n.navBookshelf,
        l10n.navMine,
      ];
      const icons = [
        (Icons.home_outlined, Icons.home_rounded),
        (Icons.movie_outlined, Icons.movie_rounded),
        (Icons.auto_stories_outlined, Icons.auto_stories_rounded),
        (Icons.person_outline_rounded, Icons.person_rounded),
      ];
      final selectedInk = palette.eink
          ? Colors.white
          : scheme.onSecondaryContainer;
      final unselectedInk = video ? Colors.white70 : palette.muted;
      return ColoredBox(
        color: surface.withValues(
          alpha: opaque || palette.eink ? 1 : layout.opacity ?? 1,
        ),
        child: Padding(
          padding: EdgeInsets.only(bottom: layout.bottomInset ?? 0),
          child: ExpressiveNavigation(
            tabs: _tabs,
            selectedIndex: _displayIndex,
            color: palette.eink ? Colors.black : scheme.secondaryContainer,
            child: NavigationBar(
              key: const ValueKey('expressive-navigation-bar'),
              height: 68,
              backgroundColor: Colors.transparent,
              elevation: 0,
              surfaceTintColor: Colors.transparent,
              animationDuration:
                  palette.eink || MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 320),
              indicatorColor: Colors.transparent,
              indicatorShape: const StadiumBorder(),
              labelTextStyle: WidgetStateProperty.resolveWith((states) {
                final selected = states.contains(WidgetState.selected);
                return TextStyle(
                  fontSize: 12,
                  height: 16 / 12,
                  color: selected
                      ? (video ? Colors.white : palette.ink)
                      : unselectedInk,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                );
              }),
              selectedIndex: _displayIndex,
              onDestinationSelected: _selectDisplayIndex,
              destinations: [
                for (final id in _tabs)
                  NavigationDestination(
                    icon: Icon(icons[id].$1, color: unselectedInk),
                    selectedIcon: Icon(icons[id].$2, color: selectedInk),
                    label: labels[id],
                  ),
              ],
            ),
          ),
        ),
      );
    }
    if (tokens.isMiuix) {
      return MiuixShellDock(
        tabs: _tabs,
        backdrop: opaque || staticMaterial ? null : miuixBackdrop,
        opacity: opaque ? 1 : layout.opacity,
        bottomInset: layout.bottomInset ?? 0,
        selectedIndex: _displayIndex,
        onSelected: _selectDisplayIndex,
        overVideo: overVideo,
        showDrama: showDrama,
      );
    }
    if (tokens.isMinimal) {
      return MinimalShellDock(
        tabs: _tabs,
        opacity: opaque ? 1 : layout.opacity,
        bottomInset: layout.bottomInset ?? 0,
        selectedIndex: _displayIndex,
        onSelected: _selectDisplayIndex,
        overVideo: overVideo,
        showDrama: showDrama,
      );
    }
    if (tokens.isClassic) {
      return ClassicShellDock(
        key: ValueKey(_tabs.join()),
        tabs: _tabs,
        opacity: opaque ? 1 : layout.opacity,
        bottomInset: layout.bottomInset ?? 0,
        selectedIndex: _displayIndex,
        onSelected: _selectDisplayIndex,
        overVideo: overVideo,
        showDrama: showDrama,
      );
    }
    final glass = GlassAppearance.of(context);
    Widget dock = WenkuScope(
      entrance: false,
      performance: usesSoftwareGpuRendering
          ? const PerformancePreferences(enabled: true)
          : staticMaterial
          ? _lightweight
          : const PerformancePreferences(),
      child: KeyedSubtree(
        key: ValueKey(layout.order.map((t) => t.name).join()),
        child: GlassAppearance(
          blur: glass.blur,
          opacity: opaque ? 1 : layout.opacity ?? glass.opacity,
          child: Builder(builder: _buildDock),
        ),
      ),
    );
    if (overVideo && Theme.of(context).brightness != Brightness.dark) {
      dock = Theme(
        data: Theme.of(context).copyWith(brightness: Brightness.dark),
        child: dock,
      );
    }
    return dock;
  }

  Widget _buildDock(BuildContext context) {
    final items = _localizedItems(context);
    final padding = MediaQuery.paddingOf(context);
    final eink = WenkuTheme.isEinkOf(context);
    final gap = eink ? 0.0 : layout.bottomInset ?? 0.0;
    final underlay =
        !staticMaterial &&
        !eink &&
        !MediaQuery.highContrastOf(context) &&
        PerformanceScope.of(context).edgeBlur;
    final blur = GlassAppearance.of(context).blur;
    return SizedBox(
      height: DockLayout.underlayExtentOf(context) + gap,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (underlay)
            Positioned.fill(
              child: IgnorePointer(
                key: const ValueKey('dock-underlay'),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final plateau =
                        DockLayout.bottomPaddingOf(context, viewPadding: true) +
                        gap;
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        EasyScrollEdge(
                          blur: blur,
                          plateau: plateau,
                          fromBottom: true,
                          child: const SizedBox.expand(),
                        ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                              colors: [
                                Colors.black.withValues(
                                  alpha: DockLayout.edgeShadeOpacity,
                                ),
                                Colors.black.withValues(
                                  alpha: DockLayout.edgeShadeOpacity,
                                ),
                                Colors.transparent,
                              ],
                              stops: [
                                0,
                                (plateau / constraints.maxHeight).clamp(
                                  0.0,
                                  1.0,
                                ),
                                1,
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                22 + padding.left,
                0,
                22 + padding.right,
                DockLayout.bottomPaddingOf(context) + gap,
              ),
              child: GlassDock(
                key: const ValueKey('liquid-dock'),
                selectedIndex: _displayIndex,
                reduceMotion: eink || usesSoftwareGpuRendering,
                onSelected: _selectDisplayIndex,
                onReselected: _selectDisplayIndex,
                items: [for (final id in _tabs) items[id]],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// OLED 纯黑只在深色外观下生效；无硬件 GPU（软件 GLES）也改用静态底板，
/// 避免把液态玻璃着色器与实时模糊交给 CPU 光栅化。
bool shellDockStaticMaterial({required bool overVideo}) =>
    overVideo || oledActive() || usesSoftwareGpuRendering;
