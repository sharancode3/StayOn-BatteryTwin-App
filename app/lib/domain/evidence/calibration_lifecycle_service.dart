import 'package:equatable/equatable.dart';

import '../forecast/calibrator.dart';
import '../forecast/forecast_engine.dart';
import '../models/calibration_profile.dart';
import '../models/device_capability_profile.dart';
import '../models/mission_plan.dart';
import '../models/provenance.dart';
import '../models/telemetry_snapshot.dart';
import '../validators/telemetry_interval_validator.dart';

class CalibrationLifecycleOutcome extends Equatable {
  const CalibrationLifecycleOutcome({
    required this.profileChanged,
    required this.accepted,
    required this.updatedProfile,
    required this.shouldAdvanceAnchor,
    this.nextAnchorSnapshot,
    this.skipReason,
    this.reasonSummary,
    this.observedDeltaSocPct,
    this.modeledDeltaSocPct,
    this.residualPct,
    this.evaluatedWindowMs,
  });

  final bool profileChanged;
  final bool accepted;
  final CalibrationProfile updatedProfile;
  final bool shouldAdvanceAnchor;
  final TelemetrySnapshot? nextAnchorSnapshot;
  final CalibrationSkipReason? skipReason;
  final String? reasonSummary;
  final double? observedDeltaSocPct;
  final double? modeledDeltaSocPct;
  final double? residualPct;
  final int? evaluatedWindowMs;

  @override
  List<Object?> get props => [
    profileChanged,
    accepted,
    updatedProfile,
    shouldAdvanceAnchor,
    nextAnchorSnapshot,
    skipReason,
    reasonSummary,
    observedDeltaSocPct,
    modeledDeltaSocPct,
    residualPct,
    evaluatedWindowMs,
  ];
}

