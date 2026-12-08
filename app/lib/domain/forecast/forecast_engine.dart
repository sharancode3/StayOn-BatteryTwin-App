import 'dart:math' as math;

import '../models/calibration_profile.dart';
import '../models/device_capability_profile.dart';
import '../models/mission_plan.dart';
import '../models/provenance.dart';
import '../models/telemetry_snapshot.dart';
import 'baseline_predictor.dart';
import 'forecast_models.dart';
import 'model_constants.dart';
import 'uncertainty_sampler.dart';
import 'workload_catalog.dart';

/// Pure deterministic `bt-hybrid-v1.0` forecast engine (`03-TRD.md` §8 &
/// `08-research-model-evaluation.md` §4).
///
/// Combines Stage 0 Baseline extrapolation, Stage 1 segmented subsystem energy
/// integration, and Stage 2 stratified LHS uncertainty with zero side effects.
abstract final class ForecastEngine {
  static MissionForecastResult run({
    required String runId,
    required TelemetrySnapshot currentSnapshot,
    required DeviceCapabilityProfile capabilities,
    required MissionPlan missionPlan,
    required CalibrationProfile calibration,
    required List<TelemetrySnapshot> trailingSamples,
    int? seed,
    SignalQuality? signalOverride,
    double? simulatedBaselineRateOverridePctPerHr,
    bool forceSimulatedProvenance = false,
    Map<int, double>? segmentAlphaOverrides,
    String? calibrationMethodNote,
  }) {
    if (!currentSnapshot.socPct.isAvailable) {
      throw ArgumentError(
        'Cannot run mission forecast when starting SOC is unavailable',
      );
    }

    final sw = Stopwatch()..start();

    final bool isReplay =
        currentSnapshot.sourceType == TelemetrySource.replayScenario;
    final bool isSimulatedOutput = isReplay || forceSimulatedProvenance;
    final int resolvedSeed =
        seed ??
        _deriveDeterministicSeed(
          missionPlan.missionId,
          BtHybridConstants.modelVersion,
          currentSnapshot.socPct.value!,
        );

    final paddedPlan = missionPlan.withStandbyPadding();
    final int startSoc = currentSnapshot.socPct.value!;
    final double eEffMwh = calibration.effectiveEnergyMwh;

    // 1. Stage 0 Baseline (or explicit simulated reference on replay fixtures)
    final BaselineProjection baseline;
    if (isReplay) {
      if (simulatedBaselineRateOverridePctPerHr != null &&
          simulatedBaselineRateOverridePctPerHr > 0) {
        final r = simulatedBaselineRateOverridePctPerHr;
        final projEnd = math.max(
          0.0,
          startSoc - r * (paddedPlan.horizonMin / 60.0),
        );
        baseline = BaselineProjection(
          status: BaselineStatus.valid,
          provenance: ProvenanceKind.simulated,
          confidence: ConfidenceBand.low,
          ratePctPerHr: r,
          lowRatePctPerHr: r * 0.80,
          highRatePctPerHr: r * 1.20,
          projectedEndSocPct: projEnd,
          tteLowHours:
              math.max(0.0, startSoc - paddedPlan.reserveSocPct) / (r * 1.20),
          tteHighHours:
              math.max(0.0, startSoc - paddedPlan.reserveSocPct) / (r * 0.80),
          reason: 'Simulated pre-mission recent-rate baseline for comparison',
        );
      } else {
        baseline = BaselineProjection.insufficient(
          reason: 'Baseline disabled during isolated replay fixture',
          provenance: ProvenanceKind.simulated,
        );
      }
    } else {
      baseline = BaselinePredictor.predict(
        currentSnapshot: currentSnapshot,
        trailingSamples: trailingSamples,
        capabilities: capabilities,
        calibration: calibration,
        horizonMin: paddedPlan.horizonMin,
        reserveSocPct: paddedPlan.reserveSocPct,
      );
    }

    // 2. Stage 1 Subsystem Priors per segment
    final List<SegmentSubsystemPower> segPowers = [
      for (final seg in paddedPlan.segments)
        WorkloadCatalog.segmentPower(
          segment: seg,
          snapshot: currentSnapshot,
          signalOverride: signalOverride,
        ),
    ];

    // Nominal subsystem energy attribution across mission at multiplier = 1.0
    final attribution = _integrateDeterministic(
      startSoc: startSoc.toDouble(),
      segments: paddedPlan.segments,
      segmentPowers: segPowers,
      alphaDev: calibration.alphaDev,
      effectiveEnergyMwh: eEffMwh,
      perturbationMultiplier: 1.0,
      stepMinutes: paddedPlan.horizonMin <= 240 ? 1 : 5,
      segmentAlphaOverrides: segmentAlphaOverrides,
      captureSegmentSummaries: true,
    );

    // 3. Stage 2 Stratified LHS Uncertainty (K = 250)
    final lhs = UncertaintySampler.buildSamplingPlan(
      plan: paddedPlan,
      snapshot: currentSnapshot,
      capabilities: capabilities,
      calibration: calibration,
      seed: resolvedSeed,
    );

    final int stepMin = paddedPlan.horizonMin <= 240 ? 1 : 5;
    final List<double> endDraws = List<double>.filled(
      lhs.multipliers.length,
      0,
    );

    // Track boundary minute offsets for chart/table checkpoints.
    final List<int> checkpointMinutes = <int>[0];
    int cursor = 0;
    for (final seg in paddedPlan.segments) {
      cursor += seg.durationMin;
      if (checkpointMinutes.last != cursor) {
        checkpointMinutes.add(cursor);
      }
    }

    final Map<int, List<double>> checkpointSamples = {
      for (final m in checkpointMinutes) m: <double>[],
    };

    for (int i = 0; i < lhs.multipliers.length; i++) {
      final run = _integrateDeterministic(
        startSoc: startSoc.toDouble(),
        segments: paddedPlan.segments,
        segmentPowers: segPowers,
        alphaDev: calibration.alphaDev,
        effectiveEnergyMwh: eEffMwh,
        perturbationMultiplier: lhs.multipliers[i],
        stepMinutes: stepMin,
        checkpointMinutes: checkpointMinutes,
        segmentAlphaOverrides: segmentAlphaOverrides,
      );
      endDraws[i] = run.endSocPct;
      for (final m in checkpointMinutes) {
        checkpointSamples[m]!.add(run.checkpoints[m] ?? run.endSocPct);
      }
    }

    endDraws.sort();
    final double lowEnd = UncertaintySampler.quantile(endDraws, 0.10);
    final double baseEnd = UncertaintySampler.quantile(endDraws, 0.50);
    final double highEnd = UncertaintySampler.quantile(endDraws, 0.90);

    final RiskBand riskBand = UncertaintySampler.classifyRisk(
      lowEndSoc: lowEnd,
      baseEndSoc: baseEnd,
      highEndSoc: highEnd,
      reserveSocPct: paddedPlan.reserveSocPct,
    );

    final List<ForecastPoint> trajectory = <ForecastPoint>[];
    for (final m in checkpointMinutes) {
      final pts = checkpointSamples[m]!..sort();
      final double? bSoc = baseline.isAvailable && baseline.ratePctPerHr != null
          ? math.max(0.0, startSoc - baseline.ratePctPerHr! * (m / 60.0))
          : null;
      trajectory.add(
        ForecastPoint(
          minuteOffset: m,
          lowSocPct: UncertaintySampler.quantile(pts, 0.10),
          baseSocPct: UncertaintySampler.quantile(pts, 0.50),
          highSocPct: UncertaintySampler.quantile(pts, 0.90),
          baselineSocPct: bSoc,
        ),
      );
    }

    final List<String> assumptions = <String>[
      if (calibration.sampleCountN == 0)
        capabilities.supportsChargeCounter
            ? 'Uncalibrated research prior (alpha_dev = 1.00; CHARGE_COUNTER-assisted reference ~${eEffMwh.round()} mWh).'
            : 'Uncalibrated research prior (alpha_dev = 1.00; relative % estimate only — exact pack mWh unavailable without CHARGE_COUNTER).',
      if (calibration.sampleCountN > 0)
        'Locally calibrated alpha_dev = ${calibration.alphaDev.toStringAsFixed(2)} across ${calibration.sampleCountN} clean window(s).',
      ?calibrationMethodNote,
      if (calibration.sampleCountN < 10)
        'Range note: Low–High band reflects research-prior & context sensitivity, not an empirically calibrated probability interval.',
      if (currentSnapshot.isChargingOrPlugged)
        'Phone is currently charging — forecast assumes unplugging now at $startSoc%.',
      if (!capabilities.supportsChargeCounter)
        'Fuel-gauge CHARGE_COUNTER unsupported — operating in 1% integer SOC mode (+15% variance; no mWh claims).',
      if (snapshotIsStaleOrAging(currentSnapshot))
        'Snapshot freshness is ${currentSnapshot.freshnessState.label}; recent baseline reliability downgraded.',
    ];

    final String dataQualitySummary = _buildQualitySummary(
      snapshot: currentSnapshot,
      capabilities: capabilities,
      calibration: calibration,
    );

    final String divergenceExplanation = _buildDivergenceExplanation(
      baseline: baseline,
      baseEndSoc: baseEnd,
      paddedPlan: paddedPlan,
      breakdown: attribution.breakdown,
    );

    sw.stop();

    return MissionForecastResult(
      runId: runId,
      missionId: paddedPlan.missionId,
      modelVersion: BtHybridConstants.modelVersion,
      seed: resolvedSeed,
      provenance: isSimulatedOutput
          ? ProvenanceKind.simulated
          : ProvenanceKind.modelEstimate,
      isSimulated: isSimulatedOutput,
      startSocPct: startSoc,
      reserveSocPct: paddedPlan.reserveSocPct,
      horizonMin: paddedPlan.horizonMin,
      baselineProjection: baseline,
      lowEndSoc: lowEnd,
      baseEndSoc: baseEnd,
      highEndSoc: highEnd,
      riskBand: riskBand,
      confidenceBand: lhs.confidenceBand,
      confidenceRationale: lhs.confidenceRationale,
      dataQualitySummary: dataQualitySummary,
      divergenceExplanation: divergenceExplanation,
      assumptions: assumptions,
      uncertaintyDrivers: lhs.drivers,
      subsystemBreakdown: attribution.breakdown,
      trajectory: trajectory,
      sigmaTotal: lhs.sigmaTotal,
      computedDurationUs: sw.elapsedMicroseconds,
      startSampleId: isSimulatedOutput ? null : currentSnapshot.snapshotId,
      segmentSummaries: attribution.segmentSummaries,
    );
  }

