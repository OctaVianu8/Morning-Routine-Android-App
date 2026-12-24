package com.octavianu.morning_glory

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.text.format.DateFormat
import android.util.Log
import android.view.View
import android.widget.RemoteViews
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import org.json.JSONObject

/** One moment of the plan that Dart wrote (`widgetPlan` in home_widget.dart). */
data class WidgetState(
    val ring: Long?,
    val streak: Int,
    val total: Int,
    val left: Int,
    val pause: Boolean,
    /** When something changes by itself; null after the last day. */
    val until: Long?,
) {
    companion object {
        fun at(plan: JSONObject, now: Long): WidgetState {
            val rings = plan.getJSONArray("rings")
            val ring = (0 until rings.length()).map(rings::getLong).firstOrNull { it > now }
            val days = plan.getJSONArray("days").let { a -> (0 until a.length()).map(a::getJSONObject) }
            val day = days.lastOrNull { it.getLong("from") <= now } ?: days.first()
            val nextDay = days.map { it.getLong("from") }.firstOrNull { it > now }
            return WidgetState(
                ring, day.getInt("streak"), day.getInt("total"), day.getInt("left"),
                day.getBoolean("pause"), listOfNotNull(ring, nextDay).minOrNull()
            )
        }

        /** "today", "tomorrow", "Mon", or "4 Jan" once that is ambiguous. */
        fun dayText(at: Long, now: Long): String {
            val day = Calendar.getInstance().apply { timeInMillis = now }
            fun same() = Calendar.getInstance().apply { timeInMillis = at }.let {
                it[Calendar.YEAR] == day[Calendar.YEAR] && it[Calendar.DAY_OF_YEAR] == day[Calendar.DAY_OF_YEAR]
            }
            for (i in 0..6) {
                if (same()) return when (i) {
                    0 -> "today"
                    1 -> "tomorrow"
                    else -> SimpleDateFormat("EEE", Locale.ENGLISH).format(Date(at))
                }
                day.add(Calendar.DAY_OF_YEAR, 1)
            }
            return SimpleDateFormat("d MMM", Locale.ENGLISH).format(Date(at))
        }
    }
}

/** The home screen widget: next alarm, streak, habits left. */
open class TodayWidget : AppWidgetProvider() {
    // Also after a restart and an app update.
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = draw(context)

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            TICK, Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED -> draw(context)
        }
    }

    // The last one of a kind was removed.
    override fun onDisabled(context: Context) {
        context.getSystemService(AlarmManager::class.java).cancel(tick(context))
        draw(context)
    }

    companion object {
        private const val TICK = "com.octavianu.morning_glory.WIDGET_TICK"
        private const val GREEN = 0xFF4CC38A.toInt()
        private const val WHITE = 0xFFF2EDE6.toInt()

        private fun prefs(c: Context) = c.getSharedPreferences("widget", Context.MODE_PRIVATE)

        fun save(context: Context, plan: String) {
            JSONObject(plan) // throws when it can't be read back
            prefs(context).edit().putString("plan", plan).apply()
            draw(context)
        }

        /** Asks the launcher to offer the widget; false when it can't. */
        fun offer(context: Context, clear: Boolean): Boolean =
            android.os.Build.VERSION.SDK_INT >= 26 && AppWidgetManager.getInstance(context).run {
                isRequestPinAppWidgetSupported &&
                    requestPinAppWidget(name(context, clear), null, null)
            }

        private fun name(c: Context, clear: Boolean) =
            ComponentName(c, if (clear) TodayWidgetClear::class.java else TodayWidget::class.java)

        private fun tick(c: Context) = PendingIntent.getBroadcast(
            c, 0, Intent(c, TodayWidget::class.java).setAction(TICK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        private fun draw(context: Context) {
            val manager = AppWidgetManager.getInstance(context) ?: return
            val kinds = listOf(false, true).filter { manager.getAppWidgetIds(name(context, it)).isNotEmpty() }
            if (kinds.isEmpty()) return
            val now = System.currentTimeMillis()
            val state = try {
                prefs(context).getString("plan", null)?.let { WidgetState.at(JSONObject(it), now) }
            } catch (e: Exception) {
                Log.w("TodayWidget", "unreadable plan", e)
                null
            }
            for (clear in kinds) manager.updateAppWidget(name(context, clear), views(context, state, now, clear))
            state?.until?.let { wakeAt(context, it) }
        }

        private fun views(context: Context, state: WidgetState?, now: Long, clear: Boolean): RemoteViews {
            val views = RemoteViews(
                context.packageName, if (clear) R.layout.today_widget_clear else R.layout.today_widget
            )
            // Grey is hard to read on a wallpaper.
            if (clear) for (id in listOf(R.id.alarm_day, R.id.streak_text, R.id.left_text, R.id.empty)) {
                views.setTextColor(id, WHITE)
            }
            context.packageManager.getLaunchIntentForPackage(context.packageName)?.let {
                views.setOnClickPendingIntent(
                    R.id.widget, PendingIntent.getActivity(context, 0, it, PendingIntent.FLAG_IMMUTABLE)
                )
            }
            views.setViewVisibility(R.id.empty, if (state == null) View.VISIBLE else View.GONE)
            views.setViewVisibility(R.id.content, if (state == null) View.GONE else View.VISIBLE)
            if (state != null) fill(context, views, state, now)
            return views
        }

        private fun fill(context: Context, v: RemoteViews, s: WidgetState, now: Long) {
            v.setTextViewText(R.id.alarm, s.ring?.let { DateFormat.getTimeFormat(context).format(Date(it)) } ?: "–")
            v.setTextViewText(R.id.alarm_day, s.ring?.let { WidgetState.dayText(it, now) } ?: "no alarm")
            v.setTextViewText(R.id.streak, "${s.streak}")
            v.setViewVisibility(R.id.habits, if (s.total == 0) View.GONE else View.VISIBLE)
            val done = s.left == 0
            v.setTextViewText(R.id.left, if (done) "✓" else if (s.pause) "–" else "${s.left}")
            v.setTextColor(R.id.left, if (done) GREEN else WHITE)
            v.setTextViewText(R.id.left_text, if (done) "all done" else if (s.pause) "on a break" else "left today")
        }

        // Without waking the phone: it is drawn when the screen comes on.
        private fun wakeAt(context: Context, at: Long) {
            val alarms = context.getSystemService(AlarmManager::class.java)
            try {
                alarms.setExact(AlarmManager.RTC, at, tick(context))
            } catch (e: SecurityException) {
                alarms.set(AlarmManager.RTC, at, tick(context))
            }
        }
    }
}

/** The same without the dark card, for on top of a wallpaper. */
class TodayWidgetClear : TodayWidget()
