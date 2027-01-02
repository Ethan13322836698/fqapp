import 'dart:io' show Platform, stderr;
import 'dart:math' as math;

import 'services/tablet_preferences.dart';
import 'pages/drama_calendar_page.dart';
import 'widgets/android_update_dialog.dart';
import 'widgets/android_update_tools.dart';
import 'services/android_update_platform.dart';
import 'widgets/tablet_layout.dart';
import 'widgets/app_motion.dart';
import 'widgets/folded_page.dart';
import 'widgets/liquid_theme_reveal.dart';
import 'widgets/system_insets_scope.dart';
import 'services/audio_downloader.dart';
import 'widgets/desktop_app_frame.dart';
import 'widgets/desktop_shell_scope.dart';
import 'services/native_player.dart';
import 'services/desktop_platform.dart';
import 'services/desktop_listening_volume.dart';
import 'services/desktop_volume_boost.dart';
import 'services/platform_capabilities.dart';
import 'services/platform_channel.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart'
    show LicenseRegistry, LicenseEntryWithLineBreaks;
import 'package:flutter/services.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_lucide/flutter_lucide.dart';
import 'package:flutter_miuix/miuix.dart'
    show MiuixLayerBackdrop, MiuixLayerBackdropCapture;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';

import 'dart:async';

import 'services/linux_platform.dart';
import 'services/ios_platform.dart';

import 'pages/home_page.dart';
import 'pages/windows_immersive_page.dart';
import 'pages/api_service_page.dart';
import 'pages/audio_page.dart';
import 'pages/cached_library_page.dart';
import 'pages/drama_page.dart';
import 'pages/library_page.dart';
import 'pages/legado_import_link.dart';
import 'pages/mine_page.dart';
import 'pages/plugin_source_pages.dart';
import 'pages/theme_page.dart';
import 'services/app_log.dart';
import 'services/chinese_render_binding.dart';
import 'services/logging/application_exit_info.dart';
import 'services/frame_stats.dart';
import 'services/shell_visibility.dart';
import 'services/app_theme.dart';
import 'services/appearance_preferences.dart';
import 'services/app_theme_style.dart';
import 'services/appearance_prewarm.dart';
import 'services/renderer_capabilities.dart';
import 'widgets/wenku/src/performance_preferences.dart';
import 'services/app_style_tokens.dart';
import 'services/classic_shelf_header_preferences.dart';
import 'services/api_client.dart';
import 'services/ai_reading/ai_controller.dart';
import 'services/ai_reading/ai_request_foreground.dart';
import 'pages/ai_reading/settings/ai_task_routes.dart';
import 'pages/log_viewer_page.dart';
import 'services/sync/multi_device_sync_service.dart';
import 'services/audio_download_store.dart';
import 'services/audio_floating_routes.dart';
import 'services/drama_cache_preferences.dart';
import 'services/drama_preloader.dart';
import 'services/audio_preferences.dart';
import 'services/drama_feature_preferences.dart';
import 'services/novel_home_preferences.dart';
import 'services/drama_mute_preferences.dart';
import 'services/drama_orientation.dart';
import 'services/player_panel_preferences.dart';
import 'services/player_preferences.dart';
import 'services/quality_memory.dart';
import 'services/pip_service.dart';
import 'services/player_layout_preferences.dart';
import 'services/backend_service.dart';
import 'services/device_pool_diagnostics.dart';
import 'services/boss_key_preferences.dart';
import 'services/boss_key_service.dart';
import 'services/playback_hotkey_service.dart';
import 'services/network_proxy_preferences.dart';
import 'services/vps_fallback_preferences.dart';
import 'services/digg_store.dart';
import 'services/legacy_encrypted_hive_migration.dart';
import 'services/drama_channel_preferences.dart';
import 'services/drama_download_store.dart';
import 'services/drama_downloader.dart';
import 'services/fair_memory.dart';
import 'services/connectivity_status.dart';
import 'l10n/app_localizations.dart';
import 'services/app_locale_service.dart';
import 'services/home_feed_cache.dart';
import 'services/haptic_preferences.dart';
import 'services/library_store.dart';
import 'services/last_read_launcher.dart';
import 'services/legado_cache_foreground.dart';
import 'services/legado_cache_queue.dart';
import 'services/legado_source_store.dart';
import 'services/legado_switch_journal.dart';
import 'services/legacy_ui_notice.dart';
import 'services/plugin_manager.dart';
import 'services/rank_cache.dart';
import 'services/player_style_config.dart';
import 'services/short_series_font_scale.dart';
import 'services/playlet_share.dart';
import 'services/poster_cache.dart';
import 'services/shelf_group_store.dart';
import 'services/shelf_store.dart';
import 'services/shelf_view_store.dart';
import 'services/secure_key_provider.dart';
import 'services/startup_failure.dart';
import 'services/startup_preferences.dart';
import 'services/shell_layout.dart';
import 'services/book_cover_preferences.dart';
import 'services/windows_hive_data_migration.dart';
import 'services/windows_portable_profile.dart';
import 'services/swipe_guide_store.dart';
import 'services/third_party_licenses.dart';
import 'widgets/lazy_indexed_stack.dart';
import 'widgets/app_ui/app_ui_scope.dart';
import 'widgets/app_lock_gate.dart';
import 'widgets/dock_auto_hide.dart';
import 'widgets/android_back_guard.dart';
import 'widgets/root_back_coordinator.dart';
import 'widgets/shell_dock.dart';
import 'widgets/shell_dock_spacing.dart';
import 'widgets/unsupported_feature_page.dart';
import 'package:animations/animations.dart' show FadeThroughTransition;
import 'widgets/expressive/expressive_motion.dart';
import 'widgets/home/home_design.dart';
import 'widgets/home/home_skeleton.dart';
import 'widgets/home/classic_home_skeleton.dart';

Future<void> main() async {
  if (WindowsPortableProfile.enabled) WindowsPortableProfile.install();
  // 绑定初始化与 runApp 必须处在同一个 Zone：此前 `ensureInitialized` 在
  // Zone 外、`runApp` 在 `runZonedGuarded` 里，Flutter 每次冷启动都会断言
  // 「Zone mismatch」并把它当成框架异常抛出来（真机 app.log 每次启动一条
  // `[E] framework: Zone mismatch`，2026-10-25），把真正的异常淹没在启动
  // 噪声里。因此整条启动流程收进同一个受保护的 Zone。
  await runZonedGuarded(() async {
    AppWidgetsFlutterBinding.ensureInitialized();
    // Explicitly clear Android's previous auto-enter parameters before playback.
    unawaited(PipService.instance.update(auto: false, width: 16, height: 9));
    unawaited(
      PlayerPreferences.disableAutomaticWindows().catchError(
        (Object error, StackTrace stack) => AppLog.w(
          'startup',
          '清理自动小窗旧设置失败，功能仍强制关闭',
          error: error,
          stack: stack,
        ),
      ),
    );
    // 装配失败不许挡住界面：记一条错误后照常 runApp，各页面自行退化。
    try {
      await _prepareRuntime();
    } catch (error, stack) {
      AppLog.e('main', '启动装配失败，继续挂载界面', error: error, stack: stack);
    }
    // 首帧主题：本地数据还没读完就画骨架，会让「系统浅色 + 应用内强制深色 /
    // 墨水屏」的用户先闪一整屏浅色。外观偏好只有几个键，读它比整包本地数据
    // 快得多，所以先单独预热一次，再进 runApp。
    //
    // 但这条 I/O 走平台通道，不能无上限地挡住 runApp：超时就用默认值启动，
    // `_loadLocalData` 后面还会再读一次并纠正。
    await primeWithBudget(const Duration(milliseconds: 300));
    runApp(const ProviderScope(child: FqApp()));
    if (isMacOSDesktop && Platform.environment['FQAPP_MACOS_SMOKE'] == '1') {
      WidgetsBinding.instance.waitUntilFirstFrameRasterized
          .then((_) => stderr.writeln('fqapp: first frame rasterized'))
          .ignore();
    }
  }, (error, stack) => AppLog.e('zone', '未捕获异步异常', error: error, stack: stack));
}

