import '../tablet_layout.dart';
import '../theme_backdrop.dart';
import '../../services/app_style_tokens.dart';
import 'package:flutter_miuix/miuix.dart'
    show MiuixSquircleBorder, MiuixSwitch, MiuixTheme, MiuixThemeData;
import 'package:material_3_expressive/material_3_expressive.dart'
    show M3ESwitch;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_lucide/flutter_lucide.dart';

import '../app_ui/app_ui_scope.dart';
import '../expressive/expressive_motion.dart';
import '../expressive/expressive_feedback.dart';
import '../home/home_back_button.dart';
import '../home/home_design.dart';
import '../home/home_shelf.dart';
import '../shelf/shelf_design.dart';
import '../wenku/src/app_haptics.dart';
import 'settings_presentation.dart';

bool isMaterialSettings(HomePalette p) =>
    p.isExpressive && !p.eink && p.custom == null;

Color settingsGroupSurface(BuildContext context, HomePalette p) =>
    isMaterialSettings(p) && !p.oled
    ? Theme.of(context).colorScheme.surfaceBright
    : p.surface;

class SettingsGroupLabel extends StatelessWidget {
  const SettingsGroupLabel({
    super.key,
    required this.title,
    required this.first,
    this.inset = 4,
  });
  final String title;
  final bool first;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final p = HomePalette.of(context);
    if (SettingsPresentation.splicedOf(context)) {
      return Padding(
        padding: EdgeInsets.fromLTRB(6, first ? 0 : 24, 6, 7),
        child: Text(
          title,
          style: TextStyle(
            fontSize: 12.5,
            height: 17 / 12.5,
            fontWeight: FontWeight.w600,
            color: p.muted,
          ),
        ),
      );
    }
    final miuix = p.useMiuixLayout(context);
    if (miuix) {
      final mc = MiuixThemeData.of(
        p.dark ? Brightness.dark : Brightness.light,
      ).colors;
      return Padding(
        padding: EdgeInsetsDirectional.fromSTEB(16, first ? 6 : 16, 16, 8),
        child: Text(
          title,
          style: TextStyle(
            fontSize: 14,
            height: 1.3,
            fontWeight: FontWeight.w600,
            color: mc.onBackgroundVariant,
          ),
        ),
      );
    }
    final material = isMaterialSettings(p);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        material ? 16 : inset,
        first ? 2 : 16,
        inset,
        material ? 8 : 6,
      ),
      child: Text(
        title,
        style: material
            ? Theme.of(
                context,
              ).textTheme.labelLarge?.copyWith(color: p.accentText)
            : TextStyle(
                fontSize: 12,
                height: 1.3,
                fontWeight: FontWeight.w600,
                color: p.muted,
              ),
      ),
    );
  }
}

/// 设置类页面的共享骨架。
///
/// 收敛点（审查结论）：4 套设置行 / 3 套卡片（20+0.6、18+1.0、16+0.6）/
/// 2 套开关（Material Switch、SwitchListTile）/ 5 种空错态。这里给出唯一
/// 一套：卡片圆角 [SettingsGroupCard.radius]、行高 52/64、行内标题 15sp、
/// 副标题 12.5sp，开关统一走 [SettingsSwitch]。颜色一律 `HomePalette`，
/// 墨水屏自动退化为纯黑白。

/// 设置页统一的 AppBar：画布色、无 elevation / surface tint、Lucide 返回。
///
/// 背景取 [HomePalette.canvas]，与 SettingsScaffold 的 body 同色；只设 body
/// 色的旧页面在 AppBar 与 body 之间不会再出现两色拼接。
AppBar settingsAppBar(
  BuildContext context, {
  required String title,
  List<Widget>? actions,
  PreferredSizeWidget? bottom,
  // Embedded panes (Windows two-pane settings) own a Navigator with exactly
  // one route; a back button there cannot pop, so the shell can omit it.
  bool showBack = true,
}) {
  final palette = HomePalette.of(context);
  final spliced = SettingsPresentation.splicedOf(context);
  final miuix = palette.useMiuixLayout(context);
  return AppBar(
    backgroundColor: _settingsCanvas(context, palette),
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    centerTitle: !spliced && !palette.isExpressive && !miuix,
    toolbarHeight: spliced ? 52 : null,
    titleSpacing: spliced && showBack ? 2 : null,
    leadingWidth: 56,
    automaticallyImplyLeading: false,
    leading: spliced && showBack
        ? const BackButton()
        : showBack
        ? Padding(
            padding: EdgeInsets.only(
              left: SettingsPresentation.of(context) ? 8 : 10,
            ),
            child: Center(
              child: HomeBackButton(
                size: SettingsPresentation.of(context) ? 48 : 36,
              ),
            ),
          )
        : null,
    title: Text(
      title,
      style: spliced
          ? TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: palette.ink,
            )
          : miuix
          ? TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: palette.ink,
            )
          : palette.isExpressive
          ? Theme.of(context).textTheme.titleLargeEmphasized
          : null,
    ),
    actions: actions,
    bottom: bottom,
  );
}

