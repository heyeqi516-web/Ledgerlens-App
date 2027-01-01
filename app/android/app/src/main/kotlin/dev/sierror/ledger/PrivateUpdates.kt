package dev.sierror.ledger

import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.content.pm.PackageManager
import android.text.InputType
import android.widget.*
import androidx.core.content.FileProvider
import org.json.JSONObject
import java.io.File
import java.net.URL
import java.util.concurrent.atomic.AtomicBoolean
import javax.net.ssl.HttpsURLConnection
import kotlin.concurrent.thread

internal object PrivateUpdates {
    private const val api = "https://api.github.com/repos/heyeqi516-web/Ledgerlens-App/releases"
    private const val scope = "privateUpdates"
    private val busy = AtomicBoolean()
    private fun prefs(a: Activity) = a.getSharedPreferences(scope, 0)

    fun settings(a: Activity) {
        val field = EditText(a).apply {
            hint = "只读令牌（留空沿用）"
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
        }
        val auto = CheckBox(a).apply {
            text = "启动时自动检查并下载（每天一次）"
            isChecked = prefs(a).getBoolean("auto", false)
        }
        val box = LinearLayout(a).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(40, 10, 40, 10)
            addView(field)
            addView(auto)
        }
        AlertDialog.Builder(a).setTitle("Ledgerlens 私有更新")
            .setMessage("使用仅限 Ledgerlens-App 的 GitHub 细粒度令牌，Contents 只读。令牌加密保存在本机。")
            .setView(box).setNegativeButton("取消", null)
            .setNeutralButton("解除授权") { _, _ ->
                Credentials(a).access(scope, "remove", null)
                prefs(a).edit().clear().apply()
            }.setPositiveButton("保存并检查") { _, _ ->
                val token = field.text.toString().trim()
                try {
                    if (token.isNotEmpty()) check(Credentials(a).access(scope, "write", token) == true)
                    prefs(a).edit().putBoolean("auto", auto.isChecked).apply()
                    check(a, true)
                } catch (_: Exception) {
                    Toast.makeText(a, "令牌保存失败", Toast.LENGTH_LONG).show()
                }
            }.show()
    }

    private fun fetch(path: String, token: String, binary: Boolean = false): HttpsURLConnection {
        val conn = URL(api + path).openConnection() as HttpsURLConnection
        conn.instanceFollowRedirects = false
        conn.connectTimeout = 15000
        conn.readTimeout = 45000
        conn.setRequestProperty("Authorization", "Bearer $token")
        conn.setRequestProperty("Accept", if (binary) "application/octet-stream" else "application/vnd.github+json")
        if (binary && conn.responseCode == 302) {
            val target = URL(conn.getHeaderField("Location"))
            conn.disconnect()
            require(target.protocol == "https" && target.host.endsWith(".githubusercontent.com"))
            return (target.openConnection() as HttpsURLConnection).apply {
                connectTimeout = 15000
                readTimeout = 45000
                instanceFollowRedirects = false
            }
        }
        return conn
    }

    @Suppress("DEPRECATION")
    fun check(a: Activity, manual: Boolean) {
        val settings = prefs(a)
        val now = System.currentTimeMillis()
        if (!manual && (!settings.getBoolean("auto", false) ||
                now - settings.getLong("last", 0) in 0L until 86400000L)) return
        if (!busy.compareAndSet(false, true)) return
        fun message(text: String) {
            if (manual) a.runOnUiThread { Toast.makeText(a, text, Toast.LENGTH_LONG).show() }
        }
        thread {
            try {
                val token = Credentials(a).access(scope, "read", null) as? String
                    ?: return@thread message("请先填写只读令牌")
                val release = JSONObject(fetch("/latest", token).inputStream.bufferedReader().use { it.readText() })
                val code = release.getString("tag_name").substringAfterLast("-build").toInt()
                val pm = a.packageManager
                val installed = pm.getPackageInfo(a.packageName, PackageManager.GET_SIGNATURES)
                if (code <= installed.versionCode) {
                    settings.edit().putLong("last", now).apply()
                    return@thread message("已是最新版本")
                }
                val assets = release.getJSONArray("assets")
                val asset = (0 until assets.length()).map { assets.getJSONObject(it) }
                    .single { it.getString("name").endsWith(".apk") }
                message("发现新版，正在下载")
                val dir = File(a.cacheDir, "updates").apply { mkdirs() }
                val apk = File(dir, "ledgerlens-$code.apk")
                val temp = File(dir, "download.tmp")
                fetch("/assets/${asset.getLong("id")}", token, true).inputStream.use { input ->
                    temp.outputStream().use { input.copyTo(it) }
                }
                require(temp.length() == asset.getLong("size"))
                require(temp.renameTo(apk))
                val info = requireNotNull(pm.getPackageArchiveInfo(apk.path, PackageManager.GET_SIGNATURES))
                require(info.packageName == a.packageName && info.versionCode == code &&
                    !installed.signatures.isNullOrEmpty() && installed.signatures.contentEquals(info.signatures))
                settings.edit().putLong("last", now).apply()
                a.runOnUiThread {
                    if (a.isFinishing || a.isDestroyed) return@runOnUiThread
                    AlertDialog.Builder(a).setTitle("Ledgerlens ${info.versionName} 可更新")
                        .setMessage("安装包已下载并核对签名。").setNegativeButton("稍后", null)
                        .setPositiveButton("安装") { _, _ ->
                            val uri = FileProvider.getUriForFile(a, a.packageName + ".privateupdates", apk)
                            runCatching {
                                a.startActivity(Intent(Intent.ACTION_VIEW)
                                    .setDataAndType(uri, "application/vnd.android.package-archive")
                                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                            }.onFailure { message("请检查系统安装权限") }
                        }.show()
                }
            } catch (_: Exception) {
                message("更新检查失败，请核对网络、仓库授权与发布包")
            } finally {
                busy.set(false)
            }
        }
    }
}
