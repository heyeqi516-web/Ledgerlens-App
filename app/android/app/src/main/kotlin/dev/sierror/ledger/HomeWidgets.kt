package dev.sierror.ledger

import android.app.Activity
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.widget.FrameLayout
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicLong
import kotlin.math.roundToInt

enum class WidgetKind(val id: String, val receiver: Class<*>, val preview: Int, val size: SizeF) {
    TODAY("today", TodayWidget::class.java, R.layout.ledger_widget_today_preview, SizeF(218f,112f)),
    MONTH("month", MonthWidget::class.java, R.layout.ledger_widget_month_preview, SizeF(300f,142f)),
    BUDGET("budget", BudgetWidget::class.java, R.layout.ledger_widget_budget_preview, SizeF(142f,68f)),
    QUICK("quick", QuickWidget::class.java, R.layout.ledger_widget_quick, SizeF(62f,62f));

    companion object {
        fun find(value: Any?) = entries.first { it.id == value }
    }
}

class TodayWidget : LedgerWidget(WidgetKind.TODAY)
class MonthWidget : LedgerWidget(WidgetKind.MONTH)
class BudgetWidget : LedgerWidget(WidgetKind.BUDGET)
class QuickWidget : LedgerWidget(WidgetKind.QUICK)

abstract class LedgerWidget(private val kind: WidgetKind) : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        // Android 12+ picks from the supplied layouts itself during resize.
        // Rebuilding all sizes on each drag event can flood the binder queue.
        if (Build.VERSION.SDK_INT >= 31 &&
            intent.action == AppWidgetManager.ACTION_APPWIDGET_OPTIONS_CHANGED) return
        when (intent.action) {
            AppWidgetManager.ACTION_APPWIDGET_UPDATE,
            AppWidgetManager.ACTION_APPWIDGET_ENABLED,
            AppWidgetManager.ACTION_APPWIDGET_OPTIONS_CHANGED,
            AppWidgetManager.ACTION_APPWIDGET_RESTORED,
            Intent.ACTION_DATE_CHANGED, Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED, Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED -> {
                val pending = goAsync()
                HomeWidgets.repaint(context.applicationContext, kind) { pending?.finish() }
            }
            else -> super.onReceive(context, intent)
        }
    }
}

/** All disk and bitmap work is serialised away from Flutter's platform thread. */
object HomeWidgets {
    private val worker = Executors.newSingleThreadExecutor()
    private val generation = AtomicLong()
    private const val PREFS = "ledger_widget_state"
    private const val DATA = "digest"
    private const val HIDDEN = "{\"masked\":true}"
    private var lastDrawn: String? = null

    private fun component(context: Context, kind: WidgetKind) = ComponentName(context, kind.receiver)

    private fun supportsPin(manager: AppWidgetManager): Boolean =
        Build.VERSION.SDK_INT >= 26 && manager.isRequestPinAppWidgetSupported

    fun handle(activity: Activity, call: MethodCall, reply: MethodChannel.Result) {
        val context = activity.applicationContext
        if (call.method == "pinWidget") {
            val accepted = runCatching {
                val manager = AppWidgetManager.getInstance(context)
                val kind = WidgetKind.find(call.arguments)
                if (Build.VERSION.SDK_INT >= 26 && !activity.isFinishing && supportsPin(manager)) {
                    val extras = Bundle().apply {
                        // The launcher's confirmation dialog never displays the user's amounts.
                        putParcelable(AppWidgetManager.EXTRA_APPWIDGET_PREVIEW, RemoteViews(context.packageName, kind.preview))
                    }
                    manager.requestPinAppWidget(component(context, kind), extras, null)
                } else false
            }.getOrDefault(false)
            reply.success(accepted)
            return
        }
        val sequence = if (call.method == "syncWidgets") generation.incrementAndGet() else 0L
        worker.execute {
            try {
                when (call.method) {
                    "widgetState" -> {
                        val manager = AppWidgetManager.getInstance(context)
                        reply.success(WidgetKind.entries.associate {
                            it.id to manager.getAppWidgetIds(component(context, it)).size
                        } + mapOf(
                            "supported" to supportsPin(manager),
                            "appearance" to context.resources.configuration.run {
                                "$densityDpi/$fontScale/$uiMode"
                            }
                        ))
                    }
                    "widgetPreview" -> {
                        val kind = WidgetKind.find(call.argument<String>("kind"))
                        val digest = if (AppGate.enabled(context)) HIDDEN
                            else call.argument<String>("snapshot") ?: HIDDEN
                        val data = readTicket(context, kind, digest)
                        val image = renderPreview(context, kind, data)
                        val output = ByteArrayOutputStream()
                        try {
                            image.compress(Bitmap.CompressFormat.PNG, 100, output)
                        } finally {
                            image.recycle()
                        }
                        reply.success(output.toByteArray())
                    }
                    "syncWidgets" -> {
                        if (sequence == generation.get()) {
                            val digest = (call.arguments as? String)?.takeIf { it.length < 32768 } ?: HIDDEN
                            store(context, digest, sequence)
                        }
                        reply.success(null)
                    }
                    else -> reply.notImplemented()
                }
            } catch (_: Exception) {
                reply.error("widgets", "暂时无法更新桌面组件", null)
            }
        }
    }