/// Event/interval-gated calibration orchestrator (`WF-11`).
///
/// Invokes Stage 03 [Calibrator.evaluateAndUpdate] exclusively on live hardware
/// snapshot arrivals, never during chart rendering or UI viewing. Inspects the
/// full chronological chain `[anchor .. incoming]` so intermediate charging or
/// reboot breaks reject the window cleanly instead of fitting polluted endpoints.
abstract final class CalibrationLifecycleService {
  static CalibrationLifecycleOutcome evaluateWindow({
    required TelemetrySnapshot anchor,
    required List<TelemetrySnapshot> intermediateChronological,
    required TelemetrySnapshot incoming,
    required CalibrationProfile currentProfile,
    required DeviceCapabilityProfile capabilities,
    MissionPlan? activeOrRecentPlan,
    ActivityAdherence? confirmedAdherence,
  }) {
    if (incoming.sourceType != TelemetrySource.liveDevice ||
        anchor.sourceType != TelemetrySource.liveDevice) {
      final res = Calibrator.evaluateAndUpdate(
        earlier: anchor,
        later: incoming,
        currentProfile: currentProfile,
        capabilities: capabilities,
        modeledDeltaSocPct: 1.0,
      );
      return CalibrationLifecycleOutcome(
        profileChanged: true,
        accepted: false,
        updatedProfile: res.updatedProfile,
        shouldAdvanceAnchor: true,
        nextAnchorSnapshot: incoming.sourceType == TelemetrySource.liveDevice
            ? incoming
            : null,
        skipReason: CalibrationSkipReason.simulatedOrMixedSource,
        reasonSummary:
            'Replay/simulated source excluded from local calibration (alpha_dev unchanged).',
      );
    }

    // 1. Audit contiguous pairs across all observed snapshots [anchor .. incoming]
    //    to catch any mid-window charging, reboot, clock jump, or >30m stale gap.
    final chain = <TelemetrySnapshot>[
      anchor,
      ...intermediateChronological.where(
        (s) =>
            s.capturedAtEpochMs > anchor.capturedAtEpochMs &&
            s.capturedAtEpochMs < incoming.capturedAtEpochMs,
      ),
      incoming,
    ];

    for (int i = 1; i < chain.length; i++) {
      final stepCheck = TelemetryIntervalValidator.validatePair(
        chain[i - 1],
        chain[i],
      );
      if (stepCheck.rejectReason != null) {
        final res = Calibrator.evaluateAndUpdate(
          earlier: chain[i - 1],
          later: chain[i],
          currentProfile: currentProfile,
          capabilities: capabilities,
          modeledDeltaSocPct: 1.0,
        );
        final resolvedSkip =
            stepCheck.rejectReason == IntervalRejectReason.staleGap
            ? CalibrationSkipReason.gapStale
            : (res.skipReason ?? CalibrationSkipReason.gapStale);
        final updatedProf = CalibrationProfile(
          profileId: currentProfile.profileId,
          coarseDeviceKey: currentProfile.coarseDeviceKey,
          modelVersion: currentProfile.modelVersion,
          alphaDev: currentProfile.alphaDev,
          sampleCountN: currentProfile.sampleCountN,
          residualEmaPct: currentProfile.residualEmaPct,
          residualStdPct: currentProfile.residualStdPct,
          effectiveEnergyMwh: currentProfile.effectiveEnergyMwh,
          lastCleanSampleId: currentProfile.lastCleanSampleId,
          lastUpdatedEpochMs:
              incoming.capturedAtEpochMs > currentProfile.lastUpdatedEpochMs
              ? incoming.capturedAtEpochMs
              : currentProfile.lastUpdatedEpochMs,
          lastSkipReason: resolvedSkip.code,
        );
        return CalibrationLifecycleOutcome(
          profileChanged: true,
          accepted: false,
          updatedProfile: updatedProf,
          shouldAdvanceAnchor: true,
          nextAnchorSnapshot: incoming,
          skipReason: resolvedSkip,
          reasonSummary: _explainSkip(resolvedSkip, stepCheck.wallDeltaMs),
          evaluatedWindowMs:
              incoming.capturedAtEpochMs - anchor.capturedAtEpochMs,
        );
      }
    }

    final int spanMs = incoming.capturedAtEpochMs - anchor.capturedAtEpochMs;

    // 2. Reject passive windows without a documented, pre-selected workload plan.
    //    Never synthesize fake social-browsing/low-brightness assumptions for unknown activity.
    if (activeOrRecentPlan == null ||
        activeOrRecentPlan.segments.isEmpty ||
        activeOrRecentPlan.title == 'Measured Unplugged Window') {
      final updatedProf = CalibrationProfile(
        profileId: currentProfile.profileId,
        coarseDeviceKey: currentProfile.coarseDeviceKey,
        modelVersion: currentProfile.modelVersion,
        alphaDev: currentProfile.alphaDev,
        sampleCountN: currentProfile.sampleCountN,
        residualEmaPct: currentProfile.residualEmaPct,
        residualStdPct: currentProfile.residualStdPct,
        effectiveEnergyMwh: currentProfile.effectiveEnergyMwh,
        lastCleanSampleId: currentProfile.lastCleanSampleId,
        lastUpdatedEpochMs:
            incoming.capturedAtEpochMs > currentProfile.lastUpdatedEpochMs
            ? incoming.capturedAtEpochMs
            : currentProfile.lastUpdatedEpochMs,
        lastSkipReason: CalibrationSkipReason.unknownWorkload.code,
      );
      return CalibrationLifecycleOutcome(
        profileChanged:
            currentProfile.lastSkipReason !=
            CalibrationSkipReason.unknownWorkload.code,
        accepted: false,
        updatedProfile: updatedProf,
        shouldAdvanceAnchor: false,
        nextAnchorSnapshot: null,
        skipReason: CalibrationSkipReason.unknownWorkload,
        reasonSummary: _explainSkip(
          CalibrationSkipReason.unknownWorkload,
          spanMs,
        ),
        evaluatedWindowMs: spanMs,
      );
    }

    if (confirmedAdherence != null && !confirmedAdherence.entersCalibration) {
      final updatedProf = CalibrationProfile(
        profileId: currentProfile.profileId,
        coarseDeviceKey: currentProfile.coarseDeviceKey,
        modelVersion: currentProfile.modelVersion,
        alphaDev: currentProfile.alphaDev,
        sampleCountN: currentProfile.sampleCountN,
        residualEmaPct: currentProfile.residualEmaPct,
        residualStdPct: currentProfile.residualStdPct,
        effectiveEnergyMwh: currentProfile.effectiveEnergyMwh,
        lastCleanSampleId: currentProfile.lastCleanSampleId,
        lastUpdatedEpochMs:
            incoming.capturedAtEpochMs > currentProfile.lastUpdatedEpochMs
            ? incoming.capturedAtEpochMs
            : currentProfile.lastUpdatedEpochMs,
        lastSkipReason: CalibrationSkipReason.adherenceNotMatched.code,
      );
      return CalibrationLifecycleOutcome(
        profileChanged:
            currentProfile.lastSkipReason !=
            CalibrationSkipReason.adherenceNotMatched.code,
        accepted: false,
        updatedProfile: updatedProf,
        shouldAdvanceAnchor: false,
        nextAnchorSnapshot: null,
        skipReason: CalibrationSkipReason.adherenceNotMatched,
        reasonSummary: _explainSkip(
          CalibrationSkipReason.adherenceNotMatched,
          spanMs,
        ),
        evaluatedWindowMs: spanMs,
      );
    }

    // 3. Estimate modeled dSOC for the documented user-selected workload over dt.
    final double dtMinutes = spanMs / 60000.0;
    final double modeledDeltaSocPct = _estimateModeledDeltaSoc(
      anchor: anchor,
      capabilities: capabilities,
      profile: currentProfile,
      dtMinutes: dtMinutes,
      plan: activeOrRecentPlan,
    );

    // 3. Delegate every floor, duration, staleness, EWMA & bound gate strictly
    //    to the canonical Stage 03 Calibrator!
    final calRes = Calibrator.evaluateAndUpdate(
      earlier: anchor,
      later: incoming,
      currentProfile: currentProfile,
      capabilities: capabilities,
      modeledDeltaSocPct: modeledDeltaSocPct,
    );

    if (!calRes.accepted) {
      final bool isAccumulatingWindow =
          calRes.skipReason == CalibrationSkipReason.tooShortWindow ||
          calRes.skipReason == CalibrationSkipReason.belowChargeFloor ||
          calRes.skipReason == CalibrationSkipReason.belowQuantizationFloor;

      // Retain the earlier clean unplugged anchor while accumulating toward
      // 5m/15m and 50mAh/2% floors; advance immediately on hard breaks (>120m etc).
      return CalibrationLifecycleOutcome(
        profileChanged: !isAccumulatingWindow,
        accepted: false,
        updatedProfile: isAccumulatingWindow
            ? currentProfile
            : calRes.updatedProfile,
        shouldAdvanceAnchor: !isAccumulatingWindow,
        nextAnchorSnapshot: isAccumulatingWindow ? anchor : incoming,
        skipReason: calRes.skipReason,
        reasonSummary: _explainSkip(calRes.skipReason, spanMs),
        observedDeltaSocPct: calRes.observedDeltaSocPct,
        modeledDeltaSocPct: modeledDeltaSocPct,
        evaluatedWindowMs: spanMs,
      );
    }

    return CalibrationLifecycleOutcome(
      profileChanged: true,
      accepted: true,
      updatedProfile: calRes.updatedProfile,
      shouldAdvanceAnchor: true,
      nextAnchorSnapshot: incoming,
      skipReason: null,
      reasonSummary:
          'Accepted clean ${(spanMs / 60000).toStringAsFixed(0)}m unplugged window -> updated local alpha_dev = ${calRes.updatedProfile.alphaDev.toStringAsFixed(2)} (N_cal = ${calRes.updatedProfile.sampleCountN}).',
      observedDeltaSocPct: calRes.observedDeltaSocPct,
      modeledDeltaSocPct: calRes.modeledDeltaSocPct,
      residualPct: calRes.residualPct,
      evaluatedWindowMs: spanMs,
    );
  }

