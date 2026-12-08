import 'dart:math' as math;

import 'package:equatable/equatable.dart';

import '../models/calibration_profile.dart';
import '../models/device_capability_profile.dart';
import '../models/forecast_run.dart';
import '../models/mission_plan.dart';
import '../models/provenance.dart';
import 'personalized_calibration_engine.dart';

/// Audit entry describing why a persisted run was excluded from aggregate
/// measured accuracy metrics (`08-research-model-evaluation.md` §5.2).
class ExcludedRunRecord extends Equatable {
  const ExcludedRunRecord({
    required this.runId,
    required this.reasonCode,
    required this.explanation,
  });

  final String runId;
  final String reasonCode;
  final String explanation;

  @override
  List<Object?> get props => [runId, reasonCode, explanation];
}

/// Strict evaluation metrics defined by `08-research-model-evaluation.md` §5.2.
///
/// Computed exclusively over non-overlapping, non-legacy, non-simulated runs
/// with `COMPLETED_CLEAN` observed outcomes (`isSimulated == false`). Replay and
/// legacy synthetic passive rows never inflate measured accuracy denominators,
/// and aggregate error scores stay gated until [EvidenceEvaluator.minAccuracyRunCount].
class MeasuredEvidenceMetrics extends Equatable {
  const MeasuredEvidenceMetrics({
    required this.completedMeasuredCount,
    required this.pendingMeasuredCount,
    required this.skippedMeasuredCount,
    required this.simulatedRunCount,
    this.legacyExcludedCount = 0,
    this.overlappingExcludedCount = 0,
    this.excludedRuns = const [],
    this.personalizationLabel = 'Not enough reliable history yet',
    this.personalizationSummary =
        'Using standard battery assumptions until you complete unplugged plans on this phone.',
    required this.coarseDeviceScope,
    required this.calibrationStatusLabel,
    required this.isLocallyCalibrated,
    this.windowedDeltaSocMaePct,
    this.windowedDeltaSocRmsePct,
    this.intervalHitCount = 0,
    this.feasibilityAgreedCount = 0,
    this.matchedBaselineCount = 0,
    this.matchedBaselineMaePct,
    this.reserveCrossingCount = 0,
    this.reserveCutoffNote =
        'No completed run crossed safety reserve yet (right-censored — Li et al., 2018).',
    this.minWindowMinutes,
    this.maxWindowMinutes,
    this.insufficientReason,
    this.personalizationAudit,
  });

  final int completedMeasuredCount;
  final int pendingMeasuredCount;
  final int skippedMeasuredCount;
  final int simulatedRunCount;
  final int legacyExcludedCount;
  final int overlappingExcludedCount;
  final List<ExcludedRunRecord> excludedRuns;
  final String personalizationLabel;
  final String personalizationSummary;
  final String coarseDeviceScope;
  final String calibrationStatusLabel;
  final bool isLocallyCalibrated;
  final double? windowedDeltaSocMaePct;
  final double? windowedDeltaSocRmsePct;
  final int intervalHitCount;
  final int feasibilityAgreedCount;
  final int matchedBaselineCount;
  final double? matchedBaselineMaePct;
  final int reserveCrossingCount;
  final String reserveCutoffNote;
  final int? minWindowMinutes;
  final int? maxWindowMinutes;
  final String? insufficientReason;
  final PersonalizationComparisonResult? personalizationAudit;

  bool get hasMeasuredEvidence =>
      completedMeasuredCount >= EvidenceEvaluator.minAccuracyRunCount &&
      windowedDeltaSocMaePct != null;

  @override
  List<Object?> get props => [
    completedMeasuredCount,
    pendingMeasuredCount,
    skippedMeasuredCount,
    simulatedRunCount,
    legacyExcludedCount,
    overlappingExcludedCount,
    excludedRuns,
    personalizationLabel,
    personalizationSummary,
    coarseDeviceScope,
    calibrationStatusLabel,
    isLocallyCalibrated,
    windowedDeltaSocMaePct,
    windowedDeltaSocRmsePct,
    intervalHitCount,
    feasibilityAgreedCount,
    matchedBaselineCount,
    matchedBaselineMaePct,
    reserveCrossingCount,
    reserveCutoffNote,
    minWindowMinutes,
    maxWindowMinutes,
    insufficientReason,
    personalizationAudit,
  ];
}

