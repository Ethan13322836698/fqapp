package com.fqapp.fqapp

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * 应用内更新的安装桥。Dart 侧负责下载并校验 SHA-256，这里只做三件事：
 * 报告设备 ABI、检查/申请「安装未知应用」权限、把缓存目录里的 APK 交给系统安装器。
 *
 * 只接受 `cacheDir/app_update/` 下的 `.apk`，不会安装任意路径的文件。
 */
class AppInstallerPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private var context: Context? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "fqapp/app_installer")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        context = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val ctx = context
        if (ctx == null) {
            result.error("no_context", "Application context is unavailable", null)
            return
        }
        when (call.method) {
            "supportedAbis" -> result.success(Build.SUPPORTED_ABIS.toList())
            "canInstall" -> result.success(
                Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                    ctx.packageManager.canRequestPackageInstalls()
            )
            "openInstallSettings" -> {
                val intent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:${ctx.packageName}"),
                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                result.success(startSafely(ctx, intent))
            }
            "install" -> result.success(install(ctx, call.argument<String>("path")))
            else -> result.notImplemented()
        }
    }

    private fun install(ctx: Context, path: String?): Boolean {
        if (path.isNullOrEmpty()) return false
        val allowedDir = File(ctx.cacheDir, "app_update").canonicalFile
        val file = File(path).canonicalFile
        if (file.parentFile != allowedDir || !file.isFile || file.extension != "apk") {
            return false
        }
        val uri = FileProvider.getUriForFile(ctx, "${ctx.packageName}.updatefiles", file)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        return startSafely(ctx, intent)
    }

    private fun startSafely(ctx: Context, intent: Intent): Boolean = try {
        ctx.startActivity(intent)
        true
    } catch (error: Exception) {
        false
    }
}
