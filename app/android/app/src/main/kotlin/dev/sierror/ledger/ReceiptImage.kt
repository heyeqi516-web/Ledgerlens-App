package dev.sierror.ledger

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri

/** One image in memory, one pair of local models per batch. No gallery permission or cache. */
internal object ReceiptImage {
    private const val PIXELS = 4_200_000L
    private const val EDGE = 4096

    fun readAll(context: Context, images: List<Uri?>, cancelled: () -> Boolean): List<String> {
        require(images.size in 1..ReceiptSources.LIMIT)
        if (cancelled()) return emptyList()
        val assets = context.assets
        return ReceiptOcr.open { name -> assets.open("ocr/$name.onnx").use { it.readBytes() } }.use { ocr ->
            images.map { uri ->
                if (cancelled()) return emptyList()
                try {
                    if (uri == null) "" else recognize(context, uri, ocr, cancelled)
                } catch (_: Exception) {
                    // An unreadable item retains its position in the review sheet.
                    ""
                }
            }
        }
    }

    private fun recognize(
        context: Context, uri: Uri, ocr: ReceiptOcr, cancelled: () -> Boolean,
    ): String {
        require(uri.scheme == "content")
        val resolver = context.contentResolver
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        resolver.openInputStream(uri)!!.use { BitmapFactory.decodeStream(it, null, bounds) }
        require(bounds.outWidth in 48..12000 && bounds.outHeight in 48..16000)
        val options = BitmapFactory.Options().apply {
            inPreferredConfig = Bitmap.Config.ARGB_8888
            inSampleSize = 1
            while (maxOf(bounds.outHeight, bounds.outWidth) / inSampleSize > EDGE ||
                bounds.outWidth.toLong() * bounds.outHeight / inSampleSize / inSampleSize > PIXELS) {
                inSampleSize *= 2
            }
        }
        if (cancelled()) return ""
        val image = resolver.openInputStream(uri)!!.use { BitmapFactory.decodeStream(it, null, options) }
            ?: return ""
        val w = image.width
        val h = image.height
        val pixels = try {
            require(w.toLong() * h <= 4_300_000L && maxOf(w, h) <= EDGE + 1)
            IntArray(w * h).also { image.getPixels(it, 0, w, 0, 0, w, h) }
        } finally {
            image.recycle()
        }
        return ocr.read(pixels, w, h, cancelled)
    }
}
