import 'dart:math' as math;

import '../models/calibration_profile.dart';
import '../models/device_capability_profile.dart';
import '../models/provenance.dart';
import '../models/telemetry_snapshot.dart';
import '../validators/telemetry_interval_validator.dart';
import 'forecast_models.dart';
import 'model_constants.dart';

/// Stage 0 conventional recent-drain baseline predictor (`03-TRD.md` §8).
///
/// Uses exclusively fresh/aging, continuously unplugged `LIVE_DEVICE` samples.
/// Never fabricates a rate on charging, replay, stale, broken, or short inputs.
abstract final class BaselinePredictor {
  static BaselineProjection predict({
    required TelemetrySnapshot currentSnapshot,
    required List<TelemetrySnapshot> trailingSamples,
    required DeviceCapabilityProfile capabilities,
    required CalibrationProfile calibration,
    required int horizonMin,
    int reserveSocPct = 0,
  }) {
    if (horizonMin <= 0) {
      return BaselineProjection.insufficient(
        reason: 'Mission horizon must be positive',
      );
    }
    if (currentSnapshot.sourceType == TelemetrySource.replayScenario) {
      return BaselineProjection.insufficient(
        reason: 'Replay scenario excluded from live recent-drain baseline',
      );
    }
    if (currentSnapshot.isChargingOrPlugged) {
      return BaselineProjection.insufficient(
        reason: 'Charging/plugged in — unplugged baseline paused',
      );
    }
    if (currentSnapshot.freshnessState == FreshnessState.stale) {
      return BaselineProjection.insufficient(
        reason: 'Current telemetry snapshot is stale (> 30 min)',
      );
    }
    if (!currentSnapshot.socPct.isAvailable) {
      return BaselineProjection.insufficient(
        reason: 'Current SOC percentage is unavailable',
      );
    }
    if (trailingSamples.length < 2) {
      return BaselineProjection.insufficient(
        reason: 'Needs at least 2 fresh unplugged snapshots',
      );
    }

    // Ensure strict chronological ascending order and no contamination.
    final sorted = List<TelemetrySnapshot>.from(trailingSamples)
      ..sort((a, b) => a.capturedAtEpochMs.compareTo(b.capturedAtEpochMs));

    for (final s in sorted) {
      if (s.sourceType != TelemetrySource.liveDevice ||
          s.isChargingOrPlugged ||
          s.freshnessState == FreshnessState.stale ||
          !s.socPct.isAvailable) {
        return BaselineProjection.insufficient(
          reason:
              'Trailing window contains simulated, charging, or stale sample',
        );
      }
    }

    // Validate continuous pairs and check total window quality.
    final List<double> intervalRates = <double>[];
    final bool canAttemptCounterMode =
        capabilities.supportsChargeCounter &&
        sorted.every((s) => s.chargeCounterUah.isAvailable);

    for (int i = 1; i < sorted.length; i++) {
      final earlier = sorted[i - 1];
      final later = sorted[i];
      final continuity = TelemetryIntervalValidator.validatePair(
        earlier,
        later,
      );
      if (!continuity.isFreshForBaseline) {
        return BaselineProjection.insufficient(
          reason:
              'Trailing interval broken (${continuity.rejectReason?.code ?? "CONTINUITY_FAILED"})',
        );
      }
      final dtHours = continuity.wallDeltaMs / 3600000.0;
      if (dtHours <= 0) {
        return BaselineProjection.insufficient(
          reason: 'Non-positive interval delta',
        );
      }

      double dPct;
      if (canAttemptCounterMode) {
        final dQMah =
            (earlier.chargeCounterUah.value! - later.chargeCounterUah.value!) /
            1000.0;
        final vRef = later.voltageMv.isAvailable
            ? later.voltageMv.value! / 1000.0
            : BtHybridConstants.fallbackNominalVoltageV;
        dPct = (dQMah * vRef / calibration.effectiveEnergyMwh) * 100.0;
      } else {
        dPct = (earlier.socPct.value! - later.socPct.value!).toDouble();
      }
      if (dPct >= 0) {
        intervalRates.add(dPct / dtHours);
      }
    }

    final first = sorted.first;
    final last = sorted.last;
    final totalSpanMs = last.capturedAtEpochMs - first.capturedAtEpochMs;
    final totalWindowMin = totalSpanMs / 60000.0;

    if (canAttemptCounterMode) {
      if (totalSpanMs < BtHybridConstants.baselineMinCounterSpanMs) {
        return BaselineProjection.insufficient(
          reason:
              'CHARGE_COUNTER window spans ${totalWindowMin.toStringAsFixed(1)}m (< 3m minimum)',
        );
      }
    } else {
      final totalSocDrop = first.socPct.value! - last.socPct.value!;
      if (totalSpanMs < BtHybridConstants.baselineMinPctOnlySpanMs ||
          totalSocDrop < BtHybridConstants.baselinePctOnlyMinDeltaPct) {
        return BaselineProjection.insufficient(
          reason: '%-only baseline requires >= 10 min span and >= 1% SOC drop',
        );
      }
    }

    if (intervalRates.isEmpty) {
      return BaselineProjection.insufficient(
        reason: 'No positive unplugged discharge intervals in window',
      );
    }

    double ewmaRate = intervalRates.first;
    for (int i = 1; i < intervalRates.length; i++) {
      ewmaRate =
          BtHybridConstants.baselineEwmaLambda * intervalRates[i] +
          (1.0 - BtHybridConstants.baselineEwmaLambda) * ewmaRate;
    }

    final clampedRate = ewmaRate.clamp(
      BtHybridConstants.baselineMinRatePctPerHr,
      BtHybridConstants.baselineMaxRatePctPerHr,
    );

    final bool isFreshCounter =
        canAttemptCounterMode && last.freshnessState == FreshnessState.fresh;
    final double spread = isFreshCounter
        ? BtHybridConstants.baselineFreshCounterSpread
        : BtHybridConstants.baselineAgingOrPctSpread;

    final double lowRate = clampedRate * (1.0 - spread);
    final double highRate = clampedRate * (1.0 + spread);

    final startSoc = currentSnapshot.socPct.value!.toDouble();
    final projectedEnd = math.max(
      0.0,
      startSoc - clampedRate * (horizonMin / 60.0),
    );

    final double usableSoc = math.max(0.0, startSoc - reserveSocPct);
    final double tteLowHours = highRate > 0 ? usableSoc / highRate : 0.0;
    final double tteHighHours = lowRate > 0 ? usableSoc / lowRate : 0.0;

    return BaselineProjection(
      status: isFreshCounter
          ? BaselineStatus.valid
          : BaselineStatus.lowConfidencePctOnly,
      provenance: ProvenanceKind.modelEstimate,
      confidence: isFreshCounter ? ConfidenceBand.medium : ConfidenceBand.low,
      ratePctPerHr: clampedRate,
      lowRatePctPerHr: lowRate,
      highRatePctPerHr: highRate,
      projectedEndSocPct: projectedEnd,
      tteLowHours: tteLowHours,
      tteHighHours: tteHighHours,
      sampleCount: sorted.length,
      windowMinutes: totalWindowMin,
      reason: isFreshCounter
          ? 'EWMA over fresh unplugged CHARGE_COUNTER window'
          : 'Low confidence — %-only steps or aging window',
    );
  }
}
