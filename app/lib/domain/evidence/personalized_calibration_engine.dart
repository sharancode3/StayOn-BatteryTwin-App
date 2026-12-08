import 'dart:math' as math;

import 'package:equatable/equatable.dart';

import '../forecast/forecast_engine.dart';
import '../forecast/model_constants.dart';
import '../models/calibration_profile.dart';
import '../models/device_capability_profile.dart';
import '../models/forecast_run.dart';
import '../models/mission_plan.dart';
import '../models/provenance.dart';
import '../models/telemetry_snapshot.dart';

/// Out-of-sample accuracy summary for a candidate calibration strategy.
class ModelEvaluationStats extends Equatable {
  const ModelEvaluationStats({
    required this.modelId,
    required this.label,
    required this.runCount,
    required this.maePct,
    required this.rmsePct,
    required this.intervalHits,
  });

  final String modelId;
  final String label;
  final int runCount;
  final double maePct;
  final double rmsePct;
  final int intervalHits;

  double get empiricalCoverage => runCount > 0 ? intervalHits / runCount : 0.0;

  @override
  List<Object?> get props => [
    modelId,
    label,
    runCount,
    maePct,
    rmsePct,
    intervalHits,
  ];
}

/// Bounded context-specific calibration multiplier shrunk toward scalar `alpha_dev`.
class ContextCalibrationFactor extends Equatable {
  const ContextCalibrationFactor({
    required this.bucketKey,
    required this.bucketLabel,
    required this.sampleCount,
    required this.multiplier,
    required this.usesDevicePriorFallback,
    required this.sparseUncertaintyMult,
    this.outlierRejectedCount = 0,
  });

  final String bucketKey;
  final String bucketLabel;
  final int sampleCount;
  final double multiplier;
  final bool usesDevicePriorFallback;
  final double sparseUncertaintyMult;
  final int outlierRejectedCount;

  @override
  List<Object?> get props => [
    bucketKey,
    bucketLabel,
    sampleCount,
    multiplier,
    usesDevicePriorFallback,
    sparseUncertaintyMult,
    outlierRejectedCount,
  ];
}

/// Zero-leakage comparison between:
/// 1. Uncalibrated literature prior (`alpha = 1.0`),
/// 2. Existing scalar device factor (`alpha_dev`), and
/// 3. Candidate coarse-context shrunk calibration (`bt-hybrid-context-v1`).
class PersonalizationComparisonResult extends Equatable {
  const PersonalizationComparisonResult({
    required this.confirmedRunCount,
    required this.hasEnoughRunsForComparison,
    required this.statusMessage,
    this.priorStats,
    this.scalarStats,
    this.candidateStats,
    this.selectedModelId = 'scalar_alpha_dev',
    this.useContextCalibration = false,
    required this.selectionRationale,
    this.isEmpiricallyValidatedBand = false,
    this.intervalDisclaimer =
        'Low–High range is a modeled sensitivity band from research priors, not empirically calibrated odds.',
    this.contextFactors = const {},
    this.outlierRunIds = const [],
  });

  final int confirmedRunCount;
  final bool hasEnoughRunsForComparison;
  final String statusMessage;
  final ModelEvaluationStats? priorStats;
  final ModelEvaluationStats? scalarStats;
  final ModelEvaluationStats? candidateStats;
  final String selectedModelId;
  final bool useContextCalibration;
  final String selectionRationale;
  final bool isEmpiricallyValidatedBand;
  final String intervalDisclaimer;
  final Map<String, ContextCalibrationFactor> contextFactors;
  final List<String> outlierRunIds;

  @override
  List<Object?> get props => [
    confirmedRunCount,
    hasEnoughRunsForComparison,
    statusMessage,
    priorStats,
    scalarStats,
    candidateStats,
    selectedModelId,
    useContextCalibration,
    selectionRationale,
    isEmpiricallyValidatedBand,
    intervalDisclaimer,
    contextFactors,
    outlierRunIds,
  ];
}

