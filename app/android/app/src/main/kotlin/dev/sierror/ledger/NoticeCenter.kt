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
    @Synchronized fun token(c: Context): String {
        val state = prefs(c)
        return state.getString("_token", null) ?: java.util.UUID.randomUUID().toString().also {
            state.edit().putString("_token", it).apply()
        }
    }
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
    fun targets(c: Context): Set<String> {
        val saved=prefs(c)
        val json=saved.getString("_rules",null) ?: return saved.getStringSet("_early",null).orEmpty()
        val rules=org.json.JSONArray(json)
        val now=Calendar.getInstance()
        val today=Math.floorDiv(System.currentTimeMillis()+now.timeZone.getOffset(System.currentTimeMillis()),86400000L)
        val result=mutableSetOf<String>()
        for(i in 0 until rules.length()) {
            val r=rules.getJSONObject(i)
            val anchor=r.getInt("anchor")
            val bits=java.util.BitSet.valueOf(android.util.Base64.decode(r.getString("bits"),android.util.Base64.NO_WRAP))
            val first=maxOf(0,(today-anchor-2).toInt())
            val n=bits.nextSetBit(first)
            if(n<0) continue
            // Only the next occurrence is needed. Each alarm wake replenishes it.
            var index=n
            var found=0
            while(index>=0) {
                val day=java.util.GregorianCalendar(java.util.TimeZone.getTimeZone("UTC")).apply { timeInMillis=(anchor.toLong()+index)*86400000L }
                val time=r.getString("time").split(":")
                val cal=Calendar.getInstance().apply {
                    clear();set(day.get(Calendar.YEAR),day.get(Calendar.MONTH),day.get(Calendar.DAY_OF_MONTH),time[0].toInt(),time[1].toInt(),0)
                }
                val at=cal.timeInMillis
                if(at>=System.currentTimeMillis()-60000L) {
                    result.add("$at|"+r.getString("id")+"@"+String.format(java.util.Locale.US,"%04d-%02d-%02d",day.get(Calendar.YEAR),day.get(Calendar.MONTH)+1,day.get(Calendar.DAY_OF_MONTH)))
                    found++
                    if(found==2) break
                }
                index=bits.nextSetBit(index+1)
            }
        }
        return result
    }
    fun early(c: Context, fire: Boolean = false): Boolean {
        val p = prefs(c)
        val op = intent(c,EARLY)
        val am = c.getSystemService(AlarmManager::class.java)
        val lead = p.getInt("ahead",0)*60000L
        val now = System.currentTimeMillis()
        var next = Long.MAX_VALUE
        val targets = targets(c)
        val delivered = p.getStringSet("_done",null).orEmpty().intersect(targets).toMutableSet()
        val muted = p.getStringSet("_muted",null).orEmpty().intersect(targets).toMutableSet()
        if (lead > 0 && on(c,"pending") && BillAlarms.allowed(c)) for (item in targets) {
            val time = item.substringBefore('|').toLongOrNull() ?: continue
            val key = item.substringAfter('|')
            if (item in muted) {
                if (time <= now) muted.remove(item)
                continue
            }
            if (item in delivered) {
                if (time > now) next = minOf(next,time)
                else if (now-time < 60000L) {
                    if (fire) {
                        if (NoticeCenter.quiet(c)) delivered.remove(item)
                        else if (BillAlarms.notify(c,false,"账单已到期，轻点查看",key)) delivered.remove(item)
                        else next = minOf(next,now+1500)
                    } else next = minOf(next,now+1500)
                } else delivered.remove(item)
                continue
            }
            if (time <= now) continue
            val checkAt = time-lead
            if (checkAt > now) next = minOf(next,checkAt)
            else if (NoticeCenter.quiet(c)) muted.add(item)
            else if (fire && BillAlarms.notify(c,false,"账单即将到期，轻点查看",key,until=time)) {
                delivered.add(item)
                next = minOf(next,time)
            } else next = minOf(next,now+1500)
        }
        p.edit().putStringSet("_done",delivered).putStringSet("_muted",muted).remove("_next").apply()
        if (next==Long.MAX_VALUE) { am.cancel(op); return false }
        arm(c,next,op)
        return true
    }
}
