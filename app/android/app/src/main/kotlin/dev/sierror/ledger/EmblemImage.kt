package dev.sierror.ledger

import android.content.ContentResolver
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.net.Uri
import android.util.Base64
import androidx.exifinterface.media.ExifInterface
import java.io.ByteArrayOutputStream
import java.io.IOException

/** Only a thumbnail is kept. No URI grant, original file, EXIF or path is persisted. */
internal object EmblemImage {
    private const val EDGE = 160
    private const val MAX_INPUT = 24 * 1024 * 1024

    fun thumbnail(resolver: ContentResolver, uri: Uri, card: Boolean = false): String {
        val width = if (card) 1080 else EDGE
        val height = if (card) 681 else EDGE
        val bytes = resolver.openInputStream(uri)?.use { input ->
            val buffer = ByteArray(32768)
            val output = ByteArrayOutputStream()
            while (true) {
                val n = input.read(buffer)
                if (n < 0) break
                if (output.size() + n > MAX_INPUT) throw IOException()
                output.write(buffer, 0, n)
            }
            output.toByteArray()
        } ?: throw IOException()
        val info = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, info)
        if (info.outWidth !in 1..32768 || info.outHeight !in 1..32768) throw IOException()
        var factor = 1
        val maxEdge = if (card) 2160 else 768
        while (maxOf(info.outWidth, info.outHeight) / factor > maxEdge) factor *= 2
        val source = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply {
            inSampleSize = factor
        }) ?: throw IOException()
        val target = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        try {
            val orientation = runCatching {
                bytes.inputStream().use {
                    ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)
                }
            }.getOrDefault(1)
            val transposed = orientation in 5..8
            val scale = maxOf(
                width.toFloat() / (if (transposed) source.height else source.width),
                height.toFloat() / (if (transposed) source.width else source.height)
            )
            val transform = Matrix().apply {
                postTranslate(-source.width * .5f, -source.height * .5f)
                if (orientation in listOf(2, 4, 5, 7)) postScale(-1f, 1f)
                postRotate(when (orientation) {
                    3, 4 -> 180f
                    6, 7 -> 90f
                    5, 8 -> -90f
                    else -> 0f
                })
                postScale(scale, scale)
                postTranslate(width * .5f, height * .5f)
            }
            Canvas(target).drawBitmap(source, transform, Paint(Paint.FILTER_BITMAP_FLAG))
            if (card) {
                val cover = ByteArrayOutputStream()
                for (quality in intArrayOf(90, 80, 65, 45)) {
                    cover.reset()
                    if (!target.compress(Bitmap.CompressFormat.JPEG, quality, cover)) throw IOException()
                    if (cover.size() <= 384000) return Base64.encodeToString(cover.toByteArray(), Base64.NO_WRAP)
                }
                throw IOException()
            }
            val png = ByteArrayOutputStream()
            if (!target.compress(Bitmap.CompressFormat.PNG, 100, png) || png.size() > 120000) throw IOException()
            return Base64.encodeToString(png.toByteArray(), Base64.NO_WRAP)
        } finally {
            target.recycle()
            source.recycle()
        }
    }
}
