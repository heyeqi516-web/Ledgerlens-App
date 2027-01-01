package dev.sierror.ledger

import android.app.Activity
import android.app.KeyguardManager
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.os.SystemClock
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.view.inputmethod.InputMethodManager
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import io.flutter.plugin.common.MethodChannel
import kotlin.math.roundToInt

/** Device-local policy. Never exported with a book or inherited from a restore. */
internal class AppGate(private val activity: Activity, private val released: () -> Unit) {
    companion object {
        const val credentialRequest = 843
        private const val PREFS = "ledger_local_gate"
        private const val KEY = "minutes"
        fun minutes(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getInt(KEY, -1)
        fun enabled(context: Context) = minutes(context) >= 0
    }

    private val keys = activity.getSystemService(KeyguardManager::class.java)
    private var shield: LockCover? = null
    private var task: ((Boolean) -> Unit)? = null
    private var signal: CancellationSignal? = null
    private var lastExit: Long? = null
    private var credential = false
    private var live = false
    private var unlocked = !enabled(activity)
    private val content get() = activity.findViewById<ViewGroup>(android.R.id.content)
    val locked get() = enabled(activity) && (!unlocked || shield != null)
    private val coverFlags = WindowManager.LayoutParams.FLAG_SECURE

    fun attach() {
        if (enabled(activity)) {
            activity.window.addFlags(coverFlags)
            cover()
        }
    }

    fun resume() {
        live = true
        if (!locked) return
        val grace = minutes(activity) * 60000L
        val left = lastExit
        lastExit = null
        if (unlocked && left != null && grace > 0 && SystemClock.elapsedRealtime() - left in 0 until grace) {
            reveal()
            return
        }
        unlocked = false
        cover()
        // Post after the window is attached. A cancelled check leaves an
        // explicit unlock action and never reveals the previous activity.
        shield?.post { if (live && locked && task == null) unlock() }
    }

    fun stop() {
        live = false
        if (!credential) invalidate()
        if (!enabled(activity)) return
        if (unlocked && shield == null) lastExit = SystemClock.elapsedRealtime()
        cover()
    }

    private fun cover() {
        shield?.let {
            it.showAction(keys.isDeviceSecure)
            return
        }
        val panel = LockCover(activity) {
            if (keys.isDeviceSecure) unlock() else {
                // A removed device credential never counts as authentication.
                // Returning from Settings goes through the usual resume check.
                try {
                    activity.startActivity(Intent(Settings.ACTION_SECURITY_SETTINGS))
                } catch (_: ActivityNotFoundException) {
                    shield?.showAction(false, canOpenSettings = false)
                } catch (_: SecurityException) {
                    shield?.showAction(false, canOpenSettings = false)
                }
            }
        }.apply { showAction(keys.isDeviceSecure) }
        val views = content
        for (i in 0 until views.childCount) {
            views.getChildAt(i).importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
        }
        shield = panel
        views.addView(panel, ViewGroup.LayoutParams(-1, -1))
        panel.requestFocus()
        activity.getSystemService(InputMethodManager::class.java).hideSoftInputFromWindow(panel.windowToken, 0)
    }

    private fun reveal() {
        unlocked = true
        lastExit = null
        shield?.let { content.removeView(it) }
        shield = null
        for (i in 0 until content.childCount) {
            content.getChildAt(i).importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_AUTO
        }
        released()
    }

    private fun unlock() {
        if (!live || !locked || task != null) return
        verify { ok -> if (ok) reveal() }
    }

    fun configure(minutes: Int, reply: MethodChannel.Result) {
        if (locked || task != null || !live || minutes !in setOf(-1, 0, 1, 5)) {
            reply.error("busy","请先解锁账本",null)
            return
        }
        if (!keys.isDeviceSecure) {
            reply.error("secure","请先设置系统锁屏密码",null)
            return
        }
        verify { ok ->
            if (!ok) { reply.success(null); return@verify }
            val store = activity.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val old = minutes(activity)
            if (!store.edit().putInt(KEY,minutes).commit()) {
                store.edit().putInt(KEY,old).apply()
                reply.error("storage","设置未保存",null)
                return@verify
            }
            unlocked = true
            if (minutes < 0) activity.window.clearFlags(coverFlags) else {
                activity.window.addFlags(coverFlags)
                HomeWidgets.mask(activity.applicationContext)
                activity.getSystemService(android.app.NotificationManager::class.java).cancelAll()
            }
            if (shield != null) reveal()
            reply.success(minutes)
        }
    }

    private fun complete(ok: Boolean) {
        val callback = task ?: return
        task = null
        signal = null
        credential = false
        callback(ok)
    }

    @Suppress("DEPRECATION")
    private fun verify(finish: (Boolean) -> Unit) {
        if (task != null || !keys.isDeviceSecure) { finish(false); return }
        task = finish
        try {
            if (Build.VERSION.SDK_INT >= 30) {
                val token = CancellationSignal()
                signal = token
                BiometricPrompt.Builder(activity).setTitle("验证身份")
                    .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG or
                        BiometricManager.Authenticators.DEVICE_CREDENTIAL)
                    .build().authenticate(token, activity.mainExecutor,
                        object : BiometricPrompt.AuthenticationCallback() {
                            override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                                if (signal === token && live) complete(true)
                            }
                            override fun onAuthenticationError(code: Int, message: CharSequence) {
                                if (signal === token) complete(false)
                            }
                        })
            } else {
                val intent = keys.createConfirmDeviceCredentialIntent("Ledger", "验证身份")
                credential = true
                activity.startActivityForResult(intent ?: error("lock"), credentialRequest)
            }
        } catch (_: Exception) { complete(false) }
    }

    fun credentialResult(ok: Boolean) { if (credential) complete(ok) }
    fun invalidate() {
        val old = signal
        complete(false)
        old?.cancel()
    }
}

