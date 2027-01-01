package dev.sierror.ledger

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FilterInputStream
import java.nio.file.Files
import java.util.concurrent.CancellationException
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

/** Optional arguments: local Ledger ZIP, then the pinned X-ASR upstream tar.bz2. */
fun main(args: Array<String>) {
    val tmp = Files.createTempDirectory("ledger-speech-test").toFile()
    val root = tmp.resolve("speech")
    val store = SpeechArchive(root)
    val entries = listOf("tokens.txt", "decoder.onnx", "encoder.int8.onnx",
        "joiner.int8.onnx", "Apache-2.0.txt", "NOTICE.txt")
    fun invalid(name: String = "tokens.txt", size: Int = 59240): ByteArray {
        val out = ByteArrayOutputStream()
        ZipOutputStream(out).use { zip ->
            for ((index, entry) in entries.withIndex()) {
                zip.putNextEntry(ZipEntry(if (index == 0) name else entry))
                zip.write(ByteArray(if (index == 0) size else 1))
                zip.closeEntry()
            }
        }
        return out.toByteArray()
    }
    fun reject(bytes: ByteArray, length: Long = bytes.size.toLong()) {
        val active = if (store.ready) store.open { it } else null
        val error = runCatching {
            store.install(ByteArrayInputStream(bytes), length, {}, progress = {})
        }.exceptionOrNull()
        check(error is IllegalArgumentException || error is java.util.zip.ZipException)
        check(!root.resolve("incoming.part").exists() && !tmp.resolve("outside").exists())
        if (active == null) check(!store.ready)
        else check(store.open { it } == active)
    }
    try {
        check(!store.ready && runCatching { store.open { it } }.isFailure)
        val zeros = invalid()
        reject(zeros, Long.MAX_VALUE)
        reject(zeros, zeros.size - 1L)
        reject(zeros.copyOf(zeros.size - 4))
        reject(zeros + 0.toByte(), -1L)
        reject(invalid("../../outside"))
        reject(invalid("tokens.txt", 59241))
        reject(invalid("other.txt"))
        reject(zeros) // right first name, length and CRC, wrong SHA-256
        for (source in SpeechSource.values()) {
            for (length in listOf(-1L, source.size + 1L)) {
                val error = runCatching {
                    store.install(zeros.inputStream(), length, {}, source = source) {}
                }.exceptionOrNull()
                check(error is IllegalArgumentException && !store.ready)
            }
        }
        var cancelled = false
        val stopped = runCatching {
            store.install(zeros.inputStream(), -1L, {
                if (cancelled) throw CancellationException()
            }) { cancelled = true }
        }.exceptionOrNull()
        check(stopped is CancellationException && !store.ready)

        if (args.isNotEmpty()) {
            val file = File(args[0])
            fun deploy(
                archive: File = file, source: SpeechSource? = null, cancelAt: Double = 2.0,
                changeHeader: Boolean = false, length: Long = archive.length(),
            ) {
                var last = 0.0
                val input = object : FilterInputStream(archive.inputStream()) {
                    var first = true
                    override fun read(bytes: ByteArray, off: Int, len: Int): Int {
                        val n = super.read(bytes, off, len)
                        // Only the local ZIP timestamp changes. CRCs, directory and
                        // model bytes stay valid, but the download digest must fail.
                        if (first && changeHeader && n > 10)
                            bytes[off + 10] = (bytes[off + 10].toInt() xor 1).toByte()
                        first = false
                        return n
                    }
                }
                input.use {
                    store.install(input, length, {
                        if (last >= cancelAt) throw CancellationException()
                    }, source = source) {
                        check(it in last..1.0)
                        last = it
                    }
                }
                check(store.ready && last >= .989)
                val expected = if (source == SpeechSource.MODELSCOPE) entries.take(4) else entries
                store.open { dir -> check(dir.list()!!.toSet() == expected.toSet()) }
            }
            deploy(changeHeader = true)
            val original = store.open { it }
            reject(zeros)
            check(runCatching { deploy(cancelAt = .989) }.exceptionOrNull() is CancellationException)
            val github = SpeechSource.GITHUB
            if (file.length() == github.size) {
                check(runCatching {
                    deploy(source = github, changeHeader = true)
                }.exceptionOrNull() is IllegalArgumentException)
            }
            check(store.open { it } == original && !root.resolve("incoming.part").exists())
            // Locally generated ZIPs are not guaranteed to be byte-identical to GitHub.
            if (file.length() == github.size && args.size > 1) deploy(source = github)
            else deploy()
            check(store.open { it } != original && !original.exists())
            if (args.size > 1) {
                val upstream = File(args[1])
                val source = SpeechSource.MODELSCOPE
                val active = store.open { it }
                check(runCatching {
                    deploy(upstream, source, changeHeader = true)
                }.exceptionOrNull() is IllegalArgumentException)
                check(runCatching {
                    deploy(upstream, source, cancelAt = .805)
                }.exceptionOrNull() is CancellationException)
                check(store.open { it } == active && !root.resolve("incoming.part").exists())
                deploy(upstream, source, length = -1L)
                check(!active.exists() && store.ready)
            }
            store.open { it.resolve("tokens.txt").writeText("short") }
            check(!store.ready)
        }
        check(store.remove() && store.remove() && !store.ready)
        println("Speech archive checks passed (ZIP: ${args.isNotEmpty()}, tar.bz2: ${args.size > 1})")
    } finally {
        tmp.deleteRecursively()
    }
}