/// The index and immediate category screens own their scrollable header.
/// Keep the fixed toolbar for compact windows, large type and reduced motion.
Widget? settingsLargeAppBar(BuildContext context, String title) {
  final palette = HomePalette.of(context);
  if (!useExpressiveControls(context, palette) ||
      MediaQuery.sizeOf(context).height < 520 ||
      MediaQuery.textScalerOf(context).scale(24) > 32) {
    return null;
  }
  return SliverAppBar.large(
    key: const ValueKey('settings-large-header'),
    automaticallyImplyLeading: false,
    leading: Navigator.of(context).canPop()
        ? const Center(child: HomeBackButton(size: 48))
        : null,
    backgroundColor: palette.canvas,
    surfaceTintColor: Colors.transparent,
    scrolledUnderElevation: 0,
    centerTitle: false,
    expandedHeight: 116,
    title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
  );
}

Color _settingsCanvas(BuildContext context, HomePalette palette) =>
    SettingsPresentation.splicedOf(context) &&
        palette.useClassicLayout(context) &&
        !palette.dark
    ? palette.surface
    : palette.canvas;

/// 设置页外壳：画布底色 + [settingsAppBar]。
class SettingsScaffold extends StatelessWidget {
  const SettingsScaffold({
    super.key,
    required this.title,
    required this.body,
    this.actions,
    this.bottom,
    this.bottomNavigationBar,
    this.resizeToAvoidBottomInset,
    this.showBack = true,
    this.bodyHasAppBar = false,
    this.extendBodyBehindAppBar = false,
  });

  final String title;
  final Widget body;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;

  /// Fixed action bar under the body (classic feature pages that pin their
  /// primary action). Archive feature pages keep their in-page actions.
  final Widget? bottomNavigationBar;

  final bool? resizeToAvoidBottomInset;

  /// Default keeps the original settings behaviour; the feature-page shell
  /// passes the nearest Navigator's `canPop` for embedded panes.
  final bool showBack;
  final bool bodyHasAppBar;

  /// The classic feature shell extends the body behind its opaque AppBar so a
  /// page that still uses the archive header clearance keeps the same first-row
  /// position instead of reserving status bar + toolbar height twice.
  final bool extendBodyBehindAppBar;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    return Scaffold(
      backgroundColor: _settingsCanvas(context, palette),
      extendBodyBehindAppBar: extendBodyBehindAppBar,
      appBar: bodyHasAppBar
          ? null
          : settingsAppBar(
              context,
              title: title,
              actions: actions,
              bottom: bottom,
              showBack: showBack,
            ),
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      bottomNavigationBar: bottomNavigationBar,
      body: ThemeBackdrop(
        child: SettingsPresentation.splicedOf(context)
            ? Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: body,
                ),
              )
            : TabletLayout.centered(context, maxWidth: 780, child: body),
      ),
    );
  }
}