abstract final class EvidenceEvaluator {
  /// Default nominal reserve threshold evaluated when checking qualitative
  /// outcome agreement (`08-research-model-evaluation.md` §5.2).
  static const int standardReservePct = 15;

  /// Minimum non-overlapping completed real-device plan runs required before
  /// exposing aggregate error scores (`MAE` / `RMSE` / interval hit counts).
  static const int minAccuracyRunCount = 2;

  /// Detects legacy passive-only validation records generated before Stage 05
  /// removed synthetic `'Measured Unplugged Window'` auto-missions.
  static bool isLegacySyntheticPassiveRun({
    required ForecastRun run,
    MissionPlan? mission,
  }) {
    if (mission != null && mission.title == 'Measured Unplugged Window') {
      return true;
    }
    if (run.missionId.startsWith('m_passive_') ||
        run.runId.startsWith('run_val_')) {
      return true;
    }
    return false;
  }

  static MeasuredEvidenceMetrics compute({
    required List<ForecastRun> measuredRuns,
    required List<ForecastRun> simulatedRuns,
    required CalibrationProfile? calibration,
    required DeviceCapabilityProfile? capabilities,
    Map<String, MissionPlan> missionsById = const {},
  }) {
    final List<ExcludedRunRecord> excluded = [];
    final List<ForecastRun> strictlyMeasured = [];

    // Structural quarantine guard: strip simulated/replay and legacy passive rows.
    int legacyCount = 0;
    for (final r in measuredRuns) {
      if (r.isSimulated ||
          r.provenance == ProvenanceKind.simulated ||
          r.runKind == ForecastRunKind.deterministicReplay) {
        excluded.add(
          ExcludedRunRecord(
            runId: r.runId,
            reasonCode: 'SIMULATED_ISOLATION',
            explanation:
                'Simulated or replay trace isolated from measured phone accuracy.',
          ),
        );
        continue;
      }
      if (isLegacySyntheticPassiveRun(
        run: r,
        mission: missionsById[r.missionId],
      )) {
        legacyCount++;
        excluded.add(
          ExcludedRunRecord(
            runId: r.runId,
            reasonCode: 'LEGACY_PASSIVE_UNVERIFIED',
            explanation:
                'Legacy passive window without a confirmed user plan; excluded from measured accuracy.',
          ),
        );
        continue;
      }
      strictlyMeasured.add(r);
    }

    final int strictlySimulatedCount = simulatedRuns
        .where((r) => r.isSimulated)
        .length;

    int pendingCount = 0;
    int skippedCount = 0;
    final List<ForecastRun> completedCandidates = [];
    for (final r in strictlyMeasured) {
      switch (r.validationStatus) {
        case ValidationStatus.pending:
          pendingCount++;
          excluded.add(
            ExcludedRunRecord(
              runId: r.runId,
              reasonCode: 'PENDING_WINDOW',
              explanation:
                  'Plan horizon has not yet finished an observed unplugged check.',
            ),
          );
          break;
        case ValidationStatus.skippedCharged:
          skippedCount++;
          excluded.add(
            ExcludedRunRecord(
              runId: r.runId,
              reasonCode: 'SKIPPED_CHARGED',
              explanation:
                  'Device plugged into charger during the plan window.',
            ),
          );
          break;
        case ValidationStatus.skippedStale:
          skippedCount++;
          excluded.add(
            ExcludedRunRecord(
              runId: r.runId,
              reasonCode: 'SKIPPED_STALE',
              explanation:
                  'Telemetry gap or device restart prevented clean observation.',
            ),
          );
          break;
        case ValidationStatus.simulatedOnly:
          excluded.add(
            ExcludedRunRecord(
              runId: r.runId,
              reasonCode: 'SIMULATED_ISOLATION',
              explanation: 'Simulated status excluded from measured metrics.',
            ),
          );
          break;
        case ValidationStatus.completedClean:
          if (r.observedDeltaSocPct == null ||
              r.observedEndSocPct == null ||
              r.observedEndEpochMs == null ||
              r.observedEndEpochMs! <= r.createdAtEpochMs) {
            excluded.add(
              ExcludedRunRecord(
                runId: r.runId,
                reasonCode: 'INCOMPLETE_OBSERVATION',
                explanation:
                    'Completed status lacked valid observed end SOC or timestamp.',
              ),
            );
          } else if (r.activityAdherence == ActivityAdherence.unconfirmed) {
            pendingCount++;
            excluded.add(
              ExcludedRunRecord(
                runId: r.runId,
                reasonCode: 'ADHERENCE_UNCONFIRMED',
                explanation:
                    'Observed outcome recorded; waiting for you to confirm whether your activity matched the plan before scoring or tuning.',
              ),
            );
          } else if (!r.activityAdherence.entersCalibration) {
            skippedCount++;
            excluded.add(
              ExcludedRunRecord(
                runId: r.runId,
                reasonCode: 'ADHERENCE_NOT_MATCHED',
                explanation:
                    'Observed outcome saved (${r.activityAdherence.label}); excluded from workload accuracy and tuning.',
              ),
            );
          } else {
            completedCandidates.add(r);
          }
          break;
      }
    }

    // Deduplicate chronologically overlapping windows so a single discharge
    // interval cannot count multiple times toward aggregate MAE/RMSE.
    completedCandidates.sort((a, b) {
      final cmp = a.createdAtEpochMs.compareTo(b.createdAtEpochMs);
      if (cmp != 0) return cmp;
      return (a.observedEndEpochMs ?? 0).compareTo(b.observedEndEpochMs ?? 0);
    });
    final List<ForecastRun> completed = [];
    int overlapCount = 0;
    int? acceptedMaxEndMs;
    for (final r in completedCandidates) {
      if (acceptedMaxEndMs != null && r.createdAtEpochMs < acceptedMaxEndMs) {
        overlapCount++;
        excluded.add(
          ExcludedRunRecord(
            runId: r.runId,
            reasonCode: 'OVERLAPPING_WINDOW',
            explanation:
                'Time window overlapped an earlier qualifying run; excluded to avoid double-counting.',
          ),
        );
        continue;
      }
      completed.add(r);
      acceptedMaxEndMs = r.observedEndEpochMs!;
    }

    final int nCal = calibration?.sampleCountN ?? 0;
    final String calStatusLabel = switch (nCal) {
      0 => 'Uncalibrated device prior (N_cal = 0)',
      1 ||
      2 => 'Early device-local adjustment ($nCal clean windows — narrow scope)',
      _ =>
        'Locally calibrated on this device ($nCal clean windows; single-phone fit does not generalize)',
    };
    final String personalizationLabel = switch (nCal) {
      0 => 'Not enough reliable history yet',
      1 => 'Learning this phone (1 valid window)',
      2 => 'Learning this phone (2 valid windows)',
      _ => 'Personalized from $nCal valid windows',
    };
    final String personalizationSummary = switch (nCal) {
      0 =>
        'Using standard battery assumptions until you complete unplugged plans on this phone.',
      1 || 2 =>
        'Adjusting forecasts slowly for this phone from $nCal verified unplugged ${nCal == 1 ? "window" : "windows"}. Early estimates stay wide.',
      _ =>
        'Adapted to this phone from $nCal verified unplugged windows. Applies to this device only.',
    };

    final String coarseScope =
        capabilities?.coarseDeviceKey ??
        calibration?.coarseDeviceKey ??
        'Unprobed host';

    final personalizationAudit =
        PersonalizedCalibrationEvaluator.evaluateModelsZeroLeakage(
          completedCleanConfirmedRuns: completed,
          missionsById: missionsById,
          activeCalibration: calibration,
          capabilities: capabilities,
        );

    if (completed.length < minAccuracyRunCount) {
      final int validCount = completed.length;
      final String reason = validCount == 0
          ? 'No measured accuracy results yet ($pendingCount pending, $skippedCount skipped). Complete at least $minAccuracyRunCount non-overlapping unplugged plans on this phone to see measured accuracy.'
          : 'Only 1 valid completed plan recorded so far ($pendingCount pending, $skippedCount skipped). Complete at least $minAccuracyRunCount non-overlapping plans before showing aggregate error scores.';
      return MeasuredEvidenceMetrics(
        completedMeasuredCount: validCount,
        pendingMeasuredCount: pendingCount,
        skippedMeasuredCount: skippedCount,
        simulatedRunCount: strictlySimulatedCount,
        legacyExcludedCount: legacyCount,
        overlappingExcludedCount: overlapCount,
        excludedRuns: List.unmodifiable(excluded),
        personalizationLabel: personalizationLabel,
        personalizationSummary: personalizationSummary,
        coarseDeviceScope: coarseScope,
        calibrationStatusLabel: calStatusLabel,
        isLocallyCalibrated: nCal >= 3,
        insufficientReason: reason,
        personalizationAudit: personalizationAudit,
      );
    }

    double sumAbsErr = 0.0;
    double sumSqErr = 0.0;
    int hitCount = 0;
    int agreeCount = 0;
    int baselineMatchedCount = 0;
    double baselineSumAbsErr = 0.0;
    int reserveCrossings = 0;
    int? minWinMin;
    int? maxWinMin;

    for (final run in completed) {
      final double predDelta = (run.startSocPct - run.twinBaseEndSoc).clamp(
        0.0,
        100.0,
      );
      final double obsDelta = run.observedDeltaSocPct!;
      final double err = (obsDelta - predDelta).abs();
      sumAbsErr += err;
      sumSqErr += err * err;

      final int obsEnd = run.observedEndSocPct!;
      final double lowBound = math.min(run.twinLowEndSoc, run.twinHighEndSoc);
      final double highBound = math.max(run.twinLowEndSoc, run.twinHighEndSoc);
      if (obsEnd >= lowBound.floorToDouble() &&
          obsEnd <= highBound.ceilToDouble()) {
        hitCount++;
      }

      final bool predClearsReserve =
          run.riskBand == RiskBand.comfortable ||
          run.riskBand == RiskBand.tightMargin;
      final bool obsClearsReserve = obsEnd >= standardReservePct;
      if (predClearsReserve == obsClearsReserve) {
        agreeCount++;
      }

      if (obsEnd <= standardReservePct) {
        reserveCrossings++;
      }

      if (run.baselineEndSocPct != null) {
        final double basePredDelta = (run.startSocPct - run.baselineEndSocPct!)
            .clamp(0.0, 100.0);
        baselineSumAbsErr += (obsDelta - basePredDelta).abs();
        baselineMatchedCount++;
      }

      final int spanMin =
          ((run.observedEndEpochMs! - run.createdAtEpochMs) / 60000.0)
              .round()
              .clamp(1, 1440);
      minWinMin = minWinMin == null ? spanMin : math.min(minWinMin, spanMin);
      maxWinMin = maxWinMin == null ? spanMin : math.max(maxWinMin, spanMin);
    }

    final int n = completed.length;
    return MeasuredEvidenceMetrics(
      completedMeasuredCount: n,
      pendingMeasuredCount: pendingCount,
      skippedMeasuredCount: skippedCount,
      simulatedRunCount: strictlySimulatedCount,
      legacyExcludedCount: legacyCount,
      overlappingExcludedCount: overlapCount,
      excludedRuns: List.unmodifiable(excluded),
      personalizationLabel: personalizationLabel,
      personalizationSummary: personalizationSummary,
      coarseDeviceScope: coarseScope,
      calibrationStatusLabel: calStatusLabel,
      isLocallyCalibrated: nCal >= 3,
      windowedDeltaSocMaePct: sumAbsErr / n,
      windowedDeltaSocRmsePct: math.sqrt(sumSqErr / n),
      intervalHitCount: hitCount,
      feasibilityAgreedCount: agreeCount,
      matchedBaselineCount: baselineMatchedCount,
      matchedBaselineMaePct: baselineMatchedCount > 0
          ? baselineSumAbsErr / baselineMatchedCount
          : null,
      reserveCrossingCount: reserveCrossings,
      reserveCutoffNote: reserveCrossings > 0
          ? '$reserveCrossings/$n measured run(s) crossed $standardReservePct% reserve (observed at cutoff).'
          : '0/$n runs crossed $standardReservePct% reserve — sessions right-censored before cutoff (Li et al., 2018).',
      minWindowMinutes: minWinMin,
      maxWindowMinutes: maxWinMin,
      insufficientReason: null,
      personalizationAudit: personalizationAudit,
    );
  }
}
