package dev.sierror.ledger

import java.net.URI

private const val model = "sherpa-onnx-x-asr-480ms-streaming-zipformer-transducer-zh-en-int8"

/** Each opt-in route has its own archive, digest and redirect boundary. */
internal enum class SpeechSource(
    val action: String, val url: String, val size: Long, val sha256: String,
) {
    MODELSCOPE(
        "download",
        "https://modelscope.cn/models/adaada88/$model/resolve/2f67f3ee5f49f7efdc20cff7a1c2aefddefc9c23/$model-2026-06-05.tar.bz2",
        134369642L,
        "14919f03b74d9001fc8f2689c2ab1ea42c436db269e8c809144492f41612bfff",
    ),
    GITHUB(
        "github",
        "https://github.com/Sierror0908/Ledger/releases/download/v1.1.1/Ledger-voice-xasr-v1.zip",
        129504388L,
        "d94e464e068b4dfab829fcb7aa7178ae67acd3d4a2742e86f9c2694d64def74b",
    );

    val origin: URI = URI(url)

    fun permits(uri: URI): Boolean {
        val host = uri.host ?: return false
        if (uri.scheme != "https" || uri.rawUserInfo != null || uri.rawFragment != null ||
            (uri.rawAuthority != host && uri.rawAuthority != "$host:443")) return false
        if (host == origin.host) return uri.rawPath == origin.rawPath && uri.rawQuery == null
        return when (this) {
            MODELSCOPE -> host in modelHosts &&
                uri.rawPath == "/prod/lfs-objects/${sha256.take(2)}/${sha256.substring(2, 4)}/${sha256.drop(4)}"
            GITHUB -> host == "release-assets.githubusercontent.com" &&
                githubPath.matches(uri.rawPath.orEmpty())
        }
    }

    // Chunked responses have no length header. SpeechArchive still requires
    // exactly 'size' bytes and the pinned digest before publishing a slot.
    fun acceptsLength(header: String?) = header == null || header == size.toString()

    companion object {
        private val modelHosts = setOf("cdn-lfs-cn-1.modelscope.cn", "cdn-lfs-cn-2.modelscope.cn",
            "cdn-lfs-cn-3.modelscope.cn")
        private val githubPath = Regex("/github-production-release-asset/1517769300/[0-9a-f-]{36}")
        fun fromAction(action: Any?) = values().firstOrNull { it.action == action }
    }
}
