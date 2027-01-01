package dev.sierror.ledger

import android.app.*
import android.app.usage.UsageStatsManager
import android.content.*
import android.os.*
import android.provider.Settings
import android.net.Uri
import java.util.Calendar

internal object NoticeCenter {
    const val TEST = "com.ledgerlens.TEST"
    const val EARLY = "com.ledgerlens.EARLY"
    fun prefs(c: Context) = c.getSharedPreferences("notice39", Context.MODE_PRIVATE)
    fun on(c: Context, key: String, default: Boolean = true) = prefs(c).getBoolean(key, default)
    fun quiet(c: Context): Boolean {
        if (!on(c,"quiet",false)) return false
        val h = Calendar.getInstance().get(Calendar.HOUR_OF_DAY)
        val a = prefs(c).getInt("start",22)
        val b = prefs(c).getInt("end",7)
        return if (a < b) h in a until b else h >= a || h < b
    }
    fun exact(c: Context) = Build.VERSION.SDK_INT < 31 ||
        c.getSystemService(AlarmManager::class.java).canScheduleExactAlarms()
    fun status(c: Context): Map<String,Any?> {
        val nm = c.getSystemService(NotificationManager::class.java)
        val power = c.getSystemService(PowerManager::class.java)
        val res = mutableMapOf<String,Any?>()
        res.putAll(prefs(c).all.filterKeys { !it.startsWith("_") })
        res["exactOk"] = exact(c)
        res["battery"] = power.isIgnoringBatteryOptimizations(c.packageName)
        res["backgroundLimit"] = Build.VERSION.SDK_INT >= 28 && c.getSystemService(ActivityManager::class.java).isBackgroundRestricted
        if (Build.VERSION.SDK_INT >= 28) res["bucket"] = runCatching { c.getSystemService(UsageStatsManager::class.java).appStandbyBucket }.getOrNull()
        if (Build.VERSION.SDK_INT >= 26) res["vibration"] = nm.getNotificationChannel(BillAlarms.CHANNEL)?.shouldVibrate()
        res["supported"] = Build.VERSION.SDK_INT >= 36
        if (Build.VERSION.SDK_INT >= 36) {
            res["promote"] = runCatching { nm.javaClass.getMethod("canPostPromotedNotifications").invoke(nm) as Boolean }.getOrNull()
            res["promoted"] = runCatching { val bit = Notification::class.java.getField("FLAG_PROMOTED_ONGOING").getInt(null); nm.activeNotifications.count { (it.notification.flags and bit) != 0 } }.getOrNull()
        }
        return res
    }
    fun settings(a: Activity, kind: String): Boolean {
        val uri = Uri.parse("package:"+a.packageName)
        val target = when(kind) {
            "exact" -> Intent("android.settings.REQUEST_SCHEDULE_EXACT_ALARM",uri)
            "battery" -> Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
            "promotion" -> Intent("android.settings.APP_NOTIFICATION_PROMOTION_SETTINGS").putExtra(Settings.EXTRA_APP_PACKAGE,a.packageName)
            else -> Intent("android.settings.CHANNEL_NOTIFICATION_SETTINGS").putExtra(Settings.EXTRA_APP_PACKAGE,a.packageName)
                .putExtra(Settings.EXTRA_CHANNEL_ID,BillAlarms.CHANNEL)
        }
        return runCatching { a.startActivity(target); true }.getOrDefault(false)
    }
    fun arm(c: Context, at: Long, op: PendingIntent): Boolean {
        val manager = c.getSystemService(AlarmManager::class.java)
        if (on(c,"precise",false) && exact(c) && runCatching {
                manager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,at,op)
            }.isSuccess) return true
        manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,at,op)
        return false
    }
    fun intent(c: Context, action: String) = PendingIntent.getBroadcast(c,4059,
        Intent(c,BillAlarmReceiver::class.java).setAction(action),PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    fun early(c: Context, fire: Boolean = false): Boolean {
        val p = prefs(c)
        val op = intent(c,EARLY)
        val am = c.getSystemService(AlarmManager::class.java)
        val lead = p.getInt("ahead",0)*60000L
        val now = System.currentTimeMillis()
        var next = Long.MAX_VALUE
        val targets = p.getStringSet("_early",null).orEmpty()
        val delivered = p.getStringSet("_done",null).orEmpty().intersect(targets).toMutableSet()
        if (lead > 0 && on(c,"pending")) for (item in targets) {
            if (item in delivered) continue
            val time = item.substringBefore('|').toLongOrNull() ?: continue
            val key = item.substringAfter('|')
            if (time <= now) continue
            if (time-lead <= now && fire) {
                if (BillAlarms.notify(c,false,"账单即将到期，轻点查看",key,until=time)) delivered.add(item)
            } else if (time-lead > now || p.getLong("_next",0) in 1L..now) next = minOf(next,maxOf(time-lead,now+1500))
        }
        p.edit().putStringSet("_done",delivered).putLong("_next",if(next==Long.MAX_VALUE) 0L else next).apply()
        if (next==Long.MAX_VALUE) { am.cancel(op); return false }
        arm(c,next,op)
        return true
    }
}
