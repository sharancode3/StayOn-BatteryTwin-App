import '../forecast/forecast_engine.dart';
import '../forecast/forecast_models.dart';
import '../models/calibration_profile.dart';
import '../models/device_capability_profile.dart';
import '../models/mission_plan.dart';
import '../models/provenance.dart';
import '../models/telemetry_snapshot.dart';

enum ReplayScenarioId {
  navCamera4k90m('nav_camera_4k_90m', '90-min Navigation + Camera + 4K Video'),
  commuteWeak5gTransition(
    'commute_weak_5g_75m',
    'Commute + Weak 5G Transition',
  ),
  coldStartMissingFuelGauge(
    'cold_start_no_gauge_60m',
    'Cold-Start Missing Fuel Gauge',
  );

  const ReplayScenarioId(this.id, this.title);
  final String id;
  final String title;
}

class ReplayScenarioFixture {
  const ReplayScenarioFixture({
    required this.scenarioId,
    required this.seed,
    required this.startSnapshot,
    required this.capabilities,
    required this.calibration,
    required this.missionPlan,
    this.simulatedBaselineRatePctPerHr,
  });

  final ReplayScenarioId scenarioId;
  final int seed;
  final TelemetrySnapshot startSnapshot;
  final DeviceCapabilityProfile capabilities;
  final CalibrationProfile calibration;
  final MissionPlan missionPlan;
  final double? simulatedBaselineRatePctPerHr;
}

/// Pure deterministic replay provider bundling the three TRD scenarios (`03-TRD.md` §8).
///
/// All emitted snapshots carry `TelemetrySource.replayScenario`,
/// `ProvenanceKind.simulated`, and `isCalibrationEligible = false`, making it
/// structurally impossible for replay traces to mutate live calibration.
abstract final class DeterministicReplayProvider {
  static const int _baseReplayEpochMs = 1796472600000;

  static List<ReplayScenarioId> get allScenarioIds => ReplayScenarioId.values;

  static ReplayScenarioFixture loadFixture(ReplayScenarioId id) {
    return switch (id) {
      ReplayScenarioId.navCamera4k90m => _navCamera4kFixture(),
      ReplayScenarioId.commuteWeak5gTransition => _commuteWeak5gFixture(),
      ReplayScenarioId.coldStartMissingFuelGauge =>
        _coldStartMissingGaugeFixture(),
    };
  }

  static MissionForecastResult runScenario(ReplayScenarioId id) {
    final fixture = loadFixture(id);
    return ForecastEngine.run(
      runId: 'replay_${fixture.scenarioId.id}',
      currentSnapshot: fixture.startSnapshot,
      capabilities: fixture.capabilities,
      missionPlan: fixture.missionPlan,
      calibration: fixture.calibration,
      trailingSamples: const [],
      seed: fixture.seed,
      simulatedBaselineRateOverridePctPerHr:
          fixture.simulatedBaselineRatePctPerHr,
    );
  }

