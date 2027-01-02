import 'package:material_3_expressive/components/lists/components/m3e_list_interaction.dart';
import 'package:material_3_expressive/material_3_expressive.dart'
    show M3EShapeContainer, M3EShapeKind, M3EList, M3EListItem;
import '../expressive/expressive_motion.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_lucide/flutter_lucide.dart';

import '../../l10n/app_localizations.dart';
import '../../pages/settings_category_page.dart';
import '../../services/app_locale_service.dart';
import '../../services/app_theme_style.dart';
import '../home/home_design.dart';
import 'settings_presentation.dart';
import 'settings_widgets.dart';

/// The phone home and desktop sidebar search the same visible category rows.
class SettingsHomeList extends StatelessWidget {
  const SettingsHomeList({
    super.key,
    required this.categories,
    required this.search,
    required this.onSearchChanged,
    required this.onOpen,
    this.selectedTitle,
    this.selectedId,
    this.header,
    this.scrollController,
  });

  final List<SettingsCategory> categories;
  final TextEditingController search;
  final ValueChanged<String> onSearchChanged;
  final void Function(SettingsCategory category, String? itemTitle) onOpen;
  final String? selectedTitle;
  final String? selectedId;
  final Widget? header;
  final ScrollController? scrollController;

  bool _isSelected(SettingsCategory category) {
    if (selectedId != null) return category.stableId == selectedId;
    return category.title == selectedTitle;
  }

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final polished = SettingsPresentation.of(context);
    final query = search.text.trim().toLowerCase();
    final results = <(SettingsCategory, SettingsItem?)>[];
    if (query.isNotEmpty) {
      for (final category in categories) {
        if (category.pageBuilder != null) {
          if (_matches(
            category.title,
            category.subtitle,
            category.keywords,
            query,
          )) {
            results.add((category, null));
          }
        } else {
          final items = category.resolveItems(context);
          var matchedItem = false;
          for (final item in items) {
            if (_matches(item.title, item.subtitle, item.keywords, query)) {
              results.add((category, item));
              matchedItem = true;
            }
          }
          if (!matchedItem &&
              _matches(
                category.title,
                category.subtitle,
                category.keywords,
                query,
              )) {
            results.add((category, null));
          }
        }
      }
    }
    final material = isMaterialSettings(palette);
    final fieldPadding = polished
        ? const EdgeInsets.fromLTRB(16, 8, 16, 12)
        : const EdgeInsets.fromLTRB(12, 12, 12, 10);
    final input = TextField(
      key: const ValueKey('settings-search'),
      controller: search,
      onChanged: onSearchChanged,
      textInputAction: TextInputAction.search,
      style: TextStyle(
        fontSize: polished ? 15 : 13.5,
        height: polished ? 1.3 : null,
        color: palette.ink,
      ),
      decoration: material
          ? _materialSearchDecoration(palette, polished)
          : polished
          ? _polishedSearchDecoration(palette)
          : _desktopSearchDecoration(palette),
    );
    final field = material
        ? _materialSearchField(context, fieldPadding, input)
        : Padding(padding: fieldPadding, child: input);
    final empty = query.isNotEmpty && results.isEmpty;
    final message = Text('未找到匹配的设置项', style: TextStyle(color: palette.muted));
    final noResults = Center(
      child: material
          ? SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.search_off_rounded,
                    size: 34,
                    color: palette.accentText,
                  ),
                  const SizedBox(height: 12),
                  message,
                  TextButton(
                    onPressed: () {
                      search.clear();
                      onSearchChanged('');
                    },
                    child: const Text('显示全部设置'),
                  ),
                ],
              ),
            )
          : message,
    );
    final padding = EdgeInsets.fromLTRB(
      16,
      4,
      16,
      MediaQuery.paddingOf(context).bottom + 24,
    );
    final listKey = ValueKey(query.isEmpty ? 'categories' : 'search');
    if (header case final bar?) {
      return CustomScrollView(
        controller: scrollController,
        slivers: [
          bar,
          PinnedHeaderSliver(
            child: ColoredBox(color: palette.canvas, child: field),
          ),
          if (empty)
            SliverFillRemaining(hasScrollBody: false, child: noResults)
          else
            SliverPadding(
              padding: padding,
              sliver: SliverList.list(
                key: listKey,
                children: _mobileRows(context, palette, query, results),
              ),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        field,
        Expanded(
          child: empty
              ? noResults
              : !polished
              ? _buildDesktopList(context, palette, query, results)
              : palette.isArchive
              ? _buildArchiveList(context, palette, query, results)
              : ListView(
                  key: listKey,
                  padding: padding,
                  children: _mobileRows(context, palette, query, results),
                ),
        ),
      ],
    );
  }

  Widget _materialSearchField(
    BuildContext context,
    EdgeInsets padding,
    TextField input,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final animate = expressiveMotionEnabled(context);
    return Focus(
      canRequestFocus: false,
      child: Builder(
        builder: (context) {
          final focused = Focus.of(context).hasFocus;
          return AnimatedContainer(
            duration: animate
                ? const Duration(milliseconds: 180)
                : Duration.zero,
            curve: Curves.easeOutCubic,
            margin: focused && animate
                ? padding.copyWith(
                    left: padding.left - 4,
                    right: padding.right - 4,
                  )
                : padding,
            decoration: ShapeDecoration(
              shape: const StadiumBorder(),
              color: focused
                  ? Color.alphaBlend(
                      scheme.primary.withValues(alpha: .12),
                      scheme.surfaceContainerHigh,
                    )
                  : scheme.surfaceContainerHigh,
            ),
            child: input,
          );
        },
      ),
    );
  }

  InputDecoration _materialSearchDecoration(HomePalette palette, bool mobile) {
    final size = mobile ? 48.0 : 40.0;
    final constraints = BoxConstraints(minWidth: size, minHeight: size);
    return InputDecoration(
      hintText: '搜索设置项…',
      hintStyle: TextStyle(fontSize: mobile ? 15 : 13.5, color: palette.muted),
      isDense: true,
      filled: false,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      contentPadding: EdgeInsets.symmetric(
        vertical: mobile ? 12 : 10,
        horizontal: 16,
      ),
      prefixIconConstraints: constraints,
      prefixIcon: Icon(
        Icons.search_rounded,
        color: palette.muted,
        size: mobile ? 23 : 20,
      ),
      suffixIconConstraints: constraints,
      suffixIcon: search.text.isEmpty
          ? null
          : IconButton(
              tooltip: '清空搜索',
              constraints: constraints,
              icon: Icon(Icons.close_rounded, size: 20, color: palette.muted),
              onPressed: () {
                search.clear();
                onSearchChanged('');
              },
            ),
    );
  }

  InputDecoration _polishedSearchDecoration(HomePalette palette) {
    final radius = switch (palette.style) {
      AppThemeStyle.classic => 24.0,
      AppThemeStyle.minimal => 16.0,
      AppThemeStyle.study => 12.0,
      AppThemeStyle.expressive => 28.0,
      AppThemeStyle.miuix => 16.0,
      AppThemeStyle.archive => 4.0,
    };
    final baseBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide(
        color: palette.line,
        width: palette.eink ? 1.0 : 0.6,
      ),
    );
    final focusColor = palette.eink
        ? Colors.black
        : palette.isArchive
        ? palette.ink.withValues(alpha: 0.7)
        : palette.accentText.withValues(alpha: 0.6);
    return InputDecoration(
      hintText: '搜索设置项...',
      hintStyle: TextStyle(fontSize: 15, color: palette.muted),
      isDense: true,
      prefixIcon: Padding(
        padding: EdgeInsets.only(
          left: palette.isArchive ? 14 : 16,
          right: palette.isArchive ? 10 : 12,
        ),
        child: Icon(LucideIcons.search, color: palette.muted, size: 20),
      ),
      prefixIconConstraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      suffixIcon: search.text.isEmpty
          ? null
          : IconButton(
              tooltip: '清空搜索',
              icon: Icon(LucideIcons.x, size: 18, color: palette.muted),
              onPressed: () {
                search.clear();
                onSearchChanged('');
              },
            ),
      suffixIconConstraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      filled: true,
      fillColor: palette.surface,
      contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      border: baseBorder,
      enabledBorder: baseBorder,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radius),
        borderSide: BorderSide(
          color: focusColor,
          width: palette.eink ? 1.2 : 1.0,
        ),
      ),
    );
  }

  InputDecoration _desktopSearchDecoration(HomePalette palette) {
    final radius = switch (palette.style) {
      AppThemeStyle.classic => 12.0,
      AppThemeStyle.minimal => 14.0,
      AppThemeStyle.expressive => 24.0,
      AppThemeStyle.miuix => 14.0,
      AppThemeStyle.study => 10.0,
      AppThemeStyle.archive => 4.0,
    };
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(radius),
      borderSide: BorderSide(
        color: palette.line,
        width: palette.eink ? 1.0 : 0.6,
      ),
    );
    return InputDecoration(
      hintText: '搜索设置项...',
      hintStyle: TextStyle(fontSize: 13.5, color: palette.muted),
      isDense: true,
      prefixIcon: Icon(LucideIcons.search, color: palette.muted, size: 18),
      suffixIcon: search.text.isEmpty
          ? null
          : IconButton(
              tooltip: '清空搜索',
              icon: Icon(LucideIcons.x, size: 16, color: palette.muted),
              onPressed: () {
                search.clear();
                onSearchChanged('');
              },
            ),
      filled: true,
      fillColor: palette.surface,
      contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      border: border,
      enabledBorder: border,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radius),
        borderSide: BorderSide(
          color: palette.eink
              ? Colors.black
              : palette.isArchive
              ? palette.ink.withValues(alpha: 0.7)
              : palette.accentText.withValues(alpha: 0.6),
          width: 1.0,
        ),
      ),
    );
  }

  Widget _mobileGroup(
    BuildContext context,
    HomePalette palette, {
    required double indent,
    required List<SettingsCategoryRow> children,
  }) {
    // Keep the existing wrapping rows when readers request large type.
    if (!palette.builtInExpressive ||
        MediaQuery.textScalerOf(context).scale(16) > 20 ||
        (children.any((row) => row.showValue) && _stackValues(context))) {
      return SettingsGroupCard(indent: indent, children: children);
    }
    return M3EList(
      margin: EdgeInsets.zero,
      outerRadius: SettingsGroupCard.outerRadius,
      innerRadius: SettingsGroupCard.innerRadius,
      gap: SettingsGroupCard.gap,
      color: settingsGroupSurface(context, palette),
      itemCount: children.length,
      onTap: (i) => children[i].onTap(),
      itemBuilder: (context, i) =>
          children[i]._expressiveItem(context, palette),
    );
  }

  List<Widget> _mobileRows(
    BuildContext context,
    HomePalette palette,
    String query,
    List<(SettingsCategory, SettingsItem?)> results,
  ) {
    final isClassicStyle = palette.style == AppThemeStyle.classic;
    final dividerIndent = isClassicStyle
        ? SettingsGroupCard.dividerIndent
        : 48.0;
    if (query.isNotEmpty) {
      return [
        _mobileGroup(
          context,
          palette,
          indent: dividerIndent,
          children: [
            for (final (category, item) in results)
              SettingsCategoryRow(
                category: category,
                title: item?.title,
                subtitle: item == null
                    ? category.subtitle
                    : '${category.title}${item.subtitle == null ? '' : ' · ${item.subtitle}'}',
                showValue: false,
                onTap: () => onOpen(category, item?.title),
              ),
          ],
        ),
      ];
    }
    final groups = _groupCategories(categories);
    return [
      for (var i = 0; i < groups.length; i++) ...[
        if (_groupLabel(context, groups[i].first.group) case final label?)
          SettingsGroupLabel(title: label, first: i == 0, inset: 6)
        else if (i > 0)
          const SizedBox(height: 14),
        _mobileGroup(
          context,
          palette,
          indent: dividerIndent,
          children: [
            for (final category in groups[i])
              SettingsCategoryRow(
                key: ValueKey('settings-entry-${category.title}'),
                category: category,
                subtitle: isClassicStyle || palette.isExpressive
                    ? category.subtitle
                    : null,
                selected: _isSelected(category),
                onTap: () => onOpen(category, null),
              ),
          ],
        ),
      ],
    ];
  }

  /// 档案主题：温润纸面无大圆角外框，按分组小标题 + 发丝缩进线切分层级。
  Widget _buildArchiveList(
    BuildContext context,
    HomePalette palette,
    String query,
    List<(SettingsCategory, SettingsItem?)> results,
  ) {
    final bottom = MediaQuery.paddingOf(context).bottom + 24;
    if (query.isNotEmpty) {
      return ListView(
        key: const ValueKey('search'),
        padding: EdgeInsets.only(top: 4, bottom: bottom),
        children: [
          for (var i = 0; i < results.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                indent: 48,
                endIndent: 16,
                color: palette.line,
              ),
            SettingsCategoryRow(
              category: results[i].$1,
              title: results[i].$2?.title,
              subtitle: results[i].$2 == null
                  ? results[i].$1.subtitle
                  : '${results[i].$1.title}${results[i].$2!.subtitle == null ? '' : ' · ${results[i].$2!.subtitle}'}',
              showValue: false,
              onTap: () => onOpen(results[i].$1, results[i].$2?.title),
            ),
          ],
        ],
      );
    }
    final groups = _groupCategories(categories);
    return ListView(
      key: const ValueKey('categories'),
      padding: EdgeInsets.only(top: 4, bottom: bottom),
      children: [
        for (var g = 0; g < groups.length; g++) ...[
          if (_groupLabel(context, groups[g].first.group) case final label?)
            Padding(
              padding: EdgeInsets.fromLTRB(16, g == 0 ? 4 : 18, 16, 4),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.3,
                  letterSpacing: 0.6,
                  color: palette.muted,
                ),
              ),
            )
          else if (g > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Divider(height: 1, color: palette.line),
            ),
          for (var i = 0; i < groups[g].length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                indent: 48,
                endIndent: 16,
                color: palette.line,
              ),
            SettingsCategoryRow(
              key: ValueKey('settings-entry-${groups[g][i].title}'),
              category: groups[g][i],
              selected: _isSelected(groups[g][i]),
              onTap: () => onOpen(groups[g][i], null),
            ),
          ],
        ],
      ],
    );
  }

  static List<List<SettingsCategory>> _groupCategories(
    List<SettingsCategory> categories,
  ) {
    final groups = <List<SettingsCategory>>[];
    for (final category in categories) {
      if (groups.isEmpty || groups.last.first.group != category.group) {
        groups.add([category]);
      } else {
        groups.last.add(category);
      }
    }
    return groups;
  }

  static String? _groupLabel(
    BuildContext context,
    SettingsCategoryGroup group,
  ) {
    final l10n = AppLocalizations.of(context);
    return switch (group) {
      SettingsCategoryGroup.experience => l10n.settingsGroupPreferences,
      SettingsCategoryGroup.dataAndExtensions =>
        l10n.settingsGroupDataAndExtensions,
      SettingsCategoryGroup.system => null,
    };
  }

  Widget _buildDesktopList(
    BuildContext context,
    HomePalette palette,
    String query,
    List<(SettingsCategory, SettingsItem?)> results,
  ) {
    final groups = _groupCategories(categories);
    return ListView(
      key: ValueKey(query.isEmpty ? 'categories' : 'search'),
      padding: EdgeInsets.fromLTRB(
        12,
        2,
        12,
        MediaQuery.paddingOf(context).bottom + 16,
      ),
      children: [
        if (query.isEmpty)
          for (var g = 0; g < groups.length; g++) ...[
            if (_groupLabel(context, groups[g].first.group) case final label?)
              Padding(
                padding: EdgeInsets.fromLTRB(10, g == 0 ? 4 : 14, 10, 4),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.3,
                    letterSpacing: palette.isArchive ? 0.6 : 0.2,
                    fontWeight: FontWeight.w600,
                    color: palette.muted,
                  ),
                ),
              )
            else if (g > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: Divider(height: 1, thickness: 0.6, color: palette.line),
              ),
            for (final category in groups[g])
              SettingsCategoryRow(
                key: ValueKey('settings-entry-${category.title}'),
                category: category,
                selected: _isSelected(category),
                onTap: () => onOpen(category, null),
              ),
          ]
        else
          for (final (category, item) in results)
            SettingsCategoryRow(
              category: category,
              title: item?.title,
              subtitle: item == null
                  ? category.subtitle
                  : '${category.title}${item.subtitle == null ? '' : ' · ${item.subtitle}'}',
              showValue: false,
              onTap: () => onOpen(category, item?.title),
            ),
      ],
    );
  }

  static bool _matches(
    String title,
    String? subtitle,
    List<String> keywords,
    String query,
  ) {
    final locale = AppLocaleService.instance;
    if (locale.matchesQuery(title, query)) return true;
    if (subtitle != null && locale.matchesQuery(subtitle, query)) return true;
    for (final keyword in keywords) {
      if (locale.matchesQuery(keyword, query)) return true;
    }
    return false;
  }
}