/// `runApp` 之前的运行时装配：桌面窗口回调、应用内日志、分享与 Rust 日志的桥。
/// 这些都不决定界面能不能起来，所以失败只记日志（见 [main]）。
Future<void> _prepareRuntime() async {
  LegadoSourceStore.instance.configureDatabase(() async {
    final directory = await getApplicationSupportDirectory();
    return '${directory.path}/legado-sources.sqlite';
  });
  registerPortedUiLicenses();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'sync_storage',
    ], await rootBundle.loadString('assets/licenses/sync_storage.txt'));
  });
  if (isLinuxDesktop) await LinuxPlatform.install();
  if (isWindowsDesktop || isMacOSDesktop) {
    await DesktopPlatform.instance.initialize();
  }
  // iOS 没有原生播放器通道也没有窗口管理器:把 fqapp/native_player 接到
  // 进程内的 media_kit,文件通路接到 Dart 侧实现(见 ios_platform.dart)。
  if (isIOSPlatform) await IosPlatform.install();
  // 应用内日志：接管 debugPrint 与 FlutterError.onError，未处理异步异常由
  // [main] 的 runZonedGuarded 捕获；文件持久化异步开启，失败只退回内存模式。
  AppLog.instance.install();
  unawaited(
    AppLog.instance.startPersistence(trackWindowsSession: isWindowsDesktop),
  );
  unawaited(
    ApplicationExitDiagnostics().collect().then(
      AppLog.instance.restoreExitHistory,
    ),
  );
  // 帧耗时采样（debug/profile）：真机上唯一能拿到 UI/raster 拆分的手段。
  // release 里 install() 直接返回，不产生任何开销。
  FrameStats.install();
  // 短剧分享的「系统分享」走 Android 的 Intent.ACTION_SEND
  //（官方同一条路径）。桥不可用时 PlayletShare 自动降级为复制链接，
  // 不会把失败说成成功。
  // 插件回 false 表示没能调起选择器（没有可分享的应用），必须原样返回：
  // 「调不起来」与「已分享」是两件事。
  SharePlusLite.handler = ({required title, required text}) async {
    final launched = await const AppMethodChannel(
      'fqapp/share',
    ).invokeMethod<bool>('shareText', {'title': title, 'text': text});
    return launched ?? false;
  };
  // Rust 核心日志的读取入口：日志页「Rust」视图读 runtime_dir/rust.log。
  // 核心只在 Android 落盘（桌面/测试构建不装 logger），读不到时页面给空态。
  RustLogSource.reader = BackendService.instance.readRustLog;
  if (isMediaDesktop) {
    DesktopPlatform.instance.beforeClose = LinuxPlatform.beforeClose =
        () async {
          try {
            try {
              await BossKeyService.instance.shutdown();
            } catch (error, stack) {
              AppLog.w('exit', '退出前注销老板键失败', error: error, stack: stack);
            }
            try {
              await PlaybackHotkeyService.instance.shutdown();
            } catch (error, stack) {
              AppLog.w('exit', '退出前注销全局播放快捷键失败', error: error, stack: stack);
            }
            DramaDownloader.instance.pauseAll();
            AudioDownloader.instance.pauseAll();
            await FairMemoryService.instance.flushForExit();
            try {
              if (isMediaDesktop) await NativePlayer.pauseOthers();
            } catch (error, stack) {
              // 退出路径继续往下走，但失败要留痕：否则「关闭后还有声音」无从查起。
              AppLog.w('exit', '退出前暂停播放器失败', error: error, stack: stack);
            }
            try {
              await BackendService.instance.stop();
            } catch (error, stack) {
              AppLog.w('exit', '退出前停止后端失败', error: error, stack: stack);
            }
            await MultiDeviceSyncService.instance.shutdown();
          } finally {
            await Hive.close();
          }
        };
  }
}

Future<void> _initializeLocalData() {
  final initialization = _loadLocalData();
  if (isLinuxDesktop) LinuxPlatform.localDataInitialization = initialization;
  return initialization;
}

Future<void> _loadLocalData() async {
  await StartupFailure.run(StartupStage.hive, _initializeHive);
  if (!WindowsPortableProfile.enabled) {
    await StartupFailure.run(
      StartupStage.hive,
      LegacyEncryptedHiveMigration.run,
    );
  }
  // 以下初始化互相独立（各开各的 box / 各读各的配置），串行等只会把
  // 磁盘 I/O 叠加到冷启动里；并行发起，失败语义与串行时一致：必需项
  // （书架/历史）失败仍使启动失败，可选项各自吞错退化。
  Future<void> optional(Future<void> Function() run) async {
    try {
      await run();
    } catch (error, stack) {
      // 可选项失败时启动照常继续，但必须留下可检索的记录，否则一个永远
      // 打不开的可选 box 会以「某功能默默不生效」的形式表现出来。
      AppLog.w('startup', '可选本地数据初始化失败，已跳过', error: error, stack: stack);
    }
  }

  // SharedPreferences 与主题样式原本串在并行段之后：闸门要等它们依次返回，
  // 冷启动因此多出两轮顺序 I/O。并入并行段后，闸门时长从「两段串行」变成
  // 「取最慢的一段」——等待感来自最慢的那项，不是项数之和（#318）。
  final spFuture = StartupFailure.run(
    StartupStage.sharedPreferences,
    SharedPreferences.getInstance,
  );
  final themeStyleFuture = AppThemeStyleStore.instance.load();

  // 渲染能力探测不留在闸门里：它自带 2s 超时（rendererProbeTimeout），
  // 通道挂起时会把 AppBootstrap 就绪多挡这么久。先发起、不等待，失败仍由
  // optional() 吞错留日志，结果晚到会经 softwareGpuRenderingNotifier 触发
  // FqApp 重建。
  unawaited(optional(probeRendererCapabilities));
  unawaited(
    optional(() async {
      await probeMemoryClass();
      if (!lowRamDevice.value) return;
      // The PDF reader also owns native page images outside this shared cache.
      final cache = PaintingBinding.instance.imageCache;
      const lowRamBudget = 64 * 1024 * 1024;
      if (cache.maximumSizeBytes > lowRamBudget) {
        cache.maximumSizeBytes = lowRamBudget;
      }
    }),
  );

  // 以下可选项与必需项并行发起，但不参与启动闸门等待，避免开箱与解码 I/O
  // 拖住 RootShell 挂载：
  // - HomeFeedCache / RankCache：未就绪时页面按「无缓存」降级；首页与榜单
  //   首次读取缓存前会 await 在途的 warmUp（见 pendingWarmUp），冷启动仍能
  //   拿到缓存快照，不会被骨架/网络结果抢跑。
  // - 短剧 / 听书离线记录箱：播放器与下载页只在 isReady 时才查离线命中，
  //   未就绪按「无离线」处理，完成前不会阻塞界面。
  // PluginManager / LegadoSourceStore 不在此列：启动后首帧内就有同步读取方
  // （自动打开上次阅读按书源分发、书架/首页的首帧分类），必须留在闸门内。
  // 每项仍经 optional() 包裹，失败照常吞错留日志，不会产生未处理异步错误。
  unawaited(
    Future.wait<void>([
      // 首页 feed 的冷启动缓存也是可选数据：打不开就当没有缓存，
      // 首页退化为先加载再显示，其余行为不变。
      optional(() async {
        HomeFeedCache.hiveReady = true;
        await HomeFeedCache.instance.warmUp();
        // HomeFeedCache 自己把「不可用」当成「没有缓存」处理。
      }),
      // 榜单缓存同理：开箱失败只是退化为每次现拉。
      optional(() async {
        RankCache.hiveReady = true;
        await RankCache.instance.warmUp();
        // RankCache 自己把「不可用」当成「没有缓存」处理。
      }),
      // 离线缓存的记录箱：播放器的离线命中只在 box 就绪时才查
      // （避免运行中途首次 openBox 失败产生游离异步错误）。可选数据，失败
      // 只退化为「本会话不查离线」。
      optional(HiveDramaDownloadStore.instance.warmUp),
      // 听书音频离线记录箱：与短剧箱分开，同样只在就绪时才查离线命中。
      optional(HiveAudioDownloadStore.instance.warmUp),
      // The reader uses local defaults until the controller signals readiness.
      // Recovery and retention cleanup must not delay the shell's first frame.
      optional(AiReadingController.instance.init),
    ]),
  );

  await Future.wait<void>([
    // Load before interactive pages mount, so a saved opt-out applies at launch.
    optional(HapticPreferences.instance.load),
    StartupFailure.run(StartupStage.history, LibraryStore.instance.init),
    StartupFailure.run(StartupStage.shelf, ShelfStore.instance.init),
    // 书架分组与视图偏好都在书架数据之后装配：页面首帧就能读到版式，
    // 分组只在就绪后参与筛选（未就绪时读 API 安全降级）。两者都是可选数据，
    // 打不开时页面退化为「全部 / 默认版式」而不是拖住启动。
    optional(ShelfGroupStore.instance.init),
    optional(ShelfViewStore.instance.load),
    optional(ClassicShelfHeaderPreferences.instance.load),
    // 短剧 feed 的 点赞 也是可选本地数据，与书架同一处理：开箱失败不能让
    // 启动失败，否则一个纯装饰性的集合会拖住短剧页之外的所有功能。
    optional(() async {
      await DiggStore.instance.init();
      // DiggStore 自己把「不可用」当成「没有点赞」处理（见 _openBox）。
    }),
    // 「上滑查看更多视频」的一次性标记同样是可选数据：读不到就当没弹过，
    // 弹一次的语义退化成「本次启动弹一次」也不能拖住启动。
    optional(() async {
      await SwipeGuideStore.instance.init();
      // SwipeGuideStore 自己把「不可用」当成「未显示」处理。
    }),
    // 官方播放页开关（PlayerBottomStyleConfig / 清屏反转 / 横屏锁）随同一份
    // 运行时配置读取；读不到就用默认值，不能拖住启动。
    PlayerStyleConfig.load(),
    // 官方播放页字号档（jk3/b 的 SP）同理：读失败回标准档，不拖启动。
    ShortSeriesFontScale.load(),
    // 解码器偏好必须先进内存：`NativePlayer.create` 在起播路径上直接读它，
    // 不能在那里再 await 读盘（见 DecoderPreferenceCache 的说明）。
    optional(DecoderPreferenceCache.load),
    optional(QualityMemory.load),
    // 播放器独立音量同理：起播与解除静音直接读内存里的档位。
    optional(PlayerPanelPreferences.loadVolumeLevel),
    if (isMediaDesktop) optional(DesktopListeningVolume.load),
    // 书源/插件是启动后同步分发路径的输入（自动打开上次阅读、书架条目
    // 分类），必须等 init 完成再挂载 RootShell，避免首帧按空列表误判。
    optional(PluginManager.instance.init),
    optional(LegadoSourceStore.instance.init),

    // 主题样式与 SharedPreferences 一并并行：两者都是启动链上的必要项，
    // 不该排在并行段之后串行等。prefs 读失败即启动失败(失败页 + 重试);
    // 样式 store 是可选外观偏好,内部吞错,读失败只回落默认外观(#421)。
    spFuture,
    optional(() async => TabletPreferences.instance.load(await spFuture)),
    themeStyleFuture,
  ]);
  // Resolve any interrupted edition swap before sync, cache restoration
  // or the first reader can observe both versions.
  await optional(LegadoSwitchJournal.recover);
  LegadoCacheForeground.instance.install();
  await optional(LegadoCacheQueue.instance.restore);
  unawaited(optional(AudioPreferences.instance.load));
  // Until the saved profile loads, retain history so a startup write cannot
  // turn old cloud records into deletions.
  LibraryStore.instance.keepHistoryForSync = true;
  // 多端同步的网络或安全存储故障不阻塞本机阅读。旧 WebDAV 配置由统一服务只读接管，绝不在这里启动云端覆盖流程。
  unawaited(
    optional(() async {
      final sync = MultiDeviceSyncService.instance;
      await sync.initialize();
    }),
  );
  // 短剧「边看边往后缓存」的开关与集数：同一条装配链里读，避免播放页
  // 起来时还没加载完、拿默认值把用户关掉的开关又打开。
  unawaited(DramaCachePreferences.instance.load());
  // 桌面端老板键偏好与全局热键监听：可选能力，失败只退化为未启用。
  if (isMediaDesktop) {
    unawaited(
      optional(() async {
        await BossKeyPreferences.instance.load();
        await BossKeyService.instance.initialize();
        await PlaybackHotkeyService.instance.initialize();
      }),
    );
  }
  // 离线缓存的网络门（官方 onNetChangeCheck）：断网/只剩计费链路时
  // 自动暂停下载队列，半成品保留。监听失败只退化为「无自动暂停」。
  try {
    Connectivity().onConnectivityChanged.listen((results) {
      DramaPreloader.network.value = results;
      final view = foldConnectivity(results);
      DramaDownloader.instance.updateConnectivity(
        online: view.online,
        metered: view.metered,
      );
      AudioDownloader.instance.updateConnectivity(
        online: view.online,
        metered: view.metered,
      );
    }, onError: (Object _) => DramaPreloader.network.value = const []);
  } catch (_) {
    // 监听连通性只为自动暂停下载；拿不到不构成启动失败，但值得留一条记录，
    // 否则「断网没自动暂停」会被当成下载器自己的 bug。
    AppLog.w('startup', '连通性监听注册失败，自动暂停下载不可用');
  }
  // 海报缓存的字节预算清扫：超额时删最旧的图。失败不影响任何页面。
  unawaited(PosterCache.instance.enforceBudget());
  // 小米澎湃 OS 公平运行内存：注册 TRIM/KILL 通道回调。必须在启动时构造，
  // 否则广播到达时 Dart 侧还没有处理函数，原生侧只能按“未处理”回。
  FairMemoryService.instance.init();
  final sp = await spFuture;
  await StartupFailure.run(StartupStage.sharedPreferences, () {
    // Apply the saved visibility before any shell pages mount.
    DramaFeaturePreferences.instance.load(sp);
    NovelHomePreferences.load(sp);
    DramaMutePreferences.instance.loadFrom(sp);
    if (isMediaDesktop) DesktopVideoGain.instance.loadFrom(sp);
    DramaOrientation.load(sp);
    // Load startup default page & auto-resume after drama visibility so hidden
    // entry fallback resolves cleanly on the very first shell frame.
    StartupPreferences.instance.load(sp);
    BookCoverPreferences.instance.load(sp);
    AppLocaleService.instance.loadFrom(sp);
    AppearancePreferences.instance.load(sp);
    // Note: Optional preference schemas cannot block local data startup; see
    // .agents/notes/implemented/bug-fix/2026-09-17-persistent-data-and-web-cancellation.md.
    final savedTheme = sp.get(themeModeKey);
    themeModeNotifier.value = themeModeFromName(
      savedTheme is String ? savedTheme : null,
    );
    // 墨水屏模式与深色模式同为可选偏好：读不到退化为关闭，不拖住启动。
    einkModeNotifier.value = sp.getBool(einkModeKey) ?? false;
    // OLED 纯黑与墨水屏互斥；两个旧值同时为 true 时墨水屏优先。
    oledModeNotifier.value = sp.getBool(oledModeKey) ?? false;
    final savedEffects = sp.get(effectsModeKey);
    effectsMode.value = EffectsMode.values.firstWhere(
      (mode) => mode.name == savedEffects,
      orElse: () => EffectsMode.auto,
    );
    themeTransitionEnabledNotifier.value =
        sp.get(themeTransitionEnabledKey) is bool
        ? sp.getBool(themeTransitionEnabledKey)!
        : true;
    // 播放页布局（短剧上下分屏/左右分栏）同样是可选偏好：读不到退化为
    // 沉浸式，不阻塞启动。
    PlayerLayoutPreferences.load(sp.getString(PlayerLayoutPreferences.key));
    PlayerPanelPreferences.loadVideoFit(sp);
    // 短剧分区上次停在哪个频道（官方 SP `last_tab_type`）：同样只读一次，
    // 页面在 initState 同步取用，首帧不会先闪「推荐」。
    DramaChannelPreferences.load(sp);
    // 远程线路配置：同步加载避免首帧请求读到默认值。
    VpsFallbackPreferences.instance.loadFrom(sp);
  });
  if (VpsFallbackPreferences.instance.hasCustomSecretHint) {
    unawaited(VpsFallbackPreferences.instance.loadSecret());
  }
}

