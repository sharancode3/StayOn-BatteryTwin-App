package dev.stayon.stay_on

import android.Manifest
import android.app.Activity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

/**
 * Stage 03 Android Notification Channels, contextual `POST_NOTIFICATIONS`
 * status/rationale tracking, tap intent routing, and opportunistic check-in
 * alert evaluation (`JobScheduler` background runs).
 */
object NotificationHelper {
    const val CHANNEL_BATTERY = "battery_alerts"
    const val CHANNEL_PLAN_RISK = "plan_risk_alerts"
    const val CHANNEL_TEMPERATURE = "temperature_alerts"

    private const val PREFS_ALERTS = "stay_on_alerts_native"
    private const val KEY_PERMISSION_REQUESTED_ONCE = "post_notifications_requested_once"
    private const val KEY_BG_CONFIG_JSON = "bg_alert_config_json"
    private const val KEY_BG_LOW_LATCHED = "bg_low_latched"
    private const val KEY_BG_LOW_LAST_MS = "bg_low_last_ms"
    private const val KEY_BG_LOW_CRIT_SENT = "bg_low_crit_sent"
    private const val KEY_BG_TEMP_LATCHED = "bg_temp_latched"
    private const val KEY_BG_TEMP_LAST_MS = "bg_temp_last_ms"
    private const val KEY_BG_TEMP_CRIT_SENT = "bg_temp_crit_sent"

    const val EXTRA_FROM_NOTIFICATION = "stayon_from_notification"
    const val EXTRA_ROUTE = "stayon_route"
    const val EXTRA_RULE_TYPE = "stayon_rule_type"
    const val EXTRA_TITLE = "stayon_title"
    const val EXTRA_BODY = "stayon_body"
    const val EXTRA_CONTEXT_SUMMARY = "stayon_context_summary"
    const val EXTRA_NEXT_ACTION = "stayon_next_action"
    const val EXTRA_SUGGESTED_CONFIRM = "stayon_suggested_confirm"
    const val EXTRA_CAPTURED_MS = "stayon_captured_ms"

    private val channelSpecs = listOf(
        Triple(
            CHANNEL_BATTERY,
            "Battery",
            "Alerts when battery percentage drops at or below your threshold, or needs a fresh check.",
        ),
        Triple(
            CHANNEL_PLAN_RISK,
            "Plan risk",
            "Alerts when a live planned workload forecast drops below your chosen reserve.",
        ),
        Triple(
            CHANNEL_TEMPERATURE,
            "Temperature",
            "Alerts when Android BatteryManager battery temperature reaches your configured limit.",
        ),
    )

