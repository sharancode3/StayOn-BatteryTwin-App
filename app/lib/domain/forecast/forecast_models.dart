import 'package:equatable/equatable.dart';

import '../models/forecast_run.dart';
import '../models/provenance.dart';
import 'model_constants.dart';

/// Ordered per-segment modeled contribution computed directly from one
/// continuous [ForecastEngine] pass (including standby padding before next charge).
class SegmentTimelineSummary extends Equatable {
  const SegmentTimelineSummary({
    required this.seqOrder,
    required this.displayLabel,
    required this.taskType,
    required this.startMin,
    required this.endMin,
    required this.durationMin,
    required this.startSocPct,
    required this.endSocPct,
    required this.modeledDeltaSocPct,
    required this.sharePct,
    required this.isStandbyPadding,
    required this.priority,
    required this.networkSignalTier,
    required this.brightnessTier,
    required this.cameraTier,
    required this.thermalAssumption,
  });

  final int seqOrder;
  final String displayLabel;
  final MissionTaskType taskType;
  final int startMin;
  final int endMin;
  final int durationMin;
  final double startSocPct;
  final double endSocPct;
  final double modeledDeltaSocPct;
  final double sharePct;
  final bool isStandbyPadding;
  final SegmentPriority priority;
  final NetworkSignalTier networkSignalTier;
  final BrightnessTier brightnessTier;
  final CameraTier cameraTier;
  final ThermalAssumption thermalAssumption;

  @override
  List<Object?> get props => [
    seqOrder,
    displayLabel,
    taskType,
    startMin,
    endMin,
    durationMin,
    startSocPct,
    endSocPct,
    modeledDeltaSocPct,
    sharePct,
    isStandbyPadding,
    priority,
    networkSignalTier,
    brightnessTier,
    cameraTier,
    thermalAssumption,
  ];
}

enum BaselineStatus {
  valid('VALID'),
  lowConfidencePctOnly('LOW_CONFIDENCE_PCT_ONLY'),
  insufficientData('INSUFFICIENT_DATA');

  const BaselineStatus(this.dbValue);
  final String dbValue;
}

class ForecastPoint extends Equatable {
  const ForecastPoint({
    required this.minuteOffset,
    required this.lowSocPct,
    required this.baseSocPct,
    required this.highSocPct,
    this.baselineSocPct,
  });

  final int minuteOffset;
  final double lowSocPct;
  final double baseSocPct;
  final double highSocPct;
  final double? baselineSocPct;

  @override
  List<Object?> get props => [
    minuteOffset,
    lowSocPct,
    baseSocPct,
    highSocPct,
    baselineSocPct,
  ];
}

/// Output of Stage 0 recent-rate baseline extrapolation (`03-TRD.md` §8).
class BaselineProjection extends Equatable {
  const BaselineProjection({
    required this.status,
    required this.provenance,
    required this.confidence,
    this.ratePctPerHr,
    this.lowRatePctPerHr,
    this.highRatePctPerHr,
    this.projectedEndSocPct,
    this.tteLowHours,
    this.tteHighHours,
    this.sampleCount = 0,
    this.windowMinutes = 0.0,
    this.reason,
  });

  factory BaselineProjection.insufficient({
    required String reason,
    ProvenanceKind provenance = ProvenanceKind.unavailable,
  }) {
    return BaselineProjection(
      status: BaselineStatus.insufficientData,
      provenance: provenance,
      confidence: ConfidenceBand.uncalibrated,
      reason: reason,
    );
  }

  final BaselineStatus status;
  final ProvenanceKind provenance;
  final ConfidenceBand confidence;
  final double? ratePctPerHr;
  final double? lowRatePctPerHr;
  final double? highRatePctPerHr;
  final double? projectedEndSocPct;
  final double? tteLowHours;
  final double? tteHighHours;
  final int sampleCount;
  final double windowMinutes;
  final String? reason;

  bool get isAvailable => status != BaselineStatus.insufficientData;

  @override
  List<Object?> get props => [
    status,
    provenance,
    confidence,
    ratePctPerHr,
    lowRatePctPerHr,
    highRatePctPerHr,
    projectedEndSocPct,
    tteLowHours,
    tteHighHours,
    sampleCount,
    windowMinutes,
    reason,
  ];
}

/// Decomposed subsystem energy attribution across a mission (`mWh` and shares).
class SubsystemBreakdown extends Equatable {
  const SubsystemBreakdown({
    required this.baseMwh,
    required this.displayMwh,
    required this.cpuMwh,
    required this.networkMwh,
    required this.locationMwh,
    required this.cameraMwh,
  });

  final double baseMwh;
  final double displayMwh;
  final double cpuMwh;
  final double networkMwh;
  final double locationMwh;
  final double cameraMwh;