/// Pure-domain personalization audit & bounded coarse-context calibration.
///
/// Key invariants:
/// - Never creates per-app-brand models; keys strictly by coarse workload
///   family and connectivity/camera tier.
/// - Never scores or promotes a candidate model on leaked training runs.
/// - Reports `Not enough confirmed runs yet` below
///   [minConfirmedRunsForValidationCompare].
/// - Only activates context multipliers when LORO validation proves lower MAE
///   and non-degrading RMSE vs simpler scalar `alpha_dev`.
abstract final class PersonalizedCalibrationEvaluator {
  static const int minConfirmedRunsForValidationCompare = 4;
  static const int minBucketSamplesForContextFactor = 3;
  static const double scalarShrinkagePriorWeight = 2.0;
  static const double bucketShrinkagePriorWeight = 4.0;
  static const double contextMultiplierMin = 0.65;
  static const double contextMultiplierMax = 1.60;
  static const double outlierRatioMin = 0.40;
  static const double outlierRatioMax = 2.50;
  static const double madOutlierZ = 2.5;
  static const double minMaeImprovementPctToPromote = 0.30;
  static const double sparseContextSpreadMult = 1.15;
  static const int minRunsForEmpiricallyCheckedBand = 10;
  static const double minEmpiricalCoverageToClaimBand = 0.70;

  /// Maps a plan or segment strictly to a coarse workload + context bucket,
  /// ignoring any user-supplied branded app labels.
  static (String bucketKey, String bucketLabel) coarseContextBucket({
    required MissionPlan plan,
    MissionSegment? segmentOverride,
  }) {
    final MissionSegment targetSeg;
    if (segmentOverride != null) {
      targetSeg = segmentOverride;
    } else {
      final nonStandby = plan.segments
          .where((s) => s.taskType != MissionTaskType.standby)
          .toList();
      if (nonStandby.isEmpty) {
        targetSeg = plan.segments.first;
      } else {
        targetSeg = (List<MissionSegment>.from(
          nonStandby,
        )..sort((a, b) => b.durationMin.compareTo(a.durationMin))).first;
      }
    }

    final bool isCellular =
        targetSeg.networkSignalTier == NetworkSignalTier.fourGGood ||
        targetSeg.networkSignalTier == NetworkSignalTier.fiveGGood ||
        targetSeg.networkSignalTier == NetworkSignalTier.cellularWeak;

    if (targetSeg.taskType == MissionTaskType.standby) {
      return ('standby|idle', 'Idle / Standby');
    }
    if (targetSeg.taskType == MissionTaskType.cameraVideo) {
      return ('camera_video|heavy', 'Camera & Video capture');
    }
    final netBucket = isCellular ? 'cellular' : 'wifi_offline';
    final netLabel = isCellular ? 'Cellular' : 'Wi-Fi/Offline';
    return (
      '${targetSeg.taskType.dbValue}|$netBucket',
      '${targetSeg.taskType.label} · $netLabel',
    );
  }

