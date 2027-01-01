package dev.sierror.ledger

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.ActivityManager
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Base64
import androidx.core.app.ActivityCompat
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone
import java.util.concurrent.Executors

/**
 * The Activity handles only decisions needing a visible screen. Schedule reads,
 * receiver deliveries and writes share one worker in this process. Requesting a
 * test never changes the reminder preference or posts a financial transaction.
 */
internal class Reminders(private val screen: Activity) {
    val requestId = 845
    private var pending: MethodChannel.Result? = null
    private val app = screen.applicationContext

    fun handle(call: MethodCall, reply: MethodChannel.Result) {
        when (call.argument<String>("operation")) {
            "clearReview" -> {
                val nm=app.getSystemService(NotificationManager::class.java)
                for(tag in listOf("review","duplicate")) nm.cancel(tag,4053)
                NoticeCenter.prefs(app).edit().remove("_review").remove("_duplicate").apply()
                reply.success(null)
            }
            "clearFailure" -> {
                app.getSystemService(NotificationManager::class.java).cancel("failure",4053)
                reply.success(null)
            }
            "options" -> {
                val edit = NoticeCenter.prefs(app).edit()
                val key = call.argument<String>("key")
                if (key != null && !key.startsWith("_")) {
                    when (val v = call.argument<Any>("value")) {
                        is Int -> edit.putInt(key,v)
                        is Boolean -> edit.putBoolean(key,v)
                    }
                    edit.apply()
                }
                onWorker(reply) { NoticeCenter.status(app) }
            }
            "exact","battery","promotion","vibration" -> reply.success(mapOf("opened" to
                (NoticeCenter.settings(screen,call.argument<String>("operation")!!) || openSettings(true))))
            "sync" -> {
                val minute = call.argument<Int>("minute") ?: 540
                val active = call.argument<Boolean>("enabled") == true
                val anchor = call.argument<Int>("anchor") ?: 0
                val days = call.argument<String>("days").orEmpty()
                val targets = call.argument<List<String>>("targets").orEmpty().toSet()
                onWorker(reply) {
                    val p = NoticeCenter.prefs(app)
                    val rules=org.json.JSONArray(call.argument<List<Map<String,Any>>>("earlyRules").orEmpty()).toString()
                    p.edit().putString("_rules",rules).apply()
                    val early = NoticeCenter.targets(app)
                    val keys = early.map { it.substringAfter('|') }.toSet()
                    for (old in p.getStringSet("_early",null).orEmpty()-early) {
                        val key = old.substringAfter('|')
                        if (key !in keys) app.getSystemService(NotificationManager::class.java).cancel(key,4051)
                    }
                    p.edit().putStringSet("_early",early)
                        .putStringSet("_credit",call.argument<List<String>>("creditKeys").orEmpty().toSet()).apply()
                    BillAlarms.syncTargets(app, targets)
                    BillAlarms.schedule(app, BillDays(active, minute, anchor, days))
                }
            }
            "request" -> {
                if (pending != null) {
                    reply.error("busy", "正在请求通知权限", null)
                    return
                }
                if (BillAlarms.needsRuntimePermission(screen)) {
                    pending = reply
                    try {
                        ActivityCompat.requestPermissions(
                            screen, arrayOf(Manifest.permission.POST_NOTIFICATIONS), requestId
                        )
                    } catch (_: Exception) {
                        permissionResult(false)
                    }
                } else onWorker(reply) { BillAlarms.schedule(app) }
            }
            "test" -> onWorker(reply) { BillAlarms.test(app) }
            "permissions" -> reply.success(mapOf("opened" to openSettings(true)))
            "background" -> reply.success(mapOf("opened" to openSettings(false)))
            else -> reply.notImplemented()
        }
    }

    private fun onWorker(reply: MethodChannel.Result, work: () -> Map<String, Any?>) {
        BillAlarms.queue.execute {
            val state = try { work() } catch (_: Exception) { null }
            screen.runOnUiThread {
                if (state == null) {
                    reply.error("reminders", "无法更新系统提醒", null)
                    return@runOnUiThread
                }
                val requestable = BillAlarms.needsRuntimePermission(screen) &&
                    (!BillAlarms.asked(app) || ActivityCompat.shouldShowRequestPermissionRationale(
                        screen, Manifest.permission.POST_NOTIFICATIONS
                    ))
                reply.success(state + ("requestable" to requestable))
            }
        }
    }