  static double _estimateModeledDeltaSoc({
    required TelemetrySnapshot anchor,
    required DeviceCapabilityProfile capabilities,
    required CalibrationProfile profile,
    required double dtMinutes,
    required MissionPlan plan,
  }) {
    final int clampedMin = dtMinutes.round().clamp(5, 120);
    final List<MissionSegment> slicedSegments = <MissionSegment>[];
    int remainingMin = clampedMin;
    int order = 0;
    for (final s in plan.segments) {
      if (remainingMin <= 0) break;
      final segMin = s.durationMin <= remainingMin
          ? s.durationMin
          : remainingMin;
      if (segMin > 0) {
        slicedSegments.add(
          s.copyWith(
            missionId: plan.missionId,
            seqOrder: order++,
            durationMin: segMin,
          ),
        );
        remainingMin -= segMin;
      }
    }
    if (remainingMin > 0 && plan.segments.isNotEmpty) {
      final last = plan.segments.last;
      slicedSegments.add(
        last.copyWith(
          segmentId: '${last.segmentId}_pad',
          missionId: plan.missionId,
          seqOrder: order,
          taskType: MissionTaskType.standby,
          durationMin: remainingMin,
        ),
      );
    }
    final windowPlan = MissionPlan(
      missionId: plan.missionId,
      title: plan.title,
      isPreset: plan.isPreset,
      presetCode: plan.presetCode,
      horizonMin: clampedMin,
      reserveSocPct: plan.reserveSocPct,
      createdAtEpochMs: anchor.capturedAtEpochMs,
      updatedAtEpochMs: anchor.capturedAtEpochMs,
      segments: slicedSegments,
    );
    final run = ForecastEngine.run(
      runId: 'cal_eval_${anchor.capturedAtEpochMs}',
      currentSnapshot: anchor,
      capabilities: capabilities,
      missionPlan: windowPlan,
      calibration: CalibrationProfile(
        profileId: profile.profileId,
        coarseDeviceKey: profile.coarseDeviceKey,
        modelVersion: profile.modelVersion,
        alphaDev: 1.0, // Compare observed draw against unscaled Stage-1 prior!
        sampleCountN: profile.sampleCountN,
        residualEmaPct: profile.residualEmaPct,
        residualStdPct: profile.residualStdPct,
        effectiveEnergyMwh: profile.effectiveEnergyMwh,
        lastCleanSampleId: profile.lastCleanSampleId,
        lastUpdatedEpochMs: profile.lastUpdatedEpochMs,
        lastSkipReason: profile.lastSkipReason,
      ),
      trailingSamples: const [],
    );
    final rawDelta =
        (anchor.socPct.value! - run.baseEndSoc) * (dtMinutes / clampedMin);
    return rawDelta.clamp(0.15, 100.0);
  }

