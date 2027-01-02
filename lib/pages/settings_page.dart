import 'background_playback_diagnostics_page.dart';
import '../services/background_playback_diagnostics.dart';
import '../services/tablet_preferences.dart';

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/shell_layout.dart';
import '../services/app_build_info.dart';
import '../services/app_theme.dart';
import '../services/renderer_capabilities.dart';
import '../services/app_theme_style.dart';
import '../services/app_style_tokens.dart';
import '../services/audio_preferences.dart';
import '../services/audio_tone_catalog.dart';
import '../services/backend_service.dart';
import '../services/failover_backend_transport.dart';
import '../services/vps_fallback_preferences.dart';
import '../widgets/audio/default_voice_sheet.dart';
import '../services/platform_capabilities.dart';
import '../services/drama_feature_preferences.dart';
import '../services/novel_home_preferences.dart';
import '../services/startup_preferences.dart';
import '../services/desktop_platform.dart';
import '../services/desktop_volume_boost.dart';
import '../services/linux_platform.dart' show isLinuxDesktop;
import '../services/player_layout_preferences.dart';
import '../services/player_preferences.dart';
import '../services/quality_memory.dart';
import '../services/book_open_preferences.dart';
import '../services/classic_shelf_header_preferences.dart';
import '../services/shelf_view_store.dart';
import '../widgets/shelf/shelf_folder_preview.dart';
import '../services/boss_key_preferences.dart';
import '../services/playback_hotkey_preferences.dart';
import '../services/drama_mute_preferences.dart';
import '../services/drama_cache_preferences.dart';
import '../services/haptic_preferences.dart';
import '../services/library_store.dart';
import '../services/screen_capture_protection.dart';
import '../services/sync/multi_device_sync_service.dart';
import '../widgets/desktop_settings_body.dart';
import '../widgets/theme_backdrop.dart';
import '../widgets/desktop_shell_scope.dart';
import '../widgets/liquid_theme_reveal.dart';
import '../widgets/home/home_design.dart';
import '../widgets/settings/settings_archive_rows.dart';
import '../widgets/settings/settings_widgets.dart';
import '../widgets/settings/settings_home_list.dart';
import '../widgets/settings/settings_presentation.dart';
import '../widgets/settings/video_gain_dialog.dart';
import '../widgets/wenku/wenku_ui.dart';
import 'about_page.dart';
import 'app_lock_settings_page.dart';
import 'core_library_page.dart';
import 'legado_source_manager_page.dart';
import 'plugin_manager_page.dart';
import 'api_service_page.dart';
import 'log_viewer_page.dart';
import 'lan_web_transfer_page.dart';
import 'proxy_settings_page.dart';
import 'boss_key_settings_page.dart';
import 'playback_hotkey_settings_page.dart';
import 'cached_library_page.dart';
import 'screen_capture_settings_page.dart';
import 'library_backup_page.dart';
import 'multi_device_sync_page.dart';
import 'settings_category_page.dart';
import 'system_tts_settings_page.dart';
import 'legado_http_tts_page.dart';
import 'text_replacement_page.dart';
import 'txt_toc_rules_page.dart';
import '../l10n/app_localizations.dart';
import '../services/app_locale_service.dart';
import 'language_settings_page.dart';
import 'theme_page.dart';
import 'appearance_page.dart';
import 'shell_layout_page.dart';
import 'book_cover_settings_page.dart';
import 'reader_preferences_page.dart';
import 'ai_reading/settings/ai_settings_page.dart';

