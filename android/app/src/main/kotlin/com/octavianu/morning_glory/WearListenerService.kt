package com.octavianu.morning_glory

import android.content.Context
import android.util.Log
import com.gdelataillade.alarm.services.AlarmScheduler
import com.gdelataillade.alarm.services.AlarmStorage
import com.google.android.gms.wearable.DataEvent
import com.google.android.gms.wearable.DataEventBuffer
import com.google.android.gms.wearable.DataMapItem
import com.google.android.gms.wearable.MessageEvent
import com.google.android.gms.wearable.WearableListenerService
import org.json.JSONObject
import java.util.Date

/**
 * Receives the watch's messages while the app may not be running.
 *
 * `/morningglory/wake` pulls the alarm forward by re-arming the alarm plugin's
 * own stored alarm to fire in a few seconds through AlarmManager, so the
 * plugin's receiver / foreground service start the legitimate way.
 */
class WearListenerService : WearableListenerService() {

    override fun onMessageReceived(event: MessageEvent) {
        when (event.path) {
            WearBridge.PATH_PONG -> WearBridge.pendingPong?.complete(event.data ?: ByteArray(0))
            WearBridge.PATH_WAKE -> try {
                handleWake(applicationContext, String(event.data, Charsets.UTF_8))
            } catch (t: Throwable) {
                Log.w(TAG, "wake handling failed", t)
            }
        }
    }

    override fun onDataChanged(events: DataEventBuffer) {
        try {
            for (event in events) {
                if (event.type != DataEvent.TYPE_CHANGED) continue
                if (event.dataItem.uri.path != WearBridge.PATH_STATUS) continue
                val map = DataMapItem.fromDataItem(event.dataItem).dataMap
                val state = map.getString("state", "")
                if (state == "woke" || state == "finished") {
                    WearBridge.recordNight(applicationContext, map)
                }
            }
        } catch (t: Throwable) {
            Log.w(TAG, "data change handling failed", t)
        }
    }

    companion object {
        private const val TAG = "WearListener"
        // Must stay well clear of the plugin's 5 s durable threshold: reading
        // DataStore in a cold process can eat several seconds.
        private const val REARM_DELAY_MS = 10_000L
        private const val DART_ALARM_PREFS = "FlutterSharedPreferences"
        private const val DART_ALARM_KEY_PREFIX = "flutter.__alarm_id__"

        @Synchronized
        fun handleWake(context: Context, payload: String) {
            val prefs = context.getSharedPreferences(WearBridge.PREFS, Context.MODE_PRIVATE)
            prefs.edit()
                .putLong(WearBridge.K_MSG_AT, System.currentTimeMillis())
                .putString(WearBridge.K_MSG_PAYLOAD, payload)
                .putString(WearBridge.K_MSG_RESULT, "")
                .commit()
            val result = try {
                processWake(context, prefs, payload)
            } catch (t: Throwable) {
                Log.w(TAG, "wake handling failed", t)
                "error:${t.javaClass.simpleName}: ${t.message}"
            }
            prefs.edit().putString(WearBridge.K_MSG_RESULT, result).commit()
            Log.i(TAG, "wake result: $result")
        }

        private fun processWake(
            context: Context,
            prefs: android.content.SharedPreferences,
            payload: String,
        ): String {
            val json = JSONObject(payload)
            val alarmId = json.getInt("alarmId")
            val reason = json.optString("reason", "movement")
            val planId = prefs.getInt(WearBridge.K_PLAN_ID, 0)
            val planTime = prefs.getLong(WearBridge.K_PLAN_TIME, 0L)
            val window = prefs.getInt(WearBridge.K_PLAN_WINDOW, 0)
            val now = System.currentTimeMillis()

            if (prefs.getBoolean(WearBridge.K_PLAN_DRY, false)) return "dry_run"
            if (planId != alarmId || window <= 0) return "no_plan"
            val earliest = planTime - window * 60_000L - 60_000L
            val latest = planTime - 30_000L
            if (now < earliest || now > latest) return "outside_window"
            // Idempotent: one early wake per plan.
            val prevAt = prefs.getLong(WearBridge.K_WAKE_AT, 0L)
            if (prefs.getInt(WearBridge.K_WAKE_ALARM, 0) == alarmId &&
                prevAt > planTime - window * 60_000L - 120_000L &&
                prevAt <= planTime
            ) {
                return "already_handled"
            }

            val alarm = AlarmStorage(context).getSavedAlarms().firstOrNull { it.id == alarmId }
            if (alarm == null || alarm.dateTime.time <= now) return "alarm_missing"
            // Only ever pull forward: skip if the alarm already fires within the re-arm delay.
            if (alarm.dateTime.time <= now + REARM_DELAY_MS + 1000) return "imminent"

            // Take the clock again right before scheduling (storage reads are slow).
            val ringAt = System.currentTimeMillis() + REARM_DELAY_MS
            val armed = AlarmScheduler.schedule(
                context,
                alarm.copy(dateTime = Date(ringAt)),
                requireDurable = true,
            )
            if (!armed) {
                Log.w(TAG, "re-arm refused; alarm keeps its original time")
                return "refused"
            }
            prefs.edit()
                .putLong(WearBridge.K_WAKE_AT, now)
                .putLong(WearBridge.K_WAKE_RING_AT, ringAt)
                .putString(WearBridge.K_WAKE_REASON, reason)
                .putInt(WearBridge.K_WAKE_ALARM, alarmId)
                .putLong(WearBridge.K_WAKE_PLANNED, planTime)
                .commit()
            updateDartCopy(context, alarmId, ringAt)
            Log.i(TAG, "alarm $alarmId pulled forward by watch ($reason)")
            return "armed"
        }

        /**
         * The alarm package keeps its own copy of each alarm in the legacy
         * shared_preferences file (`flutter.__alarm_id__<id>` = JSON). Align its
         * dateTime with the early ring so Alarm.init() in a freshly launched app
         * does not see a future time and re-arm (stop) the ringing alarm.
         */
        private fun updateDartCopy(context: Context, alarmId: Int, ringAt: Long) {
            try {
                val dart = context.getSharedPreferences(DART_ALARM_PREFS, Context.MODE_PRIVATE)
                val key = "$DART_ALARM_KEY_PREFIX$alarmId"
                val raw = dart.getString(key, null) ?: return
                val obj = JSONObject(raw)
                // Dart DateTime.parse reads a zone-less ISO string as local time.
                val fmt = java.text.SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS", java.util.Locale.US)
                obj.put("dateTime", fmt.format(Date(ringAt)))
                dart.edit().putString(key, obj.toString()).commit()
            } catch (t: Throwable) {
                Log.w(TAG, "could not update the Dart alarm copy", t)
            }
        }
    }
}