  /// Evaluates Uncalibrated Prior vs Scalar `alpha_dev` vs Coarse Context
  /// Calibration with strict Leave-One-Run-Out (no leakage) over non-overlapping,
  /// adherence-confirmed `completedClean` real-device runs.
  static PersonalizationComparisonResult evaluateModelsZeroLeakage({
    required List<ForecastRun> completedCleanConfirmedRuns,
    required Map<String, MissionPlan> missionsById,
    required CalibrationProfile? activeCalibration,
    required DeviceCapabilityProfile? capabilities,
  }) {
    final caps = capabilities ?? DeviceCapabilityProfile.unprobed();
    final eEff =
        activeCalibration?.effectiveEnergyMwh ??
        BtHybridConstants.defaultEffectiveEnergyMwh;

    // Filter strictly eligible real runs & sort chronologically.
    final candidates =
        completedCleanConfirmedRuns.where((r) {
            return !r.isSimulated &&
                r.provenance == ProvenanceKind.modelEstimate &&
                r.validationStatus == ValidationStatus.completedClean &&
                r.activityAdherence == ActivityAdherence.matchedPlan &&
                r.observedDeltaSocPct != null &&
                r.observedEndSocPct != null &&
                r.observedEndEpochMs != null &&
                r.observedEndEpochMs! > r.createdAtEpochMs;
          }).toList()
          ..sort((a, b) => a.createdAtEpochMs.compareTo(b.createdAtEpochMs));

    // Enforce non-overlapping windows so repeated polling doesn't leak time-slices.
    final List<ForecastRun> runs = [];
    int? maxEndMs;
    for (final r in candidates) {
      if (maxEndMs != null && r.createdAtEpochMs < maxEndMs) {
        continue;
      }
      runs.add(r);
      maxEndMs = r.observedEndEpochMs!;
    }

    if (runs.length < minConfirmedRunsForValidationCompare) {
      return PersonalizationComparisonResult(
        confirmedRunCount: runs.length,
        hasEnoughRunsForComparison: false,
        statusMessage: runs.isEmpty
            ? 'Not enough confirmed runs yet — confirm unplugged completed plans to compare personalized tuning.'
            : 'Not enough confirmed runs yet (${runs.length}/$minConfirmedRunsForValidationCompare adherence-confirmed runs). Using conservative device prior.',
        selectedModelId: (activeCalibration?.sampleCountN ?? 0) > 0
            ? 'scalar_alpha_dev'
            : 'prior',
        useContextCalibration: false,
        selectionRationale:
            'Waiting for at least $minConfirmedRunsForValidationCompare confirmed runs before scoring candidate context models.',
        isEmpiricallyValidatedBand: false,
      );
    }

    // Precompute prior (alpha = 1.0) prediction per run once from its own
    // static start conditions (zero cross-run parameter leakage).
    final List<_RunSample> samples = [];
    for (final run in runs) {
      final plan = missionsById[run.missionId];
      final double priorDelta = _predictPriorDeltaSoc(
        run: run,
        plan: plan,
        capabilities: caps,
        effectiveEnergyMwh: eEff,
      );
      final bucket = plan != null
          ? coarseContextBucket(plan: plan)
          : ('mixed_workload', 'Mixed workload');
      samples.add(
        _RunSample(
          run: run,
          bucketKey: bucket.$1,
          bucketLabel: bucket.$2,
          priorDeltaSoc: math.max(0.25, priorDelta),
          observedDeltaSoc: run.observedDeltaSocPct!,
        ),
      );
    }

    // Leave-One-Run-Out evaluation: for each held-out run h, train strictly on
    // runs j != h and predict run h out-of-sample.
    double priorAbs = 0.0, priorSq = 0.0;
    int priorHits = 0;
    double scalarAbs = 0.0, scalarSq = 0.0;
    int scalarHits = 0;
    double candAbs = 0.0, candSq = 0.0;
    int candHits = 0;

    for (int h = 0; h < samples.length; h++) {
      final heldOut = samples[h];
      final train = <_RunSample>[
        for (int j = 0; j < samples.length; j++)
          if (j != h) samples[j],
      ];

      final fit = _fitOnTrainingSlice(train);

      // 1. Generic Prior (alpha = 1.0)
      final p0 = heldOut.priorDeltaSoc;
      final e0 = (heldOut.observedDeltaSoc - p0).abs();
      priorAbs += e0;
      priorSq += e0 * e0;
      if (_withinBand(heldOut, p0, wideMult: 1.0)) priorHits++;

      // 2. Scalar alpha_dev fit strictly on train
      final p1 = (heldOut.priorDeltaSoc * fit.scalarAlpha).clamp(0.0, 100.0);
      final e1 = (heldOut.observedDeltaSoc - p1).abs();
      scalarAbs += e1;
      scalarSq += e1 * e1;
      if (_withinBand(heldOut, p1, wideMult: 1.0)) scalarHits++;

      // 3. Candidate context factor fit strictly on train
      final bucketFit = fit.factors[heldOut.bucketKey];
      final candAlpha =
          (bucketFit != null && !bucketFit.usesDevicePriorFallback)
          ? bucketFit.multiplier
          : fit.scalarAlpha;
      final sparseMult =
          (bucketFit == null || bucketFit.usesDevicePriorFallback)
          ? sparseContextSpreadMult
          : 1.0;
      final p2 = (heldOut.priorDeltaSoc * candAlpha).clamp(0.0, 100.0);
      final e2 = (heldOut.observedDeltaSoc - p2).abs();
      candAbs += e2;
      candSq += e2 * e2;
      if (_withinBand(heldOut, p2, wideMult: sparseMult)) candHits++;
    }

    final n = samples.length;
    final priorStats = ModelEvaluationStats(
      modelId: 'prior',
      label: 'Generic prior (alpha = 1.00)',
      runCount: n,
      maePct: priorAbs / n,
      rmsePct: math.sqrt(priorSq / n),
      intervalHits: priorHits,
    );
    final scalarStats = ModelEvaluationStats(
      modelId: 'scalar_alpha_dev',
      label: 'Device scalar (alpha_dev)',
      runCount: n,
      maePct: scalarAbs / n,
      rmsePct: math.sqrt(scalarSq / n),
      intervalHits: scalarHits,
    );
    final candidateStats = ModelEvaluationStats(
      modelId: 'context_calibrated',
      label: 'Context-shrunk model',
      runCount: n,
      maePct: candAbs / n,
      rmsePct: math.sqrt(candSq / n),
      intervalHits: candHits,
    );

    // Promote candidate ONLY if LORO MAE improves by >= 0.30%-pts and RMSE doesn't degrade.
    final bool scalarBeatsPrior =
        scalarStats.maePct <= priorStats.maePct - 0.10;
    final bool promoteCandidate =
        candidateStats.maePct <=
            scalarStats.maePct - minMaeImprovementPctToPromote &&
        candidateStats.rmsePct <= scalarStats.rmsePct;

    final String selectedId;
    final String rationale;
    final double selectedCov;
    if (promoteCandidate) {
      selectedId = 'context_calibrated';
      selectedCov = candidateStats.empiricalCoverage;
      rationale =
          'Leave-one-out validation across $n confirmed runs supports context tuning '
          '(MAE ${candidateStats.maePct.toStringAsFixed(1)}% vs scalar ${scalarStats.maePct.toStringAsFixed(1)}%).';
    } else if (scalarBeatsPrior) {
      selectedId = 'scalar_alpha_dev';
      selectedCov = scalarStats.empiricalCoverage;
      rationale =
          'Keeping simpler device scalar alpha_dev across $n runs '
          '(MAE ${scalarStats.maePct.toStringAsFixed(1)}% vs generic ${priorStats.maePct.toStringAsFixed(1)}%); '
          'context buckets have not improved validation enough yet.';
    } else {
      selectedId = 'prior';
      selectedCov = priorStats.empiricalCoverage;
      rationale =
          'Keeping uncalibrated generic prior across $n runs because personalization did not yet improve validation MAE '
          '(${scalarStats.maePct.toStringAsFixed(1)}% vs prior ${priorStats.maePct.toStringAsFixed(1)}%).';
    }

    final fullFit = _fitOnTrainingSlice(samples);
    final bool bandChecked =
        n >= minRunsForEmpiricallyCheckedBand &&
        selectedCov >= minEmpiricalCoverageToClaimBand;

    return PersonalizationComparisonResult(
      confirmedRunCount: n,
      hasEnoughRunsForComparison: true,
      statusMessage:
          'Evaluated across $n non-overlapping adherence-confirmed runs via leave-one-run-out validation.',
      priorStats: priorStats,
      scalarStats: scalarStats,
      candidateStats: candidateStats,
      selectedModelId: selectedId,
      useContextCalibration: promoteCandidate,
      selectionRationale: rationale,
      isEmpiricallyValidatedBand: bandChecked,
      intervalDisclaimer: bandChecked
          ? 'Empirically checked Low–High coverage: ${(selectedCov * 100).round()}% across $n runs.'
          : 'Low–High range is a modeled sensitivity band from research priors (${(selectedCov * 100).round()}% hit rate on $n runs; not empirically calibrated odds).',
      contextFactors: fullFit.factors,
      outlierRunIds: fullFit.outlierRunIds,
    );
  }

