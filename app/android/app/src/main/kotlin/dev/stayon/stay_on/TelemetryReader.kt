package dev.stayon.stay_on

import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.BatteryManager
import android.os.Build
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import kotlin.math.abs

/**
 * Stateless public Android hardware/OS telemetry reader (`03-TRD.md` §§3-4).
 *
 * Normalizes OEM sentinels (`0`, `Int.MIN_VALUE`, `Long.MIN_VALUE`, out-of-range)
 * to `null` before crossing the Flutter bridge and never reads IMEI, SSAID,
 * hardware serials, SSIDs, or package inventories.
 */
object TelemetryReader {
    private const val MIN_CALIBRATED_CURRENT_UA = 10_000 // 10 mA threshold per TRD 3.2

    fun isLikelyEmulator(): Boolean {
        val fp = Build.FINGERPRINT.lowercase()
        val model = Build.MODEL.lowercase()
        val product = Build.PRODUCT.lowercase()
        val hardware = Build.HARDWARE.lowercase()
        return fp.contains("generic") ||
            fp.contains("emulator") ||
            model.contains("emulator") ||
            model.contains("sdk_gphone") ||
            product.contains("sdk_gphone") ||
            product.contains("emu64") ||
            hardware.contains("ranchu") ||
            hardware.contains("goldfish")
    }

    fun coarseDeviceKey(): String {
        val mfg = (Build.MANUFACTURER ?: "Android").trim().replace(Regex("\\s+"), "_")
        val mdl = (Build.MODEL ?: "Device").trim().replace(Regex("\\s+"), "_")
        val prefix = if (isLikelyEmulator()) "Emulator_" else ""
        return "${prefix}${mfg}_${mdl}_API${Build.VERSION.SDK_INT}"
    }

    fun canResolveSettingsIntent(context: Context, target: String): Boolean {
        val intent = buildSettingsIntent(context, target) ?: return false
        return intent.resolveActivity(context.packageManager) != null
    }