Future<void> _initializeHive() async {
  if (WindowsPortableProfile.enabled) {
    await Hive.initFlutter(WindowsPortableProfile.current.hive);
    return;
  }
  if (!Platform.isWindows) {
    await Hive.initFlutter();
    return;
  }

  final migration = await WindowsHiveDataMigration.prepare(
    documentsDirectory: getApplicationDocumentsDirectory,
    supportDirectory: getApplicationSupportDirectory,
  );
  await Hive.initFlutter(migration.directory.path);
  await migration.complete();
}

class FqApp extends StatefulWidget {
  const FqApp({
    super.key,
    this.initializer,
    this.backendStarter,
    this.styleStore,
  });

  /// Test seams for the real production tree. Production leaves them null:
  /// startup uses [_initializeLocalData] and the real backend, and appearance
  /// reads the device-wide [AppThemeStyleStore.instance].
  @visibleForTesting
  final Future<void> Function()? initializer;
  @visibleForTesting
  final Future<void> Function()? backendStarter;
  @visibleForTesting
  final AppThemeStyleStore? styleStore;

  @override
  State<FqApp> createState() => _FqAppState();
}

class _FqAppState extends State<FqApp> {
  AppThemeStyleStore get _styleStore =>
      widget.styleStore ?? AppThemeStyleStore.instance;
  // Official tabbar + 18dp applies on every page. Our bottom chrome is a
  // floating dock: 56 high with an 8dp gap in the classic style, 54 high with
  // a 12dp gap in the archive style (issue #478). 72 keeps the floating audio
  // pill clear of both; the desktop shell has no bottom bar.
  final _audioRoutes = AudioFloatingRoutes(
    defaultBottomInset: isWindowsDesktop ? 0 : 72,
  );
  final _desktopRoutes = DesktopRouteObserver();
  final _androidBack = RootBackCoordinatorController();
  final _systemInsets = SystemBottomInsetController();
  // Desktop fullscreen reparents the content; keep the playback owner alive.
  final _audioScopeKey = GlobalKey();
  final _navigatorKey = isMediaDesktop
      ? DesktopPlatform.navigatorKey
      : GlobalKey<NavigatorState>();
  final _localDataReady = Completer<void>();
  late final _sourceLinks = LegadoImportLinks(
    _navigatorKey,
    _localDataReady.future,
  );
  bool _lastMaterialEink = einkModeNotifier.value;
  Color? _lastExpressiveSeed;

  @override
  void initState() {
    super.initState();
    AiRequestForeground.onOpen = _aiTaskRoutes.open;
    _sourceLinks.attach();
    _appearanceLifecycle = AppLifecycleListener(onResume: _refreshAccent);
  }

  late final AppLifecycleListener _appearanceLifecycle;
  void _refreshAccent() {
    unawaited(AppearancePreferences.instance.refreshSystemAccent());
  }

  final _aiTaskRoutes = AiTaskRoutes();

  Future<void> _initializeData() async {
    await (widget.initializer ?? _initializeLocalData)();
    if (!_localDataReady.isCompleted) _localDataReady.complete();
  }

  Future<RecentListen?> _loadRecentListenWhenReady() async {
    // Keep the Navigator and playback owner mounted during startup/retries,
    // but read history only after the local stores have opened successfully.
    await _localDataReady.future;
    if (!mounted) return null;
    return loadRecentListen();
  }