  /// Resolves per-segment multipliers strictly when context calibration passed
  /// out-of-sample promotion; returns `null` when simpler scalar `alpha_dev`
  /// should remain in charge.
  static Map<int, double>? segmentAlphaOverridesForPlan({
    required MissionPlan plan,
    required CalibrationProfile scalarProfile,
    required PersonalizationComparisonResult audit,
  }) {
    if (!audit.useContextCalibration) return null;
    final Map<int, double> overrides = {};
    for (int i = 0; i < plan.segments.length; i++) {
      final bucket = coarseContextBucket(
        plan: plan,
        segmentOverride: plan.segments[i],
      );
      final factor = audit.contextFactors[bucket.$1];
      if (factor != null && !factor.usesDevicePriorFallback) {
        overrides[i] = factor.multiplier;
      } else {
        overrides[i] = scalarProfile.alphaDev;
      }
    }
    return overrides.isEmpty ? null : overrides;
  }

  static _TrainingFit _fitOnTrainingSlice(List<_RunSample> train) {
    final List<_RunSample> inBounds = [];
    final List<String> outlierIds = [];

    for (final s in train) {
      final r = s.observedDeltaSoc / s.priorDeltaSoc;
      if (r < outlierRatioMin || r > outlierRatioMax) {
        outlierIds.add(s.run.runId);
      } else {
        inBounds.add(s);
      }
    }

    // Group in-bounds runs by coarse context bucket before applying the robust
    // MAD outlier screen so distinct workload/network regimes do not mask or
    // reject one another as global outliers.
    final Map<String, List<_RunSample>> inBoundsByBucket = {};
    final Map<String, String> labels = {};
    for (final s in inBounds) {
      inBoundsByBucket.putIfAbsent(s.bucketKey, () => []).add(s);
      labels[s.bucketKey] = s.bucketLabel;
    }

    final List<_RunSample> clean = [];
    final Map<String, List<_RunSample>> byBucket = {};
    for (final entry in inBoundsByBucket.entries) {
      final key = entry.key;
      final group = entry.value;
      final List<_RunSample> cleanGroup = [];
      if (group.length >= 4) {
        final sorted = [
          for (final s in group) s.observedDeltaSoc / s.priorDeltaSoc,
        ]..sort();
        final med = _median(sorted);
        final absDevs = [for (final x in sorted) (x - med).abs()]..sort();
        final mad = math.max(0.08, _median(absDevs) * 1.4826);
        for (final s in group) {
          final r = s.observedDeltaSoc / s.priorDeltaSoc;
          if ((r - med).abs() > madOutlierZ * mad) {
            outlierIds.add(s.run.runId);
          } else {
            cleanGroup.add(s);
            clean.add(s);
          }
        }
      } else {
        cleanGroup.addAll(group);
        clean.addAll(group);
      }
      if (cleanGroup.isNotEmpty) {
        byBucket[key] = cleanGroup;
      }
    }

    final double sumRatios = clean.fold<double>(
      0.0,
      (sum, s) => sum + (s.observedDeltaSoc / s.priorDeltaSoc),
    );
    final double scalarAlpha =
        ((scalarShrinkagePriorWeight * 1.0 + sumRatios) /
                (scalarShrinkagePriorWeight + clean.length))
            .clamp(
              BtHybridConstants.minAlphaDev,
              BtHybridConstants.maxAlphaDev,
            );

    final Map<String, ContextCalibrationFactor> factors = {};
    for (final entry in byBucket.entries) {
      final key = entry.key;
      final group = entry.value;
      final int nB = group.length;
      final bool fallback = nB < minBucketSamplesForContextFactor;
      final double bSum = group.fold<double>(
        0.0,
        (sum, s) => sum + (s.observedDeltaSoc / s.priorDeltaSoc),
      );
      final double shrunk = fallback
          ? scalarAlpha
          : ((bucketShrinkagePriorWeight * scalarAlpha + bSum) /
                    (bucketShrinkagePriorWeight + nB))
                .clamp(contextMultiplierMin, contextMultiplierMax);

      factors[key] = ContextCalibrationFactor(
        bucketKey: key,
        bucketLabel: labels[key] ?? key,
        sampleCount: nB,
        multiplier: shrunk,
        usesDevicePriorFallback: fallback,
        sparseUncertaintyMult: fallback ? sparseContextSpreadMult : 1.0,
      );
    }

    return _TrainingFit(
      scalarAlpha: scalarAlpha,
      factors: factors,
      outlierRunIds: outlierIds,
    );
  }

