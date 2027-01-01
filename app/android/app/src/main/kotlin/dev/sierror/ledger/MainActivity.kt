package dev.sierror.ledger

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity : FlutterActivity() {
    private val fileWorker = Executors.newSingleThreadExecutor()
    private var pending: MethodChannel.Result? = null
    private var exportData: String? = null
    private val pickBackup = 831
    private val saveBackup = 832
    private val pickEmblem = 833
    private val pickStatement = 834
    private val pickReceipt = 835
    private val pickSemantic = 836
    private val pickCardImage = 837
    private val pickReceipts = 838
    private val pickSpeech = 846
    private var foreground = false
    private val updater by lazy {
        AppUpdate(this, { foreground && !gate.locked }) { channel.invokeMethod("updateProgress", it) }
    }
    private var speechPicker: MethodChannel.Result? = null
    private var selectedSpeech: Uri? = null
    private val speech by lazy {
        SpeechPack(applicationContext) { value -> channel.invokeMethod("speechInstallProgress", value) }
    }
    private var sharedReceipt: ReceiptSources? = null
    private val receiptWorker = Executors.newSingleThreadExecutor()
    private var receiptJob: AtomicBoolean? = null
    private val maxBytes = 64 * 1024 * 1024
    private val dictation by lazy {
        Dictation(this, speech, unlocked = { !gate.locked },
            progress = { text -> channel.invokeMethod("speechProgress", text) },
            level = { value -> channel.invokeMethod("speechLevel", value) },
            permission = { allowed -> channel.invokeMethod("speechAccess", allowed) }
        )
    }
    private val semantics by lazy { VoiceSemantics(applicationContext) }
    private val reminders by lazy { Reminders(this) }
    private val secrets by lazy { Credentials(applicationContext) }
    private var ledgerLink: LedgerLink? = null
    private lateinit var channel: MethodChannel
    private var pendingRoute: String? = null
    private var hideRecents = false
    private val gate by lazy { AppGate(this) {
        resumeSpeechImport()
        if (pendingRoute != null && ::channel.isInitialized) channel.invokeMethod("routeAvailable", null)
    } }
    override fun onCreate(state: android.os.Bundle?) {
        super.onCreate(state)
        gate.attach()
    }
    override fun onResume() {
        super.onResume()
        foreground = true
        gate.resume()
        resumeSpeechImport()
    }

    private fun installSpeech(mode: Any?, reply: MethodChannel.Result) {
        if (!foreground || gate.locked) { reply.success(false); return }
        if (pending != null || speechPicker != null || speech.busy) {
            reply.error("busy", "正在处理文件", null)
            return
        }
        val source = SpeechSource.fromAction(mode)
        when {
            source != null -> speech.install(null, reply, source)
            mode == "import" -> {
                val picker = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "*/*"
                    putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/zip", "application/x-zip-compressed", "application/octet-stream"))
                }
                speechPicker = reply
                try {
                    startActivityForResult(picker, pickSpeech)
                } catch (_: Exception) {
                    speechPicker = null
                    reply.error("speechImport", "无法打开系统文件选择器", null)
                }
            }
            else -> reply.success(false)
        }
    }

    // Returning from the document picker can first require app authentication.
    private fun resumeSpeechImport() {
        val result = speechPicker ?: return
        val uri = selectedSpeech ?: return
        if (!foreground || gate.locked) return
        selectedSpeech = null
        speechPicker = null
        speech.install(uri, result)
    }

    private fun cancelSpeechPicker() {
        speechPicker?.success(false)
        speechPicker = null
        selectedSpeech = null
    }
    private fun recents() {
        if (Build.VERSION.SDK_INT >= 33) setRecentsScreenshotEnabled(!hideRecents && !AppGate.enabled(this))
    }


    // Shared images are untrusted drafts. External intents cannot apply financial
    // changes, pass account data or pre-authorise service calls.
    private fun route(data: Intent?): String? = when (data?.action) {
        Intent.ACTION_SEND, Intent.ACTION_SEND_MULTIPLE -> {
            val sources = runCatching { ReceiptSources.shared(this, data) }.getOrNull()
            if (sources == null) null else {
                sharedReceipt = sources
                "receiptImage"
            }
        }
        "dev.sierror.ledger.HOME" -> "home"
        "dev.sierror.ledger.ADD" -> "add"
        "dev.sierror.ledger.REPORT" -> "report"
        "dev.sierror.ledger.PLANS" -> data?.getStringExtra("billKey")?.let { "bill:$it" } ?: "plans"
        "com.ledgerlens.app.LEDGER" -> if (data.getStringExtra("noticeToken") == NoticeCenter.token(this))
            data.getStringExtra("noticeRoute") ?: "ledger" else "ledger"
        "dev.sierror.ledger.BUDGET" -> "budget"
        else -> null
    }
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val path = route(intent) ?: return
        pendingRoute = path
        if (!gate.locked && ::channel.isInitialized) channel.invokeMethod("routeAvailable", null)
    }

    private val connections by lazy { getSystemService(ConnectivityManager::class.java) }
    private var watchingWifi = false
    private var lastWifi = false
    private fun onWifi(): Boolean = connections.getNetworkCapabilities(connections.activeNetwork)
        ?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true

    // Start observing only when the opt-in download queue checks its transport.
    // Re-read the current default route on the main thread, ignoring stale events.
    private val iconNetwork = object : ConnectivityManager.NetworkCallback() {
        private fun changed() = runOnUiThread {
            if (!watchingWifi) return@runOnUiThread
            val wifi = onWifi()
            if (wifi != lastWifi) {
                lastWifi = wifi
                channel.invokeMethod("iconWifiChanged", wifi)
            }
        }
        override fun onAvailable(network: Network) = changed()
        override fun onLost(network: Network) = changed()
        override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) = changed()
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        if ((intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) == 0) {
            pendingRoute = route(intent)
        }
        ledgerLink = LedgerLink(this, MethodChannel(engine.dartExecutor.binaryMessenger, "dev.sierror.ledger/link")) { !gate.locked }
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "dev.sierror.ledger/device")
        PaymentBuffer.changed = { channel.invokeMethod("paymentAvailable",null) }
        channel.setMethodCallHandler { call, reply ->
            when (call.method) {
                "autoUpdate" -> { PrivateUpdates.check(this, false); reply.success(null) }
                "updateSettings" -> { PrivateUpdates.settings(this); reply.success(null) }
                "postedNotice" -> { BillAlarms.posted(this, call.arguments as Map<*, *>); reply.success(null) }
                "updateDownload" -> updater.start(call.arguments, reply, install = false)
                "updateInstall" -> updater.start(call.arguments, reply, install = true)
                "updateCancel" -> { updater.cancel(); reply.success(null) }
                "speechReady" -> reply.success(speech.ready)
                "speechInstall" -> installSpeech(call.arguments, reply)
                "speechCancelInstall" -> {
                    cancelSpeechPicker()
                    speech.cancel()
                    reply.success(null)
                }
                "speechRemove" -> if (gate.locked) reply.success(false) else {
                    cancelSpeechPicker()
                    dictation.unload()
                    speech.remove(reply)
                }
                "semanticUrl" -> reply.success(VoiceSemantics.SOURCE)
                "semanticReady" -> reply.success(semantics.ready)
                "semanticInstall" -> semantics.install { reply.success(it) }
                "semanticProgress" -> reply.success(semantics.progress)
                "semanticRemove" -> semantics.remove { reply.success(it) }
                "semanticCancel" -> { semantics.cancel(); reply.success(null) }
                "semanticSuggest" -> if (gate.locked) reply.success(null) else
                    semantics.suggest(call.arguments as String) { reply.success(if (gate.locked) null else it) }
                "semanticReceipt" -> {
                    val id = call.argument<Int>("id")
                    val text = call.argument<String>("text")
                    if (gate.locked || id == null || text == null) reply.success(null)
                    else semantics.suggestReceipt(id, text) { reply.success(if (gate.locked) null else it) }
                }
                "semanticReceiptCancel" -> {
                    semantics.cancelReceipt(call.arguments as Int)
                    reply.success(null)
                }
                "microphoneAccess" -> dictation.microphone(reply, call.arguments == true)
                "dictate" -> dictation.start(reply)
                "holdDictation" -> dictation.start(reply, held = true)
                "finishDictation" -> { dictation.stop(); reply.success(null) }
                "cancelDictation" -> { dictation.cancel(); reply.success(null) }
                "paymentSettings" -> reply.success(PaymentBuffer.settings(this))
                "paymentRead" -> reply.success(PaymentBuffer.read(this,call.arguments as String))
                "paymentConfig" -> {
                    PaymentBuffer.configure(this,call.arguments as Map<*,*>)
                    reply.success(null)
                }
                "paymentConsume" -> {
                    PaymentBuffer.consume(this,call.arguments as Map<*,*>)
                    reply.success(null)
                }
                "lockDelay" -> reply.success(AppGate.minutes(this))
                "configureLock" -> gate.configure(call.arguments as Int, reply)
                "consumeRoute" -> {
                    if (gate.locked) { reply.success(null); return@setMethodCallHandler }
                    val next = pendingRoute
                    pendingRoute = null
                    reply.success(next)
                }
                "reminders" -> reminders.handle(call, reply)
                "syncWidgets", "widgetState", "pinWidget", "widgetPreview" -> HomeWidgets.handle(this, call, reply)
                "iconCache" -> reply.success(File(cacheDir, "brand-v1").absolutePath)
                "iconWifi" -> {
                    if (!watchingWifi) {
                        lastWifi = onWifi()
                        watchingWifi = runCatching {
                            connections.registerDefaultNetworkCallback(iconNetwork)
                        }.isSuccess
                    }
                    reply.success(onWifi())
                }
                "backupFrame" -> fileWorker.execute {
                    try {
                        reply.success(BackupKey.process(call.argument<Boolean>("seal") == true,
                            requireNotNull(call.argument<String>("scope")),
                            requireNotNull(call.argument<ByteArray>("data"))))
                    } catch (_: Exception) {
                        reply.error("backup-key", "无法使用本机备份密钥", null)
                    }
                }
                "directory" -> reply.success(File(noBackupFilesDir, "library").absolutePath)
                "readReceipt", "readReceipts" -> {
                    if (gate.locked) {
                        reply.success(null)
                        return@setMethodCallHandler
                    }
                    val sources = sharedReceipt
                    sharedReceipt = null
                    readReceipts(sources, reply, batch = call.method == "readReceipts")
                }
                "cancelReceipts" -> {
                    receiptJob?.set(true)
                    reply.success(null)
                }
                "pickReceipt", "pickReceipts", "pickEmblem", "pickCardImage" -> {
                    if (pending != null || speechPicker != null) {
                        reply.error("busy", "正在选择文件", null)
                        return@setMethodCallHandler
                    }
                    val select = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "image/*"
                        if (call.method == "pickReceipts") putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                    }
                    pending = reply
                    try {
                        startActivityForResult(select, when (call.method) {
                            "pickReceipt" -> pickReceipt
                            "pickReceipts" -> pickReceipts
                            "pickCardImage" -> pickCardImage
                            else -> pickEmblem
                        })
                    } catch (_: Exception) {
                        pending = null
                        reply.error("open", "无法打开系统图片选择器", null)
                    }
                }
                "pickBackup", "pickStatement", "pickSemantic", "saveBackup" -> {
                    if (pending != null || speechPicker != null) {
                        reply.error("busy", "正在选择文件", null)
                        return@setMethodCallHandler
                    }
                    val save = call.method == "saveBackup"
                    val intent = Intent(if (save) Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                    if (save) {
                        exportData = call.argument<String>("data")
                        intent.type = "application/json"
                        intent.putExtra(Intent.EXTRA_TITLE, call.argument<String>("name") ?: "Ledger.json")
                    } else {
                        intent.type = "*/*"
                        if (call.method != "pickSemantic") intent.putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/json", "text/*", "application/octet-stream"))
                    }
                    pending = reply
                    try {
                        startActivityForResult(intent, when {
                            save -> saveBackup
                            call.method == "pickSemantic" -> pickSemantic
                            call.method == "pickStatement" -> pickStatement
                            else -> pickBackup
                        })
                    } catch (_: Exception) {
                        pending = null
                        exportData = null
                        reply.error("open", "无法打开系统文件选择器", null)
                    }
                }
                "powerSave" -> reply.success(getSystemService(PowerManager::class.java)?.isPowerSaveMode == true)
                "openAppSettings" -> {
                    val destination = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                    try {
                        startActivity(destination)
                        reply.success(true)
                    } catch (_: Exception) {
                        reply.success(false)
                    }
                }
                "serviceToken" -> {
                    val scope = call.argument<String>("scope") ?: ""
                    val key = call.argument<String>("value")
                    val operation = call.argument<String>("operation") ?: "exists"
                    fileWorker.execute {
                        try {
                            val answer = secrets.access(scope, operation, key)
                            runOnUiThread { reply.success(answer) }
                        } catch (_: Exception) {
                            runOnUiThread { reply.error("vault", "设备密钥库不可用", null) }
                        }
                    }
                }
                "source" -> {
                    try {
                        val url = Uri.parse(call.arguments as String)
                        require(url.toString() == UpdateAsset.browserMirror ||
                            url.scheme == "https" && url.userInfo == null && url.host in setOf(
                            "github.com", "www.exchangerate-api.com", "www.coingecko.com", "open-meteo.com", "creativecommons.org", "www.geonames.org"
                        ))
                        startActivity(Intent(Intent.ACTION_VIEW, url).addCategory(Intent.CATEGORY_BROWSABLE))
                        reply.success(true)
                    } catch (_: Exception) {
                        reply.success(false)
                    }
                }
                "privacy" -> {
                    hideRecents = call.arguments == true
                    recents()
                    reply.success(null)
                }
                else -> reply.notImplemented()
            }
        }
    }
    private fun readReceipts(sources: ReceiptSources?, reply: MethodChannel.Result, batch: Boolean) {
        if (sources == null) {
            reply.success(null)
            return
        }
        if (sources.overLimit || !batch && sources.images.size > 1) {
            val message = if (batch) "一次最多选择 ${ReceiptSources.LIMIT} 张支付截图" else "请选择一张支付截图"
            reply.error("receipt-limit", message, null)
            return
        }
        // A dismissed sheet must not leave eleven more slow recognitions
        // queued ahead of the next import, or block the independent file worker.
        receiptJob?.set(true)
        val cancelled = AtomicBoolean(false)
        receiptJob = cancelled
        receiptWorker.execute {
            val texts = runCatching {
                ReceiptImage.readAll(applicationContext, sources.images, cancelled::get)
            }.getOrNull()
            runOnUiThread {
                if (receiptJob === cancelled) receiptJob = null
                if (isDestroyed) return@runOnUiThread
                when {
                    cancelled.get() || gate.locked -> reply.success(null)
                    texts == null || (!batch && texts.singleOrNull().isNullOrBlank()) ->
                        reply.error("receipt", "未能识别，请选择清晰的支付截图", null)
                    batch -> reply.success(texts)
                    else -> reply.success(texts.single())
                }
            }
        }
    }

    @Deprecated("SAF result for FlutterActivity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == AppGate.credentialRequest) {
            gate.credentialResult(resultCode == Activity.RESULT_OK)
            return
        }
        if (requestCode == pickSpeech) {
            val result = speechPicker ?: return
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {
                cancelSpeechPicker()
            } else if (uri.scheme != "content") {
                speechPicker = null
                result.error("speechImport", "请选择有效的文档", null)
            } else {
                selectedSpeech = uri
                resumeSpeechImport()
            }
            return
        }
        if (requestCode != pickCardImage && requestCode != pickSemantic && requestCode != pickReceipt && requestCode != pickReceipts && requestCode != pickBackup && requestCode != saveBackup && requestCode != pickEmblem && requestCode != pickStatement) return
        val reply = pending ?: return
        val snapshot = exportData
        pending = null
        exportData = null
        if (requestCode == pickReceipt || requestCode == pickReceipts) {
            val sources = if (resultCode != Activity.RESULT_OK || data == null) null
                else runCatching { ReceiptSources.picked(data) }.getOrNull()
            readReceipts(sources, reply, batch = requestCode == pickReceipts)
            return
        }
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            reply.success(null)
            return
        }
        if (uri.scheme != "content") {
            reply.error("file", "请选择有效的文档", null)
            return
        }
        if (requestCode == pickSemantic) {
            semantics.install({ contentResolver.openInputStream(uri) ?: throw IOException() }) { reply.success(it) }
            return
        }
        fileWorker.execute {
            try {
                val response: Any = if (requestCode == pickEmblem || requestCode == pickCardImage) {
                    EmblemImage.thumbnail(contentResolver, uri, card = requestCode == pickCardImage)
                } else if (requestCode == pickBackup || requestCode == pickStatement) {
                    val buffer = ByteArray(32 * 1024)
                    val out = ByteArrayOutputStream()
                    contentResolver.openInputStream(uri)?.use { input ->
                        while (true) {
                            val n = input.read(buffer)
                            if (n < 0) break
                            if (out.size() + n > (if (requestCode == pickStatement) 8 * 1024 * 1024 else maxBytes)) throw IOException()
                            out.write(buffer, 0, n)
                        }
                    } ?: throw IOException()
                    val bytes = out.toByteArray()
                    try {
                        bytes.decodeToString(throwOnInvalidSequence = true)
                    } catch (e: java.nio.charset.CharacterCodingException) {
                        if (requestCode != pickStatement) throw e
                        // Some mainland payment apps still issue GBK CSV exports.
                        charset("GB18030").newDecoder().decode(java.nio.ByteBuffer.wrap(bytes)).toString()
                    }
                } else {
                    val bytes = (snapshot ?: throw IOException()).toByteArray(Charsets.UTF_8)
                    if (bytes.size > maxBytes) throw IOException()
                    contentResolver.openOutputStream(uri, "wt")?.use { it.write(bytes); it.flush() } ?: throw IOException()
                    true
                }
                runOnUiThread { reply.success(response) }
            } catch (_: Exception) {
                val reason = if (requestCode == pickEmblem || requestCode == pickCardImage) "请选择 24 MB 以内的有效图片" else "文档读写失败或文件大于 64 MB"
                runOnUiThread { reply.error("file", reason, null) }
            }
        }
    }
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == Dictation.permissionCode) dictation.permissionResult()
        if (requestCode == reminders.requestId) reminders.permissionResult(grantResults.isNotEmpty())
    }
    override fun onStop() {
        foreground = false
        gate.stop()
        updater.stop(gate.locked || !getSystemService(PowerManager::class.java).isInteractive)
        if (gate.locked) receiptJob?.set(true)
        if (gate.locked || !getSystemService(PowerManager::class.java).isInteractive) speech.cancel()
        dictation.cancel()
        ledgerLink?.close()
        super.onStop()
    }

    override fun onDestroy() {
        gate.invalidate()
        updater.cancel()
        PaymentBuffer.changed = null
        ledgerLink?.close()
        if (watchingWifi) {
            watchingWifi = false
            runCatching { connections.unregisterNetworkCallback(iconNetwork) }
        }
        semantics.close()
        cancelSpeechPicker()
        speech.close()
        dictation.close()
        reminders.dispose()
        pending = null
        exportData = null
        sharedReceipt = null
        receiptJob?.set(true)
        receiptWorker.shutdown()
        fileWorker.shutdown()
        super.onDestroy()
    }
}