/// Application settings share one category inventory across both layouts.
/// One-switch gate for the "内容源与扩展" entries (内容源插件 / Legado 书源 / 核心库).
///
/// Flip to `true` to restore all three entries and remove the experimental
/// banner without touching any underlying feature code or stored user data.
const bool kExtensionsEntriesEnabled = true;

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _search = TextEditingController();

  final _indexScroll = ScrollController();

  void _searchChanged(String _) {
    // The sticky search field and its results share a viewport. Keep the
    // existing field focused, but never carry a previous list's offset over.
    if (_indexScroll.hasClients) {
      final position = _indexScroll.position;
      if (position.pixels > position.minScrollExtent) {
        _indexScroll.jumpTo(position.minScrollExtent);
      }
    }
    setState(() {});
  }

  void _clearSearch() {
    _search.clear();
    FocusManager.instance.primaryFocus?.unfocus();
    _searchChanged('');
  }

  @override
  void initState() {
    super.initState();
    DramaFeaturePreferences.visibility.addListener(_onDramaChanged);
    unawaited(DramaMutePreferences.instance.load());
    unawaited(AudioToneCatalog.instance.load());
    unawaited(ClassicShelfHeaderPreferences.instance.load());
    if (isWindowsDesktop) DesktopShellState.enterSettings();
  }

  void _onDramaChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    DramaFeaturePreferences.visibility.removeListener(_onDramaChanged);
    if (isWindowsDesktop) DesktopShellState.exitSettings();
    _indexScroll.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 开关读的是 ValueNotifier：先把持久化的值读出来，读到后自动重绘。
    unawaited(BookOpenPreferences.instance.load());
    if (!isMediaDesktop) return _settingsSurface();
    unawaited(BossKeyPreferences.instance.load());
    unawaited(PlaybackHotkeyPreferences.instance.load());
    return ListenableBuilder(
      listenable: Listenable.merge([
        BossKeyPreferences.instance.enabled,
        BossKeyPreferences.instance.shortcut,
        PlaybackHotkeyPreferences.instance.enabled,
        PlaybackHotkeyPreferences.instance.shortcut,
      ]),
      builder: (context, _) => _settingsSurface(),
    );
  }

  Widget _settingsSurface() =>
      SettingsSurfaceTheme(child: Builder(builder: _buildContent));

  static String get _shortVersion {
    final raw = AppBuildInfo.version.split(' ').first.trim();
    return raw.isEmpty ? '' : 'v$raw';
  }

  static String _shortThemeLabel(AppThemeStyleStore store) {
    if (store.selectedPackage case final pkg?) return pkg.name;
    return switch (store.value) {
      AppThemeStyle.classic => '经典',
      AppThemeStyle.archive => '档案',
      AppThemeStyle.minimal => '极简',
      AppThemeStyle.study => '书斋',
      AppThemeStyle.expressive => '灵动',
      AppThemeStyle.miuix => 'Miuix',
    };
  }

  Widget _buildContent(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final material = isMaterialSettings(HomePalette.of(context));
    final categories = <SettingsCategory>[
      SettingsCategory(
        id: 'appearance',
        icon: SettingsCategoryIcons.appearance,
        title: l10n.settingsAppearanceTitle,
        subtitle: material ? '主题、语言与显示' : '主题、语言与界面显示',
        group: SettingsCategoryGroup.experience,
        keywords: const ['外观设置', '深色模式', '浅色模式', '墨水屏', 'OLED', '平板', '书架顶部'],
        valueBuilder: (build) => ListenableBuilder(
          listenable: Listenable.merge([
            themeModeNotifier,
            einkModeNotifier,
            AppThemeStyleStore.instance,
          ]),
          builder: (_, _) => build(
            '${_appearance.label} · ${_shortThemeLabel(AppThemeStyleStore.instance)}',
          ),
        ),
        // 用 builder 而不是固定 items：切到深色 / 切回浅色后，分类页重建
        // 时会重新判定，OLED 行不必退出重进就能出现或消失。
        sectionsBuilder: (context) => [
          SettingsCategorySection(
            title: '主题与语言',
            items: [
              SettingsItem(
                id: SettingsItemId.appearance,
                icon: CupertinoIcons.paintbrush_fill,
                title: '外观定制',
                subtitle: '主题管理、配色、背景与字体',
                keywords: const [
                  '自定义颜色',
                  '动态取色',
                  '系统动态取色',
                  '主题色',
                  '组件材质',
                  '液态玻璃',
                  '切换图标',
                  '字体大小',
                  '界面字体',
                ],
                onTap: (context, _) => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AppearancePage()),
                ),
              ),
              _themeModeItem(),
              SettingsItem(
                id: SettingsItemId.themeStyle,
                icon: CupertinoIcons.paintbrush,
                title: '主题风格',
                subtitle: '内置主题、自定义配色与主题库',
                keywords: const [
                  '经典',
                  '档案',
                  '极简',
                  '书斋',
                  '灵动',
                  'Material 3 Expressive',
                  'M3E',
                  '配色',
                  '外观',
                ],
                trailingBuilder: (_) => ListenableBuilder(
                  listenable: AppThemeStyleStore.instance,
                  builder: (context, _) => ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: (MediaQuery.sizeOf(context).width * .48).clamp(
                        0.0,
                        220.0,
                      ),
                    ),
                    child: Text(
                      AppThemeStyleStore.instance.selectedLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                onTap: (context, _) => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ThemePage()),
                ),
              ),
              SettingsItem(
                id: SettingsItemId.language,
                icon: CupertinoIcons.globe,
                title: l10n.settingsLanguageTitle,
                subtitle: l10n.settingsLanguageSubtitle,
                keywords: const ['简体', '繁体', '英文', 'English', 'locale'],
                trailingBuilder: (_) =>
                    ValueListenableBuilder<AppLocalePreference>(
                      valueListenable: AppLocaleService.instance.preference,
                      builder: (ctx, pref, _) {
                        final loc = AppLocalizations.of(ctx);
                        final label = switch (pref) {
                          AppLocalePreference.zhCN =>
                            loc.languageSimplifiedChinese,
                          AppLocalePreference.zhTW =>
                            loc.languageTraditionalChinese,
                          AppLocalePreference.enUS => loc.languageEnglish,
                          AppLocalePreference.system =>
                            loc.languageFollowSystem,
                        };
                        return Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        );
                      },
                    ),
                onTap: (context, _) => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const LanguageSettingsPage(),
                  ),
                ),
              ),
            ],
          ),
          SettingsCategorySection(
            title: '显示与布局',
            items: [
              SettingsItem(
                id: SettingsItemId.layout,
                icon: CupertinoIcons.square_grid_2x2,
                title: '界面布局',
                subtitle: '导航顺序、底栏、书架顶栏与首页排行榜',
                keywords: const [
                  '导航排序',
                  '悬浮底栏',
                  '隐藏首页',
                  '搜索位置',
                  '继续阅读',
                  '首页排行榜样式',
                  '普通封面',
                  '立体书架',
                  '平面轮播',
                ],
                onTap: (context, _) => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ShellLayoutPage()),
                ),
              ),
              SettingsItem(
                id: SettingsItemId.cover,
                icon: CupertinoIcons.photo,
                title: '封面设置',
                subtitle: '日夜模板、封面图集与加载规则',
                keywords: const ['默认封面', '文字封面', '封面形状', '仅 Wi-Fi'],
                onTap: (context, _) => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const BookCoverSettingsPage(),
                  ),
                ),
              ),
              _effectsItem(),
              _themeTransitionItem(),
              if (!AppStyleTokens.of(context).isArchive)
                _shelfHeaderStyleItem(),
              SettingsItem(
                id: SettingsItemId.folderStyle,
                icon: Icons.folder_outlined,
                title: '书架文件夹样式',
                subtitle: '在书架分类中开启文件夹后，应用于宫格和双列',
                keywords: const ['四宫格', '极简', '书籍堆叠', '分组'],
                onTap: (context, _) => showShelfFolderStyles(context),
              ),
              _shelfUnreadCountItem(
                isMaterialSettings(HomePalette.of(context)),
              ),
              if (!isMediaDesktop) _tabletModeItem(),
              if (isDarkAppearance(
                systemBrightness: MediaQuery.platformBrightnessOf(context),
              ))
                _oledModeItem(),
              if (isAndroidPlatform)
                SettingsItem(
                  id: SettingsItemId.rendererCompatibility,
                  icon: Icons.display_settings_outlined,
                  title: '兼容渲染模式',
                  subtitle: '遇到花屏或闪烁时可开启',
                  keywords: const ['竖纹', '黑线', '图形', 'GPU', 'Impeller'],
                  rowBuilder: (_) => const _RendererCompatibilityRow(),
                ),
            ],
          ),
        ],
      ),
      SettingsCategory(
        id: 'reading',
        icon: SettingsCategoryIcons.reading,
        title: l10n.settingsReadingTitle,
        subtitle: '阅读器、正文替换与 AI 优化',
        group: SettingsCategoryGroup.experience,
        keywords: const ['字体', '翻页', '排版', 'TXT', '目录', 'AI', '校对'],
        sections: [
          SettingsCategorySection(
            title: '阅读基础',
            items: [
              SettingsItem(
                id: SettingsItemId.reader,
                icon: LucideIcons.book_open_check,
                title: '小说阅读器',
                subtitle: '阅读背景、翻页、字体与版面',
                keywords: const ['字体', '背景', '翻页', '行距', '排版'],
                onTap: (context, _) => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const ReaderPreferencesPage(),
                  ),
                ),
              ),
              _novelHomeItem(),
              _shelfDirectReaderItem(material),
              _discoverDirectReaderItem(material),
            ],
          ),
          SettingsCategorySection(
            title: '文本与规则',
            items: [
              SettingsItem(
                id: SettingsItemId.textReplacement,
                icon: CupertinoIcons.textformat,
                title: '正文替换',
                subtitle: '自定义普通文本或正则替换规则',
                keywords: const ['净化', '正则', '替换'],
                onTap: (context, _) => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const TextReplacementPage(),
                  ),
                ),
              ),
              SettingsItem(
                id: SettingsItemId.txtRules,
                icon: LucideIcons.list_tree,
                title: '本地 TXT 目录规则',
                subtitle: material
                    ? '分章规则与 Legado 导入导出'
                    : '分章正则表达式、自定义规则与 Legado 导入导出',
                keywords: const ['TXT', '分章', '目录', '正则', '正则表达式', '自定义规则'],
                onTap: (context, _) => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const TxtTocRulesPage()),
                ),
              ),
            ],
          ),
          SettingsCategorySection(
            title: '智能辅助',
            items: [
              SettingsItem(
                id: SettingsItemId.aiReading,
                icon: LucideIcons.sparkles,
                title: 'AI 阅读优化',
                subtitle: '校对、反馈保护、预校对与预算',
                keywords: const ['AI', '校对', '大模型', 'LLM', '预算'],
                onTap: (context, _) => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AiSettingsPage()),
                ),
              ),
            ],
          ),
        ],
      ),
      SettingsCategory(
        id: 'media',
        icon: SettingsCategoryIcons.listening,
        title: l10n.settingsListeningTitle,
        subtitle: !isLinuxDesktop ? '音色倍速、朗读与短剧播放' : '音色倍速、后台播放与朗读',
        group: SettingsCategoryGroup.experience,
        keywords: const ['听书设置', '短剧设置', '音色', '倍速', 'TTS', '朗读', '短剧', '解码器'],
        sectionsBuilder: (context) {
          final dramaVisible =
              !isLinuxDesktop && DramaFeaturePreferences.visible;
          return [
            SettingsCategorySection(
              title: '听书与朗读',
              items: [
                _defaultVoiceItem(),
                _defaultRateItem(),
                _backgroundAudioItem(),
                if (!isMediaDesktop) _audioRateEngineItem(),
                if (supportsSystemTts)
                  SettingsItem(
                    id: SettingsItemId.systemSpeech,
                    icon: CupertinoIcons.mic,
                    title: '系统朗读',
                    subtitle: '选择 TTS 引擎与语速，支持本地书',
                    keywords: const ['TTS', '语音合成', '朗读引擎'],
                    onTap: (context, _) => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const SystemTtsSettingsPage(),
                      ),
                    ),
                  ),
                SettingsItem(
                  id: SettingsItemId.legadoSpeech,
                  icon: CupertinoIcons.globe,
                  title: 'Legado HTTP 朗读',
                  subtitle: '导入与配置 Legado JSON 在线朗读规则',
                  keywords: const ['HTTP', 'TTS', '在线朗读', 'Legado'],
                  onTap: (context, _) => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const LegadoHttpTtsPage(),
                    ),
                  ),
                ),
              ],
            ),
            if (!isLinuxDesktop)
              SettingsCategorySection(
                title: '短剧播放',
                items: [
                  _dramaFeatureItem(),
                  if (dramaVisible) ...[
                    if (!isMediaDesktop) _playerLayoutItem(),
                    _dramaPlaybackQualityItem(),
                    _muteWhenColdStartItem(),
                    if (isMediaDesktop) _videoGainItem(),
                    if (isAndroidPlatform) ...[
                      _dramaPreloadItem(),
                      _dramaPreloadItem(wifiOnly: true),
                    ],
                    if (!isMediaDesktop) _videoDecoderItem(),
                  ],
                ],
              ),
          ];
        },
      ),
      SettingsCategory(
        id: 'general',
        icon: CupertinoIcons.slider_horizontal_3,
        title: l10n.settingsFeaturesTitle,
        subtitle: isMediaDesktop ? '启动页、应用锁与快捷键' : '启动页、应用锁与隐私保护',
        group: SettingsCategoryGroup.experience,
        keywords: const [
          '功能设置',
          '启动页',
          '应用锁',
          '密码',
          '截图保护',
          '老板键',
          '快捷键',
          '振动',
        ],
        sectionsBuilder: (context) => [
          SettingsCategorySection(
            title: '启动与交互',
            items: [
              _startupDefaultPageItem(),
              _autoOpenLastReadItem(),
              if (HapticPreferences.supported) _hapticsItem(),
            ],
          ),
          SettingsCategorySection(
            title: '隐私与安全',
            items: [
              SettingsItem(
                id: SettingsItemId.appLock,
                icon: CupertinoIcons.lock,
                title: '应用锁',
                subtitle: '返回应用前验证数字密码',
                keywords: const ['密码', '锁屏', '隐私', '安全'],
                onTap: (context, _) => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const AppLockSettingsPage(),
                  ),
                ),
              ),
              if (ScreenCaptureProtection.supported)
                SettingsItem(
                  id: SettingsItemId.screenProtection,
                  icon: CupertinoIcons.eye_slash,
                  title: '截图与录屏保护',
                  subtitle: 'Android 系统级阻止截图与录屏捕获',
                  keywords: const ['防截屏', 'FLAG_SECURE', '录屏', '隐私'],
                  onTap: (context, _) => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const ScreenCaptureSettingsPage(),
                    ),
                  ),
                ),
            ],
          ),
          if (isMediaDesktop)
            SettingsCategorySection(
              title: '桌面快捷键',
              items: [
                SettingsItem(
                  id: SettingsItemId.bossKey,
                  icon: SettingsCategoryIcons.bossKey,
                  title: '老板键',
                  subtitle: '全局快捷键隐藏窗口与播放行为',
                  keywords: const ['隐藏窗口', '快捷键', '热键'],
                  trailingBuilder: (_) => ListenableBuilder(
                    listenable: Listenable.merge([
                      BossKeyPreferences.instance.enabled,
                      BossKeyPreferences.instance.shortcut,
                    ]),
                    builder: (context, _) => Text(
                      BossKeyPreferences.instance.enabled.value
                          ? BossKeyPreferences.instance.shortcut.value
                                .formatLabel()
                          : '已关闭',
                    ),
                  ),
                  onTap: (context, _) => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const BossKeySettingsPage(),
                    ),
                  ),
                ),
                SettingsItem(
                  id: SettingsItemId.playbackShortcut,
                  icon: CupertinoIcons.playpause,
                  title: '全局播放快捷键',
                  subtitle: '在其他应用中切换听书或视频的播放与暂停',
                  keywords: const ['播放暂停', '热键', '全局快捷键'],
                  trailingBuilder: (_) => ListenableBuilder(
                    listenable: Listenable.merge([
                      PlaybackHotkeyPreferences.instance.enabled,
                      PlaybackHotkeyPreferences.instance.shortcut,
                    ]),
                    builder: (context, _) => Text(
                      PlaybackHotkeyPreferences.instance.enabled.value
                          ? PlaybackHotkeyPreferences.instance.shortcut.value
                                .formatLabel()
                          : '已关闭',
                    ),
                  ),
                  onTap: (context, _) => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const PlaybackHotkeySettingsPage(),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
      SettingsCategory(
        id: 'data',
        icon: SettingsCategoryIcons.data,
        title: l10n.settingsDataSyncTitle,
        subtitle: '多端同步、备份导入与缓存',
        group: SettingsCategoryGroup.dataAndExtensions,
        keywords: const ['数据管理', '同步设置', 'WebDAV', '网盘', '备份', '缓存', '历史'],
        valueBuilder: (build) => ListenableBuilder(
          listenable: MultiDeviceSyncService.instance,
          builder: (_, _) => build(
            MultiDeviceSyncService.instance.enabled
                ? '自动同步'
                : material
                ? '同步已关闭'
                : '未开启',
          ),
        ),
        sectionsBuilder: (context) => [
          SettingsCategorySection(
            title: '云端与备份',
            items: [
              SettingsItem(
                id: SettingsItemId.sync,
                icon: Icons.sync,
                title: '多端同步',
                subtitle: '同步收藏、进度、分组、书签划线与便携设置',
                keywords: const ['同步设置', 'WebDAV', '阿里云盘', '夸克', '云同步'],
                trailingBuilder: (_) => ListenableBuilder(
                  listenable: MultiDeviceSyncService.instance,
                  builder: (_, _) => Text(
                    MultiDeviceSyncService.instance.enabled ? '已开启' : '未开启',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                onTap: (context, _) => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const MultiDeviceSyncPage(),
                  ),
                ),
              ),
              SettingsItem(
                id: SettingsItemId.backup,
                icon: CupertinoIcons.folder,
                title: '备份与导入',
                subtitle: '本机备份、恢复与番茄书架导入',
                keywords: const ['导出', '恢复', '番茄书架', '快照'],
                onTap: (context, _) => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const LibraryBackupPage()),
                ),
              ),
            ],
          ),
          SettingsCategorySection(
            title: '本地存储',
            items: [
              SettingsItem(
                id: SettingsItemId.cache,
                icon: CupertinoIcons.tray_arrow_down,
                title: '离线缓存',
                subtitle: '查看下载进度、重试失败任务并清理离线缓存占用',
                keywords: const ['下载', '下载管理', '存储', '清理缓存'],
                onTap: (context, _) => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const CachedLibraryPage()),
                ),
              ),
              _clearHistItem(),
            ],
          ),
        ],
      ),
      SettingsCategory(
        id: 'extensions',
        icon: CupertinoIcons.cube_box,
        title: l10n.settingsExtensionsTitle,
        subtitle: '内容源插件、Legado 书源与核心库',
        group: SettingsCategoryGroup.dataAndExtensions,
        keywords: const [
          '书源与扩展',
          '内容源插件',
          'Legado 书源',
          '核心库',
          'ZIP',
          'JSON',
          '扩展',
        ],
        bannerBuilder: kExtensionsEntriesEnabled
            ? null
            : _buildExtensionsExperimentalBanner,
        sections: [
          SettingsCategorySection(
            title: '内容源管理',
            items: [
              SettingsItem(
                id: SettingsItemId.sources,
                icon: CupertinoIcons.cube_box,
                title: '内容源插件',
                subtitle: '导入 ZIP 插件，扩展小说、听书、漫画与视频来源',
                keywords: const ['书源插件', '插件书源', 'ZIP', '插件', 'WASM', '扩展'],
                enabled: kExtensionsEntriesEnabled,
                onTap: (context, _) => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const PluginManagerPage()),
                ),
              ),
              SettingsItem(
                id: SettingsItemId.legadoSources,
                icon: CupertinoIcons.doc_text_search,
                title: 'Legado 书源',
                subtitle: '导入社区 JSON 书源，分组与批量校验',
                keywords: const ['JSON', '社区书源', '导入书源', '校验'],
                enabled: kExtensionsEntriesEnabled,
                onTap: (context, _) => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const LegadoSourceManagerPage(),
                  ),
                ),
              ),
            ],
          ),
          SettingsCategorySection(
            title: '底层核心',
            items: [
              SettingsItem(
                id: SettingsItemId.core,
                icon: CupertinoIcons.square_stack_3d_up,
                title: '核心库',
                subtitle: isIOSPlatform ? '查看内置核心，iOS 不支持导入' : '查看、导入或恢复本机核心库',
                keywords: const ['核心', '动态库', 'Rust', 'so', 'dll'],
                enabled: kExtensionsEntriesEnabled,
                onTap: (context, _) => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const CoreLibraryPage()),
                ),
              ),
            ],
          ),
        ],
      ),
      SettingsCategory(
        id: 'network',
        icon: SettingsCategoryIcons.service,
        title: l10n.settingsNetworkTitle,
        subtitle: (isWindowsDesktop || isLinuxDesktop)
            ? '线路与接口、代理设置、局域网传书'
            : '线路与接口、局域网传书',
        group: SettingsCategoryGroup.dataAndExtensions,
        keywords: [
          '网络设置',
          '代理',
          'VPS',
          '兜底',
          '后端',
          '线路',
          '切换',
          '域名',
          '局域网传书',
          'Wi-Fi',
          '接口服务',
          if (!isWindowsDesktop) '日志',
        ],
        sections: [
          SettingsCategorySection(
            title: '连接与服务',
            items: [
              SettingsItem(
                id: SettingsItemId.backend,
                icon: CupertinoIcons.arrow_branch,
                title: '线路与接口',
                subtitle: isWindowsDesktop
                    ? '本地核心、远程线路与接口共享'
                    : '本地核心、远程线路、接口共享与运行日志',
                keywords: const [
                  '后端线路',
                  'VPS',
                  '兜底',
                  '切换',
                  '域名',
                  'HMAC',
                  '接口服务',
                  '本地接口',
                  'API',
                  '端口',
                  '局域网共享',
                  '调试',
                ],
                trailingBuilder: (_) => const _BackendRouteTrailing(),
                onTap: (context, _) =>
                    Navigator.push(context, ApiServicePage.route()),
              ),
              if (isWindowsDesktop || isLinuxDesktop)
                SettingsItem(
                  id: SettingsItemId.proxy,
                  icon: CupertinoIcons.arrow_right_arrow_left,
                  title: '代理设置',
                  subtitle: '核心网络代理、代理地址与连接配置',
                  keywords: const ['HTTP', 'SOCKS', 'proxy', '代理'],
                  onTap: (context, _) => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const ProxySettingsPage(),
                    ),
                  ),
                ),
              SettingsItem(
                id: SettingsItemId.transfer,
                icon: CupertinoIcons.wifi,
                title: '局域网传书',
                subtitle: '临时 Web 书架与 TXT / EPUB 导入',
                keywords: const ['Wi-Fi', 'Web', '传书', 'TXT', 'EPUB'],
                onTap: (context, _) => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const LanWebTransferPage()),
                ),
              ),
            ],
          ),
        ],
      ),
      if (isWindowsDesktop)
        SettingsCategory(
          id: 'logs',
          icon: CupertinoIcons.doc_text,
          title: '运行日志',
          subtitle: '播放诊断、查看与导出日志',
          group: SettingsCategoryGroup.system,
          keywords: const ['崩溃', '闪退', '短剧', '漫剧', '反馈', 'log', 'mpv'],
          pageBuilder: (_) => const LogViewerPage(),
        ),
      SettingsCategory(
        id: 'about',
        icon: SettingsCategoryIcons.about,
        title: l10n.settingsAboutTitle,
        subtitle: '版本、更新与开源许可',
        group: SettingsCategoryGroup.system,
        value: _shortVersion,
        keywords: const ['版本号', '检查更新', '开源许可', '反馈', '源码', '赞赏'],
        pageBuilder: (_) => const AboutPage(),
      ),
    ];

    final Widget body;
    if (isWindowsDesktop) {
      body = Scaffold(
        backgroundColor: HomePalette.of(context).canvas,
        body: ThemeBackdrop(
          child: DesktopSettingsBody(
            categories: categories,
            search: _search,
            onSearchChanged: _searchChanged,
          ),
        ),
      );
    } else {
      const title = '应用设置';
      final header = settingsLargeAppBar(context, title);
      final index = SettingsHomeList(
        header: header,
        scrollController: _indexScroll,
        categories: categories,
        search: _search,
        onSearchChanged: _searchChanged,
        onOpen: (category, itemTitle) =>
            _openCategory(context, category, itemTitle),
      );
      body = SettingsPresentation(
        child: SettingsScaffold(
          title: title,
          showBack: Navigator.of(context).canPop(),
          bodyHasAppBar: header != null,
          body: index,
        ),
      );
    }
    return PopScope(
      canPop: _search.text.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _search.text.isNotEmpty) _clearSearch();
      },
      child: body,
    );
  }

  Future<void> _openCategory(
    BuildContext context,
    SettingsCategory category,
    String? itemTitle,
  ) async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (isMaterialSettings(HomePalette.of(context))) {
      AppHaptics.play(context, HapticCue.action);
    }
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder:
            category.pageBuilder ??
            (_) => SettingsCategoryPage(
              title: category.title,
              code: settingsCategoryCode(category.stableId),
              items: category.items,
              sections: category.sections,
              itemsBuilder: category.itemsBuilder,
              sectionsBuilder: category.sectionsBuilder,
              bannerBuilder: category.bannerBuilder,
              highlightedTitle: itemTitle,
            ),
      ),
    );
    if (mounted && _search.text.isNotEmpty) _clearSearch();
  }

  Widget _buildExtensionsExperimentalBanner(BuildContext context) {
    final palette = HomePalette.of(context);
    final accent = palette.accentText;
    return Container(
      key: const ValueKey('extensions-experimental-banner'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: palette.dark ? 0.14 : 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: accent.withValues(alpha: palette.dark ? 0.36 : 0.24),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              CupertinoIcons.info_circle_fill,
              size: 18,
              color: palette.accentText,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '实验功能',
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: palette.ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '内容源插件、Legado 书源与核心库仍在稳定中，暂未开放。已导入数据已保留，后续开放后可继续使用。',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    color: palette.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── 外观 ──────────────────────────────────────────────────────────────

  /// 主题模式（参考 legado 的 themeMode）：跟随系统 / 浅色 / 深色 / 墨水屏
  /// 四选一，墨水屏既然也是一种外观就并进这个入口，不再单列一个开关。
  SettingsItem _themeModeItem() => SettingsItem(
    id: SettingsItemId.themeMode,
    icon: CupertinoIcons.moon_stars,
    title: '主题模式',
    keywords: const ['深色', '浅色', '暗黑', '跟随系统', '墨水屏', 'eink'],
    rowBuilder: (context) => ListenableBuilder(
      listenable: Listenable.merge([themeModeNotifier, einkModeNotifier]),
      builder: (context, _) => GlassSettingMenu<_AppearanceChoice>(
        icon: CupertinoIcons.moon_stars,
        label: '主题模式',
        value: _appearance,
        options: {
          for (final choice in _AppearanceChoice.values) choice: choice.label,
        },
        reduceMotion: MediaQuery.disableAnimationsOf(context),
        onChanged: (choice) => _setAppearance(context, choice),
      ),
    ),
  );

  /// 当前外观：墨水屏优先级最高（深色反白在墨水屏上残影最重），
  /// 没有开墨水屏时再按深色模式取值。
  _AppearanceChoice get _appearance {
    if (einkModeNotifier.value) return _AppearanceChoice.eink;
    switch (themeModeNotifier.value) {
      case ThemeMode.light:
        return _AppearanceChoice.light;
      case ThemeMode.dark:
        return _AppearanceChoice.dark;
      case ThemeMode.system:
        return _AppearanceChoice.system;
    }
  }

  /// 主题模式落盘：浅色 / 深色 / 跟随系统写 theme_mode，墨水屏另存
  /// eink_mode。选墨水屏时保留原先的浅色 / 深色值，退出墨水屏能回到它。
  Future<void> _setAppearance(
    BuildContext context,
    _AppearanceChoice choice,
  ) async {
    LiquidThemeReveal.setOrigin(context);
    final eink = choice == _AppearanceChoice.eink;
    final mode = switch (choice) {
      _AppearanceChoice.system => ThemeMode.system,
      _AppearanceChoice.light => ThemeMode.light,
      _AppearanceChoice.dark => ThemeMode.dark,
      _AppearanceChoice.eink => themeModeNotifier.value,
    };
    try {
      await setAppAppearance(mode: mode, eink: eink);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('外观已更新，但未能保存')));
      }
    }
  }

  SettingsItem _shelfUnreadCountItem(bool material) {
    const original = '书架显示未读章数';
    final title = material ? '显示未读章数' : original;
    final description = material
        ? '书架宫格和双列显示，读完即隐藏'
        : '宫格和双列封面只显示当前章节之后的未读数，追平后隐藏';
    return SettingsItem(
      id: SettingsItemId.unreadCount,
      icon: LucideIcons.book_open_check,
      title: title,
      subtitle: description,
      keywords: const [original, '角标', '封面', '剩余章节', '阅读进度'],
      rowBuilder: (context) => ListenableBuilder(
        listenable: ShelfViewStore.instance,
        builder: (context, _) => SettingsToggleRow(
          icon: LucideIcons.book_open_check,
          title: title,
          description: description,
          value: ShelfViewStore.instance.state.showUnreadCount,
          onChanged: (value) async {
            try {
              await ShelfViewStore.instance.setShowUnreadCount(value);
            } catch (_) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('未读章数显示已更新，但未能保存')),
                );
              }
            }
          },
        ),
      ),
    );
  }

  SettingsItem _shelfHeaderStyleItem() => SettingsItem(
    id: SettingsItemId.shelfHeader,
    icon: LucideIcons.panels_top_left,
    title: '书架顶部样式',
    keywords: const ['书架', '极简', '频道', '胶囊', '顶栏'],
    rowBuilder: (context) => ListenableBuilder(
      listenable: ClassicShelfHeaderPreferences.instance,
      builder: (context, _) {
        final store = ClassicShelfHeaderPreferences.instance;
        return GlassSettingMenu<ClassicShelfHeaderStyle>(
          key: const ValueKey('settings-shelf-header-style'),
          icon: LucideIcons.panels_top_left,
          label: '书架顶部样式',
          value: store.value,
          valueLabel: store.value.shortLabel,
          options: {
            for (final style in ClassicShelfHeaderStyle.values)
              style: style.label,
          },
          reduceMotion: MediaQuery.disableAnimationsOf(context),
          onChanged: (style) => _setShelfHeaderStyle(context, style),
        );
      },
    ),
  );

  Future<void> _setShelfHeaderStyle(
    BuildContext context,
    ClassicShelfHeaderStyle style,
  ) async {
    try {
      await ClassicShelfHeaderPreferences.instance.setStyle(style);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('未能保存书架顶部样式，已恢复原设置')));
      }
    }
  }

  SettingsItem _effectsItem() => SettingsItem(
    id: SettingsItemId.effects,
    icon: Icons.speed,
    title: '性能与特效',
    subtitle: '自动模式在低内存设备上减少玻璃、模糊和动效，软件渲染时始终使用轻量模式',
    keywords: const ['流畅', '玻璃', '轻量模式'],
    rowBuilder: (context) => ValueListenableBuilder(
      valueListenable: effectsMode,
      builder: (context, mode, _) => GlassSettingMenu<EffectsMode>(
        key: const ValueKey('settings-effects-mode'),
        icon: Icons.speed,
        label: '性能与特效',
        value: mode,
        valueLabel: usesSoftwareGpuRendering ? '轻量（软件渲染）' : mode.label,
        options: {
          for (final option in EffectsMode.values) option: option.label,
        },
        reduceMotion: MediaQuery.disableAnimationsOf(context),
        onChanged: (choice) async {
          effectsMode.value = choice;
          try {
            final sp = await SharedPreferences.getInstance();
            if (effectsMode.value == choice &&
                !await sp.setString(effectsModeKey, choice.name)) {
              throw StateError('Unable to save effects mode');
            }
          } catch (_) {
            if (context.mounted) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('特效已更新，但未能保存')));
            }
          }
        },
      ),
    ),
  );

  SettingsItem _themeTransitionItem() => SettingsItem(
    id: SettingsItemId.themeAnimation,
    icon: Icons.water_drop_outlined,
    title: '主题切换动画',
    subtitle: einkModeNotifier.value ? '墨水屏模式下自动禁用' : '切换深浅色时，沿水面映出上一主题的倒影',
    rowBuilder: (context) => ListenableBuilder(
      listenable: Listenable.merge([
        themeTransitionEnabledNotifier,
        einkModeNotifier,
      ]),
      builder: (context, _) {
        final eink = einkModeNotifier.value;
        return SettingsToggleRow(
          icon: Icons.water_drop_outlined,
          title: '主题切换动画',
          description: eink
              ? '墨水屏模式下自动禁用'
              : isMaterialSettings(HomePalette.of(context))
              ? '切换深浅色时使用水波动画'
              : '切换深浅色时，沿水面映出上一主题的倒影',
          value: !eink && themeTransitionEnabledNotifier.value,
          onChanged: eink
              ? null
              : (value) async {
                  themeTransitionEnabledNotifier.value = value;
                  try {
                    final sp = await SharedPreferences.getInstance();
                    if (!await sp.setBool(themeTransitionEnabledKey, value)) {
                      throw StateError('Theme animation preference not saved');
                    }
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('动画设置已更新，但未能保存')),
                      );
                    }
                  }
                },
        );
      },
    ),
  );

  SettingsItem _tabletModeItem() => SettingsItem(
    id: SettingsItemId.tablet,
    icon: Icons.tablet_mac_outlined,
    title: '平板模式',
    subtitle: '宽屏使用侧边导航和宽屏布局，窄窗口自动恢复紧凑布局',
    rowBuilder: (context) => ValueListenableBuilder<bool>(
      valueListenable: TabletPreferences.instance.enabled,
      builder: (context, enabled, _) => SettingsToggleRow(
        icon: Icons.tablet_mac_outlined,
        title: '平板模式',
        description: '宽屏使用侧边导航和宽屏布局，窄窗口自动恢复紧凑布局',
        optimistic: false,
        value: enabled,
        onChanged: (value) async {
          try {
            await TabletPreferences.instance.setEnabled(value);
          } catch (_) {
            if (context.mounted) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('平板模式保存失败，请重试')));
            }
          }
        },
      ),
    ),
  );

  String get _dramaDescription => einkModeNotifier.value
      ? DramaFeaturePreferences.hiddenReason
      : '关闭后隐藏短剧和漫剧入口';

  SettingsItem _novelHomeItem() {
    const description = '首页只显示推荐和小说，隐藏听书、短篇、漫画和短剧等内容';
    return SettingsItem(
      id: SettingsItemId.novelHome,
      icon: LucideIcons.book_open,
      title: '阅读纯享模式',
      subtitle: description,
      keywords: const ['首页', '小说', '听书', '短篇', '漫画', '短剧'],
      rowBuilder: (context) => ValueListenableBuilder<bool>(
        valueListenable: NovelHomePreferences.enabled,
        builder: (context, enabled, _) => SettingsToggleRow(
          icon: LucideIcons.book_open,
          title: '阅读纯享模式',
          description: description,
          value: enabled,
          optimistic: false,
          onChanged: (value) async {
            try {
              await NovelHomePreferences.setEnabled(value);
            } catch (_) {
              if (context.mounted) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('阅读纯享模式保存失败，请重试')));
              }
            }
          },
        ),
      ),
    );
  }

  SettingsItem _dramaFeatureItem() => SettingsItem(
    id: SettingsItemId.drama,
    icon: LucideIcons.clapperboard,
    title: '短剧功能',
    subtitle: _dramaDescription,
    rowBuilder: (context) => ListenableBuilder(
      listenable: Listenable.merge([
        DramaFeaturePreferences.visibility,
        einkModeNotifier,
      ]),
      builder: (context, _) => SettingsToggleRow(
        icon: LucideIcons.clapperboard,
        title: '短剧功能',
        description: _dramaDescription,
        optimistic: false,
        value: DramaFeaturePreferences.visible,
        onChanged: einkModeNotifier.value
            ? null
            : (value) async {
                try {
                  await DramaFeaturePreferences.instance.setEnabled(value);
                } catch (_) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('短剧设置保存失败，请重试')),
                    );
                  }
                }
              },
      ),
    ),
  );

  SettingsItem _defaultVoiceItem() => SettingsItem(
    id: SettingsItemId.voice,
    icon: CupertinoIcons.headphones,
    title: '默认音色',
    keywords: const ['听书', '朗读', '声音', '人声', '语音'],
    trailingBuilder: (context) => ListenableBuilder(
      listenable: AudioPreferences.instance.defaultVoice,
      builder: (context, _) => _MediaSettingTrailing(
        label: AudioPreferences.instance.defaultVoice.value.label,
      ),
    ),
    onTap: (context, _) => unawaited(_pickDefaultVoice(context)),
  );

  Future<void> _pickDefaultVoice(BuildContext context) async {
    final current = AudioPreferences.instance.defaultVoice.value;
    final picked = await showDefaultVoicePicker(
      context: context,
      selected: current,
    );
    if (!context.mounted || picked == null || picked == current) return;
    try {
      await AudioPreferences.instance.setDefaultVoice(picked);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('默认音色保存失败，请重试')));
      }
    }
  }

  SettingsItem _defaultRateItem() => SettingsItem(
    id: SettingsItemId.playbackRate,
    icon: CupertinoIcons.speedometer,
    title: '默认倍速',
    keywords: const ['听书', '语速', '速度', '1.5x', '2x'],
    rowBuilder: (context) => ValueListenableBuilder<double>(
      valueListenable: AudioPreferences.instance.defaultRate,
      builder: (context, value, _) => GlassSettingMenu<double>(
        icon: CupertinoIcons.speedometer,
        label: '默认倍速',
        value: value,
        options: {
          for (final rate in AudioPreferences.playbackRates) rate: '${rate}x',
        },
        reduceMotion: MediaQuery.disableAnimationsOf(context),
        onChanged: (rate) async {
          try {
            await AudioPreferences.instance.setDefaultRate(rate);
          } catch (_) {
            if (context.mounted) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('默认倍速保存失败，请重试')));
            }
          }
        },
      ),
    ),
  );

  SettingsItem _hapticsItem() => SettingsItem(
    id: SettingsItemId.vibration,
    icon: CupertinoIcons.waveform,
    title: '振动反馈',
    subtitle: '控制按钮、书架与播放手势的振动，不影响系统键盘',
    rowBuilder: (context) => ValueListenableBuilder<bool>(
      valueListenable: HapticPreferences.instance,
      builder: (context, value, _) => SettingsToggleRow(
        key: const ValueKey('settings-haptics'),
        icon: CupertinoIcons.waveform,
        title: '振动反馈',
        description: '控制按钮、书架与播放手势的振动，不影响系统键盘',
        value: value,
        onChanged: (enabled) async {
          final saved = await HapticPreferences.instance.setEnabled(enabled);
          if (!saved && context.mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('未能完整应用或保存振动设置，请重试')));
          }
        },
      ),
    ),
  );

  /// OLED 纯黑：画布纯黑省电，卡片 / 弹层保持近黑，靠描边撑住层次。
  /// 只在深色外观下显示（浅色 / 墨水屏没有可省的黑）。
  SettingsItem _oledModeItem() => SettingsItem(
    id: SettingsItemId.oled,
    icon: CupertinoIcons.device_phone_portrait,
    title: 'OLED 纯黑',
    subtitle: '大面积纯黑省电，仅在深色外观下生效',
    rowBuilder: (context) => ValueListenableBuilder<bool>(
      valueListenable: oledModeNotifier,
      builder: (context, value, _) => SettingsToggleRow(
        icon: CupertinoIcons.device_phone_portrait,
        title: 'OLED 纯黑',
        description: '大面积纯黑省电，仅在深色外观下生效',
        value: value,
        onChanged: (v) => _setOledMode(context, v),
      ),
    ),
  );

  Future<void> _setOledMode(BuildContext context, bool value) async {
    oledModeNotifier.value = value;
    try {
      final sp = await SharedPreferences.getInstance();
      if (!await sp.setBool(oledModeKey, value)) {
        throw StateError('OLED preference was not saved');
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('OLED 纯黑已更新，但未能保存')));
      }
    }
  }

  /// 播放页布局：沉浸式 / 横屏片源自动分屏 / 始终分屏。
  ///
  /// 只影响短剧播放页，Windows 隐藏（桌面已有 304dp 停靠选集面板）。
  SettingsItem _playerLayoutItem() => SettingsItem(
    id: SettingsItemId.playerLayout,
    icon: CupertinoIcons.rectangle_split_3x1,
    title: '播放页布局',
    keywords: const ['短剧', '沉浸式', '分屏', '横屏'],
    rowBuilder: (context) => ValueListenableBuilder<PlayerLayoutMode>(
      valueListenable: PlayerLayoutPreferences.mode,
      builder: (context, value, _) => GlassSettingMenu<PlayerLayoutMode>(
        icon: CupertinoIcons.rectangle_split_3x1,
        label: '播放页布局',
        value: value,
        // 行内保留短标签（「自动分屏」），弹层里仍是完整说明性标签。
        valueLabel: value.shortLabel,
        options: {for (final mode in PlayerLayoutMode.values) mode: mode.label},
        reduceMotion: MediaQuery.disableAnimationsOf(context),
        onChanged: (mode) => _setPlayerLayout(context, mode),
      ),
    ),
  );

  Future<void> _setPlayerLayout(
    BuildContext context,
    PlayerLayoutMode value,
  ) async {
    final previous = PlayerLayoutPreferences.mode.value;
    if (previous == value && PlayerLayoutPreferences.hasSavedMode.value) return;
    PlayerLayoutPreferences.mode.value = value;
    try {
      if (!await PlayerLayoutPreferences.save(value)) {
        throw StateError('Player layout preference was not saved');
      }
    } catch (_) {
      // 落盘失败就退回原选择，避免界面显示与实际不一致。
      PlayerLayoutPreferences.mode.value = previous;
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('未能保存播放页布局，已恢复原设置')));
      }
    }
  }

  // ── 启动与功能 ────────────────────────────────────────────────────────

  SettingsItem _startupDefaultPageItem() => SettingsItem(
    id: SettingsItemId.startupTab,
    icon: CupertinoIcons.home,
    title: '启动默认页',
    subtitle: isWindowsDesktop
        ? '选择首页、沉浸首页、短剧或书架，重启后生效'
        : '应用启动时默认进入首页、书架或短剧；入口隐藏时自动回退书架',
    rowBuilder: (context) => ListenableBuilder(
      listenable: Listenable.merge([
        StartupPreferences.instance.defaultPage,
        ShellLayoutStore.instance,
        DramaFeaturePreferences.visibility,
      ]),
      builder: (context, _) {
        final tabs = ShellLayoutStore.instance.value.visibleIds(
          DramaFeaturePreferences.visible,
        );
        final effective = StartupPreferences.instance.resolveDefaultPage();
        return GlassSettingMenu<StartupPage>(
          key: const ValueKey('settings-startup-default-page'),
          icon: CupertinoIcons.home,
          label: '启动默认页',
          value: StartupPreferences.instance.defaultPage.value,
          valueLabel: effective.label,
          options: {
            if (tabs.contains(0)) StartupPage.home: StartupPage.home.label,
            if (isWindowsDesktop)
              StartupPage.immersive: StartupPage.immersive.label,
            StartupPage.shelf: StartupPage.shelf.label,
            if (tabs.contains(1)) StartupPage.drama: StartupPage.drama.label,
          },
          reduceMotion: MediaQuery.disableAnimationsOf(context),
          onChanged: (page) => _setStartupDefaultPage(context, page),
        );
      },
    ),
  );

  Future<void> _setStartupDefaultPage(
    BuildContext context,
    StartupPage page,
  ) async {
    try {
      await StartupPreferences.instance.setDefaultPage(page);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('未能保存启动默认页设置，请重试')));
      }
    }
  }

  SettingsItem _autoOpenLastReadItem() => SettingsItem(
    id: SettingsItemId.resumeReading,
    icon: CupertinoIcons.book_circle,
    title: '启动时自动打开上次阅读',
    subtitle: '冷启动后自动继续阅读上次打开的书籍',
    rowBuilder: (context) => ValueListenableBuilder<bool>(
      valueListenable: StartupPreferences.instance.autoOpenLastRead,
      builder: (context, value, _) => SettingsToggleRow(
        key: const ValueKey('settings-auto-open-last-read'),
        icon: CupertinoIcons.book_circle,
        title: '启动时自动打开上次阅读',
        description: '冷启动后自动继续阅读上次打开的书籍',
        value: value,
        onChanged: (enabled) => _setAutoOpenLastRead(context, enabled),
      ),
    ),
  );

  Future<void> _setAutoOpenLastRead(BuildContext context, bool enabled) async {
    try {
      await StartupPreferences.instance.setAutoOpenLastRead(enabled);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('未能保存自动打开上次阅读设置，请重试')));
      }
    }
  }

  // ── 阅读 ──────────────────────────────────────────────────────────────

  /// 默认关＝现有行为（先进详情页）。听书/短剧与加载失败时仍停留在详情页。
  ///
  /// 书架的「我的书」和发现入口分成两条（issue #103）：书架里的书点开多半是
  /// 接着读，首页/搜索里的书往往还要先看简介，一条全局开关会让两边互相干扰。
  SettingsItem _shelfDirectReaderItem(bool material) {
    const original = '书架点书直接进入阅读';
    final title = material ? '书架直接阅读' : original;
    final description = material
        ? '从书架和阅读历史续读，跳过详情页'
        : '在书架、阅读历史里点书时跳过详情页，接着上次进度读';
    return SettingsItem(
      id: SettingsItemId.shelfReading,
      icon: CupertinoIcons.book,
      title: title,
      subtitle: description,
      keywords: const [original],
      rowBuilder: (context) => ValueListenableBuilder<bool>(
        valueListenable: BookOpenPreferences.instance.shelfDirectReader,
        builder: (context, value, _) => SettingsToggleRow(
          icon: CupertinoIcons.book,
          title: title,
          description: description,
          value: value,
          onChanged: (v) =>
              BookOpenPreferences.instance.setShelfDirectReader(v),
        ),
      ),
    );
  }

  SettingsItem _discoverDirectReaderItem(bool material) {
    const original = '首页与搜索点书直接进入阅读';
    final title = material ? '首页与搜索直接阅读' : original;
    final description = material
        ? '跳过详情页，也适用于榜单和作者页'
        : '在首页、搜索、榜单、作者页等入口点书时跳过详情页';
    return SettingsItem(
      id: SettingsItemId.discoveryReading,
      icon: CupertinoIcons.search,
      title: title,
      subtitle: description,
      keywords: const [original],
      rowBuilder: (context) => ValueListenableBuilder<bool>(
        valueListenable: BookOpenPreferences.instance.discoverDirectReader,
        builder: (context, value, _) => SettingsToggleRow(
          icon: CupertinoIcons.search,
          title: title,
          description: description,
          value: value,
          onChanged: (v) =>
              BookOpenPreferences.instance.setDiscoverDirectReader(v),
        ),
      ),
    );
  }

  // ── 听书 ──────────────────────────────────────────────────────────────

  SettingsItem _backgroundAudioItem() => SettingsItem(
    id: SettingsItemId.backgroundAudio,
    icon: CupertinoIcons.headphones,
    title: '后台听书与保活',
    subtitle: '切到后台或锁屏时继续播放，并在通知栏常驻控制卡片',
    rowBuilder: (context) => Column(
      children: [
        ValueListenableBuilder<bool>(
          valueListenable: AudioPreferences.instance.backgroundPlayback,
          builder: (context, value, _) => SettingsToggleRow(
            icon: CupertinoIcons.headphones,
            title: '后台听书与保活',
            description: '切到后台或锁屏时继续播放，并在通知栏常驻控制卡片',
            value: value,
            onChanged: (v) =>
                AudioPreferences.instance.setBackgroundPlayback(v),
          ),
        ),
        if (BackgroundPlaybackDiagnostics.supported)
          SettingsRow(
            title: '后台播放诊断',
            subtitle: '检查通知权限、电池优化与后台播放设置',
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const BackgroundPlaybackDiagnosticsPage(),
              ),
            ),
          ),
      ],
    ),
  );

  /// 听书倍速的变速实现（issue #129）：默认交给系统混音器，高倍速下明显
  /// 没那么「电音」；内建 Sonic 作为厂商实现异常时的回退档。
  ///
  /// 与「视频解码器」同理：audio sink 在 build 时定型，新建播放器才生效。
  SettingsItem _audioRateEngineItem() => SettingsItem(
    id: SettingsItemId.rateEngine,
    icon: CupertinoIcons.speedometer,
    title: '听书变速引擎',
    keywords: const ['Sonic', 'WSOLA', '电音', '倍速', '音质'],
    rowBuilder: (context) => ValueListenableBuilder<AudioRateEngine>(
      valueListenable: AudioPreferences.instance.rateEngine,
      builder: (context, value, _) => GlassSettingMenu<AudioRateEngine>(
        icon: CupertinoIcons.speedometer,
        label: '听书变速引擎',
        value: value,
        options: {
          for (final engine in AudioRateEngine.values) engine: engine.label,
        },
        reduceMotion: MediaQuery.disableAnimationsOf(context),
        onChanged: AudioPreferences.instance.setRateEngine,
      ),
    ),
  );

  // ── 短剧 ──────────────────────────────────────────────────────────────

  SettingsItem _dramaPlaybackQualityItem() {
    const title = '默认清晰度';
    const icon = LucideIcons.monitor_play;
    return SettingsItem(
      id: SettingsItemId.dramaPlaybackQuality,
      icon: icon,
      title: title,
      subtitle: '短剧在线播放画质',
      keywords: [
        '默认播放清晰度',
        '短剧全局清晰度',
        '全局画质',
        '短剧清晰度',
        '默认画质',
        '短剧画质',
        '分辨率',
        for (final choice in DramaPlaybackQuality.values) choice.label,
      ],
      rowBuilder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ValueListenableBuilder<DramaPlaybackQuality>(
            valueListenable: QualityMemory.preference,
            builder: (context, value, _) =>
                GlassSettingMenu<DramaPlaybackQuality>(
                  key: const ValueKey('settings-drama-playback-quality'),
                  icon: icon,
                  label: title,
                  value: value,
                  options: {
                    for (final choice in DramaPlaybackQuality.values)
                      choice: choice.label,
                  },
                  reduceMotion: MediaQuery.disableAnimationsOf(context),
                  onChanged: (choice) async {
                    try {
                      await QualityMemory.setPreference(choice);
                    } catch (_) {
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('默认清晰度保存失败，已保留原设置')),
                      );
                    }
                  },
                ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SettingsHint('下次播放生效，手动选择优先。下载设置不变。', fontSize: 12.5),
          ),
        ],
      ),
    );
  }

  SettingsItem _dramaPreloadItem({bool wifiOnly = false}) {
    final prefs = DramaCachePreferences.instance;
    final flag = wifiOnly ? prefs.preloadWifiOnly : prefs.preload;
    final title = wifiOnly ? '仅在 Wi-Fi 下预加载短剧' : '短剧预加载';
    final note = wifiOnly ? '关闭后允许使用移动流量预加载，不影响整集缓存设置' : '提前缓冲下一集或下一部短剧的开头';
    const icon = CupertinoIcons.forward_end;
    Future<void> save(BuildContext context, bool next) async {
      final saved = await (wifiOnly
          ? prefs.setPreloadWifiOnly(next)
          : prefs.setPreload(next));
      if (saved || !context.mounted || flag.value != next) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('短剧预加载设置本次已生效，但未能保存'),
          action: SnackBarAction(
            label: '重试',
            onPressed: () {
              if (context.mounted && flag.value == next) {
                unawaited(save(context, next));
              }
            },
          ),
        ),
      );
    }

    return SettingsItem(
      id: wifiOnly
          ? SettingsItemId.dramaPreloadWifiOnly
          : SettingsItemId.dramaPreload,
      title: title,
      subtitle: note,
      icon: icon,
      rowBuilder: (_) => ValueListenableBuilder<bool>(
        valueListenable: flag,
        builder: (context, value, _) => SettingsToggleRow(
          title: title,
          description: note,
          icon: icon,
          value: value,
          onChanged: (next) => save(context, next),
        ),
      ),
    );
  }

  /// 官方设置项「开启应用时默认静音」（`GlobalMuteConfig` 标题，持久层
  /// `open_mute_when_cold_start`，默认 false＝有声起播）。
  SettingsItem _muteWhenColdStartItem() => SettingsItem(
    id: SettingsItemId.muteOnStart,
    icon: CupertinoIcons.volume_off,
    title: '开启应用时默认静音',
    subtitle: '进入短剧时静音播放，可在播放页取消',
    rowBuilder: (context) => ValueListenableBuilder<bool>(
      valueListenable: DramaMutePreferences.instance.muteWhenColdStart,
      builder: (context, value, _) => SettingsToggleRow(
        icon: CupertinoIcons.volume_off,
        title: '开启应用时默认静音',
        description: '进入短剧时静音播放，可在播放页取消',
        value: value,
        onChanged: DramaMutePreferences.instance.set,
      ),
    ),
  );

  SettingsItem _videoGainItem() => SettingsItem(
    id: SettingsItemId.videoVolumeBoost,
    icon: CupertinoIcons.volume_up,
    title: '音量增强',
    subtitle: '调整视频播放音量，不影响听书和朗读',
    keywords: const ['短剧', '声音', '增益', '分贝', 'dB'],
    trailingBuilder: (_) => ValueListenableBuilder<int>(
      valueListenable: DesktopVideoGain.instance,
      builder: (context, db, _) =>
          _MediaSettingTrailing(label: db == 0 ? '关闭' : '+$db dB'),
    ),
    onTap: (context, _) => showVideoGainDialog(context),
  );

  /// 视频解码器（issue #92）：硬解异常的机型可以手动切软解。
  ///
  /// 只有**新起的播放器**会采用新设置——ExoPlayer 的 renderer 在 build 时
  /// 定型，所以行内说明写明需重新进入播放页。
  SettingsItem _videoDecoderItem() => SettingsItem(
    id: SettingsItemId.videoDecoder,
    icon: CupertinoIcons.videocam,
    title: '视频解码器',
    keywords: const ['短剧', '硬解', '软解', '播放器', 'ExoPlayer'],
    rowBuilder: (context) => const _VideoDecoderMenu(),
  );

  // ── 数据 ──────────────────────────────────────────────────────────────

  SettingsItem _clearHistItem() => SettingsItem(
    id: SettingsItemId.clearHistory,
    icon: CupertinoIcons.trash,
    title: '清空历史',
    subtitle: '删除全部阅读/播放历史与累计时长',
    onTap: (context, setState) => _confirmClear(
      context,
      '清空历史',
      '确定清空全部阅读/播放历史与累计时长吗？',
      LibraryStore.instance.clearReadingData,
    ),
  );

  Future<void> _confirmClear(
    BuildContext context,
    String title,
    String message,
    Future<void> Function() action,
  ) async {
    final ok = await showSettingsConfirmDialog(
      context: context,
      title: title,
      message: message,
      confirmLabel: '清空',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    try {
      await action();
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('已清空')));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('清空失败，请重试')));
      }
    }
  }
}

