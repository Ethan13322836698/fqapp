import 'dart:async';

import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/app_popup_menu.dart';
import '../services/app_theme.dart';
import '../services/app_theme_style.dart';
import '../services/app_style_tokens.dart';
import '../services/theme_package.dart';
import '../services/theme_package_files.dart';
import 'theme_editor_page.dart';
import '../widgets/settings/settings_widgets.dart';
import '../widgets/wenku/wenku_ui.dart';

/// Built-in app themes share every route and data store. Preview cards use
/// their own theme without changing the surrounding route until selected.
class ThemePage extends StatefulWidget {
  const ThemePage({super.key, this.store});

  final AppThemeStyleStore? store;

  @override
  State<ThemePage> createState() => _ThemePageState();
}

class _ThemePageState extends State<ThemePage> {
  AppThemeStyleStore get _store => widget.store ?? AppThemeStyleStore.instance;
  int _selection = 0;
  bool _transferring = false;
  Brightness? _preview;
  bool _showBuiltInPreviews = false;
  final _files = ThemePackageFiles();

  Future<void> _transfer({ThemePackage? package}) async {
    if (_transferring || einkModeNotifier.value) return;
    setState(() => _transferring = true);
    try {
      if (package != null) {
        final format = await showDialog<String>(
          context: context,
          builder: (context) => SimpleDialog(
            key: const ValueKey('theme-export-format-dialog'),
            title: const Text('选择导出格式'),
            children: [
              SimpleDialogOption(
                key: const ValueKey('theme-export-format-fqapp'),
                onPressed: () => Navigator.pop(context, 'fqapp'),
                child: const ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.code_outlined),
                  title: Text('自有格式 (.json)'),
                  subtitle: Text('完整保留全部颜色层级、扩展、图片资源与自定义字体'),
                ),
              ),
              SimpleDialogOption(
                key: const ValueKey('theme-export-format-legado'),
                onPressed: () => Navigator.pop(context, 'legado'),
                child: const ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.folder_zip_outlined),
                  title: Text('legado_NG 兼容格式 (.zip)'),
                  subtitle: Text('生成 manifest.json 主题包，支持互通与往返导入'),
                ),
              ),
            ],
          ),
        );
        if (format == null || !mounted) return;
        final exported = format == 'legado'
            ? await _files.exportLegadoZip(package)
            : await _files.exportPackage(package);
        if (exported && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                format == 'legado'
                    ? '已导出 legado_NG 兼容主题包 (.zip)。'
                    : '主题包已导出，包含图片与自定义字体资源。',
              ),
            ),
          );
        }
      } else {
        final outcome = await _files.importPackageWithReport(
          fallbackBaseStyle: _store.value,
        );
        if (outcome == null) return;
        final imported = outcome.package;
        var saved = false;
        try {
          if (!mounted || einkModeNotifier.value) return;
          final apply = await showDialog<bool>(
            context: context,
            builder: (context) => _ImportPreview(outcome: outcome),
          );
          if (apply == null || !mounted || einkModeNotifier.value) return;
          saved = await _store.savePackage(imported, select: apply);
          if (!saved) throw const FormatException('未能保存导入的主题，请重试。');
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  apply ? '已导入并应用「${imported.name}」' : '已保存到「我的主题」',
                ),
              ),
            );
          }
        } finally {
          if (!saved) await _discardImages(imported);
        }
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is FormatException
                  ? error.message.toString()
                  : '主题文件处理失败，请重试。',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _transferring = false);
    }
  }

  Future<void> _discardImages(ThemePackage package) async {
    final presentation = package.presentation(Brightness.light);
    await _files.discardDraftBackgrounds(
      presentation.allAssetPaths,
      retainedPackages: _store.themes,
    );
  }

  @override
  void initState() {
    super.initState();
    unawaited(_store.load());
  }

  Future<void> _select(AppThemeStyle style) async {
    final selection = ++_selection;
    final saved = await _store.select(style);
    if (!mounted || selection != _selection || saved) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('主题已切换，但未能保存。请重试。')));
  }

  Future<void> _edit([ThemePackage? package]) async {
    if (einkModeNotifier.value) return;
    final base =
        package?.baseStyle ??
        await showDialog<AppThemeStyle>(
          context: context,
          builder: (context) => SimpleDialog(
            title: const Text('选择继承的内置主题'),
            children: [
              for (final style in AppThemeStyle.values)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, style),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(style.label),
                  ),
                ),
            ],
          ),
        );
    if (base == null || !mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            ThemeEditorPage(store: _store, baseStyle: base, package: package),
      ),
    );
  }

  Future<void> _delete(ThemePackage package) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除「${package.name}」？'),
        content: Text(
          _store.selectedId == package.id
              ? '删除后将切回${package.baseStyle.label}。'
              : '删除后无法恢复。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      return;
    }
    final saved = await _store.deletePackage(package.id);
    if (saved) {
      try {
        await _discardImages(package);
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('主题已删除，图片清理暂未完成。')));
        }
      }
    }
    if (!saved && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('删除未能保存，请重试。')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final classic = AppStyleTokens.of(context).isClassic;
    final body = ListenableBuilder(
      listenable: Listenable.merge([
        _store,
        einkModeNotifier,
        oledModeNotifier,
      ]),
      builder: (context, _) => _ThemeBody(
        selected: _store.value,
        store: _store,
        onEdit: (package) => unawaited(_edit(package)),
        onDelete: (package) => unawaited(_delete(package)),
        onSelect: (style) => unawaited(_select(style)),
        transferring: _transferring,
        preview: _preview,
        onPreview: (value) => setState(() => _preview = value),
        showBuiltInPreviews: _showBuiltInPreviews,
        onToggleBuiltInPreviews: () =>
            setState(() => _showBuiltInPreviews = !_showBuiltInPreviews),
        onImport: () => unawaited(_transfer()),
        onExport: (package) => unawaited(_transfer(package: package)),
      ),
    );
    return classic
        ? SettingsScaffold(title: '主题', body: body)
        : ArchiveFeaturePage(
            title: '主题',
            code: 'APPEARANCE / THEME',
            child: body,
          );
  }
}