    fun mask(context: Context) {
        val sequence = generation.incrementAndGet()
        worker.execute { if (sequence == generation.get()) store(context, HIDDEN, sequence) }
    }

    private fun store(context: Context, incoming: String, sequence: Long) {
        val digest = if (AppGate.enabled(context)) HIDDEN else incoming
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        // A full replacement removes previously shown aggregates when privacy is toggled.
        if (prefs.getString(DATA, null) != digest) {
            if (!prefs.edit().clear().putString(DATA, digest).commit()) {
                prefs.edit().clear().apply()
                lastDrawn = null
                for (kind in WidgetKind.entries) update(context, kind, HIDDEN, sequence)
                return
            }
        }
        val key = todayKey() + context.resources.configuration.uiMode + digest
        if (lastDrawn == key) return
        var complete = true
        for (kind in WidgetKind.entries) {
            if (!update(context, kind, digest, sequence)) complete = false
        }
        lastDrawn = if (complete && sequence == generation.get()) key else null
    }

    fun repaint(context: Context, kind: WidgetKind, finished: () -> Unit) {
        worker.execute {
            try {
                val value = if (AppGate.enabled(context)) HIDDEN else context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(DATA, HIDDEN)
                if (!update(context, kind, value ?: HIDDEN, generation.get())) lastDrawn = null
            } catch (_: Exception) {
                lastDrawn = null
            } finally {
                finished()
            }
        }
    }

    private fun update(context: Context, kind: WidgetKind, digest: String, sequence: Long): Boolean {
        val manager = AppWidgetManager.getInstance(context)
        val ids = manager.getAppWidgetIds(component(context, kind))
        if (ids.isEmpty()) return true
        val info = readTicket(context, kind, digest)
        // Only pre-12 launchers require each instance's individual bounds.
        val shared = Build.VERSION.SDK_INT >= 31 || kind == WidgetKind.QUICK
        val actions = Actions(context, kind)
        fun publish(targets: IntArray): Boolean {
            if (sequence != generation.get()) return false
            try {
                val options = if (shared) Bundle.EMPTY else manager.getAppWidgetOptions(targets.first())
                val view = responsive(context, options, kind, info, actions)
                if (sequence != generation.get()) return false
                manager.updateAppWidget(targets, view)
                return true
            } catch (_: Exception) {
                // A rejected update must not leave any old amounts in place.
                for (id in targets) runCatching {
                    val safe = RemoteViews(context.packageName, kind.preview)
                    safe.setOnClickPendingIntent(R.id.ledger_widget_summary, actions.open)
                    manager.updateAppWidget(id, safe)
                }
                return false
            }
        }
        if (shared) return publish(ids)
        var ok = true
        for (id in ids) if (!publish(intArrayOf(id))) ok = false
        return ok
    }