  static bool snapshotIsStaleOrAging(TelemetrySnapshot s) =>
      s.freshnessState != FreshnessState.fresh;

  static int _deriveDeterministicSeed(
    String missionId,
    String modelVersion,
    int startSoc,
  ) {
    int hash = 2166136261;
    for (final codeUnit in '$missionId|$modelVersion|$startSoc'.codeUnits) {
      hash ^= codeUnit;
      hash = (hash * 16777619) & 0x7fffffff;
    }
    return hash == 0 ? BtHybridConstants.defaultSeed : hash;
  }

  static _IntegrationOutput _integrateDeterministic({
    required double startSoc,
    required List<MissionSegment> segments,
    required List<SegmentSubsystemPower> segmentPowers,
    required double alphaDev,
    required double effectiveEnergyMwh,
    required double perturbationMultiplier,
    required int stepMinutes,
    List<int>? checkpointMinutes,
    Map<int, double>? segmentAlphaOverrides,
    bool captureSegmentSummaries = false,
  }) {
    double soc = startSoc.clamp(0.0, 100.0);
    double elapsedMin = 0.0;
    double baseMwh = 0.0;
    double displayMwh = 0.0;
    double cpuMwh = 0.0;
    double networkMwh = 0.0;
    double locationMwh = 0.0;
    double cameraMwh = 0.0;

    final Map<int, double> recorded = <int, double>{
      if (checkpointMinutes != null && checkpointMinutes.contains(0)) 0: soc,
    };

    final List<SegmentTimelineSummary> rawSegments = [];
    int segEndMinute = 0;
    for (int i = 0; i < segments.length; i++) {
      final seg = segments[i];
      final power = segmentPowers[i];
      final segStartMin = segEndMinute;
      final segStartSoc = soc;
      segEndMinute += seg.durationMin;

      final double segAlpha = segmentAlphaOverrides?[i] ?? alphaDev;
      final double baseNominalMw = power.nominalPowerMw(segAlpha);
      double remaining = seg.durationMin.toDouble();

      while (remaining > 0) {
        final double dtMin = math.min(stepMinutes.toDouble(), remaining);
        final double dtHours = dtMin / 60.0;

        final double perturbedNominalMw =
            baseNominalMw * perturbationMultiplier;
        final double lowSocMult = WorkloadCatalog.lowSocMultiplier(
          currentSocPct: soc,
          nominalPowerMw: perturbedNominalMw,
        );
        final double totalMw = perturbedNominalMw * lowSocMult;
        final double dSoc = (totalMw * dtHours / effectiveEnergyMwh) * 100.0;
        soc = math.max(0.0, soc - dSoc);

        if (checkpointMinutes == null) {
          final double scale =
              segAlpha * power.thermalMultiplier * lowSocMult * dtHours;
          baseMwh += power.baseMw * scale;
          displayMwh += power.displayMw * scale;
          cpuMwh += power.cpuMw * scale;
          networkMwh += power.networkMw * scale;
          locationMwh += power.locationMw * scale;
          cameraMwh += power.cameraMw * scale;
        }

        remaining -= dtMin;
        elapsedMin += dtMin;
      }

      if (captureSegmentSummaries) {
        final double segDelta = (segStartSoc - soc).clamp(0.0, 100.0);
        rawSegments.add(
          SegmentTimelineSummary(
            seqOrder: seg.seqOrder,
            displayLabel: seg.effectiveLabel,
            taskType: seg.taskType,
            startMin: segStartMin,
            endMin: segEndMinute,
            durationMin: seg.durationMin,
            startSocPct: segStartSoc,
            endSocPct: soc,
            modeledDeltaSocPct: segDelta,
            sharePct: 0.0,
            isStandbyPadding: seg.isStandbyPadding,
            priority: seg.priority,
            networkSignalTier: seg.networkSignalTier,
            brightnessTier: seg.brightnessTier,
            cameraTier: seg.cameraTier,
            thermalAssumption: seg.thermalAssumption,
          ),
        );
      }

      if (checkpointMinutes != null) {
        final roundedMinute = elapsedMin.round();
        if (checkpointMinutes.contains(roundedMinute)) {
          recorded[roundedMinute] = soc;
        } else if (checkpointMinutes.contains(segEndMinute)) {
          recorded[segEndMinute] = soc;
        }
      }
    }

    final double totalSegDelta = rawSegments.fold<double>(
      0.0,
      (s, e) => s + e.modeledDeltaSocPct,
    );
    final List<SegmentTimelineSummary> normalizedSegments =
        captureSegmentSummaries
        ? [
            for (final seg in rawSegments)
              SegmentTimelineSummary(
                seqOrder: seg.seqOrder,
                displayLabel: seg.displayLabel,
                taskType: seg.taskType,
                startMin: seg.startMin,
                endMin: seg.endMin,
                durationMin: seg.durationMin,
                startSocPct: seg.startSocPct,
                endSocPct: seg.endSocPct,
                modeledDeltaSocPct: seg.modeledDeltaSocPct,
                sharePct: totalSegDelta > 0.0
                    ? (seg.modeledDeltaSocPct / totalSegDelta)
                    : (1.0 / rawSegments.length),
                isStandbyPadding: seg.isStandbyPadding,
                priority: seg.priority,
                networkSignalTier: seg.networkSignalTier,
                brightnessTier: seg.brightnessTier,
                cameraTier: seg.cameraTier,
                thermalAssumption: seg.thermalAssumption,
              ),
          ]
        : const [];

    return _IntegrationOutput(
      endSocPct: soc,
      checkpoints: recorded,
      segmentSummaries: normalizedSegments,
      breakdown: SubsystemBreakdown(
        baseMwh: baseMwh,
        displayMwh: displayMwh,
        cpuMwh: cpuMwh,
        networkMwh: networkMwh,
        locationMwh: locationMwh,
        cameraMwh: cameraMwh,
      ),
    );
  }

