import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_miuix/miuix.dart'
    show
        MiuixArrowPreference,
        MiuixCard,
        MiuixCardColors,
        MiuixExitUntilCollapsedScrollBehavior,
        MiuixGlassIconButton,
        MiuixGlassTopAppBar,
        MiuixLayerBackdrop,
        MiuixLayerBackdropCapture,
        MiuixScaffold,
        MiuixScrollBehaviorListener,
        MiuixSmallTitle,
        MiuixTheme,
        MiuixThemeData;
import 'package:material_ui/material_ui.dart';

import '../../models/reading_stats.dart';
import '../../pages/about_page.dart';
import '../../pages/cached_library_page.dart';
import '../../pages/library_backup_page.dart';
import '../../pages/reading_statistics_page.dart';
import '../../pages/rss_subscriptions_page.dart';
import '../../pages/settings_page.dart';
import '../../services/renderer_capabilities.dart';
import '../home/home_design.dart';
import '../home/home_shelf.dart';
import '../theme_backdrop.dart';
import '../wenku/wenku_ui.dart';
import 'classic_mine_heatmap.dart';
import 'classic_mine_top_books.dart';

/// KernelSU Miuix 风格「我的」页：直接复用 `flutter_miuix` 的
/// `MiuixScaffold` + `MiuixGlassTopAppBar` + `MiuixCard` + `MiuixSmallTitle`
/// + `MiuixArrowPreference`，画布 12dp 边距与 12dp 卡片间距对齐 KernelSU。
class MiuixMinePage extends StatefulWidget {
  const MiuixMinePage({
    super.key,
    this.recent,
    required this.stats,
    required this.today,
    required this.rank,
    required this.onOpenEntry,
    required this.inDesktopFrame,
  });

  final Widget? recent;
  final ReadingStats stats;
  final DateTime today;
  final List<ReadingRankItem> rank;
  final ClassicMineOpenEntry onOpenEntry;
  final bool inDesktopFrame;

  @override
  State<MiuixMinePage> createState() => _MiuixMinePageState();
}

class _MiuixMinePageState extends State<MiuixMinePage> {
  final _scroll = ScrollController();
  final _behavior = MiuixExitUntilCollapsedScrollBehavior();
  MiuixLayerBackdrop? _backdrop;
  bool _scrolled = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  void _onScroll() {
    final next = _scroll.hasClients && _scroll.offset > 0.5;
    if (next != _scrolled) setState(() => _scrolled = next);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _backdrop?.dispose();
    super.dispose();
  }

  void _push(Widget page) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    final brightness = palette.dark && !palette.eink
        ? Brightness.dark
        : Brightness.light;
    final miuixData = MiuixThemeData.of(brightness);
    final colors = miuixData.colors;
    final allowBlur =
        !widget.inDesktopFrame &&
        !palette.eink &&
        !palette.oled &&
        !MediaQuery.highContrastOf(context) &&
        !usesSoftwareGpuRendering &&
        PerformanceScope.of(context).blur;
    if (allowBlur) {
      _backdrop ??= MiuixLayerBackdrop();
    }
    final canvasColor = palette.eink || palette.oled || palette.custom != null
        ? palette.canvas
        : colors.surface;
    final cardColors = palette.eink || palette.oled || palette.custom != null
        ? MiuixCardColors(color: palette.surface, contentColor: palette.ink)
        : null;
    final todayMinutes = widget.stats.minutesOn(widget.today);
    final weekMinutes = widget.stats.weekMinutes(widget.today);
    final streak = widget.stats.streakDays(widget.today);