/// Keep preview brightness independent of the system and the active theme.
class _ThemeBody extends StatelessWidget {
  const _ThemeBody({
    required this.selected,
    required this.onSelect,
    required this.store,
    required this.onEdit,
    required this.onDelete,
    required this.transferring,
    required this.preview,
    required this.onPreview,
    required this.showBuiltInPreviews,
    required this.onToggleBuiltInPreviews,
    required this.onImport,
    required this.onExport,
  });

  final AppThemeStyle selected;
  final ValueChanged<AppThemeStyle> onSelect;
  final AppThemeStyleStore store;
  final void Function(ThemePackage?) onEdit;
  final ValueChanged<ThemePackage> onDelete;
  final bool transferring;
  final Brightness? preview;
  final ValueChanged<Brightness> onPreview;
  final bool showBuiltInPreviews;
  final VoidCallback onToggleBuiltInPreviews;
  final VoidCallback onImport;
  final ValueChanged<ThemePackage> onExport;

  @override
  Widget build(BuildContext context) {
    final tokens = AppStyleTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final eink = einkModeNotifier.value;
    final selectedPackage = store.selectedPackage;
    final packages = store.themes;
    final title = TextStyle(
      fontWeight: FontWeight.w700,
      fontSize: 17,
      color: scheme.onSurface,
    );
    final brightness = eink
        ? Brightness.light
        : preview ?? Theme.of(context).brightness;
    return LayoutBuilder(
      builder: (context, constraints) {
        final gutter = tokens.isClassic ? 16.0 : tokens.pageGutter;
        final width = constraints.maxWidth - 2 * gutter;
        final large = MediaQuery.textScalerOf(context).scale(14) > 19;
        final stackActions = large || width < 300;
        final columns = width >= 900 && !large
            ? 6
            : width >= 600 && !large
            ? 3
            : width < 300 || large
            ? 1
            : 2;
        return ListView(
          key: const PageStorageKey('theme-selection'),
          padding: EdgeInsets.fromLTRB(
            gutter,
            tokens.isClassic
                ? 10
                : MediaQuery.paddingOf(context).top +
                      FrostedHeader.toolbarHeight +
                      20,
            gutter,
            MediaQuery.paddingOf(context).bottom + 32,
          ),
          children: [
            CurrentThemeCard(
              selectedStyle: selected,
              selectedPackage: selectedPackage,
              eink: eink,
              onEdit: selectedPackage != null && !eink
                  ? () => onEdit(selectedPackage)
                  : null,
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(child: Text('内置主题', style: title)),
                if (!eink && !large && width >= 320)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      '预览',
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ),
                if (!eink)
                  _PreviewSwitch(brightness: brightness, onPreview: onPreview),
                IconButton(
                  key: const ValueKey('theme-builtin-preview-toggle'),
                  tooltip: showBuiltInPreviews ? '收起预览' : '展开预览',
                  icon: Icon(
                    showBuiltInPreviews
                        ? LucideIcons.minimize
                        : LucideIcons.maximize,
                    size: 17,
                  ),
                  color: scheme.onSurfaceVariant,
                  onPressed: onToggleBuiltInPreviews,
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (
              var start = 0;
              start < AppThemeStyle.values.length;
              start += columns
            ) ...[
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var slot = 0; slot < columns; slot++) ...[
                      if (slot > 0) const SizedBox(width: 12),
                      Expanded(
                        child: start + slot < AppThemeStyle.values.length
                            ? _ThemeChoice(
                                horizontal: false,
                                singleLine: columns > 1,
                                style: AppThemeStyle.values[start + slot],
                                selected:
                                    selectedPackage == null &&
                                    selected ==
                                        AppThemeStyle.values[start + slot],
                                onTap: () => onSelect(
                                  AppThemeStyle.values[start + slot],
                                ),
                                brightness: brightness,
                                expanded: showBuiltInPreviews,
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            const SizedBox(height: 10),
            Text('我的主题', key: const ValueKey('theme-my-section'), style: title),
            const SizedBox(height: 12),
            if (eink)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('墨水屏模式不使用自定义主题。退出墨水屏后可新建、编辑和选择。'),
              )
            else
              Material(
                color: scheme.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(
                    tokens.isArchive ? 6 : 16,
                  ),
                  side: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: .5),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Flex(
                  direction: stackActions ? Axis.vertical : Axis.horizontal,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final create in [true, false]) ...[
                      if (!create)
                        Container(
                          color: scheme.outlineVariant,
                          width: stackActions ? width - 32 : 1,
                          height: stackActions ? 1 : 22,
                        ),
                      Flexible(
                        fit: stackActions ? FlexFit.loose : FlexFit.tight,
                        child: TextButton.icon(
                          key: ValueKey(
                            create ? 'theme-create' : 'theme-import',
                          ),
                          style: TextButton.styleFrom(
                            minimumSize: const Size.fromHeight(58),
                            shape: const RoundedRectangleBorder(),
                            foregroundColor: scheme.onSurface,
                          ),
                          icon: Icon(
                            create ? LucideIcons.plus : LucideIcons.folder_open,
                            size: 19,
                            color: scheme.primary,
                          ),
                          label: Text(
                            create
                                ? '新建主题'
                                : transferring
                                ? '处理中…'
                                : '导入主题包',
                          ),
                          onPressed: transferring
                              ? null
                              : create
                              ? () => onEdit(null)
                              : onImport,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            if (packages.isNotEmpty) const SizedBox(height: 12),
            for (final package in packages)
              _PackageChoice(
                package: package,
                selected: store.selectedId == package.id,
                enabled: !eink,
                onTap: () async {
                  final saved = await store.selectPackage(package.id);
                  if (!saved && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('主题已切换，但未能保存。请重试。')),
                    );
                  }
                },
                onEdit: () => onEdit(package),
                onDelete: () => onDelete(package),
                onExport: transferring ? null : () => onExport(package),
              ),
          ],
        );
      },
    );
  }
}

class _PreviewSwitch extends StatelessWidget {
  const _PreviewSwitch({required this.brightness, required this.onPreview});
  final Brightness brightness;
  final ValueChanged<Brightness> onPreview;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: const StadiumBorder(),
        color: scheme.onSurface.withValues(alpha: .055),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final value in [Brightness.light, Brightness.dark])
            Semantics(
              selected: brightness == value,
              child: IconButton(
                key: ValueKey('theme-preview-${value.name}'),
                tooltip: value == Brightness.light ? '预览浅色外观' : '预览深色外观',
                style: IconButton.styleFrom(
                  minimumSize: const Size(44, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: brightness == value
                      ? scheme.surface
                      : Colors.transparent,
                  foregroundColor: brightness == value
                      ? scheme.primary
                      : scheme.onSurfaceVariant,
                  shape: const StadiumBorder(),
                ),
                icon: Icon(
                  value == Brightness.light
                      ? LucideIcons.sun
                      : LucideIcons.moon,
                  size: 16,
                ),
                onPressed: () => onPreview(value),
              ),
            ),
        ],
      ),
    );
  }
}

