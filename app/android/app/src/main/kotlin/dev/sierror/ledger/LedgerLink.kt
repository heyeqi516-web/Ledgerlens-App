package dev.sierror.ledger

import android.app.Activity
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Handler
import android.os.Looper
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.net.Inet4Address
import java.net.InetSocketAddress
import java.net.Socket
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.MessageDigest
import java.security.SecureRandom
import java.security.spec.ECGenParameterSpec
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.security.PrivateKey
import java.security.Principal
import java.security.cert.X509Certificate
import javax.net.ssl.X509ExtendedKeyManager
import javax.net.ssl.SSLEngine
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLServerSocket
import javax.net.ssl.SSLSocket
import kotlin.concurrent.thread

/** One foreground grant. The session bearer never enters persistent storage. */
internal class LedgerLink(private val activity: Activity, private val channel: MethodChannel, private val allowed: () -> Boolean) {
    private val handler = Handler(Looper.getMainLooper())
    @Volatile private var current: Session? = null
    private val expiry = Runnable { close() }

    init {
        channel.setMethodCallHandler { call, reply ->
            when (call.method) {
                "copy" -> {
                    val text = call.arguments as? String
                    if (text == null || current == null) {
                        reply.error("expired","Connection expired",null)
                    } else {
                        val clip = android.content.ClipData.newPlainText("Ledger",text)
                        if (android.os.Build.VERSION.SDK_INT >= 33) {
                            clip.description.extras = android.os.PersistableBundle().apply {
                                putBoolean(android.content.ClipDescription.EXTRA_IS_SENSITIVE,true)
                            }
                        }
                        activity.getSystemService(android.content.ClipboardManager::class.java).setPrimaryClip(clip)
                        reply.success(null)
                    }
                }
                "start" -> {
                    close()
                    if (!allowed()) { reply.error("locked","请先解锁账本",null); return@setMethodCallHandler }
                    val minutes = call.argument<Int>("minutes")?.takeIf { it in setOf(5,15,30,60) } ?: 15
                    val session = Session(minutes)
                    current = session
                    handler.postDelayed(expiry, minutes * 60_000L)
                    thread(name = "Ledger LAN", isDaemon = true) { session.run(reply) }
                }
                "stop" -> { close(); reply.success(null) }
                else -> reply.notImplemented()
            }
        }
    }

    fun close() {
        val session = current ?: return
        current = null
        handler.removeCallbacks(expiry)
        session.stop()
        channel.invokeMethod("ended", null)
    }

