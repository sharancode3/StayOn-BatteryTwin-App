import 'dart:math' as math;

import 'package:equatable/equatable.dart';

import '../models/calibration_profile.dart';
import '../models/device_capability_profile.dart';
import '../models/provenance.dart';
import '../models/telemetry_snapshot.dart';
import '../validators/telemetry_interval_validator.dart';
import 'model_constants.dart';

enum CalibrationSkipReason {
  simulatedOrMixedSource('SIMULATED_OR_MIXED_SOURCE'),
  chargingBreak('CHARGING_BREAK'),
  rebootBreak('REBOOT_BREAK'),
  wallClockJump('WALL_CLOCK_JUMP'),
  missingSoc('MISSING_SOC'),
  nonChronological('NON_CHRONOLOGICAL'),
  gapStale('GAP_STALE'),
  tooShortWindow('TOO_SHORT_WINDOW'),
  belowChargeFloor('BELOW_CHARGE_FLOOR'),
  belowQuantizationFloor('BELOW_QUANTIZATION_FLOOR'),
  unknownWorkload('UNKNOWN_WORKLOAD'),
  adherenceNotMatched('ADHERENCE_NOT_MATCHED'),
  outlierRejected('OUTLIER_REJECTED'),
  invalidModeledDelta('INVALID_MODELED_DELTA');

  const CalibrationSkipReason(this.code);
  final String code;
}

class CalibrationEvaluationResult extends Equatable {
  const CalibrationEvaluationResult({
    required this.accepted,
    required this.updatedProfile,
    this.skipReason,
    this.observedDeltaSocPct,
    this.modeledDeltaSocPct,
    this.residualPct,
  });

  final bool accepted;
  final CalibrationProfile updatedProfile;
  final CalibrationSkipReason? skipReason;
  final double? observedDeltaSocPct;
  final double? modeledDeltaSocPct;
  final double? residualPct;

  @override
  List<Object?> get props => [
    accepted,
    updatedProfile,
    skipReason,
    observedDeltaSocPct,
    modeledDeltaSocPct,
    residualPct,
  ];
}

/// Pure domain residual calibration engine (`bt-hybrid-v1.0` Stage 2,
/// `03-TRD.md` §8 & `05-data-model.md` §5.1).
///
/// Never triggers network calls, active drain sweeps, or direct DB mutations;
/// callers persist [CalibrationEvaluationResult.updatedProfile] explicitly.
abstract final class Calibrator {
  static double refineEffectiveEnergyMwh({
    required double priorEnergyMwh,
    required TelemetrySnapshot snapshot,
    required DeviceCapabilityProfile capabilities,
  }) {
    if (snapshot.sourceType != TelemetrySource.liveDevice ||
        !capabilities.supportsChargeCounter ||
        !snapshot.chargeCounterUah.isAvailable ||
        !snapshot.socPct.isAvailable ||
        snapshot.socPct.value! < BtHybridConstants.energyRefinementMinSocPct) {
      return priorEnergyMwh;
    }

    final double qMah = snapshot.chargeCounterUah.value! / 1000.0;
    final double socFrac = snapshot.socPct.value! / 100.0;
    final double vRef = snapshot.voltageMv.isAvailable
        ? snapshot.voltageMv.value! / 1000.0
        : BtHybridConstants.fallbackNominalVoltageV;
    final double rawMwh = (qMah / socFrac) * vRef;
    final double updated =
        BtHybridConstants.energyEwmaLambda * rawMwh +
        (1.0 - BtHybridConstants.energyEwmaLambda) * priorEnergyMwh;

    return updated.clamp(
      BtHybridConstants.minEffectiveEnergyMwh,
      BtHybridConstants.maxEffectiveEnergyMwh,
    );
  }

