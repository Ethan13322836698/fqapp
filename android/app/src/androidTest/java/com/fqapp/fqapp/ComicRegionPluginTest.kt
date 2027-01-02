package com.fqapp.fqapp

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ComicRegionPluginTest {
    @Test fun onlyBottomRowsOfExtensionlessJpegAreReturned() {
        val dir = InstrumentationRegistry.getInstrumentation().targetContext.cacheDir
        val file = File.createTempFile("comic", "", dir)
        val strip = Bitmap.createBitmap(128, 2048, Bitmap.Config.ARGB_8888)
        try {
            strip.eraseColor(Color.RED)
            Canvas(strip).drawRect(0f, 1792f, 128f, 2048f, Paint().apply { color = Color.BLUE })
            file.outputStream().use { assertTrue(strip.compress(Bitmap.CompressFormat.JPEG, 95, it)) }
            val plugin = ComicRegionPlugin()
            val bounds = listOf(0.0, 0.875, 1.0, 1.0)
            val data = requireNotNull(plugin.decode(file, bounds))
            val tile = requireNotNull(BitmapFactory.decodeByteArray(data, 0, data.size))
            try {
                assertEquals(128, tile.width)
                assertEquals(256, tile.height)
                assertTrue(Color.blue(tile.getPixel(64, 128)) > 240)
            } finally {
                tile.recycle()
            }
            assertNull(plugin.decode(file, listOf(0.0, 0.8, 1.0, 0.2)))
            file.writeText("not an image")
            assertNull(plugin.decode(file, bounds))
        } finally {
            strip.recycle()
            file.delete()
        }
    }
}
