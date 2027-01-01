package dev.sierror.ledger

import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.net.URI
import java.security.MessageDigest

internal class UpdateFailure(val code: String) : IOException(code)

/** No caller-supplied URL, filesystem path or unconstrained version string. */
internal class UpdateAsset private constructor(
    val version: String, val name: String, val size: Long, val sha256: String,
) {
    companion object {
        private const val repo = "Sierror0908/Ledger"
        private const val number = "(?:0|[1-9][0-9]{0,5})"
        private val release = Regex("$number\\.$number\\.$number")
        private val digest = Regex("[a-f0-9]{64}")
        const val packageId = "dev.sierror.ledger.stable"
        const val browserMirror = "https://sierror.lanzout.com/b0j25q14d"
        private val githubAssets = setOf(
            "release-assets.githubusercontent.com",
            "objects.githubusercontent.com",
            "github-releases.githubusercontent.com",
        )

        fun parse(arguments: Any?): UpdateAsset {
            fun invalid(): Nothing = throw UpdateFailure("updateVerify")
            val data = arguments as? Map<*, *> ?: invalid()
            if (data["repo"] != repo) invalid()
            val tag = data["version"] as? String ?: invalid()
            val version = tag.removePrefix("v")
            if (version == tag || !release.matches(version)) invalid()
            val name = data["name"] as? String ?: invalid()
            val hash = data["sha256"] as? String ?: invalid()
            val size = when (val bytes = data["size"]) {
                is Int -> bytes.toLong()
                is Long -> bytes
                else -> invalid()
            }
            if ("mirror" in data && data["mirror"] != false) invalid()
            if (name != "Ledger-$version.apk" || !digest.matches(hash) ||
                size !in 1_048_576L..268_435_456L) invalid()
            return UpdateAsset(version, name, size, hash)
        }
    }

    val source = URI("https://github.com/$repo/releases/download/v$version/$name")

    fun permits(uri: URI): Boolean {
        if (uri.scheme != "https" || uri.host == null || uri.rawAuthority != uri.host ||
            uri.rawFragment != null || uri.rawUserInfo != null) return false
        if (uri.host == source.host) return uri.rawPath == source.rawPath
        return uri.host in githubAssets
    }

    fun requireNewer(installed: String?) {
        if (installed == null || !release.matches(installed)) throw UpdateFailure("updateMismatch")
        val old = installed.split('.')
        val next = version.split('.')
        for (i in old.indices) {
            val compare = next[i].toInt().compareTo(old[i].toInt())
            if (compare > 0) return
            if (compare < 0) break
        }
        throw UpdateFailure("updateMismatch")
    }

    fun validateApk(
        packageName: String?, versionName: String?, installedCode: Long, candidateCode: Long,
        installedSigners: Set<String>, candidateSigners: Set<String>,
    ) {
        if (packageName != packageId || version != versionName || installedCode <= 0 ||
            candidateCode <= installedCode) throw UpdateFailure("updateMismatch")
        if (installedSigners.isEmpty() || installedSigners != candidateSigners) {
            throw UpdateFailure("updateVerify")
        }
    }
}

/** Only the verified directory is published via FileProvider. All access runs on one worker. */
internal class UpdateCache(private val root: File) {
    private val ready = root.resolve("ready")
    private val partial = root.resolve("pending.apk")

    private fun file(asset: UpdateAsset) = ready.resolve(asset.sha256 + ".apk")

    private inline fun <T> storage(block: () -> T): T = try {
        block()
    } catch (_: IOException) {
        throw UpdateFailure("updateStorage")
    }

    private fun read(
        asset: UpdateAsset, input: InputStream, checkActive: () -> Unit,
        output: FileOutputStream? = null, progress: (Double) -> Unit = {},
    ) {
        val hash = MessageDigest.getInstance("SHA-256")
        val bytes = ByteArray(64 * 1024)
        var count = 0L
        while (true) {
            checkActive()
            val n = input.read(bytes)
            if (n < 0) break
            count += n
            if (n == 0 || count > asset.size) throw UpdateFailure("updateVerify")
            if (output != null) storage { output.write(bytes, 0, n) }
            hash.update(bytes, 0, n)
            progress(.98 * count / asset.size)
        }
        if (count != asset.size || hash.digest().joinToString("") { "%02x".format(it) } != asset.sha256) {
            throw UpdateFailure("updateVerify")
        }
    }

    fun validate(asset: UpdateAsset, checkActive: () -> Unit, inspect: (File) -> Unit): File {
        checkActive()
        val target = file(asset)
        if (!target.isFile || target.length() != asset.size) throw UpdateFailure("updateVerify")
        target.inputStream().use { read(asset, it, checkActive) }
        checkActive()
        inspect(target)
        return target
    }

    fun download(
        asset: UpdateAsset, checkActive: () -> Unit, progress: (Double) -> Unit,
        inspect: (File) -> Unit, fetch: ((InputStream) -> Unit) -> Unit,
    ) {
        partial.delete()
        val target = file(asset)
        if (target.exists()) {
            try {
                validate(asset, checkActive, inspect)
                return
            } catch (failure: IOException) {
                if (failure is UpdateFailure && failure.code == "updateMismatch") throw failure
                target.delete()
            }
        }
        checkActive()
        if ((!ready.isDirectory && !ready.mkdirs()) || ready.usableSpace < asset.size + 8_388_608L) {
            throw UpdateFailure("updateStorage")
        }
        try {
            fetch { input ->
                storage { partial.outputStream() }.use { output ->
                    read(asset, input, checkActive, output, progress)
                    storage { output.fd.sync() }
                }
            }
            checkActive()
            if (partial.length() != asset.size) throw UpdateFailure("updateVerify")
            inspect(partial)
            checkActive()
            if (!partial.renameTo(target)) throw UpdateFailure("updateStorage")
            ready.listFiles()?.forEach { if (it != target && it.isFile) it.delete() }
        } finally {
            partial.delete()
        }
    }
}
