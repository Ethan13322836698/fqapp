package com.fqapp.fqapp

import android.app.PictureInPictureParams
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Rect
import android.hardware.display.DisplayManager
import android.os.Build
import android.os.Bundle
import android.util.Rational
import android.view.Display
import android.view.KeyEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.FlutterShellArgs
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

class MainActivity : FlutterActivity() {
    override fun provideFlutterEngine(context: Context): FlutterEngine =
        PlaybackRuntimeHost.attach(this, context, getFlutterShellArgs().toArray())

    override fun shouldDestroyEngineWithHost(): Boolean = false

    private inline fun <reified T : FlutterPlugin> FlutterEngine.installOnce(create: () -> T) {
        if (!plugins.has(T::class.java)) plugins.add(create())
    }

    // 音量键翻页桥。Dart 侧在阅读页且开启“音量键翻页”时通过 setEnabled(true)
    // 通知原生拦截音量键，原生 dispatchKeyEvent 吃掉按键（系统音量不再变化）并通过
    // volumeKey 回调让 Dart 翻页。该方案在原生层拦截，不受 Flutter 生命周期
    // 过渡事件漏发导致的 HardwareKeyboard 派发丢失影响。
    private var volumeKeyEnabled = false
    private var pageVolumeKeys = true
    private var pageKeyLongPress = false
    private var previousPageKeys = emptySet<Int>()
    private var nextPageKeys = emptySet<Int>()
    private var volumeChannel: MethodChannel? = null
    private var appearanceChannel: MethodChannel? = null
    private var hapticsChannel: MethodChannel? = null
    private var screenCaptureProtectionChannel: MethodChannel? = null
    private var coreRestartChannel: MethodChannel? = null
    private var rendererChannel: MethodChannel? = null
    private var refreshRateChannel: MethodChannel? = null
    private var displayListener: DisplayManager.DisplayListener? = null
    private var pictureInPictureChannel: MethodChannel? = null
    private var pictureInPictureAutoEnter = false
    private var pictureInPictureParams: PictureInPictureParams? = null
    private var lastPictureInPictureUpdate: PictureInPictureUpdate? = null

    private data class PictureInPictureUpdate(
        val aspectRatio: Rational,
        val sourceRect: Rect?,
        val auto: Boolean,
    )

