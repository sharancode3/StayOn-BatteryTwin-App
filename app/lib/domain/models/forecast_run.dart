import 'package:equatable/equatable.dart';

import 'provenance.dart';

/// Structured explanation item recorded on a [ForecastRun] without exposing raw
/// untyped blobs to the domain layer.
class UncertaintyDriverEntry extends Equatable {
  const UncertaintyDriverEntry({
    required this.code,
    required this.label,
    required this.impactLevel,
  });

  final String code;
  final String label;
  final String impactLevel;

  @override
  List<Object?> get props => [code, label, impactLevel];
}

/// Persisted or evaluated forecast run (`05-data-model.md` Table 6).
///
/// Enforces structural quarantine: simulated runs (`isSimulated == true`) must
/// carry [ProvenanceKind.simulated] and [ValidationStatus.simulatedOnly].
class ForecastRun extends Equatable {
  ForecastRun({
    required this.runId,
    required this.missionId,
    this.modelVersion = 'bt-hybrid-v1.0',
    required this.runKind,
    required this.isSimulated,
    required this.provenance,
    this.startSampleId,
    required this.startSocPct,
    this.baselineEndSocPct,
    this.baselineRatePctPerHr,
    required this.baselineStatus,
    required this.twinLowEndSoc,
    required this.twinBaseEndSoc,
    required this.twinHighEndSoc,
    required this.riskBand,
    required this.confidenceBand,
    required this.confidenceRationale,
    required List<UncertaintyDriverEntry> uncertaintyDrivers,
    this.observedEndSocPct,
    this.observedEndEpochMs,
    this.observedDeltaSocPct,
    required this.validationStatus,
    this.endSampleId,
    this.activityAdherence = ActivityAdherence.unconfirmed,
    this.adherenceConfirmedAtMs,
    required this.createdAtEpochMs,
  }) : uncertaintyDrivers = List<UncertaintyDriverEntry>.unmodifiable(
         uncertaintyDrivers,
       ) {
    if (runId.trim().isEmpty || missionId.trim().isEmpty) {
      throw ArgumentError('runId and missionId must be non-empty');
    }
    if (modelVersion.trim().isEmpty) {
      throw ArgumentError.value(
        modelVersion,
        'modelVersion',
        'Cannot be empty',
      );
    }
    if (startSocPct < 0 || startSocPct > 100) {
      throw ArgumentError.value(
        startSocPct,
        'startSocPct',
        'Must be in 0..100',
      );
    }
    if (isSimulated) {
      if (provenance != ProvenanceKind.simulated) {
        throw ArgumentError(
          'Simulated ForecastRun must have ProvenanceKind.simulated',
        );
      }
      if (validationStatus != ValidationStatus.simulatedOnly) {
        throw ArgumentError(
          'Simulated ForecastRun must enforce ValidationStatus.simulatedOnly',
        );
      }
      if (observedEndSocPct != null ||
          observedEndEpochMs != null ||
          observedDeltaSocPct != null ||
          endSampleId != null) {
        throw ArgumentError(
          'Simulated ForecastRun cannot record live observed validation outcomes',
        );
      }
      if (activityAdherence != ActivityAdherence.unconfirmed ||
          adherenceConfirmedAtMs != null) {
        throw ArgumentError(
          'Simulated ForecastRun cannot record user activity adherence',
        );
      }
    } else {
      if (provenance != ProvenanceKind.modelEstimate) {
        throw ArgumentError(
          'Live ForecastRun must have ProvenanceKind.modelEstimate',
        );
      }
      if (validationStatus == ValidationStatus.simulatedOnly) {
        throw ArgumentError(
          'Non-simulated ForecastRun cannot have ValidationStatus.simulatedOnly',
        );
      }
    }
  }

  final String runId;
  final String missionId;
  final String modelVersion;
  final ForecastRunKind runKind;
  final bool isSimulated;
  final ProvenanceKind provenance;
  final String? startSampleId;
  final int startSocPct;
  final double? baselineEndSocPct;
  final double? baselineRatePctPerHr;
  final String baselineStatus;
  final double twinLowEndSoc;
  final double twinBaseEndSoc;
  final double twinHighEndSoc;
  final RiskBand riskBand;
  final ConfidenceBand confidenceBand;
  final String confidenceRationale;
  final List<UncertaintyDriverEntry> uncertaintyDrivers;
  final int? observedEndSocPct;
  final int? observedEndEpochMs;
  final double? observedDeltaSocPct;
  final ValidationStatus validationStatus;
  final String? endSampleId;
  final ActivityAdherence activityAdherence;
  final int? adherenceConfirmedAtMs;
  final int createdAtEpochMs;

  @override
  List<Object?> get props => [
    runId,
    missionId,
    modelVersion,
    runKind,
    isSimulated,
    provenance,
    startSampleId,
    startSocPct,
    baselineEndSocPct,
    baselineRatePctPerHr,
    baselineStatus,
    twinLowEndSoc,
    twinBaseEndSoc,
    twinHighEndSoc,
    riskBand,
    confidenceBand,
    confidenceRationale,
    uncertaintyDrivers,
    observedEndSocPct,
    observedEndEpochMs,
    observedDeltaSocPct,
    validationStatus,
    endSampleId,
    activityAdherence,
    adherenceConfirmedAtMs,
    createdAtEpochMs,
  ];
}