    // Only the in-app gallery needs pixels. Launchers lay out real TextViews
    // at their own density, even when the user resizes a pinned widget.
    private fun renderPreview(ctx: Context, kind: WidgetKind, data: TicketData): Bitmap {
        val view = face(ctx, kind, data, kind.size).apply(ctx, FrameLayout(ctx))
        val density = ctx.resources.displayMetrics.density
        val w = (kind.size.width * density).roundToInt()
        val h = (kind.size.height * density).roundToInt()
        view.measure(View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY))
        view.layout(0, 0, w, h)
        return Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).also { view.draw(Canvas(it)) }
    }

    private fun destination(kind: WidgetKind) = when (kind) {
        WidgetKind.TODAY -> "HOME"
        WidgetKind.MONTH -> "REPORT"
        WidgetKind.BUDGET -> "BUDGET"
        WidgetKind.QUICK -> "ADD"
    }

    // Resolve at most two PendingIntents per update, not one pair per size.
    // Gallery previews are pixels only and never register launcher actions.
    private class Actions(context: Context, kind: WidgetKind) {
        val open by lazy { action(context, destination(kind)) }
        val add by lazy { action(context, "ADD") }
    }

    private fun face(
        ctx: Context, kind: WidgetKind, data: TicketData, size: SizeF, actions: Actions? = null
    ): RemoteViews {
        val words = { zh: String, en: String -> if (data.english) en else zh }
        val add = words("记一笔", "Add entry")
        if (kind == WidgetKind.QUICK) return RemoteViews(ctx.packageName, kind.preview).apply {
            setContentDescription(R.id.ledger_widget_summary, add)
            if (actions != null) setOnClickPendingIntent(R.id.ledger_widget_summary, actions.open)
        }
        val layout = WidgetLayout(size.width.toInt(), size.height.toInt())
        val budget = kind == WidgetKind.BUDGET
        val content = data.describe(layout, budget)
        val ink = if (data.dark) 0xfffaf9f6.toInt() else 0xff222329.toInt()
        val soft = if (data.dark) 0xffc3c6cf.toInt() else 0xff5e636d.toInt()
        val accent = when {
            content.over -> if (data.dark) 0xffffac70.toInt() else 0xffb64a08.toInt()
            data.dark -> 0xff92baff.toInt()
            else -> 0xff275eb4.toInt()
        }
        val density = ctx.resources.displayMetrics.density
        fun dp(value: Int) = (value * density).roundToInt()
        val x = dp(layout.horizontalInset)
        val y = dp(layout.verticalInset)
        val paper = when {
            layout.stub && data.dark -> R.drawable.ledger_widget_first_night
            layout.stub -> R.drawable.ledger_widget_first
            data.dark -> R.drawable.ledger_widget_night
            else -> R.drawable.ledger_widget_paper
        }
        return RemoteViews(ctx.packageName, R.layout.ledger_widget_face).apply {
            fun line(id: Int, value: String, color: Int) {
                setTextViewText(id, value)
                setTextColor(id, color)
                setViewVisibility(id, if (value.isNotEmpty()) View.VISIBLE else View.GONE)
            }
            setInt(R.id.ledger_widget_body, "setBackgroundResource", paper)
            setViewPadding(R.id.ledger_widget_body, x, y, if (layout.stub) dp(5) else x, y)
            line(R.id.ledger_widget_title, content.title, soft)
            line(R.id.ledger_widget_amount, content.amount, if (content.accent) accent else ink)
            line(R.id.ledger_widget_detail, content.detail, soft)
            line(R.id.ledger_widget_extra, content.extra, soft)
            if (Build.VERSION.SDK_INT < 26) {
                // Android 7 has no TextView auto-size. Bound all labels to the actual cell.
                val unit = android.util.TypedValue.COMPLEX_UNIT_DIP
                val max = if (!layout.details || layout.narrow) 17f else 27f
                val amountSize = (layout.textWidth * 1.45f / content.amount.length.coerceAtLeast(1)).coerceIn(9f, max)
                setTextViewTextSize(R.id.ledger_widget_amount, unit, amountSize)
                val labelSize = if (layout.narrow || layout.height < 60) 10f else 12f
                setTextViewTextSize(R.id.ledger_widget_title, unit, labelSize)
                setTextViewTextSize(R.id.ledger_widget_detail, unit, labelSize)
                setTextViewTextSize(R.id.ledger_widget_extra, unit, labelSize)
            }
            setViewVisibility(R.id.ledger_widget_progress, if (content.progress != null) View.VISIBLE else View.GONE)
            setProgressBar(R.id.ledger_widget_progress, 100, content.progress ?: 0, false)
            setContentDescription(R.id.ledger_widget_body, content.description)
            if (actions != null) setOnClickPendingIntent(R.id.ledger_widget_body, actions.open)
            setViewVisibility(R.id.ledger_widget_add, if (layout.stub) View.VISIBLE else View.GONE)
            if (layout.stub) {
                val notch = if (data.dark) R.drawable.ledger_widget_notch_night else R.drawable.ledger_widget_notch
                setImageViewResource(R.id.ledger_widget_top, notch)
                setImageViewResource(R.id.ledger_widget_bottom, notch)
                setInt(R.id.ledger_widget_seam, "setBackgroundColor",
                    if (data.dark) 0xff212328.toInt() else 0xfffffefa.toInt())
                setInt(R.id.ledger_widget_stamp, "setBackgroundResource",
                    if (data.dark) R.drawable.ledger_widget_stub_night else R.drawable.ledger_widget_stub)
                setContentDescription(R.id.ledger_widget_add, add)
                if (actions != null) setOnClickPendingIntent(R.id.ledger_widget_add, actions.add)
            }
        }
    }

    private fun responsive(
        context: Context, options: Bundle, kind: WidgetKind, info: TicketData, actions: Actions
    ): RemoteViews {
        if (kind == WidgetKind.QUICK) return face(context, kind, info, kind.size, actions)
        if (Build.VERSION.SDK_INT >= 31) {
            val layouts = WidgetLayout.sizes.map { SizeF(it.width.toFloat(), it.height.toFloat()) }
            return RemoteViews(layouts.associateWith { face(context, kind, info, it, actions) })
        }
        fun dimension(key: String, fallback: Float) =
            options.getInt(key).takeIf { it in 36..1200 }?.toFloat() ?: fallback
        val w = dimension(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, kind.size.width)
        val h = dimension(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, kind.size.height)
        val portrait = SizeF(w, dimension(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, h))
        val landscape = SizeF(dimension(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, w), h)
        return if (portrait == landscape) face(context, kind, info, portrait, actions)
            else RemoteViews(face(context, kind, info, landscape, actions), face(context, kind, info, portrait, actions))
    }

    private fun action(context: Context, verb: String): PendingIntent {
        val intent = Intent(context, MainActivity::class.java)
            .setAction("dev.sierror.ledger.$verb")
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val code = when (verb) { "ADD" -> 9701; "REPORT" -> 9702; "BUDGET" -> 9703; else -> 9700 }
        return PendingIntent.getActivity(context, code, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }
}

