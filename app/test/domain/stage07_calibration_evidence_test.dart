import 'package:flutter_test/flutter_test.dart';
import 'package:stay_on/domain/evidence/calibration_lifecycle_service.dart';
import 'package:stay_on/domain/evidence/diagnostic_ring_buffer.dart';
import 'package:stay_on/domain/evidence/evidence_evaluator.dart';
import 'package:stay_on/domain/evidence/evidence_export_serializer.dart';
import 'package:stay_on/domain/forecast/calibrator.dart';
import 'package:stay_on/domain/models/calibration_profile.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/forecast_run.dart';
import 'package:stay_on/domain/models/mission_plan.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/recommendation_decision.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/repositories/local_data_admin_repository.dart';

TelemetrySnapshot _snap({
  required String id,
  required int epochMs,
  required int elapsedMs,
  int soc = 60,
  TelemetrySource source = TelemetrySource.liveDevice,
  FreshnessState freshness = FreshnessState.fresh,
  ChargeState chargeState = ChargeState.discharging,
  PlugSource plugSource = PlugSource.unplugged,
  int? chargeCounterUah,
}) {
  return TelemetrySnapshot.fromRawPlatform(
    snapshotId: id,
    sourceType: source,
    capturedAtEpochMs: epochMs,
    elapsedRealtimeMs: elapsedMs,
    freshnessState: freshness,
    rawCapacityPct: soc,
    chargeState: chargeState,
    plugSource: plugSource,
    rawVoltageMv: 3900,
    rawTemperatureC: 31.0,
    rawChargeCounterUah: chargeCounterUah,
    thermalSeverity: ThermalSeverity.none,
    batteryHealthCat: HealthCategory.good,
    isOsPowerSaveMode: false,
    networkTransport: NetTransport.wifi,
  );
}