class _BackendRouteTrailing extends StatelessWidget {
  const _BackendRouteTrailing();

  @override
  Widget build(BuildContext context) {
    final failover = BackendService.instance.failoverTransport;
    if (failover != null) {
      return ValueListenableBuilder<BackendRouteSnapshot>(
        valueListenable: failover.state,
        builder: (_, snapshot, _) => Text(
          snapshot.summaryLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }
    return ValueListenableBuilder<VpsFallbackConfig>(
      valueListenable: VpsFallbackPreferences.instance.config,
      builder: (_, config, _) => Text(
        config.mode.shortLabel,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

class _MediaSettingTrailing extends StatelessWidget {
  final String label;

  const _MediaSettingTrailing({required this.label});

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    if (isMaterialSettings(palette)) {
      return Text(label, maxLines: 1, overflow: TextOverflow.ellipsis);
    }
    final maxWidth = (MediaQuery.sizeOf(context).width * 0.38).clamp(
      72.0,
      180.0,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: palette.muted),
          ),
        ),
        const SizedBox(width: 4),
        Icon(LucideIcons.chevron_right, size: 18, color: palette.muted),
      ],
    );
  }
}

class _RendererCompatibilityRow extends StatefulWidget {
  const _RendererCompatibilityRow();

  @override
  State<_RendererCompatibilityRow> createState() =>
      _RendererCompatibilityRowState();
}

class _RendererCompatibilityRowState extends State<_RendererCompatibilityRow> {
  RendererCompatibility? _setting;
  Timer? _readTimeout;
  bool _readFailed = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _readTimeout?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (_readTimeout?.isActive ?? false) return;
    if (_readFailed) setState(() => _readFailed = false);
    // Each attempt owns its timer. Ignore replies after a timeout or disposal,
    // even if a retry has already started.
    final timeout = _readTimeout = Timer(rendererProbeTimeout, () {
      setState(() => _readFailed = true);
    });
    try {
      final setting = await getRendererCompatibility();
      if (timeout.isActive) setState(() => _setting = setting);
    } catch (_) {
      if (timeout.isActive) setState(() => _readFailed = true);
    } finally {
      timeout.cancel();
    }
  }