  static ReplayScenarioFixture _navCamera4kFixture() {
    const missionId = 'm_preset_90m_nav_cam';
    return ReplayScenarioFixture(
      scenarioId: ReplayScenarioId.navCamera4k90m,
      seed: 109042,
      startSnapshot: TelemetrySnapshot.fromRawPlatform(
        snapshotId: 's_sim_preset90_00',
        sourceType: TelemetrySource.replayScenario,
        capturedAtEpochMs: _baseReplayEpochMs,
        elapsedRealtimeMs: 0,
        freshnessState: FreshnessState.fresh,
        rawCapacityPct: 38,
        chargeState: ChargeState.discharging,
        plugSource: PlugSource.unplugged,
        rawVoltageMv: 3780,
        rawTemperatureC: 33.5,
        thermalSeverity: ThermalSeverity.light,
        batteryHealthCat: HealthCategory.good,
        isOsPowerSaveMode: false,
        networkTransport: NetTransport.cellular,
      ),
      capabilities: DeviceCapabilityProfile(
        coarseDeviceKey: 'Replay_Midrange_5G_API35',
        supportsChargeCounter: true,
        supportsCurrentNow: false,
        supportsCurrentAverage: false,
        supportsEnergyCounter: false,
        supportsThermalStatus: true,
        supportsCycleCount: false,
        currentSignConvention: CurrentSignConvention.unknown,
        probedAtEpochMs: _baseReplayEpochMs,
      ),
      calibration: CalibrationProfile.initial(
        coarseDeviceKey: 'Replay_Midrange_5G_API35',
        updatedAtEpochMs: _baseReplayEpochMs,
      ),
      simulatedBaselineRatePctPerHr: 6.5,
      missionPlan: MissionPlan(
        missionId: missionId,
        title: ReplayScenarioId.navCamera4k90m.title,
        isPreset: true,
        presetCode: 'NAV_CAM_4K_90',
        horizonMin: 90,
        reserveSocPct: 15,
        createdAtEpochMs: _baseReplayEpochMs,
        updatedAtEpochMs: _baseReplayEpochMs,
        segments: [
          MissionSegment(
            segmentId: 'seg_sim90_0',
            missionId: missionId,
            seqOrder: 0,
            taskType: MissionTaskType.navigation,
            durationMin: 45,
            priority: SegmentPriority.critical,
            brightnessTier: BrightnessTier.high,
            networkSignalTier: NetworkSignalTier.cellularWeak,
            cameraTier: CameraTier.none,
            thermalAssumption: ThermalAssumption.warmOutdoor,
          ),
          MissionSegment(
            segmentId: 'seg_sim90_1',
            missionId: missionId,
            seqOrder: 1,
            taskType: MissionTaskType.cameraVideo,
            durationMin: 30,
            priority: SegmentPriority.normal,
            brightnessTier: BrightnessTier.high,
            networkSignalTier: NetworkSignalTier.fiveGGood,
            cameraTier: CameraTier.video4k,
            thermalAssumption: ThermalAssumption.hotThrottling,
          ),
          MissionSegment(
            segmentId: 'seg_sim90_2',
            missionId: missionId,
            seqOrder: 2,
            taskType: MissionTaskType.socialBrowsing,
            durationMin: 15,
            priority: SegmentPriority.deferrable,
            brightnessTier: BrightnessTier.low,
            networkSignalTier: NetworkSignalTier.cellularWeak,
            cameraTier: CameraTier.none,
            thermalAssumption: ThermalAssumption.coolNormal,
          ),
        ],
      ),
    );
  }

  static ReplayScenarioFixture _commuteWeak5gFixture() {
    const missionId = 'm_preset_commute_weak5g';
    return ReplayScenarioFixture(
      scenarioId: ReplayScenarioId.commuteWeak5gTransition,
      seed: 207519,
      startSnapshot: TelemetrySnapshot.fromRawPlatform(
        snapshotId: 's_sim_commute_00',
        sourceType: TelemetrySource.replayScenario,
        capturedAtEpochMs: _baseReplayEpochMs,
        elapsedRealtimeMs: 0,
        freshnessState: FreshnessState.fresh,
        rawCapacityPct: 54,
        chargeState: ChargeState.discharging,
        plugSource: PlugSource.unplugged,
        rawVoltageMv: 3840,
        rawTemperatureC: 31.0,
        thermalSeverity: ThermalSeverity.none,
        batteryHealthCat: HealthCategory.good,
        isOsPowerSaveMode: false,
        networkTransport: NetTransport.cellular,
      ),
      capabilities: DeviceCapabilityProfile(
        coarseDeviceKey: 'Replay_5G_Commuter_API35',
        supportsChargeCounter: true,
        supportsCurrentNow: true,
        supportsCurrentAverage: true,
        supportsEnergyCounter: false,
        supportsThermalStatus: true,
        supportsCycleCount: true,
        currentSignConvention: CurrentSignConvention.negativeIsDischarge,
        probedAtEpochMs: _baseReplayEpochMs,
      ),
      calibration: CalibrationProfile(
        coarseDeviceKey: 'Replay_5G_Commuter_API35',
        alphaDev: 1.05,
        sampleCountN: 3,
        lastUpdatedEpochMs: _baseReplayEpochMs,
      ),
      simulatedBaselineRatePctPerHr: 7.2,
      missionPlan: MissionPlan(
        missionId: missionId,
        title: ReplayScenarioId.commuteWeak5gTransition.title,
        isPreset: true,
        presetCode: 'COMMUTE_WEAK_5G',
        horizonMin: 75,
        reserveSocPct: 20,
        createdAtEpochMs: _baseReplayEpochMs,
        updatedAtEpochMs: _baseReplayEpochMs,
        segments: [
          MissionSegment(
            segmentId: 'seg_sim_c0',
            missionId: missionId,
            seqOrder: 0,
            taskType: MissionTaskType.voiceAudio,
            durationMin: 25,
            priority: SegmentPriority.normal,
            brightnessTier: BrightnessTier.low,
            networkSignalTier: NetworkSignalTier.wifiGood,
            cameraTier: CameraTier.none,
            thermalAssumption: ThermalAssumption.coolNormal,
          ),
          MissionSegment(
            segmentId: 'seg_sim_c1',
            missionId: missionId,
            seqOrder: 1,
            taskType: MissionTaskType.navigation,
            durationMin: 30,
            priority: SegmentPriority.critical,
            brightnessTier: BrightnessTier.medium,
            networkSignalTier: NetworkSignalTier.cellularWeak,
            cameraTier: CameraTier.none,
            thermalAssumption: ThermalAssumption.warmOutdoor,
          ),
          MissionSegment(
            segmentId: 'seg_sim_c2',
            missionId: missionId,
            seqOrder: 2,
            taskType: MissionTaskType.socialBrowsing,
            durationMin: 20,
            priority: SegmentPriority.deferrable,
            brightnessTier: BrightnessTier.medium,
            networkSignalTier: NetworkSignalTier.fiveGGood,
            cameraTier: CameraTier.none,
            thermalAssumption: ThermalAssumption.coolNormal,
          ),
        ],
      ),
    );
  }

