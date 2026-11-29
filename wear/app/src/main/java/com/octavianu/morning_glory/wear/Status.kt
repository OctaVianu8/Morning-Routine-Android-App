package com.octavianu.morning_glory.wear

import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import com.google.android.gms.tasks.Tasks
import com.google.android.gms.wearable.PutDataMapRequest
import com.google.android.gms.wearable.Wearable

object Status {
    fun battery(c: Context): Int {
        val i = c.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED)) ?: return -1
        val level = i.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
        val scale = i.getIntExtra(BatteryManager.EXTRA_SCALE, 100)
        return if (level < 0 || scale <= 0) -1 else level * 100 / scale
    }

    /** Installed watch app version (versionCode, versionName), read from the package. */
    fun version(c: Context): Pair<Int, String> = try {
        val pi = c.packageManager.getPackageInfo(c.packageName, 0)
        @Suppress("DEPRECATION")
        Pair(pi.longVersionCode.toInt(), pi.versionName ?: "")
    } catch (_: Throwable) {
        Pair(0, "")
    }

    fun pongPayload(c: Context): ByteArray {
        val (code, name) = version(c)
        return """{"versionCode":$code,"versionName":"$name"}""".toByteArray(Charsets.UTF_8)
    }

    /**
     * Version-only republish: [publish] assembles every field from the persisted [Store] (state, trace,
     * diagnostics), so this keeps the real session values and only refreshes updatedAt and battery.
     */
    fun publishVersion(c: Context) = publish(c)

    /** Publishes the current state from [Store] as the status DataItem (fire and forget). */
    fun publish(c: Context) {
        try {
            val app = c.applicationContext
            val req = PutDataMapRequest.create(Protocol.PATH_STATUS)
            req.dataMap.apply {
                putString("state", Store.state(app))
                putInt("alarmId", Store.loadPlan(app)?.alarmId ?: 0)
                putLong("updatedAt", System.currentTimeMillis())
                putInt("battery", battery(app))
                putBoolean("hrAvailable", Store.hrAvailable(app))
                putInt("epochs", Store.epochs(app))
                putLong("wokeAt", Store.wokeAt(app))
                putString("reason", Store.reason(app))
                val plan = Store.loadPlan(app)
                putBoolean("dryRun", plan?.dryRun ?: false)
                putLong("alarmTimeMillis", plan?.alarmTimeMillis ?: 0L)
                putInt("windowMinutes", plan?.windowMinutes ?: 0)
                putString("trace", Store.trace(app))
                putLong("decisionAt", Store.decisionAt(app))
                putInt("sendAttempts", Store.sendAttempts(app))
                putLong("sendOkAt", Store.sendOkAt(app))
                putString("lastSendError", Store.lastSendError(app))
                putInt("nodesSeen", Store.nodesSeen(app))
                putBoolean("sessionDryRun", Store.sessionDry(app))
                val (vCode, vName) = version(app)
                putInt("watchVersionCode", vCode)
                putString("watchVersionName", vName)
            }
            Wearable.getDataClient(app).putDataItem(req.asPutDataRequest().setUrgent())
        } catch (_: Throwable) {
        }
    }

    fun vibrate(c: Context, pattern: LongArray = longArrayOf(0, 200, 150, 200)) {
        try {
            val v = c.getSystemService(Vibrator::class.java) ?: return
            v.vibrate(VibrationEffect.createWaveform(pattern, -1))
        } catch (_: Throwable) {
        }
    }

    /** Result of one batch of send attempts. */
    class SendResult(val ok: Boolean, val attempts: Int, val maxNodes: Int, val error: String)

    /**
     * One batch of up to [SendRetryPolicy.ATTEMPTS_PER_BATCH] attempts, ~4 s apart. Connected nodes are
     * re-queried on every attempt; an empty list is a failure. Succeeds when at least one node accepted
     * the message. Blocking: call off the main thread. The payload is identical for every call.
     */
    fun sendWakeBatch(c: Context, alarmId: Int, reason: String, at: Long): SendResult {
        val payload = """{"alarmId":$alarmId,"reason":"$reason","at":$at}""".toByteArray(Charsets.UTF_8)
        val app = c.applicationContext
        var attempts = 0
        var maxNodes = 0
        var error = ""
        for (attempt in 0 until SendRetryPolicy.ATTEMPTS_PER_BATCH) {
            attempts++
            try {
                val nodes = Tasks.await(Wearable.getNodeClient(app).connectedNodes)
                maxNodes = maxOf(maxNodes, nodes.size)
                if (nodes.isEmpty()) {
                    error = "no_connected_nodes"
                } else {
                    val client = Wearable.getMessageClient(app)
                    var sent = 0
                    nodes.forEach {
                        try {
                            Tasks.await(client.sendMessage(it.id, Protocol.PATH_WAKE, payload))
                            sent++
                        } catch (e: InterruptedException) {
                            throw e
                        } catch (e: Throwable) {
                            error = e.javaClass.simpleName + ": " + (e.message ?: "")
                        }
                    }
                    if (sent > 0) return SendResult(true, attempts, maxNodes, "")
                }
            } catch (e: InterruptedException) {
                return SendResult(false, attempts, maxNodes, "interrupted")
            } catch (e: Throwable) {
                error = e.javaClass.simpleName + ": " + (e.message ?: "")
            }
            if (attempt < SendRetryPolicy.ATTEMPTS_PER_BATCH - 1) {
                try { Thread.sleep(SendRetryPolicy.ATTEMPT_GAP_MS) } catch (_: InterruptedException) {
                    return SendResult(false, attempts, maxNodes, "interrupted")
                }
            }
        }
        return SendResult(false, attempts, maxNodes, error.take(200))
    }

    fun mainHandler() = Handler(Looper.getMainLooper())
}
