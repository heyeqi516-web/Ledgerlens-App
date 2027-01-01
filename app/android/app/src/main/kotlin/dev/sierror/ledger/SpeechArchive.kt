package dev.sierror.ledger

import org.apache.commons.compress.compressors.bzip2.BZip2CompressorInputStream
import java.io.DataInputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.MessageDigest
import java.util.zip.CRC32
import java.util.zip.ZipException
import java.util.zip.ZipFile

/** One serial installer. Only a complete, pinned slot is made visible to the recognizer. */
internal class SpeechArchive(private val root: File) {
    class Storage : IOException()

    companion object {
        private data class Part(val size: Long, val sha: String)
        private val parts = mapOf(
            "encoder.int8.onnx" to Part(155278641L, "7cbe8ee82e9124b30f7b4ca3df0d35b1e72ab7d45feed4143119b173e674de4e"),
            "decoder.onnx" to Part(11309084L, "fd2ac10c5936a1411f7a68e669e8cfec882b17791dd2ca44ab9baf69bb8ab855"),
            "joiner.int8.onnx" to Part(2581422L, "82e88dad29301e29144565cd3b7347fa163f07ddb30ea60346b7c4c536adf4ba"),
            "tokens.txt" to Part(59240L, "ad0df596d9cc60c90795409549ccf7d1c4f901bdc060dd6b2b067d9ef2fddfaf"),
        )
        private val names = parts.keys + setOf("NOTICE.txt", "Apache-2.0.txt")
        private val total = parts.values.sumOf { it.size }
        private const val maxZip = 176L * 1024 * 1024
        private const val upstream = "sherpa-onnx-x-asr-480ms-streaming-zipformer-transducer-zh-en-int8-2026-06-05/"
        private const val tarSize = 170526720L
        private fun MessageDigest.hex() = digest().joinToString("") { "%02x".format(it) }
        // Serialize native file opening with publication/deletion, never with network I/O.
        private val modelLock = Any()
    }

    private val a = File(root, "a")
    private val b = File(root, "b")
    private val marker = File(root, "use-b")
    private val incoming = File(root, "incoming.part")
    private val current get() = if (marker.exists()) b else a
    private val spare get() = if (marker.exists()) a else b
    private fun complete(dir: File) = parts.all { (name, part) ->
        File(dir, name).run { length() == part.size && isFile }
    }

    val ready get() = complete(current)

    fun <T> open(load: (File) -> T): T = synchronized(modelLock) {
        val active = current
        check(complete(active))
        load(active)
    }

    fun remove(): Boolean = synchronized(modelLock) { root.deleteRecursively() }

    // Clean a killed process's partial download or inactive slot on the same serial worker.
    fun clean() {
        incoming.delete()
        spare.deleteRecursively()
    }

    fun install(
        input: InputStream, length: Long, checkActive: () -> Unit,
        beginCommit: () -> Unit = checkActive, progress: (Double) -> Unit,
    ) = install(input, length, checkActive, beginCommit, null, progress)

    fun install(
        input: InputStream, length: Long, checkActive: () -> Unit,
        beginCommit: () -> Unit = checkActive, source: SpeechSource?,
        progress: (Double) -> Unit,
    ) {
        require(length < 0 || length in 1..maxZip)
        require(source == null || length < 0 || length == source.size)
        checkActive()
        clean()
        val next = spare
        val expected = source?.size ?: (if (length > 0) length else maxZip)
        val buffer = ByteArray(64 * 1024)
        try {
            if (!next.mkdirs() || root.usableSpace < total + expected + 16_777_216L) throw Storage()
            // A hand-made ZIP can differ in compression, ordering and license text.
            // Only the exact pinned upstream file may enter the bzip2 decoder.
            val hash = if (source != null || length < 0 || length == SpeechSource.MODELSCOPE.size)
                MessageDigest.getInstance("SHA-256") else null
            incoming.outputStream().use { output ->
                var size = 0L
                while (true) {
                    checkActive()
                    val n = input.read(buffer)
                    if (n < 0) break
                    size += n
                    require(n > 0 && size <= expected)
                    hash?.update(buffer, 0, n)
                    output.write(buffer, 0, n)
                    progress(.8 * size / expected)
                }
                require((length < 0 && source == null) || size == expected)
            }
            checkActive()
            val digest = hash?.hex()
            require(source == null || digest == source.sha256)
            var done = 0L
            val onBytes = { count: Int ->
                done += count
                progress(.8 + .19 * done / total)
            }
            if (incoming.length() == SpeechSource.MODELSCOPE.size && digest == SpeechSource.MODELSCOPE.sha256) {
                unpackUpstream(next, buffer, checkActive, onBytes)
            } else {
                verifyDirectory()
                unpackZip(next, buffer, checkActive, onBytes)
            }
            require(done == total && complete(next))
            synchronized(modelLock) {
                beginCommit()
                // A single create/unlink flips slots. On failure the previous slot stays live.
                if (!(if (next == b) marker.createNewFile() else marker.delete())) throw Storage()
            }
        } finally {
            clean()
        }
    }