  static ReplayScenarioFixture _coldStartMissingGaugeFixture() {
    const missionId = 'm_preset_cold_pct_only';
    return ReplayScenarioFixture(
      scenarioId: ReplayScenarioId.coldStartMissingFuelGauge,
      seed: 306011,
      startSnapshot: TelemetrySnapshot.fromRawPlatform(
        snapshotId: 's_sim_cold_00',
        sourceType: TelemetrySource.replayScenario,
        capturedAtEpochMs: _baseReplayEpochMs,
        elapsedRealtimeMs: 0,
        freshnessState: FreshnessState.fresh,
        rawCapacityPct: 45,
        chargeState: ChargeState.discharging,
        plugSource: PlugSource.unplugged,
        rawVoltageMv: 3800,
        rawTemperatureC: 29.0,
        thermalSeverity: ThermalSeverity.unavailable,
        batteryHealthCat: HealthCategory.good,
        isOsPowerSaveMode: false,
        networkTransport: NetTransport.cellular,
      ),
      capabilities: DeviceCapabilityProfile.unprobed(
        coarseDeviceKey: 'Replay_PctOnly_API28',
        probedAtEpochMs: _baseReplayEpochMs,
      ),
      calibration: CalibrationProfile.initial(
        coarseDeviceKey: 'Replay_PctOnly_API28',
        updatedAtEpochMs: _baseReplayEpochMs,
      ),
      simulatedBaselineRatePctPerHr: null,
      missionPlan: MissionPlan(
        missionId: missionId,
        title: ReplayScenarioId.coldStartMissingFuelGauge.title,
        isPreset: true,
        presetCode: 'COLD_START_NO_GAUGE',
        horizonMin: 60,
        reserveSocPct: 15,
        createdAtEpochMs: _baseReplayEpochMs,
        updatedAtEpochMs: _baseReplayEpochMs,
        segments: [
          MissionSegment(
            segmentId: 'seg_sim_g0',
            missionId: missionId,
            seqOrder: 0,
            taskType: MissionTaskType.navigation,
            durationMin: 30,
            priority: SegmentPriority.critical,
            brightnessTier: BrightnessTier.medium,
            networkSignalTier: NetworkSignalTier.fourGGood,
            cameraTier: CameraTier.none,
            thermalAssumption: ThermalAssumption.coolNormal,
          ),
          MissionSegment(
            segmentId: 'seg_sim_g1',
            missionId: missionId,
            seqOrder: 1,
            taskType: MissionTaskType.streaming,
            durationMin: 30,
            priority: SegmentPriority.deferrable,
            brightnessTier: BrightnessTier.medium,
            networkSignalTier: NetworkSignalTier.fourGGood,
            cameraTier: CameraTier.none,
            thermalAssumption: ThermalAssumption.coolNormal,
          ),
        ],
      ),
    );
  }
}