  double get totalMwh =>
      baseMwh + displayMwh + cpuMwh + networkMwh + locationMwh + cameraMwh;

  Map<String, double> get shares {
    final total = totalMwh;
    if (total <= 0) {
      return const {
        'base': 0,
        'display': 0,
        'cpu': 0,
        'network': 0,
        'location': 0,
        'camera': 0,
      };
    }
    return {
      'base': baseMwh / total,
      'display': displayMwh / total,
      'cpu': cpuMwh / total,
      'network': networkMwh / total,
      'location': locationMwh / total,
      'camera': cameraMwh / total,
    };
  }

  @override
  List<Object?> get props => [
    baseMwh,
    displayMwh,
    cpuMwh,
    networkMwh,
    locationMwh,
    cameraMwh,
  ];
}

/// Full pure-domain mission forecast output combining Stage 0 baseline and
/// Stage 1/2 BatteryTwin output.
class MissionForecastResult extends Equatable {
  const MissionForecastResult({
    required this.runId,
    required this.missionId,
    this.modelVersion = BtHybridConstants.modelVersion,
    required this.seed,
    required this.provenance,
    required this.isSimulated,
    required this.startSocPct,
    required this.reserveSocPct,
    required this.horizonMin,
    required this.baselineProjection,
    required this.lowEndSoc,
    required this.baseEndSoc,
    required this.highEndSoc,
    required this.riskBand,
    required this.confidenceBand,
    required this.confidenceRationale,
    required this.dataQualitySummary,
    required this.divergenceExplanation,
    required this.assumptions,
    required this.uncertaintyDrivers,
    required this.subsystemBreakdown,
    required this.trajectory,
    required this.sigmaTotal,
    required this.computedDurationUs,
    this.startSampleId,
    this.segmentSummaries = const [],
  });

  final String runId;
  final String missionId;
  final String modelVersion;
  final int seed;
  final ProvenanceKind provenance;
  final bool isSimulated;
  final int startSocPct;
  final int reserveSocPct;
  final int horizonMin;
  final BaselineProjection baselineProjection;
  final double lowEndSoc;
  final double baseEndSoc;
  final double highEndSoc;
  final RiskBand riskBand;
  final ConfidenceBand confidenceBand;
  final String confidenceRationale;
  final String dataQualitySummary;
  final String divergenceExplanation;
  final List<String> assumptions;
  final List<UncertaintyDriverEntry> uncertaintyDrivers;
  final SubsystemBreakdown subsystemBreakdown;
  final List<ForecastPoint> trajectory;
  final double sigmaTotal;
  final int computedDurationUs;
  final String? startSampleId;
  final List<SegmentTimelineSummary> segmentSummaries;

  ForecastRun toForecastRun({
    required int createdAtEpochMs,
    ForecastRunKind? runKind,
  }) {
    final resolvedKind =
        runKind ??
        (isSimulated
            ? ForecastRunKind.deterministicReplay
            : ForecastRunKind.liveForecast);
    return ForecastRun(
      runId: runId,
      missionId: missionId,
      modelVersion: modelVersion,
      runKind: resolvedKind,
      isSimulated: isSimulated,
      provenance: isSimulated
          ? ProvenanceKind.simulated
          : ProvenanceKind.modelEstimate,
      startSampleId: startSampleId,
      startSocPct: startSocPct,
      baselineEndSocPct: baselineProjection.projectedEndSocPct,
      baselineRatePctPerHr: baselineProjection.ratePctPerHr,
      baselineStatus: isSimulated
          ? (baselineProjection.isAvailable
                ? 'VALID_REPLAY'
                : 'REPLAY_BASELINE_NA')
          : baselineProjection.status.dbValue,
      twinLowEndSoc: lowEndSoc,
      twinBaseEndSoc: baseEndSoc,
      twinHighEndSoc: highEndSoc,
      riskBand: riskBand,
      confidenceBand: confidenceBand,
      confidenceRationale: confidenceRationale,
      uncertaintyDrivers: uncertaintyDrivers,
      validationStatus: isSimulated
          ? ValidationStatus.simulatedOnly
          : ValidationStatus.pending,
      createdAtEpochMs: createdAtEpochMs,
    );
  }

  @override
  List<Object?> get props => [
    runId,
    missionId,
    modelVersion,
    seed,
    provenance,
    isSimulated,
    startSocPct,
    reserveSocPct,
    horizonMin,
    baselineProjection,
    lowEndSoc,
    baseEndSoc,
    highEndSoc,
    riskBand,
    confidenceBand,
    confidenceRationale,
    dataQualitySummary,
    divergenceExplanation,
    assumptions,
    uncertaintyDrivers,
    subsystemBreakdown,
    trajectory,
    sigmaTotal,
    startSampleId,
    segmentSummaries,
  ];
}
