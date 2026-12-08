import 'dart:math' as math;

import '../models/calibration_profile.dart';
import '../models/device_capability_profile.dart';
import '../models/forecast_run.dart';
import '../models/mission_plan.dart';
import '../models/provenance.dart';
import '../models/telemetry_snapshot.dart';
import 'model_constants.dart';
import 'workload_catalog.dart';

class LhsSamplingSummary {
  const LhsSamplingSummary({
    required this.multipliers,
    required this.sigmaTotal,
    required this.sigmaContext,
    required this.drivers,
    required this.confidenceBand,
    required this.confidenceRationale,
  });

  final List<double> multipliers;
  final double sigmaTotal;
  final double sigmaContext;
  final List<UncertaintyDriverEntry> drivers;
  final ConfidenceBand confidenceBand;
  final String confidenceRationale;
}

/// Deterministic stratified Latin Hypercube Sampling (`K = 250`) and risk/confidence
/// classifier for `bt-hybrid-v1.0` (`03-TRD.md` §8 & `08-research-model-evaluation.md` §4.2).
abstract final class UncertaintySampler {
  // Acklam rational approximation coefficients for inverse standard normal CDF.
  static const double _a1 = -3.969683028665376e+01;
  static const double _a2 = 2.209460984245205e+02;
  static const double _a3 = -2.759285104469687e+02;
  static const double _a4 = 1.383577518672690e+02;
  static const double _a5 = -3.066479806614716e+01;
  static const double _a6 = 2.506628277459239e+00;

  static const double _b1 = -5.447609879822406e+01;
  static const double _b2 = 1.615858368580409e+02;
  static const double _b3 = -1.556989798598866e+02;
  static const double _b4 = 6.680131188771972e+01;
  static const double _b5 = -1.328068155288572e+01;

  static const double _c1 = -7.784894002430293e-03;
  static const double _c2 = -3.223964580411365e-01;
  static const double _c3 = -2.400758277161838e+00;
  static const double _c4 = -2.549732539343734e+00;
  static const double _c5 = 4.374664141464968e+00;
  static const double _c6 = 2.938163982698783e+00;

  static const double _d1 = 7.784695709041462e-03;
  static const double _d2 = 3.224671290700398e-01;
  static const double _d3 = 2.445134137142996e+00;
  static const double _d4 = 3.754408661907416e+00;

  static const double _pLow = 0.02425;
  static const double _pHigh = 1.0 - _pLow;

  /// Pure Dart inverse standard normal CDF accurate to < 1.15e-9.
  static double inverseNormalCdf(double p) {
    final x = p.clamp(1e-9, 1.0 - 1e-9);
    if (x < _pLow) {
      final q = math.sqrt(-2.0 * math.log(x));
      return (((((_c1 * q + _c2) * q + _c3) * q + _c4) * q + _c5) * q + _c6) /
          ((((_d1 * q + _d2) * q + _d3) * q + _d4) * q + 1.0);
    }
    if (x <= _pHigh) {
      final q = x - 0.5;
      final r = q * q;
      return (((((_a1 * r + _a2) * r + _a3) * r + _a4) * r + _a5) * r + _a6) *
          q /
          (((((_b1 * r + _b2) * r + _b3) * r + _b4) * r + _b5) * r + 1.0);
    }
    final q = math.sqrt(-2.0 * math.log(1.0 - x));
    return -(((((_c1 * q + _c2) * q + _c3) * q + _c4) * q + _c5) * q + _c6) /
        ((((_d1 * q + _d2) * q + _d3) * q + _d4) * q + 1.0);
  }

  static double contextSigmaForPlan(MissionPlan plan) {
    double maxSigma = BtHybridConstants.sigmaCtxWifiOrOffline;
    for (final seg in plan.segments) {
      if (seg.taskType == MissionTaskType.standby) continue;
      final segSigma = switch (seg.networkSignalTier) {
        NetworkSignalTier.wifiGood ||
        NetworkSignalTier.offline => BtHybridConstants.sigmaCtxWifiOrOffline,
        NetworkSignalTier.fourGGood ||
        NetworkSignalTier.fiveGGood => BtHybridConstants.sigmaCtxGoodCellular,
        NetworkSignalTier.cellularWeak =>
          BtHybridConstants.sigmaCtxWeakCellular,
      };
      if (segSigma > maxSigma) maxSigma = segSigma;
    }
    return maxSigma;
  }