void main() {
  const baseTs = 1796472600000;
  final counterCaps = DeviceCapabilityProfile(
    coarseDeviceKey: 'Test_Pixel_8_API35',
    supportsChargeCounter: true,
    supportsCurrentNow: true,
    supportsCurrentAverage: false,
    supportsEnergyCounter: false,
    supportsThermalStatus: true,
    supportsCycleCount: true,
    currentSignConvention: CurrentSignConvention.negativeIsDischarge,
    probedAtEpochMs: baseTs,
  );
  final pctOnlyCaps = DeviceCapabilityProfile.unprobed(
    coarseDeviceKey: 'Test_PctOnly_API28',
    probedAtEpochMs: baseTs,
  );

  group('Stage 07 — CalibrationLifecycleService gates & transitions', () {
    test(
      'rejects replay, mid-window charge, reboot, clock jump, stale, overnight >120m, and % < 2% floor',
      () {
        final cal = CalibrationProfile.initial(
          coarseDeviceKey: counterCaps.coarseDeviceKey,
          updatedAtEpochMs: baseTs,
        );
        final anchor = _snap(
          id: 'a0',
          epochMs: baseTs,
          elapsedMs: 100000,
          soc: 70,
          chargeCounterUah: 3200000,
        );

        // 1. Replay / mixed source rejected
        final replayRes = CalibrationLifecycleService.evaluateWindow(
          anchor: anchor,
          intermediateChronological: const [],
          incoming: _snap(
            id: 'r1',
            epochMs: baseTs + 10 * 60000,
            elapsedMs: 100000 + 10 * 60000,
            soc: 66,
            source: TelemetrySource.replayScenario,
          ),
          currentProfile: cal,
          capabilities: counterCaps,
        );
        expect(replayRes.accepted, isFalse);
        expect(
          replayRes.skipReason,
          CalibrationSkipReason.simulatedOrMixedSource,
        );
        expect(replayRes.updatedProfile.alphaDev, 1.0);
        expect(replayRes.updatedProfile.sampleCountN, 0);

        // 2. Mid-window charging break (even when endpoints are unplugged!)
        final midCharge = CalibrationLifecycleService.evaluateWindow(
          anchor: anchor,
          intermediateChronological: [
            _snap(
              id: 'mid_chg',
              epochMs: baseTs + 5 * 60000,
              elapsedMs: 100000 + 5 * 60000,
              soc: 71,
              chargeState: ChargeState.charging,
              plugSource: PlugSource.usb,
            ),
          ],
          incoming: _snap(
            id: 'c2',
            epochMs: baseTs + 15 * 60000,
            elapsedMs: 100000 + 15 * 60000,
            soc: 67,
            chargeCounterUah: 3100000,
          ),
          currentProfile: cal,
          capabilities: counterCaps,
        );
        expect(midCharge.accepted, isFalse);
        expect(midCharge.skipReason, CalibrationSkipReason.chargingBreak);
        expect(midCharge.shouldAdvanceAnchor, isTrue);

        // 3. Reboot break
        final rebootRes = CalibrationLifecycleService.evaluateWindow(
          anchor: anchor,
          intermediateChronological: const [],
          incoming: _snap(
            id: 'rb1',
            epochMs: baseTs + 10 * 60000,
            elapsedMs: 5000, // reset after reboot
            soc: 66,
          ),
          currentProfile: cal,
          capabilities: counterCaps,
        );
        expect(rebootRes.skipReason, CalibrationSkipReason.rebootBreak);

        // 4. Wall-clock jump
        final clockRes = CalibrationLifecycleService.evaluateWindow(
          anchor: anchor,
          intermediateChronological: const [],
          incoming: _snap(
            id: 'ck1',
            epochMs: baseTs + 25 * 60000,
            elapsedMs: 100000 + 5 * 60000, // 20m drift
            soc: 65,
          ),
          currentProfile: cal,
          capabilities: counterCaps,
        );
        expect(clockRes.skipReason, CalibrationSkipReason.wallClockJump);

        // 5. Stale >30m gap and overnight >120m
        final staleRes = CalibrationLifecycleService.evaluateWindow(
          anchor: anchor,
          intermediateChronological: const [],
          incoming: _snap(
            id: 'st1',
            epochMs: baseTs + 45 * 60000,
            elapsedMs: 100000 + 45 * 60000,
            soc: 62,
          ),
          currentProfile: cal,
          capabilities: counterCaps,
        );
        expect(staleRes.skipReason, CalibrationSkipReason.gapStale);

        final overnightRes = CalibrationLifecycleService.evaluateWindow(
          anchor: anchor,
          intermediateChronological: const [],
          incoming: _snap(
            id: 'ov1',
            epochMs: baseTs + 150 * 60000,
            elapsedMs: 100000 + 150 * 60000,
            soc: 55,
          ),
          currentProfile: cal,
          capabilities: counterCaps,
        );
        expect(overnightRes.skipReason, CalibrationSkipReason.gapStale);
        expect(overnightRes.shouldAdvanceAnchor, isTrue);

        // 6. %-only insufficient delta (<2% over 16m keeps accumulating anchor)
        final pctAnchor = _snap(
          id: 'pa0',
          epochMs: baseTs,
          elapsedMs: 100000,
          soc: 70,
        );
        final lowDeltaRes = CalibrationLifecycleService.evaluateWindow(
          anchor: pctAnchor,
          intermediateChronological: const [],
          incoming: _snap(
            id: 'pa1',
            epochMs: baseTs + 16 * 60000,
            elapsedMs: 100000 + 16 * 60000,
            soc: 69,
          ),
          activeOrRecentPlan: MissionPlan(
            missionId: 'm_pct_floor',
            title: 'Confirmed 16m walk',
            isPreset: false,
            horizonMin: 16,
            reserveSocPct: 15,
            createdAtEpochMs: baseTs,
            updatedAtEpochMs: baseTs,
            segments: [
              MissionSegment(
                segmentId: 'seg_pct_1',
                missionId: 'm_pct_floor',
                seqOrder: 0,
                taskType: MissionTaskType.socialBrowsing,
                durationMin: 16,
                priority: SegmentPriority.normal,
                brightnessTier: BrightnessTier.low,
                networkSignalTier: NetworkSignalTier.wifiGood,
                cameraTier: CameraTier.none,
                thermalAssumption: ThermalAssumption.coolNormal,
              ),
            ],
          ),
          currentProfile: cal,
          capabilities: pctOnlyCaps,
        );
        expect(lowDeltaRes.accepted, isFalse);
        expect(
          lowDeltaRes.skipReason,
          CalibrationSkipReason.belowQuantizationFloor,
        );
        expect(lowDeltaRes.shouldAdvanceAnchor, isFalse);
      },
    );

    test(
      'accepts clean ChargeCounter window and updates EWMA alphaDev within bounds',
      () {
        final cal = CalibrationProfile.initial(
          coarseDeviceKey: counterCaps.coarseDeviceKey,
          updatedAtEpochMs: baseTs,
        );
        final anchor = _snap(
          id: 'cc0',
          epochMs: baseTs,
          elapsedMs: 100000,
          soc: 70,
          chargeCounterUah: 3200000,
        );
        final later = _snap(
          id: 'cc1',
          epochMs: baseTs + 10 * 60000,
          elapsedMs: 100000 + 10 * 60000,
          soc: 66,
          chargeCounterUah: 3020000, // 180 mAh >= 50 mAh floor!
        );

        // Unknown passive activity without a confirmed plan is excluded from alphaDev fitting.
        final unknownRes = CalibrationLifecycleService.evaluateWindow(
          anchor: anchor,
          intermediateChronological: const [],
          incoming: later,
          currentProfile: cal,
          capabilities: counterCaps,
        );
        expect(unknownRes.accepted, isFalse);
        expect(unknownRes.skipReason, CalibrationSkipReason.unknownWorkload);
        expect(unknownRes.updatedProfile.alphaDev, 1.0);
        expect(unknownRes.updatedProfile.sampleCountN, 0);

        // User-described activity plan allows clean ChargeCounter window calibration.
        final documentedPlan = MissionPlan(
          missionId: 'doc_plan_1',
          title: 'Afternoon errands',
          isPreset: false,
          horizonMin: 15,
          createdAtEpochMs: baseTs,
          updatedAtEpochMs: baseTs,
          segments: [
            MissionSegment(
              segmentId: 'seg_doc_1',
              missionId: 'doc_plan_1',
              seqOrder: 0,
              taskType: MissionTaskType.socialBrowsing,
              durationMin: 15,
              priority: SegmentPriority.normal,
              brightnessTier: BrightnessTier.medium,
              networkSignalTier: NetworkSignalTier.wifiGood,
              cameraTier: CameraTier.none,
              thermalAssumption: ThermalAssumption.coolNormal,
            ),
          ],
        );

        final res = CalibrationLifecycleService.evaluateWindow(
          anchor: anchor,
          intermediateChronological: const [],
          incoming: later,
          currentProfile: cal,
          capabilities: counterCaps,
          activeOrRecentPlan: documentedPlan,
        );

        expect(res.accepted, isTrue);
        expect(res.updatedProfile.sampleCountN, 1);
        expect(res.updatedProfile.alphaDev, inInclusiveRange(0.5, 2.0));
        expect(res.observedDeltaSocPct, greaterThan(0));
      },
    );
  });

  group('Stage 07 — EvidenceEvaluator, Serializer & RingBuffer', () {
    test(
      'Metrics exclude simulated replays completely and compute MAE/RMSE/coverage',
      () {
        final simRun = ForecastRun(
          runId: 'sim_1',
          missionId: 'm1',
          runKind: ForecastRunKind.deterministicReplay,
          isSimulated: true,
          provenance: ProvenanceKind.simulated,
          startSocPct: 38,
          baselineStatus: 'REPLAY',
          twinLowEndSoc: 0,
          twinBaseEndSoc: 4,
          twinHighEndSoc: 15,
          riskBand: RiskBand.atRisk,
          confidenceBand: ConfidenceBand.uncalibrated,
          confidenceRationale: 'Simulated',
          uncertaintyDrivers: const [],
          validationStatus: ValidationStatus.simulatedOnly,
          createdAtEpochMs: baseTs,
        );

        // 0 completed measured runs -> "No measured accuracy results yet"
        final emptyMetrics = EvidenceEvaluator.compute(
          measuredRuns: const [],
          simulatedRuns: [simRun],
          calibration: CalibrationProfile.initial(),
          capabilities: counterCaps,
        );
        expect(emptyMetrics.hasMeasuredEvidence, isFalse);
        expect(emptyMetrics.simulatedRunCount, 1);
        expect(
          emptyMetrics.insufficientReason,
          contains('No measured accuracy results yet'),
        );

        final measRun1 = ForecastRun(
          runId: 'meas_1',
          missionId: 'm_val',
          runKind: ForecastRunKind.timedValidation,
          isSimulated: false,
          provenance: ProvenanceKind.modelEstimate,
          startSocPct: 70,
          baselineEndSocPct: 68,
          baselineRatePctPerHr: 8.0,
          baselineStatus: 'VALID',
          twinLowEndSoc: 65,
          twinBaseEndSoc: 67,
          twinHighEndSoc: 69,
          riskBand: RiskBand.comfortable,
          confidenceBand: ConfidenceBand.low,
          confidenceRationale: 'Limited calibration',
          uncertaintyDrivers: const [],
          observedEndSocPct: 66,
          observedEndEpochMs: baseTs + 15 * 60000,
          observedDeltaSocPct: 4.0,
          validationStatus: ValidationStatus.completedClean,
          activityAdherence: ActivityAdherence.matchedPlan,
          createdAtEpochMs: baseTs,
        );

        // Single completed run stays gated below minAccuracyRunCount (2).
        final singleMetrics = EvidenceEvaluator.compute(
          measuredRuns: [measRun1],
          simulatedRuns: [simRun],
          calibration: CalibrationProfile.initial(),
          capabilities: counterCaps,
        );
        expect(singleMetrics.hasMeasuredEvidence, isFalse);
        expect(singleMetrics.completedMeasuredCount, 1);
        expect(singleMetrics.windowedDeltaSocMaePct, isNull);

        // Non-overlapping 2nd run unlocks aggregate error metrics; legacy & overlap excluded.
        final measRun2 = ForecastRun(
          runId: 'meas_2',
          missionId: 'm_val',
          runKind: ForecastRunKind.timedValidation,
          isSimulated: false,
          provenance: ProvenanceKind.modelEstimate,
          startSocPct: 64,
          baselineEndSocPct: 61,
          baselineRatePctPerHr: 9.0,
          baselineStatus: 'VALID',
          twinLowEndSoc: 58,
          twinBaseEndSoc: 60,
          twinHighEndSoc: 62,
          riskBand: RiskBand.comfortable,
          confidenceBand: ConfidenceBand.low,
          confidenceRationale: 'Early calibration',
          uncertaintyDrivers: const [],
          observedEndSocPct: 59,
          observedEndEpochMs: baseTs + 40 * 60000,
          observedDeltaSocPct: 5.0,
          validationStatus: ValidationStatus.completedClean,
          activityAdherence: ActivityAdherence.matchedPlan,
          createdAtEpochMs: baseTs + 20 * 60000,
        );
        final legacyRun = ForecastRun(
          runId: 'run_val_legacy',
          missionId: 'm_passive_old',
          runKind: ForecastRunKind.timedValidation,
          isSimulated: false,
          provenance: ProvenanceKind.modelEstimate,
          startSocPct: 80,
          baselineStatus: 'VALID',
          twinLowEndSoc: 74,
          twinBaseEndSoc: 76,
          twinHighEndSoc: 78,
          riskBand: RiskBand.comfortable,
          confidenceBand: ConfidenceBand.low,
          confidenceRationale: 'Legacy passive',
          uncertaintyDrivers: const [],
          observedEndSocPct: 79,
          observedEndEpochMs: baseTs - 30 * 60000,
          observedDeltaSocPct: 1.0,
          validationStatus: ValidationStatus.completedClean,
          createdAtEpochMs: baseTs - 50 * 60000,
        );
        final overlappingRun = ForecastRun(
          runId: 'meas_overlap',
          missionId: 'm_val',
          runKind: ForecastRunKind.timedValidation,
          isSimulated: false,
          provenance: ProvenanceKind.modelEstimate,
          startSocPct: 69,
          baselineStatus: 'VALID',
          twinLowEndSoc: 63,
          twinBaseEndSoc: 65,
          twinHighEndSoc: 67,
          riskBand: RiskBand.comfortable,
          confidenceBand: ConfidenceBand.low,
          confidenceRationale: 'Overlap',
          uncertaintyDrivers: const [],
          observedEndSocPct: 66,
          observedEndEpochMs: baseTs + 25 * 60000,
          observedDeltaSocPct: 3.0,
          validationStatus: ValidationStatus.completedClean,
          activityAdherence: ActivityAdherence.matchedPlan,
          createdAtEpochMs: baseTs + 5 * 60000,
        );

        final popMetrics = EvidenceEvaluator.compute(
          measuredRuns: [measRun1, measRun2, legacyRun, overlappingRun],
          simulatedRuns: [simRun],
          calibration: CalibrationProfile.initial(),
          capabilities: counterCaps,
        );
        expect(popMetrics.hasMeasuredEvidence, isTrue);
        expect(popMetrics.completedMeasuredCount, 2);
        expect(popMetrics.legacyExcludedCount, 1);
        expect(popMetrics.overlappingExcludedCount, 1);
        // Errors on measRun1 (1.0) & measRun2 (1.0) -> MAE = 1.0
        expect(popMetrics.windowedDeltaSocMaePct, closeTo(1.0, 0.01));
        expect(popMetrics.intervalHitCount, 2);
        expect(popMetrics.feasibilityAgreedCount, 2);
        expect(popMetrics.reserveCrossingCount, 0);
        expect(popMetrics.reserveCutoffNote, contains('right-censored'));
      },
    );

    test(
      'JSON/CSV sanitizer segregates partitions and omits all forbidden fields',
      () {
        const mId = 'm_exp_1';
        final exportBundle = SanitizedEvidenceExport(
          exportedAtEpochMs: baseTs,
          capabilityProfile: counterCaps,
          calibrationProfile: CalibrationProfile.initial(
            coarseDeviceKey: counterCaps.coarseDeviceKey,
          ),
          missions: [
            MissionPlan(
              missionId: mId,
              title: 'Commute Test',
              isPreset: false,
              horizonMin: 30,
              createdAtEpochMs: baseTs,
              updatedAtEpochMs: baseTs,
              segments: [
                MissionSegment(
                  segmentId: 'seg_1',
                  missionId: mId,
                  seqOrder: 0,
                  taskType: MissionTaskType.navigation,
                  durationMin: 30,
                  priority: SegmentPriority.critical,
                  brightnessTier: BrightnessTier.medium,
                  networkSignalTier: NetworkSignalTier.fourGGood,
                  cameraTier: CameraTier.none,
                  thermalAssumption: ThermalAssumption.coolNormal,
                ),
              ],
            ),
          ],
          forecastRuns: [
            ForecastRun(
              runId: 'run_s',
              missionId: mId,
              runKind: ForecastRunKind.deterministicReplay,
              isSimulated: true,
              provenance: ProvenanceKind.simulated,
              startSocPct: 50,
              baselineStatus: 'REPLAY',
              twinLowEndSoc: 35,
              twinBaseEndSoc: 40,
              twinHighEndSoc: 45,
              riskBand: RiskBand.comfortable,
              confidenceBand: ConfidenceBand.uncalibrated,
              confidenceRationale: 'Replay',
              uncertaintyDrivers: const [],
              validationStatus: ValidationStatus.simulatedOnly,
              createdAtEpochMs: baseTs,
            ),
          ],
          decisions: [
            RecommendationDecision(
              decisionId: 'd1',
              forecastRunId: 'run_s',
              actionCode: 'STAY_ON_SAVER_ON',
              actionTier: ActionTier.directSelfControl,
              provenance: ProvenanceKind.measuredOsApi,
              tradeoffSummary: 'App only',
              benefitDirection: 'Own poll slowed',
              decisionStatus: DecisionStatus.appliedInApp,
              userConfirmedAtMs: baseTs,
            ),
          ],
        );

        final jsonStr = EvidenceExportSerializer.toSanitizedJson(exportBundle);
        final csvStr = EvidenceExportSerializer.toSanitizedCsv(exportBundle);

        expect(
          EvidenceExportSerializer.containsForbiddenFields(jsonStr),
          isFalse,
        );
        expect(
          EvidenceExportSerializer.containsForbiddenFields(csvStr),
          isFalse,
        );
        expect(jsonStr, contains('"measured_runs": []'));
        expect(jsonStr, contains('"simulated_runs": ['));
        expect(csvStr, contains('SIMULATED_REPLAY'));
      },
    );

    test(
      'DiagnosticRingBuffer bounds entries at maxEntries and clears cleanly',
      () {
        final buf = DiagnosticRingBuffer(maxEntries: 5);
        for (int i = 0; i < 8; i++) {
          buf.record(
            timestampMs: baseTs + i * 1000,
            category: DiagnosticCategory.retentionPrune,
            code: 'C$i',
            summary: 'Event $i',
          );
        }
        expect(buf.length, 5);
        expect(buf.recentDescending().first.code, 'C7');
        buf.clear();
        expect(buf.length, 0);
      },
    );
  });
}