  void _notify(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _save(bool enabled) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await setRendererCompatibility(enabled);
      if (!mounted) return;
      setState(() => _setting = (enabled: enabled, automatic: false));
      _notify('完全退出应用再打开后，将${enabled ? '开启' : '关闭'}兼容渲染模式');
    } catch (_) {
      if (mounted) _notify('未能保存兼容渲染设置，请重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final setting = _setting;
    if (setting == null) {
      return SettingsRow(
        title: '兼容渲染模式',
        icon: Icons.display_settings_outlined,
        subtitle: _readFailed ? '未能读取设置，点按重试' : '正在读取设置…',
        onTap: _readFailed ? _load : null,
        showChevron: false,
      );
    }
    return SettingsToggleRow(
      key: const ValueKey('settings-renderer-compatibility'),
      icon: Icons.display_settings_outlined,
      title: '兼容渲染模式',
      description: setting.automatic
          ? '此设备已自动开启兼容渲染，无法关闭'
          : '遇到花屏或闪烁时可开启，可能影响流畅度。更改后请完全退出应用再打开。',
      value: setting.automatic || setting.enabled,
      optimistic: false,
      onChanged: setting.automatic || _saving ? null : _save,
    );
  }
}

/// 视频解码器选择行：先读出持久化值，选择后把行内值同步为新选择。
///
/// Kept stateful so a save that only updates the decoder cache rebuilds the
/// selector; the upstream `StateSetter` refresh pattern is not needed here.
class _VideoDecoderMenu extends StatefulWidget {
  const _VideoDecoderMenu();