  static LhsSamplingSummary buildSamplingPlan({
    required MissionPlan plan,
    required TelemetrySnapshot snapshot,
    required DeviceCapabilityProfile capabilities,
    required CalibrationProfile calibration,
    required int seed,
  }) {
    final List<UncertaintyDriverEntry> drivers = <UncertaintyDriverEntry>[];

    final double sigmaCtx = contextSigmaForPlan(plan);
    final double priorVar =
        math.pow(BtHybridConstants.sigmaPriorColdStart, 2) /
        (1.0 + (calibration.sampleCountN / BtHybridConstants.shrinkageN0));
    double sigmaTotal = math.sqrt(priorVar + math.pow(sigmaCtx, 2));

    if (calibration.sampleCountN == 0) {
      drivers.add(
        const UncertaintyDriverEntry(
          code: 'UNCALIBRATED_PRIOR',
          label: 'Uncalibrated device prior (N_cal = 0)',
          impactLevel: 'high',
        ),
      );
    } else if (calibration.sampleCountN < 5) {
      drivers.add(
        UncertaintyDriverEntry(
          code: 'LIMITED_CALIBRATION',
          label:
              'Early calibration (${calibration.sampleCountN} clean windows)',
          impactLevel: 'medium',
        ),
      );
    }

    if (sigmaCtx >= BtHybridConstants.sigmaCtxWeakCellular) {
      drivers.add(
        const UncertaintyDriverEntry(
          code: 'WEAK_CELLULAR_UPLINK',
          label: 'Weak cellular / retrying radio variance',
          impactLevel: 'high',
        ),
      );
    } else if (sigmaCtx >= BtHybridConstants.sigmaCtxGoodCellular) {
      drivers.add(
        const UncertaintyDriverEntry(
          code: 'CELLULAR_RADIO_VARIANCE',
          label: 'Active 4G/5G cellular uplink variance',
          impactLevel: 'medium',
        ),
      );
    }

    if (!capabilities.supportsChargeCounter) {
      sigmaTotal *= BtHybridConstants.missingChargeCounterSpreadMult;
      drivers.add(
        const UncertaintyDriverEntry(
          code: 'PCT_ONLY_QUANTIZATION',
          label: '1% integer SOC hardware without CHARGE_COUNTER',
          impactLevel: 'medium',
        ),
      );
    }

    if (snapshot.freshnessState == FreshnessState.stale) {
      sigmaTotal *= BtHybridConstants.staleHistorySpreadMult;
      drivers.add(
        const UncertaintyDriverEntry(
          code: 'STALE_TELEMETRY',
          label: 'Stale history gap (> 30 min or interrupted)',
          impactLevel: 'high',
        ),
      );
    }

    final thermMult = WorkloadCatalog.thermalMultiplier(
      segmentAssumption: plan.segments.first.thermalAssumption,
      snapshot: snapshot,
    );
    if (thermMult > BtHybridConstants.thermalNominalMult) {
      drivers.add(
        const UncertaintyDriverEntry(
          code: 'THERMAL_STRESS',
          label: 'Warm/hot pack thermal load adjustment active',
          impactLevel: 'medium',
        ),
      );
    }

    // Stratified Latin Hypercube draws across K = 250 strata with fixed seed.
    final rng = math.Random(seed);
    const int kCount = BtHybridConstants.lhsSampleCount;
    final List<double> multipliers = List<double>.generate(kCount, (k) {
      final u = (k + rng.nextDouble()) / kCount;
      final z = inverseNormalCdf(u);
      return (1.0 + sigmaTotal * z).clamp(
        BtHybridConstants.lhsMinMultiplier,
        BtHybridConstants.lhsMaxMultiplier,
      );
    });

    final ConfidenceBand confidence = classifyConfidence(
      calibration: calibration,
      capabilities: capabilities,
      snapshot: snapshot,
    );

    final String rationale = switch (confidence) {
      ConfidenceBand.uncalibrated =>
        'Wide range — uncalibrated prior (N_cal = 0) and literature subsystem bounds.',
      ConfidenceBand.low =>
        'Wide range — limited calibration or missing CHARGE_COUNTER / stale telemetry.',
      ConfidenceBand.medium =>
        'Moderate range — ${calibration.sampleCountN} clean local window(s) plus planned task variance.',
      ConfidenceBand.high =>
        'Narrowed range — calibrated across ${calibration.sampleCountN} clean windows with CHARGE_COUNTER.',
    };

    return LhsSamplingSummary(
      multipliers: multipliers,
      sigmaTotal: sigmaTotal,
      sigmaContext: sigmaCtx,
      drivers: drivers,
      confidenceBand: confidence,
      confidenceRationale: rationale,
    );
  }

  static ConfidenceBand classifyConfidence({
    required CalibrationProfile calibration,
    required DeviceCapabilityProfile capabilities,
    required TelemetrySnapshot snapshot,
  }) {
    if (calibration.sampleCountN == 0) return ConfidenceBand.uncalibrated;
    if (snapshot.freshnessState == FreshnessState.stale) {
      return ConfidenceBand.low;
    }
    if (!capabilities.supportsChargeCounter && calibration.sampleCountN < 3) {
      return ConfidenceBand.low;
    }
    if (calibration.sampleCountN >= 5 &&
        capabilities.supportsChargeCounter &&
        snapshot.freshnessState == FreshnessState.fresh) {
      return ConfidenceBand.high;
    }
    return ConfidenceBand.medium;
  }

  /// Linearly interpolated quantile on pre-sorted ascending [sortedValues].
  static double quantile(List<double> sortedValues, double q) {
    if (sortedValues.isEmpty) return 0.0;
    if (sortedValues.length == 1) return sortedValues.first;
    final pos = q.clamp(0.0, 1.0) * (sortedValues.length - 1);
    final lo = pos.floor();
    final hi = pos.ceil();
    if (lo == hi) return sortedValues[lo];
    final frac = pos - lo;
    return sortedValues[lo] + frac * (sortedValues[hi] - sortedValues[lo]);
  }

  /// Exact qualitative `RiskBand` mapping from `03-TRD.md` §8:
  /// - Comfortable: Low >= reserve + 5%
  /// - Tight Margin: Base >= reserve && Low < reserve + 5%
  /// - At Risk: Base < reserve && High >= reserve
  /// - Unlikely: High < reserve
  static RiskBand classifyRisk({
    required double lowEndSoc,
    required double baseEndSoc,
    required double highEndSoc,
    required int reserveSocPct,
  }) {
    if (lowEndSoc >= reserveSocPct + BtHybridConstants.comfortMarginPct) {
      return RiskBand.comfortable;
    }
    if (baseEndSoc >= reserveSocPct) {
      return RiskBand.tightMargin;
    }
    if (highEndSoc >= reserveSocPct) {
      return RiskBand.atRisk;
    }
    return RiskBand.unlikely;
  }
}