    fun buildSettingsIntent(context: Context, target: String): Intent? {
        return when (target) {
            "BATTERY_SAVER" -> Intent(Settings.ACTION_BATTERY_SAVER_SETTINGS)
            "DISPLAY" -> Intent(Settings.ACTION_DISPLAY_SETTINGS)
            "LOCATION" -> Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS)
            "WIFI_NETWORK" -> Intent(Settings.ACTION_WIFI_SETTINGS)
            "USAGE_ACCESS" -> Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
            "BATTERY_OPTIMIZATION" ->
                Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
            else -> null
        }?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }

    fun fallbackGuideForTarget(target: String): String {
        return when (target) {
            "BATTERY_SAVER" -> "Open Settings -> Battery -> Battery Saver"
            "DISPLAY" -> "Open Settings -> Display"
            "LOCATION" -> "Open Settings -> Location"
            "WIFI_NETWORK" -> "Open Settings -> Network & internet -> Wi-Fi"
            "USAGE_ACCESS" -> "Open Settings -> Apps -> Special app access -> Usage access"
            "BATTERY_OPTIMIZATION" -> "Open Settings -> Apps -> Special app access -> Battery optimization"
            else -> "Open Android Settings manually"
        }
    }

    fun probeCapabilities(context: Context): Map<String, Any?> {
        val bm = context.getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
        val intent = readStickyBatteryIntent(context)
        val nowMs = System.currentTimeMillis()

        val plugged = intent?.getIntExtra(BatteryManager.EXTRA_PLUGGED, -1) ?: -1
        val rawChargeCounter = safeGetIntProp(bm, BatteryManager.BATTERY_PROPERTY_CHARGE_COUNTER)
        val rawCurrentNow = safeGetIntProp(bm, BatteryManager.BATTERY_PROPERTY_CURRENT_NOW)
        val rawCurrentAvg = safeGetIntProp(bm, BatteryManager.BATTERY_PROPERTY_CURRENT_AVERAGE)
        val rawEnergy = safeGetLongProp(bm, BatteryManager.BATTERY_PROPERTY_ENERGY_COUNTER)

        val supportsChargeCounter = rawChargeCounter != null &&
            rawChargeCounter > 0 &&
            rawChargeCounter != Int.MIN_VALUE

        val supportsCurrentNow = rawCurrentNow != null &&
            rawCurrentNow != 0 &&
            rawCurrentNow != Int.MIN_VALUE

        val supportsCurrentAvg = rawCurrentAvg != null &&
            rawCurrentAvg != 0 &&
            rawCurrentAvg != Int.MIN_VALUE

        val supportsEnergyCounter = rawEnergy != null &&
            rawEnergy > 0L &&
            rawEnergy != Long.MIN_VALUE

        val supportsThermalStatus = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q

        val supportsCycleCount = if (Build.VERSION.SDK_INT >= 34 && intent != null) {
            val cyc = intent.getIntExtra("android.os.extra.CYCLE_COUNT", -1)
            cyc >= 0
        } else {
            false
        }

        val currentSignConvention = detectCurrentSignConvention(
            pluggedExtra = plugged,
            rawCurrentNow = if (supportsCurrentNow) rawCurrentNow else null,
        )

        val supportsSaverIntent = canResolveSettingsIntent(context, "BATTERY_SAVER")

        return mapOf(
            "coarseDeviceKey" to coarseDeviceKey(),
            "supportsChargeCounter" to supportsChargeCounter,
            "supportsCurrentNow" to supportsCurrentNow,
            "supportsCurrentAverage" to supportsCurrentAvg,
            "supportsEnergyCounter" to supportsEnergyCounter,
            "supportsThermalStatus" to supportsThermalStatus,
            "supportsCycleCount" to supportsCycleCount,
            "supportsBatterySaverSettingsIntent" to supportsSaverIntent,
            "currentSignConvention" to currentSignConvention,
            "probedAtEpochMs" to nowMs,
            "sdkInt" to Build.VERSION.SDK_INT,
            "isEmulator" to isLikelyEmulator(),
        )
    }

    fun readSnapshot(
        context: Context,
        signConventionHint: String? = null,
    ): Map<String, Any?> {
        val bm = context.getSystemService(Context.BATTERY_SERVICE) as? BatteryManager
        val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val intent = readStickyBatteryIntent(context)

        val nowMs = System.currentTimeMillis()
        val elapsedMs = SystemClock.elapsedRealtime()
        val emulator = isLikelyEmulator()

        val rawCapacity = safeGetIntProp(bm, BatteryManager.BATTERY_PROPERTY_CAPACITY)
        val extraLevel = intent?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
        val extraScale = intent?.getIntExtra(BatteryManager.EXTRA_SCALE, -1)

        val extraStatus = intent?.getIntExtra(BatteryManager.EXTRA_STATUS, -1)
            ?: safeGetIntProp(bm, BatteryManager.BATTERY_PROPERTY_STATUS)
            ?: BatteryManager.BATTERY_STATUS_UNKNOWN
        val chargeState = mapChargeState(extraStatus)

        val extraPlugged = intent?.getIntExtra(BatteryManager.EXTRA_PLUGGED, -1) ?: -1
        val plugSource = mapPlugSource(extraPlugged)

        val rawVoltageMv = intent?.getIntExtra(BatteryManager.EXTRA_VOLTAGE, -1)
        val rawTempTenths = intent?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, Int.MIN_VALUE)
        val rawTempC: Double? = if (rawTempTenths != null && rawTempTenths != Int.MIN_VALUE) {
            rawTempTenths / 10.0
        } else {
            null
        }

        val rawChargeCounterUah = safeGetIntProp(bm, BatteryManager.BATTERY_PROPERTY_CHARGE_COUNTER)
        val rawCurrentNowUa = safeGetIntProp(bm, BatteryManager.BATTERY_PROPERTY_CURRENT_NOW)
        val rawCurrentAvgUa = safeGetIntProp(bm, BatteryManager.BATTERY_PROPERTY_CURRENT_AVERAGE)
        val rawEnergyNwh = safeGetLongProp(bm, BatteryManager.BATTERY_PROPERTY_ENERGY_COUNTER)

        val (thermalSeverity, thermalReason) = readThermalStatus(pm)
        val healthCategory = mapHealthCategory(
            intent?.getIntExtra(BatteryManager.EXTRA_HEALTH, BatteryManager.BATTERY_HEALTH_UNKNOWN)
                ?: BatteryManager.BATTERY_HEALTH_UNKNOWN,
        )

        val (rawCycleCount, cycleReason) = readCycleCount(intent)
        val isOsPowerSave: Boolean? = pm?.isPowerSaveMode
        val (netTransport, netReason) = readNetworkTransport(context)

        val detectedSign = if (signConventionHint != null && signConventionHint != "UNKNOWN") {
            signConventionHint
        } else {
            detectCurrentSignConvention(
                pluggedExtra = extraPlugged,
                rawCurrentNow = rawCurrentNowUa,
            )
        }

        return mapOf(
            "snapshotId" to "live_${nowMs}_${elapsedMs}",
            "sourceType" to "LIVE_DEVICE",
            "capturedAtEpochMs" to nowMs,
            "elapsedRealtimeMs" to elapsedMs,
            "rawCapacityPct" to sanitizeCapacity(rawCapacity),
            "extraLevel" to sanitizeNonNegative(extraLevel),
            "extraScale" to if (extraScale != null && extraScale > 0) extraScale else null,
            "chargeState" to chargeState,
            "plugSource" to plugSource,
            "rawVoltageMv" to sanitizeVoltageMv(rawVoltageMv),
            "rawTemperatureC" to sanitizeTempC(rawTempC, emulator),
            "rawChargeCounterUah" to sanitizePositiveInt(rawChargeCounterUah),
            "rawCurrentNowUa" to sanitizeCurrentUa(rawCurrentNowUa),
            "rawCurrentAvgUa" to sanitizeCurrentUa(rawCurrentAvgUa),
            "rawEnergyCounterNwh" to sanitizePositiveLong(rawEnergyNwh),
            "thermalSeverity" to thermalSeverity,
            "thermalUnavailableReason" to thermalReason,
            "batteryHealthCat" to healthCategory,
            "rawCycleCount" to rawCycleCount,
            "cycleUnavailableReason" to cycleReason,
            "isOsPowerSaveMode" to isOsPowerSave,
            "networkTransport" to netTransport,
            "networkUnavailableReason" to netReason,
            "currentSignConvention" to detectedSign,
            "isEmulator" to emulator,
        )
    }

    private fun readStickyBatteryIntent(context: Context): Intent? {
        return try {
            context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        } catch (_: Exception) {
            null
        }
    }

    private fun safeGetIntProp(bm: BatteryManager?, propId: Int): Int? {
        if (bm == null) return null
        return try {
            bm.getIntProperty(propId)
        } catch (_: Exception) {
            null
        }
    }

    private fun safeGetLongProp(bm: BatteryManager?, propId: Int): Long? {
        if (bm == null) return null
        return try {
            bm.getLongProperty(propId)
        } catch (_: Exception) {
            null
        }
    }

    private fun sanitizeCapacity(value: Int?): Int? {
        if (value == null || value < 0 || value > 100) return null
        return value
    }

    private fun sanitizeNonNegative(value: Int?): Int? {
        if (value == null || value < 0) return null
        return value
    }

    private fun sanitizeVoltageMv(value: Int?): Int? {
        if (value == null || value < 2000 || value > 5500) return null
        return value
    }

    private fun sanitizeTempC(value: Double?, isEmulator: Boolean): Double? {
        if (value == null || !value.isFinite()) return null
        if (isEmulator && value == 0.0) return null
        if (value < -20.0 || value > 80.0) return null
        return value
    }

    private fun sanitizePositiveInt(value: Int?): Int? {
        if (value == null || value <= 0 || value == Int.MIN_VALUE) return null
        return value
    }

    private fun sanitizeCurrentUa(value: Int?): Int? {
        if (value == null || value == 0 || value == Int.MIN_VALUE) return null
        return value
    }

    private fun sanitizePositiveLong(value: Long?): Long? {
        if (value == null || value <= 0L || value == Long.MIN_VALUE) return null
        return value
    }

    private fun detectCurrentSignConvention(
        pluggedExtra: Int,
        rawCurrentNow: Int?,
    ): String {
        if (pluggedExtra != 0 || rawCurrentNow == null || rawCurrentNow == Int.MIN_VALUE) {
            return "UNKNOWN"
        }
        if (abs(rawCurrentNow) <= MIN_CALIBRATED_CURRENT_UA) {
            return "UNKNOWN"
        }
        return if (rawCurrentNow < 0) {
            "NEGATIVE_IS_DISCHARGE"
        } else {
            "POSITIVE_IS_DISCHARGE"
        }
    }

    private fun mapChargeState(status: Int): String {
        return when (status) {
            BatteryManager.BATTERY_STATUS_CHARGING -> "charging"
            BatteryManager.BATTERY_STATUS_DISCHARGING -> "discharging"
            BatteryManager.BATTERY_STATUS_FULL -> "full"
            BatteryManager.BATTERY_STATUS_NOT_CHARGING -> "notCharging"
            else -> "unknown"
        }
    }

    private fun mapPlugSource(plugged: Int): String {
        return when {
            plugged == 0 -> "unplugged"
            (plugged and BatteryManager.BATTERY_PLUGGED_AC) != 0 -> "ac"
            (plugged and BatteryManager.BATTERY_PLUGGED_USB) != 0 -> "usb"
            (plugged and BatteryManager.BATTERY_PLUGGED_WIRELESS) != 0 -> "wireless"
            else -> "unknown"
        }
    }

    private fun readThermalStatus(pm: PowerManager?): Pair<String, String?> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            return "unavailable" to "Thermal status API requires Android 10+ (API 29)"
        }
        if (pm == null) {
            return "unavailable" to "PowerManager service unavailable"
        }
        return try {
            when (pm.currentThermalStatus) {
                PowerManager.THERMAL_STATUS_NONE -> "none" to null
                PowerManager.THERMAL_STATUS_LIGHT -> "light" to null
                PowerManager.THERMAL_STATUS_MODERATE -> "moderate" to null
                PowerManager.THERMAL_STATUS_SEVERE -> "severe" to null
                PowerManager.THERMAL_STATUS_CRITICAL,
                PowerManager.THERMAL_STATUS_EMERGENCY,
                PowerManager.THERMAL_STATUS_SHUTDOWN,
                -> "critical" to null
                else -> "unavailable" to "Unrecognized thermal status code"
            }
        } catch (_: Exception) {
            "unavailable" to "Thermal status read failed"
        }
    }

    private fun mapHealthCategory(health: Int): String {
        return when (health) {
            BatteryManager.BATTERY_HEALTH_GOOD -> "good"
            BatteryManager.BATTERY_HEALTH_OVERHEAT -> "overheat"
            BatteryManager.BATTERY_HEALTH_DEAD -> "dead"
            BatteryManager.BATTERY_HEALTH_OVER_VOLTAGE -> "overVoltage"
            BatteryManager.BATTERY_HEALTH_COLD -> "cold"
            else -> "unknown"
        }
    }

    private fun readCycleCount(intent: Intent?): Pair<Int?, String?> {
        if (Build.VERSION.SDK_INT < 34) {
            return null to "Cycle count API requires Android 14+ (API 34)"
        }
        if (intent == null) {
            return null to "Battery intent unavailable"
        }
        val cycles = intent.getIntExtra("android.os.extra.CYCLE_COUNT", -1)
        if (cycles < 0) {
            return null to "Cycle count not exposed by OEM firmware"
        }
        return cycles to null
    }

    private fun readNetworkTransport(context: Context): Pair<String, String?> {
        val granted = context.checkSelfPermission(android.Manifest.permission.ACCESS_NETWORK_STATE) ==
            PackageManager.PERMISSION_GRANTED
        if (!granted) {
            return "unavailable" to "ACCESS_NETWORK_STATE permission not granted"
        }
        val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            ?: return "unavailable" to "ConnectivityManager unavailable"
        val network = cm.activeNetwork ?: return "none" to null
        val caps = cm.getNetworkCapabilities(network) ?: return "none" to null
        return when {
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "wifi" to null
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cellular" to null
            else -> "other" to null
        }
    }
}