// Make room for status labels without squeezing the title into one or two
// characters. Search results have no trailing value and can keep M3EList.
bool _stackValues(BuildContext context) =>
    MediaQuery.sizeOf(context).width < 360 ||
    MediaQuery.textScalerOf(context).scale(14) > 16;

class SettingsCategoryRow extends StatelessWidget {
  const SettingsCategoryRow({
    super.key,
    required this.category,
    required this.onTap,
    this.title,
    this.subtitle,
    this.selected = false,
    this.showValue = true,
  });

  final SettingsCategory category;
  final VoidCallback onTap;
  final String? title;
  final String? subtitle;
  final bool selected;
  final bool showValue;

  IconData _resolvedIcon() => settingsPresentationIcon(
    category.id ?? category.title,
    settingsPresentationIcon(category.title, category.icon),
  );

  Widget _categoryIcon(
    BuildContext context,
    HomePalette palette, {
    required bool desktop,
    required Color color,
  }) {
    if (!isMaterialSettings(palette)) {
      return Icon(_resolvedIcon(), size: desktop ? 18 : 20, color: color);
    }
    final scheme = Theme.of(context).colorScheme;
    // Use paired dynamic roles so shapes and glyphs remain legible across seeds.
    final (glyph, glyphSize) = switch (category.id) {
      'appearance' => (Icons.palette_rounded, 24.0),
      'reading' => (Icons.auto_stories_rounded, 23.0),
      'media' => (Icons.headphones_rounded, 27.0),
      'general' => (Icons.verified_user_rounded, 25.0),
      'data' => (Icons.cloud_sync_rounded, 24.0),
      'extensions' => (Icons.extension_rounded, 23.0),
      'network' => (Icons.public_rounded, 24.0),
      'about' => (Icons.info_rounded, 23.0),
      _ => (_resolvedIcon(), 24.0),
    };
    final (background, foreground) = selected
        ? (scheme.primary, scheme.onPrimary)
        : switch (category.id) {
            'media' || 'extensions' => (
              scheme.tertiaryContainer,
              scheme.onTertiaryContainer,
            ),
            'reading' ||
            'data' ||
            'about' => (scheme.secondaryContainer, scheme.onSecondaryContainer),
            _ => (scheme.primaryContainer, scheme.onPrimaryContainer),
          };
    final size = desktop ? 32.0 : 42.0;
    final icon = Icon(
      glyph,
      size: desktop ? glyphSize * .8 : glyphSize,
      color: foreground,
    );
    final badge = M3EShapeContainer(
      kind: M3EShapeKind.cookie9Sided,
      width: size,
      height: size,
      color: background,
      child: Center(
        child: category.id == 'media'
            ? Stack(
                alignment: Alignment.center,
                children: [
                  icon,
                  Icon(
                    Icons.play_arrow_rounded,
                    size: desktop ? 10 : 12,
                    color: foreground,
                  ),
                ],
              )
            : icon,
      ),
    );
    if (!expressiveMotionEnabled(context)) return badge;
    // Observe the row's existing press state without adding a competing gesture.
    return Builder(
      builder: (context) {
        final pressed =
            M3EListInteractionScope.maybeOf(context)?.state.pressed ?? false;
        return AnimatedScale(
          scale: pressed
              ? .88
              : selected
              ? 1.07
              : 1,
          duration: pressed
              ? const Duration(milliseconds: 80)
              : ExpressiveSpring.duration,
          curve: pressed ? Curves.easeOut : const ExpressiveSpring(),
          child: badge,
        );
      },
    );
  }