/// A surface panel: `surface` fill, a 0.6dp `line` border and the shared
/// corner radius.
///
/// It is the shell behind [SettingsGroupCard] and the AI reading info cards,
/// so a panel looks the same wherever it appears.
///
/// Two shells share the one visual definition. With `ink` (the default for
/// [SettingsGroupCard]) the fill is a `Material` with `Clip.antiAlias`, so
/// `InkWell` ripples are hosted and clipped to the rounded shape. Without it
/// the fill is a plain `DecoratedBox` — visually identical, but with no clip
/// layer and no ink host, which keeps the per-frame repaint of the whole page
/// cheap while the keyboard animation relayouts it (a `Material` here cost
/// about twice the paint/build work of the decorated box on the same page).
/// Cards without an interactive ink child should stay on the default.
class SurfacePanel extends StatelessWidget {
  const SurfacePanel({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.radius,
    this.ink = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// Corner radius; defaults to 4dp in live archive presentation and
  /// [SettingsGroupCard.radius] otherwise.
  final double? radius;

  /// Host `InkWell` ink and clip it to the shape.
  final bool ink;

  static double radiusOf(BuildContext context, [double? radius]) {
    final palette = HomePalette.of(context);
    final archiveSurface = palette.isArchive && AppUiScope.isAvailable(context);
    return palette.custom != null
        ? AppStyleTokens.of(context).panelRadius
        : radius ??
              (archiveSurface
                  ? 4.0
                  : palette.isExpressive && !palette.eink
                  ? 24.0
                  : palette.isMiuix && !palette.eink
                  ? 16.0
                  : SettingsGroupCard.radius);
  }

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final expressive = palette.isExpressive && !palette.eink;
    final minimal = palette.useMinimalLayout(context) && !palette.oled;
    final miuix = palette.useMiuixLayout(context) && !palette.oled;
    final effectiveRadius = radiusOf(context, radius);
    final body = Padding(padding: padding, child: child);
    if (!ink) {
      return DecoratedBox(
        decoration: miuix
            ? ShapeDecoration(
                color: palette.surface,
                shape: MiuixSquircleBorder(cornerRadius: effectiveRadius),
              )
            : BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(effectiveRadius),
                border: expressive || minimal
                    ? null
                    : Border.all(color: palette.line, width: 0.6),
              ),
        child: body,
      );
    }
    return Material(
      color: palette.surface,
      clipBehavior: Clip.antiAlias,
      shape: miuix
          ? MiuixSquircleBorder(cornerRadius: effectiveRadius)
          : RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(effectiveRadius),
              side: expressive || minimal
                  ? BorderSide.none
                  : BorderSide(color: palette.line, width: 0.6),
            ),
      child: body,
    );
  }
}

/// 设置分组卡片：surface 底 + 0.6dp line 描边 + 唯一圆角 token。
///
/// [children] 之间自动插入一条缩进 68dp 的分隔线（与 38dp 图标砖 +
/// 12dp 间距后的文字起点对齐）；放自定义内容时可用 [showDividers] 关掉。
class SettingsGroupCard extends StatelessWidget {
  const SettingsGroupCard({
    super.key,
    required this.children,
    this.showDividers = true,
    this.indent,
  });

  /// 设置卡片的唯一圆角。
  static const double radius = 20;
  static const double outerRadius = 16;
  static const double innerRadius = 4;
  static const double gap = 2;

  /// 行间分隔线的默认左侧缩进（38dp 图标砖 + 12dp 间距 + 16dp 边距）。
  static const double dividerIndent = 68;

  final List<Widget> children;
  final bool showDividers;
  final double? indent;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final spliced = SettingsPresentation.splicedOf(context);
    if ((spliced || AppUiScope.isExpressive(context)) && showDividers) {
      final animate = useExpressiveControls(context, palette);
      final outer = spliced
          ? 18.0
          : isMaterialSettings(palette)
          ? outerRadius
          : 24.0;
      final inner = spliced ? 5.0 : innerRadius;
      final surface =
          spliced && palette.useClassicLayout(context) && !palette.dark
          ? palette.canvas
          : settingsGroupSurface(context, palette);
      final content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: spliced ? 2.5 : gap,
        children: [
          for (var i = 0; i < children.length; i++)
            _SettingsSegment(
              key: children[i].key == null ? null : ValueKey(children[i].key),
              animate: animate,
              color: surface,
              side: palette.eink
                  ? BorderSide(color: palette.line)
                  : BorderSide.none,
              radius: BorderRadius.vertical(
                top: Radius.circular(i == 0 ? outer : inner),
                bottom: Radius.circular(
                  i == children.length - 1 ? outer : inner,
                ),
              ),
              child: children[i],
            ),
        ],
      );
      return animate
          ? AnimatedSize(
              alignment: Alignment.topCenter,
              duration: ExpressiveSpring.duration,
              curve: const ExpressiveSpring(),
              child: content,
            )
          : content;
    }
    final flatIcons =
        palette.isMinimal ||
        palette.isMiuix ||
        (palette.isArchive && AppUiScope.isAvailable(context));
    final drawDividers = showDividers && !palette.useMiuixLayout(context);
    final effectiveIndent = indent ?? (flatIcons ? 48.0 : dividerIndent);
    return SurfacePanel(
      ink: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0 && drawDividers)
              Divider(height: 1, indent: effectiveIndent, color: palette.line),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// The existing InkWell owns the gesture. A scroll or a drag on a nested
