import 'package:material_ui/material_ui.dart';

import 'home_design.dart';

/// In a filter panel, leave default choices neutral and emphasize restrictions.
enum HomeChipStyle { standard, inlineNeutral, inlineAccent }

/// 首页 / 搜索 / 分类共用的胶囊筛选 chip（替换 Material 默认 ChoiceChip）。
///
/// 规格取自搜索页的分类条：soft 底、ink 实心选中、StadiumBorder、无勾、
/// 13sp。Material 默认 chip 在墨水屏下选中态用 `secondaryContainer`（白）
/// 会和未选中态撞色，选中态直接消失；这里显式给出墨水屏分支：选中 =
/// 黑底白字，未选中 = 白底黑字 + 1px 黑描边，保证可区分。
///
/// 视觉高度 32dp，触控高度不小于 48dp（Material 补足透明触控区域）。
class HomeChip extends StatelessWidget {
  const HomeChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.semanticLabel,
    this.horizontalPadding = 14,
    this.style = HomeChipStyle.standard,
  });

  /// 视觉胶囊高度；触控高度见 [minTapTarget]。
  static const double height = 32;

  /// 触控区域最小高度（比视觉高度多出的部分是透明留白）。
  static const double minTapTarget = 48;

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final double horizontalPadding;

  final HomeChipStyle style;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final themeLabel = Theme.of(context).textTheme.labelLarge;
    final minimal = palette.isMinimal;
    final builtInMinimal = palette.useMinimalLayout(context);
    final builtInMiuix = palette.useMiuixLayout(context);
    final scheme = Theme.of(context).colorScheme;
    // eink 下 palette.ink = 黑、palette.canvas = 白，下面两行自然得到
    // 黑底白字 / 白底黑字；非 eink 沿用搜索页的 soft → ink 选中。
    final inline = style != HomeChipStyle.standard;
    final Color background;
    final Color? foreground;
    if (inline && !palette.eink) {
      final accent = style == HomeChipStyle.inlineAccent;
      background = !selected
          ? Colors.transparent
          : accent
          ? palette.accentFill.withValues(alpha: .12)
          : palette.ink.withValues(alpha: .07);
      foreground = selected && accent
          ? Color.lerp(
              palette.accentText,
              palette.ink,
              palette.dark ? .24 : .08,
            )
          : palette.ink;
    } else if (builtInMiuix) {
      background = selected ? scheme.secondaryContainer : palette.soft;
      foreground = selected ? palette.accentText : palette.ink;
    } else {
      background = selected
          ? palette.ink
          : (builtInMinimal
                ? palette.soft
                : minimal
                ? palette.surface
                : palette.soft);
      foreground = selected ? palette.canvas : palette.ink;
    }
    final labelStyle = inline
        ? themeLabel?.copyWith(
            fontSize: 13,
            height: 1.2,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          )
        : TextStyle(
            fontFamily: themeLabel?.fontFamily,
            fontFamilyFallback: themeLabel?.fontFamilyFallback,
            fontSize: 13,
            height: 1.2,
            fontWeight: minimal || builtInMiuix
                ? (selected ? FontWeight.w600 : FontWeight.w500)
                : FontWeight.w600,
          );
    final side = palette.eink && !selected
        ? const BorderSide(color: Colors.black)
        : minimal && !builtInMinimal && !selected && !inline
        ? BorderSide(color: palette.line, width: 0.6)
        : BorderSide.none;
    final OutlinedBorder shape = minimal || builtInMiuix
        ? RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: side,
          )
        : StadiumBorder(side: side);
    return Semantics(
      label: semanticLabel,
      selected: selected,
      child: TextButton(
        onPressed: onTap,
        clipBehavior: Clip.antiAlias,
        style: TextButton.styleFrom(
          backgroundColor: background,
          foregroundColor: foreground,
          disabledBackgroundColor: background,
          disabledForegroundColor: foreground,
          minimumSize: const Size(minTapTarget, height),
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding,
            vertical: 6,
          ),
          tapTargetSize: MaterialTapTargetSize.padded,
          visualDensity: VisualDensity.standard,
          shape: shape,
          textStyle: labelStyle,
        ).copyWith(side: WidgetStatePropertyAll(side)),
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}
