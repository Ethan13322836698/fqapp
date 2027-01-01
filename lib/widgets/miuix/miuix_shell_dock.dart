import 'package:flutter_miuix/miuix.dart'
    show
        MiuixNavigationBar,
        MiuixNavigationBarColors,
        MiuixNavigationBarItem,
        MiuixTheme,
        MiuixThemeData;
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../services/app_theme.dart';
import '../home/home_design.dart';

/// Miuix 底部导航栏：直接复用 `flutter_miuix` 的 [MiuixNavigationBar]。
class MiuixShellDock extends StatelessWidget {
  const MiuixShellDock({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    required this.overVideo,
    this.showDrama = true,
    this.tabs,
    this.opacity,
    this.bottomInset = 0,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool overVideo;
  final bool showDrama;
  final List<int>? tabs;
  final double? opacity;
  final double bottomInset;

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
      for (final id in tabs ?? [0, if (showDrama) 1, 2, 3]) all[id],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final eink = einkModeNotifier.value;
    final darkSurface = palette.dark || overVideo;
    final miuixData = MiuixThemeData.of(
      darkSurface && !eink ? Brightness.dark : Brightness.light,
    );
    final baseBg = eink
        ? Colors.white
        : overVideo
        ? const Color(0xFF121214)
        : palette.oled && palette.dark
        ? const Color(0xFF0C0C0E)
        : miuixData.colors.surface;
    final bg = baseBg.withValues(alpha: eink ? 1 : opacity ?? baseBg.a);
    final content = eink
        ? Colors.black
        : overVideo
        ? Colors.white
        : miuixData.colors.onSurfaceContainer;
    final divider = eink
        ? Colors.black
        : overVideo
        ? Colors.white.withValues(alpha: 0.12)
        : miuixData.colors.dividerLine;
    final items = _itemsFor(context);

    return MiuixTheme(
      data: miuixData,
      child: ColoredBox(
        key: const ValueKey('miuix-navigation-bar'),
        color: bg,
        child: Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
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
                    selected: index == selectedIndex,
                    onPressed: () => onSelected(index),
                    icon: Icon(index == selectedIndex ? item.$2 : item.$1),
                    label: item.$3,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
