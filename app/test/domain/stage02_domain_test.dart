import 'package:flutter_test/flutter_test.dart';
import 'package:stay_on/domain/models/calibration_profile.dart';
import 'package:stay_on/domain/models/forecast_run.dart';
import 'package:stay_on/domain/models/mission_plan.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/provenanced_value.dart';
import 'package:stay_on/domain/models/recommendation_decision.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/validators/telemetry_interval_validator.dart';

void main() {
  group('ProvenancedValue invariants', () {
    test('rejects fabricated numeric value when provenance is unavailable', () {
      expect(
        () => ProvenancedValue<int>(
          value: 0,
          unit: DomainUnits.microamps,
          provenance: ProvenanceKind.unavailable,
          confidence: ConfidenceBand.uncalibrated,
          sampledAtEpochMs: 1000,
          freshness: FreshnessState.stale,
          unavailableReason: 'OEM returned 0',
        ),
        throwsArgumentError,
      );
    });

    test('rejects unapproved unit names', () {
      expect(
        () => ProvenancedValue<double>.measured(
          value: 3.7,
          unit: 'volts_raw',
          sampledAtEpochMs: 1000,
        ),
        throwsArgumentError,
      );
    });
  });

  group('TelemetrySnapshot sentinel normalization', () {
    test('normalizes Android sentinels to Unavailable without zero fill', () {
      final snap = TelemetrySnapshot.fromRawPlatform(
        snapshotId: 's_live_1',
        sourceType: TelemetrySource.liveDevice,
        capturedAtEpochMs: 1796472600000,
        elapsedRealtimeMs: 500000,
        freshnessState: FreshnessState.fresh,
        rawCapacityPct: 42,
        chargeState: ChargeState.discharging,
        plugSource: PlugSource.unplugged,
        rawVoltageMv: 3820,
        rawTemperatureC: 33.4,
        rawChargeCounterUah: TelemetrySnapshot.int32MinValue,
        rawCurrentNowUa: 0,
        rawCurrentAvgUa: TelemetrySnapshot.int32MinValue,
        rawEnergyCounterNwh: 0,
        thermalSeverity: ThermalSeverity.unavailable,
        batteryHealthCat: HealthCategory.good,
        rawCycleCount: -1,
        isOsPowerSaveMode: false,
        networkTransport: NetTransport.cellular,
      );

      expect(snap.socPct.value, 42);
      expect(snap.socPct.provenance, ProvenanceKind.measuredOsApi);
      expect(snap.chargeCounterUah.isAvailable, isFalse);
      expect(snap.chargeCounterUah.value, isNull);
      expect(snap.currentNowUa.isAvailable, isFalse);
      expect(snap.currentAvgUa.isAvailable, isFalse);
      expect(snap.energyCounterNwh.isAvailable, isFalse);
      expect(snap.cycleCount.isAvailable, isFalse);
      expect(snap.thermalSeverity.isAvailable, isFalse);
      expect(snap.isCalibrationEligible, isTrue);
    });

    test(
      'preserves legitimate 0% SOC and forces replay provenance to simulated',
      () {
        final liveZero = TelemetrySnapshot.fromRawPlatform(
          snapshotId: 's_live_zero',
          sourceType: TelemetrySource.liveDevice,
          capturedAtEpochMs: 1796472600000,
          elapsedRealtimeMs: 500000,
          freshnessState: FreshnessState.fresh,
          rawCapacityPct: 0,
          chargeState: ChargeState.discharging,
          plugSource: PlugSource.unplugged,
          isOsPowerSaveMode: true,
          networkTransport: NetTransport.none,
        );
        expect(liveZero.socPct.isAvailable, isTrue);
        expect(liveZero.socPct.value, 0);

        final replay = TelemetrySnapshot.fromRawPlatform(
          snapshotId: 's_sim_01',
          sourceType: TelemetrySource.replayScenario,
          capturedAtEpochMs: 1796472600000,
          elapsedRealtimeMs: 0,
          freshnessState: FreshnessState.fresh,
          rawCapacityPct: 38,
          chargeState: ChargeState.discharging,
          plugSource: PlugSource.unplugged,
          rawChargeCounterUah: 1800000,
          isOsPowerSaveMode: false,
          networkTransport: NetTransport.wifi,
        );
        expect(replay.provenanceDefault, ProvenanceKind.simulated);
        expect(replay.socPct.provenance, ProvenanceKind.simulated);
        expect(replay.isCalibrationEligible, isFalse);
      },
    );

    test('suppresses emulator nominal 0.0 C while preserving real 0.0 C', () {
      final avd = TelemetrySnapshot.fromRawPlatform(
        snapshotId: 's_avd',
        sourceType: TelemetrySource.liveDevice,
        capturedAtEpochMs: 1000,
        elapsedRealtimeMs: 1000,
        freshnessState: FreshnessState.fresh,
        rawCapacityPct: 100,
        chargeState: ChargeState.full,
        plugSource: PlugSource.usb,
        rawTemperatureC: 0.0,
        isOsPowerSaveMode: false,
        networkTransport: NetTransport.wifi,
        isEmulator: true,
      );
      expect(avd.temperatureC.isAvailable, isFalse);

      final realCold = TelemetrySnapshot.fromRawPlatform(
        snapshotId: 's_cold',
        sourceType: TelemetrySource.liveDevice,
        capturedAtEpochMs: 1000,
        elapsedRealtimeMs: 1000,
        freshnessState: FreshnessState.fresh,
        rawCapacityPct: 50,
        chargeState: ChargeState.discharging,
        plugSource: PlugSource.unplugged,
        rawTemperatureC: 0.0,
        isOsPowerSaveMode: false,
        networkTransport: NetTransport.none,
        isEmulator: false,
      );
      expect(realCold.temperatureC.isAvailable, isTrue);
      expect(realCold.temperatureC.value, 0.0);
    });
  });

  group('TelemetryIntervalValidator discontinuities', () {
    TelemetrySnapshot makeLive({
      required String id,
      required int epochMs,
      required int monoMs,
      PlugSource plug = PlugSource.unplugged,
      ChargeState charge = ChargeState.discharging,
      FreshnessState fresh = FreshnessState.fresh,
      TelemetrySource source = TelemetrySource.liveDevice,
    }) {
      return TelemetrySnapshot.fromRawPlatform(
        snapshotId: id,
        sourceType: source,
        capturedAtEpochMs: epochMs,
        elapsedRealtimeMs: monoMs,
        freshnessState: fresh,
        rawCapacityPct: 60,
        chargeState: charge,
        plugSource: plug,
        isOsPowerSaveMode: false,
        networkTransport: NetTransport.wifi,
      );
    }

    test(
      'detects reboot, wall-clock jump, charging transition, stale, and replay mix',
      () {
        const t0 = 1700000000000;
        final a = makeLive(id: 'a', epochMs: t0, monoMs: 500000);

        final clean = makeLive(id: 'b', epochMs: t0 + 600000, monoMs: 1100000);
        expect(
          TelemetryIntervalValidator.validatePair(a, clean).isFreshForBaseline,
          isTrue,
        );

        final rebooted = makeLive(
          id: 'r',
          epochMs: t0 + 600000,
          monoMs: 100000,
        );
        expect(
          TelemetryIntervalValidator.validatePair(a, rebooted).rejectReason,
          IntervalRejectReason.rebootBreak,
        );

        final jumped = makeLive(
          id: 'j',
          epochMs: t0 + 600000,
          monoMs: 500000 + 600000 + 300000, // 5m drift
        );
        expect(
          TelemetryIntervalValidator.validatePair(a, jumped).rejectReason,
          IntervalRejectReason.wallClockJump,
        );

        final plugged = makeLive(
          id: 'p',
          epochMs: t0 + 600000,
          monoMs: 1100000,
          plug: PlugSource.usb,
          charge: ChargeState.charging,
        );
        expect(
          TelemetryIntervalValidator.validatePair(a, plugged).rejectReason,
          IntervalRejectReason.chargingBreak,
        );

        final staleGap = makeLive(
          id: 'st',
          epochMs: t0 + 40 * 60 * 1000,
          monoMs: 500000 + 40 * 60 * 1000,
          fresh: FreshnessState.stale,
        );
        expect(
          TelemetryIntervalValidator.validatePair(
            a,
            staleGap,
          ).isFreshForBaseline,
          isFalse,
        );
        expect(
          TelemetryIntervalValidator.validatePair(a, staleGap).rejectReason,
          IntervalRejectReason.staleGap,
        );

        final sim = makeLive(
          id: 'sim',
          epochMs: t0 + 600000,
          monoMs: 1100000,
          source: TelemetrySource.replayScenario,
        );
        expect(
          TelemetryIntervalValidator.validatePair(a, sim).rejectReason,
          IntervalRejectReason.simulatedOrMixedSource,
        );
      },
    );
  });

  group(
    'MissionPlan, CalibrationProfile, ForecastRun & Recommendation validation',
    () {
      test('enforces contiguous segment ordering and duration <= horizon', () {
        final seg1 = MissionSegment(
          segmentId: 'seg1',
          missionId: 'm1',
          seqOrder: 0,
          taskType: MissionTaskType.navigation,
          durationMin: 40,
          priority: SegmentPriority.critical,
          brightnessTier: BrightnessTier.high,
          networkSignalTier: NetworkSignalTier.fiveGGood,
          cameraTier: CameraTier.none,
          thermalAssumption: ThermalAssumption.warmOutdoor,
        );
        final seg2 = MissionSegment(
          segmentId: 'seg2',
          missionId: 'm1',
          seqOrder: 1,
          taskType: MissionTaskType.cameraVideo,
          durationMin: 20,
          priority: SegmentPriority.normal,
          brightnessTier: BrightnessTier.medium,
          networkSignalTier: NetworkSignalTier.wifiGood,
          cameraTier: CameraTier.video1080p,
          thermalAssumption: ThermalAssumption.coolNormal,
        );

        final plan = MissionPlan(
          missionId: 'm1',
          title: '90-min Nav + Camera',
          isPreset: true,
          presetCode: 'NAV_CAM_90',
          horizonMin: 90,
          reserveSocPct: 15,
          createdAtEpochMs: 1000,
          updatedAtEpochMs: 1000,
          segments: [seg2, seg1],
        );
        expect(plan.segments.first.seqOrder, 0);
        expect(plan.segments.last.seqOrder, 1);
        expect(plan.unallocatedHorizonMin, 30);

        final padded = plan.withStandbyPadding();
        expect(padded.segments.length, 3);
        expect(padded.segments.last.taskType, MissionTaskType.standby);
        expect(padded.totalSegmentDurationMin, 90);

        expect(
          () => MissionPlan(
            missionId: 'm1',
            title: 'Too long',
            isPreset: false,
            horizonMin: 45,
            createdAtEpochMs: 1000,
            updatedAtEpochMs: 1000,
            segments: [seg1, seg2],
          ),
          throwsArgumentError,
        );
      });

      test('enforces calibration bounds and forecast simulation isolation', () {
        expect(
          () => CalibrationProfile(
            coarseDeviceKey: 'Test_SDK35',
            alphaDev: 2.5,
            lastUpdatedEpochMs: 1000,
          ),
          throwsArgumentError,
        );

        expect(
          () => ForecastRun(
            runId: 'r1',
            missionId: 'm1',
            runKind: ForecastRunKind.deterministicReplay,
            isSimulated: true,
            provenance: ProvenanceKind.simulated,
            startSocPct: 38,
            baselineStatus: 'VALID_REPLAY',
            twinLowEndSoc: 4,
            twinBaseEndSoc: 9,
            twinHighEndSoc: 15,
            riskBand: RiskBand.atRisk,
            confidenceBand: ConfidenceBand.low,
            confidenceRationale: 'Replay',
            uncertaintyDrivers: const [],
            validationStatus: ValidationStatus.completedClean,
            createdAtEpochMs: 1000,
          ),
          throwsArgumentError,
        );

        expect(
          () => RecommendationDecision(
            decisionId: 'd1',
            forecastRunId: 'r1',
            actionCode: 'SELF_SAVER_ON',
            actionTier: ActionTier.directSelfControl,
            provenance: ProvenanceKind.measuredOsApi,
            tradeoffSummary: 'Polls every 60s',
            benefitDirection: 'Lower self overhead',
            deltaBaseSocSimulated: 4.5,
            decisionStatus: DecisionStatus.proposed,
          ),
          throwsArgumentError,
        );
      });
    },
  );
}