    fun permissionResult(decided: Boolean = true) {
        val reply = pending ?: return
        pending = null
        onWorker(reply) {
            if (decided) BillAlarms.markAsked(app)
            BillAlarms.schedule(app)
        }
    }

    fun dispose() {
        val reply = pending
        pending = null
        reply?.success(null)
    }

    private fun openSettings(notifications: Boolean): Boolean {
        val intents = mutableListOf<Intent>()
        if (notifications && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = screen.getSystemService(NotificationManager::class.java)
            if (manager?.areNotificationsEnabled() == true &&
                manager.getNotificationChannel(BillAlarms.CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE) {
                intents += Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, screen.packageName)
                    .putExtra(Settings.EXTRA_CHANNEL_ID, BillAlarms.CHANNEL)
            }
            intents += Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, screen.packageName)
        }
        // No vendor-specific autostart intent or battery exemption. The user
        // decides which controls to change on the device's own details screen.
        intents += Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", screen.packageName, null))
        for (intent in intents) {
            try {
                screen.startActivity(intent)
                return true
            } catch (_: Exception) {
                // A customized device might not provide notification settings.
            }
        }
        return false
    }
}

/** Civil days, not UTC alarm instants. Rebuild the wall clock after zone edits. */
internal data class BillDays(
    val enabled: Boolean,
    val minute: Int,
    val anchor: Int,
    val encoded: String
) {
    init {
        require(minute in 0..1439 && anchor in -25567..84005 && encoded.length <= 20000)
    }
    fun clock(zone: TimeZone) = BillSchedule(
        minute, anchor,
        if (enabled && encoded.isNotEmpty()) Base64.decode(encoded, Base64.NO_WRAP) else ByteArray(0),
        zone
    )
}

internal object BillAlarms {
    const val CHANNEL = "ledger.bill.reminders"
    const val ACTION = "dev.sierror.ledger.BILL_ALARM"
    private const val PLAN_ACTION = "dev.sierror.ledger.PLANS"
    private const val ALARM_ID = 4051
    private const val TEST_ID = 4052
    private const val NONE = NO_BILL_DAY
    val queue = Executors.newSingleThreadExecutor()

    private fun preferences(context: Context) =
        context.getSharedPreferences("local_bill_reminders", Context.MODE_PRIVATE)

    fun asked(context: Context) = preferences(context).getBoolean("asked", false)

    fun markAsked(context: Context) {
        preferences(context).edit().putBoolean("asked", true).apply()
    }

    fun needsRuntimePermission(context: Context) =
        Build.VERSION.SDK_INT >= 33 &&
        context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED

    private fun getManager(context: Context) =
        context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    fun allowed(context: Context): Boolean {
        if (needsRuntimePermission(context)) return false
        val manager = getManager(context)
        if (!manager.areNotificationsEnabled()) return false
        return Build.VERSION.SDK_INT < 26 ||
            manager.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE
    }

