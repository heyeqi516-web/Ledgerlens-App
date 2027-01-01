package dev.sierror.ledger

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import java.io.Closeable
import java.nio.FloatBuffer
import kotlin.math.abs
import kotlin.math.roundToInt

/** Upright payment screenshots only. PP-OCRv6 tiny detector + CTC reader.
 * No Android, credentials, ledger or storage dependency in this layer. */
internal class ReceiptOcr private constructor(
    private val detector: OrtSession, private val reader: OrtSession, private val alphabet: List<String>,
) : Closeable {
    companion object {
        private val env by lazy { OrtEnvironment.getEnvironment() }
        private const val EDGE = 1024
        private const val MAX_BOXES = 160
        private const val MAX_TEXT = 8192

        fun open(load: (String) -> ByteArray): ReceiptOcr {
            OrtSession.SessionOptions().use { opts ->
                opts.setIntraOpNumThreads(2)
                opts.setInterOpNumThreads(1)
                opts.addConfigEntry("session.intra_op.allow_spinning", "0")
                opts.setMemoryPatternOptimization(false)
                val detector = env.createSession(load("det"), opts)
                try {
                    val reader = env.createSession(load("rec"), opts)
                    try {
                        val dictionary = checkNotNull(reader.metadata.customMetadata["character"])
                        return ReceiptOcr(detector, reader, listOf("") + dictionary.split('\n') + " ")
                    } catch (e: Throwable) {
                        reader.close()
                        throw e
                    }
                } catch (e: Throwable) {
                    detector.close()
                    throw e
                }
            }
        }
    }

    override fun close() {
        try { reader.close() } finally { detector.close() }
    }

    private data class Box(val x: Int, val y: Int, val w: Int, val h: Int) {
        val mid get() = y + h / 2
    }

    fun read(pixels: IntArray, width: Int, height: Int, cancelled: () -> Boolean): String {
        if (cancelled()) return ""
        fun scaled(size: Int) = (size * EDGE.toFloat() / maxOf(width, height) / 32).roundToInt().coerceAtLeast(1) * 32
        val dw = scaled(width)
        val dh = scaled(height)
        val frame = Box(0, 0, width, height)
        val probabilities = predict(detector, input(pixels, width, frame, dw, dh, dw, true), dw, dh)
        check(probabilities.size == dw * dh)
        val boxes = regions(probabilities, dw, dh, width, height)
        val lines = mutableListOf<Pair<Box, String>>()
        for (box in boxes) {
            if (cancelled()) return ""
            val cols = (48f * box.w / box.h).roundToInt().coerceIn(8, 960)
            val pad = maxOf(96, (cols + 31) / 32 * 32)
            val values = predict(reader, input(pixels, width, box, cols, 48, pad, false), pad, 48)
            val text = decode(values)
            if (text.isNotBlank()) lines.add(box to text)
        }
        lines.sortBy { it.first.mid }
        val output = StringBuilder()
        var i = 0
        while (i < lines.size && output.length < MAX_TEXT) {
            val anchor = lines[i].first
            var end = i + 1
            while (end < lines.size) {
                val other = lines[end].first
                if (abs(other.mid - anchor.mid) * 2 >= minOf(other.h, anchor.h)) break
                end++
            }
            if (output.isNotEmpty()) output.append('\n')
            lines.subList(i, end).sortedBy { it.first.x }.joinTo(output, " ") { it.second }
            i = end
        }
        return output.toString().take(MAX_TEXT)
    }

    private fun predict(model: OrtSession, data: FloatArray, w: Int, h: Int): FloatArray {
        val shape = longArrayOf(1, 3, h.toLong(), w.toLong())
        OnnxTensor.createTensor(env, FloatBuffer.wrap(data), shape).use { tensor ->
            model.run(mapOf(model.inputNames.single() to tensor)).use { result ->
                val output = (result[0] as OnnxTensor).floatBuffer
                return FloatArray(output.remaining()).also { output.get(it) }
            }
        }
    }

    // Read one line at a time to bound memory even on dense bank statements.
    private fun decode(scores: FloatArray): String {
        val size = alphabet.size
        check(scores.size % size == 0)
        var last = -1
        var confidence = 0f
        var count = 0
        val line = StringBuilder()
        for (base in scores.indices step size) {
            var best = 0
            for (j in 1 until size) if (scores[base + j] > scores[base + best]) best = j
            if (best != 0 && last != best) {
                confidence += scores[base + best]
                count++
                line.append(alphabet[best])
            }
            last = best
        }
        return if (count == 0 || confidence / count < .6f) "" else line.toString().trim()
    }

    // Bilinear sampling directly into the model's BGR planes. Keep light-on-dark
    // amounts in their original colours and preserve the decimal point.
    private fun input(
        pixels: IntArray, stride: Int, box: Box, w: Int, h: Int, pad: Int, detect: Boolean,
    ): FloatArray {
        val area = pad * h
        val data = FloatArray(3 * area)
        val dx = box.w.toFloat() / w
        val dy = box.h.toFloat() / h
        val offsets = if (detect) floatArrayOf(.485f, .456f, .406f) else floatArrayOf(.5f, .5f, .5f)
        val scales = if (detect) floatArrayOf(.229f, .224f, .225f) else floatArrayOf(.5f, .5f, .5f)
        for (y in 0 until h) {
            val yy = ((y + .5f) * dy - .5f).coerceIn(0f, box.h - 1f)
            val fy = yy - yy.toInt()
            val top = (box.y + yy.toInt()) * stride + box.x
            val bottom = if (yy.toInt() + 1 < box.h) top + stride else top
            for (x in 0 until w) {
                val xx = ((x + .5f) * dx - .5f).coerceIn(0f, box.w - 1f)
                val a = xx.toInt()
                val b = minOf(a + 1, box.w - 1)
                val fx = xx - a
                for (ch in 0..2) {
                    val shift = ch * 8
                    val u = ((pixels[top + a] ushr shift) and 255) * (1 - fx) + ((pixels[top + b] ushr shift) and 255) * fx
                    val v = ((pixels[bottom + a] ushr shift) and 255) * (1 - fx) + ((pixels[bottom + b] ushr shift) and 255) * fx
                    val value = (u + (v - u) * fy) / 255f
                    data[ch * area + y * pad + x] = (value - offsets[ch]) / scales[ch]
                }
            }
        }
        return data
    }

    // Connected high-probability cores of horizontal text, expanded to
    // recover punctuation and the edges of numerals cropped by the detector.
    private fun regions(p: FloatArray, w: Int, h: Int, srcW: Int, srcH: Int): List<Box> {
        val found = mutableListOf<Box>()
        val queue = IntArray(p.size)
        for (seed in p.indices) {
            if (p[seed] < .2f) continue
            var score = p[seed]
            p[seed] = 0f
            var count = 1
            var next = 0
            queue[0] = seed
            var l = w
            var t = h
            var r = 0
            var b = 0
            while (next < count) {
                val i = queue[next++]
                val x = i % w
                val y = i / w
                l = minOf(l, x)
                t = minOf(t, y)
                r = maxOf(r, x + 1)
                b = maxOf(b, y + 1)
                for (row in maxOf(0, y - 1)..minOf(h - 1, y + 1)) {
                    for (col in maxOf(0, x - 1)..minOf(w - 1, x + 1)) {
                        val j = row * w + col
                        if (p[j] < .2f) continue
                        score += p[j]
                        p[j] = 0f
                        queue[count++] = j
                    }
                }
            }
            val bw = r - l
            val bh = b - t
            if (bw < 4 || bh < 3 || bw < bh / 2 || score < .4f * bw * bh) continue
            val margin = .7f * bw * bh / (bw + bh)
            val x0 = ((l - margin) * srcW / w).roundToInt().coerceAtLeast(0)
            val x1 = ((r + margin) * srcW / w).roundToInt().coerceAtMost(srcW)
            val y0 = ((t - margin) * srcH / h).roundToInt().coerceAtLeast(0)
            val y1 = ((b + margin) * srcH / h).roundToInt().coerceAtMost(srcH)
            if (x1 > x0 && y1 > y0) found.add(Box(x0, y0, x1 - x0, y1 - y0))
            if (found.size >= MAX_BOXES) break
        }
        return found
    }
}