  static String _buildQualitySummary({
    required TelemetrySnapshot snapshot,
    required DeviceCapabilityProfile capabilities,
    required CalibrationProfile calibration,
  }) {
    if (snapshot.sourceType == TelemetrySource.replayScenario) {
      return 'Deterministic Replay (Simulated — isolated from real device calibration).';
    }
    final sensorPart = capabilities.supportsChargeCounter
        ? 'CHARGE_COUNTER + CAPACITY % active'
        : '1% integer CAPACITY mode (fuel-gauge counter unavailable)';
    final calPart = calibration.sampleCountN == 0
        ? 'Uncalibrated prior (N_cal = 0)'
        : 'N_cal = ${calibration.sampleCountN} (alpha_dev = ${calibration.alphaDev.toStringAsFixed(2)})';
    return '$sensorPart • ${snapshot.freshnessState.label} • $calPart';
  }

  static String _driverPlainLabel(String key) {
    return switch (key) {
      'camera' => 'camera and video use',
      'display' => 'screen brightness',
      'network' => 'mobile or Wi-Fi signal',
      'cpu' => 'active apps',
      'location' => 'GPS navigation',
      _ => 'background standby',
    };
  }

  static String _buildDivergenceExplanation({
    required BaselineProjection baseline,
    required double baseEndSoc,
    required MissionPlan paddedPlan,
    required SubsystemBreakdown breakdown,
  }) {
    final shares = breakdown.shares.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final topDriverKey = shares.isNotEmpty ? shares.first.key : 'base';
    final topDriverLabel = _driverPlainLabel(topDriverKey);

    if (!baseline.isAvailable || baseline.projectedEndSocPct == null) {
      return 'Recent drain history is unavailable (${baseline.reason ?? "not enough steady unplugged readings"}), so this estimate models your ${paddedPlan.horizonMin}-minute plan led by $topDriverLabel.';
    }

    final diff = baseline.projectedEndSocPct! - baseEndSoc;
    if (diff >= 3.0) {
      return 'Recent drain alone expects lighter use (${baseline.ratePctPerHr!.toStringAsFixed(1)}%/h -> ${baseline.projectedEndSocPct!.toStringAsFixed(1)}%), while your planned $topDriverLabel is heavier and brings the estimate down to ${baseEndSoc.toStringAsFixed(1)}%.';
    }
    if (diff <= -3.0) {
      return 'Your planned activities lean lighter ($topDriverLabel) than your recent ${baseline.ratePctPerHr!.toStringAsFixed(1)}%/h drain rate.';
    }
    return 'Your planned activities closely match your recent ${baseline.ratePctPerHr!.toStringAsFixed(1)}%/h drain rate.';
  }
}

class _IntegrationOutput {
  const _IntegrationOutput({
    required this.endSocPct,
    required this.checkpoints,
    required this.breakdown,
    this.segmentSummaries = const [],
  });

  final double endSocPct;
  final Map<int, double> checkpoints;
  final SubsystemBreakdown breakdown;
  final List<SegmentTimelineSummary> segmentSummaries;
}