  @override
  void dispose() {
    _sourceLinks.dispose();
    if (AiRequestForeground.onOpen == _aiTaskRoutes.open) {
      AiRequestForeground.onOpen = null;
    }
    if (!_localDataReady.isCompleted) _localDataReady.complete();
    BackendService.instance.cancelStartupTimeout();
    _appearanceLifecycle.dispose();
    _audioRoutes.dispose();
    _systemInsets.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeModeNotifier,
      builder: (context, mode, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: einkModeNotifier,
          builder: (context, eink, _) {
            return ValueListenableBuilder<bool>(
              valueListenable: oledModeNotifier,
              builder: (context, oled, _) {
                // 墨水屏强制浅色纯黑白：深色反白在墨水屏上残影最重。
                final effectiveMode = eink ? ThemeMode.light : mode;
                return ListenableBuilder(
                  listenable: Listenable.merge([
                    _styleStore,
                    AppearancePreferences.instance,
                    themeTransitionEnabledNotifier,
                    softwareGpuRenderingNotifier,
                    effectsMode,
                    lowRamDevice,
                    AppLocaleService.instance.preference,
                    AppLocaleService.instance.dictionaryRevision,
                  ]),
                  builder: (context, _) {
                    final lite = useLightEffects;
                    // Brightness changes have their own snapshot reveal. A
                    // seed change instead interpolates the live Material palette.
                    final seed =
                        _styleStore.value == AppThemeStyle.expressive &&
                            _styleStore.selectedId == null &&
                            !eink
                        ? AppTheme.expressiveSeed
                        : null;
                    final seedChanged =
                        seed != null &&
                        _lastExpressiveSeed != null &&
                        seed != _lastExpressiveSeed;
                    _lastExpressiveSeed = seed;
                    final transitions = themeTransitionEnabledNotifier.value;
                    final reduceMotion = WidgetsBinding
                        .instance
                        .platformDispatcher
                        .accessibilityFeatures
                        .disableAnimations;
                    final suppressThemeTween =
                        eink ||
                        _lastMaterialEink ||
                        lite ||
                        (seedChanged
                            ? !transitions || reduceMotion
                            : transitions);
                    _lastMaterialEink = eink;
                    return MaterialApp(
                      navigatorKey: _navigatorKey,
                      navigatorObservers: [
                        _audioRoutes,
                        _aiTaskRoutes,
                        if (isWindowsDesktop) _desktopRoutes,
                        if (isAndroidPlatform) _androidBack,
                      ],
                      builder: (context, child) {
                        final palette = HomePalette.of(context);
                        final playback = AudioPlaybackScope(
                          key: _audioScopeKey,
                          navigatorKey: _navigatorKey,
                          recentListen: _loadRecentListenWhenReady,
                          child: TabletLayout(
                            preference: TabletPreferences.instance.enabled,
                            child: child ?? const SizedBox.shrink(),
                          ),
                        );
                        // One live presentation scope above the root Navigator,
                        // so pushed routes, nested Navigators and every Overlay
                        // entry read the same discrete style. It is installed in
                        // the builder (not in a page) on purpose; see
                        // [AppUiScope].
                        // Keep a stable bottom navigation-bar floor above the
                        // Navigator and root Overlay so bottom bars never jump
                        // when immersive pages hide/restore system bars. Placed
                        // inside the softwareGpu MediaQuery so disableAnimations
                        // is preserved.
                        Widget app = StableSystemInsetsScope(
                          controller: _systemInsets,
                          child: LiquidThemeReveal(
                            brightness: Theme.of(context).brightness,
                            enabled:
                                themeTransitionEnabledNotifier.value && !lite,
                            eink: eink,
                            child: AppUiScope(
                              store: _styleStore,
                              child: AnnotatedRegion<SystemUiOverlayStyle>(
                                // Routes without an AppBar need a live fallback above
                                // the Navigator; the covered root route cannot paint
                                // its style. Reader/video annotations still override
                                // this default.
                                value:
                                    (palette.dark
                                            ? SystemUiOverlayStyle.light
                                            : SystemUiOverlayStyle.dark)
                                        .copyWith(
                                          statusBarColor: palette.canvas,
                                          systemNavigationBarColor:
                                              palette.canvas,
                                          systemNavigationBarDividerColor:
                                              palette.canvas,
                                          systemNavigationBarIconBrightness:
                                              palette.dark
                                              ? Brightness.light
                                              : Brightness.dark,
                                        ),
                                child: AudioFloatingRouteScope(
                                  routes: _audioRoutes,
                                  child: isMediaDesktop
                                      ? DesktopAppFrame(
                                          windowsChrome: isWindowsDesktop,
                                          child: playback,
                                        )
                                      : playback,
                                ),
                              ),
                            ),
                          ),
                        );
                        app = EffectMediaQuery(
                          textScaler: AppearancePreferences.instance.textScaler(
                            MediaQuery.textScalerOf(context),
                          ),
                          disableAnimations:
                              eink ||
                              lite ||
                              MediaQuery.disableAnimationsOf(context),
                          child: PerformanceScope(
                            preferences: appearanceEffects(
                              lite,
                              AppearancePreferences.instance.material,
                            ),
                            explicitReduceMotion:
                                eink ||
                                lite ||
                                MediaQuery.disableAnimationsOf(context),
                            child: app,
                          ),
                        );
                        return AppLockGate(
                          child: BookCoverScope(
                            notifier: BookCoverPreferences.instance,
                            child: app,
                          ),
                        );
                      },
                      onGenerateTitle: (context) =>
                          AppLocalizations.of(context).appTitle,
                      debugShowCheckedModeBanner: false,
                      // OLED 纯黑只在深色下生效（浅色时 createTheme 直接忽略）。
                      theme: _theme(
                        Brightness.light,
                        eink: eink,
                        oled: oled,
                        style: _styleStore.value,
                      ),
                      darkTheme: _theme(
                        Brightness.dark,
                        eink: eink,
                        oled: oled,
                        style: _styleStore.value,
                      ),
                      themeMode: effectiveMode,
                      themeAnimationDuration: suppressThemeTween
                          ? Duration.zero
                          : seedChanged
                          ? ExpressiveSpring.duration
                          : kThemeAnimationDuration,
                      themeAnimationCurve: seedChanged
                          ? Curves.easeOutCubic
                          : Curves.linear,
                      locale: AppLocaleService.instance.materialLocale,
                      supportedLocales: AppLocalizations.supportedLocales,
                      localeResolutionCallback: AppLocaleService.resolveLocale,
                      localizationsDelegates: const [
                        AppLocalizations.delegate,
                        ...GlobalMaterialLocalizations.delegates,
                      ],
                      // A cold-start source link still opens the normal shell.
                      // The observer offers the preview after the stores open.
                      onGenerateInitialRoutes:
                          LegadoImportLinks.handles(
                            WidgetsBinding
                                .instance
                                .platformDispatcher
                                .defaultRouteName,
                          )
                          ? (_) => [
                              MaterialPageRoute<void>(
                                settings: const RouteSettings(name: '/'),
                                builder: _buildHome,
                              ),
                            ]
                          : null,
                      routes: {'/': _buildHome},
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildHome(BuildContext context) => AndroidBackGuard(
    controller: _androidBack,
    child: AppBootstrap(
      backendStarter: widget.backendStarter ?? BackendService.instance.start,
      initializer: _initializeData,
      child: RootShell(
        backendStarter: widget.backendStarter,
        takeReturnedInstall: Platform.isAndroid
            ? AndroidUpdatePlatform.takeReturnedInstall
            : null,
      ),
    ),
  );

  ThemeData _theme(
    Brightness brightness, {
    bool eink = false,
    bool oled = false,
    AppThemeStyle style = AppThemeStyle.archive,
  }) => AppearancePreferences.instance.applyFont(
    AppTheme.createTheme(
      brightness,
      einkMode: eink,
      oledMode: oled,
      style: style,
      package: _styleStore.selectedPackage,
    ),
  );
}

/// Opens local data before any page can access LibraryStore's boxes. Failed
/// initialization is retryable without clearing or replacing the user's data.
/// See .agents/notes/implemented/bug-fix/2026-09-17-reviewed-runtime-boundaries.md.
///
/// When [backendStarter] is provided, the backend starts concurrently with
/// local-data init instead of waiting for it (the two chains are independent:
/// the backend only needs the asset bundle + app dir, never Hive/SharedPrefs
/// stores). The backend future is deliberately NOT awaited here: RootShell
/// awaits the same shared future (BackendService.start is idempotent) and
/// owns backend-error UI. When null (widget tests), no backend starts here.
class AppBootstrap extends StatefulWidget {
  final Widget child;
  final Future<void> Function()? initializer;
  final Future<void> Function()? backendStarter;

  const AppBootstrap({
    super.key,
    required this.child,
    this.initializer,
    this.backendStarter,
  });

  @override
  State<AppBootstrap> createState() => _AppBootstrapState();
}

class _AppBootstrapState extends State<AppBootstrap> {
  bool _initializing = false;
  bool _ready = false;
  bool _failed = false;
  StartupStage? _failedStage;
  String _failureDiagnostics = '';
  Future<void>? _backendFuture;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    if (_initializing || _ready) return;
    RootBackCoordinator.maybeOf(context)?.resetExit();
    setState(() {
      _initializing = true;
      _failed = false;
    });
    // Start the backend before awaiting local data (see class doc): the
    // two chains run concurrently; a retry must not start it twice.
    _backendFuture ??= widget.backendStarter?.call();
    // Attach a no-op error handler so a backend failure is never reported
    // as an unhandled async error if RootShell never mounts to await the
    // same future (e.g. local-data init keeps failing). RootShell awaiting
    // the original future still observes the error.
    unawaited(_backendFuture?.then<void>((_) {}, onError: (_) {}));
    try {
      await (widget.initializer ?? _initializeLocalData)();
      if (mounted) {
        RootBackCoordinator.maybeOf(context)?.resetExit();
        setState(() => _ready = true);
        if (isWindowsDesktop) unawaited(_offerWindowsDiagnostics());
        final warning = WindowsHiveDataMigration.takePendingUserWarning();
        if (warning != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              SnackBar(
                content: Text(warning),
                duration: const Duration(seconds: 10),
              ),
            );
          });
        }
      }
    } catch (error, stack) {
      final failure = error is StartupFailure ? error : null;
      AppLog.e(
        'startup',
        '本地数据初始化失败，阶段：${failure?.stage.label ?? '未知'}',
        error: failure?.cause ?? error,
        stack: stack,
      );
      if (mounted) {
        RootBackCoordinator.maybeOf(context)?.resetExit();
        setState(() {
          _failed = true;
          _failedStage = failure?.stage;
          _failureDiagnostics = formatLogLines(
            AppLog.instance.entries
                .where((entry) => entry.tag == 'startup' || entry.tag == 'keys')
                .toList()
                .reversed
                .take(20)
                .toList(),
          );
        });
      }
    } finally {
      _initializing = false;
    }
  }

  void _retry() {
    if (_initializing || _ready) return;
    SecureKeyProvider.instance.retryFailedLoads();
    _initialize();
  }

  Future<void> _offerWindowsDiagnostics() async {
    if (!await AppLog.instance.takeWindowsExitNotice()) return;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: const Text('上次未正常退出。可导出日志与设备环境到本机，分享前请检查内容。'),
        duration: const Duration(seconds: 12),
        showCloseIcon: true,
        persist: false,
        action: SnackBarAction(
          label: '查看日志',
          onPressed: () {
            if (!mounted) return;
            Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const LogViewerPage()),
            );
          },
        ),
      ),
    );
  }