  @override
  State<_VideoDecoderMenu> createState() => _VideoDecoderMenuState();
}

class _VideoDecoderMenuState extends State<_VideoDecoderMenu> {
  VideoDecoderPreference _value = DecoderPreferenceCache.current;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final value = await PlayerPreferences.loadVideoDecoder();
      if (mounted) setState(() => _value = value);
    } catch (_) {
      // Keep the in-memory default when disk cannot be read.
    }
  }

  Future<void> _save(BuildContext context, VideoDecoderPreference value) async {
    if (value == _value) return;
    try {
      await DecoderPreferenceCache.set(value);
      if (mounted) setState(() => _value = value);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('解码器设置未能保存')));
      }
    }
  }

  @override
  Widget build(BuildContext context) =>
      GlassSettingMenu<VideoDecoderPreference>(
        icon: CupertinoIcons.videocam,
        label: '视频解码器',
        value: _value,
        options: {
          for (final value in VideoDecoderPreference.values) value: value.label,
        },
        reduceMotion: MediaQuery.disableAnimationsOf(context),
        onChanged: (value) => _save(context, value),
      );
}

/// 主题模式的可选项：三种深浅色模式 + 墨水屏。墨水屏本不是 ThemeMode，
/// 但用户眼里它就是第四种外观，所以放进同一个选择器（同 legado）。
enum _AppearanceChoice {
  system('跟随系统'),
  light('浅色'),
  dark('深色'),
  eink('墨水屏');

  const _AppearanceChoice(this.label);

  final String label;
}
