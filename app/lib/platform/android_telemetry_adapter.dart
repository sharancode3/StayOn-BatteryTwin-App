import 'package:flutter/services.dart';

import '../domain/models/device_capability_profile.dart';
import '../domain/models/provenance.dart';
import '../domain/models/telemetry_snapshot.dart';
import '../domain/ports/evidence_export_port.dart';
import '../domain/ports/safe_action_port.dart';
import '../domain/ports/telemetry_port.dart';
import '../domain/validators/telemetry_interval_validator.dart';

/// Flutter channel adapter bridging `dev.batterytwin/*` Kotlin handlers cleanly
/// into pure Dart domain contracts (`03-TRD.md` §§4.2–4.3, §5.2).
class AndroidTelemetryAdapter
    implements
        TelemetryPort,
        SafeActionPort,
        LifecyclePort,
        EvidenceExportPort {
  AndroidTelemetryAdapter({
    MethodChannel? telemetryChannel,
    EventChannel? telemetryEventChannel,
    MethodChannel? actionsChannel,
    MethodChannel? lifecycleChannel,
  }) : _telemetryChannel =
           telemetryChannel ?? const MethodChannel('dev.batterytwin/telemetry'),
       _telemetryEventChannel =
           telemetryEventChannel ??
           const EventChannel('dev.batterytwin/telemetry_events'),
       _actionsChannel =
           actionsChannel ?? const MethodChannel('dev.batterytwin/actions'),
       _lifecycleChannel =
           lifecycleChannel ?? const MethodChannel('dev.batterytwin/lifecycle');

  final MethodChannel _telemetryChannel;
  final EventChannel _telemetryEventChannel;
  final MethodChannel _actionsChannel;
  final MethodChannel _lifecycleChannel;

  int? _lastValidSnapshotEpochMs;

  @override
  Future<DeviceCapabilityProfile> probeCapabilities() async {
    final raw = await _telemetryChannel.invokeMapMethod<Object?, Object?>(
      'probeCapabilities',
    );
    if (raw == null) {
      return DeviceCapabilityProfile.unprobed();
    }
    return parseCapabilityMap(raw);
  }

  @override
  Future<TelemetrySnapshot> getSnapshot({
    DeviceCapabilityProfile? capabilities,
  }) async {
    final raw = await _telemetryChannel.invokeMapMethod<Object?, Object?>(
      'getSnapshot',
    );
    if (raw == null) {
      throw PlatformException(
        code: 'EMPTY_SNAPSHOT',
        message: 'Native telemetry channel returned null payload',
      );
    }
    final nowMs = (raw['capturedAtEpochMs'] as num?)?.toInt();
    final elapsedMs = (raw['elapsedRealtimeMs'] as num?)?.toInt();
    if (nowMs == null || nowMs < 0 || elapsedMs == null || elapsedMs < 0) {
      throw PlatformException(
        code: 'INVALID_SNAPSHOT',
        message: 'Native telemetry channel returned invalid timestamp bounds',
      );
    }
    final freshness = _resolveFreshness(nowMs);
    if (_lastValidSnapshotEpochMs == null ||
        nowMs >= _lastValidSnapshotEpochMs!) {
      _lastValidSnapshotEpochMs = nowMs;
    }
    return parseSnapshotMap(raw, freshness: freshness);
  }

  @override
  Stream<TelemetrySnapshot> observeChanges() {
    return _telemetryEventChannel
        .receiveBroadcastStream()
        .where((event) => event is Map)
        .map((event) {
          final map = event as Map<Object?, Object?>;
          final nowMs = (map['capturedAtEpochMs'] as num?)?.toInt() ?? 0;
          final freshness = _resolveFreshness(nowMs);
          if (nowMs >= 0 &&
              (_lastValidSnapshotEpochMs == null ||
                  nowMs >= _lastValidSnapshotEpochMs!)) {
            _lastValidSnapshotEpochMs = nowMs;
          }
          return parseSnapshotMap(map, freshness: freshness);
        });
  }

  FreshnessState _resolveFreshness(int capturedAtEpochMs) {
    final prev = _lastValidSnapshotEpochMs;
    if (prev == null) return FreshnessState.fresh;
    final age = capturedAtEpochMs - prev;
    return TelemetryIntervalValidator.classifyAge(age);
  }

  @override
  Future<bool> canResolveSettingsIntent(SettingsTarget target) async {
    final resolved = await _actionsChannel.invokeMethod<bool>(
      'canResolveSettingsIntent',
      {'target': target.channelValue},
    );
    return resolved ?? false;
  }

  @override
  Future<ActionExecutionResult> openSettingsScreen(
    SettingsTarget target,
  ) async {
    try {
      final raw = await _actionsChannel.invokeMapMethod<Object?, Object?>(
        'openSettingsScreen',
        {'target': target.channelValue},
      );
      final status = raw?['status'] as String?;
      if (status == 'SETTINGS_OPENED') {
        return ActionExecutionResult(
          status: ActionExecutionStatus.settingsOpened,
          target: target.channelValue,
          message: 'Opened Android Settings screen for manual review',
        );
      }
      return ActionExecutionResult(
        status: ActionExecutionStatus.intentNotResolved,
        target: target.channelValue,
        fallbackGuide:
            (raw?['fallback'] as String?) ?? target.manualFallbackGuide,
      );
    } on PlatformException catch (e) {
      return mapPlatformException(e, target: target);
    }
  }

  @override
  Future<ActionExecutionResult> setSelfPollingMode(SelfPollingMode mode) async {
    try {
      await _actionsChannel.invokeMapMethod<Object?, Object?>(
        'setSelfPollingMode',
        {'mode': mode.channelValue},
      );
      return ActionExecutionResult(
        status: ActionExecutionStatus.executedInApp,
        message: 'App foreground cadence set to ${mode.intervalSeconds}s',
      );
    } on PlatformException catch (e) {
      return mapPlatformException(e);
    }
  }

  @override
  Future<ActionExecutionResult> updateSelfWorkConstraints({
    required bool requiresCharging,
  }) async {
    try {
      final raw = await _actionsChannel.invokeMapMethod<Object?, Object?>(
        'updateSelfWorkConstraints',
        {'requiresCharging': requiresCharging},
      );
      final status = raw?['status'] as String?;
      if (status == 'EXECUTED_IN_APP') {
        return ActionExecutionResult(
          status: ActionExecutionStatus.executedInApp,
          message: requiresCharging
              ? 'App background check-ins deferred until charging'
              : 'App background check-in constraints restored',
        );
      }
      return ActionExecutionResult(
        status: ActionExecutionStatus.rejectedByOs,
        message:
            (raw?['message'] as String?) ??
            'No periodic background check-in job is currently scheduled',
      );
    } on PlatformException catch (e) {
      return mapPlatformException(e);
    }
  }

  @override
  Future<ActionExecutionResult> setOwnLocationPriority({
    required bool enabledBalanced,
  }) async {
    try {
      await _actionsChannel.invokeMapMethod<Object?, Object?>(
        'setOwnLocationPriority',
        {'priority': enabledBalanced ? 'BALANCED' : 'OFF'},
      );
      return const ActionExecutionResult(
        status: ActionExecutionStatus.executedInApp,
      );
    } on PlatformException catch (e) {
      return mapPlatformException(e);
    }
  }

  @override
  Future<ActionExecutionResult> schedulePeriodicCheckIn({
    int intervalMinutes = LifecyclePort.minPeriodicMinutes,
    bool requiresCharging = false,
  }) async {
    if (intervalMinutes < LifecyclePort.minPeriodicMinutes) {
      return const ActionExecutionResult(
        status: ActionExecutionStatus.rejectedInvalidArgument,
        message: 'Periodic check-in interval must be >= 15 minutes',
      );
    }
    try {
      final raw = await _lifecycleChannel.invokeMapMethod<Object?, Object?>(
        'schedulePeriodicCheckIn',
        {
          'intervalMinutes': intervalMinutes,
          'requiresCharging': requiresCharging,
        },
      );
      final status = raw?['status'] as String?;
      return ActionExecutionResult(
        status: status == 'EXECUTED_IN_APP'
            ? ActionExecutionStatus.executedInApp
            : ActionExecutionStatus.rejectedByOs,
      );
    } on PlatformException catch (e) {
      return mapPlatformException(e);
    }
  }

  @override
  Future<ActionExecutionResult> cancelPeriodicCheckIn({
    bool clearMeta = false,
  }) async {
    try {
      await _lifecycleChannel.invokeMapMethod<Object?, Object?>(
        'cancelPeriodicCheckIn',
        clearMeta ? {'clearMeta': true} : null,
      );
      return const ActionExecutionResult(
        status: ActionExecutionStatus.executedInApp,
      );
    } on PlatformException catch (e) {
      return mapPlatformException(e);
    }
  }

  @override
  Future<BackgroundCheckInMeta> getLastBackgroundRunMeta() async {
    final raw = await _lifecycleChannel.invokeMapMethod<Object?, Object?>(
      'getLastBackgroundRunMeta',
    );
    return parseBackgroundMetaMap(raw ?? const {});
  }

  @override
  Future<List<TelemetrySnapshot>> drainPendingBackgroundCheckIns() async {
    try {
      final rawList = await _lifecycleChannel.invokeListMethod<Object?>(
        'drainPendingCheckIns',
      );
      if (rawList == null || rawList.isEmpty) return const [];
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final out = <TelemetrySnapshot>[];
      for (final item in rawList) {
        if (item is! Map) continue;
        try {
          final ts = (item['capturedAtEpochMs'] as num?)?.toInt();
          final freshness = ts == null
              ? FreshnessState.stale
              : TelemetryIntervalValidator.classifyAge(nowMs - ts);
          out.add(
            parseSnapshotMap(
              item,
              freshness: freshness,
              forceCalibrationIneligible: true,
            ),
          );
        } catch (_) {
          // Skip malformed background entry without crashing foreground resume.
        }
      }
      out.sort((a, b) => a.capturedAtEpochMs.compareTo(b.capturedAtEpochMs));
      return out;
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  @override
  Future<ExportExecutionResult> exportSanitizedFile({
    required String fileName,
    required String mimeType,
    required String content,
    required ExportMode mode,
  }) async {
    try {
      final raw = await _actionsChannel
          .invokeMapMethod<Object?, Object?>('exportEvidenceFile', {
            'fileName': fileName,
            'mimeType': mimeType,
            'content': content,
            'mode': mode.channelValue,
          });
      final statusCode = raw?['status'] as String?;
      final msg = raw?['message'] as String?;
      final status = switch (statusCode) {
        'EXPORT_SAVED' => ExportStatus.saved,
        'EXPORT_SHARED' => ExportStatus.shared,
        'EXPORT_CANCELED' => ExportStatus.canceled,
        'INTENT_NOT_RESOLVED' => ExportStatus.unavailable,
        _ => ExportStatus.failed,
      };
      return ExportExecutionResult(
        status: status,
        message: msg ?? 'Export status: ${status.code}',
        fileName: raw?['fileName'] as String? ?? fileName,
      );
    } on PlatformException catch (e) {
      if (e.code == 'INTENT_NOT_RESOLVED') {
        return ExportExecutionResult(
          status: ExportStatus.unavailable,
          message:
              e.message ?? 'File picker / Share intent unavailable on ROM.',
          fileName: fileName,
        );
      }
      return ExportExecutionResult(
        status: ExportStatus.failed,
        message: e.message ?? 'Export failed cleanly — local data unchanged.',
        fileName: fileName,
      );
    }
  }

  static DeviceCapabilityProfile parseCapabilityMap(Map<Object?, Object?> raw) {
    final conventionRaw =
        (raw['currentSignConvention'] as String?) ?? 'UNKNOWN';
    return DeviceCapabilityProfile(
      capabilityId: 1,
      coarseDeviceKey:
          (raw['coarseDeviceKey'] as String?) ?? 'UNKNOWN_ANDROID_DEVICE',
      supportsChargeCounter: (raw['supportsChargeCounter'] as bool?) ?? false,
      supportsCurrentNow: (raw['supportsCurrentNow'] as bool?) ?? false,
      supportsCurrentAverage: (raw['supportsCurrentAverage'] as bool?) ?? false,
      supportsEnergyCounter: (raw['supportsEnergyCounter'] as bool?) ?? false,
      supportsThermalStatus: (raw['supportsThermalStatus'] as bool?) ?? false,
      supportsCycleCount: (raw['supportsCycleCount'] as bool?) ?? false,
      supportsBatterySaverSettingsIntent:
          (raw['supportsBatterySaverSettingsIntent'] as bool?) ?? false,
      currentSignConvention: CurrentSignConvention.fromDb(conventionRaw),
      probedAtEpochMs: (raw['probedAtEpochMs'] as num?)?.toInt() ?? 0,
    );
  }

  static TelemetrySnapshot parseSnapshotMap(
    Map<Object?, Object?> raw, {
    FreshnessState freshness = FreshnessState.fresh,
    bool forceCalibrationIneligible = false,
  }) {
    final capturedTs = (raw['capturedAtEpochMs'] as num?)?.toInt();
    final elapsedMs = (raw['elapsedRealtimeMs'] as num?)?.toInt();
    if (capturedTs == null ||
        capturedTs < 0 ||
        elapsedMs == null ||
        elapsedMs < 0) {
      throw const FormatException(
        'Invalid or missing timestamp in telemetry snapshot map',
      );
    }

    final sourceStr = (raw['sourceType'] as String?) ?? 'LIVE_DEVICE';
    final source = TelemetrySource.fromDb(sourceStr);
    final chargeStr = (raw['chargeState'] as String?) ?? 'unknown';
    final plugStr = (raw['plugSource'] as String?) ?? 'unknown';
    final thermalStr = (raw['thermalSeverity'] as String?) ?? 'unavailable';
    final healthStr = (raw['batteryHealthCat'] as String?) ?? 'unknown';
    final netStr = (raw['networkTransport'] as String?) ?? 'unavailable';

    return TelemetrySnapshot.fromRawPlatform(
      snapshotId:
          (raw['snapshotId'] as String?) ??
          'live_${DateTime.now().millisecondsSinceEpoch}',
      sourceType: source,
      capturedAtEpochMs: capturedTs,
      elapsedRealtimeMs: elapsedMs,
      freshnessState: freshness,
      rawCapacityPct: (raw['rawCapacityPct'] as num?)?.toInt(),
      extraLevel: (raw['extraLevel'] as num?)?.toInt(),
      extraScale: (raw['extraScale'] as num?)?.toInt(),
      chargeState: ChargeState.fromDb(chargeStr),
      plugSource: PlugSource.fromDb(plugStr),
      rawVoltageMv: (raw['rawVoltageMv'] as num?)?.toInt(),
      rawTemperatureC: (raw['rawTemperatureC'] as num?)?.toDouble(),
      rawChargeCounterUah: (raw['rawChargeCounterUah'] as num?)?.toInt(),
      rawCurrentNowUa: (raw['rawCurrentNowUa'] as num?)?.toInt(),
      rawCurrentAvgUa: (raw['rawCurrentAvgUa'] as num?)?.toInt(),
      rawEnergyCounterNwh: (raw['rawEnergyCounterNwh'] as num?)?.toInt(),
      thermalSeverity: ThermalSeverity.fromDb(thermalStr),
      thermalUnavailableReason: raw['thermalUnavailableReason'] as String?,
      batteryHealthCat: HealthCategory.fromDb(healthStr),
      rawCycleCount: (raw['rawCycleCount'] as num?)?.toInt(),
      cycleUnavailableReason: raw['cycleUnavailableReason'] as String?,
      isOsPowerSaveMode: raw['isOsPowerSaveMode'] as bool?,
      networkTransport: NetTransport.fromDb(netStr),
      networkUnavailableReason: raw['networkUnavailableReason'] as String?,
      isEmulator: (raw['isEmulator'] as bool?) ?? false,
      forceCalibrationIneligible: forceCalibrationIneligible,
    );
  }

  static BackgroundCheckInMeta parseBackgroundMetaMap(
    Map<Object?, Object?> raw,
  ) {
    return BackgroundCheckInMeta(
      isScheduled: (raw['isScheduled'] as bool?) ?? false,
      requiresCharging: (raw['requiresCharging'] as bool?) ?? false,
      runCount: (raw['runCount'] as num?)?.toInt() ?? 0,
      lastRunEpochMs: (raw['lastRunEpochMs'] as num?)?.toInt(),
      lastSocPct: (raw['lastSocPct'] as num?)?.toInt(),
      lastPlugSource: raw['lastPlugSource'] as String?,
    );
  }

  static ActionExecutionResult mapPlatformException(
    PlatformException e, {
    SettingsTarget? target,
  }) {
    if (e.code == 'INTENT_NOT_RESOLVED') {
      final details = e.details;
      String? guide = target?.manualFallbackGuide;
      if (details is Map && details['fallback'] is String) {
        guide = details['fallback'] as String;
      }
      return ActionExecutionResult(
        status: ActionExecutionStatus.intentNotResolved,
        target: target?.channelValue,
        fallbackGuide: guide,
        message: e.message,
      );
    }
    if (e.code == 'INVALID_CHANNEL_ARGUMENT') {
      return ActionExecutionResult(
        status: ActionExecutionStatus.rejectedInvalidArgument,
        target: target?.channelValue,
        message: e.message,
      );
    }
    return ActionExecutionResult(
      status: ActionExecutionStatus.rejectedByOs,
      target: target?.channelValue,
      message: e.message,
    );
  }
}