/// switch can cancel the highlight without another recognizer competing.
class _SettingsSegment extends StatefulWidget {
  const _SettingsSegment({
    super.key,
    required this.animate,
    required this.color,
    required this.side,
    required this.radius,
    required this.child,
  });

  final bool animate;
  final Color color;
  final BorderSide side;
  final BorderRadius radius;
  final Widget child;

  @override
  State<_SettingsSegment> createState() => _SettingsSegmentState();
}

class _SettingsSegmentState extends State<_SettingsSegment> {
  bool _pressed = false;

  void highlight(bool pressed) {
    if (_pressed != pressed) setState(() => _pressed = pressed);
  }

  @override
  Widget build(BuildContext context) {
    Widget surface(BorderRadius radius) => Material(
      color: widget.color,
      animationDuration: Duration.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(side: widget.side, borderRadius: radius),
      child: widget.child,
    );

    if (!widget.animate) return surface(widget.radius);
    return TweenAnimationBuilder<BorderRadius?>(
      tween: BorderRadiusTween(
        end: _pressed ? BorderRadius.circular(22) : widget.radius,
      ),
      duration: _pressed
          ? const Duration(milliseconds: 110)
          : ExpressiveSpring.duration,
      curve: _pressed ? Curves.easeOutCubic : const ExpressiveSpring(),
      builder: (context, radius, _) => surface(radius!),
    );
  }
}

class SettingsIconBadge extends StatelessWidget {
  const SettingsIconBadge(this.icon, {super.key, this.highlight = false});

  final IconData icon;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final p = HomePalette.of(context);
    final amber = highlight && !p.eink && p.custom == null;
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: amber
            ? (p.dark ? const Color(0xFF362914) : const Color(0xFFF9ECD2))
            : Color.alphaBlend(
                p.ink.withValues(
                  alpha: p.eink
                      ? 0
                      : p.dark
                      ? .055
                      : .09,
                ),
                p.surface,
              ),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Icon(
        icon,
        size: 20,
        color: amber
            ? (p.dark ? const Color(0xFFF5C56B) : const Color(0xFF9E6200))
            : p.muted,
      ),
    );
  }
}

