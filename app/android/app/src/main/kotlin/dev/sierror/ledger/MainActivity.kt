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

class MainActivity : FlutterActivity() {
    private val fileWorker = Executors.newSingleThreadExecutor()
    private var pending: MethodChannel.Result? = null
    private var exportData: String? = null
    private val pickBackup = 831
    private val saveBackup = 832
    private val pickEmblem = 833
    private val pickStatement = 834
    private val maxBytes = 64 * 1024 * 1024
    private val reminders by lazy { Reminders(this) }
    private val city by lazy { CityLocation(this) }
    private val secrets by lazy { Credentials(applicationContext) }
    private var ledgerLink: LedgerLink? = null
    private lateinit var channel: MethodChannel
    private var pendingRoute: String? = null

    // Accept navigation only. External activity intents cannot apply financial
    // changes, pass account data or pre-authorise service calls.
    private fun route(data: Intent?): String? = when (data?.action) {
        "dev.sierror.ledger.HOME" -> "home"
        "dev.sierror.ledger.ADD" -> "add"
        "dev.sierror.ledger.REPORT" -> "report"
        "dev.sierror.ledger.PLANS" -> data?.getStringExtra("billKey")?.let { "bill:$it" } ?: "plans"
        "com.ledgerlens.app.LEDGER" -> "ledger"
        else -> null
    }
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val path = route(intent) ?: return
        pendingRoute = path
        if (::channel.isInitialized) channel.invokeMethod("routeAvailable", null)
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
        ledgerLink = LedgerLink(this, MethodChannel(engine.dartExecutor.binaryMessenger, "dev.sierror.ledger/link"))
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "dev.sierror.ledger/device")
        PaymentBuffer.changed = { channel.invokeMethod("paymentAvailable",null) }
        channel.setMethodCallHandler { call, reply ->
            when (call.method) {
                "autoUpdate" -> { PrivateUpdates.check(this, false); reply.success(null) }
                "updateSettings" -> { PrivateUpdates.settings(this); reply.success(null) }
                "postedNotice" -> { BillAlarms.posted(this, call.arguments as Int); reply.success(null) }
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
                "consumeRoute" -> {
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
                "directory" -> reply.success(File(noBackupFilesDir, "library").absolutePath)
                "pickEmblem" -> {
                    if (pending != null) {
                        reply.error("busy", "正在选择文件", null)
                        return@setMethodCallHandler
                    }
                    val select = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "image/*"
                    }
                    pending = reply
                    try {
                        startActivityForResult(select, pickEmblem)
                    } catch (_: Exception) {
                        pending = null
                        reply.error("open", "无法打开系统图片选择器", null)
                    }
                }
                "pickBackup", "pickStatement", "saveBackup" -> {
                    if (pending != null) {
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
                        intent.putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/json", "text/*", "application/octet-stream"))
                    }
                    pending = reply
                    try {
                        startActivityForResult(intent, when {
                            save -> saveBackup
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
                "openSystemLocation", "openAppSettings" -> {
                    val destination = if (call.method == "openSystemLocation") {
                        Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS)
                    } else {
                        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                    }
                    try {
                        startActivity(destination)
                        reply.success(true)
                    } catch (_: Exception) {
                        reply.success(false)
                    }
                }
                "locationState" -> reply.success(city.state())
                "locateCity" -> city.begin(reply)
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
                        require(url.scheme == "https" && url.userInfo == null && url.host in setOf(
                            "github.com", "www.exchangerate-api.com", "www.coingecko.com", "open-meteo.com", "creativecommons.org", "www.geonames.org"
                        ))
                        startActivity(Intent(Intent.ACTION_VIEW, url).addCategory(Intent.CATEGORY_BROWSABLE))
                        reply.success(true)
                    } catch (_: Exception) {
                        reply.success(false)
                    }
                }
                "privacy" -> {
                    if (Build.VERSION.SDK_INT >= 33) setRecentsScreenshotEnabled(call.arguments != true)
                    reply.success(null)
                }
                else -> reply.notImplemented()
            }
        }
    }
    @Deprecated("SAF result for FlutterActivity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != pickBackup && requestCode != saveBackup && requestCode != pickEmblem && requestCode != pickStatement) return
        val reply = pending ?: return
        val snapshot = exportData
        pending = null
        exportData = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            reply.success(null)
            return
        }
        if (uri.scheme != "content") {
            reply.error("file", "请选择有效的文档", null)
            return
        }
        fileWorker.execute {
            try {
                val response: Any = if (requestCode == pickEmblem) {
                    EmblemImage.thumbnail(contentResolver, uri)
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
                val reason = if (requestCode == pickEmblem) "请选择 24 MB 以内的有效图片" else "文档读写失败或文件大于 64 MB"
                runOnUiThread { reply.error("file", reason, null) }
            }
        }
    }
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == reminders.requestId) reminders.permissionResult(grantResults.isNotEmpty())
        if (requestCode == city.requestId) city.locate()
    }
    override fun onStop() {
        ledgerLink?.close()
        super.onStop()
    }

    override fun onDestroy() {
        PaymentBuffer.changed = null
        ledgerLink?.close()
        if (watchingWifi) {
            watchingWifi = false
            runCatching { connections.unregisterNetworkCallback(iconNetwork) }
        }
        reminders.dispose()
        city.finish(null)
        pending = null
        exportData = null
        fileWorker.shutdown()
        super.onDestroy()
    }
}
