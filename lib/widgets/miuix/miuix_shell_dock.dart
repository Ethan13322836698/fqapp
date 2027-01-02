import 'package:flutter_miuix/miuix.dart'
    show
        MiuixBackdrop,
        MiuixGlassNavigationBar,
        MiuixGlassNavigationItem,
        MiuixNavigationBar,
        MiuixNavigationBarColors,
        MiuixNavigationBarItem,
        MiuixTheme,
        MiuixThemeData;
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../services/app_theme.dart';
import '../home/home_design.dart';

/// KernelSU 风格 Miuix 底部导航栏：常规模式使用 `flutter_miuix` 的悬浮柔光玻璃
/// [MiuixGlassNavigationBar]（配合 [MiuixBackdrop] 实时背景模糊与边缘高光），
/// 墨水屏与高对比度回退平面 [MiuixNavigationBar]。
class MiuixShellDock extends StatefulWidget {
  const MiuixShellDock({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    required this.overVideo,
    this.backdrop,
    this.showDrama = true,
    this.tabs,
    this.opacity,
    this.bottomInset = 0,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool overVideo;
  final MiuixBackdrop? backdrop;
  final bool showDrama;
  final List<int>? tabs;
  final double? opacity;
  final double bottomInset;

  @override
  State<MiuixShellDock> createState() => _MiuixShellDockState();
}

class _MiuixShellDockState extends State<MiuixShellDock> {
  final _barKey = GlobalKey();
  bool _selectedOnPointer = false;

  List<(IconData, IconData, String)> _itemsFor(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final all = [
      (Icons.home_outlined, Icons.home_rounded, l10n.navHome),
      (Icons.movie_outlined, Icons.movie_rounded, l10n.navDrama),
      (
        Icons.auto_stories_outlined,
        Icons.auto_stories_rounded,
        l10n.navBookshelf,
      ),
      (Icons.person_outline_rounded, Icons.person_rounded, l10n.navMine),
    ];
    return [
      for (final id in widget.tabs ?? [0, if (widget.showDrama) 1, 2, 3])
        all[id],
    ];
  }

  void _handlePointerUp(PointerUpEvent event) {
    if (_selectedOnPointer) return;
    final box = _barKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.size.contains(box.globalToLocal(event.position))) {
      return;
    }
    // MiuixGlassNavigationBar skips onSelect when re-tapping the active tab.
    widget.onSelected(widget.selectedIndex);
  }

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final eink = einkModeNotifier.value;
    final highContrast = MediaQuery.highContrastOf(context);
    final darkSurface = palette.dark || widget.overVideo;
    final brightness = darkSurface && !eink
        ? Brightness.dark
        : Brightness.light;
    final miuixData = MiuixThemeData.of(brightness);
    final colors = miuixData.colors;
    final items = _itemsFor(context);

    if (eink || highContrast) {
      final bg = eink ? Colors.white : palette.surface;
      final content = eink ? Colors.black : palette.ink;
      final divider = eink ? Colors.black : palette.line;
      return MiuixTheme(
        data: miuixData,
        child: ColoredBox(
          key: const ValueKey('miuix-navigation-bar'),
          color: bg,
          child: Padding(
            padding: EdgeInsets.only(bottom: widget.bottomInset),
            child: MediaQuery.withClampedTextScaling(
              // shortcut: flutter_miuix MiuixNavigationBarItem fixes itemHeight=64dp; remove if upstream allows taller items
              maxScaleFactor: 1.25,
              child: MiuixNavigationBar(
                color: Colors.transparent,
                colors: MiuixNavigationBarColors(
                  background: Colors.transparent,
                  floatingBackground: bg,
                  content: content,
                  divider: divider,
                ),
                children: [
                  for (final (index, item) in items.indexed)
                    MiuixNavigationBarItem(
                      selected: index == widget.selectedIndex,
                      onPressed: () => widget.onSelected(index),
                      icon: Icon(
                        index == widget.selectedIndex ? item.$2 : item.$1,
                      ),
                      label: item.$3,
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return MiuixTheme(
      data: miuixData,
      child: SafeArea(
        key: const ValueKey('miuix-navigation-bar'),
        top: false,
        left: false,
        right: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(24, 6, 24, 12 + widget.bottomInset),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Listener(
                key: _barKey,
                onPointerDown: (_) => _selectedOnPointer = false,
                onPointerUp: _handlePointerUp,
                child: MiuixGlassNavigationBar(
                  backdrop: widget.backdrop,
                  alpha: widget.opacity ?? 1,
                  selectedIndex: widget.selectedIndex,
                  selectedColor: colors.primary,
                  unselectedColor: widget.overVideo
                      ? Colors.white.withValues(alpha: 0.72)
                      : colors.onSurfaceContainer,
                  onSelect: (index) {
                    _selectedOnPointer = true;
                    widget.onSelected(index);
                  },
                  items: [
                    for (final (index, item) in items.indexed)
                      MiuixGlassNavigationItem(
                        icon: Icon(
                          index == widget.selectedIndex ? item.$2 : item.$1,
                        ),
                        label: item.$3,
                        contentDescription: item.$3,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