  Future<void> _copyDiagnostics() async {
    try {
      await Clipboard.setData(ClipboardData(text: _failureDiagnostics));
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已复制诊断，请粘贴到问题反馈中')));
    } on PlatformException {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('复制失败，请重试或长按下方日志复制')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) return widget.child;
    if (_failed) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.triangle_alert,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    const SizedBox(height: 16),
                    const Text('无法读取本地数据'),
                    const SizedBox(height: 8),
                    Text(
                      _failedStage?.hint ?? '本地数据初始化失败，请重试；若仍失败，请提供应用日志。',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 12,
                      alignment: WrapAlignment.center,
                      children: [
                        OutlinedButton(
                          onPressed: _retry,
                          child: const Text('重试'),
                        ),
                        TextButton(
                          onPressed: _copyDiagnostics,
                          child: const Text('复制诊断'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Text('诊断日志（可长按复制）'),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      height: 240,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: SingleChildScrollView(
                        primary: false,
                        child: SelectableText(
                          _failureDiagnostics,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                          ),
                        ),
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
    // 成功路径不再整屏「转圈 + 文案」：本地数据就绪前用首页骨架占住版式。
    // 骨架屏的价值正是让真卡片落位时不跳，而一句「正在读取本地数据…」配
    // 转圈只会让人读成应用卡住。提示语留给失败路径——那一屏必须说清
    // 「没读到」并给出重试（#318）。
    return Scaffold(
      body: SafeArea(
        child: Semantics(
          // 骨架是纯形状，读屏用户拿不到任何加载提示：旧实现有一句
          // 「正在读取本地数据…」，这里把它降级成无障碍标签——文案不再占屏，
          // 但状态仍然说得出。
          label: '正在读取本地数据…',
          liveRegion: true,
          child: ExcludeSemantics(
            child: CustomScrollView(
              // 滚动物理跟真实首页一致，否则骨架 → 首页时手感会变一次。
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                SliverToBoxAdapter(
                  // 骨架自带的脉动保留：它在说「还在加载」，而不是界面卡住。
                  //
                  // 代价是「本地数据未就绪」态没有静止的一帧——测试里不能靠
                  // `pumpAndSettle()` 等它停下来（会卡到超时），要用有界推进
                  // 推到目标出现为止（见 test/support/pump_until.dart 的
                  // pumpUntilFound）。
                  child: AppStyleTokens.of(context).isClassic
                      ? const ClassicHomeSkeleton(
                          loadingStatus: '正在准备首页…',
                          showLoadingStatus: true,
                        )
                      : const HomeSkeleton(
                          loadingStatus: '正在准备首页…',
                          showLoadingStatus: true,
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class RootShell extends StatefulWidget {
  final Future<void> Function()? backendStarter;
  final Future<AndroidReturnedInstall?> Function()? takeReturnedInstall;

  @visibleForTesting
  final Future<bool> Function(BuildContext context)? autoOpenLastReadLauncher;

  const RootShell({
    super.key,
    this.backendStarter,
    this.takeReturnedInstall,
    this.autoOpenLastReadLauncher,
  });

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> with TickerProviderStateMixin {
  late int _index = StartupPreferences.instance.resolveDefaultPage().tabIndex;
  bool _startupNoticesScheduled = false;
  late final Future<bool> _startupHandled;
  AndroidReturnedInstall? _pendingInstall;
  AppLifecycleListener? _installListener;
  RootBackCoordinatorController? _backCoordinator;

  bool _switchingTabs() => _premount != null || _pageMotion.isAnimating;

  /// 页面滑动过渡动画：dock 点击 / 拖动松手 / 页面回调统一经 [_selectTab]
  /// 驱动。始终让新旧两页沿同一条折线交接。首次访问通常先在静止帧挂载，再启动滑动；
  /// 短剧首帧直接显示，避免在屏外启动视频流。
  late final AnimationController _pageMotion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  )..value = 1;

  /// 跨多个标签只绘制离开页和目标页，不途经中间的视频流或未挂载的空页。
  List<int> _tabs = ShellLayoutStore.instance.value.visibleIds(
    DramaFeaturePreferences.visible,
  );
  // 每次选择只记录当前可见的页和新目标的起点，单位为页宽。
  Map<int, double> _foldOrigins = const {};
  double _foldDistance = 0;

  /// 首次访问延迟挂载的目标页：静止帧里先挂载（不 Offstage 但 Transform
  /// 放在屏外），挂载帧结束后清除并启动滑动。
  int? _premount;
  int? _previousTab;
  // A style or system motion change can replace the transition wrapper.
  // Keep the existing page, including its scroll and playback controllers.
  final _tabContentKeys = List.generate(4, (_) => GlobalKey());
  final _rootTabContentKey = GlobalKey();
  MiuixLayerBackdrop? _miuixBackdrop;

  Widget _tabTransition({
    required int tab,
    required bool fade,
    required double width,
    required double position,
    required Widget child,
  }) {
    if (!fade) {
      return FoldedPage(width: width, position: position, child: child);
    }
    final active = tab == _index;
    // FadeThroughTransition 的前 6/20 只淡出旧页，透明的新页也要禁用点击。
    const fadeOutEnd = 6 / 20;
    return IgnorePointer(
      ignoring: !active || _pageMotion.value <= fadeOutEnd,
      child: FadeThroughTransition(
        fillColor: Colors.transparent,
        animation: active
            ? _pageMotion
            : tab == _premount
            ? kAlwaysDismissedAnimation
            : kAlwaysCompleteAnimation,
        secondaryAnimation: !active && tab == _previousTab
            ? _pageMotion
            : kAlwaysDismissedAnimation,
        child: child,
      ),
    );
  }

  /// 预挂载世代令牌：每次实际切换自增，使待执行的预挂载 post-frame 回调
  /// 失效——同帧多次选择时只有最新一次生效，过期回调不得覆盖 _index。
  int _premountGeneration = 0;

  /// 预热只负责挂载。用户真正访问后，书架才可以出现在跨页动画中。
  late final Set<int> _visitedTabs = {_index};
  bool _shelfPrewarmed = false;
  Timer? _shelfWarmup;

  bool _isTabMounted(int index) =>
      _visitedTabs.contains(index) ||
      (_shelfPrewarmed && index == ShellTab.shelf.id);

  /// 页面 widget 缓存：避免 AnimatedBuilder 每帧重建 widget 对象。
  /// State 由框架保活，缓存的 widget 只是配置描述，不影响主题等
  /// inherited 依赖的正常更新。
  final Map<int, Widget> _tabCache = {};

  /// 首页 feed 的滚动控制器，由壳层持有以便底部栏触发回顶部。
  final ScrollController _homeScroll = ScrollController();

  bool _libraryEditing = false;

  void _onLibraryEditingChanged(bool editing) {
    if (!editing) _dockAutoHide.reveal();
    setState(() => _libraryEditing = editing);
  }

  /// 底栏滚动自动隐藏状态（对齐 PiliPlus）：body 的用户拖动驱动，
  /// bottomNavigationBar 经 [DockAutoHideSlide] 滑入滑出，切 tab 强制露出。
  ///
  /// 这套接线在 `331c58e0`（PR #429 整合）里整段丢失过，widget 与
  /// dock_auto_hide_test 一直留着、三条壳层用例却被改成了「底栏常驻」
  /// 守卫（#385/#386 也一直开着），于是按“合并事故”恢复。
  ///
  /// 短路探针：
  /// - 桌面平台：Flutter 会把 PointerScrollEvent 转成
  ///   UserScrollNotification，鼠标滚轮每格都让 dock 抖一下；PiliPlus 只有
  ///   Android/iOS，滚轮语义不同，直接禁用。
  /// - 墨水屏：局部刷新代价高，dock 显隐跳变会看到明显残影，完全禁用。
  final DockAutoHide _dockAutoHide = DockAutoHide(
    disabledProbe: () =>
        !ShellLayoutStore.instance.value.autoHide ||
        isWindowsDesktop ||
        isLinuxDesktop ||
        isMacOSDesktop ||
        einkModeNotifier.value,
  );

  /// 盖在 RootShell 之上的路由的动画监听：子路由 pop 回 RootShell 时把
  /// dock 强制露出（对齐 PiliPlus 的 didPopNext）。
  /// 约定与 [VideoPlayerChrome] 一致：不引入全局 RouteObserver，而是订阅
  /// 本页的 secondaryAnimation，测试里裸 MaterialApp 也能生效。
  late final DockRouteReveal _dockReveal = DockRouteReveal(_dockAutoHide);

  /// 上一次「重复点击底部首页 tab」的时间，用于 800ms 防抖。
  ///
  /// 官方对重复点击用 `throttleFirst(800L, MILLISECONDS)`
  /// （BookshelfVideoMultiTabFragment.java:101）。
  DateTime? _lastHomeTabRepeatAt;

  /// 底部 tab 被选中。重复点当前 tab 时回到首页顶部。
  ///
  /// 官方把它放在底部栏而不是页内：`onBottomTabRepeatClick()` 转发到当前
  /// fragment，最终是 `scrollToPosition(0)`（BookshelfVideoTabFragment.java:247）。
  /// 首页头部是普通 sliver（不是折叠 AppBar），把 offset 归零即等价，吸顶的
  /// 分类栏会自己重新吸住。
  void _selectTab(int index) {
    if (!_tabs.contains(index)) return;
    _backCoordinator?.resetExit();
    if (index == _index && _premount != null) {
      ++_premountGeneration;
      setState(() => _premount = null);
      shellVisibleTab.value = index;
      return;
    }
    // 切 tab 是「回到入口」的明确动作：dock 收起时用户够不到它，必须在
    // 这类操作里无条件露出（与 DockAutoHide.reveal 的约定一致）。
    _dockAutoHide.reveal();
    if (index != _index) {
      FrameStats.mark('shell tab $index');
      final firstDrama =
          index == ShellTab.drama.id && !_visitedTabs.contains(index);
      if (firstDrama) {
        AppLog.i(
          'drama-tab',
          '首次切入 from=$_index pending=$_premount '
              'syncBusy=${MultiDeviceSyncService.instance.busy}',
        );
      }
      // 先广播可见性：页面据此暂停/恢复播放器与定时器，不靠 TickerMode 翻转
      // 触发整页重建。
      shellVisibleTab.value = index;
      // 任何实际切换都使待执行的预挂载回调失效，防止过期回调覆盖新选择。
      final generation = ++_premountGeneration;
      if (firstDrama || _isTabMounted(index) || !AppMotion.enabled(context)) {
        // 首次进入短剧时，让底栏、可见页与播放器在同一帧选中目标。
        // 即使同步期间导航配置刷新，也无需等待预挂载回调提交选择。
        final from = _index;
        setState(() {
          _previousTab = _index;
          _index = index;
          _premount = null;
          _visitedTabs.add(index);
        });
        if (firstDrama) {
          _snapToSelectedTab();
        } else {
          _startPageMotion(from);
        }
        return;
      }
      // 首次访问：先在静止帧把目标页挂载完（不 Offstage 但 Transform
      // 放在屏外，页面还停在旧 tab、dock 高亮未动），挂载帧结束后再
      // 同步启动页面滑动与 dock 弹簧。页面构建的开销发生在动画开始前
      // 而不是滑动中段，dock 高亮不会被冻结在中途项上再跳变。
      setState(() {
        _visitedTabs.add(index);
        _premount = index;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || generation != _premountGeneration) return;
        final from = _index;
        setState(() {
          _previousTab = _index;
          _index = index;
          _premount = null;
        });
        _startPageMotion(from);
      });
      return;
    }
    if (index != 0) return; // 只有首页有 feed 需要回顶
    final now = DateTime.now();
    final last = _lastHomeTabRepeatAt;
    if (last != null && now.difference(last).inMilliseconds < 800) return;
    _lastHomeTabRepeatAt = now;
    if (!_homeScroll.hasClients) return;
    // 官方是瞬间跳转（scrollToPosition(0)），没有动画。
    _homeScroll.jumpTo(_homeScroll.position.minScrollExtent);
  }

  // Linux/macOS 使用底栏。只记录已提交的选择，包括首次进入短剧时的直接切换。
  void _recordDesktopSelection() {
    if (isMediaDesktop && !isWindowsDesktop) desktopTab.value = _index;
  }

  void _snapToSelectedTab() {
    _recordDesktopSelection();
    _foldOrigins = const {};
    _foldDistance = 0;
    _pageMotion.value = 1;
  }

  double get _foldTravel =>
      _foldDistance * Curves.easeOutCubic.transform(_pageMotion.value);

  void _startPageMotion(int from) {
    if (!AppMotion.enabled(context)) {
      _snapToSelectedTab();
      return;
    }
    // 连点时保留折线两侧的位置。原路返回直接用可见页的坐标，
    // 点第三页则从对应一侧接上，前一页移出屏幕后新页才会进入。
    final origins = <int, double>{};
    if (_pageMotion.isAnimating) {
      final travel = _foldTravel;
      for (final page in _foldOrigins.entries) {
        final position = page.value - travel;
        if (position.abs() < 1) origins[page.key] = position;
      }
    }
    if (origins.isEmpty) origins[from] = 0;
    origins[_index] ??= _tabs.indexOf(_index) > _tabs.indexOf(from)
        ? origins.values.reduce(math.max) + 1
        : origins.values.reduce(math.min) - 1;
    _foldOrigins = origins;
    _foldDistance = origins[_index]!;
    if (_foldDistance == 0) {
      _snapToSelectedTab();
      return;
    }
    _recordDesktopSelection();
    _pageMotion.forward(from: 0);
  }

  Widget _foldedTab(
    int index,
    double width,
    double? gap,
    double? travel,
    bool fade,
  ) {
    final start = travel == null
        ? (index == _index ? 0.0 : null)
        : _foldOrigins[index];
    final position = start == null ? 1.0 : start - (travel ?? 0);
    // At the hinge the incoming page needs its first layout immediately.
    // A third tab beyond it stays hidden until it reaches the viewport.
    final outside = index == _index ? position.abs() > 1 : position.abs() >= 1;
    return KeyedSubtree(
      key: ValueKey('root-tab-$index'),
      child: Offstage(
        key: ValueKey('root-tab-offstage-$index'),
        offstage:
            index != _premount &&
            (fade
                ? index != _index && (travel == null || index != _previousTab)
                : outside),
        child: _tabTransition(
          tab: index,
          fade: fade,
          width: width,
          position: position,
          // 翻页时只变换已缓存的图层，视频和定时器只在选中页运行。
          child: RepaintBoundary(
            key: _tabContentKeys[index],
            child: TickerMode(
              enabled: index == _index,
              child: ShellDockSpacing(gap: gap, child: _tabChild(index)),
            ),
          ),
        ),
      ),
    );
  }

  void _browse() {
    if (!_tabs.contains(ShellTab.home.id)) {
      unawaited(openBookSourceSearch(context));
    } else if (isWindowsDesktop) {
      desktopTab.value = ShellTab.home.id;
    } else {
      _selectTab(ShellTab.home.id);
    }
  }

  Widget _tabChild(int index) =>
      _tabCache.putIfAbsent(index, () => _buildTabChild(index));

  Widget _buildTabChild(int index) {
    switch (index) {
      case 0:
        return HomePage(
          scrollController: _homeScroll,
          cueLoader: ApiClient.instance.searchCue,
        );
      case 1:
        // iOS 首版没有原生播放器实现：把短剧页换成「暂不支持」占位，
        // 避免进入播放页时触发缺失的 fqapp/native_player 通道。
        return supportsVideoPlayback
            ? const PluginDramaTabPage()
            : const UnsupportedFeaturePage(
                icon: LucideIcons.clapperboard,
                title: '短剧暂不支持',
                description: '当前平台没有内置视频播放器。搜书、书架和阅读可以正常使用。',
              );
      case 2:
        // 空书架上的「去书城找书」切回首页 tab；收藏空态的「找短剧」
        // 切到短剧 tab。
        return LibraryPage(
          shellTransition: isAndroidPlatform ? _pageMotion.view : null,
          prepareLocalRecords: shellVisibleTab.value != ShellTab.shelf.id,
          onEditingChanged: _onLibraryEditingChanged,
          onBrowse: _browse,
          onFindDrama: _tabs.contains(ShellTab.drama.id)
              ? () => _selectTab(1)
              : null,
        );
      default:
        return const MinePage();
    }
  }

  String? _backendError;

  late final DramaReminder _dramaReminder;
  @override
  void initState() {
    super.initState();
    _dramaReminder = DramaReminder(context);
    // 短剧频道在推荐（视频流）与浅色页之间切换时，悬浮 dock 和系统导航栏
    // 要跟着换肤，所以停在壳层的 build 里监听。
    dramaLightPageNotifier.addListener(_onDramaChromeChanged);
    PluginManager.instance.addListener(_onDramaChromeChanged);
    LegadoSourceStore.instance.addListener(_onDramaChromeChanged);
    // 墨水屏切换后重建壳层:部分子组件据此降级动效。
    einkModeNotifier.addListener(_onEinkModeChanged);
    // 初始可见页：页面据此决定是否暂停播放器/定时器。
    if (isMediaDesktop) {
      desktopTab.reset(_index);
    }
    shellVisibleTab.value = _index;
    DramaFeaturePreferences.visibility.addListener(_onNavigationChanged);
    ShellLayoutStore.instance.addListener(_onNavigationChanged);
    if (isMediaDesktop) desktopTab.addListener(_desktopSelectionChanged);
    _startupHandled = _prepareStartupNavigation();
    _startBackend();
    _scheduleShelfWarmup();
  }

  // 首次点击书架才挂载，会把初始化和本地记录排序都挤到动画开始前。
  // 首页首帧后只准备一次，已经开始导航或正在滚动时沿用原来的按需挂载。
  void _scheduleShelfWarmup() {
    if (!isAndroidPlatform ||
        _index != ShellTab.home.id ||
        StartupPreferences.instance.autoOpenLastRead.value) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _premountGeneration != 0) return;
      _shelfWarmup = Timer(const Duration(milliseconds: 650), () {
        if (!mounted ||
            _backendError != null ||
            _premountGeneration != 0 ||
            _index != ShellTab.home.id ||
            !_tabs.contains(ShellTab.shelf.id) ||
            einkModeNotifier.value ||
            MediaQuery.disableAnimationsOf(context) ||
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed ||
            ModalRoute.isCurrentOf(context) != true ||
            _homeScroll.positions.any((p) => p.isScrollingNotifier.value) ||
            !LibraryStore.instance.isInitialized ||
            !ShelfStore.instance.isReady) {
          return;
        }
        setState(() => _shelfPrewarmed = true);
      });
    });
  }

  // Android may restart the activity after the user grants permission. Give
  // that one-shot result priority over auto-reading and optional notices,
  // independently of whether the local backend manages to start.
  Future<bool> _prepareStartupNavigation() async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return false;
    final take = widget.takeReturnedInstall;
    if (take != null) {
      final install = await take();
      if (!mounted) return false;
      if (install != null) {
        _pendingInstall = install;
        _presentPendingInstall(immediate: true);
        return true;
      }
    }
    // After an in-app upgrade, offer the verified changelog once before
    // restoring the reader. Never stack another update prompt on top of it.
    final shown = Platform.isAndroid && await showInstalledUpdate(context);
    if (!mounted) return shown;
    if (StartupPreferences.instance.autoOpenLastRead.value &&
        _backendError == null &&
        ModalRoute.of(context)?.isCurrent == true) {
      unawaited((widget.autoOpenLastReadLauncher ?? openLastReadBook)(context));
    }
    return shown;
  }

  void _presentPendingInstall({bool immediate = false}) {
    final install = _pendingInstall;
    if (!mounted || install == null) return;
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      _installListener ??= AppLifecycleListener(
        onResume: _presentPendingInstall,
      );
      return;
    }
    // ModalRoute.of subscribes to isCurrent changes. If a page was opened
    // during the native call, didChangeDependencies retries when it is popped.
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _pendingInstall = null;
    _installListener?.dispose();
    _installListener = null;
    // Returning from an unrelated page or background session may be much
    // later. Keep the file, but require a fresh tap before opening the installer.
    unawaited(
      showAndroidUpdate(
        context,
        returnedInstall: install,
        autoInstall: immediate,
      ),
    );
  }

  void _onDramaChromeChanged() {
    if (mounted) setState(() {});
  }

  void _onEinkModeChanged() {
    // 墨水屏开启时 dock 必须常驻（见 _dockAutoHide 的 disabledProbe）：
    // 切換前若正处于收起态，不主动 reveal 就会永远停在屏幕外。
    if (einkModeNotifier.value) _dockAutoHide.reveal();
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_pageMotion.isAnimating && !AppMotion.enabled(context)) {
      _snapToSelectedTab();
    }
    // 子路由（详情页等）pop 回 RootShell 时把 dock 强制露出：离开前 dock
    // 可能已被滚动手势收起，但用户直觉上认为「回到入口页 dock 应该可见」。
    _dockReveal.attach(context);
    final coordinator = RootBackCoordinator.maybeOf(context);
    if (_backCoordinator != coordinator) {
      _backCoordinator?.removeBlocker(_switchingTabs);
      _backCoordinator = coordinator;
      _backCoordinator?.addBlocker(_switchingTabs);
    }
    if (_pendingInstall != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _presentPendingInstall(),
      );
    }
  }

  /// 壳层 body 冒泡上来的用户拖动 → 底栏收起/露出。
  ///
  /// 横轴（频道 pager、卡片横排）由控制器忽略；平台与墨水屏的短路在
  /// disabledProbe 里。返回 false 让通知继续上冒，不影响既有消费者。
  bool _onShellUserScroll(UserScrollNotification notification) {
    _dockAutoHide.handleUserScroll(notification);
    return false;
  }

  void _desktopSelectionChanged() {
    if (isWindowsDesktop) {
      shellVisibleTab.value = desktopTab.value;
    } else if (_index != desktopTab.value) {
      _selectTab(desktopTab.value);
    }
  }

  void _onNavigationChanged() {
    if (!mounted) return;
    _backCoordinator?.resetExit();
    final tabs = ShellLayoutStore.instance.value.visibleIds(
      DramaFeaturePreferences.visible,
    );
    if (_index == ShellTab.drama.id ||
        tabs.contains(ShellTab.drama.id) != _tabs.contains(ShellTab.drama.id)) {
      AppLog.i(
        'drama-tab',
        '导航刷新 selected=$_index visible=${tabs.contains(ShellTab.drama.id)} '
            'syncBusy=${MultiDeviceSyncService.instance.busy}',
      );
    }
    _dockAutoHide.reveal();
    // Preserve the existing home fallback for the global drama/e-ink
    // switch. A user hiding a destination in Layout goes to the shelf.
    int fallback(int current) =>
        current == ShellTab.drama.id &&
            !DramaFeaturePreferences.visible &&
            tabs.contains(ShellTab.home.id)
        ? ShellTab.home.id
        : ShellTab.shelf.id;
    if (isWindowsDesktop &&
        desktopTab.value != StartupPage.immersive.tabIndex &&
        !tabs.contains(desktopTab.value)) {
      desktopTab.value = fallback(desktopTab.value);
    }
    setState(() {
      ++_premountGeneration;
      _premount = null;
      if (tabs.contains(1) != _tabs.contains(1)) _tabCache.remove(2);
      _tabs = tabs;
      if (!_tabs.contains(_index)) _index = fallback(_index);
      _visitedTabs.add(_index);
      // Preserve mounted pages on reorder. Disabling the feature must
      // release the video player, even when the tab was already hidden.
      if (!DramaFeaturePreferences.visible) {
        _visitedTabs.remove(1);
        _tabCache.remove(1);
      }
      _snapToSelectedTab();
      shellVisibleTab.value = isWindowsDesktop ? desktopTab.value : _index;
    });
  }

  Future<void> _startBackend() async {
    _backCoordinator?.resetExit();
    setState(() {
      _backendError = null;
    });
    try {
      await (widget.backendStarter ?? BackendService.instance.start)();
      if (WindowsPortableProfile.enabled) {
        await WidgetsBinding.instance.endOfFrame;
        await WidgetsBinding.instance.waitUntilFirstFrameRasterized;
        if (!mounted ||
            !BackendService.instance.isRunning ||
            !LibraryStore.instance.isInitialized ||
            !ShelfStore.instance.isReady) {
          throw StateError('便携版启动检查未完成');
        }
        WindowsPortableProfile.current.confirm();
      }
      // 成功路径不再有整屏闸门，界面不需要为此重建；只有失败才要换屏。
      if (mounted) unawaited(_showStartupNotices());
    } catch (e) {
      if (mounted) {
        _backCoordinator?.resetExit();
        setState(() {
          _backendError = devicePoolHint(e) ?? '$e';
        });
      }
    }
  }

  Future<void> _showStartupNotices() async {
    if (_startupNoticesScheduled) return;
    _startupNoticesScheduled = true;
    if (await _startupHandled || !mounted) return;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    final legacy = await LegacyUiNotice.shouldShow();
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (!legacy) {
      if (isAndroidPlatform) {
        await showAndroidUpdate(context, startup: true);
      }
      return;
    }
    // Mark before showing: if the process is killed while the dialog is on
    // screen, the next launch must not show it again.
    await LegacyUiNotice.markSeen();
    if (!mounted) return;
    final goToTheme = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('界面UI已升级'),
        content: const Text('新版默认使用档案界面。想继续使用经典界面，可以到「设置 → 主题」切换。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('知道了'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('去设置'),
          ),
        ],
      ),
    );
    if (!mounted || goToTheme != true) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const ThemePage()));
  }