    /** Read by the AI foreground-service bridge; a FGS may only start while this is true. */
    internal var isResumed = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        updates?.restoreState(savedInstanceState)
        registerDisplayRefreshRateListener()
        requestHighRefreshRate()
        ScreenCaptureProtection.applyPersisted(
            window,
            getSharedPreferences(
                ScreenCaptureProtection.PREFERENCES_NAME,
                MODE_PRIVATE,
            ),
        )
    }

    // 向系统请求当前分辨率下最高刷新率的显示模式。仅设置本窗口偏好
    // （preferredDisplayModeId），不改系统设置、不改分辨率；系统仍可按
    // 省电/温控等策略把它压回更低刷新率。
    private fun requestHighRefreshRate() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            val currentDisplay = currentDisplayOrNull() ?: return
            val currentMode = currentDisplay.mode ?: return
            val modes = currentDisplay.supportedModes.map { mode ->
                DisplayRefreshRate.Mode(
                    id = mode.modeId,
                    width = mode.physicalWidth,
                    height = mode.physicalHeight,
                    refreshRate = mode.refreshRate.toDouble(),
                )
            }
            val targetId = DisplayRefreshRate.selectMode(modes, currentMode.modeId) ?: return
            val attributes = window.attributes
            if (attributes.preferredDisplayModeId == targetId) return
            attributes.preferredDisplayModeId = targetId
            window.attributes = attributes
        } catch (_: Throwable) {
            // 个别 ROM 的 Display/Mode 接口会抛异常；刷新率只是优化，失败保持系统默认。
        }
    }

    @Suppress("DEPRECATION")
    private fun currentDisplayOrNull(): Display? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) display else windowManager.defaultDisplay

    /** 当前默认显示器的实时刷新率（Hz）；拿不到返回 null。 */
    private fun currentRefreshRate(): Double? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return null
        return try {
            val rate = currentDisplayOrNull()?.refreshRate?.toDouble() ?: return null
            if (rate.isFinite() && rate > 0.0) rate else null
        } catch (_: Throwable) {
            null
        }
    }

    // Dart 的 Display.refreshRate 是引擎启动快照，后续模式变化（本窗口请求
    // 高刷生效、省电/温控降档、用户改系统设置）不会推到 Dart；这里把当前
    // 刷新率主动推给 FrameStats，让掉帧/预算口径跟着实际模式走。
    private fun notifyRefreshRateChanged() {
        val channel = refreshRateChannel ?: return
        val rate = currentRefreshRate() ?: return
        try {
            channel.invokeMethod("refreshRateChanged", rate)
        } catch (_: Throwable) {
            // 通道尚未就绪/引擎已销毁：Dart 侧下次 getRefreshRate 会再取。
        }
    }

    private fun registerDisplayRefreshRateListener() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            val manager = getSystemService(Context.DISPLAY_SERVICE) as? DisplayManager ?: return
            val listener = object : DisplayManager.DisplayListener {
                override fun onDisplayAdded(displayId: Int) {}

                override fun onDisplayRemoved(displayId: Int) {}

                override fun onDisplayChanged(displayId: Int) {
                    if (displayId == Display.DEFAULT_DISPLAY) notifyRefreshRateChanged()
                }
            }
            manager.registerDisplayListener(listener, null)
            displayListener = listener
        } catch (_: Throwable) {
            // 个别 ROM 的 DisplayManager 监听注册失败不影响主流程。
        }
    }

    override fun onDestroy() {
        logNavigation("destroy")
        displayListener?.let { listener ->
            try {
                (getSystemService(Context.DISPLAY_SERVICE) as? DisplayManager)
                    ?.unregisterDisplayListener(listener)
            } catch (_: Throwable) {
                // 忽略反注册失败。
            }
        }
        displayListener = null
        super.onDestroy()
        PlaybackRuntimeHost.release(this)
    }

    override fun getFlutterShellArgs(): FlutterShellArgs =
        super.getFlutterShellArgs().also {
            // Runs before the engine/FlutterLoader starts; configureFlutterEngine is
            // too late to select the process-wide rendering backend.
            RendererCompatibility.configure(this, it)
        }

    private var updateProgress: UpdateDownloadService.Bridge? = null
    private var updates: AndroidUpdate? = null

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        updates?.saveState(outState)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        updates?.onActivityResult(requestCode)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        updates = AndroidUpdate(this, flutterEngine.dartExecutor.binaryMessenger)
        updateProgress = UpdateDownloadService.Bridge(this, flutterEngine.dartExecutor.binaryMessenger)

        // Native ExoPlayer host for DRM short dramas (CENC streaming decrypt).
        flutterEngine.installOnce { NativePlayerPlugin() }
        flutterEngine.installOnce { ReaderDevicePlugin() }
        flutterEngine.installOnce { ComicRegionPlugin() }
        flutterEngine.installOnce { SystemInsetsPlugin() }
        flutterEngine.installOnce { ReaderCharacterPlugin() }
        flutterEngine.installOnce { ReaderEpubPlugin() }
        // 全屏播放用 WindowInsetsController 隐藏系统栏；immersiveSticky 在
        // target SDK 36 的 edge-to-edge 下已不生效（issue #176）。
        flutterEngine.installOnce { PlayerSystemUiPlugin() }
        flutterEngine.installOnce { SystemTtsPlugin() }
        flutterEngine.installOnce { OfflineTranscriptPlugin() }
        PlaybackRuntimeHost.installSleepShake(flutterEngine, applicationContext)
        flutterEngine.installOnce { SecureKeyPlugin() }
        flutterEngine.installOnce { LocalBookPickerPlugin() }
        flutterEngine.installOnce { LocalPdfRendererPlugin() }
        flutterEngine.installOnce { LibraryBackupPlugin() }
        flutterEngine.installOnce { SyncStoragePlugin() }
        flutterEngine.installOnce { CloudLoginPlugin() }
        flutterEngine.installOnce { CloudStoragePlugin() }
        flutterEngine.installOnce { FanqieAccountPlugin() }
        flutterEngine.installOnce { LegadoWebViewPlugin() }
        // 官方系统分享是 Intent.ACTION_SEND；没有可分享的应用时回 false。
        flutterEngine.installOnce { SharePlugin() }
        // 整本 TXT 导出：MediaStore.Downloads 或应用外部目录，见 DownloadsPlugin。
        flutterEngine.installOnce { DownloadsPlugin() }
        // 海信墨水屏整屏刷新（压残影）：反射调用厂商 EPD 接口。
        flutterEngine.installOnce { EinkRefreshPlugin() }
        // 小米澎湃 OS 公平运行内存：收 TRIM/KILL 广播，转发 Dart 处理后回系统。
        flutterEngine.installOnce { FairMemoryPlugin() }
        flutterEngine.installOnce { ApplicationExitInfoPlugin() }
        flutterEngine.installOnce { AiRequestPlugin() }
        flutterEngine.installOnce { LegadoCachePlugin() }
        // issue #466:bytevc2 分集转码(内置补丁 ffmpeg)的执行桥。
        flutterEngine.installOnce { Bytevc2TranscodePlugin() }
        flutterEngine.installOnce { LauncherIconPlugin() }
        // 系统主题字体：把当前默认 Typeface 的字体文件交给 Flutter 全局使用。
        flutterEngine.installOnce { SystemThemeFontPlugin() }

        appearanceChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fqapp/appearance").also { channel ->
                channel.setMethodCallHandler { call, result ->
                    when {
                        call.method != "systemAccent" -> result.notImplemented()
                        Build.VERSION.SDK_INT < Build.VERSION_CODES.S -> result.success(null)
                        else -> result.success(getColor(android.R.color.system_accent1_500))
                    }
                }
            }

        hapticsChannel =
            MethodChannel(
                flutterEngine.dartExecutor.binaryMessenger,
                "fqapp/haptics",
            ).also { channel ->
                channel.setMethodCallHandler { call, result ->
                    if (call.method != "setEnabled") {
                        result.notImplemented()
                    } else if (call.arguments !is Boolean) {
                        result.error("BAD_ARGUMENT", "Expected a boolean", null)
                    } else {
                        // Flutter's platform haptics target this view, including
                        // Material long presses that bypass our Dart cue helper.
                        window.decorView.isHapticFeedbackEnabled = call.arguments as Boolean
                        result.success(true)
                    }
                }
            }

        screenCaptureProtectionChannel =
            MethodChannel(
                flutterEngine.dartExecutor.binaryMessenger,
                ScreenCaptureProtection.CHANNEL_NAME,
            ).also { channel ->
                val preferences = getSharedPreferences(
                    ScreenCaptureProtection.PREFERENCES_NAME,
                    MODE_PRIVATE,
                )
                channel.setMethodCallHandler { call, result ->
                    ScreenCaptureProtection.handleCall(call, result, window, preferences)
                }
            }

        pictureInPictureChannel =
            MethodChannel(
                flutterEngine.dartExecutor.binaryMessenger,
                "app/pip",
            ).also { channel ->
                channel.setMethodCallHandler { call, result ->
                    when (call.method) {
                        "supported" -> {
                            result.success(
                                Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                                    packageManager.hasSystemFeature(
                                        PackageManager.FEATURE_PICTURE_IN_PICTURE,
                                    ),
                            )
                        }

                        "enter" -> {
                            result.success(enterPictureInPictureSafely())
                        }

                        "update" -> updatePictureInPicture(call.arguments, result)

                        else -> result.notImplemented()
                    }
                }
            }

        coreRestartChannel =
            MethodChannel(
                flutterEngine.dartExecutor.binaryMessenger,
                "fqapp/core_restart",
            ).also { channel ->
                channel.setMethodCallHandler { call, result ->
                    if (call.method == "restart") {
                        scheduleAppRestart(result)
                    } else {
                        result.notImplemented()
                    }
                }
            }

        rendererChannel =
            MethodChannel(
                flutterEngine.dartExecutor.binaryMessenger,
                "fqapp/renderer",
                StandardMethodCodec.INSTANCE,
                flutterEngine.dartExecutor.binaryMessenger.makeBackgroundTaskQueue(),
            ).also { channel ->
                channel.setMethodCallHandler { call, result ->
                    when (call.method) {
                        "isLowRamDevice" ->
                            result.success((getSystemService(ACTIVITY_SERVICE) as? android.app.ActivityManager)?.isLowRamDevice == true)
                        "hasHardwareGles2" ->
                            result.success(RendererCompatibility.hasHardwareGles2(this))

                        "getRendererCompatibility" ->
                            result.success(RendererCompatibility.compatibility(applicationContext))

                        "setRendererCompatibility" -> {
                            val enabled = call.arguments as? Boolean
                            if (enabled == null) {
                                result.error("BAD_ARGUMENT", "Expected a boolean", null)
                            } else {
                                result.success(RendererCompatibility.setCompatibility(applicationContext, enabled))
                            }
                        }

                        else -> result.notImplemented()
                    }
                }
            }

        refreshRateChannel =
            MethodChannel(
                flutterEngine.dartExecutor.binaryMessenger,
                REFRESH_RATE_CHANNEL,
            ).also { channel ->
                channel.setMethodCallHandler { call, result ->
                    if (call.method == "getRefreshRate") {
                        result.success(currentRefreshRate())
                    } else {
                        result.notImplemented()
                    }
                }
            }

        // 音量键翻页通道：Dart -> 原生 setEnabled 控制是否拦截；原生 -> Dart
        // volumeKey 回调翻页方向（+1 下一页 / -1 上一页）。
        volumeChannel =
            MethodChannel(
                flutterEngine.dartExecutor.binaryMessenger,
                "fqapp/volume-key",
            ).also { ch ->
                ch.setMethodCallHandler { call, result ->
                    when (call.method) {
                        "setEnabled" -> {
                            if (call.arguments is Map<*, *>) {
                                volumeKeyEnabled = call.argument<Boolean>("enabled") == true
                                pageVolumeKeys = call.argument<Boolean>("volumeKeys") == true
                                pageKeyLongPress = call.argument<Boolean>("longPress") == true
                                previousPageKeys = call.argument<List<Int>>("previousKeys")?.toSet() ?: emptySet()
                                nextPageKeys = (call.argument<List<Int>>("nextKeys")?.toSet() ?: emptySet()) - previousPageKeys
                            } else { volumeKeyEnabled = call.arguments as? Boolean ?: false }
                            result.success(null)
                        }

                        else -> {
                            result.notImplemented()
                        }
                    }
                }
            }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        updateProgress?.close()
        updateProgress = null
        updates?.close()
        updates = null
        volumeChannel?.setMethodCallHandler(null)
        volumeChannel = null
        appearanceChannel?.setMethodCallHandler(null)
        appearanceChannel = null
        hapticsChannel?.setMethodCallHandler(null)
        hapticsChannel = null
        screenCaptureProtectionChannel?.setMethodCallHandler(null)
        screenCaptureProtectionChannel = null
        coreRestartChannel?.setMethodCallHandler(null)
        coreRestartChannel = null
        rendererChannel?.setMethodCallHandler(null)
        rendererChannel = null
        pictureInPictureChannel?.setMethodCallHandler(null)
        pictureInPictureChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun updatePictureInPicture(arguments: Any?, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            result.success(false)
            return
        }
        val values = arguments as? Map<*, *> ?: run {
            result.error("BAD_ARGUMENT", "Expected PiP parameters", null)
            return
        }
        val width = (values["width"] as? Number)?.toInt() ?: 0
        val height = (values["height"] as? Number)?.toInt() ?: 0
        if (width <= 0 || height <= 0) {
            result.error("BAD_ARGUMENT", "Expected positive video dimensions", null)
            return
        }
        val auto = values["auto"] as? Boolean ?: false
        val sourceRect = (values["sourceRect"] as? Map<*, *>)?.let { rect ->
            val left = (rect["left"] as? Number)?.toInt() ?: return@let null
            val top = (rect["top"] as? Number)?.toInt() ?: return@let null
            val right = (rect["right"] as? Number)?.toInt() ?: return@let null
            val bottom = (rect["bottom"] as? Number)?.toInt() ?: return@let null
            Rect(left, top, right, bottom).takeIf { it.width() > 0 && it.height() > 0 }
        }?.let(::Rect)
        val ratio = width.toDouble() / height
        val aspectRatio = when {
            ratio < 100.0 / 239.0 -> Rational(100, 239)
            ratio > 239.0 / 100.0 -> Rational(239, 100)
            else -> Rational(width, height)
        }
        val update = PictureInPictureUpdate(
            aspectRatio = aspectRatio,
            sourceRect = sourceRect,
            auto = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && auto,
        )
        if (update == lastPictureInPictureUpdate) {
            pictureInPictureAutoEnter = auto
            result.success(true)
            return
        }

        try {
            val builder = PictureInPictureParams.Builder()
                .setAspectRatio(aspectRatio)
            sourceRect?.let(builder::setSourceRectHint)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                builder
                    .setAutoEnterEnabled(update.auto)
                    .setSeamlessResizeEnabled(false)
            }
            val params = builder.build()
            setPictureInPictureParams(params)
            pictureInPictureParams = params
            pictureInPictureAutoEnter = auto
            lastPictureInPictureUpdate = update
            result.success(true)
        } catch (_: Throwable) {
            result.success(false)
        }
    }

    private fun enterPictureInPictureSafely(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        return try {
            enterPictureInPictureMode(pictureInPictureParams ?: return false)
        } catch (_: Throwable) {
            false
        }
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration,
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        pictureInPictureChannel?.invokeMethod("changed", isInPictureInPictureMode)
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (Build.VERSION.SDK_INT in Build.VERSION_CODES.O until Build.VERSION_CODES.S &&
            pictureInPictureAutoEnter
        ) {
            enterPictureInPictureSafely()
        }
    }

    private fun scheduleAppRestart(result: MethodChannel.Result) {
        try {
            val intent = Intent(this, CoreRestartActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK
                putExtra(CoreRestartActivity.EXTRA_MAIN_PID, android.os.Process.myPid())
            }
            startActivity(intent)
            result.success(true)
        } catch (error: Exception) {
            result.error(
                "RESTART_FAILED",
                "Unable to schedule app restart",
                error.message,
            )
        }
    }

    private fun logNavigation(event: String) {
        android.util.Log.i("navigation", "$event finishing=$isFinishing changingConfig=$isChangingConfigurations")
    }

    override fun onResume() {
        super.onResume()
        logNavigation("resume")
        isResumed = true
        // Promotion permission can change while a chapter is still in flight.
        if (Build.VERSION.SDK_INT >= 36) AiRequestServiceRegistry.refreshNotification()
        // 回前台时重新评估：用户可能刚在系统设置里改了刷新率或省电策略。
        requestHighRefreshRate()
        notifyRefreshRateChanged()
    }

    override fun onPause() {
        logNavigation("pause")
        isResumed = false
        super.onPause()
    }

    override fun onStop() {
        logNavigation("stop")
        updates?.onStop()
        super.onStop()
    }

    override fun dispatchKeyEvent(event: KeyEvent?): Boolean {
        if (volumeKeyEnabled && event != null) {
            val key = event.keyCode
            val previous = key in previousPageKeys || (pageVolumeKeys && key == KeyEvent.KEYCODE_VOLUME_UP)
            val next = key in nextPageKeys || (pageVolumeKeys && key == KeyEvent.KEYCODE_VOLUME_DOWN)
            if (previous || next) {
                // 仅在首次按下（非长按重复）触发一次翻页，避免按住连翻。
                if (event.action == KeyEvent.ACTION_DOWN && (event.repeatCount == 0 || pageKeyLongPress)) {
                    val direction = if (previous) -1 else 1
                    volumeChannel?.invokeMethod("volumeKey", direction)
                }
                // 无论按下/抬起都吃掉音量键，系统音量面板不再弹出。
                return true
            }
        }
        return super.dispatchKeyEvent(event)
    }

    companion object {
        internal const val REFRESH_RATE_CHANNEL = "fqapp/display_refresh_rate"
    }
}
