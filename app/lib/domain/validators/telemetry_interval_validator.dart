import 'package:equatable/equatable.dart';

import '../models/provenance.dart';
import '../models/telemetry_snapshot.dart';

enum IntervalRejectReason {
  simulatedOrMixedSource('SIMULATED_OR_MIXED_SOURCE'),
  chargingBreak('CHARGING_BREAK'),
  rebootBreak('REBOOT_BREAK'),
  wallClockJump('WALL_CLOCK_JUMP'),
  staleGap('GAP_STALE'),
  missingSoc('MISSING_SOC'),
  nonChronological('NON_CHRONOLOGICAL');

  const IntervalRejectReason(this.code);
  final String code;
}

class IntervalValidationResult extends Equatable {
  const IntervalValidationResult({
    required this.isContinuousUnplugged,
    required this.isFreshForBaseline,
    required this.isWithinCalibrationMaxSpan,
    required this.wallDeltaMs,
    required this.monotonicDeltaMs,
    this.rejectReason,
  });

  final bool isContinuousUnplugged;
  final bool isFreshForBaseline;
  final bool isWithinCalibrationMaxSpan;
  final int wallDeltaMs;
  final int monotonicDeltaMs;
  final IntervalRejectReason? rejectReason;

  @override
  List<Object?> get props => [
    isContinuousUnplugged,
    isFreshForBaseline,
    isWithinCalibrationMaxSpan,
    wallDeltaMs,
    monotonicDeltaMs,
    rejectReason,
  ];
}

/// Validates telemetry freshness, continuity, charging breaks, reboots,
/// wall-clock jumps, and source separation without computing forecast math
/// (`03-TRD.md` §7 & `05-data-model.md` §5.1).
abstract final class TelemetryIntervalValidator {
  static const int freshMaxAgeMs = 5 * 60 * 1000;
  static const int agingMaxAgeMs = 30 * 60 * 1000;
  static const int calibrationMaxWindowMs = 120 * 60 * 1000;
  static const int maxClockDriftMs = 2 * 60 * 1000;

  static FreshnessState classifyAge(int ageMs) {
    if (ageMs < 0) return FreshnessState.stale;
    if (ageMs <= freshMaxAgeMs) return FreshnessState.fresh;
    if (ageMs <= agingMaxAgeMs) return FreshnessState.aging;
    return FreshnessState.stale;
  }

  /// Checks whether two chronological snapshots form a clean, non-simulated,
  /// continuously unplugged interval safe to query or evaluate for discharge.
  static IntervalValidationResult validatePair(
    TelemetrySnapshot earlier,
    TelemetrySnapshot later,
  ) {
    final wallDelta = later.capturedAtEpochMs - earlier.capturedAtEpochMs;
    final monoDelta = later.elapsedRealtimeMs - earlier.elapsedRealtimeMs;

    if (earlier.sourceType != TelemetrySource.liveDevice ||
        later.sourceType != TelemetrySource.liveDevice ||
        earlier.provenanceDefault != ProvenanceKind.measuredOsApi ||
        later.provenanceDefault != ProvenanceKind.measuredOsApi) {
      return IntervalValidationResult(
        isContinuousUnplugged: false,
        isFreshForBaseline: false,
        isWithinCalibrationMaxSpan: false,
        wallDeltaMs: wallDelta,
        monotonicDeltaMs: monoDelta,
        rejectReason: IntervalRejectReason.simulatedOrMixedSource,
      );
    }

    if (!earlier.socPct.isAvailable || !later.socPct.isAvailable) {
      return IntervalValidationResult(
        isContinuousUnplugged: false,
        isFreshForBaseline: false,
        isWithinCalibrationMaxSpan: false,
        wallDeltaMs: wallDelta,
        monotonicDeltaMs: monoDelta,
        rejectReason: IntervalRejectReason.missingSoc,
      );
    }

    if (earlier.isChargingOrPlugged || later.isChargingOrPlugged) {
      return IntervalValidationResult(
        isContinuousUnplugged: false,
        isFreshForBaseline: false,
        isWithinCalibrationMaxSpan: false,
        wallDeltaMs: wallDelta,
        monotonicDeltaMs: monoDelta,
        rejectReason: IntervalRejectReason.chargingBreak,
      );
    }

    if (wallDelta <= 0) {
      return IntervalValidationResult(
        isContinuousUnplugged: false,
        isFreshForBaseline: false,
        isWithinCalibrationMaxSpan: false,
        wallDeltaMs: wallDelta,
        monotonicDeltaMs: monoDelta,
        rejectReason: IntervalRejectReason.nonChronological,
      );
    }

    if (monoDelta <= 0) {
      return IntervalValidationResult(
        isContinuousUnplugged: false,
        isFreshForBaseline: false,
        isWithinCalibrationMaxSpan: false,
        wallDeltaMs: wallDelta,
        monotonicDeltaMs: monoDelta,
        rejectReason: IntervalRejectReason.rebootBreak,
      );
    }

    if ((wallDelta - monoDelta).abs() > maxClockDriftMs) {
      return IntervalValidationResult(
        isContinuousUnplugged: false,
        isFreshForBaseline: false,
        isWithinCalibrationMaxSpan: false,
        wallDeltaMs: wallDelta,
        monotonicDeltaMs: monoDelta,
        rejectReason: IntervalRejectReason.wallClockJump,
      );
    }

    final bool withinStaleThreshold = wallDelta <= agingMaxAgeMs;
    final bool withinCalibrationSpan = wallDelta <= calibrationMaxWindowMs;

    if (!withinCalibrationSpan) {
      return IntervalValidationResult(
        isContinuousUnplugged: false,
        isFreshForBaseline: false,
        isWithinCalibrationMaxSpan: false,
        wallDeltaMs: wallDelta,
        monotonicDeltaMs: monoDelta,
        rejectReason: IntervalRejectReason.staleGap,
      );
    }

    return IntervalValidationResult(
      isContinuousUnplugged:
          withinStaleThreshold &&
          earlier.freshnessState != FreshnessState.stale &&
          later.freshnessState != FreshnessState.stale,
      isFreshForBaseline:
          withinStaleThreshold &&
          earlier.freshnessState != FreshnessState.stale &&
          later.freshnessState != FreshnessState.stale,
      isWithinCalibrationMaxSpan: withinCalibrationSpan,
      wallDeltaMs: wallDelta,
      monotonicDeltaMs: monoDelta,
      rejectReason: withinStaleThreshold ? null : IntervalRejectReason.staleGap,
    );
  }
}
