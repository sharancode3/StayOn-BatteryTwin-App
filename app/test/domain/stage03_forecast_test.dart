import 'package:flutter_test/flutter_test.dart';
import 'package:stay_on/domain/forecast/baseline_predictor.dart';
import 'package:stay_on/domain/forecast/calibrator.dart';
import 'package:stay_on/domain/forecast/forecast_engine.dart';
import 'package:stay_on/domain/forecast/forecast_models.dart';
import 'package:stay_on/domain/forecast/model_constants.dart';
import 'package:stay_on/domain/forecast/uncertainty_sampler.dart';
import 'package:stay_on/domain/forecast/workload_catalog.dart';
import 'package:stay_on/domain/models/calibration_profile.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/mission_plan.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/replay/deterministic_replay_provider.dart';

void main() {
  const int t0 = 1796472600000;

  TelemetrySnapshot makeLive({
    required String id,
    required int epochMs,
    required int monoMs,
    required int soc,
    PlugSource plug = PlugSource.unplugged,
    ChargeState charge = ChargeState.discharging,
    FreshnessState fresh = FreshnessState.fresh,
    int? chargeCounterUah,
    int voltageMv = 3850,
    double tempC = 32.0,
    ThermalSeverity thermal = ThermalSeverity.light,
  }) {
    return TelemetrySnapshot.fromRawPlatform(
      snapshotId: id,
      sourceType: TelemetrySource.liveDevice,
      capturedAtEpochMs: epochMs,
      elapsedRealtimeMs: monoMs,
      freshnessState: fresh,
      rawCapacityPct: soc,
      chargeState: charge,
      plugSource: plug,
      rawVoltageMv: voltageMv,
      rawTemperatureC: tempC,
      rawChargeCounterUah: chargeCounterUah,
      thermalSeverity: thermal,
      batteryHealthCat: HealthCategory.good,
      isOsPowerSaveMode: false,
      networkTransport: NetTransport.wifi,
    );
  }

  DeviceCapabilityProfile makeCaps({bool withCounter = true}) {
    return DeviceCapabilityProfile(
      coarseDeviceKey: 'Test_Pixel_API35',
      supportsChargeCounter: withCounter,
      supportsCurrentNow: false,
      supportsCurrentAverage: false,
      supportsEnergyCounter: false,
      supportsThermalStatus: true,
      supportsCycleCount: false,
      currentSignConvention: CurrentSignConvention.unknown,
      probedAtEpochMs: t0,
    );
  }

  MissionPlan makePlan({
    String id = 'm_test',
    int horizonMin = 60,
    int reservePct = 15,
    MissionTaskType task = MissionTaskType.navigation,
    BrightnessTier bright = BrightnessTier.medium,
    NetworkSignalTier net = NetworkSignalTier.wifiGood,
    CameraTier cam = CameraTier.none,
  }) {
    return MissionPlan(
      missionId: id,
      title: 'Test Plan',
      isPreset: false,
      horizonMin: horizonMin,
      reserveSocPct: reservePct,
      createdAtEpochMs: t0,
      updatedAtEpochMs: t0,
      segments: [
        MissionSegment(
          segmentId: '${id}_s0',
          missionId: id,
          seqOrder: 0,
          taskType: task,
          durationMin: horizonMin,
          priority: SegmentPriority.critical,
          brightnessTier: bright,
          networkSignalTier: net,
          cameraTier: cam,
          thermalAssumption: ThermalAssumption.coolNormal,
        ),
      ],
    );
  }

  group('WorkloadCatalog priors and piecewise multipliers', () {
    test(
      'computes hand-verified subsystem mW and signal/thermal/lowSOC multipliers',
      () {
        final snapHot = makeLive(
          id: 's_hot',
          epochMs: t0,
          monoMs: 10000,
          soc: 15,
          tempC: 43.0,
          thermal: ThermalSeverity.severe,
        );
        final seg = MissionSegment(
          segmentId: 'seg_4k',
          missionId: 'm1',
          seqOrder: 0,
          taskType: MissionTaskType.cameraVideo,
          durationMin: 30,
          priority: SegmentPriority.normal,
          brightnessTier: BrightnessTier.high,
          networkSignalTier: NetworkSignalTier.cellularWeak,
          cameraTier: CameraTier.video4k,
          thermalAssumption: ThermalAssumption.coolNormal,
        );
        final p = WorkloadCatalog.segmentPower(segment: seg, snapshot: snapHot);
        // base=160, disp=1150, cpu=900, net=780*2.0=1560, loc=0, cam=2850 => 6620 mW
        expect(p.baseMw, 160.0);
        expect(p.displayMw, 1150.0);
        expect(p.cpuMw, 900.0);
        expect(p.networkMw, 1560.0);
        expect(p.locationMw, 0.0);
        expect(p.cameraMw, 2850.0);
        expect(p.unscaledSubsystemSumMw, 6620.0);
        expect(p.thermalMultiplier, BtHybridConstants.thermalSevereMult);

        // Moderate signal override 1.35x on 4G (520 * 1.35 = 702 mW)
        expect(
          WorkloadCatalog.networkPowerMw(
            MissionTaskType.streaming,
            NetworkSignalTier.fourGGood,
            signalOverride: SignalQuality.moderate,
          ),
          closeTo(702.0, 1e-6),
        );

        // Low-SOC applies ONLY when SOC < 20% and nominal power > 3000 mW.
        expect(
          WorkloadCatalog.lowSocMultiplier(
            currentSocPct: 10.0,
            nominalPowerMw: 2900.0,
          ),
          1.0,
        );
        expect(
          WorkloadCatalog.lowSocMultiplier(
            currentSocPct: 10.0,
            nominalPowerMw: 4500.0,
          ),
          closeTo(1.15, 1e-6),
        );
        expect(
          WorkloadCatalog.lowSocMultiplier(
            currentSocPct: 0.0,
            nominalPowerMw: 4500.0,
          ),
          closeTo(1.30, 1e-6),
        );
      },
    );
  });

  group('Stage 0 BaselinePredictor', () {
    test(
      'returns INSUFFICIENT_DATA on charging, replay, stale, or short/0-delta inputs',
      () {
        final caps = makeCaps();
        final cal = CalibrationProfile.initial();

        final chargingSnap = makeLive(
          id: 'chg',
          epochMs: t0,
          monoMs: 100000,
          soc: 50,
          plug: PlugSource.ac,
          charge: ChargeState.charging,
        );
        expect(
          BaselinePredictor.predict(
            currentSnapshot: chargingSnap,
            trailingSamples: [chargingSnap],
            capabilities: caps,
            calibration: cal,
            horizonMin: 60,
          ).status,
          BaselineStatus.insufficientData,
        );

        final replaySnap = DeterministicReplayProvider.loadFixture(
          ReplayScenarioId.navCamera4k90m,
        ).startSnapshot;
        expect(
          BaselinePredictor.predict(
            currentSnapshot: replaySnap,
            trailingSamples: [replaySnap],
            capabilities: caps,
            calibration: cal,
            horizonMin: 60,
          ).status,
          BaselineStatus.insufficientData,
        );

        // %-only hardware with 12m window but 0% drop -> insufficient
        final capsPct = makeCaps(withCounter: false);
        final p0 = makeLive(id: 'p0', epochMs: t0, monoMs: 100000, soc: 60);
        final p1 = makeLive(
          id: 'p1',
          epochMs: t0 + 12 * 60 * 1000,
          monoMs: 100000 + 12 * 60 * 1000,
          soc: 60,
        );
        expect(
          BaselinePredictor.predict(
            currentSnapshot: p1,
            trailingSamples: [p0, p1],
            capabilities: capsPct,
            calibration: cal,
            horizonMin: 60,
          ).status,
          BaselineStatus.insufficientData,
        );
      },
    );

    test(
      'computes EWMA rate with CHARGE_COUNTER and downgrades %-only fallback',
      () {
        final cal = CalibrationProfile.initial(); // effectiveEnergyMwh = 18000
        // 3 samples spaced 10 min each; interval 1 drops 180 mAh (@3.85V = 693 mWh -> 3.85% -> 23.1%/h)
        // interval 2 drops 90 mAh (@3.85V = 346.5 mWh -> 1.925% -> 11.55%/h)
        // EWMA lambda 0.30: 0.3*11.55 + 0.7*23.1 = 19.635%/h
        final s0 = makeLive(
          id: 's0',
          epochMs: t0,
          monoMs: 100000,
          soc: 80,
          chargeCounterUah: 3000000,
        );
        final s1 = makeLive(
          id: 's1',
          epochMs: t0 + 10 * 60000,
          monoMs: 100000 + 10 * 60000,
          soc: 76,
          chargeCounterUah: 2820000,
        );
        final s2 = makeLive(
          id: 's2',
          epochMs: t0 + 20 * 60000,
          monoMs: 100000 + 20 * 60000,
          soc: 74,
          chargeCounterUah: 2730000,
        );

        final res = BaselinePredictor.predict(
          currentSnapshot: s2,
          trailingSamples: [s0, s1, s2],
          capabilities: makeCaps(withCounter: true),
          calibration: cal,
          horizonMin: 60,
        );
        expect(res.status, BaselineStatus.valid);
        expect(res.ratePctPerHr!, closeTo(19.635, 0.05));
        expect(res.provenance, ProvenanceKind.modelEstimate);

        final resPct = BaselinePredictor.predict(
          currentSnapshot: s2,
          trailingSamples: [s0, s2],
          capabilities: makeCaps(withCounter: false),
          calibration: cal,
          horizonMin: 60,
        );
        expect(resPct.status, BaselineStatus.lowConfidencePctOnly);
        expect(resPct.confidence, ConfidenceBand.low);
      },
    );
  });

  group('Stage 2 Calibrator eligibility and EWMA transition', () {
    test('rejects every invalid gate with exact skip code', () {
      final caps = makeCaps(withCounter: true);
      final capsPct = makeCaps(withCounter: false);
      final cal = CalibrationProfile.initial();

      final e1 = makeLive(
        id: 'e1',
        epochMs: t0,
        monoMs: 100000,
        soc: 60,
        chargeCounterUah: 2500000,
      );

      // 1. Replay rejected
      final replay = DeterministicReplayProvider.loadFixture(
        ReplayScenarioId.navCamera4k90m,
      ).startSnapshot;
      expect(
        Calibrator.evaluateAndUpdate(
          earlier: replay,
          later: e1,
          currentProfile: cal,
          capabilities: caps,
          modeledDeltaSocPct: 5.0,
        ).skipReason,
        CalibrationSkipReason.simulatedOrMixedSource,
      );

      // 2. Charging break
      final chg = makeLive(
        id: 'c',
        epochMs: t0 + 20 * 60000,
        monoMs: 100000 + 20 * 60000,
        soc: 70,
        plug: PlugSource.usb,
        charge: ChargeState.charging,
      );
      expect(
        Calibrator.evaluateAndUpdate(
          earlier: e1,
          later: chg,
          currentProfile: cal,
          capabilities: caps,
          modeledDeltaSocPct: 5.0,
        ).skipReason,
        CalibrationSkipReason.chargingBreak,
      );

      // 3. Stale gap > 120 min
      final lateStale = makeLive(
        id: 'st',
        epochMs: t0 + 130 * 60000,
        monoMs: 100000 + 130 * 60000,
        soc: 45,
        chargeCounterUah: 2000000,
      );
      expect(
        Calibrator.evaluateAndUpdate(
          earlier: e1,
          later: lateStale,
          currentProfile: cal,
          capabilities: caps,
          modeledDeltaSocPct: 10.0,
        ).skipReason,
        CalibrationSkipReason.gapStale,
      );

      // 4. Below 50 mAh charge counter floor
      final tinyQ = makeLive(
        id: 'tq',
        epochMs: t0 + 10 * 60000,
        monoMs: 100000 + 10 * 60000,
        soc: 59,
        chargeCounterUah: 2470000, // 30 mAh < 50 mAh
      );
      expect(
        Calibrator.evaluateAndUpdate(
          earlier: e1,
          later: tinyQ,
          currentProfile: cal,
          capabilities: caps,
          modeledDeltaSocPct: 1.5,
        ).skipReason,
        CalibrationSkipReason.belowChargeFloor,
      );

      // 5. %-only requires >= 15 min and >= 2% drop
      final shortPct = makeLive(
        id: 'sp',
        epochMs: t0 + 10 * 60000,
        monoMs: 100000 + 10 * 60000,
        soc: 57,
      );
      expect(
        Calibrator.evaluateAndUpdate(
          earlier: e1,
          later: shortPct,
          currentProfile: cal,
          capabilities: capsPct,
          modeledDeltaSocPct: 3.0,
        ).skipReason,
        CalibrationSkipReason.tooShortWindow,
      );

      final onePctDrop = makeLive(
        id: 'op',
        epochMs: t0 + 20 * 60000,
        monoMs: 100000 + 20 * 60000,
        soc: 59, // only 1% < 2% floor
      );
      expect(
        Calibrator.evaluateAndUpdate(
          earlier: e1,
          later: onePctDrop,
          currentProfile: cal,
          capabilities: capsPct,
          modeledDeltaSocPct: 1.0,
        ).skipReason,
        CalibrationSkipReason.belowQuantizationFloor,
      );
    });

    test(
      'accepts valid live unplugged interval and updates alphaDev + effectiveEnergyMwh',
      () {
        final caps = makeCaps(withCounter: true);
        final cal = CalibrationProfile.initial();
        final e1 = makeLive(
          id: 'e1',
          epochMs: t0,
          monoMs: 100000,
          soc: 60,
          chargeCounterUah: 2700000,
        );
        final e2 = makeLive(
          id: 'e2',
          epochMs: t0 + 20 * 60000,
          monoMs: 100000 + 20 * 60000,
          soc: 55,
          chargeCounterUah: 2450000, // 250 mAh -> 962.5 mWh -> 5.347%
        );

        final res = Calibrator.evaluateAndUpdate(
          earlier: e1,
          later: e2,
          currentProfile: cal,
          capabilities: caps,
          modeledDeltaSocPct: 4.0,
        );
        expect(res.accepted, isTrue);
        expect(res.updatedProfile.sampleCountN, 1);
        expect(res.updatedProfile.lastCleanSampleId, 'e2');
        // ratio = 5.3472 / 4.0 = 1.3368 -> newAlpha = 0.8*1.0 + 0.2*1.3368 = 1.06736
        expect(res.updatedProfile.alphaDev, closeTo(1.067, 0.01));
        // SOC >= 40% so effectiveEnergyMwh refines via EWMA(0.25)
        expect(res.updatedProfile.effectiveEnergyMwh, isNot(18000.0));
      },
    );
  });

  group(
    'RiskBand edges, missing-sensor widening, replay determinism & <5ms speed',
    () {
      test('classifies every exact RiskBand boundary', () {
        expect(
          UncertaintySampler.classifyRisk(
            lowEndSoc: 20.0,
            baseEndSoc: 25.0,
            highEndSoc: 30.0,
            reserveSocPct: 15,
          ),
          RiskBand.comfortable,
        );
        expect(
          UncertaintySampler.classifyRisk(
            lowEndSoc: 19.9,
            baseEndSoc: 22.0,
            highEndSoc: 26.0,
            reserveSocPct: 15,
          ),
          RiskBand.tightMargin,
        );
        expect(
          UncertaintySampler.classifyRisk(
            lowEndSoc: 9.0,
            baseEndSoc: 14.5,
            highEndSoc: 15.0,
            reserveSocPct: 15,
          ),
          RiskBand.atRisk,
        );
        expect(
          UncertaintySampler.classifyRisk(
            lowEndSoc: 5.0,
            baseEndSoc: 10.0,
            highEndSoc: 14.9,
            reserveSocPct: 15,
          ),
          RiskBand.unlikely,
        );
      });

      test(
        'missing CHARGE_COUNTER & stale telemetry widen uncertainty cleanly on N_cal=0',
        () {
          final plan = makePlan(horizonMin: 60, reservePct: 15);
          final cal = CalibrationProfile.initial();
          final snapFresh = makeLive(
            id: 'sf',
            epochMs: t0,
            monoMs: 10000,
            soc: 50,
            chargeCounterUah: 2000000,
          );
          final snapStale = makeLive(
            id: 'ss',
            epochMs: t0,
            monoMs: 10000,
            soc: 50,
            fresh: FreshnessState.stale,
          );

          final resWithCounter = ForecastEngine.run(
            runId: 'r_c',
            currentSnapshot: snapFresh,
            capabilities: makeCaps(withCounter: true),
            missionPlan: plan,
            calibration: cal,
            trailingSamples: const [],
            seed: 99,
          );
          final resPctOnly = ForecastEngine.run(
            runId: 'r_p',
            currentSnapshot: snapFresh,
            capabilities: makeCaps(withCounter: false),
            missionPlan: plan,
            calibration: cal,
            trailingSamples: const [],
            seed: 99,
          );
          final resStalePct = ForecastEngine.run(
            runId: 'r_sp',
            currentSnapshot: snapStale,
            capabilities: makeCaps(withCounter: false),
            missionPlan: plan,
            calibration: cal,
            trailingSamples: const [],
            seed: 99,
          );

          expect(resPctOnly.sigmaTotal, greaterThan(resWithCounter.sigmaTotal));
          expect(resStalePct.sigmaTotal, greaterThan(resPctOnly.sigmaTotal));
          expect(
            resWithCounter.lowEndSoc,
            lessThanOrEqualTo(resWithCounter.baseEndSoc),
          );
          expect(
            resWithCounter.baseEndSoc,
            lessThanOrEqualTo(resWithCounter.highEndSoc),
          );
          expect(resWithCounter.confidenceBand, ConfidenceBand.uncalibrated);
        },
      );

      test(
        'replays all 3 named fixtures deterministically under < 5 ms budget',
        () {
          for (final scenario in DeterministicReplayProvider.allScenarioIds) {
            final run1 = DeterministicReplayProvider.runScenario(scenario);
            final run2 = DeterministicReplayProvider.runScenario(scenario);

            expect(run1, equals(run2));
            expect(run1.isSimulated, isTrue);
            expect(run1.provenance, ProvenanceKind.simulated);
            expect(run1.lowEndSoc, greaterThanOrEqualTo(0.0));
            expect(run1.lowEndSoc, lessThanOrEqualTo(run1.baseEndSoc));
            expect(run1.baseEndSoc, lessThanOrEqualTo(run1.highEndSoc));
            expect(
              run1.highEndSoc,
              lessThanOrEqualTo(run1.startSocPct.toDouble()),
            );
            expect(run1.subsystemBreakdown.totalMwh, greaterThan(0));

            final persisted = run1.toForecastRun(createdAtEpochMs: t0);
            expect(persisted.validationStatus, ValidationStatus.simulatedOnly);
            expect(persisted.provenance, ProvenanceKind.simulated);
          }

          // Warm-up + benchmark typical 90-min Nav + Camera + 4K forecast under 5 ms.
          DeterministicReplayProvider.runScenario(
            ReplayScenarioId.navCamera4k90m,
          );
          final sw = Stopwatch()..start();
          const iterations = 20;
          for (int i = 0; i < iterations; i++) {
            DeterministicReplayProvider.runScenario(
              ReplayScenarioId.navCamera4k90m,
            );
          }
          sw.stop();
          final avgMs = sw.elapsedMicroseconds / (iterations * 1000.0);
          // Verify per-run median execution stays safely below the 5 ms budget.
          expect(avgMs, lessThan(5.0));
        },
      );
    },
  );
}
