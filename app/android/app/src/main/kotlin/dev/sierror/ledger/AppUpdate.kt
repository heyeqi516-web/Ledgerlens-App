package dev.sierror.ledger

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.util.concurrent.CancellationException
import java.util.concurrent.Executors
import javax.net.ssl.HttpsURLConnection

class UpdateProvider : FileProvider()

/** Download is independent of installation. No permission or installer UI on resume. */
@Suppress("DEPRECATION")
internal class AppUpdate(
    private val activity: Activity,
    private val available: () -> Boolean,
    private val progress: (Double) -> Unit,
) {
    companion object {
        // Old Activity jobs must finish cleaning up before a new worker touches the same cache.
        private val worker = Executors.newSingleThreadExecutor()
    }

    private val main = Handler(Looper.getMainLooper())
    private var current: Job? = null
    private class Job(val install: Boolean, val reply: MethodChannel.Result) {
        @Volatile var cancelled = false
        @Volatile var connection: HttpsURLConnection? = null
        var percent = 0
        fun checkActive() { if (cancelled) throw CancellationException() }
    }

    private fun fetch(asset: UpdateAsset, job: Job, read: (InputStream) -> Unit) {
        var uri = asset.source
        repeat(5) {
            job.checkActive()
            if (!asset.permits(uri)) throw UpdateFailure("updateNetwork")
            val request = uri.toURL().openConnection() as HttpsURLConnection
            job.connection = request
            try {
                request.instanceFollowRedirects = false
                request.useCaches = false
                request.connectTimeout = 15000
                request.readTimeout = 30000
                request.setRequestProperty("Accept-Encoding", "identity")
                job.checkActive()
                when (request.responseCode) {
                    200 -> {
                        val size = request.getHeaderField("Content-Length")
                        if (size != null && size.toLongOrNull() != asset.size) throw UpdateFailure("updateVerify")
                        request.inputStream.use(read)
                        return
                    }
                    301, 302, 303, 307, 308 -> uri = uri.resolve(request.getHeaderField("Location") ?: throw IOException())
                    else -> throw IOException()
                }
            } finally {
                runCatching { request.disconnect() }
                job.connection = null
            }
        }
        throw IOException()
    }

    private val flags get() = if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES
        else PackageManager.GET_SIGNATURES

    private fun PackageInfo.code() = if (Build.VERSION.SDK_INT >= 28) longVersionCode else versionCode.toLong()
    private fun PackageInfo.signers(): Set<String> {
        val current = if (Build.VERSION.SDK_INT >= 28) signingInfo?.apkContentsSigners else signatures
        return current.orEmpty().map { it.toCharsString() }.toSet()
    }

    private fun inspect(asset: UpdateAsset, installed: PackageInfo, file: File) {
        val apk = activity.packageManager.getPackageArchiveInfo(file.absolutePath, flags)
            ?: throw UpdateFailure("updateVerify")
        asset.validateApk(apk.packageName, apk.versionName, installed.code(), apk.code(),
            installed.signers(), apk.signers())
    }

    private fun installer(file: File): Intent {
        val manager = activity.packageManager
        if (Build.VERSION.SDK_INT >= 26 && !manager.canRequestPackageInstalls()) {
            return Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + activity.packageName))
        }
        val uri = FileProvider.getUriForFile(activity, activity.packageName + ".updates", file)
        val intent = Intent(Intent.ACTION_VIEW)
            .setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        val target = manager.queryIntentActivities(intent,
            PackageManager.MATCH_DEFAULT_ONLY or PackageManager.MATCH_SYSTEM_ONLY)
            .firstOrNull { it.activityInfo.exported }?.activityInfo ?: throw UpdateFailure("updateInstall")
        return intent.setClassName(target.packageName, target.name)
    }

    fun start(arguments: Any?, reply: MethodChannel.Result, install: Boolean) {
        if (current != null || !available()) { reply.error("busy", null, null); return }
        val job = Job(install, reply)
        current = job
        if (!install) progress(0.0)
        worker.execute {
            val outcome = runCatching {
                job.checkActive()
                val asset = UpdateAsset.parse(arguments)
                if (activity.packageName != UpdateAsset.packageId) throw UpdateFailure("updateMismatch")
                val installed = activity.packageManager.getPackageInfo(activity.packageName, flags)
                asset.requireNewer(installed.versionName)
                val cache = UpdateCache(File(activity.cacheDir, "ledger-updates"))
                val verify = { file: File -> inspect(asset, installed, file) }
                if (install) {
                    installer(cache.validate(asset, job::checkActive, verify))
                } else {
                    cache.download(asset, job::checkActive, { value ->
                        val percent = (value * 100).toInt()
                        if (percent > job.percent) {
                            job.percent = percent
                            main.post { if (current === job) progress(value) }
                        }
                    }, verify) { read -> fetch(asset, job, read) }
                    null
                }
            }
            main.post {
                if (current !== job) return@post
                current = null
                val error = outcome.exceptionOrNull()
                val launch = outcome.getOrNull()
                when {
                    error != null -> reply.error((error as? UpdateFailure)?.code ?:
                        if (install) "updateInstall" else "updateNetwork", null, null)
                    !install -> { progress(1.0); reply.success(true) }
                    !available() || launch == null -> reply.error("updateInstall", null, null)
                    else -> try {
                        activity.startActivity(launch)
                        reply.success(if (launch.action == Intent.ACTION_VIEW) "opened" else "permission")
                    } catch (_: Exception) {
                        reply.error("updateInstall", null, null)
                    }
                }
            }
        }
    }

    fun stop(locked: Boolean) {
        if (locked || current?.install == true) cancel()
    }

    fun cancel() {
        val job = current ?: return
        current = null
        job.cancelled = true
        if (job.install) job.reply.error("updateInstall", null, null) else job.reply.success(false)
        job.connection?.let { request -> Thread { runCatching { request.disconnect() } }.start() }
    }
}
