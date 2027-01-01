package dev.sierror.ledger

import java.net.URI
import java.nio.file.Files
import java.security.MessageDigest
import java.util.concurrent.CancellationException

/** Deterministic offline checks: metadata, redirects, byte limits and verified-cache reuse. */
fun main() {
    val data = ByteArray(1_048_576) { (it % 113).toByte() }
    val sha = MessageDigest.getInstance("SHA-256").digest(data).joinToString("") { "%02x".format(it) }
    val request = mapOf<String, Any>("repo" to "heyeqi516-web/Ledgerlens-App", "version" to "v1.12.0",
        "name" to "Ledgerlens-1.12.0.apk", "size" to data.size, "sha256" to sha)
    val asset = UpdateAsset.parse(request)
    fun reject(code: String = "updateVerify", test: () -> Unit) {
        val failure = runCatching(test).exceptionOrNull()
        check(failure is UpdateFailure && failure.code == code) { "Expected $code" }
    }
    check(asset.source.toString() == "https://github.com/heyeqi516-web/Ledgerlens-App/releases/download/v1.12.0/Ledgerlens-1.12.0.apk")
    check(UpdateAsset.parse(request + ("size" to 268435456L)).size == 268435456L)
    for (bad in listOf("repo" to "Sierror0908/Ledger", "version" to "1.12.0", "version" to "v01.12.0",
        "name" to "Ledger-1.12.0.apk", "name" to "../Ledgerlens-1.12.0.apk", "name" to "Ledgerlens-1.11.0.apk", "size" to 1048575,
        "size" to 268435457L, "size" to data.size.toDouble(), "sha256" to sha.uppercase(),
        "sha256" to "abc")) {
        reject { UpdateAsset.parse(request + bad) }
    }
    check(asset.permits(asset.source))
    check(asset.permits(URI("https://release-assets.githubusercontent.com/github-production-release-asset/test?a=1")))
    for (url in listOf("http://release-assets.githubusercontent.com/a", "https://github.com/any/other",
        "https://user@objects.githubusercontent.com/test", "https://objects.githubusercontent.com:8443/test",
        "https://evil.githubusercontent.com/asset", "https://release-assets.githubusercontent.com.invalid/file",
        "https://github.com/Sierror0908/Ledger/releases/download/v1.12.0/Ledger-1.12.0.apk")) check(!asset.permits(URI(url)))
    asset.requireNewer("1.9.9")
    for (old in listOf("1.12.0", "1.12.1", "2.0.0", "broken", null)) {
        reject("updateMismatch") { asset.requireNewer(old) }
    }
    fun verify(pkg: String = UpdateAsset.packageId, name: String = asset.version, code: Long = 7,
        before: Set<String> = setOf("one"), after: Set<String> = setOf("one")) =
        asset.validateApk(pkg, name, 6L, code, before, after)
    verify()
    reject("updateMismatch") { verify(pkg = "dev.sierror.ledger") }
    reject("updateMismatch") { verify(pkg = "dev.sierror.ledger.stable") }
    reject("updateMismatch") { verify(name = "1.12.1") }
    reject("updateMismatch") { verify(code = 6) }
    reject { verify(before = emptySet(), after = emptySet()) }
    reject { verify(after = setOf("one", "extra")) }

    val root = Files.createTempDirectory("ledger-apk-test").toFile()
    try {
        val cache = UpdateCache(root)
        var requests = 0
        var inspected = 0
        fun fetch(bytes: ByteArray, cancel: Boolean = false, mismatch: Boolean = false) {
            var last = 0.0
            cache.download(asset, {
                if (cancel && last > .3) throw CancellationException()
            }, {
                check(it in last..1.0)
                last = it
            }, {
                check(it.extension == "apk")
                if (mismatch) throw UpdateFailure("updateMismatch")
                inspected++
            }) { consume -> requests++; consume(bytes.inputStream()) }
        }
        reject { fetch(data.copyOf(data.size - 1)) }
        reject { fetch(data.copyOf(data.size + 1)) }
        reject { fetch(ByteArray(data.size)) }
        reject("updateMismatch") { fetch(data, mismatch = true) }
        check(runCatching { fetch(data, cancel = true) }.exceptionOrNull() is CancellationException)
        check(!root.resolve("pending.apk").exists() && root.resolve("ready").list()!!.isEmpty())
        fetch(data)
        val first = requests
        fetch(data)
        check(first == requests && inspected == 2)
        val cached = cache.validate(asset, {}, {})
        check(cached.parentFile == root.resolve("ready"))
        cached.writeBytes(ByteArray(data.size))
        reject { cache.validate(asset, {}, {}) }
        fetch(data)
        check(requests == first + 1 && cached.readBytes().contentEquals(data))
    } finally {
        root.deleteRecursively()
    }
    println("Update asset checks passed")
}