  Widget _valueText(String text, HomePalette palette) => Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(fontSize: 12.5, color: palette.muted),
  );

  Widget? _buildValueWidget(HomePalette palette) {
    if (!showValue || title != null) return null;
    if (category.valueBuilder case final builder?) {
      return builder((text) => _valueText(text, palette));
    }
    if (category.value case final text? when text.isNotEmpty) {
      return _valueText(text, palette);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final polished = SettingsPresentation.of(context);
    if (polished) {
      return _buildPolishedRow(context, palette);
    }
    return _buildDesktopRow(context, palette);
  }

  Widget _buildDesktopRow(BuildContext context, HomePalette palette) {
    final material = isMaterialSettings(palette);
    final animate = material && expressiveMotionEnabled(context);
    final stack = material && _stackValues(context);
    final radius = BorderRadius.circular(switch (palette.style) {
      AppThemeStyle.classic => 10.0,
      AppThemeStyle.minimal => 12.0,
      AppThemeStyle.expressive => material && !selected ? 12.0 : 20.0,
      AppThemeStyle.miuix => 14.0,
      AppThemeStyle.study => 10.0,
      AppThemeStyle.archive => 4.0,
    });
    final selectedBg = palette.isExpressive && !palette.eink
        ? Theme.of(context).colorScheme.secondaryContainer
        : palette.isArchive
        ? palette.soft
        : palette.surface;
    final selectedColor = palette.eink
        ? palette.ink
        : palette.isArchive
        ? palette.ink
        : palette.accentText;
    final valueWidget = _buildValueWidget(palette);
    final duration = material && !animate
        ? Duration.zero
        : kThemeChangeDuration;
    final tile = Material(
      color: selected && !material ? selectedBg : Colors.transparent,
      animationDuration: duration,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: selected && !material
            ? BorderSide(color: palette.line, width: palette.eink ? 1 : 0.6)
            : BorderSide.none,
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        hoverColor: material ? palette.accentText.withValues(alpha: .08) : null,
        hoverDuration: material
            ? (animate ? const Duration(milliseconds: 120) : Duration.zero)
            : null,
        focusColor: material ? palette.accentText.withValues(alpha: .14) : null,
        splashColor: palette.accentText.withValues(alpha: 0.08),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: subtitle == null ? 42 : 54),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                _categoryIcon(
                  context,
                  palette,
                  desktop: true,
                  color: selected ? selectedColor : palette.muted,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title ?? category.title,
                        maxLines: material ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 14,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                      if (stack && valueWidget != null) valueWidget,
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.35,
                            color: palette.muted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (!stack && valueWidget != null) ...[
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 84),
                    child: valueWidget,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    // A shaped Material animates its corners, but not the fill behind the ink.
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: material
          ? Semantics(
              selected: selected,
              child: AnimatedContainer(
                duration: duration,
                curve: Curves.fastOutSlowIn,
                decoration: BoxDecoration(
                  color: selected
                      ? selectedBg
                      : selectedBg.withValues(alpha: 0),
                  borderRadius: radius,
                ),
                child: tile,
              ),
            )
          : tile,
    );
  }

  Widget _expressiveItem(BuildContext context, HomePalette palette) {
    Widget buildItem(String? summary) {
      final item = M3EListItem(
        key: key,
        headline: title ?? category.title,
        supportingText: subtitle,
        leading: _categoryIcon(
          context,
          palette,
          desktop: false,
          color: palette.accentText,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (summary != null)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * .21,
                ),
                child: _valueText(summary, palette),
              ),
            Icon(
              Icons.keyboard_arrow_right_rounded,
              size: 24,
              color: palette.muted,
            ),
          ],
        ),
      );
      if (summary == null || summary.isEmpty) return item;
      // An embedded M3EListItem drops its trailing widget from the spoken
      // label. Replace only the item's text semantics; the parent M3EList
      // surface still owns the single tap action and keyboard focus.
      return Semantics(
        excludeSemantics: true,
        label: item.spokenLabel,
        value: summary,
        child: item,
      );
    }

    if (!showValue || title != null) return buildItem(null);
    return category.valueBuilder?.call(buildItem) ?? buildItem(category.value);
  }

  Widget _buildPolishedRow(BuildContext context, HomePalette palette) {
    if (palette.style == AppThemeStyle.classic) {
      return _buildClassicRow(context, palette);
    }
    final material = isMaterialSettings(palette);
    final stack = material && _stackValues(context);
    final valueWidget = _buildValueWidget(palette);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        splashColor: palette.accentText.withValues(alpha: .08),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: subtitle == null ? 52 : 64),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 16,
              vertical: subtitle == null ? 14 : 12,
            ),
            child: Row(
              children: [
                _categoryIcon(
                  context,
                  palette,
                  desktop: false,
                  color: palette.eink
                      ? palette.ink
                      : palette.isExpressive
                      ? palette.accentText
                      : palette.muted,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title ?? category.title,
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 15,
                          height: 1.3,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (stack && valueWidget != null) valueWidget,
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.4,
                            color: palette.muted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (!stack && valueWidget != null) ...[
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 112),
                    child: valueWidget,
                  ),
                ],
                const SizedBox(width: 8),
                Icon(
                  material
                      ? Icons.keyboard_arrow_right_rounded
                      : LucideIcons.chevron_right,
                  size: material ? 24 : 18,
                  color: palette.eink
                      ? palette.ink
                      : palette.muted.withValues(alpha: 0.65),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 经典主题设置行：与经典二级页 `SettingsRow(iconTile: true)` 同款的
  /// 40dp soft 图标砖 + 强调色图标 + w600 标题 + 精简单行副标题 + 可选状态值。
  Widget _buildClassicRow(BuildContext context, HomePalette palette) {
    final valueWidget = _buildValueWidget(palette);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        splashColor: palette.accentText.withValues(alpha: .08),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: subtitle == null ? 54 : 60),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: palette.soft,
                    borderRadius: BorderRadius.circular(10),
                    border: palette.eink
                        ? Border.all(color: Colors.black, width: 0.6)
                        : null,
                  ),
                  child: Icon(
                    _resolvedIcon(),
                    size: 19,
                    color: palette.eink ? palette.ink : palette.accentText,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title ?? category.title,
                        style: TextStyle(
                          color: palette.ink,
                          fontSize: 15,
                          height: 1.3,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          maxLines: title == null ? 1 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.35,
                            color: palette.muted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (valueWidget != null) ...[
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 104),
                    child: valueWidget,
                  ),
                ],
                const SizedBox(width: 6),
                Icon(LucideIcons.chevron_right, size: 18, color: palette.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