    private fun alarm(context: Context): PendingIntent {
        val intent = Intent(context, BillAlarmReceiver::class.java).setAction(ACTION)
        return PendingIntent.getBroadcast(context, ALARM_ID, intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }

    private fun read(context: Context): BillDays {
        val state = preferences(context)
        return BillDays(
            state.getBoolean("enabled", false),
            state.getInt("minute", 540),
            state.getInt("anchor", 0),
            state.getString("days", "").orEmpty()
        )
    }

    @Suppress("DEPRECATION")
    @SuppressLint("MissingPermission")
    private fun Notification.Builder.setTimeoutAfterCompat(ms: Long): Notification.Builder {
        if (Build.VERSION.SDK_INT >= 26) setTimeoutAfter(ms)
        return this
    }

    fun syncTargets(context: Context, targets: Set<String>) {
        val prefs = preferences(context)
        val old = prefs.getStringSet("targets", emptySet()).orEmpty()
        for (removed in old - targets) {
            getManager(context).cancel(removed.substringAfter('|'), ALARM_ID)
        }
        prefs.edit().putStringSet("targets", targets).apply()
    }

    fun posted(context: Context, m: Map<*,*>) {
        val kind = m["kind"] as? String ?: "success"
        val p = NoticeCenter.prefs(context)
        if (!NoticeCenter.on(context,kind,kind!="duplicate")) return
        val id = m["id"] as? String ?: ""
        val count = m["count"] as? Int ?: 1
        if (kind != "success") {
            val fingerprint = m["fingerprint"] as? String ?: ""
            if (fingerprint.isNotEmpty() && fingerprint == p.getString("_"+kind,null)) return
            val body = when(kind) {
                "failure" -> "保存失败，点击查看"
                "duplicate" -> "有疑似重复的支付记录，请核对"
                else -> "有支付记录需要确认"
            }
            if (notify(context,false,body,posted=true,route=if(kind=="failure") "saveFailure" else "review",tag=kind))
                p.edit().putString("_"+kind,fingerprint).apply()
            return
        }
        val merge = NoticeCenter.on(context,"merge")
        val now = android.os.SystemClock.elapsedRealtime()
        val prior = if (merge && now-p.getLong("_last",-60000) in 0L..5000L) p.getInt("_count",0) else 0
        val total = count+prior
        val parts = listOf("amount","merchant","platform","category").mapNotNull {
            if (NoticeCenter.on(context,it,it=="platform")) (m[it] as? String)?.take(48)?.takeIf { v -> v.isNotBlank() } else null
        }
        val text = if (total==1 && parts.isNotEmpty()) parts.joinToString(" · ") else "已记入 $total 笔，点击查看流水"
        val short = when {
            total > 1 -> "已记${total}笔"
            NoticeCenter.on(context,"amount",false) -> m["amount"] as? String
            else -> null
        }
        if (notify(context,false,text,posted=true,route=if(total==1 && id.isNotEmpty()) "view:$id" else "ledger",
            tag=if(merge) "success" else id, short=short))
            p.edit().putLong("_last",if(merge) now else -60000L).putInt("_count",total).apply()
    }

    fun notify(context: Context, test: Boolean, body: String,
                       key: String? = null, posted: Boolean = false, route: String = "ledger",
                       tag: String? = null, until: Long = 0, short: String? = null): Boolean {
        val p = NoticeCenter.prefs(context)
        if (!test && NoticeCenter.quiet(context)) return true
        if (key != null && !NoticeCenter.on(context,"pending")) return true
        if (!allowed(context)) return false
        return try {
            val manager = getManager(context)
            val builder = if (Build.VERSION.SDK_INT >= 26) {
                if (manager.getNotificationChannel(CHANNEL) == null) {
                    val channel = NotificationChannel(CHANNEL, "账单提醒", NotificationManager.IMPORTANCE_HIGH)
                    channel.description = "周期账单的到期提醒和测试通知"
                    channel.lockscreenVisibility = Notification.VISIBILITY_PRIVATE
                    manager.createNotificationChannel(channel)
                }
                Notification.Builder(context, CHANNEL)
            } else {
                Notification.Builder(context).setPriority(Notification.PRIORITY_HIGH)
            }
            val intent = Intent(context, MainActivity::class.java)
                .setAction(if (posted) "com.ledgerlens.app.LEDGER" else PLAN_ACTION)
                .apply {
                    if (posted) {
                        data = Uri.Builder().scheme("ledgerlens").authority("notice").appendPath(route).build()
                        putExtra("noticeToken",NoticeCenter.token(context))
                        putExtra("noticeRoute",route)
                    }
                    if (key != null) {
                        data = Uri.Builder().scheme("ledgerlens").authority("bill").appendPath(key).build()
                        putExtra("billKey", key)
                    }
                }
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            val open = PendingIntent.getActivity(context, ALARM_ID, intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val visibleBody = if (!test && AppGate.enabled(context)) "解锁 Ledgerlens 查看账单" else body
            val locked = AppGate.enabled(context)
            val live = NoticeCenter.on(context,"island") && (test ||
                (key != null && NoticeCenter.on(context,if (p.getStringSet("_credit",null).orEmpty().contains(key)) "creditIsland" else "billIsland")) ||
                (posted && (route.startsWith("view:") || route=="ledger" || route=="review") && NoticeCenter.on(context,"autoIsland")))
            val timeout = when {
                test || route=="review" -> 120000L
                posted && route.startsWith("view:") || posted && route=="ledger" -> p.getInt("duration",8)*1000L
                until>0 -> maxOf(1000L,until-System.currentTimeMillis())
                else -> 86400000L
            }
            if (live && (test || until>0 || posted) && NoticeCenter.on(context,"timer")) {
                builder.setWhen(System.currentTimeMillis()+timeout).setUsesChronometer(true).setChronometerCountDown(true)
            }
            if (route.startsWith("view:") && !locked) {
                for ((action,label) in listOf("edit" to "修改金额 / 分类","undo" to "撤销")) {
                    val target = action+":"+route.substringAfter(':')
                    val link = Intent(intent).putExtra("noticeRoute",target)
                        .setData(Uri.Builder().scheme("ledgerlens").authority("notice").appendPath(target).build())
                    builder.addAction(R.drawable.ic_bill_reminder,label,PendingIntent.getActivity(context,4053,link,
                        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
                }
            }
            if (live && Build.VERSION.SDK_INT >= 36) {
                builder.extras.putBoolean("android.requestPromotedOngoing", true)
                runCatching { builder.javaClass.getMethod("setShortCriticalText",CharSequence::class.java).invoke(builder,when {
                    test -> "测试"
                    route=="review" -> "待确认"
                    posted -> if (locked) "已记账" else short ?: "已记账"
                    until>0 -> "即将到期"
                    else -> "待确认"
                }) }
            }
            val notification = builder
                .setSmallIcon(R.drawable.ic_bill_reminder)
                .setColor(0xffbf5838.toInt())
                .setContentTitle(if (route=="saveFailure") "账本保存失败" else if (route=="review") "支付记录待处理" else if (posted) "自动记账完成" else if (test) "Ledgerlens 通知测试" else "周期账单提醒")
                .setContentText(visibleBody)
                .setStyle(Notification.BigTextStyle().bigText(visibleBody))
                .setOngoing(live)
                .setTimeoutAfterCompat(timeout)
                .setCategory(Notification.CATEGORY_REMINDER)
                .setVisibility(if (locked || NoticeCenter.on(context,"private")) Notification.VISIBILITY_PRIVATE else Notification.VISIBILITY_PUBLIC)
                .setLocalOnly(true)
                .setContentIntent(open)
                .setAutoCancel(key == null)
                .build()
            val nid = if (posted) 4053 else if (test) TEST_ID else ALARM_ID
            try { manager.notify(tag ?: key,nid,notification) } catch (e: Exception) {
                if (!live) throw e
                builder.extras.remove("android.requestPromotedOngoing")
                manager.notify(tag ?: key,nid,builder.setOngoing(false).setUsesChronometer(false).build())
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    fun deliverTest(context: Context) {
        val p = preferences(context)
        val at = p.getLong("testAt",0L)
        if (System.currentTimeMillis()-at !in -100L..120000L) return
        p.edit().remove("testAt").apply()
        notify(context,true,"实时通知测试 · 不会产生账单")
    }

    fun test(context: Context): Map<String, Any?> {

        val sent = allowed(context) && runCatching {
            val op = NoticeCenter.intent(context,NoticeCenter.TEST)
            val at = System.currentTimeMillis()+3000L
            val am = context.getSystemService(AlarmManager::class.java)
            val exact = NoticeCenter.exact(context) && runCatching {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,at,op)
            }.isSuccess
            if (!exact) {
                runCatching { am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,at,op) }
                android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({ queue.execute { deliverTest(context) } },3000)
            }
            preferences(context).edit().putLong("testAt",at).apply()
        }.isSuccess
        return mapOf("sent" to sent, "granted" to allowed(context))
    }

    /**
     * One outstanding alarm, regardless of number of bills or repeats.
     * Re-read the local projection on every wake rather than trusting extras
     * from a stale intent. Permission recovery can catch up an armed reminder
     * later the same day, but never replay old notifications in a burst.
     */
    fun schedule(context: Context, update: BillDays? = null): Map<String, Any?> {
        val prefs = preferences(context)
        val previous = read(context)
        val days = update ?: previous
        val now = System.currentTimeMillis()
        val zone = TimeZone.getDefault()
        val calendar = days.clock(zone)
        val priorCalendar = if (previous == days) calendar else previous.clock(zone)
        val granted = allowed(context)
        val restricted = Build.VERSION.SDK_INT >= 28 &&
            (context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager).isBackgroundRestricted
        val manager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val oldDelivery = prefs.getInt("delivered", NONE)
        val recent = prefs.getStringSet("sentDays", null)?.mapNotNull { it.toIntOrNull() }?.toSet()
            ?: if (oldDelivery == NONE) emptySet() else setOf(oldDelivery)
        val prior = BillHistory(prefs.getInt("next", NONE), prefs.getInt("missed", NONE), recent)
        val result = calendar.advance(now, priorCalendar, prior) {
            val prefix = "${calendar.localDay(now)}|"
            val keys = prefs.getStringSet("targets", emptySet()).orEmpty()
                .filter { it.startsWith(prefix) }.map { it.substringAfter('|') }.sorted()
            if (!granted) false
            else if (keys.isEmpty() || !NoticeCenter.on(context,"pending")) notify(context, false, "有账单即将到期，轻点查看周期与计划。")
            else keys.mapIndexed { i, key ->
                notify(context, false, "第 ${i + 1} 笔 · 共 ${keys.size} 笔，轻点查看详情", key)
            }.all { it }
        }
        val next = result.next
        var error = false
        if (previous.enabled && (!days.enabled || days.encoded.isEmpty())) {
            try {
                getManager(context).cancel(ALARM_ID)
                if (!days.enabled) getManager(context).cancel(TEST_ID)
            } catch (_: Exception) {
                // Failure to clear a posted card must not prevent alarm cancellation.
            }
        }
        if (previous != days || prior != result || prefs.contains("delivered")) {
            val saved = prefs.edit()
                .putBoolean("enabled", days.enabled)
                .putInt("minute", days.minute)
                .putInt("anchor", days.anchor)
                .putString("days", days.encoded)
                .putInt("next", next)
                .putStringSet("sentDays", result.sent.map { it.toString() }.toSet())
                .remove("delivered")
                .putInt("missed", result.missed)
                .commit()
            if (!saved) error = true
        }

        var precise = false
        var scheduled = false
        if (!error && next != NONE && granted) {
            val at = calendar.trigger(next)
            if (at > now) {
                try {
                    precise = NoticeCenter.arm(context,at,alarm(context))
                    scheduled = true
                } catch (_: Exception) {
                    error = true
                }
            }
        }
        if (!scheduled && (prior.next != NONE || previous.enabled)) {
            try { manager.cancel(alarm(context)) } catch (_: Exception) { error = true }
        }
        val failedBase = error
        var failedExtra = false
        val extra = runCatching { NoticeCenter.early(context) }.getOrElse { error = true; failedExtra = true; false }
        return mapOf(
            "failed" to listOf(failedBase,failedExtra).count { it },
            "queued" to listOf(scheduled,extra).count { it },
            "precise" to precise,
            "granted" to granted,
            "restricted" to restricted,
            "next" to if (scheduled) next else null,
            "missed" to (result.missed != NONE),
            "error" to error
        )
    }
}

class BillAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            NoticeCenter.TEST, NoticeCenter.EARLY, "android.app.action.SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED", BillAlarms.ACTION, Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED, Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED -> Unit
            else -> return
        }
        val pending = goAsync()
        val app = context.applicationContext
        BillAlarms.queue.execute {
            try {
                when(intent.action) {
                    NoticeCenter.TEST -> BillAlarms.deliverTest(app)
                    NoticeCenter.EARLY -> {
                        BillAlarms.schedule(app)
                        NoticeCenter.early(app,true)
                    }
                    else -> { BillAlarms.schedule(app); BackgroundPayments.request(app) }
                }
            } catch (_: Exception) {
                // Keep the saved projection. Opening the app retries delivery
                // registration without exposing account data to logs.
            } finally {
                pending.finish()
            }
        }
    }
}