  static CalibrationEvaluationResult evaluateAndUpdate({
    required TelemetrySnapshot earlier,
    required TelemetrySnapshot later,
    required CalibrationProfile currentProfile,
    required DeviceCapabilityProfile capabilities,
    required double modeledDeltaSocPct,
  }) {
    CalibrationEvaluationResult reject(CalibrationSkipReason reason) {
      return CalibrationEvaluationResult(
        accepted: false,
        skipReason: reason,
        modeledDeltaSocPct: modeledDeltaSocPct,
        updatedProfile: CalibrationProfile(
          profileId: currentProfile.profileId,
          coarseDeviceKey: currentProfile.coarseDeviceKey,
          modelVersion: currentProfile.modelVersion,
          alphaDev: currentProfile.alphaDev,
          sampleCountN: currentProfile.sampleCountN,
          residualEmaPct: currentProfile.residualEmaPct,
          residualStdPct: currentProfile.residualStdPct,
          effectiveEnergyMwh: currentProfile.effectiveEnergyMwh,
          lastCleanSampleId: currentProfile.lastCleanSampleId,
          lastUpdatedEpochMs: math.max(
            currentProfile.lastUpdatedEpochMs,
            later.capturedAtEpochMs,
          ),
          lastSkipReason: reason.code,
        ),
      );
    }

    if (earlier.sourceType != TelemetrySource.liveDevice ||
        later.sourceType != TelemetrySource.liveDevice) {
      return reject(CalibrationSkipReason.simulatedOrMixedSource);
    }

    final continuity = TelemetryIntervalValidator.validatePair(earlier, later);
    if (!continuity.isWithinCalibrationMaxSpan) {
      return reject(switch (continuity.rejectReason) {
        IntervalRejectReason.simulatedOrMixedSource =>
          CalibrationSkipReason.simulatedOrMixedSource,
        IntervalRejectReason.chargingBreak =>
          CalibrationSkipReason.chargingBreak,
        IntervalRejectReason.rebootBreak => CalibrationSkipReason.rebootBreak,
        IntervalRejectReason.wallClockJump =>
          CalibrationSkipReason.wallClockJump,
        IntervalRejectReason.missingSoc => CalibrationSkipReason.missingSoc,
        IntervalRejectReason.nonChronological =>
          CalibrationSkipReason.nonChronological,
        IntervalRejectReason.staleGap || null => CalibrationSkipReason.gapStale,
      });
    }

    if (earlier.freshnessState == FreshnessState.stale ||
        later.freshnessState == FreshnessState.stale) {
      return reject(CalibrationSkipReason.gapStale);
    }

    final bool useChargeCounter =
        capabilities.supportsChargeCounter &&
        earlier.chargeCounterUah.isAvailable &&
        later.chargeCounterUah.isAvailable;

    final int spanMs = continuity.wallDeltaMs;
    final double observedDeltaSocPct;

    if (useChargeCounter) {
      if (spanMs < BtHybridConstants.calibMinSpanWithCounterMs) {
        return reject(CalibrationSkipReason.tooShortWindow);
      }
      final int dQUah =
          earlier.chargeCounterUah.value! - later.chargeCounterUah.value!;
      if (dQUah < BtHybridConstants.calibMinChargeDeltaUah) {
        return reject(CalibrationSkipReason.belowChargeFloor);
      }
      final double vRef = later.voltageMv.isAvailable
          ? later.voltageMv.value! / 1000.0
          : BtHybridConstants.fallbackNominalVoltageV;
      observedDeltaSocPct =
          ((dQUah / 1000.0) * vRef / currentProfile.effectiveEnergyMwh) * 100.0;
    } else {
      if (spanMs < BtHybridConstants.calibMinSpanPctOnlyMs) {
        return reject(CalibrationSkipReason.tooShortWindow);
      }
      final int dSoc = earlier.socPct.value! - later.socPct.value!;
      if (dSoc < BtHybridConstants.calibMinPctOnlyDeltaSoc) {
        return reject(CalibrationSkipReason.belowQuantizationFloor);
      }
      observedDeltaSocPct = dSoc.toDouble();
    }

    if (modeledDeltaSocPct <= 0.1 || !modeledDeltaSocPct.isFinite) {
      return reject(CalibrationSkipReason.invalidModeledDelta);
    }

    final double rawRatio = observedDeltaSocPct / modeledDeltaSocPct;
    if (currentProfile.sampleCountN >= 3 &&
        (rawRatio < 0.35 || rawRatio > 3.0)) {
      return reject(CalibrationSkipReason.outlierRejected);
    }

    final double ratio = rawRatio.clamp(
      BtHybridConstants.minAlphaDev,
      BtHybridConstants.maxAlphaDev,
    );
    final double nextAlpha =
        (BtHybridConstants.calibLambda * ratio +
                (1.0 - BtHybridConstants.calibLambda) * currentProfile.alphaDev)
            .clamp(
              BtHybridConstants.minAlphaDev,
              BtHybridConstants.maxAlphaDev,
            );

    final double residual = observedDeltaSocPct - modeledDeltaSocPct;
    final double nextEma =
        BtHybridConstants.calibLambda * residual +
        (1.0 - BtHybridConstants.calibLambda) * currentProfile.residualEmaPct;
    final double nextVar =
        BtHybridConstants.calibLambda * (residual * residual) +
        (1.0 - BtHybridConstants.calibLambda) *
            (currentProfile.residualStdPct * currentProfile.residualStdPct);
    final double nextStd = math.sqrt(math.max(0.0, nextVar));

    final double nextEnergy = refineEffectiveEnergyMwh(
      priorEnergyMwh: currentProfile.effectiveEnergyMwh,
      snapshot: later,
      capabilities: capabilities,
    );

    return CalibrationEvaluationResult(
      accepted: true,
      skipReason: null,
      observedDeltaSocPct: observedDeltaSocPct,
      modeledDeltaSocPct: modeledDeltaSocPct,
      residualPct: residual,
      updatedProfile: CalibrationProfile(
        profileId: currentProfile.profileId,
        coarseDeviceKey: currentProfile.coarseDeviceKey,
        modelVersion: currentProfile.modelVersion,
        alphaDev: nextAlpha,
        sampleCountN: currentProfile.sampleCountN + 1,
        residualEmaPct: nextEma,
        residualStdPct: nextStd,
        effectiveEnergyMwh: nextEnergy,
        lastCleanSampleId: later.snapshotId,
        lastUpdatedEpochMs: later.capturedAtEpochMs,
        lastSkipReason: null,
      ),
    );
  }
}