  static double _predictPriorDeltaSoc({
    required ForecastRun run,
    required MissionPlan? plan,
    required DeviceCapabilityProfile capabilities,
    required double effectiveEnergyMwh,
  }) {
    if (plan == null) {
      return (run.startSocPct - run.twinBaseEndSoc).clamp(0.25, 100.0);
    }
    final anchorSnap = TelemetrySnapshot.fromRawPlatform(
      snapshotId: 'prior_eval_${run.runId}',
      sourceType: TelemetrySource.liveDevice,
      capturedAtEpochMs: run.createdAtEpochMs,
      elapsedRealtimeMs: 60000,
      freshnessState: FreshnessState.fresh,
      rawCapacityPct: run.startSocPct,
      chargeState: ChargeState.discharging,
      plugSource: PlugSource.unplugged,
      rawVoltageMv: 3850,
      isOsPowerSaveMode: false,
      networkTransport: NetTransport.wifi,
    );
    final res = ForecastEngine.run(
      runId: 'loro_prior_${run.runId}',
      currentSnapshot: anchorSnap,
      capabilities: capabilities,
      missionPlan: plan,
      calibration: CalibrationProfile(
        coarseDeviceKey: capabilities.coarseDeviceKey,
        alphaDev: 1.0,
        sampleCountN: 0,
        effectiveEnergyMwh: effectiveEnergyMwh,
        lastUpdatedEpochMs: run.createdAtEpochMs,
      ),
      trailingSamples: const [],
    );
    return (run.startSocPct - res.baseEndSoc).clamp(0.25, 100.0);
  }