  static String _explainSkip(CalibrationSkipReason? reason, int spanMs) {
    final mins = (spanMs / 60000.0).toStringAsFixed(1);
    return switch (reason) {
      CalibrationSkipReason.simulatedOrMixedSource =>
        'Skipped: Simulated/replay source cannot calibrate live device prior.',
      CalibrationSkipReason.chargingBreak =>
        'Skipped (CHARGING_BREAK): Plugged/charging state broke discharge window.',
      CalibrationSkipReason.rebootBreak =>
        'Skipped (REBOOT_BREAK): Monotonic elapsed clock reset across reboot.',
      CalibrationSkipReason.wallClockJump =>
        'Skipped (WALL_CLOCK_JUMP): Wall clock jumped relative to monotonic clock.',
      CalibrationSkipReason.missingSoc =>
        'Skipped (MISSING_SOC): Missing battery percentage reading.',
      CalibrationSkipReason.nonChronological =>
        'Skipped (NON_CHRONOLOGICAL): Out-of-order snapshot timestamp.',
      CalibrationSkipReason.gapStale =>
        'Skipped (GAP_STALE): Gap exceeded 30m freshness / 120m calibration window ($mins min).',
      CalibrationSkipReason.tooShortWindow =>
        'Accumulating ($mins min elapsed): Waiting for 5m (ChargeCounter) or 15m (%-only) window.',
      CalibrationSkipReason.belowChargeFloor =>
        'Accumulating: Charge counter delta below 50 mAh floor.',
      CalibrationSkipReason.belowQuantizationFloor =>
        'Accumulating: Unplugged SOC drop below 2% integer quantization floor.',
      CalibrationSkipReason.unknownWorkload =>
        'Skipped (UNKNOWN_WORKLOAD): Passive observation lacks a confirmed activity plan (alpha_dev unchanged).',
      CalibrationSkipReason.adherenceNotMatched =>
        'Excluded from model tuning: Observed phone outcome was saved, but activity did not fully match the planned workload (device tuning unchanged).',
      CalibrationSkipReason.outlierRejected =>
        'Excluded extreme outlier window from device calibration (alpha_dev unchanged).',
      CalibrationSkipReason.invalidModeledDelta ||
      null => 'Skipped: Modeled comparison delta outside valid range.',
    };
  }
}
