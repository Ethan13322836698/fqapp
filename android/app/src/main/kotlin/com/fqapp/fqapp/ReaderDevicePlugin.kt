package com.fqapp.fqapp

import android.app.Activity
import android.content.pm.ActivityInfo
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.provider.Settings
import android.view.ViewTreeObserver
import android.view.WindowManager
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executors

// Keep only a bounded buffer in memory. Cloud providers need not expose SIZE.
internal fun stageReaderImage(file: File, limit: Long, open: () -> java.io.InputStream?) {
    try {
        val input = open() ?: error("无法读取所选图片")
        input.use {
            file.outputStream().use { output ->
                val buffer = ByteArray(32 * 1024)
                var total = 0L
                while (true) {
                    val count = input.read(buffer)
                    if (count < 0) break
                    total += count
                    require(total <= limit) { "图片超过允许大小" }
                    output.write(buffer, 0, count)
                }
                require(total > 0) { "图片文件为空" }
            }
        }
    } catch (e: Exception) {
        file.delete()
        throw e
    }
}

// Note: Window-only brightness and system status broadcasts; see
// .agents/notes/implemented/feature/2026-09-10-reader-interface.md
class ReaderDevicePlugin : FlutterPlugin, ActivityAware,
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler,
    PluginRegistry.ActivityResultListener {
    private lateinit var context: Context
    private lateinit var methods: MethodChannel
    private lateinit var events: EventChannel
    private var binding: ActivityPluginBinding? = null
    private var eventSink: EventChannel.EventSink? = null
    private var receiverRegistered = false
    private var session: String? = null
    private val brightness = ReaderBrightnessSession()
    private val orientation = ReaderOrientationSession()
    private val systemBars = ReaderSystemBarsSession()
    private val windowFocusListener = ViewTreeObserver.OnWindowFocusChangeListener { focused ->
        orientation.onFocusChanged(focused)
        if (focused) systemBars.reapply()
    }
    private var pendingFont: MethodChannel.Result? = null
    private var pendingFontToken: Int? = null
    private var pendingImage: MethodChannel.Result? = null
    private var pendingImageToken: Int? = null
    private var pendingMultipleImages = false
    private var pendingImageMaxBytes = 64L * 1024 * 1024
    private val mainHandler = Handler(Looper.getMainLooper())
    private val filesExecutor = Executors.newSingleThreadExecutor()

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            emitStatus()
        }
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        methods = MethodChannel(binding.binaryMessenger, "fqapp/reader")
        events = EventChannel(binding.binaryMessenger, "fqapp/reader/events")
        methods.setMethodCallHandler(this)
        events.setStreamHandler(this)
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        this.binding = binding
        binding.addActivityResultListener(this)
        val window = binding.activity.window
        brightness.attach(object : ReaderBrightnessSession.Window {
            override var brightness: Float
                get() = window.attributes.screenBrightness
                set(value) {
                    val attributes = window.attributes
                    attributes.screenBrightness = value
                    window.attributes = attributes
                }
        })
        orientation.attach(object : ReaderOrientationSession.Window {
            override var requestedOrientation: Int
                get() = binding.activity.requestedOrientation
                set(value) { binding.activity.requestedOrientation = value }
            override val inverted: Boolean
                get() = DramaPortraitSensor(binding.activity, mainHandler).inverted
            override fun watchPortrait(apply: (Int) -> Unit) =
                DramaPortraitSensor(binding.activity, mainHandler).watch(apply)
        }, focused = binding.activity.hasWindowFocus())
        val decor = window.decorView
        val controller = WindowCompat.getInsetsController(window, decor)
        val status = WindowInsetsCompat.Type.statusBars()
        val navigation = WindowInsetsCompat.Type.navigationBars()
        systemBars.attach(object : ReaderSystemBarsSession.Window {
            override fun snapshot(): ReaderSystemBarsSession.State {
                val insets = ViewCompat.getRootWindowInsets(decor)
                var visible = 0
                for (type in listOf(status, navigation)) {
                    if (insets == null || insets.isVisible(type)) visible = visible or type
                }
                return ReaderSystemBarsSession.State(
                    visible,
                    controller.systemBarsBehavior,
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                        window.attributes.layoutInDisplayCutoutMode
                    } else null,
                )
            }

            override fun apply(policy: ReaderSystemBarsSession.Policy) {
                // DEFAULT can letterbox the entire window when the status bar hides.
                // Extend the reader background; Flutter handles content safe insets.
                setCutoutMode(
                    when {
                        Build.VERSION.SDK_INT >= Build.VERSION_CODES.P && policy.avoidCutout ->
                            WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_NEVER
                        Build.VERSION.SDK_INT >= Build.VERSION_CODES.R ->
                            WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                        Build.VERSION.SDK_INT >= Build.VERSION_CODES.P ->
                            WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                        else -> null
                    }
                )
                controller.systemBarsBehavior = if (policy.showNavigationBar) {
                    WindowInsetsControllerCompat.BEHAVIOR_DEFAULT
                } else {
                    WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                }
                updateBars(
                    (if (policy.showStatusBar) status else 0) or
                        (if (policy.showNavigationBar) navigation else 0)
                )
            }

            override fun restore(state: ReaderSystemBarsSession.State) {
                setCutoutMode(state.cutoutMode)
                controller.systemBarsBehavior = state.behavior
                updateBars(state.visibleTypes)
            }

            private fun updateBars(visible: Int) {
                updateReaderBars(status, navigation, visible, controller::hide, controller::show)
            }

            private fun setCutoutMode(mode: Int?) {
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P || mode == null) return
                val attributes = window.attributes
                if (attributes.layoutInDisplayCutoutMode == mode) return
                attributes.layoutInDisplayCutoutMode = mode
                window.attributes = attributes
            }
        })
        decor.viewTreeObserver.addOnWindowFocusChangeListener(windowFocusListener)
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivityForConfigChanges() {
        binding?.activity?.window?.decorView?.viewTreeObserver
            ?.removeOnWindowFocusChangeListener(windowFocusListener)
        systemBars.detach()
        orientation.detach()
        brightness.detach()
        binding?.removeActivityResultListener(this)
        binding = null
    }

    override fun onDetachedFromActivity() {
        systemBars.clear()
        orientation.clear()
        brightness.clear()
        session = null
        cancelFontPicker()
        cancelImagePicker()
        onDetachedFromActivityForConfigChanges()
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        onDetachedFromActivity()
        onCancel(null)
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        filesExecutor.shutdownNow()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "pickFont") {
            pickFont(result)
            return
        }
        if (call.method == "pickImage" || call.method == "pickImages") {
            pickImage(call, result)
            return
        }
        if (call.method == "comicStatus") {
            // Read only. Do not take over the active reader's window session.
            result.success(snapshot().filterKeys { it == "battery" || it == "charging" })
            return
        }
        if (call.method == "keepScreenOn") {
            val window = binding?.activity?.window
            if (window == null) {
                result.error("NO_ACTIVITY", "阅读界面尚未就绪", null)
                return
            }
            if (call.argument<Boolean>("on") == true) {
                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            } else {
                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
            result.success(true)
            return
        }
        val id = call.argument<String>("session")
        if (id.isNullOrEmpty()) {
            result.error("BAD_SESSION", "阅读会话已结束", null)
            return
        }
        when (call.method) {
            "setReaderOrientation" -> {
                val requested = when (call.argument<Int>("orientation")) {
                    null -> null
                    1 -> ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
                    2 -> ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
                    3 -> ActivityInfo.SCREEN_ORIENTATION_SENSOR
                    4 -> ActivityInfo.SCREEN_ORIENTATION_REVERSE_PORTRAIT
                    5 -> ActivityInfo.SCREEN_ORIENTATION_REVERSE_LANDSCAPE
                    6 -> {
                        orientation.openAutoPortrait(id)
                        result.success(null)
                        return
                    }
                    else -> ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
                }
                if (requested == null) orientation.close(id) else orientation.open(id, requested)
                result.success(null)
            }
            "setImmersive" -> {
                if (call.argument<Boolean>("enabled") == true) {
                    if (binding == null) {
                        result.error("NO_ACTIVITY", "阅读界面尚未就绪", null)
                        return
                    }
                    systemBars.open(
                        id,
                        showStatusBar = call.argument<Boolean>("showStatusBar") == true,
                        showNavigationBar = call.argument<Boolean>("showNavigationBar") != false,
                        avoidCutout = call.argument<Boolean>("avoidCutout") == true,
                    )
                } else {
                    systemBars.close(id)
                }
                result.success(null)
            }
            "start", "setBrightness" -> {
                if (binding == null) {
                    result.error("NO_ACTIVITY", "阅读界面尚未就绪", null)
                    return
                }
                val raw = call.argument<Number>("brightness")?.toFloat()
                if (raw == null || !raw.isFinite() || (raw != -1f && raw !in 0.02f..1f)) {
                    result.error("BAD_BRIGHTNESS", "亮度值无效", null)
                    return
                }
                if (call.method == "start") {
                    session = id
                    brightness.open(id, raw)
                    result.success(snapshot())
                    emitStatus()
                } else {
                    result.success(brightness.update(id, raw))
                }
            }
            "suspend" -> {
                systemBars.close(id)
                orientation.close(id)
                brightness.suspend(id)
                result.success(null)
            }
            "stop" -> {
                systemBars.close(id)
                orientation.close(id)
                brightness.close(id)
                if (session == id) session = null
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
        eventSink = sink
        if (!receiverRegistered) {
            val filter = IntentFilter().apply {
                addAction(Intent.ACTION_BATTERY_CHANGED)
                addAction(Intent.ACTION_TIME_TICK)
                addAction(Intent.ACTION_TIME_CHANGED)
                addAction(Intent.ACTION_TIMEZONE_CHANGED)
            }
            if (Build.VERSION.SDK_INT >= 33) {
                context.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                @Suppress("DEPRECATION")
                context.registerReceiver(receiver, filter)
            }
            receiverRegistered = true
        }
        emitStatus()
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
        if (receiverRegistered) {
            context.unregisterReceiver(receiver)
            receiverRegistered = false
        }
    }

    private fun emitStatus() {
        if (session != null) eventSink?.success(snapshot())
    }

    private fun snapshot(): Map<String, Any?> {
        val battery = context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val level = battery?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = battery?.getIntExtra(BatteryManager.EXTRA_SCALE, -1) ?: -1
        val plugged = battery?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0
        val systemBrightness = runCatching {
            Settings.System.getInt(context.contentResolver, Settings.System.SCREEN_BRIGHTNESS) / 255.0
        }.getOrNull()
        return mapOf(
            "session" to session,
            "timestamp" to System.currentTimeMillis(),
            "battery" to if (level >= 0 && scale > 0) (level * 100 / scale).coerceIn(0, 100) else null,
            "charging" to (plugged != 0),
            "systemBrightness" to systemBrightness
        )
    }

    private fun pickFont(result: MethodChannel.Result) {
        val activity = binding?.activity
        if (activity == null || pendingFont != null || pendingImage != null) {
            result.error("FONT_PICKER_BUSY", "请先关闭已打开的字体选择器", null)
            return
        }
        pendingFont = result
        try {
            pendingFontToken = DocumentPickerBridge.launch(
                activity = activity,
                intents = DocumentPickerBridge.buildFontPickerIntents(),
                grantFlags = Intent.FLAG_GRANT_READ_URI_PERMISSION,
            ) { outcome ->
                handleFontOutcome(result, outcome)
            }
        } catch (_: Exception) {
            pendingFont = null
            pendingFontToken = null
            result.error("FONT_PICKER_UNAVAILABLE", "无法打开文件选择器", null)
        }
    }

    private fun pickImage(call: MethodCall, result: MethodChannel.Result) {
        val activity = binding?.activity
        if (activity == null || pendingFont != null || pendingImage != null) {
            result.error("IMAGE_PICKER_BUSY", "请先关闭已打开的文件选择器", null)
            return
        }
        pendingImage = result
        pendingMultipleImages = call.method == "pickImages"
        pendingImageMaxBytes = (call.argument<Number>("maxBytes")?.toLong()
            ?: (64L * 1024 * 1024)).coerceIn(1L, 64L * 1024 * 1024)
        try {
            pendingImageToken = DocumentPickerBridge.launch(
                activity = activity,
                intents = DocumentPickerBridge.buildImagePickerIntents(pendingMultipleImages),
                chooserTitle = "选择图片",
                grantFlags = Intent.FLAG_GRANT_READ_URI_PERMISSION,
            ) { outcome ->
                handleImageOutcome(result, outcome)
            }
        } catch (_: Exception) {
            pendingImage = null
            pendingImageToken = null
            result.error("IMAGE_PICKER_UNAVAILABLE", "无法打开文件选择器", null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode == IMAGE_REQUEST) {
            val result = pendingImage ?: return true
            handleImageOutcome(result, DocumentPickerBridge.Outcome(resultCode, data))
            return true
        }
        if (requestCode != FONT_REQUEST) return false
        val result = pendingFont ?: return true
        handleFontOutcome(result, DocumentPickerBridge.Outcome(resultCode, data))
        return true
    }

    private fun handleFontOutcome(
        result: MethodChannel.Result,
        outcome: DocumentPickerBridge.Outcome,
    ) {
        if (pendingFont !== result) {
            outcome.release()
            return
        }
        pendingFontToken = null
        if (outcome.resultCode == DocumentPickerBridge.RESULT_LAUNCH_FAILED) {
            pendingFont = null
            outcome.release()
            result.error("FONT_PICKER_UNAVAILABLE", "无法打开文件选择器", null)
            return
        }
        val uri = DocumentPickerBridge.extractSingleUri(outcome.data)
        if (outcome.resultCode != Activity.RESULT_OK || uri == null) {
            pendingFont = null
            outcome.release()
            result.success(null)
            return
        }
        filesExecutor.execute {
            val imported = try {
                runCatching { importFont(uri) }
            } finally {
                outcome.release()
            }
            mainHandler.post {
                if (pendingFont === result) {
                    pendingFont = null
                    imported.fold(
                        onSuccess = { result.success(it) },
                        onFailure = { result.error("FONT_IMPORT_FAILED", it.message ?: "字体导入失败", null) }
                    )
                }
            }
        }
    }

    private fun handleImageOutcome(
        result: MethodChannel.Result,
        outcome: DocumentPickerBridge.Outcome,
    ) {
        if (pendingImage !== result) {
            outcome.release()
            return
        }
        pendingImageToken = null
        if (outcome.resultCode == DocumentPickerBridge.RESULT_LAUNCH_FAILED) {
            pendingImage = null
            outcome.release()
            result.error("IMAGE_PICKER_UNAVAILABLE", "无法打开文件选择器", null)
            return
        }
        val multiple = pendingMultipleImages
        val uris = if (multiple) {
            DocumentPickerBridge.extractMultipleUris(outcome.data)
        } else {
            listOfNotNull(DocumentPickerBridge.extractSingleUri(outcome.data))
        }
        if (outcome.resultCode != Activity.RESULT_OK || uris.isEmpty()) {
            pendingImage = null
            outcome.release()
            result.success(null)
            return
        }
        val maxBytes = pendingImageMaxBytes
        filesExecutor.execute {
            val staged = mutableListOf<File>()
            val imported = try {
                runCatching {
                    if (multiple) {
                        uris.map { uri ->
                            try {
                                val file = File.createTempFile("reader-image-", ".tmp", context.cacheDir)
                                staged.add(file)
                                val name = queryDisplayName(uri, "背景图片")
                                stageReaderImage(file, maxBytes) { openUriInputStream(uri) }
                                mapOf("name" to name, "path" to file.path)
                            } catch (_: Exception) {
                                null // Report this item without discarding the rest of the batch.
                            }
                        }
                    } else {
                        importImage(uris.single(), maxBytes)
                    }
                }
            } finally {
                outcome.release()
            }
            mainHandler.post {
                if (pendingImage !== result || imported.isFailure) {
                    staged.forEach { it.delete() }
                }
                if (pendingImage === result) {
                    pendingImage = null
                    imported.fold(
                        onSuccess = { result.success(it) },
                        onFailure = {
                            result.error("IMAGE_IMPORT_FAILED", it.message ?: "图片导入失败", null)
                        },
                    )
                }
            }
        }
    }

    private fun queryDisplayName(uri: Uri, fallback: String): String {
        val queried = runCatching {
            context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(0)?.take(180) else null
            }
        }.getOrNull()
        if (!queried.isNullOrBlank()) return queried
        val segment = uri.lastPathSegment?.substringAfterLast('/')?.take(180)
        return if (!segment.isNullOrBlank()) segment else fallback
    }

    private fun openUriInputStream(uri: Uri) =
        context.contentResolver.openInputStream(uri)
            ?: if (uri.scheme == "file") uri.path?.let { File(it).takeIf(File::isFile)?.inputStream() } else null

    private fun importImage(uri: Uri, maxBytes: Long): Map<String, Any> {
        val name = queryDisplayName(uri, "背景图片")
        val bytes = openUriInputStream(uri)?.use { input ->
            val output = java.io.ByteArrayOutputStream()
            val buffer = ByteArray(32 * 1024)
            var total = 0L
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                total += count
                require(total <= maxBytes) { "图片超过允许大小，请选择较小的图片" }
                output.write(buffer, 0, count)
            }
            output.toByteArray()
        } ?: error("无法读取所选图片")
        require(bytes.isNotEmpty()) { "图片文件为空" }
        return mapOf("bytes" to bytes, "name" to name)
    }

    private fun importFont(uri: Uri): Map<String, String> {
        val name = queryDisplayName(uri, "自定义字体").take(120)
        val directory = File(context.filesDir, "reader-fonts").apply { mkdirs() }
        val temporary = File.createTempFile("import-", ".tmp", directory)
        try {
            val digest = MessageDigest.getInstance("SHA-256")
            openUriInputStream(uri)?.use { input ->
                temporary.outputStream().use { output ->
                    val buffer = ByteArray(16 * 1024)
                    var total = 0L
                    while (true) {
                        if (Thread.currentThread().isInterrupted) error("字体导入已取消")
                        val count = input.read(buffer)
                        if (count < 0) break
                        total += count
                        require(total <= 32 * 1024 * 1024) { "请选择小于 32 MB 的字体文件" }
                        digest.update(buffer, 0, count)
                        output.write(buffer, 0, count)
                    }
                }
            } ?: error("无法读取这个字体文件")
            require(temporary.length() >= 12) { "字体文件不完整" }
            val header = temporary.inputStream().use { input -> ByteArray(4).also { input.read(it) } }
            val signature = header.joinToString("") { "%02x".format(it.toInt() and 0xff) }
            require(signature in setOf("00010000", "4f54544f", "74746366", "74727565")) {
                "请选择 TTF、OTF 或 TTC 字体文件"
            }
            val hash = digest.digest().joinToString("") { "%02x".format(it.toInt() and 0xff) }
            val target = File(directory, "$hash.font")
            if (!target.exists()) check(temporary.renameTo(target)) { "无法保存字体文件" }
            pruneImportedFonts(directory, target)
            return mapOf("path" to target.absolutePath, "name" to name)
        } finally {
            temporary.delete()
        }
    }

    private fun cancelFontPicker() {
        DocumentPickerBridge.cancel(pendingFontToken)
        pendingFontToken = null
        pendingFont?.error("READER_CLOSED", "阅读界面已关闭", null)
        pendingFont = null
    }

    private fun cancelImagePicker() {
        DocumentPickerBridge.cancel(pendingImageToken)
        pendingImageToken = null
        pendingImage?.error("READER_CLOSED", "阅读界面已关闭", null)
        pendingImage = null
    }

    // 导入字体按内容寻址，历史文件不会自动消失；仅保留最近导入的少量
    // 字体，删除更旧的 .font 文件，避免 app 私有存储随导入次数无限增长。
    private fun pruneImportedFonts(directory: File, keep: File) {
        val files = directory.listFiles()?.filter { it.isFile && it.name.endsWith(".font") } ?: return
        files.asSequence()
            .filter { it != keep }
            .sortedByDescending { it.lastModified() }
            .drop(MAX_RETAINED_FONTS - 1)
            .forEach { it.delete() }
    }

    companion object {
        private const val FONT_REQUEST = 0x4651
        private const val IMAGE_REQUEST = 0x4652
        private const val MAX_RETAINED_FONTS = 4
    }
}