    // Reject oversized central directories, ZIP64, split/truncated archives and
    // trailing payloads before ZipFile can allocate entries from untrusted counts.
    private fun verifyDirectory() {
        RandomAccessFile(incoming, "r").use { file ->
            val end = file.length() - 22L
            require(end >= 4 && file.readInt() == 0x504b0304)
            file.seek(end)
            val tail = ByteArray(22)
            file.readFully(tail)
            val eocd = ByteBuffer.wrap(tail).order(ByteOrder.LITTLE_ENDIAN)
            require(eocd.int == 0x06054b50 && eocd.int == 0)
            require(eocd.short.toInt() == names.size && eocd.short.toInt() == names.size)
            val size = eocd.int
            require(size in 1..131072 && eocd.int.toLong() == end - size && eocd.short.toInt() == 0)
        }
    }

    private fun unpackZip(dir: File, buffer: ByteArray, checkActive: () -> Unit, onBytes: (Int) -> Unit) {
        ZipFile(incoming).use { source ->
            val remaining = names.toMutableSet()
            for (entry in source.entries()) {
                checkActive()
                val name = entry.name
                require(remaining.remove(name) && entry.compressedSize in 1..maxZip)
                val crc = CRC32()
                source.getInputStream(entry).use { input ->
                    extract(dir, name, entry.size, input, buffer, checkActive, onBytes, crc)
                    if (input.read() != -1 || crc.value != entry.crc) throw ZipException()
                }
            }
            require(remaining.isEmpty())
        }
    }

    private fun extract(
        dir: File, name: String, length: Long, input: InputStream, buffer: ByteArray,
        checkActive: () -> Unit, onBytes: (Int) -> Unit, crc: CRC32? = null,
    ) {
        val part = parts[name]
        require(if (part == null) length in 1..131072 else length == part.size)
        val hash = MessageDigest.getInstance("SHA-256")
        File(dir, name).outputStream().use { output ->
            var left = length
            while (left > 0) {
                checkActive()
                val n = input.read(buffer, 0, minOf(left, buffer.size.toLong()).toInt())
                require(n > 0)
                left -= n
                crc?.update(buffer, 0, n)
                output.write(buffer, 0, n)
                if (part != null) {
                    hash.update(buffer, 0, n)
                    onBytes(n)
                }
            }
            if (part != null) require(hash.hex() == part.sha)
            output.fd.sync()
        }
    }

    // Fixed, whole-file-pinned GNU tar only. Do not extract paths, metadata or
    // bundled test data. Avoid the general tar reader's API 26 file dependencies.
    private fun unpackUpstream(dir: File, buffer: ByteArray, checkActive: () -> Unit, onBytes: (Int) -> Unit) {
        val remaining = parts.keys.toMutableSet()
        incoming.inputStream().buffered(buffer.size).use { compressed ->
            DataInputStream(BZip2CompressorInputStream(compressed)).use { tar ->
                var left = tarSize
                fun discard(count: Long, zeros: Boolean = false) {
                    require(count in 0..left)
                    var rest = count
                    while (rest > 0) {
                        checkActive()
                        val n = minOf(rest, buffer.size.toLong()).toInt()
                        tar.readFully(buffer, 0, n)
                        if (zeros) require((0 until n).all { buffer[it] == 0.toByte() })
                        rest -= n
                    }
                    left -= count
                }
                val header = ByteArray(512)
                repeat(13) {
                    checkActive()
                    require(left >= 512)
                    tar.readFully(header)
                    left -= 512
                    val path = String(header, 0, 100, Charsets.US_ASCII).trimEnd('\u0000')
                    require(path.startsWith(upstream))
                    val name = path.removePrefix(upstream)
                    val size = String(header, 124, 11, Charsets.US_ASCII).toLong(8)
                    require(size in 0..left)
                    val regular = header[156] == '0'.code.toByte()
                    require(regular || (header[156] == '5'.code.toByte() && size == 0L))
                    if (name in parts) {
                        require(regular && remaining.remove(name))
                        extract(dir, name, size, tar, buffer, checkActive, onBytes)
                        left -= size
                    } else discard(size)
                    discard((512 - size % 512) % 512, zeros = true)
                }
                require(remaining.isEmpty() && left >= 1024)
                discard(left, zeros = true)
                require(tar.read() == -1)
            }
        }
    }
}
