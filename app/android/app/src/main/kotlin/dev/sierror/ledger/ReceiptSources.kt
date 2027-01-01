package dev.sierror.ledger

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Process

/** Temporary grants only. Keep failed positions so a draft always points to its source image. */
internal class ReceiptSources private constructor(val images: List<Uri?>, val overLimit: Boolean = false) {
    companion object {
        const val LIMIT = 12

        fun picked(data: Intent) = extract(data, null)

        fun shared(context: Context, data: Intent): ReceiptSources? {
            if (data.type?.startsWith("image/") != true) return null
            return extract(data, context)
        }

        @Suppress("DEPRECATION")
        private fun extract(data: Intent, sender: Context?): ReceiptSources? {
            // Android can mirror EXTRA_STREAM into ClipData. Choose the complete
            // representation instead of adding it twice. Never flatten to data.data.
            val extra = if (sender == null) null else data.extras?.get(Intent.EXTRA_STREAM)
            val streams = extra as? List<*>
            val clip = data.clipData
            val size = maxOf(streams?.size ?: 0, clip?.itemCount ?: 0)
            if (size > LIMIT) return ReceiptSources(emptyList(), overLimit = true)
            val single = extra as? Uri ?: data.data
            if (size == 0 && single == null) return null
            val sources = List(maxOf(1, size)) { i ->
                val uri = when {
                    size == 0 -> single
                    streams?.size == size -> streams[i] as? Uri
                    else -> clip?.getItemAt(i)?.uri
                }
                when {
                    uri?.scheme != "content" -> null
                    sender == null -> uri
                    runCatching {
                        sender.checkUriPermission(
                            uri, Process.myPid(), Process.myUid(), Intent.FLAG_GRANT_READ_URI_PERMISSION
                        ) == PackageManager.PERMISSION_GRANTED
                    }.getOrDefault(false) -> uri
                    else -> null
                }
            }
            if (sender != null && sources.all { it == null }) return null
            return ReceiptSources(sources)
        }
    }
}