    private fun wifi(): Inet4Address {
        val manager = activity.getSystemService(ConnectivityManager::class.java)
        val network = checkNotNull(manager.activeNetwork)
        val caps = checkNotNull(manager.getNetworkCapabilities(network))
        check(caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) &&
              !caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN))
        return checkNotNull(manager.getLinkProperties(network)).linkAddresses.map { it.address }
            .filterIsInstance<Inet4Address>().first { it.isSiteLocalAddress }
    }

    private fun identity(): Triple<SSLContext, String, ByteArray> {
        val alias = "ledger.foreground.lan.v2"
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        if (!store.containsAlias(alias)) {
            val spec = KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_SIGN or KeyProperties.PURPOSE_VERIFY)
                .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
                // Conscrypt supplies the already hashed TLS transcript.
                .setDigests(KeyProperties.DIGEST_NONE, KeyProperties.DIGEST_SHA256, KeyProperties.DIGEST_SHA384, KeyProperties.DIGEST_SHA512)
                .build()
            KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore").apply {
                initialize(spec)
                generateKeyPair()
            }
        }
        val certificate = store.getCertificate(alias) as X509Certificate
        val key = store.getKey(alias, null) as PrivateKey
        val credentials = object : X509ExtendedKeyManager() {
            override fun getPrivateKey(name: String?) = key.takeIf { name == alias }
            override fun getCertificateChain(name: String?) = arrayOf(certificate).takeIf { name == alias }
            override fun getServerAliases(type: String?, issuers: Array<out Principal>?) =
                arrayOf(alias).takeIf { type == "EC" }
            override fun chooseServerAlias(type: String?, issuers: Array<out Principal>?, socket: Socket?) =
                alias.takeIf { type == "EC" }
            override fun chooseEngineServerAlias(type: String?, issuers: Array<out Principal>?, engine: SSLEngine?) =
                alias.takeIf { type == "EC" }
            override fun getClientAliases(type: String?, issuers: Array<out Principal>?) = null
            override fun chooseClientAlias(types: Array<out String>?, issuers: Array<out Principal>?, socket: Socket?) = null
        }
        val tls = SSLContext.getInstance("TLS").apply { init(arrayOf(credentials), null, null) }
        val digest = MessageDigest.getInstance("SHA-256").digest(store.getCertificate(alias).encoded)
        val pin = digest.take(16).joinToString("") { "%02x".format(it) }
        return Triple(tls,pin,certificate.publicKey.encoded)
    }

    private inner class Session(private val minutes: Int) {
        @Volatile private var server: SSLServerSocket? = null
        @Volatile private var client: Socket? = null
        @Volatile private var waiting: CountDownLatch? = null

        fun stop() {
            waiting?.countDown()
            thread(name = "Ledger close", isDaemon = true) {
                runCatching { server?.close() }
                runCatching { client?.close() }
            }
        }

        fun run(reply: MethodChannel.Result) {
            var started = false
            try {
                val ip = wifi()
                val (context, pin, publicKey) = identity()
                val listener = context.serverSocketFactory.createServerSocket() as SSLServerSocket
                server = listener
                listener.use {
                    check(current === this)
                    it.enabledProtocols = it.supportedProtocols.filter { p -> p == "TLSv1.3" || p == "TLSv1.2" }.toTypedArray()
                    it.reuseAddress = true
                    it.bind(InetSocketAddress(ip, 43762), 1)
                    it.soTimeout = 180_000
                    check(current === this)
                    val token = ByteArray(24).also { SecureRandom().nextBytes(it) }
                        .joinToString("") { "%02x".format(it) }
                    val publicPin = android.util.Base64.encodeToString(
                        MessageDigest.getInstance("SHA-256").digest(publicKey), android.util.Base64.NO_WRAP)
                    reply.success("${ip.hostAddress}/$pin|$publicPin|$token")
                    started = true
                    var paired: String? = null
                    while (current === this) {
                        val socket = it.accept() as SSLSocket
                        client = socket
                        socket.use connection@{ peer ->
                            check(current === this && peer.inetAddress.isSiteLocalAddress)
                            check(wifi() == ip)
                            val address = checkNotNull(peer.inetAddress.hostAddress)
                            if (paired != null && paired != address) return@connection
                            peer.soTimeout = 10_000
                            peer.startHandshake()
                            val input = BufferedInputStream(peer.inputStream)
                            val output = peer.outputStream
                            val first = readLine(input)
                            fun pair(code: String, fingerprint: String? = null) {
                                check(ask("pair", mapOf("ip" to address, "code" to code,
                                    "fingerprint" to fingerprint)) == "ok")
                                paired = address
                                it.soTimeout = minutes * 60_000
                            }
                            if (first == "ledger-v1" && paired == null) {
                                // Existing stdio adapter holds one socket for the whole session.
                                val code = (100000 + SecureRandom().nextInt(900000)).toString()
                                output.write((code + "\n").toByteArray())
                                output.flush()
                                pair(code)
                                peer.soTimeout = minutes * 60_000
                                while (current === this) {
                                    val request = readLine(input)
                                    check(wifi() == ip)
                                    val response = ask("request", request)
                                    check(current === this)
                                    output.write((response + "\n").toByteArray())
                                    output.flush()
                                }
                                return
                            }
                            // No cookies, browser origins, redirects, chunking or keep-alive.
                            // One small pinned HTTPS request per command, bound to one peer.
                            if (first != "POST /ledger HTTP/1.1\r") return@connection
                            val headers = mutableMapOf<String, String>()
                            var total = 0
                            while (true) {
                                val line = readLine(input).removeSuffix("\r")
                                if (line.isEmpty()) break
                                total += line.length
                                if (total > 8192 || ':' !in line) return@connection
                                val key = line.substringBefore(':').trim().lowercase()
                                if (headers.put(key,line.substringAfter(':').trim()) != null) return@connection
                            }
                            if (headers.containsKey("origin") || headers.containsKey("transfer-encoding") ||
                                headers["host"] != "${ip.hostAddress}:43762" ||
                                headers["content-type"]?.substringBefore(';') != "application/json" ||
                                !MessageDigest.isEqual(("Bearer " + token).toByteArray(),
                                    headers["authorization"].orEmpty().toByteArray())) return@connection
                            val length = headers["content-length"]?.toIntOrNull() ?: return@connection
                            if (length !in 1..32768) return@connection
                            val bytes = ByteArray(length)
                            java.io.DataInputStream(input).readFully(bytes)
                            val request = String(bytes,Charsets.UTF_8)
                            val envelope = runCatching { org.json.JSONObject(request) }.getOrNull() ?: return@connection
                            val method = envelope.optString("method")
                            fun respond(json: String) {
                                check(current === this)
                                val content = json.toByteArray()
                                output.write(("HTTP/1.1 200 OK\r\nContent-Type: application/json; charset=utf-8\r\n" +
                                    "Cache-Control: no-store\r\nConnection: close\r\nContent-Length: ${content.size}\r\n\r\n").toByteArray())
                                output.write(content)
                                output.flush()
                            }
                            if (envelope.length() == 0 || method == "guide") {
                                val text = activity.assets.open("ledger-agent.md").bufferedReader().use { guide -> guide.readText() }
                                respond(org.json.JSONObject().put("guide", text).toString())
                                return@connection
                            }
                            if (paired == null) {
                                if (method != "pair") return@connection
                                val code = (100000 + SecureRandom().nextInt(900000)).toString()
                                respond("""{"code":"$code","state":"verify_on_phone"}""")
                                // Close first so an agent can present the code before approval.
                                peer.close()
                                val identity = envelope.optJSONObject("args")?.optString("deviceKey")
                                    ?.takeIf { key -> key.matches(Regex("[0-9a-f]{64}")) }
                                    ?.let { key -> MessageDigest.getInstance("SHA-256")
                                        .digest(key.toByteArray()).joinToString("") { byte -> "%02x".format(byte) } }
                                pair(code, identity)
                            } else if (method == "disconnect") {
                                respond("""{"state":"disconnected"}""")
                                return
                            } else {
                                respond(ask("request",request))
                            }
                        }
                    }
                }
            } catch (_: Exception) {
                if (!started) reply.error("unavailable", "Wi-Fi unavailable", null)
            } finally {
                handler.post { if (current === this) close() }
            }
        }

        private fun ask(method: String, data: Any): String {
            val latch = CountDownLatch(1)
            waiting = latch
            var answer: String? = null
            handler.post {
                if (current !== this) {
                    latch.countDown()
                } else {
                    channel.invokeMethod(method, data, object : MethodChannel.Result {
                        override fun success(result: Any?) { answer = result as? String; latch.countDown() }
                        override fun error(code: String, message: String?, details: Any?) = latch.countDown()
                        override fun notImplemented() = latch.countDown()
                    })
                }
            }
            check(latch.await(if (method == "pair") 90L else 12L, TimeUnit.SECONDS))
            waiting = null
            check(current === this)
            return checkNotNull(answer)
        }
    }

    private fun readLine(input: BufferedInputStream): String {
        val data = ByteArrayOutputStream()
        while (data.size() < 32768) {
            val b = input.read()
            check(b >= 0)
            if (b == 10) return data.toString("UTF-8")
            data.write(b)
        }
        error("Oversized request")
    }
}