extension on AppThemeStyle {
  String get tagline => switch (this) {
    AppThemeStyle.classic => '封面书架 · 阅读统计',
    AppThemeStyle.archive => '档案编号 · 纸感留白',
    AppThemeStyle.minimal => '素净底色 · 分组卡片',
    AppThemeStyle.study => '宣纸暖底 · 黛青点缀',
    AppThemeStyle.expressive => '动态色彩 · 弹性形变',
    AppThemeStyle.miuix => '澎湃极简 · 平滑圆角',
  };
}

class CurrentThemeCard extends StatelessWidget {
  const CurrentThemeCard({
    super.key,
    required this.selectedStyle,
    required this.selectedPackage,
    required this.eink,
    this.onEdit,
    this.compact = false,
  });

  final bool compact;
  final AppThemeStyle selectedStyle;
  final ThemePackage? selectedPackage;
  final bool eink;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = scheme.primary;
    final background = Color.lerp(scheme.surface, accent, .10)!;
    final radius = BorderRadius.circular(
      selectedStyle == AppThemeStyle.archive ? 6 : 20,
    );
    final small = MediaQuery.textScalerOf(context).scale(14) > 19;
    return Material(
      key: const ValueKey('theme-current-card'),
      color: eink ? scheme.surface : background,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: eink ? BorderSide(color: scheme.onSurface) : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: CustomPaint(
        painter: eink || small
            ? null
            : _Landscape(accent: accent, paper: scheme.surface),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          child: FractionallySizedBox(
            widthFactor: eink || small ? 1 : .65,
            alignment: Alignment.centerLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '当前主题',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  selectedPackage?.name ?? selectedStyle.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 22,
                    height: 1.35,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
                if (!compact) ...[
                  const SizedBox(height: 5),
                  if (onEdit == null)
                    Text(
                      eink
                          ? '墨水屏模式'
                          : scheme.brightness == Brightness.dark
                          ? '内置主题 · 深色外观'
                          : '内置主题 · 浅色外观',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    )
                  else
                    TextButton.icon(
                      key: const ValueKey('theme-current-edit'),
                      onPressed: onEdit,
                      icon: const Icon(LucideIcons.pencil, size: 15),
                      label: const Text('编辑'),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A small landscape printed in the active theme ink. All coordinates are
/// relative to the right edge so the text area remains clear on wide screens.
class _Landscape extends CustomPainter {
  const _Landscape({required this.accent, required this.paper});
  final Color accent;
  final Color paper;

  @override
  void paint(Canvas canvas, Size size) {
    final w = (size.width * .56).clamp(0.0, 235.0);
    canvas.save();
    canvas.translate(size.width - w, 0);
    canvas.scale(w / 200, size.height / 112);
    final brush = Paint();
    Color tint(double t) => Color.lerp(paper, accent, t)!;
    void ridge(Path p, double t) {
      canvas.drawPath(
        p
          ..lineTo(200, 112)
          ..lineTo(0, 112)
          ..close(),
        brush..color = tint(t),
      );
    }

    canvas.save();
    canvas.translate(136, 40);
    canvas.scale(1, (w / 200) / (size.height / 112));
    canvas.drawCircle(Offset.zero, 25, brush..color = tint(.17));
    canvas.drawCircle(Offset.zero, 19, brush..color = tint(.82));
    canvas.restore();
    ridge(
      Path()
        ..moveTo(0, 112)
        ..cubicTo(40, 104, 70, 42, 97, 54)
        ..cubicTo(133, 70, 154, 24, 174, 37)
        ..lineTo(200, 53),
      .24,
    );
    ridge(
      Path()
        ..moveTo(0, 112)
        ..cubicTo(45, 108, 76, 66, 101, 70)
        ..cubicTo(141, 75, 161, 48, 200, 40),
      .38,
    );
    ridge(
      Path()
        ..moveTo(0, 112)
        ..quadraticBezierTo(45, 113, 88, 92)
        ..cubicTo(134, 66, 132, 102, 200, 52),
      .58,
    );
    ridge(
      Path()
        ..moveTo(0, 112)
        ..cubicTo(105, 112, 128, 102, 200, 76),
      .84,
    );
    brush
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..strokeCap = StrokeCap.round
      ..color = tint(.9);
    for (final pt in [
      const Offset(75, 34),
      const Offset(88, 25),
      const Offset(95, 38),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(pt.dx - 4, pt.dy - 2)
          ..quadraticBezierTo(pt.dx - 1, pt.dy - 2, pt.dx, pt.dy + 1)
          ..quadraticBezierTo(pt.dx + 1, pt.dy - 2, pt.dx + 4, pt.dy - 3),
        brush,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Landscape oldDelegate) =>
      oldDelegate.accent != accent || oldDelegate.paper != paper;
}

class _PackageChoice extends StatelessWidget {
  const _PackageChoice({
    required this.package,
    required this.selected,
    required this.enabled,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
    this.onExport,
  });
  final ThemePackage package;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback? onExport;

  @override
  Widget build(BuildContext context) {
    final colors = package.colors(Theme.of(context).brightness);
    final outer = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        selected: selected,
        inMutuallyExclusiveGroup: true,
        button: true,
        child: Material(
          color: enabled ? colors.background : outer.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: selected ? outer.primary : outer.outlineVariant,
              width: selected ? 2 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey('theme-package-${package.id}'),
            onTap: enabled ? onTap : null,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
              child: Row(
                children: [
                  Container(
                    width: 52,
                    height: 48,
                    decoration: BoxDecoration(
                      color: enabled ? colors.card : outer.surface,
                      borderRadius: BorderRadius.circular(
                        package.radius.clamp(0, 12),
                      ),
                    ),
                    child: enabled
                        ? Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              for (final palette in [
                                package.light,
                                package.dark,
                              ])
                                FittedBox(child: _Swatches(colors: palette)),
                            ],
                          )
                        : Icon(Icons.palette_outlined, color: outer.onSurface),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          package.name,
                          style: TextStyle(
                            color: enabled ? colors.text : outer.onSurface,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          package.baseStyle.label,
                          style: TextStyle(
                            fontSize: 12,
                            color: enabled
                                ? colors.muted
                                : outer.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (selected)
                    Icon(
                      Icons.check_circle,
                      color: enabled ? colors.accent : outer.onSurface,
                    ),
                  AppPopupMenuButton<String>(
                    tooltip: '管理${package.name}',
                    iconColor: enabled ? colors.text : outer.onSurface,
                    onSelected: (value) {
                      if (value == 'edit') onEdit();
                      if (value == 'delete') onDelete();
                      if (value == 'export') onExport?.call();
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'edit',
                        enabled: enabled,
                        child: const AppMenuLabel(LucideIcons.pencil, '编辑'),
                      ),
                      const PopupMenuItem(
                        value: 'delete',
                        child: AppMenuLabel(
                          LucideIcons.trash,
                          '删除',
                          destructive: true,
                        ),
                      ),
                      PopupMenuItem(
                        value: 'export',
                        enabled: enabled && onExport != null,
                        child: const AppMenuLabel(
                          LucideIcons.file_down,
                          '导出主题包',
                        ),
                      ),
                    ],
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

class _ThemeChoice extends StatelessWidget {
  final bool horizontal;
  final bool singleLine;
  const _ThemeChoice({
    required this.horizontal,
    this.singleLine = false,
    required this.brightness,
    required this.expanded,
    required this.style,
    required this.selected,
    required this.onTap,
  });

  final AppThemeStyle style;
  final bool selected;
  final VoidCallback onTap;

  final Brightness brightness;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final outer = Theme.of(context).colorScheme;
    final eink = einkModeNotifier.value;
    final theme = WenkuTheme.create(
      brightness,
      eink: eink,
      oled: !eink && brightness == Brightness.dark && oledModeNotifier.value,
      highContrast: MediaQuery.highContrastOf(context),
      style: style,
    );
    final radius = BorderRadius.circular(
      AppStyleTokens.of(context).isArchive ? 6 : 16,
    );
    final tint = switch (style) {
      AppThemeStyle.classic => const Color(0xffec8059),
      AppThemeStyle.archive => const Color(0xffb39567),
      AppThemeStyle.minimal => const Color(0xff8294b4),
      AppThemeStyle.study => const Color(0xff548780),
      AppThemeStyle.expressive => theme.colorScheme.primary,
      AppThemeStyle.miuix => const Color(0xff3482ff),
    };
    final preview = ColoredBox(
      color: eink ? outer.surface : Color.lerp(outer.surface, tint, .23)!,
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, 14, 12, expanded ? 14 : 0),
        child: ClipRect(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: expanded ? 1 : .44,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 240),
              child: FractionallySizedBox(
                widthFactor: expanded ? 1 : .82,
                child: Material(
                  elevation: 0,
                  color: theme.scaffoldBackgroundColor,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                    side: BorderSide(
                      color: theme.colorScheme.outlineVariant,
                      width: .7,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: AspectRatio(
                    aspectRatio: 200 / 276,
                    child: Theme(
                      data: theme,
                      child: _MiniScreen(
                        style: style,
                        scheme: theme.colorScheme,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final caption = Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  style.label,
                  maxLines: singleLine ? 1 : null,
                  overflow: singleLine ? TextOverflow.ellipsis : null,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    color: outer.onSurface,
                  ),
                ),
              ),
              Icon(
                selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                key: ValueKey('theme-selected-${style.name}-$selected'),
                size: 19,
                color: selected ? outer.primary : outer.outlineVariant,
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            style.tagline,
            maxLines: singleLine ? 1 : null,
            overflow: singleLine ? TextOverflow.ellipsis : null,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.4,
              color: outer.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: '${style.label}，${style.tagline}',
      child: Material(
        color: outer.surface,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: selected
                ? outer.primary
                : eink
                ? outer.onSurface
                : outer.outlineVariant.withValues(alpha: .55),
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('theme-choice-${style.name}'),
          onTap: onTap,
          child: ExcludeSemantics(
            child: horizontal
                ? Row(
                    children: [
                      SizedBox(width: expanded ? 134 : 100, child: preview),
                      Expanded(child: caption),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [preview, caption],
                  ),
          ),
        ),
      ),
    );
  }
}

/// A 200×276 miniature of each home screen, scaled to the card. Drawn from
/// blocks rather than screenshots so it follows the live palette (light, dark,
/// OLED, e-ink) and never depends on network images or library data.
class _MiniScreen extends StatelessWidget {
  const _MiniScreen({required this.style, required this.scheme});

  final AppThemeStyle style;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) => MediaQuery.withNoTextScaling(
    child: FittedBox(
      fit: BoxFit.cover,
      alignment: Alignment.topCenter,
      child: SizedBox(
        width: 200,
        height: 276,
        child: switch (style) {
          AppThemeStyle.classic => _ClassicMini(scheme: scheme),
          AppThemeStyle.archive => _ArchiveMini(scheme: scheme),
          AppThemeStyle.minimal => _MinimalMini(scheme: scheme),
          AppThemeStyle.study => _StudyMini(scheme: scheme),
          AppThemeStyle.expressive => _ExpressiveMini(scheme: scheme),
          AppThemeStyle.miuix => _MiuixMini(scheme: scheme),
        },
      ),
    ),
  );
}

/// Miuix 缩略图：浅灰画布 + 16dp 平滑白卡 + 澎湃蓝胶囊导航与开关。
class _MiuixMini extends StatelessWidget {
  const _MiuixMini({required this.scheme});

  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final ink = scheme.onSurface;
    final muted = scheme.onSurfaceVariant;
    final line = scheme.outlineVariant;
    final accent = scheme.primary;
    final pill = scheme.secondaryContainer;
    BoxDecoration card() => BoxDecoration(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(12),
    );
    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(11, 11, 11, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 24,
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.search_rounded, size: 12, color: accent),
                      const SizedBox(width: 6),
                      _Bar(
                        width: 58,
                        height: 4,
                        color: muted.withValues(alpha: .55),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: pill,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: _Bar(width: 22, height: 4, color: accent),
                    ),
                    const SizedBox(width: 8),
                    _Bar(
                      width: 22,
                      height: 4,
                      color: muted.withValues(alpha: .45),
                    ),
                    const SizedBox(width: 10),
                    _Bar(
                      width: 22,
                      height: 4,
                      color: muted.withValues(alpha: .45),
                    ),
                  ],
                ),
                const SizedBox(height: 9),
                Container(
                  decoration: card(),
                  padding: const EdgeInsets.all(9),
                  child: Row(
                    children: [
                      _Cover(
                        width: 28,
                        height: 38,
                        radius: 6,
                        color: accent.withValues(alpha: .16),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _Bar(width: 72, height: 5, color: ink),
                            const SizedBox(height: 5),
                            _Bar(
                              width: 50,
                              height: 3.5,
                              color: muted.withValues(alpha: .5),
                            ),
                            const SizedBox(height: 7),
                            Container(
                              height: 3,
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainer,
                                borderRadius: BorderRadius.circular(2),
                              ),
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(
                                widthFactor: .52,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: accent,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 9),
                Container(
                  decoration: card(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          _Bar(width: 76, height: 4.5, color: ink),
                          const Spacer(),
                          Container(
                            width: 22,
                            height: 12,
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              color: accent,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            alignment: Alignment.centerRight,
                            child: Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: scheme.onPrimary,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        child: Container(height: 0.6, color: line),
                      ),
                      Row(
                        children: [
                          _Bar(
                            width: 64,
                            height: 4,
                            color: muted.withValues(alpha: .6),
                          ),
                          const Spacer(),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 12,
                            color: muted.withValues(alpha: .6),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Container(
          height: 26,
          decoration: BoxDecoration(
            color: scheme.surface,
            border: Border(top: BorderSide(color: line, width: 0.5)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: pill,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(Icons.home_rounded, size: 11, color: accent),
              ),
              for (final icon in [
                Icons.movie_outlined,
                Icons.auto_stories_outlined,
                Icons.person_outline_rounded,
              ])
                Icon(icon, size: 11, color: muted.withValues(alpha: .65)),
            ],
          ),
        ),
      ],
    );
  }
}

class _ExpressiveMini extends StatelessWidget {
  const _ExpressiveMini({required this.scheme});
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    Widget pill(Color color, Widget child) => Material(
      color: color,
      shape: const StadiumBorder(),
      child: Padding(padding: const EdgeInsets.all(7), child: child),
    );
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          pill(
            scheme.surfaceContainerHighest,
            Row(
              children: [
                Icon(Icons.search, size: 14, color: scheme.onSurface),
                const SizedBox(width: 8),
                _Bar(width: 60, height: 4, color: scheme.outline),
              ],
            ),
          ),
          Row(
            spacing: 3,
            children: [
              for (var i = 0; i < 4; i++)
                Expanded(
                  child: pill(
                    i == 0 ? scheme.primary : scheme.surface,
                    _Bar(
                      width: 18,
                      height: 5,
                      color: i == 0 ? scheme.onPrimary : scheme.outline,
                    ),
                  ),
                ),
            ],
          ),
          for (final color in [
            scheme.primaryContainer,
            scheme.tertiaryContainer,
          ])
            Expanded(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(9),
                  child: Row(
                    spacing: 9,
                    children: [
                      Container(
                        width: 36,
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 7,
                        children: [
                          _Bar(width: 64, height: 6, color: scheme.onSurface),
                          _Bar(
                            width: 88,
                            height: 4,
                            color: scheme.outlineVariant,
                          ),
                          _Bar(width: 42, height: 4, color: scheme.primary),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              pill(
                scheme.secondaryContainer,
                Icon(
                  Icons.home_rounded,
                  size: 15,
                  color: scheme.onSecondaryContainer,
                ),
              ),
              for (final icon in [
                Icons.movie_outlined,
                Icons.library_books_outlined,
                Icons.person_outline,
              ])
                Icon(icon, size: 15, color: scheme.onSurfaceVariant),
            ],
          ),
        ],
      ),
    );
  }
}

/// 书斋缩略图：宣纸画布 + 温润圆角卡 + 黛青竖签与进度。
class _StudyMini extends StatelessWidget {
  const _StudyMini({required this.scheme});

  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final ink = scheme.onSurface;
    final muted = scheme.onSurfaceVariant;
    final line = scheme.outlineVariant;
    final accent = scheme.primary;
    BoxDecoration card() => BoxDecoration(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: line, width: 0.7),
    );
    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(width: 3, height: 12, color: accent),
                    const SizedBox(width: 6),
                    _Bar(width: 40, height: 5, color: ink),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  decoration: card(),
                  padding: const EdgeInsets.all(8),
                  child: Row(
                    children: [
                      _Cover(
                        width: 26,
                        height: 36,
                        radius: 3,
                        color: accent.withValues(alpha: .18),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _Bar(width: 70, height: 4.5, color: ink),
                            const SizedBox(height: 5),
                            _Bar(
                              width: 46,
                              height: 3.5,
                              color: muted.withValues(alpha: .55),
                            ),
                            const SizedBox(height: 7),
                            Container(
                              height: 2.5,
                              color: line,
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(
                                widthFactor: .42,
                                child: Container(color: accent),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (var i = 0; i < 3; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      _Cover(
                        width: 50,
                        height: 66,
                        radius: 6,
                        color: scheme.surface,
                        border: line,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  decoration: card(),
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Bar(
                        width: 84,
                        height: 4,
                        color: ink.withValues(alpha: .85),
                      ),
                      const SizedBox(height: 6),
                      _Bar(
                        width: 60,
                        height: 4,
                        color: muted.withValues(alpha: .5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Container(
          height: 24,
          decoration: BoxDecoration(
            color: scheme.surface,
            border: Border(top: BorderSide(color: line, width: 0.7)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            children: [
              for (var i = 0; i < 4; i++) ...[
                if (i > 0) const Spacer(),
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: i == 0 ? accent : Colors.transparent,
                    borderRadius: BorderRadius.circular(2.5),
                    border: Border.all(
                      color: i == 0 ? accent : muted.withValues(alpha: .6),
                      width: 1,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ClassicMini extends StatelessWidget {
  const _ClassicMini({required this.scheme});

  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final ink = scheme.onSurface;
    final muted = scheme.onSurfaceVariant;
    final accent = scheme.primary;
    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Search capsule, the first thing the old home screen showed.
                Container(
                  height: 24,
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      Icon(Icons.search, size: 11, color: muted),
                      const SizedBox(width: 5),
                      _Bar(
                        width: 54,
                        height: 4,
                        color: muted.withValues(alpha: .45),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (var i = 0; i < 3; i++) ...[
                      if (i > 0) const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _Bar(
                            width: i == 0 ? 20 : 16,
                            height: 5,
                            color: i == 0 ? ink : muted.withValues(alpha: .5),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            width: 12,
                            height: 2,
                            color: i == 0 ? accent : Colors.transparent,
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 10),
                // Text-only continue row: no cover, exactly like the old build.
                _Bar(width: 92, height: 5, color: ink),
                const SizedBox(height: 5),
                _Bar(width: 60, height: 4, color: muted.withValues(alpha: .55)),
                const SizedBox(height: 12),
                Text(
                  '排行榜',
                  style: TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    for (var i = 0; i < 3; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      _Cover(
                        width: 40,
                        height: 54,
                        radius: 8,
                        color: accent.withValues(alpha: .09 + i * .04),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (var i = 0; i < 3; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      _Cover(
                        width: 46,
                        height: 58,
                        radius: 8,
                        color: scheme.surface,
                        border: scheme.outlineVariant,
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
        // The old dock: four flat destinations, orange selection.
        Container(
          height: 26,
          color: scheme.surface,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              for (var i = 0; i < 4; i++) ...[
                if (i > 0) const Spacer(),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: i == 0 ? accent : muted.withValues(alpha: .45),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(height: 3),
                    _Bar(
                      width: 10,
                      height: 2.5,
                      color: i == 0 ? accent : muted.withValues(alpha: .35),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ArchiveMini extends StatelessWidget {
  const _ArchiveMini({required this.scheme});

  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final ink = scheme.onSurface;
    final muted = scheme.onSurfaceVariant;
    final line = scheme.outlineVariant;
    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'SHIJINPU',
                  style: TextStyle(
                    fontSize: 8,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2.2,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 5),
                Container(height: 1, color: ink),
                const SizedBox(height: 7),
                Text(
                  '01 / READING',
                  style: TextStyle(
                    fontSize: 5.5,
                    letterSpacing: 1.2,
                    color: muted,
                  ),
                ),
                const SizedBox(height: 7),
                Container(
                  height: 68,
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    border: Border.all(color: line),
                  ),
                  padding: const EdgeInsets.all(7),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Cover(
                        width: 36,
                        height: 52,
                        radius: 2,
                        color: scheme.surfaceContainerHigh,
                      ),
                      const SizedBox(width: 7),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 4),
                          _Bar(width: 62, height: 5, color: ink),
                          const SizedBox(height: 6),
                          _Bar(width: 46, height: 3.5, color: muted),
                          const SizedBox(height: 5),
                          _Bar(width: 30, height: 3.5, color: muted),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Container(height: 1, color: line),
                const SizedBox(height: 7),
                for (var i = 0; i < 3; i++) ...[
                  if (i > 0) const SizedBox(height: 7),
                  Row(
                    children: [
                      _Cover(
                        width: 20,
                        height: 28,
                        radius: 2,
                        color: scheme.surfaceContainerHigh,
                      ),
                      const SizedBox(width: 7),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _Bar(width: 68, height: 4, color: ink),
                          const SizedBox(height: 5),
                          _Bar(width: 44, height: 3.5, color: muted),
                        ],
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        // The archive dock floats as a glass capsule above the page.
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
          child: Container(
            height: 24,
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: line),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                for (var i = 0; i < 4; i++) ...[
                  if (i > 0) const Spacer(),
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: i == 0 ? ink : muted.withValues(alpha: .35),
                      borderRadius: BorderRadius.circular(i == 0 ? 2 : 4),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MinimalMini extends StatelessWidget {
  const _MinimalMini({required this.scheme});

  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final ink = scheme.onSurface;
    final muted = scheme.onSurfaceVariant;
    final line = scheme.outlineVariant;
    final accent = scheme.primary;
    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 极简顶栏：纯白细描边搜索框 + 同款功能轻按钮
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: 22,
                        decoration: BoxDecoration(
                          color: scheme.surface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: line, width: 0.7),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 7),
                        child: Row(
                          children: [
                            Icon(Icons.search, size: 10, color: muted),
                            const SizedBox(width: 5),
                            _Bar(
                              width: 54,
                              height: 3.5,
                              color: muted.withValues(alpha: .45),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: scheme.surface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: line, width: 0.7),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                // 极简频道条：浮起纯白细边胶囊选中态
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surface,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: line, width: 0.7),
                      ),
                      child: _Bar(width: 18, height: 3.5, color: ink),
                    ),
                    const SizedBox(width: 10),
                    _Bar(
                      width: 16,
                      height: 3.5,
                      color: muted.withValues(alpha: .5),
                    ),
                    const SizedBox(width: 10),
                    _Bar(
                      width: 16,
                      height: 3.5,
                      color: muted.withValues(alpha: .5),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                // 分组白卡 1（概览 / 继续阅读）
                Container(
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: line, width: 0.7),
                  ),
                  padding: const EdgeInsets.all(7),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Bar(
                        width: 48,
                        height: 3,
                        color: muted.withValues(alpha: .55),
                      ),
                      const SizedBox(height: 5),
                      _Bar(width: 88, height: 4.5, color: ink),
                      const SizedBox(height: 7),
                      Container(
                        height: 2.5,
                        decoration: BoxDecoration(
                          color: line,
                          borderRadius: BorderRadius.circular(2),
                        ),
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: 0.56,
                          child: Container(
                            decoration: BoxDecoration(
                              color: accent,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 7),
                // 分组白卡 2（标准分组列表卡片 + 缩进分隔线）
                Container(
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: line, width: 0.7),
                  ),
                  child: Column(
                    children: [
                      for (var i = 0; i < 3; i++) ...[
                        if (i > 0)
                          Padding(
                            padding: const EdgeInsets.only(left: 24),
                            child: Container(height: 0.6, color: line),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6.5,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 9,
                                height: 9,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(3),
                                  border: Border.all(
                                    color: muted.withValues(alpha: .8),
                                    width: 1,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 7),
                              _Bar(
                                width: i == 0 ? 52 : (i == 1 ? 42 : 60),
                                height: 4,
                                color: ink.withValues(alpha: .85),
                              ),
                              const Spacer(),
                              Icon(
                                Icons.chevron_right,
                                size: 9,
                                color: muted.withValues(alpha: .55),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 7),
                // 分组白卡 3（系统区 2 行分组卡）
                Container(
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: line, width: 0.7),
                  ),
                  child: Column(
                    children: [
                      for (var i = 0; i < 2; i++) ...[
                        if (i > 0)
                          Padding(
                            padding: const EdgeInsets.only(left: 24),
                            child: Container(height: 0.6, color: line),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6.5,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 9,
                                height: 9,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(3),
                                  border: Border.all(
                                    color: muted.withValues(alpha: .8),
                                    width: 1,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 7),
                              _Bar(
                                width: i == 0 ? 38 : 30,
                                height: 4,
                                color: ink.withValues(alpha: .85),
                              ),
                              const Spacer(),
                              Icon(
                                Icons.chevron_right,
                                size: 9,
                                color: muted.withValues(alpha: .55),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        // 贴底极简纯白细边底栏
        Container(
          height: 24,
          decoration: BoxDecoration(
            color: scheme.surface,
            border: Border(top: BorderSide(color: line, width: 0.7)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              for (var i = 0; i < 4; i++) ...[
                if (i > 0) const Spacer(),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(2.5),
                        border: Border.all(
                          color: i == 0 ? accent : muted.withValues(alpha: .55),
                          width: 1.1,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2.5),
                    _Bar(
                      width: 9,
                      height: 2,
                      color: i == 0 ? accent : muted.withValues(alpha: .4),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.width, required this.height, required this.color});

  final double width;
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(height / 2),
    ),
  );
}

class _Cover extends StatelessWidget {
  const _Cover({
    required this.width,
    required this.height,
    required this.radius,
    required this.color,
    this.border,
  });

  final double width;
  final double height;
  final double radius;
  final Color color;
  final Color? border;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      border: border == null ? null : Border.all(color: border!),
    ),
  );
}

class _ImportPreview extends StatelessWidget {
  const _ImportPreview({required this.outcome});
  final ThemeImportOutcome outcome;

  @override
  Widget build(BuildContext context) {
    final package = outcome.package;
    return AlertDialog(
      title: const Text('导入主题包'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            package.name,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          for (final mode in [Brightness.light, Brightness.dark])
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                children: [
                  Text(mode == Brightness.light ? '浅色' : '深色'),
                  _Swatches(colors: package.colors(mode)),
                ],
              ),
            ),
          if (outcome.ignoredCategories.isNotEmpty) ...[
            const Text('以下项目暂不支持，导入时会忽略'),
            for (final item in outcome.ignoredCategories) Text('· $item'),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('仅保存'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('保存并应用'),
        ),
      ],
    );
  }
}

class _Swatches extends StatelessWidget {
  const _Swatches({required this.colors});
  final ThemeColors colors;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 4,
    children: [
      for (final color in [
        colors.accent,
        colors.background,
        colors.card,
        colors.text,
      ])
        DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant,
              width: .6,
            ),
          ),
          child: const SizedBox.square(dimension: 18),
        ),
    ],
  );
}
