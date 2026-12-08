package dev.stayon.stay_on

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

/**
 * Opportunistic Android [JobService] (`>= 15 min`, Doze-deferrable, zero network,
 * zero wakelocks) implementing `03-TRD.md` §2 & §7 without continuous background
 * monitoring. Captures bounded pending timestamped snapshots only when explicitly
 * scheduled by the user.
 */
class SnapshotCheckInJobService : JobService() {
    override fun onStartJob(params: JobParameters?): Boolean {
        val snapshot = TelemetryReader.readSnapshot(applicationContext)
        val prefs = applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val count = prefs.getInt(KEY_RUN_COUNT, 0) + 1

        val pendingRaw = prefs.getString(KEY_PENDING_SNAPSHOTS, null)
        val pendingArray = try {
            if (pendingRaw.isNullOrBlank()) JSONArray() else JSONArray(pendingRaw)
        } catch (_: Exception) {
            JSONArray()
        }
        pendingArray.put(mapToJson(snapshot))

        val trimmed = JSONArray()
        val startIndex = maxOf(0, pendingArray.length() - MAX_PENDING_SNAPSHOTS)
        for (i in startIndex until pendingArray.length()) {
            trimmed.put(pendingArray.get(i))
        }

        prefs.edit()
            .putLong(KEY_LAST_RUN_MS, (snapshot["capturedAtEpochMs"] as? Long) ?: System.currentTimeMillis())
            .putInt(KEY_LAST_SOC_PCT, (snapshot["rawCapacityPct"] as? Int) ?: -1)
            .putString(KEY_LAST_PLUG, snapshot["plugSource"] as? String ?: "unknown")
            .putInt(KEY_RUN_COUNT, count)
            .putString(KEY_PENDING_SNAPSHOTS, trimmed.toString())
            .apply()
        NotificationHelper.evaluateBackgroundCheckIn(applicationContext, snapshot)
        jobFinished(params, false)
        return false
    }

    override fun onStopJob(params: JobParameters?): Boolean = false

    companion object {
        const val JOB_ID = 3042
        const val MIN_INTERVAL_MIN = 15L
        const val MAX_PENDING_SNAPSHOTS = 24
        const val PREFS_NAME = "stay_on_job_meta"
        const val KEY_LAST_RUN_MS = "last_run_epoch_ms"
        const val KEY_LAST_SOC_PCT = "last_soc_pct"
        const val KEY_LAST_PLUG = "last_plug_source"
        const val KEY_RUN_COUNT = "run_count"
        const val KEY_SCHEDULED = "is_scheduled"
        const val KEY_REQ_CHARGING = "requires_charging"
        const val KEY_PENDING_SNAPSHOTS = "pending_snapshots_json"

        fun isJobActuallyScheduled(context: Context): Boolean {
            val scheduler = context.getSystemService(Context.JOB_SCHEDULER_SERVICE) as? JobScheduler
                ?: return false
            return scheduler.allPendingJobs.any { it.id == JOB_ID }
        }

        fun schedule(
            context: Context,
            intervalMinutes: Long,
            requiresCharging: Boolean,
        ): Boolean {
            if (intervalMinutes < MIN_INTERVAL_MIN) {
                throw IllegalArgumentException(
                    "Interval must be >= $MIN_INTERVAL_MIN minutes",
                )
            }
            val scheduler = context.getSystemService(Context.JOB_SCHEDULER_SERVICE) as? JobScheduler
                ?: return false
            val component = ComponentName(context, SnapshotCheckInJobService::class.java)
            val intervalMs = intervalMinutes * 60_000L

            val builder = JobInfo.Builder(JOB_ID, component)
                .setPeriodic(intervalMs)
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_NONE)
                .setRequiresBatteryNotLow(true)
                .setRequiresCharging(requiresCharging)
                .setPersisted(false)

            val rc = scheduler.schedule(builder.build())
            val ok = rc == JobScheduler.RESULT_SUCCESS && isJobActuallyScheduled(context)
            context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .putBoolean(KEY_SCHEDULED, ok)
                .putBoolean(KEY_REQ_CHARGING, requiresCharging)
                .apply()
            return ok
        }

        fun cancel(context: Context, clearMeta: Boolean = false) {
            val scheduler = context.getSystemService(Context.JOB_SCHEDULER_SERVICE) as? JobScheduler
            scheduler?.cancel(JOB_ID)
            val editor = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit()
            if (clearMeta) {
                editor.clear()
                NotificationHelper.clearNativeAlertMeta(context)
            } else {
                editor.putBoolean(KEY_SCHEDULED, false)
            }
            editor.apply()
        }

        fun drainPendingSnapshots(context: Context): List<Map<String, Any?>> {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val raw = prefs.getString(KEY_PENDING_SNAPSHOTS, null) ?: return emptyList()
            prefs.edit().remove(KEY_PENDING_SNAPSHOTS).apply()
            val arr = try {
                JSONArray(raw)
            } catch (_: Exception) {
                return emptyList()
            }
            val out = mutableListOf<Map<String, Any?>>()
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                out.add(jsonToMap(obj))
            }
            return out
        }

        fun readMeta(context: Context): Map<String, Any?> {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val lastMs = prefs.getLong(KEY_LAST_RUN_MS, -1L)
            val lastSoc = prefs.getInt(KEY_LAST_SOC_PCT, -1)
            val scheduled = isJobActuallyScheduled(context)
            return mapOf(
                "isScheduled" to scheduled,
                "requiresCharging" to prefs.getBoolean(KEY_REQ_CHARGING, false),
                "runCount" to prefs.getInt(KEY_RUN_COUNT, 0),
                "lastRunEpochMs" to if (lastMs >= 0L) lastMs else null,
                "lastSocPct" to if (lastSoc in 0..100) lastSoc else null,
                "lastPlugSource" to prefs.getString(KEY_LAST_PLUG, null),
            )
        }

        private fun mapToJson(map: Map<String, Any?>): JSONObject {
            val obj = JSONObject()
            for ((k, v) in map) {
                obj.put(k, v ?: JSONObject.NULL)
            }
            return obj
        }

        private fun jsonToMap(obj: JSONObject): Map<String, Any?> {
            val map = linkedMapOf<String, Any?>()
            val keys = obj.keys()
            while (keys.hasNext()) {
                val key = keys.next()
                val value = obj.opt(key)
                map[key] = if (value == null || value === JSONObject.NULL) null else value
            }
            return map
        }
    }
}