/** Opaque before Flutter renders. Only the native verification callback can remove it. */
private class LockCover(activity: Activity, onAction: () -> Unit) : ScrollView(activity) {
    private fun dp(value: Int) = (value * resources.displayMetrics.density).roundToInt()
    private val english = resources.configuration.locales[0]?.language == "en"
    private val hint = TextView(activity)
    private val action = Button(activity)

    init {
        val dark = resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK ==
            Configuration.UI_MODE_NIGHT_YES
        val ink = if (dark) Color.WHITE else Color.rgb(23, 26, 34)
        val blue = if (dark) Color.rgb(143, 192, 255) else Color.rgb(20, 95, 198)
        val fill = if (dark) Color.rgb(30, 46, 67) else Color.rgb(225, 236, 252)
        isFillViewport = true
        isClickable = true
        isFocusableInTouchMode = true
        setBackgroundColor(if (dark) Color.rgb(15, 17, 21) else Color.rgb(247, 248, 250))
        val panel = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(24), dp(48), dp(24), dp(48))
        }
        panel.addView(object : View(activity) {
            private val pen = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                strokeCap = Paint.Cap.ROUND
                strokeWidth = 2.8f
            }

            override fun onDraw(canvas: Canvas) {
                canvas.scale(width / 64f, height / 64f)
                pen.color = fill
                pen.style = Paint.Style.FILL
                canvas.drawCircle(32f, 32f, 32f, pen)
                pen.color = blue
                pen.style = Paint.Style.STROKE
                canvas.drawArc(24f, 15f, 40f, 31f, 180f, 180f, false, pen)
                canvas.drawLine(24f, 23f, 24f, 28f, pen)
                canvas.drawLine(40f, 23f, 40f, 28f, pen)
                canvas.drawRoundRect(18f, 28f, 46f, 48f, 5f, 5f, pen)
                canvas.drawLine(32f, 37f, 32f, 41f, pen)
                pen.style = Paint.Style.FILL
                canvas.drawCircle(32f, 36f, 2.3f, pen)
            }
        }, dp(72), dp(72))
        panel.addView(TextView(activity).apply {
            text = if (english) "Ledger is locked" else "Ledger 已锁定"
            textSize = 24f
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(ink)
            gravity = Gravity.CENTER
            setPadding(0, dp(16), 0, 0)
            if (Build.VERSION.SDK_INT >= 28) isAccessibilityHeading = true
        })
        panel.addView(hint.apply {
            textSize = 15f
            setTextColor(ink)
            gravity = Gravity.CENTER
            setPadding(0, dp(8), 0, 0)
        })
        panel.addView(action.apply {
            setAllCaps(false)
            textSize = 17f
            minWidth = dp(178)
            minHeight = dp(52)
            setPadding(dp(24), dp(12), dp(24), dp(12))
            setTextColor(if (dark) Color.rgb(4, 29, 63) else Color.WHITE)
            backgroundTintList = null
            background = RippleDrawable(
                ColorStateList.valueOf(0x33FFFFFF),
                GradientDrawable().apply {
                    setColor(blue)
                    cornerRadius = dp(26).toFloat()
                }, null
            )
            setOnClickListener { onAction() }
        }, LinearLayout.LayoutParams(-2, -2).apply { topMargin = dp(26) })
        addView(panel, FrameLayout.LayoutParams(-1, -2))
    }

    fun showAction(secure: Boolean, canOpenSettings: Boolean = true) {
        hint.visibility = if (secure) GONE else VISIBLE
        hint.text = if (english) "Set a screen lock in system settings first." else "请先在系统设置中开启屏幕锁"
        action.visibility = if (secure || canOpenSettings) VISIBLE else GONE
        action.text = if (secure) {
            if (english) "Unlock" else "解锁账本"
        } else {
            if (english) "Open settings" else "打开系统设置"
        }
    }
}