/// 一行设置：可选图标 / 38dp 图标砖 + 标题 + 副标题 + 尾部控件。
///
/// 尾部三选一：
/// * [trailing] 自定义（开关、按钮）；
/// * [value] + 自动 chevron（导航行）；
/// * 只给 [onTap] 时 auto chevron，用 [showChevron] 可关掉。
///
/// 最小高度 52dp（有副标题 64dp），大字号下随内容增高不裁切。
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.iconTile = false,
    this.leading,
    this.trailing,
    this.value,
    this.onTap,
    this.enabled = true,
    this.showChevron,
  }) : assert(icon == null || leading == null),
       assert(value == null || trailing == null, 'value 与 trailing 只能二选一');

  static const double minHeight = 52;
  static const double minHeightWithSubtitle = 64;

  final String title;
  final String? subtitle;

  /// 19dp 行内图标；[iconTile] 为 true 时改用 38dp soft 图标砖。
  final IconData? icon;
  final bool iconTile;
  final Widget? leading;
  final Widget? trailing;
  final String? value;
  final VoidCallback? onTap;
  final bool enabled;

  /// 缺省：有 [onTap] 时显示 chevron。Material 导航行的自定义文字尾值
  /// 需显式传 true，避免在开关或已有箭头的控件后重复添加。
  final bool? showChevron;

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final polished = SettingsPresentation.of(context);
    final spliced = SettingsPresentation.splicedOf(context);
    final minimal = palette.isMinimal;
    final flatArchive = palette.isArchive && AppUiScope.isAvailable(context);
    final flatStyle =
        spliced ||
        minimal ||
        flatArchive ||
        palette.isExpressive ||
        palette.isMiuix;
    final trailing = _buildTrailing(context, palette, polished);
    final content = ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: spliced
            ? 56
            : subtitle == null
            ? (flatStyle ? minHeight : (polished ? 56 : minHeight))
            : minHeightWithSubtitle,
      ),
      child: Padding(
        padding: spliced
            ? const EdgeInsets.symmetric(horizontal: 14, vertical: 10)
            : EdgeInsets.symmetric(
                horizontal: 16,
                vertical: flatStyle ? (subtitle == null ? 14 : 12) : 8,
              ),
        child: Row(
          children: [
            if (leading != null || icon != null) ...[
              leading ??
                  (spliced
                      ? SettingsIconBadge(icon!)
                      : _icon(context, palette, polished, flatStyle)),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      height: spliced ? 20 / 15 : 1.3,
                      fontWeight: flatStyle ? FontWeight.w500 : FontWeight.w600,
                      color: enabled ? palette.ink : palette.muted,
                    ),
                  ),
                  if (subtitle != null) ...[
                    SizedBox(height: flatStyle ? 2 : 4),
                    Text(
                      subtitle!,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: spliced ? 17 / 12.5 : 1.4,
                        color: palette.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 12),
              if (value == null)
                trailing
              else
                Flexible(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: trailing,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
    if (onTap == null || !enabled) return content;
    if (flatStyle || polished) {
      return Semantics(
        button: true,
        label: subtitle == null ? title : '$title，$subtitle',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onHighlightChanged: useExpressiveControls(context, palette)
                ? context
                      .findAncestorStateOfType<_SettingsSegmentState>()
                      ?.highlight
                : null,
            onTap: () {
              if (isMaterialSettings(palette)) {
                AppHaptics.play(context, HapticCue.action);
              }
              onTap!();
            },
            borderRadius: flatStyle
                ? BorderRadius.zero
                : BorderRadius.circular(8),
            splashColor: palette.accentText.withValues(alpha: .08),
            child: content,
          ),
        ),
      );
    }
    return HomePressable(
      onTap: onTap!,
      borderRadius: BorderRadius.circular(SettingsGroupCard.radius),
      semanticLabel: subtitle == null ? title : '$title，$subtitle',
      child: content,
    );
  }

  Widget _icon(
    BuildContext context,
    HomePalette palette,
    bool polished,
    bool flatStyle,
  ) {
    if (isMaterialSettings(palette)) {
      return Icon(
        expressiveSettingsIcon(context, this.icon!),
        size: 24,
        color: enabled
            ? Color.lerp(palette.accentText, palette.ink, .24)
            : palette.muted,
      );
    }
    final icon = (polished || flatStyle)
        ? settingsPresentationIcon(title, this.icon!)
        : this.icon!;
    if (!iconTile || flatStyle) {
      return Icon(
        icon,
        size: palette.isExpressive
            ? 23
            : (polished || flatStyle)
            ? 20
            : 19,
        color: palette.isExpressive ? palette.accentText : palette.muted,
      );
    }
    return Container(
      width: polished ? 40 : 38,
      height: polished ? 40 : 38,
      decoration: BoxDecoration(
        color: palette.soft,
        borderRadius: BorderRadius.circular(polished ? 8 : 10),
      ),
      child: Icon(icon, size: 20, color: palette.accentText),
    );
  }

  Widget? _buildTrailing(
    BuildContext context,
    HomePalette palette,
    bool polished,
  ) {
    if (SettingsPresentation.splicedOf(context) && value == null) {
      if (trailing != null) return trailing;
      return (showChevron ?? onTap != null)
          ? Icon(Icons.chevron_right_rounded, size: 20, color: palette.muted)
          : null;
    }
    if (trailing != null &&
        (!isMaterialSettings(palette) || showChevron != true)) {
      return trailing;
    }
    final minimal = palette.isMinimal;
    final chevron = (showChevron ?? onTap != null)
        ? Icon(
            isMaterialSettings(palette)
                ? Icons.keyboard_arrow_right_rounded
                : LucideIcons.chevron_right,
            size: isMaterialSettings(palette)
                ? 24
                : minimal
                ? 18
                : (polished ? 20 : 18),
            color: minimal
                ? (palette.eink
                      ? palette.ink
                      : palette.muted.withValues(alpha: 0.65))
                : palette.muted,
          )
        : null;
    if (value == null && chevron == null) return null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (trailing != null)
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: (MediaQuery.sizeOf(context).width * .38).clamp(
                0.0,
                220.0,
              ),
            ),
            child: DefaultTextStyle.merge(
              style: TextStyle(fontSize: 13, color: palette.muted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              child: trailing!,
            ),
          ),
        if (value != null)
          Flexible(
            child: Text(
              value!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 13,
                height: 1.35,
                color: palette.muted,
              ),
            ),
          ),
        if ((value != null || trailing != null) && chevron != null)
          const SizedBox(width: 4),
        ?chevron,
      ],
    );
  }
}

