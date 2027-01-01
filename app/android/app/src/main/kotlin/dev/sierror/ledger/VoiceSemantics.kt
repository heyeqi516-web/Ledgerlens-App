package dev.sierror.ledger

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.google.ai.edge.litertlm.*
import java.io.File
import java.io.InputStream
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger
import javax.net.ssl.HttpsURLConnection

/** Optional text-only helper. No account, ledger, microphone or tool access. */
internal class VoiceSemantics(context: Context) {
    private val model = File(context.noBackupFilesDir, "ledger-voice-q4-v1.litertlm")
    private val cache = File(context.cacheDir, "voice-semantic-v1")
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val generation = AtomicInteger()
    private var engine: Engine? = null // Only accessed on worker.
    @Volatile private var conversation: Conversation? = null
    private class ReceiptJob(val id: Int) {
        @Volatile var chat: Conversation? = null
    }
    @Volatile private var receipt: ReceiptJob? = null
    @Volatile private var connection: HttpsURLConnection? = null
    @Volatile var progress = -1
        private set
    val ready get() = model.length() == SIZE
    private val idle = Runnable { worker.execute { release() } }

    private fun release() {
        val old = engine
        engine = null
        runCatching { old?.close() }
    }

    // The fixed URL is public, takes no query/ledger text and never sees keys.
    private fun download(): InputStream {
        val request = URL(SOURCE).openConnection() as HttpsURLConnection
        connection = request
        request.connectTimeout = 15000
        request.readTimeout = 30000
        request.setRequestProperty("Accept-Encoding", "identity")
        check(request.responseCode == 200 && request.url.protocol == "https")
        return request.inputStream
    }

    fun install(open: (() -> InputStream)? = null, reply: (Boolean) -> Unit) {
        if (ready || progress >= 0) { reply(ready); return }
        val id = generation.incrementAndGet()
        progress = 0
        worker.execute {
            val tmp = File(model.parentFile, model.name + ".part")
            val ok = runCatching {
                check(model.parentFile!!.usableSpace > SIZE + 64_000_000)
                val digest = MessageDigest.getInstance("SHA-256")
                check(id == generation.get())
                val stream = if (open == null) download() else open()
                stream.use { input ->
                    tmp.outputStream().buffered().use { out ->
                        val buffer = ByteArray(65536)
                        var done = 0L
                        while (true) {
                            val n = input.read(buffer)
                            if (n < 0) break
                            done += n
                            check(done <= SIZE && id == generation.get())
                            out.write(buffer, 0, n)
                            digest.update(buffer, 0, n)
                            progress = (100 * done / SIZE).toInt()
                        }
                        check(done == SIZE)
                    }
                }
                check(digest.digest().joinToString("") { "%02x".format(it) } == SHA)
                check(generation.get() == id && tmp.renameTo(model))
            }.isSuccess
            runCatching { connection?.disconnect() }
            connection = null
            tmp.delete()
            progress = -1
            main.post { reply(ok) }
        }
    }

    fun suggest(text: String, reply: (String?) -> Unit) {
        if (!ready || text.isBlank() || text.length > 280 || progress >= 0) { reply(null); return }
        cancelReceipt()
        main.removeCallbacks(idle)
        val id = generation.incrementAndGet()
        worker.execute {
            val result = runCatching {
                check(generation.get() == id)
                val active = engine ?: create(model, cache).also { engine = it }
                check(generation.get() == id)
                infer(active, text) { conversation = it }
            }.getOrElse { release(); null }
            main.post {
                if (!worker.isShutdown) main.postDelayed(idle, 15000)
                reply(result.takeIf { generation.get() == id })
            }
        }
    }

    // Never share a conversation or cancel a voice request for background
    // receipt work. Only the engine and its single worker are shared.
    fun suggestReceipt(id: Int, text: String, reply: (String?) -> Unit) {
        if (!ready || worker.isShutdown || text.isBlank() || text.length > 768 ||
            progress >= 0 || conversation != null || receipt != null) {
            reply(null)
            return
        }
        val job = ReceiptJob(id)
        val ticket = generation.get()
        receipt = job
        fun current() = receipt === job && generation.get() == ticket
        main.removeCallbacks(idle)
        worker.execute {
            val result = runCatching {
                check(current() && ready)
                val active = engine ?: create(model, cache).also { engine = it }
                check(current())
                inferReceipt(active, text) {
                    job.chat = it
                    if (it != null) check(current())
                }
            }.getOrElse {
                if (current()) release()
                null
            }
            main.post {
                val answer = result.takeIf { current() }
                if (receipt === job) receipt = null
                if (!worker.isShutdown && generation.get() == ticket && receipt == null) {
                    main.postDelayed(idle, 15000)
                }
                reply(answer)
            }
        }
    }

    fun cancelReceipt(id: Int? = null) {
        val job = receipt ?: return
        if (id != null && job.id != id) return
        receipt = null
        runCatching { job.chat?.cancelProcess() }
    }

    fun cancel() {
        cancelReceipt()
        generation.incrementAndGet()
        runCatching { conversation?.cancelProcess() }
        val request = connection
        if (request != null) Thread { runCatching { request.disconnect() } }.start()
    }

    fun remove(reply: (Boolean) -> Unit) {
        cancel()
        worker.execute {
            release()
            val ok = !model.exists() || model.delete()
            cache.listFiles()?.forEach { if (it.isFile) it.delete() }
            main.post { reply(ok) }
        }
    }

    fun close() {
        cancel()
        main.removeCallbacks(idle)
        worker.execute { release() }
        worker.shutdown()
    }

    companion object {
        const val SOURCE = "https://huggingface.co/litert-community/Qwen3-0.6B-int4/resolve/677c3daa175e7950962460ef052355a7f92e3049/qwen3_0.6b_nothink_q4_block32_ekv1280.litertlm"
        private const val SIZE = 347251840L
        private const val SHA = "2df6821ec12702dafd33915e7a1a1adc7c4b053f3672fd9555dfaf3a114c4139"

        fun create(file: File, cache: File): Engine {
            cache.mkdirs()
            val runtime = Engine(EngineConfig(modelPath = file.absolutePath,
                backend = Backend.CPU(threadCount = 2), cacheDir = cache.absolutePath))
            try { runtime.initialize() } catch (e: Throwable) {
                runCatching { runtime.close() }
                throw e
            }
            return runtime
        }

        fun inferReceipt(engine: Engine, text: String, current: (Conversation?) -> Unit): String {
            val config = ConversationConfig(maxOutputToken = 8,
                samplerConfig = SamplerConfig(topK = 1, topP = 1.0, temperature = 0.1))
            engine.createConversation(config).use { chat ->
                try {
                    current(chat)
                    return chat.sendMessage(text).toString().trim()
                } finally { current(null) }
            }
        }

        fun infer(engine: Engine, text: String, current: (Conversation?) -> Unit): String {
            val config = ConversationConfig(maxOutputToken = 12,
                samplerConfig = SamplerConfig(topK = 1, topP = 1.0, temperature = 0.1))
            engine.createConversation(config).use { chat ->
                current(chat)
                try {
                    return chat.sendMessage("「$text」\n从上面一句话中提取商品名称或商家名，只输出原文里的一个词。").toString().trim()
                } finally { current(null) }
            }
        }
    }
}