  Future<void> _resetProxyAndRetry() async {
    _backCoordinator?.resetExit();
    setState(() => _backendError = null);
    try {
      await NetworkProxyPreferences.instance.save(const NetworkProxyConfig());
      if (mounted) await _startBackend();
    } catch (_) {
      if (mounted) setState(() => _backendError = '代理配置保存失败，请重试。');
    }
  }

  @override
  void dispose() {
    _shelfWarmup?.cancel();
    _installListener?.dispose();
    _dramaReminder.dispose();
    dramaLightPageNotifier.removeListener(_onDramaChromeChanged);
    PluginManager.instance.removeListener(_onDramaChromeChanged);
    LegadoSourceStore.instance.removeListener(_onDramaChromeChanged);
    einkModeNotifier.removeListener(_onEinkModeChanged);
    DramaFeaturePreferences.visibility.removeListener(_onNavigationChanged);
    ShellLayoutStore.instance.removeListener(_onNavigationChanged);
    desktopTab.removeListener(_desktopSelectionChanged);
    _backCoordinator?.removeBlocker(_switchingTabs);
    _dockReveal.detach();
    _homeScroll.dispose();
    _dockAutoHide.dispose();
    _pageMotion.dispose();
    _miuixBackdrop?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 后端起不来时保留整屏错误页：原因、重试与服务面板入口都必须在。
    // 本地服务没起来时用户仍要能进离线阅读、查服务面板、或重置代理再试
    // （#318 只动成功路径的等待提示）。
    if (_backendError != null) return _backendFailureView(context);
    // 成功路径不再整屏遮罩：壳层与首页立刻出现，本地服务在后台静默启动，
    // 等待反馈交给首页自己的骨架。核心就绪后数据直接落位，用户无需重试
    // （传输层会把启动期间的请求排队到核心就绪为止）。
    if (isWindowsDesktop) {
      return ValueListenableBuilder<int>(
        valueListenable: desktopTab,
        builder: (context, index, _) {
          AudioFloatingRouteScope.configure(context, hidden: index == 1);
          return LazyIndexedStack(
            index: index,
            children: [
              HomePage(cueLoader: ApiClient.instance.searchCue),
              if (DramaFeaturePreferences.visible)
                const PluginDramaTabPage()
              else
                const SizedBox.shrink(),
              LibraryPage(
                onBrowse: _browse,
                onFindDrama: _tabs.contains(ShellTab.drama.id)
                    ? () => desktopTab.value = 1
                    : null,
              ),
              const MinePage(),
              const WindowsImmersivePage(),
            ],
          );
        },
      );
    }
    final tablet = TabletLayout.activeOf(context);
    final showDrama = DramaFeaturePreferences.visible;
    final layout = ShellLayoutStore.instance.value;
    AudioFloatingRouteScope.configure(
      context,
      hidden: _index == 1,
      bottomInset: tablet
          ? 0
          : (AudioFloatingRouteScope.read(context)?.defaultBottomInset ?? 72) +
                (layout.bottomInset ?? ShellDockSpacing.of(context)),
    );
    final palette = HomePalette.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fadeTabs = useExpressiveControls(context, palette);
    final isDramaTab = _index == 1;
    // 短剧的推荐频道压在全屏视频流上，dock 用深色玻璃；看剧/漫剧/最近/收藏
    // 是浅色页，dock 跟主题走，否则浅色外观下页面是奶白、dock 还是黑的。
    final dramaOnVideo =
        isDramaTab && usingDefaultBookSource && !dramaLightPageNotifier.value;
    // 系统导航栏（Android 底部系统自绘的那条）按当前画布取色。Flutter 的
    // light / dark 两套预设都把它写成纯黑底 + 白图标，浅色页面下会在最底部
    // 留一条突兀的黑带；短剧只有视频流（推荐）背后是视频，仍用黑。
    final lightSystemIcons = dramaOnVideo || isDark;
    final staticDock = shellDockStaticMaterial(overVideo: dramaOnVideo);
    final showBottomDock = !tablet && !(_index == 2 && _libraryEditing);
    final captureMiuixBackdrop =
        palette.isMiuix &&
        palette.custom == null &&
        showBottomDock &&
        !staticDock &&
        !einkModeNotifier.value &&
        !MediaQuery.highContrastOf(context) &&
        PerformanceScope.of(context).blur;
    if (captureMiuixBackdrop) {
      _miuixBackdrop ??= MiuixLayerBackdrop();
    }
    Widget tabContent = ClipRect(
      key: _rootTabContentKey,
      child: NotificationListener<UserScrollNotification>(
        onNotification: _onShellUserScroll,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final motion = AppMotion.enabled(context);
            final gap = tablet ? 0.0 : layout.bottomInset;
            return AnimatedBuilder(
              animation: _pageMotion,
              builder: (context, _) {
                final turning = motion && _pageMotion.isAnimating;
                final travel = turning ? _foldTravel : null;
                return Stack(
                  key: const ValueKey('root-page-stack'),
                  fit: StackFit.expand,
                  children: [
                    for (var i = 0; i < 4; i++)
                      if (_isTabMounted(i))
                        _foldedTab(i, width, gap, travel, fadeTabs),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
    if (captureMiuixBackdrop) {
      tabContent = MiuixLayerBackdropCapture(
        backdrop: _miuixBackdrop!,
        child: ColoredBox(
          color: dramaOnVideo ? Colors.black : palette.canvas,
          child: tabContent,
        ),
      );
    }
    return Scaffold(
      extendBody: true,
      // 状态栏图标亮度挂在壳层、按选中 tab 切换：短剧页是黑底视频流（官方
      // SeriesMallFragment 的透明顶栏直接压在 feed 上），深色图标在黑底上
      // 整条状态栏都看不见，必须浅色；其余三页浅色底用深色。样式放壳层而不是
      // 各页内部，是因为 IndexedStack 里未选中的页不参与绘制，页内
      // AnnotatedRegion 切走后会残留上一个页的样式。
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value:
            (lightSystemIcons
                    ? SystemUiOverlayStyle.light
                    : SystemUiOverlayStyle.dark)
                .copyWith(
                  // 状态栏显式铺成画布色：透明状态栏在 Android 10+ 会被系统
                  // 叠一层对比度黑纱，奶白画布会被压成灰带。短剧视频流仍透明。
                  statusBarColor: dramaOnVideo
                      ? Colors.transparent
                      : palette.canvas,
                  systemNavigationBarColor: dramaOnVideo
                      ? Colors.black
                      : (!tablet && palette.isMinimal
                            ? palette.surface
                            : palette.canvas),
                  systemNavigationBarDividerColor: dramaOnVideo
                      ? Colors.black
                      : (!tablet && palette.isMinimal
                            ? palette.surface
                            : palette.canvas),
                  systemNavigationBarIconBrightness: lightSystemIcons
                      ? Brightness.light
                      : Brightness.dark,
                ),
        // 底栏滚动自动隐藏（对齐 PiliPlus）：把用户拖动方向递送给控制器。
        // 弹层与上层路由不在本壳层子树、通知不会经过这里，不会被误触发。
        child: Row(
          children: [
            if (tablet)
              TabletNavigation(
                selected: _index,
                onSelected: _selectTab,
                showDrama: showDrama,
                layout: layout,
              ),
            Expanded(
              key: const ValueKey('root-tab-content'),
              child: tabContent,
            ),
          ],
        ),
      ),
      // 上游 Wenku8 GlassDock：胶囊、拖动预览和液态玻璃选中区；短剧视频流
      // 与 OLED 纯黑下改用同色静态底板，不对每帧变化的画面做实时折射。
      //
      // DockAutoHideSlide 把底栏包成“下滚收起 / 上滑露出”（PiliPlus 同参：
      // 500ms 强调三段曲线）。收起只平移不改变槽位高度（extendBody 下内容
      // 本来就画在 dock 下方），滚动位置与安全区都不因它变化。
      bottomNavigationBar: !showBottomDock
          ? null
          : DockAutoHideSlide(
              hide: _dockAutoHide,
              // 墨水屏已通过 disabledProbe 完全禁用收起；此处只保证进入 eink 时
              // reveal 回正的过渡零帧落位，不跑 500ms 残影。
              reduceMotion: einkModeNotifier.value || usesSoftwareGpuRendering,
              child: ShellDock(
                selectedIndex: _index,
                onSelected: _selectTab,
                overVideo: dramaOnVideo,
                staticMaterial: staticDock,
                miuixBackdrop: captureMiuixBackdrop ? _miuixBackdrop : null,
                showDrama: showDrama,
                layout: layout,
              ),
            ),
    );
  }

  /// 后端启动失败时的整屏错误页。
  ///
  /// 失败路径必须说清原因并留下重试与服务面板入口：本地服务没起来时，用户
  /// 仍要能进离线阅读、查服务面板、或重置代理后再试。成功路径不再显示这层
  /// 整屏提示（#318），所以这里是唯一还会整屏接管的地方。
  Widget _backendFailureView(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  LucideIcons.triangle_alert,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(height: 16),
                const Text('启动失败'),
                TextButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const CachedLibraryPage(),
                    ),
                  ),
                  icon: const Icon(LucideIcons.download),
                  label: const Text('离线阅读'),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    _backendError ?? '',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: Colors.red),
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: _startBackend,
                  child: const Text('重试'),
                ),
                TextButton.icon(
                  onPressed: () =>
                      Navigator.push(context, ApiServicePage.route()),
                  icon: const Icon(LucideIcons.settings),
                  label: const Text('服务面板'),
                ),
                TextButton.icon(
                  onPressed: () async {
                    await Navigator.push(
                      context,
                      ApiServicePage.route(openVpsConfig: true),
                    );
                    if (mounted && VpsFallbackPreferences.instance.isVpsReady) {
                      unawaited(_startBackend());
                    }
                  },
                  icon: const Icon(LucideIcons.server),
                  label: const Text('配置远程线路'),
                ),
                if (isWindowsDesktop || isLinuxDesktop)
                  TextButton(
                    onPressed: _resetProxyAndRetry,
                    child: Text(isLinuxDesktop ? '重置代理为默认连接并重试' : '重置代理为直连并重试'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
