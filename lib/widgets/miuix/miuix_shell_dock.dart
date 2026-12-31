import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../services/app_theme.dart';
import '../home/home_design.dart';

/// Miuix (HyperOS) 风格底部导航栏：贴底纯面 + 柔和蓝色胶囊指示器 + 细顶线。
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

  static const _barHeight = 60.0;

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
    final scheme = Theme.of(context).colorScheme;
    final items = _itemsFor(context);
    final eink = einkModeNotifier.value;
    final darkSurface = palette.dark || overVideo;
    final bgColor = eink
        ? Colors.white
        : overVideo
        ? const Color(0xFF121214)
        : palette.oled && palette.dark
        ? const Color(0xFF0C0C0E)
        : (palette.dark ? const Color(0xFF18181A) : const Color(0xFFF7F7F7));
    final borderColor = eink
        ? Colors.black
        : overVideo
        ? Colors.white.withValues(alpha: 0.10)
        : palette.line;
    final unselectedColor = eink
        ? Colors.black.withValues(alpha: 0.65)
        : overVideo
        ? Colors.white.withValues(alpha: 0.62)
        : palette.muted;
    final selectedColor = eink
        ? Colors.black
        : overVideo
        ? AppTheme.miuixAccentDark
        : darkSurface
        ? scheme.primary
        : palette.accentText;
    final pillColor = eink
        ? Colors.black.withValues(alpha: 0.08)
        : overVideo
        ? AppTheme.miuixAccentDark.withValues(alpha: 0.18)
        : scheme.secondaryContainer;

    final extraTextHeight =
        (MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 2).scale(11) -
                14.3)
            .clamp(0.0, double.infinity);

    return DecoratedBox(
      key: const ValueKey('miuix-navigation-bar'),
      decoration: BoxDecoration(
        color: bgColor.withValues(alpha: eink ? 1 : opacity ?? bgColor.a),
        border: Border(top: BorderSide(color: borderColor, width: 0.5)),
      ),
      child: SafeArea(
        top: false,
        left: false,
        right: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: SizedBox(
            height: _barHeight + extraTextHeight,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Row(
                  children: [
                    for (final (index, item) in items.indexed)
                      Expanded(
                        child: _MiuixDockItem(
                          icon: item.$1,
                          selectedIcon: item.$2,
                          label: item.$3,
                          selected: index == selectedIndex,
                          selectedColor: selectedColor,
                          unselectedColor: unselectedColor,
                          pillColor: pillColor,
                          eink: eink,
                          onTap: () => onSelected(index),
                        ),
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

class _MiuixDockItem extends StatelessWidget {
  const _MiuixDockItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.selectedColor,
    required this.unselectedColor,
    required this.pillColor,
    required this.eink,
    required this.onTap,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final Color selectedColor;
  final Color unselectedColor;
  final Color pillColor;
  final bool eink;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? selectedColor : unselectedColor;
    final duration = eink || MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);

    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          splashColor: eink
              ? Colors.transparent
              : selectedColor.withValues(alpha: 0.08),
          highlightColor: Colors.transparent,
          child: Center(
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 2,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: duration,
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: selected ? pillColor : Colors.transparent,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      selected ? selectedIcon : icon,
                      size: 21,
                      color: color,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.15,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color: color,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
