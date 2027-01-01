package dev.sierror.ledger

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import io.flutter.plugin.common.MethodChannel

/** Permission preparation never starts a recording. */
internal class Dictation(
    private val activity: Activity,
    private val speech: SpeechPack,
    private val unlocked: () -> Boolean,
    private val progress: (String?) -> Unit,
    private val level: (Double) -> Unit,
    private val permission: (Boolean) -> Unit,
) {
    private val local = Mandarin(activity.applicationContext, speech.archive)
    companion object { const val permissionCode = 839 }
    private var waiting: MethodChannel.Result? = null

    private var permissionForHold = false

    private fun granted() = activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
        PackageManager.PERMISSION_GRANTED

    private var accessOnly: MethodChannel.Result? = null

    private fun available(reply: MethodChannel.Result): Boolean {
        if (!unlocked()) reply.error("locked", "请先解锁账本", null)
        else if (!speech.ready) reply.error("speechMissing", "请先安装语音包", null)
        else return true
        return false
    }

    fun microphone(reply: MethodChannel.Result, request: Boolean) {
        if (request && !available(reply)) return
        if (!request || granted() || waiting != null || permissionForHold || accessOnly != null) {
            reply.success(granted())
            return
        }
        accessOnly = reply
        try {
            activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), permissionCode)
        } catch (_: Exception) {
            accessOnly = null
            reply.success(false)
        }
    }

    fun start(reply: MethodChannel.Result, held: Boolean = false) {
        if (!available(reply)) return
        if (waiting != null || permissionForHold || accessOnly != null) {
            reply.error("busy", "正在听", null)
            return
        }
        if (!granted()) {
            // The system dialog interrupts the finger gesture. Never start a
            // microphone after the user has already lifted their finger.
            permissionForHold = held
            if (held) reply.error("permission", null, null) else waiting = reply
            try {
                activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), permissionCode)
            } catch (_: Exception) {
                permissionForHold = false
                if (held) permission(false) else finish(error = "麦克风未开启")
            }
            return
        }
        waiting = reply
        record(held)
    }

    fun permissionResult() {
        accessOnly?.let { result ->
            accessOnly = null
            result.success(unlocked() && speech.ready && granted())
            return
        }
        if (permissionForHold) {
            permissionForHold = false
            permission(unlocked() && speech.ready && granted())
            return
        }
        val result = waiting ?: return
        if (!available(result)) { waiting = null; return }
        if (!granted()) {
            finish(error = "麦克风未开启")
            return
        }
        record(false)
    }

    private fun record(held: Boolean) {
        progress(null)
        local.start(progress, if (held) level else null) { text, error -> finish(text, error) }
    }

    fun stop() = local.finish()
    fun cancel() = finish()
    fun unload() {
        cancel()
        local.unload()
    }
    fun close() {
        accessOnly?.success(false)
        accessOnly = null
        cancel()
        local.close()
    }
    private fun finish(text: String? = null, error: String? = null) {
        val result = waiting ?: return
        waiting = null
        local.cancel()
        if (error != null) result.error("speech", error, null) else result.success(text)
    }
}
