package com.fqapp.fqapp

import android.annotation.SuppressLint
import android.app.Dialog
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.net.http.SslError
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.text.InputType
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.view.inputmethod.InputMethodManager
import android.webkit.ConsoleMessage
import android.webkit.CookieManager
import android.webkit.RenderProcessGoneDetail
import android.webkit.SslErrorHandler
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebStorage
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.TextView
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.net.HttpURLConnection
import java.net.URL
import java.nio.charset.StandardCharsets
import java.util.concurrent.ConcurrentHashMap

/** Official login owns credentials and verification. Cookies stay in Android's
 * private WebView store until explicit logout; requests receive an in-memory copy.
 * Presentation-only JavaScript never reads inputs, cookies or captcha answers.
 */
class FanqieAccountPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler {
    private data class CachedCompatScript(
        val statusCode: Int,
        val reasonPhrase: String,
        val headers: Map<String, String>,
        val bytes: ByteArray,
    )

    private lateinit var channel: MethodChannel
    private var binding: ActivityPluginBinding? = null
    private var dialog: Dialog? = null
    private var webView: WebView? = null
    private var pending: MethodChannel.Result? = null
    private var clearing = false
    private val handler = Handler(Looper.getMainLooper())
    private var viewportPoll: Runnable? = null
    private var blankCheck: Runnable? = null
    private val compatScriptCache = ConcurrentHashMap<String, CachedCompatScript>()

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, "fqapp/fanqie_account")
        channel.setMethodCallHandler(this)
    }
    override fun onAttachedToActivity(binding: ActivityPluginBinding) { this.binding = binding }
    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)
    override fun onDetachedFromActivityForConfigChanges() { finish(null); binding = null }
    override fun onDetachedFromActivity() = onDetachedFromActivityForConfigChanges()
    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        finish(null)
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "login" -> showLogin(result, call.argument<Boolean>("dark"), call.argument<Boolean>("eink") == true)
            "cancelLogin" -> { finish(null); result.success(null) }
            "clearSession" -> {
                if (pending != null || clearing) {
                    result.error("LOGIN_BUSY", "登录窗口正在处理", null)
                    return
                }
                clearing = true
                CookieManager.getInstance().removeAllCookies {
                    CookieManager.getInstance().flush()
                    WebStorage.getInstance().deleteAllData()
                    clearing = false
                    result.success(null)
                }
            }
            else -> result.notImplemented()
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun showLogin(result: MethodChannel.Result, preferredDark: Boolean?, eink: Boolean) {
        val activity = binding?.activity
        if (activity == null) { result.error("NO_ACTIVITY", "应用窗口不可用", null); return }
        if (pending != null || clearing) { result.error("LOGIN_BUSY", "登录窗口正在处理", null); return }
        pending = result
        fun dp(value: Int) = (value * activity.resources.displayMetrics.density).toInt()
        val systemDark = activity.resources.configuration.uiMode and
            android.content.res.Configuration.UI_MODE_NIGHT_MASK == android.content.res.Configuration.UI_MODE_NIGHT_YES
        val dark = !eink && (preferredDark ?: systemDark)
        val canvas = Color.parseColor(if (eink) "#FFFFFF" else if (dark) "#151517" else "#F6F6F6")
        val surface = Color.parseColor(if (eink) "#FFFFFF" else if (dark) "#1F1F23" else "#FFFFFF")
        val border = Color.parseColor(if (eink) "#000000" else if (dark) "#34343B" else "#DCDAD4")
        val ink = Color.parseColor(if (eink) "#000000" else if (dark) "#F5F1EB" else "#262522")
        val muted = Color.parseColor(if (eink) "#000000" else if (dark) "#A7A39E" else "#706C66")
        val accent = Color.parseColor(if (eink) "#000000" else "#C73D29")
        val layout = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(canvas)
            fitsSystemWindows = true
        }
        val toolbar = LinearLayout(activity).apply {
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(8), dp(4), dp(8), dp(4))
        }
        fun textButton(label: String, action: () -> Unit) = Button(activity).apply {
            text = label; isAllCaps = false; setTextColor(ink); textSize = 13f
            setBackgroundColor(Color.TRANSPARENT)
            minWidth = dp(48); minimumHeight = dp(48)
            setOnClickListener { action() }
        }
        toolbar.addView(textButton("返回") { finish(null) })
        toolbar.addView(TextView(activity).apply {
            text = "番茄官方登录"; textSize = 17f; setTextColor(ink)
            setTypeface(typeface, Typeface.BOLD); gravity = Gravity.CENTER
        }, LinearLayout.LayoutParams(0, dp(48), 1f))
        toolbar.addView(textButton("适应全页") { fitViewport(force = true) })
        layout.addView(toolbar)
        val hint = TextView(activity).apply {
            text = if (sessionCookie() != null) "已保留上次登录，可直接读取书架。验证时会自动缩放。"
                else "登录状态会在本机保留。验证时自动缩放，也可双指放大。"
            setTextColor(muted); textSize = 12f
            setPadding(dp(16), dp(4), dp(16), dp(12))
        }
        layout.addView(hint)
        val progress = ProgressBar(activity, null, android.R.attr.progressBarStyleHorizontal).apply {
            isIndeterminate = true
        }
        layout.addView(progress, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(2)))

        var jsCompatError = false
        var mainFrameFailed = false
        var loadGeneration = 0
        var chromiumMajor: Int? = null

        lateinit var fallbackPanel: ScrollView
        lateinit var fallbackSummary: TextView
        lateinit var fallbackError: TextView
        lateinit var browser: WebView

        fun showFallback(summaryText: String) {
            progress.visibility = View.GONE
            fallbackSummary.text = summaryText
            fallbackPanel.visibility = View.VISIBLE
        }

        fun reloadLoginPage() {
            fallbackPanel.visibility = View.GONE
            fallbackError.visibility = View.GONE
            progress.visibility = View.VISIBLE
            browser.loadUrl(LOGIN_URL)
        }

        browser = WebView(activity).apply {
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.useWideViewPort = true
            settings.loadWithOverviewMode = true
            settings.setSupportZoom(true)
            settings.builtInZoomControls = true
            settings.displayZoomControls = false
            settings.allowFileAccess = false
            settings.allowContentAccess = false
            settings.mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            settings.cacheMode = WebSettings.LOAD_DEFAULT
            settings.setSupportMultipleWindows(false)
            chromiumMajor = detectChromiumMajor(this)
            webChromeClient = object : WebChromeClient() {
                override fun onConsoleMessage(consoleMessage: ConsoleMessage): Boolean {
                    if (consoleMessage.messageLevel() == ConsoleMessage.MessageLevel.ERROR &&
                        FanqieWebViewCompat.isLikelySyntaxOrCompatError(consoleMessage.message())
                    ) {
                        jsCompatError = true
                    }
                    return false
                }
            }
            webViewClient = object : WebViewClient() {
                override fun shouldInterceptRequest(
                    view: WebView,
                    request: WebResourceRequest,
                ): WebResourceResponse? {
                    if (!request.method.equals("GET", ignoreCase = true)) return null
                    val uri = request.url ?: return null
                    if (uri.scheme != "https") return null
                    val major = chromiumMajor
                    return when {
                        request.isForMainFrame &&
                            FanqieWebViewCompat.shouldInterceptHtml(uri.host, uri.path, major) ->
                            interceptHtmlForCompat(uri.toString(), request.requestHeaders)
                        FanqieWebViewCompat.shouldInterceptScript(uri.host, uri.path, major) ->
                            interceptScriptForCompat(uri.toString(), request.requestHeaders)
                        else -> null
                    }
                }
                override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean =
                    !allowed(request.url)
                @Deprecated("Used by Android 7 WebView implementations")
                override fun shouldOverrideUrlLoading(view: WebView, url: String): Boolean = !allowed(Uri.parse(url))
                override fun onPageStarted(view: WebView, url: String?, favicon: android.graphics.Bitmap?) {
                    loadGeneration++
                    jsCompatError = false
                    mainFrameFailed = false
                    blankCheck?.let(handler::removeCallbacks)
                    blankCheck = null
                    progress.visibility = View.VISIBLE
                }
                override fun onPageFinished(view: WebView, url: String?) {
                    progress.visibility = View.GONE
                    CookieManager.getInstance().flush()
                    startViewportPolling()
                    if (!mainFrameFailed) {
                        val generation = loadGeneration
                        val check = Runnable {
                            if (webView !== view || pending == null || generation != loadGeneration) return@Runnable
                            view.evaluateJavascript(BLANK_CHECK_SCRIPT) { raw ->
                                if (webView !== view || pending == null || generation != loadGeneration) return@evaluateJavascript
                                if (raw?.trim() == "true" && jsCompatError) {
                                    showFallback("官方登录页未能完成渲染（当前 WebView 内核较旧），可点击重新加载或改用下方手动粘贴 Cookie 导入。")
                                }
                            }
                        }
                        blankCheck?.let(handler::removeCallbacks)
                        blankCheck = check
                        handler.postDelayed(check, 3500)
                    }
                }
                override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                    if (!request.isForMainFrame) return
                    mainFrameFailed = true
                    showFallback("官方登录页加载失败，请检查网络连接后重试，或改用下方手动粘贴 Cookie 导入。")
                }
                override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                    mainFrameFailed = true
                    showFallback("系统 WebView 渲染异常退出，可点击重新加载或改用下方手动粘贴 Cookie 导入。")
                    return true
                }
                override fun onReceivedSslError(view: WebView, handler: SslErrorHandler, error: SslError) {
                    handler.cancel(); progress.visibility = View.GONE
                    hint.text = "官方页面安全连接失败，请返回后重试。"
                }
            }
        }
        if (WebViewUpgradeState.upgraded) {
            val ver = WebViewUpgradeState.activeMajor?.let { "Chrome $it" } ?: WebViewUpgradeState.activePackage.orEmpty()
            hint.text = if (sessionCookie() != null) {
                "已应用内切换至新版 WebView（$ver），且已保留上次登录，可直接读取书架。"
            } else {
                "已应用内切换至新版 WebView（$ver），请按页面提示登录。"
            }
        } else if (FanqieWebViewCompat.needsSyntaxLowering(chromiumMajor)) {
            hint.text = if (sessionCookie() != null) {
                "当前系统 WebView 较旧（Chrome $chromiumMajor），已保留上次登录，可直接读取书架。"
            } else {
                "当前系统 WebView 较旧（Chrome $chromiumMajor），已启用兼容模式；如仍白屏可侧载新版 Android System WebView APK 后重启应用。"
            }
        }

        CookieManager.getInstance().apply {
            setAcceptCookie(true)
            setAcceptThirdPartyCookies(browser, false)
        }
        webView = browser

        fallbackSummary = TextView(activity).apply {
            setTextColor(ink)
            textSize = 14f
            setLineSpacing(dp(4).toFloat(), 1f)
        }
        fallbackError = TextView(activity).apply {
            setTextColor(accent)
            textSize = 12f
            visibility = View.GONE
            setPadding(0, dp(8), 0, 0)
        }
        val cookieInput = EditText(activity).apply {
            setHint("粘贴包含 sessionid=... 的番茄网页 Cookie")
            setHintTextColor(muted)
            setTextColor(ink)
            textSize = 13f
            minLines = 2
            maxLines = 4
            gravity = Gravity.TOP or Gravity.START
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE or
                InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            setPadding(dp(12), dp(10), dp(12), dp(10))
            background = GradientDrawable().apply {
                setColor(surface)
                setStroke(dp(1).coerceAtLeast(1), border)
                cornerRadius = dp(10).toFloat()
            }
        }
        val fallbackContent = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(20), dp(20), dp(20), dp(20))
            addView(TextView(activity).apply {
                text = "登录页加载异常"
                setTextColor(ink)
                textSize = 16f
                setTypeface(typeface, Typeface.BOLD)
                setPadding(0, 0, 0, dp(10))
            })
            addView(fallbackSummary)
            addView(TextView(activity).apply {
                text = "解决方法：\n" +
                    "1. 若设备无法更新系统 WebView，可单独安装新版 Android System WebView（或 Beta/Dev/Chrome）APK，重启本应用后将自动在应用内切换使用。\n" +
                    "2. 也可在其他浏览器登录 fanqienovel.com 后，复制 Cookie 粘贴到下方直接读取书架（仅本次内存使用，不写入备份）。"
                setTextColor(muted)
                textSize = 13f
                setLineSpacing(dp(4).toFloat(), 1f)
                setPadding(0, dp(12), 0, dp(16))
            })
            addView(cookieInput, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
            addView(fallbackError)
            addView(Button(activity).apply {
                text = "使用此 Cookie 读取书架"
                isAllCaps = false
                textSize = 14f
                setTextColor(Color.WHITE)
                minimumHeight = dp(46)
                background = GradientDrawable().apply { setColor(accent); cornerRadius = dp(12).toFloat() }
                setOnClickListener {
                    val normalized = FanqieWebViewCompat.normalizeSessionCookie(cookieInput.text?.toString())
                    if (normalized != null) {
                        finish(normalized)
                    } else {
                        fallbackError.text = "未检测到有效登录态（需包含 sessionid、sessionid_ss 或 sid_tt），请检查后重试。"
                        fallbackError.visibility = View.VISIBLE
                    }
                }
            }, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                topMargin = dp(12)
            })
            addView(Button(activity).apply {
                text = "重新加载登录页"
                isAllCaps = false
                textSize = 13f
                setTextColor(ink)
                minimumHeight = dp(44)
                background = GradientDrawable().apply {
                    setColor(surface)
                    setStroke(dp(1).coerceAtLeast(1), border)
                    cornerRadius = dp(10).toFloat()
                }
                setOnClickListener { reloadLoginPage() }
            }, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                topMargin = dp(12)
            })
        }
        fallbackPanel = ScrollView(activity).apply {
            setBackgroundColor(canvas)
            visibility = View.GONE
            addView(fallbackContent, ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        }

        val contentFrame = FrameLayout(activity).apply {
            addView(browser, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
            addView(fallbackPanel, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        }
        layout.addView(contentFrame, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
        val footer = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(8), dp(16), dp(12))
        }
        footer.addView(Button(activity).apply {
            text = "完成登录，读取书架"; isAllCaps = false; textSize = 15f
            setTextColor(Color.WHITE); minimumHeight = dp(50)
            background = GradientDrawable().apply { setColor(accent); cornerRadius = dp(14).toFloat() }
            setOnClickListener {
                val cookie = sessionCookie()
                if (cookie != null) finish(cookie)
                else hint.text = "请先完成手机号登录和验证，再点击下方按钮。"
            }
        }, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        footer.addView(TextView(activity).apply {
            text = "登录与人机验证请在官方页面内完成"; textSize = 11f
            setTextColor(muted); gravity = Gravity.CENTER; setPadding(0, dp(8), 0, 0)
        })
        layout.addView(footer)
        dialog = Dialog(activity, if (dark) android.R.style.Theme_Material_NoActionBar else
            android.R.style.Theme_Material_Light_NoActionBar).apply {
            setContentView(layout)
            setOnCancelListener { finish(null) }
            show()
            window?.setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
            window?.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        }
        browser.loadUrl(LOGIN_URL)
    }

    private fun detectChromiumMajor(browser: WebView): Int? {
        if (WebViewUpgradeState.upgraded && WebViewUpgradeState.activeMajor != null) {
            return WebViewUpgradeState.activeMajor
        }
        val pkgVersion = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            runCatching { WebView.getCurrentWebViewPackage()?.versionName }.getOrNull()
        } else {
            null
        }
        val ua = runCatching { browser.settings.userAgentString }.getOrNull()
        return FanqieWebViewCompat.parseChromiumMajor(pkgVersion, ua) ?: WebViewUpgradeState.activeMajor
    }

    private fun interceptHtmlForCompat(
        url: String,
        requestHeaders: Map<String, String>?,
    ): WebResourceResponse? = runCatching {
        val conn = openCompatConnection(url, requestHeaders, includeCookies = true)
        try {
            val code = conn.responseCode
            if (code !in 200..299) return null
            val contentType = conn.contentType.orEmpty().lowercase()
            if (!contentType.contains("text/html")) return null
            syncResponseCookies(url, conn)
            val html = conn.inputStream.bufferedReader(StandardCharsets.UTF_8).use { it.readText() }
            val patched = FanqieWebViewCompat.injectCompatPolyfill(html)
            val bytes = patched.toByteArray(StandardCharsets.UTF_8)
            WebResourceResponse(
                "text/html",
                "utf-8",
                code,
                conn.responseMessage?.takeIf { it.isNotBlank() } ?: "OK",
                extractSafeResponseHeaders(conn, forScript = false),
                ByteArrayInputStream(bytes),
            )
        } finally {
            conn.disconnect()
        }
    }.getOrNull()

    private fun interceptScriptForCompat(
        url: String,
        requestHeaders: Map<String, String>?,
    ): WebResourceResponse? {
        compatScriptCache[url]?.let { cached ->
            return WebResourceResponse(
                "application/javascript",
                "utf-8",
                cached.statusCode,
                cached.reasonPhrase,
                cached.headers,
                ByteArrayInputStream(cached.bytes),
            )
        }
        return runCatching {
            val conn = openCompatConnection(url, requestHeaders, includeCookies = false)
            try {
                val code = conn.responseCode
                if (code !in 200..299) return null
                val contentType = conn.contentType.orEmpty().lowercase()
                if (contentType.isNotEmpty() &&
                    !contentType.contains("javascript") &&
                    !contentType.contains("ecmascript") &&
                    !contentType.contains("octet-stream") &&
                    !contentType.contains("text/plain")
                ) {
                    return null
                }
                val raw = conn.inputStream.bufferedReader(StandardCharsets.UTF_8).use { it.readText() }
                val lowered = FanqieWebViewCompat.lowerLogicalAssignments(raw)
                val bytes = lowered.toByteArray(StandardCharsets.UTF_8)
                val headers = extractSafeResponseHeaders(conn, forScript = true)
                val reason = conn.responseMessage?.takeIf { it.isNotBlank() } ?: "OK"
                if (compatScriptCache.size < 24 && bytes.size <= 3 * 1024 * 1024) {
                    compatScriptCache[url] = CachedCompatScript(code, reason, headers, bytes)
                }
                WebResourceResponse(
                    "application/javascript",
                    "utf-8",
                    code,
                    reason,
                    headers,
                    ByteArrayInputStream(bytes),
                )
            } finally {
                conn.disconnect()
            }
        }.getOrNull()
    }

    private fun openCompatConnection(
        url: String,
        requestHeaders: Map<String, String>?,
        includeCookies: Boolean,
    ): HttpURLConnection {
        val conn = (URL(url).openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            connectTimeout = 15_000
            readTimeout = 20_000
            instanceFollowRedirects = true
        }
        requestHeaders?.forEach { (k, v) ->
            // Omit Accept-Encoding so HttpURLConnection handles gzip transparently.
            if (!k.equals("Accept-Encoding", ignoreCase = true) &&
                !k.equals("Host", ignoreCase = true) &&
                !k.equals("Cookie", ignoreCase = true)
            ) {
                conn.setRequestProperty(k, v)
            }
        }
        if (includeCookies) {
            val cookie = CookieManager.getInstance().getCookie(url)
            if (!cookie.isNullOrEmpty()) conn.setRequestProperty("Cookie", cookie)
        }
        return conn
    }

    private fun syncResponseCookies(url: String, conn: HttpURLConnection) {
        val cm = CookieManager.getInstance()
        conn.headerFields?.forEach { (name, values) ->
            if (name != null && name.equals("Set-Cookie", ignoreCase = true)) {
                values.forEach { cookie -> cm.setCookie(url, cookie) }
            }
        }
    }

    private fun extractSafeResponseHeaders(conn: HttpURLConnection, forScript: Boolean): Map<String, String> {
        val headers = LinkedHashMap<String, String>()
        conn.headerFields?.forEach { (name, values) ->
            if (name == null || values.isNullOrEmpty()) return@forEach
            val lower = name.lowercase()
            if (lower == "content-encoding" || lower == "content-length" ||
                lower == "transfer-encoding" || lower == "set-cookie"
            ) {
                return@forEach
            }
            if (forScript && lower == "content-type") return@forEach
            headers[name] = values.joinToString(", ")
        }
        if (forScript && headers.keys.none { it.equals("Access-Control-Allow-Origin", ignoreCase = true) }) {
            headers["Access-Control-Allow-Origin"] = "*"
        }
        return headers
    }

    private fun startViewportPolling() {
        viewportPoll?.let(handler::removeCallbacks)
        val poll = object : Runnable {
            override fun run() {
                if (webView == null || pending == null) return
                fitViewport(force = false)
                handler.postDelayed(this, 650)
            }
        }
        viewportPoll = poll
        handler.post(poll)
    }

    private fun fitViewport(force: Boolean) {
        val browser = webView ?: return
        if (!allowed(Uri.parse(browser.url ?: return))) return
        // Only layout metrics cross this boundary. Never access iframe contents,
        // input values, session storage, cookies or verification responses.
        browser.evaluateJavascript(VIEWPORT_SCRIPT) { raw ->
            if (webView !== browser || pending == null) return@evaluateJavascript
            val metrics = runCatching { JSONObject(raw) }.getOrNull() ?: return@evaluateJavascript
            if (!force && (!metrics.optBoolean("fit") || metrics.optBoolean("editing"))) return@evaluateJavascript
            if (metrics.optBoolean("verification")) {
                (browser.context.getSystemService(android.content.Context.INPUT_METHOD_SERVICE) as? InputMethodManager)
                    ?.hideSoftInputFromWindow(browser.windowToken, 0)
            }
            val factor = metrics.optDouble("factor", 1.0).toFloat()
            if (factor.isFinite() && factor < .98f) browser.zoomBy(factor.coerceIn(.1f, 1f))
            if (force && !metrics.optBoolean("verification")) browser.scrollTo(0, 0)
        }
    }

    private fun finish(cookie: String?) {
        val result = pending
        pending = null
        viewportPoll?.let(handler::removeCallbacks)
        viewportPoll = null
        blankCheck?.let(handler::removeCallbacks)
        blankCheck = null
        compatScriptCache.clear()
        dialog?.setOnCancelListener(null)
        dialog?.dismiss(); dialog = null
        webView?.apply {
            stopLoading()
            (parent as? ViewGroup)?.removeView(this)
            destroy()
        }
        webView = null
        // Preserve the official session; only clearSession performs logout.
        CookieManager.getInstance().flush()
        result?.success(cookie)
    }

    private fun sessionCookie(): String? =
        FanqieWebViewCompat.normalizeSessionCookie(CookieManager.getInstance().getCookie(OFFICIAL_HOME))

    private fun allowed(uri: Uri): Boolean {
        val host = uri.host.orEmpty().lowercase()
        return uri.scheme == "https" && uri.userInfo == null &&
            listOf("fanqienovel.com", "snssdk.com", "bytedance.com", "zijieapi.com").any {
                host == it || host.endsWith(".$it")
            }
    }

    companion object {
        private const val OFFICIAL_HOME = "https://fanqienovel.com/"
        private const val LOGIN_URL = "https://fanqienovel.com/main/writer/login"
        // Presentation-only check: reports only whether the body has rendered text
        // or visible interactive/media elements. Never reads input values or cookies.
        private val BLANK_CHECK_SCRIPT = """
            (function() {
              var body = document.body;
              if (!body) return true;
              var text = (body.innerText || '').replace(/\s+/g, '');
              if (text.length > 0) return false;
              var nodes = body.querySelectorAll('input,button,iframe,img,canvas,svg');
              for (var i = 0; i < nodes.length; i++) {
                var r = nodes[i].getBoundingClientRect();
                if (r.width > 0 && r.height > 0) return false;
              }
              return true;
            })()
        """.trimIndent()
        private val VIEWPORT_SCRIPT = """
            (() => {
              if (!window.__fqViewport) {
                window.__fqViewport = {sent: 0, seen: 0};
                const editable = el => el instanceof Element &&
                  (el.matches('input,textarea') || el.isContentEditable);
                document.addEventListener('focusin', event => {
                  // Typing supersedes a send click not yet consumed by polling.
                  if (editable(event.target)) window.__fqViewport.seen = window.__fqViewport.sent;
                }, true);
                document.addEventListener('click', event => {
                  if (editable(event.target)) return;
                  const path = event.composedPath ? event.composedPath() : [event.target];
                  const send = path.find(el => el instanceof Element &&
                    /^(发送验证码|获取验证码|重新发送)$/.test((el.textContent || '').replace(/\s+/g, '')));
                  if (!send) return;
                  if (editable(document.activeElement)) document.activeElement.blur();
                  window.__fqViewport.sent++;
                }, true);
              }
              const state = window.__fqViewport;
              const candidates = [...document.querySelectorAll(
                '[id*="captcha"],[class*="captcha"],iframe[src*="captcha"],iframe[src*="verify"],[id*="verify-bar"]')];
              const rects = candidates.map(el => el.getBoundingClientRect())
                .filter(r => r.width > 100 && r.height > 80 && r.bottom > 0 && r.right > 0);
              const width = Math.max(document.documentElement.scrollWidth, document.body ? document.body.scrollWidth : 0,
                ...rects.map(r => r.right + Math.max(0, -r.left)));
              const height = rects.length ? Math.max(...rects.map(r => r.height)) : 0;
              const viewport = window.visualViewport;
              const vw = viewport ? viewport.width : window.innerWidth;
              const vh = viewport ? viewport.height : window.innerHeight;
              const active = document.activeElement;
              const editing = active instanceof Element &&
                (active.matches('input,textarea') || active.isContentEditable);
              // Layout changes and captcha visibility never initiate a fit.
              const fit = state.sent !== state.seen && !editing;
              state.seen = state.sent;
              return {fit, editing, verification: rects.length > 0 || fit,
                factor: Math.min(1, vw / (width + 16), height > 0 ? vh / (height + 24) : 1)};
            })()
        """.trimIndent()
    }
}