private fun todayKey(): String = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())

private fun readTicket(context: Context, kind: WidgetKind, source: String): TicketData {
    val month = kind == WidgetKind.MONTH
    val budget = kind == WidgetKind.BUDGET
    val data = runCatching { JSONObject(source) }.getOrElse { JSONObject() }
    val demo = data.optBoolean("demo")
    val current = todayKey()
    val date = if (demo) data.optString("date").takeIf { it.length == 10 } ?: current else current
    val dark = when (data.optString("theme")) {
        "dark" -> true
        "light" -> false
        else -> (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
            Configuration.UI_MODE_NIGHT_YES
    }
    val masked = data.optBoolean("masked", true)
    val row = when {
        budget -> data.optJSONObject("budgets")?.optJSONObject(data.optJSONObject("budgetDates")?.optString(date).orEmpty())
        month -> data.optJSONObject("months")?.optJSONObject(date.substring(0, 7))
        else -> data.optJSONObject("days")?.optJSONObject(date)
    }
    val stale = !masked && (date < data.optString("from") || date > data.optString("through") || ((month || budget) && row == null))
    val unavailable = data.optBoolean("unavailable") || (budget && row?.optBoolean("unavailable") == true)
    val visible = !stale && !masked && !unavailable
    fun money(key: String) = when {
        masked -> "••••"
        stale || unavailable -> "—"
        else -> row?.optString(key)?.takeIf { it.isNotEmpty() } ?: data.optString("zero", "—")
    }
    return TicketData(
        month, dark, demo, date, masked, stale, unavailable,
        money("paid"), money("income"), money("balance"), money("remaining"),
        if (visible && budget) row?.optString("limit").orEmpty() else "",
        if (visible && (month || budget) && row?.has("percent") == true) row.optLong("percent") else null,
        visible && row?.optBoolean("over") == true, data.optBoolean("weekly"), data.optBoolean("english")
    )
}
