import 'package:material_ui/material_ui.dart';

import '../../services/reader_menu_settings.dart';
import '../../services/reader_preferences.dart';
import 'reader_menu_settings_sheet.dart';
import 'reader_theme.dart';
import 'settings/reader_config_link.dart';
import 'settings/reader_settings_widgets.dart';

export 'settings/reader_config_link.dart' show ReaderConfigLink;

Future<void> showReaderMoreConfigSheet({
  required BuildContext context,
  required ReaderThemePreset preset,
  required ReaderMenuSettings settings,
  required ValueChanged<ReaderMenuSettings> onChanged,
  required ValueChanged<ReaderBottomTool> onToolSelected,
  required VoidCallback onPageTurning,
  Widget? systemBarSettings,
  String? tapLayout,
}) => showReaderMenuSheet(
  context: context,
  preset: preset,
  title: '更多设置',
  builder: (context) => _ReaderMoreConfigEditor(
    preset: preset,
    settings: settings,
    onChanged: onChanged,
    onToolSelected: onToolSelected,
    onPageTurning: onPageTurning,
    systemBarSettings: systemBarSettings,
    tapLayout: tapLayout,
  ),
);

Future<void> showReaderPageTurningSettingsSheet({
  required BuildContext context,
  required ReaderThemePreset preset,
  required ReaderMenuSettings settings,
  required ValueChanged<ReaderMenuSettings> onChanged,
  required Widget pageSettings,
}) => showReaderMenuSheet(
  context: context,
  preset: preset,
  title: '翻页设置',
  builder: (context) => _ReaderMoreConfigEditor(
    preset: preset,
    settings: settings,
    onChanged: onChanged,
    onToolSelected: (_) {},
    onPageTurning: () {},
    pageSettings: pageSettings,
    pageTurningOnly: true,
  ),
);

class _ReaderMoreConfigEditor extends StatefulWidget {
  const _ReaderMoreConfigEditor({
    required this.preset,
    required this.settings,
    required this.onChanged,
    required this.onToolSelected,
    required this.onPageTurning,
    this.pageTurningOnly = false,
    this.pageSettings,
    this.systemBarSettings,
    this.tapLayout,
  });
  final ReaderThemePreset preset;
  final ReaderMenuSettings settings;
  final ValueChanged<ReaderMenuSettings> onChanged;
  final ValueChanged<ReaderBottomTool> onToolSelected;
  final VoidCallback onPageTurning;
  final bool pageTurningOnly;
  final Widget? pageSettings;
  final Widget? systemBarSettings;
  final String? tapLayout;

  @override
  State<_ReaderMoreConfigEditor> createState() =>
      _ReaderMoreConfigEditorState();
}

class _ReaderMoreConfigEditorState extends State<_ReaderMoreConfigEditor> {
  late ReaderMenuSettings _settings = widget.settings;

  void _commit(ReaderMenuSettings next) {
    setState(() => _settings = next);
    widget.onChanged(next);
  }

  void _update(String key, dynamic value) =>
      _commit(_settings.update({key: value}));

  void _open(ReaderBottomTool tool) {
    Navigator.pop(context);
    widget.onToolSelected(tool);
  }