    fun ensureChannels(context: Context) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return
        for ((id, name, desc) in channelSpecs) {
            val channel = NotificationChannel(id, name, NotificationManager.IMPORTANCE_DEFAULT).apply {
                description = desc
            }
            nm.createNotificationChannel(channel)
        }
    }

    fun markPermissionRequested(context: Context) {
        context.getSharedPreferences(PREFS_ALERTS, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_PERMISSION_REQUESTED_ONCE, true)
            .apply()
    }

    fun clearNativeAlertMeta(context: Context) {
        context.getSharedPreferences(PREFS_ALERTS, Context.MODE_PRIVATE)
            .edit()
            .clear()
            .apply()
    }

    fun getStatusMap(context: Context, activity: Activity?): Map<String, Any?> {
        ensureChannels(context)
        val sdkInt = Build.VERSION.SDK_INT
        val runtimeRequired = sdkInt >= Build.VERSION_CODES.TIRAMISU
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
        val appEnabled = NotificationManagerCompat.from(context).areNotificationsEnabled()

        val permState = if (!runtimeRequired) {
            "GRANTED"
        } else {
            val granted = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
            if (granted) {
                "GRANTED"
            } else {
                val requestedOnce = context.getSharedPreferences(PREFS_ALERTS, Context.MODE_PRIVATE)
                    .getBoolean(KEY_PERMISSION_REQUESTED_ONCE, false)
                if (!requestedOnce) {
                    "NOT_REQUESTED"
                } else if (activity != null &&
                    ActivityCompat.shouldShowRequestPermissionRationale(
                        activity,
                        Manifest.permission.POST_NOTIFICATIONS,
                    )
                ) {
                    "DENIED"
                } else {
                    // May also reflect denied-twice or revoked in OS Settings.
                    "PERMANENTLY_DENIED"
                }
            }
        }

        val channelsList = channelSpecs.map { (id, name, desc) ->
            val ch = nm?.getNotificationChannel(id)
            val created = ch != null
            val blocked = ch != null && ch.importance == NotificationManager.IMPORTANCE_NONE
            mapOf(
                "channelId" to id,
                "name" to name,
                "description" to desc,
                "isCreated" to created,
                "isBlocked" to blocked,
            )
        }

        return mapOf(
            "sdkInt" to sdkInt,
            "runtimePermissionRequired" to runtimeRequired,
            "permissionState" to permState,
            "areNotificationsEnabled" to appEnabled,
            "channels" to channelsList,
        )
    }

    fun canPost(context: Context, channelId: String): Boolean {
        ensureChannels(context)
        if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) {
            return false
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) return false
        }
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return false
        val ch = nm.getNotificationChannel(channelId)
        return ch == null || ch.importance != NotificationManager.IMPORTANCE_NONE
    }

    fun postNotification(
        context: Context,
        notificationId: Int,
        channelId: String,
        title: String,
        body: String,
        targetRoute: String,
        ruleType: String?,
        contextSummary: String,
        nextActionHint: String?,
        suggestedConfirm: String?,
        capturedAtEpochMs: Long?,
    ): Boolean {
        if (!canPost(context, channelId)) return false

        val tapIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(EXTRA_FROM_NOTIFICATION, true)
            putExtra(EXTRA_ROUTE, targetRoute)
            if (ruleType != null) putExtra(EXTRA_RULE_TYPE, ruleType)
            putExtra(EXTRA_TITLE, title)
            putExtra(EXTRA_BODY, body)
            putExtra(EXTRA_CONTEXT_SUMMARY, contextSummary)
            if (nextActionHint != null) putExtra(EXTRA_NEXT_ACTION, nextActionHint)
            if (suggestedConfirm != null) putExtra(EXTRA_SUGGESTED_CONFIRM, suggestedConfirm)
            if (capturedAtEpochMs != null) putExtra(EXTRA_CAPTURED_MS, capturedAtEpochMs)
        }

        val pendingIntent = PendingIntent.getActivity(
            context,
            notificationId,
            tapIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val builder = NotificationCompat.Builder(context, channelId)
            .setSmallIcon(R.drawable.ic_stat_stay_on)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(pendingIntent)

        return try {
            NotificationManagerCompat.from(context).notify(notificationId, builder.build())
            true
        } catch (_: SecurityException) {
            false
        }
    }

    fun cancelNotification(context: Context, notificationId: Int) {
        try {
            NotificationManagerCompat.from(context).cancel(notificationId)
        } catch (_: Exception) {
            // Ignore cancel errors gracefully.
        }
    }

    fun openNotificationSettings(context: Context, channelId: String?): Boolean {
        val intent = if (!channelId.isNullOrBlank()) {
            Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS).apply {
                putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                putExtra(Settings.EXTRA_CHANNEL_ID, channelId)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
        } else {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
        }
        return try {
            if (intent.resolveActivity(context.packageManager) == null) {
                false
            } else {
                context.startActivity(intent)
                true
            }
        } catch (_: Exception) {
            false
        }
    }

    fun extractTapPayload(intent: Intent?): Map<String, Any?>? {
        if (intent == null || !intent.getBooleanExtra(EXTRA_FROM_NOTIFICATION, false)) {
            return null
        }
        val map = mapOf(
            "targetRoute" to (intent.getStringExtra(EXTRA_ROUTE) ?: "/"),
            "ruleType" to intent.getStringExtra(EXTRA_RULE_TYPE),
            "title" to (intent.getStringExtra(EXTRA_TITLE) ?: "Stay On alert"),
            "body" to (intent.getStringExtra(EXTRA_BODY) ?: ""),
            "contextSummary" to (intent.getStringExtra(EXTRA_CONTEXT_SUMMARY) ?: ""),
            "nextActionHint" to intent.getStringExtra(EXTRA_NEXT_ACTION),
            "suggestedSettingsConfirmation" to intent.getStringExtra(EXTRA_SUGGESTED_CONFIRM),
            "capturedAtEpochMs" to if (intent.hasExtra(EXTRA_CAPTURED_MS)) {
                intent.getLongExtra(EXTRA_CAPTURED_MS, -1L).takeIf { it >= 0L }
            } else {
                null
            },
        )
        intent.removeExtra(EXTRA_FROM_NOTIFICATION)
        return map
    }

    fun saveBackgroundAlertConfig(context: Context, configMap: Map<String, Any?>) {
        val prefs = context.getSharedPreferences(PREFS_ALERTS, Context.MODE_PRIVATE)
        val prevCfg = prefs.getString(KEY_BG_CONFIG_JSON, null)?.let {
            try {
                JSONObject(it)
            } catch (_: Exception) {
                null
            }
        }
        val obj = JSONObject()
        for ((k, v) in configMap) {
            obj.put(k, v ?: JSONObject.NULL)
        }
        val editor = prefs.edit().putString(KEY_BG_CONFIG_JSON, obj.toString())

        val lowEnabled = obj.optBoolean("lowBatteryEnabled", false)
        val lowThreshold = obj.optInt("lowBatteryThresholdPct", 20)
        if (!lowEnabled ||
            (prevCfg != null && prevCfg.optInt("lowBatteryThresholdPct", 20) != lowThreshold)
        ) {
            editor.putBoolean(KEY_BG_LOW_LATCHED, false)
            editor.putBoolean(KEY_BG_LOW_CRIT_SENT, false)
        }

        val tempEnabled = obj.optBoolean("temperatureEnabled", false)
        val tempThreshold = obj.optDouble("temperatureThresholdC", 42.0)
        if (!tempEnabled ||
            (prevCfg != null && prevCfg.optDouble("temperatureThresholdC", 42.0) != tempThreshold)
        ) {
            editor.putBoolean(KEY_BG_TEMP_LATCHED, false)
            editor.putBoolean(KEY_BG_TEMP_CRIT_SENT, false)
        }

        editor.apply()
    }

    /**
     * Evaluates opted-in low battery & temperature rules directly inside
     * [SnapshotCheckInJobService] (`>= 15 min`, Doze-deferrable). Never claims
     * real-time detection and labels notifications cleanly as delayed periodic check-ins.
     */
    fun evaluateBackgroundCheckIn(context: Context, snapshot: Map<String, Any?>) {
        val prefs = context.getSharedPreferences(PREFS_ALERTS, Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY_BG_CONFIG_JSON, null) ?: return
        val cfg = try {
            JSONObject(raw)
        } catch (_: Exception) {
            return
        }

        val capturedMs = (snapshot["capturedAtEpochMs"] as? Number)?.toLong()
            ?: System.currentTimeMillis()
        val cooldownMs = cfg.optLong("cooldownMinutes", 60L).coerceIn(15L, 240L) * 60_000L
        val quietEnabled = cfg.optBoolean("quietHoursEnabled", false)
        val quietStart = cfg.optInt("quietStartHour", 22).coerceIn(0, 23)
        val quietEnd = cfg.optInt("quietEndHour", 7).coerceIn(0, 23)
        val quietNow = isQuietHour(quietEnabled, quietStart, quietEnd)
        val timeLabel = SimpleDateFormat("HH:mm", Locale.US).format(Date(capturedMs))
        val editor = prefs.edit()

        // 1. Low battery rule (hysteresis +4%, cleared on charging)
        if (cfg.optBoolean("lowBatteryEnabled", false)) {
            val soc = (snapshot["rawCapacityPct"] as? Number)?.toInt()
            val chargeState = snapshot["chargeState"] as? String ?: "unknown"
            val threshold = cfg.optInt("lowBatteryThresholdPct", 20).coerceIn(5, 50)
            val clearTarget = minOf(99, threshold + 4)
            val latched = prefs.getBoolean(KEY_BG_LOW_LATCHED, false)
            val lastMs = prefs.getLong(KEY_BG_LOW_LAST_MS, 0L)
            val critSent = prefs.getBoolean(KEY_BG_LOW_CRIT_SENT, false)

            if (soc != null) {
                if (chargeState == "charging" || soc >= clearTarget) {
                    editor.putBoolean(KEY_BG_LOW_LATCHED, false)
                    editor.putBoolean(KEY_BG_LOW_CRIT_SENT, false)
                } else if (soc <= threshold) {
                    val isCrit = soc <= 5 || soc <= threshold - 10
                    val critEsc = isCrit && !critSent
                    val cooldownOk = lastMs == 0L || (capturedMs - lastMs) >= cooldownMs
                    if ((!latched && cooldownOk && !quietNow) || critEsc) {
                        val title = if (isCrit) {
                            "Critical battery: $soc% remaining"
                        } else {
                            "Low battery: $soc% remaining"
                        }
                        val body =
                            "Measured battery $soc% is at or below your $threshold% alert. Updated $timeLabel (Periodic OS check-in — Android delays work). Open Improve to review Stay On Saver."
                        val posted = postNotification(
                            context = context,
                            notificationId = 4101,
                            channelId = CHANNEL_BATTERY,
                            title = title,
                            body = body,
                            targetRoute = "/improve",
                            ruleType = "low_battery",
                            contextSummary = "Periodic check-in saw $soc% at $timeLabel (threshold $threshold%).",
                            nextActionHint = "Open Improve to review Stay On Saver or plug in.",
                            suggestedConfirm = "stay_on_saver",
                            capturedAtEpochMs = capturedMs,
                        )
                        if (posted) {
                            editor.putBoolean(KEY_BG_LOW_LATCHED, true)
                            editor.putLong(KEY_BG_LOW_LAST_MS, capturedMs)
                            if (isCrit) editor.putBoolean(KEY_BG_LOW_CRIT_SENT, true)
                        }
                    } else if (!latched && (!cooldownOk || quietNow)) {
                        editor.putBoolean(KEY_BG_LOW_LATCHED, true)
                    }
                }
            }
        }

        // 2. Battery temperature rule (Android BatteryManager pack thermistor, -2C hysteresis)
        if (cfg.optBoolean("temperatureEnabled", false)) {
            val tempC = (snapshot["rawTemperatureC"] as? Number)?.toDouble()
            val thresholdC = cfg.optDouble("temperatureThresholdC", 42.0).coerceIn(35.0, 50.0)
            val clearTargetC = thresholdC - 2.0
            val latched = prefs.getBoolean(KEY_BG_TEMP_LATCHED, false)
            val lastMs = prefs.getLong(KEY_BG_TEMP_LAST_MS, 0L)
            val critSent = prefs.getBoolean(KEY_BG_TEMP_CRIT_SENT, false)

            if (tempC != null) {
                if (tempC <= clearTargetC) {
                    editor.putBoolean(KEY_BG_TEMP_LATCHED, false)
                    editor.putBoolean(KEY_BG_TEMP_CRIT_SENT, false)
                } else if (tempC >= thresholdC) {
                    val isCrit = tempC >= thresholdC + 5.0 ||
                        (snapshot["thermalSeverity"] as? String) == "critical"
                    val critEsc = isCrit && !critSent
                    val cooldownOk = lastMs == 0L || (capturedMs - lastMs) >= cooldownMs
                    if ((!latched && cooldownOk && !quietNow) || critEsc) {
                        val tStr = String.format(Locale.US, "%.1f °C", tempC)
                        val thStr = String.format(Locale.US, "%.1f °C", thresholdC)
                        val posted = postNotification(
                            context = context,
                            notificationId = 4103,
                            channelId = CHANNEL_TEMPERATURE,
                            title = if (isCrit) "Critical battery warmth: $tStr" else "Battery warmth alert: $tStr",
                            body = "Android battery API reported $tStr (at/above your $thStr limit; pack sensor, not CPU). Updated $timeLabel (Periodic OS check-in — Android delays work).",
                            targetRoute = "/improve",
                            ruleType = "battery_temperature",
                            contextSummary = "Periodic check-in read $tStr from Android BatteryManager at $timeLabel.",
                            nextActionHint = "Open Improve or reduce heavy load.",
                            suggestedConfirm = null,
                            capturedAtEpochMs = capturedMs,
                        )
                        if (posted) {
                            editor.putBoolean(KEY_BG_TEMP_LATCHED, true)
                            editor.putLong(KEY_BG_TEMP_LAST_MS, capturedMs)
                            if (isCrit) editor.putBoolean(KEY_BG_TEMP_CRIT_SENT, true)
                        }
                    } else if (!latched && (!cooldownOk || quietNow)) {
                        editor.putBoolean(KEY_BG_TEMP_LATCHED, true)
                    }
                }
            }
        }

        editor.apply()
    }

    private fun isQuietHour(enabled: Boolean, start: Int, end: Int): Boolean {
        if (!enabled || start == end) return false
        val hour = Calendar.getInstance().get(Calendar.HOUR_OF_DAY)
        return if (start < end) {
            hour in start until end
        } else {
            hour >= start || hour < end
        }
    }
}
