package dev.sierror.ledger

import android.app.Notification
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.Settings
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONArray
import org.json.JSONObject

class PaymentListener : NotificationListenerService() {
    override fun onNotificationPosted(sbn: StatusBarNotification) {
        val pkg = sbn.packageName
        if (pkg != PaymentParser.WX && pkg != PaymentParser.ALI) return
        val n = sbn.notification
        if (n.flags and (Notification.FLAG_GROUP_SUMMARY or Notification.FLAG_ONGOING_EVENT) != 0) return
        if (!PaymentBuffer.enabled(this,pkg)) return
        runCatching {
            val title = n.extras.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: return
            val body = (n.extras.getCharSequence(Notification.EXTRA_BIG_TEXT)
                ?: n.extras.getCharSequence(Notification.EXTRA_TEXT))?.toString() ?: return
            // Contacts can share the display name of a payment service.
            // Never automatically post a conversation or message notification.
            val message = n.category == Notification.CATEGORY_MESSAGE ||
                n.extras.containsKey(Notification.EXTRA_MESSAGES) ||
                (Build.VERSION.SDK_INT >= 26 && n.shortcutId != null)
            val row = PaymentParser.parse(pkg, title, body, message) ?: return
            if (sbn.postTime <= 0 || sbn.postTime > System.currentTimeMillis()+60_000L) return
            PaymentBuffer.offer(this,PaymentParser.id(sbn.key,sbn.postTime,row),sbn.postTime,row)
        }
    }
}

/** Private, bounded receipt queue. No raw notifications, payer IDs or chat content. */
internal object PaymentBuffer {
    var changed: (() -> Unit)? = null
    private fun prefs(c: Context) = c.getSharedPreferences("payment-buffer",Context.MODE_PRIVATE)
    fun enabled(c: Context,pkg: String) = prefs(c).getBoolean(if(pkg==PaymentParser.WX)"wx" else "ali",false)
    private fun component(c: Context) = ComponentName(c,PaymentListener::class.java)
    private fun granted(c: Context): Boolean {
        if (Build.VERSION.SDK_INT >= 27)
            return c.getSystemService(NotificationManager::class.java).isNotificationListenerAccessGranted(component(c))
        return Settings.Secure.getString(c.contentResolver,"enabled_notification_listeners")
            ?.split(':')?.any { ComponentName.unflattenFromString(it)==component(c) } == true
    }
    fun settings(c: Context): Boolean {
        if(Build.VERSION.SDK_INT >= 30 && runCatching {
            c.startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS)
                .putExtra(Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME,component(c).flattenToString()))
        }.isSuccess) return true
        return runCatching { c.startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)) }.isSuccess
    }
    @Synchronized fun configure(c: Context, args: Map<*,*>) {
        val p = prefs(c)
        val scope = args["scope"] as String
        require(scope.matches(Regex("[0-9a-f]{32}")))
        val edit=p.edit()
        if(p.getString("scope","")!=scope) edit.clear()
        edit.putString("scope",scope).putBoolean("wx",args["wx"]==true)
            .putBoolean("ali",args["ali"]==true).putString("grant",args["grant"] as String).apply()
    }
    private fun queue(c: Context) = JSONArray(prefs(c).getString("rows","[]") ?: "[]")
    @Synchronized fun offer(c: Context,id: String, posted: Long, row: ParsedPayment) {
        val p=prefs(c)
        val list=queue(c)
        for (i in 0 until list.length()) if (list.getJSONObject(i).getString("id")==id) return
        if (list.length()>=200) {
            p.edit().putBoolean("full",true).apply()
            changed?.invoke()
            return
        }
        list.put(JSONObject().put("id",id).put("time",posted).put("source",row.source)
            .put("name",row.merchant).put("fen",row.fen).put("strict",row.confident)
            .put("grant",p.getString("grant","")))
        p.edit().putString("rows",list.toString()).apply()
        // Native notification survives a missing Activity / Flutter UI.
        BillAlarms.posted(c,mapOf("kind" to "review","fingerprint" to id))
        BackgroundPayments.request(c)
        changed?.invoke()
    }
    @Synchronized fun read(c: Context, scope: String): Map<String,Any> {
        val p=prefs(c)
        val same=scope.isNotEmpty() && scope==p.getString("scope","")
        return mapOf("granted" to granted(c), "configured" to same,
            "full" to (same && p.getBoolean("full",false)),
            "rows" to (if(same) p.getString("rows","[]").orEmpty() else "[]"))
    }
    @Synchronized fun consume(c: Context,args: Map<*,*>) {
        val p=prefs(c)
        if(args["scope"]!=p.getString("scope",""))return
        val ids=(args["ids"] as List<*>).toSet()
        val list=queue(c)
        for(i in list.length()-1 downTo 0)if(list.getJSONObject(i).getString("id") in ids)list.remove(i)
        p.edit().putString("rows",list.toString()).putBoolean("full",false).apply()
        if(list.length()==0) {
            val manager=c.getSystemService(NotificationManager::class.java)
            manager.cancel("review",4053);manager.cancel("duplicate",4053)
            NoticeCenter.prefs(c).edit().remove("_review").remove("_duplicate").apply()
        }
    }
}
