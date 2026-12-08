import 'package:flutter_test/flutter_test.dart';
import 'package:stay_on/domain/forecast/forecast_engine.dart';
import 'package:stay_on/domain/models/calibration_profile.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/mission_plan.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/policy/policy_engine.dart';
import 'package:stay_on/domain/policy/what_if_models.dart';
import 'package:stay_on/domain/policy/what_if_simulator.dart';
import 'package:stay_on/domain/replay/deterministic_replay_provider.dart';

void main() {
  group('Stage 06 — WhatIfSimulator & PolicyEngine', () {
    test(
      'forkAndSimulate is deterministic, preserves live calibration/plan immutability, and stamps Simulated provenance',
      () {
        final caps = DeviceCapabilityProfile.unprobed(
          coarseDeviceKey: 'Test_Pixel_API35',
          probedAtEpochMs: 1796472600000,
        );
        final liveSnap = TelemetrySnapshot.fromRawPlatform(
          snapshotId: 'live_snap_1',
          sourceType: TelemetrySource.liveDevice,
          capturedAtEpochMs: 1796472600000,
          elapsedRealtimeMs: 600000,
          freshnessState: FreshnessState.fresh,
          rawCapacityPct: 42,
          chargeState: ChargeState.discharging,
          plugSource: PlugSource.unplugged,
          rawVoltageMv: 3820,
          rawTemperatureC: 34.0,
          thermalSeverity: ThermalSeverity.light,
          batteryHealthCat: HealthCategory.good,
          isOsPowerSaveMode: false,
          networkTransport: NetTransport.cellular,
        );
        final cal = CalibrationProfile.initial(
          coarseDeviceKey: caps.coarseDeviceKey,
          updatedAtEpochMs: 1796472600000,
        );
        final baseFixture = DeterministicReplayProvider.loadFixture(
          ReplayScenarioId.navCamera4k90m,
        );
        final originalPlan = baseFixture.missionPlan;

        final originalForecast = ForecastEngine.run(
          runId: 'orig_live_1',
          currentSnapshot: liveSnap,
          capabilities: caps,
          missionPlan: originalPlan,
          calibration: cal,
          trailingSamples: const [],
        );
        expect(originalForecast.isSimulated, isFalse);
        expect(originalForecast.provenance, ProvenanceKind.modelEstimate);

        const cfg = WhatIfScenarioConfig(
          stepDownVideo4kTo1080p: true,
          capBrightnessToMedium: true,
        );

        final runA = WhatIfSimulator.forkAndSimulate(
          originalPlan: originalPlan,
          originalForecast: originalForecast,
          startSnapshot: liveSnap,
          capabilities: caps,
          calibration: cal,
          trailingSamples: const [],
          config: cfg,
        );
        final runB = WhatIfSimulator.forkAndSimulate(
          originalPlan: originalPlan,
          originalForecast: originalForecast,
          startSnapshot: liveSnap,
          capabilities: caps,
          calibration: cal,
          trailingSamples: const [],
          config: cfg,
        );

        // Equal inputs/seed reproduce bit-for-bit identical simulated outputs.
        expect(runA, equals(runB));
        expect(runA.originalMissionId, originalPlan.missionId);
        expect(runA.seed, originalForecast.seed);
        expect(runA.provenance, ProvenanceKind.simulated);
        expect(runA.scenarioForecast.isSimulated, isTrue);
        expect(runA.scenarioForecast.provenance, ProvenanceKind.simulated);
        expect(runA.scenarioForecast.startSampleId, isNull);
        expect(runA.simulatedDeltaBaseSocPct, greaterThan(0));

        // Original plan and calibration are untouched.
        expect(originalPlan.segments[1].cameraTier, CameraTier.video4k);
        expect(cal.sampleCountN, 0);
        expect(cal.alphaDev, 1.0);
      },
    );

    test(
      'PolicyEngine enforces Critical task protection and lexicographic least-disruptive ordering without numeric weights',
      () {
        final fixture = DeterministicReplayProvider.loadFixture(
          ReplayScenarioId.navCamera4k90m,
        );
        final origForecast = DeterministicReplayProvider.runScenario(
          ReplayScenarioId.navCamera4k90m,
        );

        final policy = PolicyEngine.evaluate(
          originalPlan: fixture.missionPlan,
          originalForecast: origForecast,
          startSnapshot: fixture.startSnapshot,
          capabilities: fixture.capabilities,
          calibration: fixture.calibration,
          trailingSamples: const [],
          isStayOnSaverOn: false,
        );

        expect(policy.emptyGuidanceMessage, isNull);
        expect(policy.planRecommendations, isNotEmpty);

        // Lexicographic check: disruptionTier.orderIndex is monotonically non-decreasing.
        for (int i = 1; i < policy.planRecommendations.length; i++) {
          expect(
            policy.planRecommendations[i].disruptionTier.orderIndex,
            greaterThanOrEqualTo(
              policy.planRecommendations[i - 1].disruptionTier.orderIndex,
            ),
          );
        }

        // Context prep (no quality drop) comes before fidelity reduction, which precedes deferral.
        expect(
          policy.planRecommendations.first.disruptionTier,
          DisruptionTier.contextPrepNoQualityLoss,
        );
        expect(
          policy.appSelfControlRecommendation.controlType,
          ControlType.directSelfControl,
        );
        expect(
          policy.settingsHandoffRecommendations.every(
            (r) => r.controlType == ControlType.settingsHandoff,
          ),
          isTrue,
        );

        // Verify zero prohibited phrasing anywhere in recommendations.
        for (final rec in [
          ...policy.planRecommendations,
          policy.appSelfControlRecommendation,
          ...policy.settingsHandoffRecommendations,
        ]) {
          final combined =
              '${rec.title} ${rec.benefitDirection} ${rec.qualityTradeoff} ${rec.riskDirectionSummary}'
                  .toLowerCase();
          expect(combined.contains('save '), isFalse);
          expect(combined.contains('% chance'), isFalse);
          expect(combined.contains('guaranteed'), isFalse);
          expect(combined.contains('optimized your phone'), isFalse);
        }
      },
    );

    test(
      'PolicyEngine rejects downgrades on Critical-only mission and returns honest empty guidance',
      () {
        const mId = 'm_all_critical';
        final plan = MissionPlan(
          missionId: mId,
          title: 'Critical 4K Only',
          isPreset: false,
          horizonMin: 60,
          reserveSocPct: 15,
          createdAtEpochMs: 1796472600000,
          updatedAtEpochMs: 1796472600000,
          segments: [
            MissionSegment(
              segmentId: 'seg_c1',
              missionId: mId,
              seqOrder: 0,
              taskType: MissionTaskType.cameraVideo,
              durationMin: 60,
              priority: SegmentPriority.critical,
              brightnessTier: BrightnessTier.high,
              networkSignalTier: NetworkSignalTier.offline,
              cameraTier: CameraTier.video4k,
              thermalAssumption: ThermalAssumption.warmOutdoor,
            ),
          ],
        );
        final fixture = DeterministicReplayProvider.loadFixture(
          ReplayScenarioId.navCamera4k90m,
        );
        final origForecast = ForecastEngine.run(
          runId: 'run_all_crit',
          currentSnapshot: fixture.startSnapshot,
          capabilities: fixture.capabilities,
          missionPlan: plan,
          calibration: fixture.calibration,
          trailingSamples: const [],
        );

        final policy = PolicyEngine.evaluate(
          originalPlan: plan,
          originalForecast: origForecast,
          startSnapshot: fixture.startSnapshot,
          capabilities: fixture.capabilities,
          calibration: fixture.calibration,
          trailingSamples: const [],
          isStayOnSaverOn: true,
        );

        expect(policy.planRecommendations, isEmpty);
        expect(policy.emptyGuidanceMessage, isNotNull);
        expect(
          policy.filteredOutReasons.any((r) => r.contains('Critical')),
          isTrue,
        );
      },
    );
  });
}
