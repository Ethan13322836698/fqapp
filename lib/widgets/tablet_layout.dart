import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:material_3_expressive/material_3_expressive.dart'
    show
        M3ENavigationRail,
        M3ENavigationRailType,
        M3ENavigationRailSection,
        M3ENavigationRailDestination;
import 'package:material_ui/material_ui.dart';
import 'expressive/expressive_motion.dart';

import '../services/shell_layout.dart';
import '../services/app_theme_style.dart';
import 'expressive/expressive_navigation.dart';
import 'home/home_design.dart';

class TabletLayout extends InheritedNotifier<ValueNotifier<bool>> {
  const TabletLayout({
    super.key,
    required ValueNotifier<bool> preference,
    required super.child,
  }) : super(notifier: preference);

  static bool activeOf(BuildContext context, {double minWidth = 600}) {
    if (context
            .dependOnInheritedWidgetOfExactType<TabletLayout>()
            ?.notifier
            ?.value !=
        true) {
      return false;
    }
    final size = MediaQuery.sizeOf(context);
    return size.width >= minWidth && size.height >= 480;
  }

  static Widget centered(
    BuildContext context, {
    required double maxWidth,
    required Widget child,
  }) => activeOf(context)
      ? Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: SizedBox(width: double.infinity, child: child),
          ),
        )
      : child;
}

class TabletNavigation extends StatelessWidget {
  const TabletNavigation({
    super.key,
    this.layout = const ShellLayout(),
    required this.selected,
    required this.onSelected,
    required this.showDrama,
  });

  final int selected;
  final ValueChanged<int> onSelected;
  final bool showDrama;
  final ShellLayout layout;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final eink = palette.eink;
    final navAccent =
        palette.custom?.accent ??
        (palette.isStudy || palette.isExpressive || palette.isMiuix
            ? Theme.of(context).colorScheme.primary
            : HomePalette.accent);
    final bgColor = palette.isArchive ? palette.canvas : palette.surface;
    final indicatorColor = eink
        ? Colors.black
        : switch (palette.style) {
            AppThemeStyle.expressive => Theme.of(
              context,
            ).colorScheme.secondaryContainer,
            AppThemeStyle.miuix => Theme.of(
              context,
            ).colorScheme.secondaryContainer,
            AppThemeStyle.minimal => palette.accentText.withValues(
              alpha: palette.dark ? 0.16 : 0.10,
            ),
            AppThemeStyle.classic => navAccent.withValues(
              alpha: palette.dark ? 0.20 : 0.12,
            ),
            AppThemeStyle.archive =>
              palette.custom == null
                  ? palette.soft
                  : navAccent.withValues(alpha: palette.dark ? 0.16 : 0.10),
            AppThemeStyle.study => navAccent.withValues(
              alpha: palette.dark ? 0.16 : 0.10,
            ),
          };
    final ShapeBorder indicatorShape = switch (palette.style) {
      AppThemeStyle.minimal => RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      AppThemeStyle.miuix => RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      AppThemeStyle.classic ||
      AppThemeStyle.expressive => const StadiumBorder(),
      AppThemeStyle.archive => RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(4),
        side: BorderSide(color: palette.line, width: 0.6),
      ),
      AppThemeStyle.study => RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: palette.line, width: 0.6),
      ),
    };
    final selectedIconColor = eink
        ? Colors.white
        : palette.isExpressive
        ? Theme.of(context).colorScheme.onSecondaryContainer
        : palette.isArchive && palette.custom == null
        ? palette.ink
        : navAccent;
    final selectedLabelColor = eink
        ? Colors.black
        : palette.isArchive && palette.custom == null
        ? palette.ink
        : navAccent;
    const destinations = [
      (LucideIcons.house, '首页'),
      (LucideIcons.clapperboard, '短剧'),
      (LucideIcons.library_big, '书架'),
      (LucideIcons.circle_user_round, '我的'),
    ];
    final indexes = layout.visibleIds(showDrama);
    if (useExpressiveControls(context, palette) && indexes.length > 1) {
      return SafeArea(
        right: false,
        child: M3ENavigationRail(
          key: const Key('tablet-navigation'),
          type: M3ENavigationRailType.alwaysCollapse,
          background: bgColor,
          selectedIndex: indexes.indexOf(selected).clamp(0, indexes.length - 1),
          onDestinationSelected: (i) => onSelected(indexes[i]),
          sections: [
            M3ENavigationRailSection(
              destinations: [
                for (final id in indexes)
                  M3ENavigationRailDestination(
                    icon: Icon(destinations[id].$1),
                    label: destinations[id].$2,
                  ),
              ],
            ),
          ],
        ),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: bgColor,
        border: Border(
          right: BorderSide(color: palette.line, width: eink ? 1 : 0.6),
        ),
      ),
      child: SafeArea(
        right: false,
        child: NavigationRail(
          key: const Key('tablet-navigation'),
          minWidth: 72,
          scrollable: true,
          backgroundColor: Colors.transparent,
          indicatorColor: indicatorColor,
          indicatorShape: indicatorShape,
          labelType: NavigationRailLabelType.all,
          selectedIconTheme: IconThemeData(size: 20, color: selectedIconColor),
          unselectedIconTheme: IconThemeData(size: 20, color: palette.muted),
          selectedLabelTextStyle: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: selectedLabelColor,
          ),
          unselectedLabelTextStyle: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w400,
            color: palette.muted,
          ),
          selectedIndex: indexes.indexOf(selected).clamp(0, indexes.length - 1),
          onDestinationSelected: (index) => onSelected(indexes[index]),
          destinations: [
            for (final index in indexes)
              NavigationRailDestination(
                icon: palette.isExpressive
                    ? ExpressiveNavIcon(
                        selected: selected == index,
                        icon: Icon(destinations[index].$1),
                      )
                    : Icon(destinations[index].$1),
                label: Text(destinations[index].$2),
              ),
          ],
        ),
      ),
    );
  }
}
