import '../forecast/forecast_engine.dart';
import '../forecast/forecast_models.dart';
import '../forecast/workload_catalog.dart';
import '../models/calibration_profile.dart';
import '../models/device_capability_profile.dart';
import '../models/mission_plan.dart';
import '../models/provenance.dart';
import '../models/telemetry_snapshot.dart';
import 'what_if_models.dart';

/// Deterministic counterfactual mission simulator (`WF-07`).
///
/// Always forks an immutable scenario copy of [MissionPlan], runs
/// [ForecastEngine] with an identical starting [TelemetrySnapshot], stable
/// deterministic seed, and [forceSimulatedProvenance: true] so simulated
/// counterfactuals can never enter calibration or measured history.
abstract final class WhatIfSimulator {
  static WhatIfScenarioResult forkAndSimulate({
    required MissionPlan originalPlan,
    required MissionForecastResult originalForecast,
    required TelemetrySnapshot startSnapshot,
    required DeviceCapabilityProfile capabilities,
    required CalibrationProfile calibration,
    required List<TelemetrySnapshot> trailingSamples,
    required WhatIfScenarioConfig config,
    bool protectCriticalSegments = true,
  }) {
    final List<String> changedParams = <String>[];
    final List<String> preservedCritical = <String>[];
    final List<String> modifiedTasks = <String>[];

    final List<MissionSegment> forkedSegments = <MissionSegment>[];
    final netOverride = config.signalAssumption.toNetworkTier();
    final SignalQuality? sigOverride = config.signalAssumption
        .toSignalOverride();

    bool videoSteppedDownAny = false;
    bool brightnessCappedAny = false;
    bool offlinePrepAny = false;
    bool deferredAny = false;

    for (final seg in originalPlan.segments) {
      final bool isCritical = seg.priority == SegmentPriority.critical;
      MissionSegment updated = seg;

      // 1. Defer Deferrable active tasks until after next charge.
      if (config.deferDeferrableTasks &&
          seg.priority == SegmentPriority.deferrable &&
          seg.taskType != MissionTaskType.standby) {
        updated = updated.copyWith(
          taskType: MissionTaskType.standby,
          brightnessTier: BrightnessTier.low,
          cameraTier: CameraTier.none,
          networkSignalTier: NetworkSignalTier.offline,
        );
        deferredAny = true;
        modifiedTasks.add(
          '${seg.taskType.label} (${seg.durationMin}m) -> Standby/Defer',
        );
        forkedSegments.add(updated);
        continue;
      }

      // 2. Step down 4K Video -> 1080p (Critical protected when flag true).
      if (config.stepDownVideo4kTo1080p &&
          seg.cameraTier == CameraTier.video4k &&
          (!protectCriticalSegments || !isCritical)) {
        updated = updated.copyWith(cameraTier: CameraTier.video1080p);
        videoSteppedDownAny = true;
        modifiedTasks.add('${seg.taskType.label}: 4K -> 1080p');
      }

      // 3. Cap Brightness High -> Medium (Critical protected when flag true).
      if (config.capBrightnessToMedium &&
          seg.brightnessTier == BrightnessTier.high &&
          seg.taskType != MissionTaskType.standby &&
          (!protectCriticalSegments || !isCritical)) {
        updated = updated.copyWith(brightnessTier: BrightnessTier.medium);
        brightnessCappedAny = true;
        modifiedTasks.add('${seg.taskType.label}: Brightness High -> Medium');
      }

      // 4. Prepare offline maps / Wi-Fi sync deferral (keeps core GPS/UI active).
      if (config.prepareOfflineContentOnWifi &&
          _isCellularTier(updated.networkSignalTier) &&
          updated.taskType != MissionTaskType.voiceAudio &&
          (!protectCriticalSegments ||
              updated.taskType == MissionTaskType.navigation ||
              !isCritical)) {
        updated = updated.copyWith(
          networkSignalTier: NetworkSignalTier.offline,
        );
        offlinePrepAny = true;
        modifiedTasks.add(
          '${seg.taskType.label}: Cellular -> Offline/Pre-cached',
        );
      }

      // 5. Explicit Signal Sensitivity Axis (`SIMULATED` what-if assumption).
      if (netOverride != null &&
          updated.networkSignalTier != NetworkSignalTier.offline &&
          updated.taskType != MissionTaskType.standby) {
        updated = updated.copyWith(networkSignalTier: netOverride);
      }

      if (isCritical && updated == seg) {
        preservedCritical.add('${seg.taskType.label} (${seg.durationMin}m)');
      } else if (isCritical &&
          config.prepareOfflineContentOnWifi &&
          seg.networkSignalTier != updated.networkSignalTier &&
          seg.taskType == MissionTaskType.navigation) {
        preservedCritical.add(
          '${seg.taskType.label} (${seg.durationMin}m GPS route active, offline maps)',
        );
      }

      forkedSegments.add(updated);
    }

    if (videoSteppedDownAny) changedParams.add('video_4k_to_1080p');
    if (brightnessCappedAny) changedParams.add('brightness_high_to_medium');
    if (offlinePrepAny) changedParams.add('offline_maps_wifi_prep');
    if (deferredAny) changedParams.add('defer_deferrable_tasks');
    if (config.signalAssumption != WhatIfSignalAssumption.keepOriginal) {
      changedParams.add('signal_${config.signalAssumption.name}');
    }

    final MissionPlan scenarioPlan = MissionPlan(
      missionId: originalPlan.missionId,
      title: '${originalPlan.title} (What-If)',
      isPreset: originalPlan.isPreset,
      presetCode: originalPlan.presetCode,
      horizonMin: originalPlan.horizonMin,
      nextChargeEpochMs: originalPlan.nextChargeEpochMs,
      reserveSocPct: originalPlan.reserveSocPct,
      createdAtEpochMs: originalPlan.createdAtEpochMs,
      updatedAtEpochMs: originalPlan.updatedAtEpochMs,
      isDeleted: originalPlan.isDeleted,
      segments: forkedSegments,
    );

    final int scenarioSeed = originalForecast.seed;
    final String scenarioId = _deriveScenarioId(
      originalMissionId: originalPlan.missionId,
      deterministicKey: config.deterministicKey,
    );

    final MissionForecastResult scenarioForecast = ForecastEngine.run(
      runId: 'sim_$scenarioId',
      currentSnapshot: startSnapshot,
      capabilities: capabilities,
      missionPlan: scenarioPlan,
      calibration: calibration,
      trailingSamples: trailingSamples,
      seed: scenarioSeed,
      signalOverride: sigOverride,
      simulatedBaselineRateOverridePctPerHr:
          originalForecast.baselineProjection.ratePctPerHr,
      forceSimulatedProvenance: true,
    );

    return WhatIfScenarioResult(
      scenarioId: scenarioId,
      originalMissionId: originalPlan.missionId,
      seed: scenarioSeed,
      provenance: ProvenanceKind.simulated,
      config: config,
      changedParameters: List<String>.unmodifiable(changedParams),
      preservedCriticalTasks: List<String>.unmodifiable(preservedCritical),
      modifiedTaskSummaries: List<String>.unmodifiable(modifiedTasks),
      scenarioPlan: scenarioPlan,
      originalForecast: originalForecast,
      scenarioForecast: scenarioForecast,
    );
  }

  static bool _isCellularTier(NetworkSignalTier tier) {
    return tier == NetworkSignalTier.fourGGood ||
        tier == NetworkSignalTier.fiveGGood ||
        tier == NetworkSignalTier.cellularWeak;
  }

  static String _deriveScenarioId({
    required String originalMissionId,
    required String deterministicKey,
  }) {
    int hash = 2166136261;
    for (final unit in '$originalMissionId|$deterministicKey'.codeUnits) {
      hash ^= unit;
      hash = (hash * 16777619) & 0x7fffffff;
    }
    return 'sc_${hash.toRadixString(16)}';
  }
}