/// 设置页分区头：与 [HomeSectionHeader] 同一版式。
///
/// 设置页的 ListView 通常已经给了 16dp 水平内边距，[gutter] 默认 0，避免
/// 分区头再缩进一次；放在无内边距容器里时传 `homeGutter`。
class SettingsSectionHeader extends StatelessWidget {
  const SettingsSectionHeader({
    super.key,
    required this.title,
    this.gutter = 0,
  });

  final String title;
  final double gutter;

  @override
  Widget build(BuildContext context) =>
      HomeSectionHeader(title: title, gutter: gutter);
}

/// 设置页开关：HomePalette 驱动，墨水屏纯黑白。
///
/// * 常规：选中 track = accentText、thumb 白；未选中 track = line。
/// * 墨水屏：选中黑 track / 白 thumb，未选中白 track / 黑 thumb + 黑描边，
///   两种状态在灰度上完全分开，不依赖 Material 的 tonal 色。
class SettingsSwitch extends StatefulWidget {
  const SettingsSwitch({
    super.key,
    this.switchKey,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });

  final Key? switchKey;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  @override
  State<SettingsSwitch> createState() => _SettingsSwitchState();
}

class _SettingsSwitchState extends State<SettingsSwitch> {
  int _revision = 0;

  void _requestChange(bool next) {
    AppHaptics.play(context, HapticCue.selection);
    widget.onChanged!(next);
    // M3ESwitch keeps a dragged thumb at its drop position until value changes.
    // If the owner is awaiting confirmation or rejects the change, restore the
    // committed position. A later approval still animates normally.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.value != next) setState(() => _revision++);
    });
  }

  @override
  Widget build(BuildContext context) {
    final SettingsSwitch(:value, :onChanged, :semanticLabel, :switchKey) =
        widget;
    final palette = HomePalette.of(context);
    final eink = palette.eink;
    if (palette.isExpressive &&
        palette.custom == null &&
        expressiveMotionEnabled(context)) {
      return KeyedSubtree(
        key: ValueKey(_revision),
        child: M3ESwitch(
          key: switchKey,
          value: value,
          onChanged: onChanged == null ? null : _requestChange,
          semanticLabel: semanticLabel,
          selectedIcon: const Icon(Icons.check_rounded),
          unselectedIcon: onChanged == null
              ? null
              : const Icon(Icons.close_rounded),
        ),
      );
    }
    if (palette.useMiuixLayout(context)) {
      return Semantics(
        label: semanticLabel,
        child: MiuixTheme(
          data: MiuixThemeData.of(Theme.of(context).brightness),
          child: MiuixSwitch(
            key: switchKey,
            value: value,
            enabled: onChanged != null,
            onChanged: onChanged,
          ),
        ),
      );
    }
    return Semantics(
      label: semanticLabel,
      child: Switch(
        key: switchKey,
        value: value,
        onChanged: onChanged,
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => eink
              ? (states.contains(WidgetState.selected)
                    ? Colors.white
                    : Colors.black)
              : (states.contains(WidgetState.selected)
                    ? Colors.white
                    : (palette.dark ? palette.muted : Colors.white)),
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => eink
              ? (states.contains(WidgetState.selected)
                    ? Colors.black
                    : Colors.white)
              : (states.contains(WidgetState.selected)
                    ? palette.accentText
                    : palette.line),
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) => eink ? Colors.black : Colors.transparent,
        ),
      ),
    );
  }
}

/// 设置页确认框：取消 + 确认（破坏性操作确认键用书架同款删除红）。
///
/// 墨水屏下删除红不进入主题（纯黑白要求），改用 [HomePalette.ink] 黑字
/// 并给按钮加 1dp 黑描边：`secondaryContainer` 与对话框底色都是白色，
/// 没有描边按钮边界会和对话框融为一体。
/// 返回 true 仅当用户点了确认；点遮罩 / 返回键关闭按取消处理。
Future<bool> showSettingsConfirmDialog({
  required BuildContext context,
  required String title,
  String? message,
  String confirmLabel = '确定',
  String cancelLabel = '取消',
  bool destructive = false,
  bool scrollable = false,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final palette = HomePalette.of(dialogContext);
      return AppConfirmDialog(
        scrollable: scrollable,
        title: title,
        content: message == null ? null : Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(cancelLabel),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: destructive
                ? FilledButton.styleFrom(
                    foregroundColor: palette.eink
                        ? palette.ink
                        : ShelfTokens.deleteRed,
                    side: palette.eink
                        ? const BorderSide(color: Colors.black)
                        : null,
                  )
                : null,
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return confirmed ?? false;
}
