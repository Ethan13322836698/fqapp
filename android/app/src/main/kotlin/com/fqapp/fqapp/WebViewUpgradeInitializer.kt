package com.fqapp.fqapp

import android.app.ActivityManager
import android.app.Application
import android.content.Context
import android.os.Build
import android.os.Process
import android.util.Log
import android.webkit.WebView
import androidx.startup.Initializer
import com.norman.webviewup.lib.WebViewReplace
import com.norman.webviewup.lib.WebViewReplaceException

internal data class WebViewCandidate(
    val packageName: String,
    val versionName: String?,
    val major: Int?,
)

internal object WebViewUpgradePolicy {
    // Devices on Chromium < 100 (e.g. Android 11 e-ink readers stuck on WebView 83)
    // benefit from swapping in-process to a sideloaded modern WebView/Chrome APK.
    const val MIN_UPGRADE_MAJOR = 100
    const val MIN_FALLBACK_UPGRADE_MAJOR = 85

    val UPGRADE_CANDIDATES = listOf(
        "com.google.android.webview",
        "com.google.android.webview.beta",
        "com.google.android.webview.dev",
        "com.google.android.webview.canary",
        "com.android.chrome",
    )

    fun selectCandidate(
        systemPackage: String?,
        systemMajor: Int?,
        installedCandidates: List<WebViewCandidate>,
    ): WebViewCandidate? {
        if (systemMajor == null || systemMajor >= MIN_UPGRADE_MAJOR) return null
        val eligible = installedCandidates.filter { candidate ->
            candidate.packageName != systemPackage && candidate.major != null
        }
        // Prefer the first candidate in channel priority order that meets MIN_UPGRADE_MAJOR.
        val preferred = eligible.firstOrNull { (it.major ?: 0) >= MIN_UPGRADE_MAJOR }
        if (preferred != null) return preferred
        // Otherwise pick the newest installed candidate strictly newer than systemMajor and >= 85.
        return eligible
            .filter { (it.major ?: 0) > systemMajor && (it.major ?: 0) >= MIN_FALLBACK_UPGRADE_MAJOR }
            .maxByOrNull { it.major ?: 0 }
    }
}

internal object WebViewUpgradeState {
    @Volatile var systemPackage: String? = null
    @Volatile var systemMajor: Int? = null
    @Volatile var activePackage: String? = null
    @Volatile var activeMajor: Int? = null
    @Volatile var upgraded: Boolean = false
    @Volatile var error: String? = null
}

/**
 * Bootstraps before Application.onCreate via androidx.startup — the only window
 * where Android allows swapping the in-process WebView provider before any
 * WebView is instantiated. On devices whose system WebView is locked to an old
 * Chromium build (e.g. Moaan / Onyx e-ink readers on WebView 83), redirects
 * this app process to a sideloaded newer WebView or Chrome package if present.
 */
class WebViewUpgradeInitializer : Initializer<Unit> {
    override fun create(context: Context) {
        if (!isMainProcess(context)) return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        try {
            val sysPkgInfo = WebView.getCurrentWebViewPackage()
            val sysPkg = sysPkgInfo?.packageName
            val sysMajor = FanqieWebViewCompat.parseChromiumMajor(sysPkgInfo?.versionName)
            WebViewUpgradeState.systemPackage = sysPkg
            WebViewUpgradeState.systemMajor = sysMajor
            WebViewUpgradeState.activePackage = sysPkg
            WebViewUpgradeState.activeMajor = sysMajor

            val installed = WebViewUpgradePolicy.UPGRADE_CANDIDATES.mapNotNull { pkg ->
                runCatching {
                    val info = context.packageManager.getPackageInfo(pkg, 0)
                    WebViewCandidate(
                        packageName = pkg,
                        versionName = info.versionName,
                        major = FanqieWebViewCompat.parseChromiumMajor(info.versionName),
                    )
                }.getOrNull()
            }

            val chosen = WebViewUpgradePolicy.selectCandidate(sysPkg, sysMajor, installed)
            if (chosen == null) {
                Log.i(TAG, "System WebView $sysPkg ($sysMajor) kept; no newer candidate selected.")
                return
            }

            Log.i(TAG, "Upgrading in-process WebView: $sysPkg ($sysMajor) -> ${chosen.packageName} (${chosen.major})")
            val targetInfo = context.packageManager.getPackageInfo(chosen.packageName, 0)
            WebViewReplace.replace(context, targetInfo)
            WebViewUpgradeState.upgraded = true
            WebViewUpgradeState.activePackage = WebViewReplace.getReplaceWebViewPackageName() ?: chosen.packageName
            WebViewUpgradeState.activeMajor =
                FanqieWebViewCompat.parseChromiumMajor(WebViewReplace.getReplaceWebViewVersion()) ?: chosen.major
            Log.i(
                TAG,
                "In-process WebView upgraded to ${WebViewUpgradeState.activePackage} (${WebViewUpgradeState.activeMajor})",
            )
        } catch (e: WebViewReplaceException) {
            WebViewUpgradeState.error = e.message
            Log.w(TAG, "In-process WebView upgrade failed; keeping system WebView", e)
        } catch (t: Throwable) {
            WebViewUpgradeState.error = t.message
            Log.w(TAG, "Unexpected error during WebView upgrade bootstrap; keeping system WebView", t)
        }
    }

    override fun dependencies(): List<Class<out Initializer<*>>> = emptyList()

    private fun isMainProcess(context: Context): Boolean {
        val expected = context.packageName
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            return expected == Application.getProcessName()
        }
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager ?: return true
        val pid = Process.myPid()
        val processes = am.runningAppProcesses ?: return true
        return processes.firstOrNull { it.pid == pid }?.processName == expected
    }

    companion object {
        private const val TAG = "FqappWebViewUpgrade"
    }
}