  static bool _withinBand(
    _RunSample s,
    double predictedDelta, {
    required double wideMult,
  }) {
    final double baseHalf = math.max(
      2.5,
      ((s.run.twinHighEndSoc - s.run.twinLowEndSoc).abs() / 2.0) * wideMult,
    );
    return (s.observedDeltaSoc - predictedDelta).abs() <= baseHalf;
  }

  static double _median(List<double> sorted) {
    if (sorted.isEmpty) return 1.0;
    final mid = sorted.length ~/ 2;
    if (sorted.length.isOdd) return sorted[mid];
    return (sorted[mid - 1] + sorted[mid]) / 2.0;
  }
}

class _RunSample {
  const _RunSample({
    required this.run,
    required this.bucketKey,
    required this.bucketLabel,
    required this.priorDeltaSoc,
    required this.observedDeltaSoc,
  });

  final ForecastRun run;
  final String bucketKey;
  final String bucketLabel;
  final double priorDeltaSoc;
  final double observedDeltaSoc;
}

class _TrainingFit {
  const _TrainingFit({
    required this.scalarAlpha,
    required this.factors,
    required this.outlierRunIds,
  });

  final double scalarAlpha;
  final Map<String, ContextCalibrationFactor> factors;
  final List<String> outlierRunIds;
}