  Widget _number(String label, String key, int max) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: TextFormField(
      initialValue: '${_settings.integer(key)}',
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: label,
        helperText: '0 使用系统默认，范围 0–$max 像素',
      ),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: (text) {
        final value = int.tryParse(text ?? '');
        return value == null || value < 0 || value > max
            ? '请输入 0–$max 的整数'
            : null;
      },
      onChanged: (text) {
        final value = int.tryParse(text);
        if (value != null && value >= 0 && value <= max) _update(key, value);
      },
    ),
  );

  Widget _keys(String label, String key) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    child: TextFormField(
      initialValue: _settings.strings(key).join(', '),
      keyboardType: TextInputType.text,
      decoration: InputDecoration(
        labelText: label,
        helperText: '键码以逗号分隔，留空使用默认按键',
      ),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: (text) =>
          text == null ||
              text.trim().isEmpty ||
              text
                  .split(RegExp(r'[,，\s]+'))
                  .where((value) => value.isNotEmpty)
                  .every((value) => int.tryParse(value) != null)
          ? null
          : '请输入用逗号分隔的数字键码',
      onChanged: (text) {
        final keys = text
            .split(RegExp(r'[,，\s]+'))
            .where((value) => value.isNotEmpty)
            .toSet()
            .toList();
        if (keys.every((value) => int.tryParse(value) != null)) {
          _update(key, keys);
        }
      },
    ),
  );

  static const _themes = {'follow': '跟随系统', 'day': '日间', 'night': '夜间'};

  Future<void> _displaySettings() => showReaderMenuSheet(
    context: context,
    preset: widget.preset,
    title: '屏幕与显示',
    builder: (_) => StatefulBuilder(
      builder: (context, refresh) {
        void commit(ReaderMenuSettings next) {
          _commit(next);
          refresh(() {});
        }

        Widget choice(String title, String key, Map<String, String> options) =>
            ReaderOptionRow(
              title: title,
              value: _settings.text(key),
              options: options,
              onChanged: (value) => commit(_settings.update({key: value})),
            );
        return Column(
          children: [
            choice('阅读主题', 'readThemeMode.v1', _themes),
            choice('屏幕方向', 'screenOrientation', const {
              '0': '跟随系统',
              '1': '竖屏',
              '2': '横屏',
              '3': '跟随传感器',
              '4': '反向竖屏',
              '5': '反向横屏',
            }),
            choice('屏幕常亮', 'keep_light', const {
              '0': '跟随系统',
              '60': '1 分钟',
              '300': '5 分钟',
              '600': '10 分钟',
              '-1': '始终常亮',
            }),
            ReaderOptionRow(
              title: '刘海与挖孔',
              value: _settings.avoidCutout ? 'avoid' : 'extend',
              options: const {'avoid': '避开', 'extend': '正文延伸到状态栏'},
              onChanged: (value) => commit(
                _settings.update({
                  'paddingDisplayCutouts': value == 'avoid',
                  'readBodyToLh': value == 'extend',
                }),
              ),
            ),
            const ReaderSettingsDivider(),
            choice('点击图片', 'clickImgWay', const {
              '0': '默认行为',
              '1': '预览图片',
              '2': '兼容旧版',
              '3': '关闭点击',
              '4': '双击生效',
            }),
          ],
        );
      },
    ),
  );

  Widget _pageSettings() => Column(
    children: [
      if (widget.pageSettings != null) widget.pageSettings!,
      const ReaderSettingsDivider(),
      ExpansionTile(
        title: const Text('按键与触摸', style: TextStyle(fontSize: 15)),
        shape: const Border(),
        children: [
          ReaderSettingsSwitchRow(
            label: '长按按键连续翻页',
            value: _settings.flag('keyPageOnLongPress'),
            onChanged: (value) => _update('keyPageOnLongPress', value),
          ),
          _keys('上一页键码', 'prevKeyCodes'),
          _keys('下一页键码', 'nextKeyCodes'),
          _number('滑动触发距离', 'pageTouchSlop', 9999),
          _number('点击触发距离', 'pageTouchClick', 399),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (widget.pageTurningOnly) return _pageSettings();
    final tools = _settings.hiddenShortcuts
        .where((tool) => tool != ReaderBottomTool.pageTurning)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.systemBarSettings != null) ...[
          widget.systemBarSettings!,
          const SizedBox(height: 12),
          const ReaderSettingsDivider(),
        ],
        ReaderConfigLink(
          icon: Icons.touch_app_outlined,
          title: '翻页与点击区域',
          value: widget.tapLayout,
          onTap: () {
            Navigator.pop(context);
            widget.onPageTurning();
          },
        ),
        ReaderConfigLink(
          icon: Icons.brightness_6_outlined,
          title: '屏幕与显示',
          value: _themes[_settings.text('readThemeMode.v1')],
          onTap: _displaySettings,
        ),
        ReaderConfigLink(
          icon: Icons.dashboard_customize_outlined,
          title: '底部工具栏',
          value:
              '${_settings.bottomTools.length} / ${ReaderMenuSettings.capacity}',
          onTap: () => showReaderMenuSettingsSheet(
            context: context,
            preset: widget.preset,
            settings: _settings,
            onChanged: _commit,
          ),
        ),
        if (tools.isNotEmpty) ...[
          const ReaderSettingsDivider(),
          const ReaderSettingsSectionHeader(title: '快捷工具'),
          _OptionGrid(
            count: tools.length,
            maxColumns: 5,
            minWidth: 54,
            builder: (index) {
              final tool = tools[index];
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _open(tool),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Column(
                    children: [
                      Icon(_toolIcon(tool), size: 22),
                      const SizedBox(height: 6),
                      Text(tool.label, style: const TextStyle(fontSize: 13)),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ],
    );
  }

  IconData _toolIcon(ReaderBottomTool tool) => switch (tool) {
    ReaderBottomTool.catalog => Icons.format_list_bulleted_rounded,
    ReaderBottomTool.readAloud => Icons.headphones_outlined,
    ReaderBottomTool.interfaceSettings => Icons.text_fields_rounded,
    ReaderBottomTool.more => Icons.settings_outlined,
    ReaderBottomTool.pageTurning => Icons.touch_app_outlined,
    ReaderBottomTool.content => Icons.article_outlined,
    ReaderBottomTool.floating => Icons.picture_in_picture_alt_rounded,
    ReaderBottomTool.characters => Icons.people_outline_rounded,
    ReaderBottomTool.scroll => Icons.swap_vert_rounded,
    ReaderBottomTool.ai => Icons.auto_awesome_outlined,
  };
}

class _OptionGrid extends StatelessWidget {
  const _OptionGrid({
    required this.count,
    required this.maxColumns,
    required this.minWidth,
    required this.builder,
  });

  final int count;
  final int maxColumns;
  final double minWidth;
  final Widget Function(int) builder;

  @override
  Widget build(BuildContext context) => Padding(
    padding: ReaderPanelStyle.rowPadding,
    child: LayoutBuilder(
      builder: (context, constraints) {
        const gap = 6.0;
        final scaled = MediaQuery.textScalerOf(context).scale(minWidth);
        final available = ((constraints.maxWidth + gap) / (scaled + gap))
            .floor()
            .clamp(1, maxColumns);
        final columns = count == 4 && available == 3 ? 2 : available;
        final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (var i = 0; i < count; i++)
              SizedBox(width: width, child: builder(i)),
          ],
        );
      },
    ),
  );
}

class ReaderSystemBarSettings extends StatelessWidget {
  const ReaderSystemBarSettings({
    super.key,
    required this.showStatus,
    required this.showNavigation,
    required this.onChanged,
  });

  final bool showStatus;
  final bool showNavigation;
  final void Function({bool? status, bool? navigation}) onChanged;

  @override
  Widget build(BuildContext context) {
    final preset = ReaderSettingsTheme.of(context);
    final palette = preset.paletteOf(context);
    const modes = [
      ('全部显示', true, true),
      ('仅状态栏', true, false),
      ('仅导航栏', false, true),
      ('沉浸阅读', false, false),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ReaderSettingsSectionHeader(title: '系统栏'),
        const SizedBox(height: 4),
        _OptionGrid(
          count: modes.length,
          maxColumns: modes.length,
          minWidth: 64,
          builder: (index) {
            final (label, status, navigation) = modes[index];
            final selected =
                showStatus == status && showNavigation == navigation;
            final ink = selected ? palette.accentColor : palette.mutedTextColor;
            return Semantics(
              selected: selected,
              button: true,
              inMutuallyExclusiveGroup: true,
              child: Material(
                color: selected && !preset.isEink
                    ? ink.withValues(alpha: .11)
                    : Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: selected ? BorderSide(color: ink) : BorderSide.none,
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () {
                    if (selected) return;
                    onChanged(status: status, navigation: navigation);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    child: Column(
                      children: [
                        _ScreenIcon(
                          status: status,
                          navigation: navigation,
                          color: ink,
                        ),
                        const SizedBox(height: 7),
                        Text(
                          label,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: selected ? ink : palette.textColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        if (!showNavigation)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              '收起菜单后隐藏系统导航栏，打开菜单可恢复',
              style: TextStyle(fontSize: 13, color: palette.mutedTextColor),
            ),
          ),
      ],
    );
  }
}

class _ScreenIcon extends StatelessWidget {
  const _ScreenIcon({
    required this.status,
    required this.navigation,
    required this.color,
  });
  final bool status;
  final bool navigation;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 25,
    height: 34,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(5),
      border: Border.all(color: color, width: 1.5),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        if (status)
          ColoredBox(color: color, child: const SizedBox(width: 25, height: 5)),
        Expanded(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final width in [13.0, 13.0, 9.0])
                  Container(
                    margin: const EdgeInsets.symmetric(vertical: 1.2),
                    width: width,
                    height: 1.3,
                    color: color.withValues(alpha: .6),
                  ),
              ],
            ),
          ),
        ),
        if (navigation)
          ColoredBox(color: color, child: const SizedBox(width: 25, height: 5)),
      ],
    ),
  );
}
