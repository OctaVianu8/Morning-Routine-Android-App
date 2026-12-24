package com.octavianu.morning_glory

import android.Manifest
import android.app.Activity
import android.app.ActivityManager
import android.app.KeyguardManager
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import javax.crypto.AEADBadTagException
import kotlin.concurrent.thread
import org.json.JSONObject

// Channel "morning_glory/habits": app blocker, limits and usage, screen pinning, step counter.
object HabitsChannel {
    private const val ICON_PX = 128
    private const val OLD_ID = "com.octavianu.morning_glory"

    fun register(activity: Activity, messenger: BinaryMessenger) {
        MethodChannel(messenger, "morning_glory/habits").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "blockerEnabled" -> result.success(blockerEnabled(activity))
                    "openBlockerSettings" -> result.success(startSafely(activity, Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)))
                    "launchableApps" -> result.success(launchableApps(activity))
                    "startFocus" -> {
                        val packages = call.argument<List<String>>("packages") ?: emptyList()
                        val endsAt = (call.argument<Number>("endsAt")!!).toLong()
                        prefs(activity).edit().putLong("endsAt", endsAt)
                            .putStringSet("packages", packages.toSet()).apply()
                        result.success(null)
                    }
                    "stopFocus" -> {
                        prefs(activity).edit().clear().apply()
                        result.success(null)
                    }
                    "pin" -> result.success(try { activity.startLockTask(); true } catch (e: Exception) { false })
                    "unpin" -> result.success(try { activity.stopLockTask(); true } catch (e: Exception) { false })
                    "isPinned" -> {
                        val am = activity.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                        result.success(am.lockTaskModeState != ActivityManager.LOCK_TASK_MODE_NONE)
                    }
                    "stepCount" -> stepCount(activity, result)
                    "setLimits" -> {
                        store(activity).setLimits(call.argument<String>("json")!!)
                        result.success(null)
                    }
                    "limitStatus" -> result.success(store(activity).statusJson())
                    "usage" -> {
                        val days = call.argument<Number>("days")!!.toInt()
                        require(days in 1..UsageClock.KEEP_DAYS) { "bad days" }
                        result.success(store(activity).usageJson(days))
                    }
                    "earn" -> result.success(store(activity).earn(call.argument<String>("id")!!))
                    "answerWhy" -> result.success(
                        store(activity).answerWhy(call.argument<String>("id")!!, call.argument<String>("reason")!!)
                    )
                    "extendVisit" -> result.success(store(activity).extendVisit(call.argument<String>("id")!!))
                    "endVisit" -> result.success(store(activity).endVisit(call.argument<String>("id")!!))
                    "weekly" -> {
                        val weeksAgo = call.argument<Number>("weeksAgo")!!.toInt()
                        require(weeksAgo in 0 until UsageClock.WEEKS) { "bad week" }
                        result.success(store(activity).weeklyJson(weeksAgo))
                    }
                    "startDonts" -> {
                        store(activity).startDonts(call.argument<String>("json")!!)
                        result.success(null)
                    }
                    "endDont" -> {
                        store(activity).endDont(call.argument<String>("id")!!)
                        result.success(null)
                    }
                    "notes" -> result.success(store(activity).notes())
                    "saveNotes" -> {
                        store(activity).saveNotes(call.argument<String>("json")!!)
                        result.success(null)
                    }
                    "takeBlocked" -> result.success(store(activity).takeBlocked())
                    "historyEnabled" -> result.success(store(activity).historyEnabled)
                    "setHistoryEnabled" -> {
                        store(activity).historyEnabled = call.argument<Boolean>("enabled")!!
                        result.success(null)
                    }
                    "scrollCheck" -> result.success(store(activity).scrollCheck)
                    "setScrollCheck" -> {
                        store(activity).scrollCheck = call.argument<Boolean>("enabled")!!
                        result.success(null)
                    }
                    "deleteUsage" -> {
                        store(activity).deleteUsage()
                        result.success(null)
                    }
                    "shield" -> result.success(shield(activity).stateJson(
                        (BrowserAddress.browsers(activity) - BrowserAddress.verified - activity.packageName).toList()
                    ))
                    "saveShield" -> {
                        shield(activity).save(call.argument<String>("json")!!)
                        store(activity).recheck()
                        result.success(null)
                    }
                    // What only Android has, for the file with everything in it.
                    "phoneData" -> result.success(
                        store(activity).savedJson().put("nights", WearBridge.savedNights(activity)).toString()
                    )
                    "addPhoneData" -> {
                        val o = JSONObject(call.argument<String>("json")!!)
                        val nights = o.getJSONArray("nights")
                        val attempts = o.getJSONArray("attempts").let { a -> (0 until a.length()).map(a::getLong) }
                        store(activity).addSaved(o)
                        WearBridge.addNights(activity, nights)
                        shield(activity).addAttempts(attempts)
                        result.success(null)
                    }
                    "seal" -> {
                        val text = call.argument<String>("text")!!
                        val password = call.argument<String>("password")!!
                        inBackground(result) { SealedFile.seal(text, password) }
                    }
                    "unseal" -> {
                        val file = call.argument<ByteArray>("file")!!
                        val password = call.argument<String>("password")!!
                        inBackground(result) { SealedFile.open(file, password) }
                    }
                    "refreshShieldList" -> {
                        shield(activity).refreshList(now = true)
                        result.success(null)
                    }
                    "endShieldPause" -> {
                        shield(activity).endPause()
                        store(activity).clearBlocked()
                        result.success(null)
                    }
                    "passGuard" -> {
                        shield(activity).passGuard()
                        result.success(null)
                    }
                    "waitForGuard" -> result.success(shield(activity).waitForGuard())
                    "autoTime" -> result.success(shield(activity).autoTime)
                    "appIcon" -> result.success(appIcon(activity, call.argument<String>("package")!!))
                    "ringInfo" -> {
                        val id = call.argument<Number>("id")!!.toInt()
                        val shown = activity.getSystemService(NotificationManager::class.java).activeNotifications
                        result.success(mapOf(
                            // The alarm's notification goes up the moment it starts to ring.
                            "rangAt" to shown.firstOrNull { it.id == id }?.postTime,
                            "locked" to activity.getSystemService(KeyguardManager::class.java).isKeyguardLocked
                        ))
                    }
                    "canFullScreen" -> result.success(
                        Build.VERSION.SDK_INT < 34 ||
                            activity.getSystemService(NotificationManager::class.java).canUseFullScreenIntent()
                    )
                    "openFullScreenSettings" -> result.success(startSafely(activity, Intent(
                        "android.settings.MANAGE_APP_USE_FULL_SCREEN_INTENT", Uri.parse("package:${activity.packageName}")
                    )))
                    "openBatterySettings" -> result.success(startSafely(activity, Intent(Intent.ACTION_POWER_USAGE_SUMMARY)))
                    "share" -> result.success(startSafely(activity, Intent.createChooser(
                        Intent(Intent.ACTION_SEND).setType("text/plain")
                            .putExtra(Intent.EXTRA_TEXT, call.argument<String>("text")!!), null
                    )))
                    "setWidget" -> {
                        TodayWidget.save(activity, call.argument<String>("plan")!!)
                        result.success(null)
                    }
                    "offerWidget" -> result.success(TodayWidget.offer(activity, call.argument<Boolean>("clear")!!))
                    // Opens the email app with a draft; nothing is sent from here.
                    "openWeb" -> result.success(startSafely(activity, Intent(
                        Intent.ACTION_VIEW, Uri.parse(call.argument<String>("url")!!)
                    )))
                    "reportProblem" -> {
                        val version = activity.packageManager.getPackageInfo(activity.packageName, 0).versionName
                        val body = "What happened?\n\n\nWhat did you expect?\n\n\n" +
                            "PushBack $version\n${Build.MANUFACTURER} ${Build.MODEL}, Android ${Build.VERSION.RELEASE}"
                        result.success(startSafely(activity, Intent(Intent.ACTION_SENDTO, Uri.parse(
                            "mailto:${call.argument<String>("to")!!}" +
                                "?subject=${Uri.encode("Problem with PushBack")}&body=${Uri.encode(body)}"
                        ))))
                    }
                    // MorningGlory, this app under its old ID. Left installed, it rings too.
                    "oldApp" -> result.success(activity.packageManager.getLaunchIntentForPackage(OLD_ID) != null)
                    "openOldAppInfo" -> result.success(startSafely(activity, Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$OLD_ID")
                    )))
                    "openApp" -> {
                        val launch = activity.packageManager
                            .getLaunchIntentForPackage(call.argument<String>("package")!!)
                        result.success(launch != null && startSafely(activity, launch))
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                android.util.Log.w("HabitsChannel", "${call.method} failed", e)
                result.error("habits_error", e.message, null)
            }
        }
    }

    // Turning a password into a key is slow on purpose.
    private fun inBackground(result: MethodChannel.Result, work: () -> Any) {
        thread {
            val answer = runCatching(work)
            Handler(Looper.getMainLooper()).post {
                answer.fold(result::success) {
                    result.error(
                        when (it) {
                            is SealedFile.NotOurs -> "not_ours"
                            is AEADBadTagException -> "wrong_password"
                            else -> "habits_error"
                        }, it.javaClass.simpleName, null
                    )
                }
            }
        }
    }

    private fun store(c: Context) = LimitStore.get(c)
    private fun shield(c: Context) = ShieldStore.get(c)

    // PNG, or null if the app is not installed.
    private fun appIcon(c: Context, pkg: String): ByteArray? {
        val icon = try {
            c.packageManager.getApplicationIcon(pkg)
        } catch (e: PackageManager.NameNotFoundException) {
            return null
        }
        val bitmap = Bitmap.createBitmap(ICON_PX, ICON_PX, Bitmap.Config.ARGB_8888)
        icon.setBounds(0, 0, ICON_PX, ICON_PX)
        icon.draw(Canvas(bitmap))
        return ByteArrayOutputStream().also { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }.toByteArray()
    }

    private fun prefs(c: Context) = c.getSharedPreferences("habit_blocker", Context.MODE_PRIVATE)

    private fun blockerEnabled(c: Context): Boolean {
        val enabled = Settings.Secure.getString(c.contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: return false
        val me = ComponentName(c, AppBlockerService::class.java).flattenToString()
        return enabled.split(':').any { it.equals(me, ignoreCase = true) }
    }

    private fun startSafely(c: Context, i: Intent) = try {
        c.startActivity(i); true
    } catch (e: Exception) { false }

    private fun launchableApps(c: Context): List<Map<String, String>> {
        val pm = c.packageManager
        val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        return pm.queryIntentActivities(intent, 0)
            .map { it.activityInfo.packageName to it.loadLabel(pm).toString() }
            .filter { it.first != c.packageName }
            .distinctBy { it.first }
            .sortedBy { it.second.lowercase() }
            .map { mapOf("package" to it.first, "label" to it.second) }
    }

    private fun stepCount(c: Context, result: MethodChannel.Result) {
        val sm = c.getSystemService(Context.SENSOR_SERVICE) as SensorManager
        val sensor = sm.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
        if (sensor == null ||
            c.checkSelfPermission(Manifest.permission.ACTIVITY_RECOGNITION) != PackageManager.PERMISSION_GRANTED
        ) return result.success(null)
        val handler = Handler(Looper.getMainLooper())
        var replied = false
        lateinit var listener: SensorEventListener
        fun finish(value: Int?) {
            if (replied) return
            replied = true
            sm.unregisterListener(listener)
            handler.removeCallbacksAndMessages(null)
            result.success(value)
        }
        listener = object : SensorEventListener {
            override fun onSensorChanged(e: SensorEvent) = finish(e.values[0].toInt())
            override fun onAccuracyChanged(s: Sensor?, a: Int) {}
        }
        if (!sm.registerListener(listener, sensor, SensorManager.SENSOR_DELAY_NORMAL)) return finish(null)
        handler.postDelayed({ finish(null) }, 2000)
    }
}
