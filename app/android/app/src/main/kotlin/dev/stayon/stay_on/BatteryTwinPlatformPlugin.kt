package dev.stayon.stay_on

import android.Manifest
import android.app.Activity
import android.app.ActivityManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.PowerManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Approved narrow Kotlin bridge implementing `02-system-architecture.md` §4.3
 * and `03-TRD.md` §§4.3, 5.2, and 7 without background wake locks or privileged APIs.
 */
class BatteryTwinPlatformPlugin(
    private val context: Context,
) {
    private var activity: Activity? = null
    private var telemetryMethodChannel: MethodChannel? = null
    private var telemetryEventChannel: EventChannel? = null
    private var actionsMethodChannel: MethodChannel? = null
    private var lifecycleMethodChannel: MethodChannel? = null
    private var notificationsMethodChannel: MethodChannel? = null
    private var notificationTapEventChannel: EventChannel? = null
    private var localModelMethodChannel: MethodChannel? = null

    private var eventSink: EventChannel.EventSink? = null
    private var notificationTapSink: EventChannel.EventSink? = null
    private var batteryAndPowerSaveReceiver: BroadcastReceiver? = null
    private var thermalListener: Any? = null
    private var signConventionHint: String? = null
    private var currentPollingMode: String = "NORMAL"

    private var pendingSafResult: MethodChannel.Result? = null
    private var pendingSafContent: String? = null
    private var pendingSafFileName: String? = null
    private var pendingPermissionResult: MethodChannel.Result? = null
    private var pendingTapPayload: Map<String, Any?>? = null

    fun bindActivity(boundActivity: Activity?) {
        activity = boundActivity
        val initialTap = NotificationHelper.extractTapPayload(boundActivity?.intent)
        if (initialTap != null) {
            pendingTapPayload = initialTap
        }
    }

    fun handleNewIntent(intent: Intent?) {
        val tapPayload = NotificationHelper.extractTapPayload(intent) ?: return
        val sink = notificationTapSink
        if (sink != null) {
            sink.success(tapPayload)
        } else {
            pendingTapPayload = tapPayload
        }
    }

    fun handleRequestPermissionsResult(
        requestCode: Int,
        @Suppress("UNUSED_PARAMETER") permissions: Array<out String>,
        @Suppress("UNUSED_PARAMETER") grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQ_POST_NOTIFICATIONS) return false
        val callback = pendingPermissionResult
        pendingPermissionResult = null
        callback?.success(NotificationHelper.getStatusMap(context, activity))
        return true
    }

    fun handleActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQ_CREATE_EXPORT_DOC) return false
        val callback = pendingSafResult
        val content = pendingSafContent
        val fileName = pendingSafFileName
        pendingSafResult = null
        pendingSafContent = null
        pendingSafFileName = null

        if (callback == null) return true
        if (resultCode != Activity.RESULT_OK || data?.data == null || content == null) {
            callback.success(
                mapOf(
                    "status" to "EXPORT_CANCELED",
                    "fileName" to fileName,
                    "message" to "Export canceled — local records unchanged.",
                ),
            )
            return true
        }
        return try {
            context.contentResolver.openOutputStream(data.data!!)?.use { out ->
                out.write(content.toByteArray(Charsets.UTF_8))
                out.flush()
            }
            callback.success(
                mapOf(
                    "status" to "EXPORT_SAVED",
                    "fileName" to fileName,
                    "message" to "Saved sanitized file via Android Storage Access Framework.",
                ),
            )
            true
        } catch (_: Exception) {
            callback.error(
                "EXPORT_FAILED",
                "Failed writing exported file stream",
                null,
            )
            true
        }
    }

    fun attach(messenger: BinaryMessenger) {
        telemetryMethodChannel = MethodChannel(messenger, CHANNEL_TELEMETRY).apply {
            setMethodCallHandler(::handleTelemetryCall)
        }
        telemetryEventChannel = EventChannel(messenger, CHANNEL_TELEMETRY_EVENTS).apply {
            setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    registerActiveListeners()
                }

                override fun onCancel(arguments: Any?) {
                    unregisterActiveListeners()
                    eventSink = null
                }
            })
        }
        actionsMethodChannel = MethodChannel(messenger, CHANNEL_ACTIONS).apply {
            setMethodCallHandler(::handleActionsCall)
        }
        lifecycleMethodChannel = MethodChannel(messenger, CHANNEL_LIFECYCLE).apply {
            setMethodCallHandler(::handleLifecycleCall)
        }
        notificationsMethodChannel = MethodChannel(messenger, CHANNEL_NOTIFICATIONS).apply {
            setMethodCallHandler(::handleNotificationsCall)
        }
        notificationTapEventChannel = EventChannel(messenger, CHANNEL_NOTIFICATION_TAPS).apply {
            setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    notificationTapSink = events
                }

                override fun onCancel(arguments: Any?) {
                    notificationTapSink = null
                }
            })
        }
        localModelMethodChannel = MethodChannel(messenger, CHANNEL_LOCAL_MODEL).apply {
            setMethodCallHandler(::handleLocalModelCall)
        }
    }

    fun detach() {
        unregisterActiveListeners()
        eventSink = null
        notificationTapSink = null
        pendingPermissionResult = null
        telemetryMethodChannel?.setMethodCallHandler(null)
        telemetryEventChannel?.setStreamHandler(null)
        actionsMethodChannel?.setMethodCallHandler(null)
        lifecycleMethodChannel?.setMethodCallHandler(null)
        notificationsMethodChannel?.setMethodCallHandler(null)
        notificationTapEventChannel?.setStreamHandler(null)
        localModelMethodChannel?.setMethodCallHandler(null)
        telemetryMethodChannel = null
        telemetryEventChannel = null
        actionsMethodChannel = null
        lifecycleMethodChannel = null
        notificationsMethodChannel = null
        notificationTapEventChannel = null
        localModelMethodChannel = null
    }

    private fun handleTelemetryCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "probeCapabilities" -> {
                val cap = TelemetryReader.probeCapabilities(context)
                val conv = cap["currentSignConvention"] as? String
                if (conv != null && conv != "UNKNOWN") {
                    signConventionHint = conv
                }
                result.success(cap)
            }
            "getSnapshot" -> {
                val snap = TelemetryReader.readSnapshot(context, signConventionHint)
                val conv = snap["currentSignConvention"] as? String
                if (signConventionHint == null && conv != null && conv != "UNKNOWN") {
                    signConventionHint = conv
                }
                result.success(snap)
            }
            "getOptionalUsagePriors" -> {
                result.error(
                    "PERMISSION_DENIED_OPTIONAL",
                    "Optional PACKAGE_USAGE_STATS is disabled in P0; manual & preset planner active.",
                    null,
                )
            }
            else -> result.notImplemented()
        }
    }

    private fun handleActionsCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "canResolveSettingsIntent" -> {
                val target = call.argument<String>("target")
                if (target == null || !WHITELISTED_TARGETS.contains(target)) {
                    result.error(
                        "INVALID_CHANNEL_ARGUMENT",
                        "Unsupported settings target argument",
                        null,
                    )
                    return
                }
                result.success(TelemetryReader.canResolveSettingsIntent(context, target))
            }
            "openSettingsScreen" -> {
                val target = call.argument<String>("target")
                if (target == null || !WHITELISTED_TARGETS.contains(target)) {
                    result.error(
                        "INVALID_CHANNEL_ARGUMENT",
                        "Unsupported settings target argument",
                        null,
                    )
                    return
                }
                val intent = TelemetryReader.buildSettingsIntent(context, target)
                if (intent == null || intent.resolveActivity(context.packageManager) == null) {
                    result.error(
                        "INTENT_NOT_RESOLVED",
                        "Android Settings target unavailable on this ROM",
                        mapOf(
                            "status" to "INTENT_NOT_RESOLVED",
                            "target" to target,
                            "fallback" to TelemetryReader.fallbackGuideForTarget(target),
                        ),
                    )
                    return
                }
                try {
                    context.startActivity(intent)
                    result.success(
                        mapOf(
                            "status" to "SETTINGS_OPENED",
                            "target" to target,
                        ),
                    )
                } catch (_: Exception) {
                    result.error(
                        "INTENT_NOT_RESOLVED",
                        "Failed to start Android Settings activity",
                        mapOf(
                            "status" to "INTENT_NOT_RESOLVED",
                            "target" to target,
                            "fallback" to TelemetryReader.fallbackGuideForTarget(target),
                        ),
                    )
                }
            }
            "setSelfPollingMode" -> {
                val mode = call.argument<String>("mode")
                if (mode != "NORMAL" && mode != "SAVER") {
                    result.error(
                        "INVALID_CHANNEL_ARGUMENT",
                        "Polling mode must be NORMAL or SAVER",
                        null,
                    )
                    return
                }
                currentPollingMode = mode
                result.success(
                    mapOf(
                        "status" to "EXECUTED_IN_APP",
                        "mode" to currentPollingMode,
                        "intervalSeconds" to if (mode == "SAVER") 60 else 10,
                    ),
                )
            }
            "updateSelfWorkConstraints" -> {
                val requiresCharging = call.argument<Boolean>("requiresCharging") ?: true
                val isScheduled = SnapshotCheckInJobService.isJobActuallyScheduled(context)
                if (!isScheduled) {
                    result.success(
                        mapOf(
                            "status" to "REJECTED_BY_OS",
                            "isScheduled" to false,
                            "requiresCharging" to requiresCharging,
                            "rescheduled" to false,
                            "message" to "No periodic background check-in job is scheduled.",
                        ),
                    )
                    return
                }
                val updated = SnapshotCheckInJobService.schedule(
                    context = context,
                    intervalMinutes = SnapshotCheckInJobService.MIN_INTERVAL_MIN,
                    requiresCharging = requiresCharging,
                )
                result.success(
                    mapOf(
                        "status" to if (updated) "EXECUTED_IN_APP" else "REJECTED_BY_OS",
                        "isScheduled" to updated,
                        "requiresCharging" to requiresCharging,
                        "rescheduled" to updated,
                    ),
                )
            }
            "setOwnLocationPriority" -> {
                val priority = call.argument<String>("priority")
                if (priority != "OFF" && priority != "BALANCED") {
                    result.error(
                        "INVALID_CHANNEL_ARGUMENT",
                        "Own location priority must be OFF or BALANCED",
                        null,
                    )
                    return
                }
                result.success(
                    mapOf(
                        "status" to "EXECUTED_IN_APP",
                        "ownLocationPriority" to priority,
                    ),
                )
            }
            "exportEvidenceFile" -> {
                handleExportEvidenceFile(call, result)
            }
            else -> result.notImplemented()
        }
    }

    private fun handleLifecycleCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "schedulePeriodicCheckIn" -> {
                val intervalMinutes = call.argument<Number>("intervalMinutes")?.toLong()
                    ?: SnapshotCheckInJobService.MIN_INTERVAL_MIN
                val requiresCharging = call.argument<Boolean>("requiresCharging") ?: false
                if (intervalMinutes < SnapshotCheckInJobService.MIN_INTERVAL_MIN) {
                    result.error(
                        "INVALID_CHANNEL_ARGUMENT",
                        "Periodic interval must be >= 15 minutes per Android JobScheduler floor",
                        null,
                    )
                    return
                }
                val scheduled = SnapshotCheckInJobService.schedule(
                    context = context,
                    intervalMinutes = intervalMinutes,
                    requiresCharging = requiresCharging,
                )
                result.success(
                    mapOf(
                        "status" to if (scheduled) "EXECUTED_IN_APP" else "REJECTED_BY_OS",
                        "intervalMinutes" to intervalMinutes,
                        "requiresCharging" to requiresCharging,
                    ),
                )
            }
            "cancelPeriodicCheckIn" -> {
                val clearMeta = call.argument<Boolean>("clearMeta") ?: false
                SnapshotCheckInJobService.cancel(context, clearMeta = clearMeta)
                result.success(mapOf("status" to "EXECUTED_IN_APP"))
            }
            "getLastBackgroundRunMeta" -> {
                result.success(SnapshotCheckInJobService.readMeta(context))
            }
            "drainPendingCheckIns" -> {
                result.success(SnapshotCheckInJobService.drainPendingSnapshots(context))
            }
            else -> result.notImplemented()
        }
    }

    private fun handleNotificationsCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getStatus" -> {
                result.success(NotificationHelper.getStatusMap(context, activity))
            }
            "requestPermission" -> {
                NotificationHelper.ensureChannels(context)
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                    result.success(NotificationHelper.getStatusMap(context, activity))
                    return
                }
                val alreadyGranted = ContextCompat.checkSelfPermission(
                    context,
                    Manifest.permission.POST_NOTIFICATIONS,
                ) == PackageManager.PERMISSION_GRANTED
                if (alreadyGranted || activity == null) {
                    result.success(NotificationHelper.getStatusMap(context, activity))
                    return
                }
                NotificationHelper.markPermissionRequested(context)
                pendingPermissionResult?.success(NotificationHelper.getStatusMap(context, activity))
                pendingPermissionResult = result
                ActivityCompat.requestPermissions(
                    activity!!,
                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                    REQ_POST_NOTIFICATIONS,
                )
            }
            "showAlertNotification" -> {
                val id = call.argument<Number>("notificationId")?.toInt() ?: 4100
                val channelId = call.argument<String>("channelId") ?: NotificationHelper.CHANNEL_BATTERY
                val title = call.argument<String>("title") ?: "Stay On alert"
                val body = call.argument<String>("body") ?: ""
                val route = call.argument<String>("targetRoute") ?: "/"
                val ruleType = call.argument<String>("ruleType")
                val contextSummary = call.argument<String>("contextSummary") ?: body
                val nextActionHint = call.argument<String>("nextActionHint")
                val suggestedConfirm = call.argument<String>("suggestedSettingsConfirmation")
                val capturedMs = call.argument<Number>("capturedAtEpochMs")?.toLong()
                val ok = NotificationHelper.postNotification(
                    context = context,
                    notificationId = id,
                    channelId = channelId,
                    title = title,
                    body = body,
                    targetRoute = route,
                    ruleType = ruleType,
                    contextSummary = contextSummary,
                    nextActionHint = nextActionHint,
                    suggestedConfirm = suggestedConfirm,
                    capturedAtEpochMs = capturedMs,
                )
                result.success(ok)
            }
            "cancelAlertNotification" -> {
                val id = call.argument<Number>("notificationId")?.toInt()
                if (id != null) {
                    NotificationHelper.cancelNotification(context, id)
                }
                result.success(null)
            }
            "openNotificationSettings" -> {
                val channelId = call.argument<String>("channelId")
                val opened = NotificationHelper.openNotificationSettings(context, channelId)
                if (opened) {
                    result.success(
                        mapOf(
                            "status" to "SETTINGS_OPENED",
                            "target" to (channelId ?: "APP_NOTIFICATIONS"),
                        ),
                    )
                } else {
                    result.success(
                        mapOf(
                            "status" to "INTENT_NOT_RESOLVED",
                            "fallback" to "Open Android Settings -> Apps -> Stay On -> Notifications",
                        ),
                    )
                }
            }
            "consumeInitialTapEvent" -> {
                val payload = pendingTapPayload
                pendingTapPayload = null
                result.success(payload)
            }
            "syncBackgroundAlertConfig" -> {
                @Suppress("UNCHECKED_CAST")
                val map = (call.arguments as? Map<String, Any?>) ?: emptyMap()
                NotificationHelper.saveBackgroundAlertConfig(context, map)
                result.success(null)
            }
            "clearNativeAlertMeta" -> {
                NotificationHelper.clearNativeAlertMeta(context)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun registerActiveListeners() {
        unregisterActiveListeners()

        val receiver = object : BroadcastReceiver() {
            override fun onReceive(ctx: Context?, intent: Intent?) {
                val snap = TelemetryReader.readSnapshot(context, signConventionHint)
                eventSink?.success(snap)
            }
        }
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_BATTERY_CHANGED)
            addAction(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            context.registerReceiver(receiver, filter)
        }
        batteryAndPowerSaveReceiver = receiver

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
            if (pm != null) {
                val listener = PowerManager.OnThermalStatusChangedListener { _ ->
                    val snap = TelemetryReader.readSnapshot(context, signConventionHint)
                    eventSink?.success(snap)
                }
                try {
                    pm.addThermalStatusListener(context.mainExecutor, listener)
                    thermalListener = listener
                } catch (_: Exception) {
                    thermalListener = null
                }
            }
        }
    }

    private fun unregisterActiveListeners() {
        val receiver = batteryAndPowerSaveReceiver
        if (receiver != null) {
            try {
                context.unregisterReceiver(receiver)
            } catch (_: IllegalArgumentException) {
                // Already unregistered safely.
            }
            batteryAndPowerSaveReceiver = null
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val listener = thermalListener as? PowerManager.OnThermalStatusChangedListener
            if (listener != null) {
                val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
                try {
                    pm?.removeThermalStatusListener(listener)
                } catch (_: Exception) {
                    // Ignore OS tear-down race.
                }
                thermalListener = null
            }
        }
    }

    companion object {
        const val CHANNEL_TELEMETRY = "dev.batterytwin/telemetry"
        const val CHANNEL_TELEMETRY_EVENTS = "dev.batterytwin/telemetry_events"
        const val CHANNEL_ACTIONS = "dev.batterytwin/actions"
        const val CHANNEL_LIFECYCLE = "dev.batterytwin/lifecycle"
        const val CHANNEL_NOTIFICATIONS = "dev.batterytwin/notifications"
        const val CHANNEL_NOTIFICATION_TAPS = "dev.batterytwin/notification_taps"
        const val CHANNEL_LOCAL_MODEL = "dev.batterytwin/local_model"

        private const val MIN_RAM_MB_FOR_LOCAL_LLM = 3072L

        val WHITELISTED_TARGETS = setOf(
            "BATTERY_SAVER",
            "DISPLAY",
            "LOCATION",
            "WIFI_NETWORK",
            "USAGE_ACCESS",
            "BATTERY_OPTIMIZATION",
        )
        private const val REQ_CREATE_EXPORT_DOC = 6107
        private const val REQ_POST_NOTIFICATIONS = 6108
    }

    private fun handleLocalModelCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getStatus" -> result.success(buildLocalModelStatusMap(optedInCheck = false))
            "prepareIfEligible" -> {
                val optedIn = call.argument<Boolean>("optedIn") ?: false
                result.success(buildLocalModelStatusMap(optedInCheck = optedIn))
            }
            "generateStructuredPlanJson" -> {
                // Stage 07 feasibility gate: no redistributable .litertlm artifact or
                // physical-device runtime is bundled in this build, so return null to
                // fall back cleanly to the offline deterministic orchestrator.
                result.success(null)
            }
            "cancelActive", "releaseMemory" -> result.success(null)
            "deleteInstalledModel" -> {
                val modelsDir = File(context.filesDir, "models")
                if (modelsDir.exists()) {
                    modelsDir.listFiles()?.forEach { child ->
                        child.deleteRecursively()
                    }
                }
                result.success(buildLocalModelStatusMap(optedInCheck = false))
            }
            else -> result.notImplemented()
        }
    }

    private fun buildLocalModelStatusMap(optedInCheck: Boolean): Map<String, Any?> {
        val supportedArm64 = Build.SUPPORTED_ABIS.any { it.equals("arm64-v8a", ignoreCase = true) }
        val totalRamMb = readTotalRamMb()
        val modelsDir = File(context.filesDir, "models")
        val storageBytes = computeDirectoryBytes(modelsDir)
        val hasEnoughRam = totalRamMb == null || totalRamMb >= MIN_RAM_MB_FOR_LOCAL_LLM

        val stateCode: String
        val lastError: String?
        if (!supportedArm64 || !hasEnoughRam) {
            stateCode = "UNSUPPORTED"
            lastError = when {
                !supportedArm64 -> "Requires an arm64-v8a Android phone."
                else -> "Requires at least 3 GB RAM (${totalRamMb ?: 0} MB detected)."
            }
        } else {
            stateCode = "NOT_INSTALLED"
            lastError = if (optedInCheck) {
                "No verified .litertlm model artifact or LiteRT-LM runtime is installed on this phone."
            } else {
                null
            }
        }

        return mapOf(
            "state" to stateCode,
            "runtimeVersion" to "None bundled (deterministic fallback)",
            "modelIdentifier" to "None installed",
            "storageBytes" to storageBytes,
            "supportedAbiArm64" to supportedArm64,
            "totalRamMb" to totalRamMb?.toInt(),
            "guardrailReason" to null,
            "lastError" to lastError,
        )
    }

    private fun readTotalRamMb(): Long? {
        val am = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager ?: return null
        val info = ActivityManager.MemoryInfo()
        am.getMemoryInfo(info)
        if (info.totalMem <= 0L) return null
        return info.totalMem / (1024L * 1024L)
    }

    private fun computeDirectoryBytes(dir: File): Long {
        if (!dir.exists()) return 0L
        var total = 0L
        dir.walkTopDown().forEach { file ->
            if (file.isFile) {
                total += file.length()
            }
        }
        return total
    }

    private fun handleExportEvidenceFile(call: MethodCall, result: MethodChannel.Result) {
        val rawName = call.argument<String>("fileName") ?: "stayon_evidence.json"
        val safeName = rawName.replace(Regex("[^a-zA-Z0-9._-]"), "_")
        val mimeType = call.argument<String>("mimeType") ?: "application/json"
        val content = call.argument<String>("content")
        val mode = call.argument<String>("mode") ?: "SAVE_SAF"

        if (content == null || (mode != "SAVE_SAF" && mode != "SHARE")) {
            result.error(
                "INVALID_CHANNEL_ARGUMENT",
                "Export requires valid content and SAVE_SAF or SHARE mode",
                null,
            )
            return
        }

        if (mode == "SAVE_SAF") {
            val act = activity
            if (act == null) {
                result.error(
                    "INTENT_NOT_RESOLVED",
                    "Host activity unavailable for SAF picker",
                    null,
                )
                return
            }
            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = mimeType
                putExtra(Intent.EXTRA_TITLE, safeName)
            }
            if (intent.resolveActivity(context.packageManager) == null) {
                result.error(
                    "INTENT_NOT_RESOLVED",
                    "Android document picker unavailable on this ROM",
                    null,
                )
                return
            }
            pendingSafResult = result
            pendingSafContent = content
            pendingSafFileName = safeName
            @Suppress("DEPRECATION")
            act.startActivityForResult(intent, REQ_CREATE_EXPORT_DOC)
            return
        }

        try {
            val exportDir = File(context.cacheDir, "exports").apply { mkdirs() }
            val outFile = File(exportDir, safeName)
            outFile.writeText(content, Charsets.UTF_8)
            val uri = FileProvider.getUriForFile(
                context,
                "${context.packageName}.fileprovider",
                outFile,
            )
            val sendIntent = Intent(Intent.ACTION_SEND).apply {
                type = mimeType
                putExtra(Intent.EXTRA_STREAM, uri)
                putExtra(Intent.EXTRA_SUBJECT, "Stay On Sanitized Evidence ($safeName)")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(sendIntent, "Share Sanitized Evidence").apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(chooser)
            result.success(
                mapOf(
                    "status" to "EXPORT_SHARED",
                    "fileName" to safeName,
                    "message" to "Opened Android Share sheet with sanitized file.",
                ),
            )
        } catch (_: Exception) {
            result.error("EXPORT_FAILED", "Unable to launch Share sheet", null)
        }
    }
}
