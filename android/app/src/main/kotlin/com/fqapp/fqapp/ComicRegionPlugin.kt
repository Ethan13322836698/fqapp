package com.fqapp.fqapp

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapRegionDecoder
import android.graphics.Rect
import android.media.ExifInterface
import android.os.Build
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.math.ceil

/** Optional detail layer for offline JPEG strips. Never return file names or errors. */
class ComicRegionPlugin : FlutterPlugin {
    private lateinit var channel: MethodChannel

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val messenger = binding.binaryMessenger
        val context = binding.applicationContext
        val roots by lazy {
            listOfNotNull(context.applicationInfo.dataDir, context.getExternalFilesDir(null)?.path)
                .map { File(it).canonicalPath + File.separator }
        }
        channel = MethodChannel(
            messenger, "fqapp/comic-region",
            io.flutter.plugin.common.StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        )
        channel.setMethodCallHandler { call, result ->
            if (call.method != "decode") {
                result.notImplemented()
            } else {
                val bytes = try {
                    val file = File(requireNotNull(call.argument<String>("path"))).canonicalFile
                    val bounds = requireNotNull(call.argument<List<Double>>("rect"))
                    if (roots.any { file.path.startsWith(it) }) decode(file, bounds) else null
                } catch (_: Exception) {
                    null
                } catch (_: OutOfMemoryError) {
                    null
                }
                result.success(bytes)
            }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    @Suppress("DEPRECATION")
    internal fun decode(file: File, bounds: List<Double>): ByteArray? {
        if (!file.isFile || file.length() !in 1L..16_777_216L) return null
        if (bounds.size != 4 || bounds.any { !it.isFinite() || it !in 0.0..1.0 }) return null
        if (bounds[0] >= bounds[2] || bounds[1] >= bounds[3]) return null
        if (Build.VERSION.SDK_INT < 24) return null
        file.inputStream().use { if (it.read() != 255 || it.read() != 216) return null }
        val orientation = ExifInterface(file.path).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)
        if (orientation != 1) return null
        val decoder = BitmapRegionDecoder.newInstance(file.path, false) ?: return null
        try {
            val w = decoder.width
            val h = decoder.height
            val rect = Rect(
                (bounds[0] * w).toInt(), (bounds[1] * h).toInt(),
                ceil(bounds[2] * w).toInt(), ceil(bounds[3] * h).toInt(),
            )
            if (rect.isEmpty) return null
            val options = BitmapFactory.Options().apply {
                inSampleSize = comicRegionSample(rect.width(), rect.height())
            }
            val bitmap = decoder.decodeRegion(rect, options) ?: return null
            try {
                val out = ByteArrayOutputStream()
                if (!bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)) return null
                return out.toByteArray()
            } finally {
                bitmap.recycle()
            }
        } finally {
            decoder.recycle()
        }
    }
}

internal fun comicRegionSample(width: Int, height: Int): Int {
    var sample = 1
    while (true) {
        val w = (width.toLong() + sample - 1) / sample
        val h = (height.toLong() + sample - 1) / sample
        if (w <= 4096 && h <= 4096 && w * h <= 2_097_152L) return sample
        sample *= 2
    }
}