    Widget buildBody(EdgeInsets innerPadding) {
      Widget list = ListView(
        key: const PageStorageKey('my-page-miuix'),
        controller: _scroll,
        padding: EdgeInsets.fromLTRB(
          12,
          innerPadding.top + 12,
          12,
          homeBottomClearance(context),
        ),
        children: [
          if (widget.inDesktopFrame)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 4, 12),
              child: Row(
                children: [
                  Text(
                    '我的',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w600,
                      color: palette.ink,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    key: const ValueKey('classic-mine-settings'),
                    tooltip: '应用设置',
                    icon: Icon(
                      LucideIcons.settings,
                      size: 20,
                      color: palette.ink,
                    ),
                    onPressed: () => _push(const SettingsPage()),
                  ),
                ],
              ),
            ),
          MiuixCard(
            colors: cardColors,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                  child: Row(
                    children: [
                      _MetricColumn(
                        label: '今日阅读',
                        value: formatReadingDuration(todayMinutes),
                        valueKey: const ValueKey('mine-today-minutes'),
                        accent: palette.eink ? palette.ink : colors.primary,
                      ),
                      _MetricColumn(
                        label: '本周阅读',
                        value: formatReadingDuration(weekMinutes),
                      ),
                      _MetricColumn(label: '连续阅读', value: '$streak天'),
                    ],
                  ),
                ),
                MiuixArrowPreference(
                  key: const ValueKey('mine-open-statistics'),
                  title: '阅读统计',
                  summary: widget.stats.isEmpty
                      ? '读书、听书、看剧的时长都会记在这里'
                      : '累计 ${formatReadingDuration(widget.stats.totalMinutes)}',
                  onClick: () => _push(const ReadingStatisticsPage()),
                ),
              ],
            ),
          ),
          if (widget.recent != null) ...[
            const SizedBox(height: 12),
            widget.recent!,
          ],
          const MiuixSmallTitle('常用工具'),
          MiuixCard(
            colors: cardColors,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MiuixArrowPreference(
                  title: '离线缓存',
                  startAction: Icon(
                    LucideIcons.hard_drive_download,
                    size: 20,
                    color: colors.onSurface,
                  ),
                  onClick: () => _push(const CachedLibraryPage()),
                ),
                MiuixArrowPreference(
                  title: '备份与导入',
                  startAction: Icon(
                    LucideIcons.archive_restore,
                    size: 20,
                    color: colors.onSurface,
                  ),
                  onClick: () => _push(const LibraryBackupPage()),
                ),
                MiuixArrowPreference(
                  title: 'RSS 订阅',
                  startAction: Icon(
                    LucideIcons.rss,
                    size: 20,
                    color: colors.onSurface,
                  ),
                  onClick: () => _push(const RssSubscriptionsPage()),
                ),
              ],
            ),
          ),
          const MiuixSmallTitle('阅读记录'),
          MiuixCard(
            colors: cardColors,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: ClassicMineHeatmap(
                stats: widget.stats,
                today: widget.today,
                inPanel: true,
              ),
            ),
          ),
          if (widget.rank.isNotEmpty) ...[
            const SizedBox(height: 12),
            MiuixCard(
              colors: cardColors,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ClassicMineTopBooks(
                  rank: widget.rank,
                  onOpen: widget.onOpenEntry,
                  previewCount: 3,
                ),
              ),
            ),
          ],
          const MiuixSmallTitle('应用'),
          MiuixCard(
            colors: cardColors,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MiuixArrowPreference(
                  title: '应用设置',
                  startAction: Icon(
                    LucideIcons.settings,
                    size: 20,
                    color: colors.onSurface,
                  ),
                  onClick: () => _push(const SettingsPage()),
                ),
                MiuixArrowPreference(
                  title: '关于',
                  startAction: Icon(
                    LucideIcons.info,
                    size: 20,
                    color: colors.onSurface,
                  ),
                  onClick: () => _push(const AboutPage()),
                ),
              ],
            ),
          ),
        ],
      );
      if (!widget.inDesktopFrame) {
        list = MiuixScrollBehaviorListener(behavior: _behavior, child: list);
      }
      list = ColoredBox(color: canvasColor, child: list);
      if (allowBlur) {
        list = MiuixLayerBackdropCapture(backdrop: _backdrop!, child: list);
      }
      return ThemeBackdrop(child: list);
    }

    return MiuixTheme(
      data: miuixData,
      child: MiuixScaffold(
        containerColor: canvasColor,
        popupHost: const SizedBox.shrink(),
        topBar: widget.inDesktopFrame
            ? null
            : MiuixGlassTopAppBar(
                title: '我的',
                backdrop: allowBlur ? _backdrop : null,
                progressiveBlur: allowBlur,
                scrollBehavior: _behavior,
                isContentScrolled: _scrolled,
                actions: [
                  MiuixGlassIconButton(
                    key: const ValueKey('classic-mine-settings'),
                    tooltip: '应用设置',
                    onPressed: () => _push(const SettingsPage()),
                    child: Icon(
                      LucideIcons.settings,
                      size: 22,
                      color: colors.onBackground,
                    ),
                  ),
                ],
              ),
        content: buildBody,
      ),
    );
  }
}

class _MetricColumn extends StatelessWidget {
  const _MetricColumn({
    required this.label,
    required this.value,
    this.valueKey,
    this.accent,
  });

  final String label;
  final String value;
  final Key? valueKey;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              key: valueKey,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: accent ?? colors.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: colors.onSurfaceVariantSummary,
            ),
          ),
        ],
      ),
    );
  }
}
