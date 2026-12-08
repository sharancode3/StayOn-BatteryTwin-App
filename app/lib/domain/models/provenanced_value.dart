import 'package:equatable/equatable.dart';

import 'provenance.dart';

/// Approved unit tokens from `03-TRD.md` §4.1.
abstract final class DomainUnits {
  static const String percent = '%';
  static const String millivolts = 'mV';
  static const String celsius = 'C';
  static const String microamps = 'uA';
  static const String microampHours = 'uAh';
  static const String nanowattHours = 'nWh';
  static const String percentPerHour = '%/h';
  static const String milliwatts = 'mW';
  static const String milliseconds = 'ms';
  static const String cycles = 'cycles';
  static const String boolean = 'bool';
  static const String enumValue = 'enum';
  static const String ratio = 'ratio';

  static const Set<String> allValid = {
    percent,
    millivolts,
    celsius,
    microamps,
    microampHours,
    nanowattHours,
    percentPerHour,
    milliwatts,
    milliseconds,
    cycles,
    boolean,
    enumValue,
    ratio,
  };
}

/// Immutable, unit-explicit domain wrapper preventing mixed units and
/// fabricated numeric zeros on unavailable metrics (`03-TRD.md` §4.1).
class ProvenancedValue<T extends Object> extends Equatable {
  ProvenancedValue({
    required this.value,
    required this.unit,
    required this.provenance,
    required this.confidence,
    required this.sampledAtEpochMs,
    required this.freshness,
    this.unavailableReason,
  }) {
    if (!DomainUnits.allValid.contains(unit)) {
      throw ArgumentError.value(unit, 'unit', 'Unapproved domain unit');
    }
    if (sampledAtEpochMs < 0) {
      throw ArgumentError.value(
        sampledAtEpochMs,
        'sampledAtEpochMs',
        'Timestamp must be non-negative UTC epoch milliseconds',
      );
    }
    if (provenance == ProvenanceKind.unavailable) {
      if (value != null) {
        throw ArgumentError(
          'Unavailable ProvenancedValue must have value == null (cannot carry fabricated value)',
        );
      }
      if (unavailableReason == null || unavailableReason!.trim().isEmpty) {
        throw ArgumentError(
          'Unavailable ProvenancedValue requires a non-empty unavailableReason',
        );
      }
    } else if (value == null) {
      throw ArgumentError(
        'Non-unavailable ProvenancedValue ($provenance) must carry a non-null value',
      );
    }
  }

  factory ProvenancedValue.measured({
    required T value,
    required String unit,
    required int sampledAtEpochMs,
    FreshnessState freshness = FreshnessState.fresh,
    ConfidenceBand confidence = ConfidenceBand.high,
  }) {
    return ProvenancedValue<T>(
      value: value,
      unit: unit,
      provenance: ProvenanceKind.measuredOsApi,
      confidence: confidence,
      sampledAtEpochMs: sampledAtEpochMs,
      freshness: freshness,
    );
  }

  factory ProvenancedValue.simulated({
    required T value,
    required String unit,
    required int sampledAtEpochMs,
    FreshnessState freshness = FreshnessState.fresh,
    ConfidenceBand confidence = ConfidenceBand.medium,
  }) {
    return ProvenancedValue<T>(
      value: value,
      unit: unit,
      provenance: ProvenanceKind.simulated,
      confidence: confidence,
      sampledAtEpochMs: sampledAtEpochMs,
      freshness: freshness,
    );
  }

  factory ProvenancedValue.modelEstimate({
    required T value,
    required String unit,
    required int sampledAtEpochMs,
    FreshnessState freshness = FreshnessState.fresh,
    ConfidenceBand confidence = ConfidenceBand.medium,
  }) {
    return ProvenancedValue<T>(
      value: value,
      unit: unit,
      provenance: ProvenanceKind.modelEstimate,
      confidence: confidence,
      sampledAtEpochMs: sampledAtEpochMs,
      freshness: freshness,
    );
  }

  factory ProvenancedValue.userEntered({
    required T value,
    required String unit,
    required int sampledAtEpochMs,
    FreshnessState freshness = FreshnessState.fresh,
    ConfidenceBand confidence = ConfidenceBand.high,
  }) {
    return ProvenancedValue<T>(
      value: value,
      unit: unit,
      provenance: ProvenanceKind.userEntered,
      confidence: confidence,
      sampledAtEpochMs: sampledAtEpochMs,
      freshness: freshness,
    );
  }

  factory ProvenancedValue.unavailable({
    required String unit,
    required int sampledAtEpochMs,
    required String reason,
    FreshnessState freshness = FreshnessState.stale,
  }) {
    return ProvenancedValue<T>(
      value: null,
      unit: unit,
      provenance: ProvenanceKind.unavailable,
      confidence: ConfidenceBand.uncalibrated,
      sampledAtEpochMs: sampledAtEpochMs,
      freshness: freshness,
      unavailableReason: reason,
    );
  }

  final T? value;
  final String unit;
  final ProvenanceKind provenance;
  final ConfidenceBand confidence;
  final int sampledAtEpochMs;
  final FreshnessState freshness;
  final String? unavailableReason;

  bool get isAvailable =>
      value != null && provenance != ProvenanceKind.unavailable;

  @override
  List<Object?> get props => [
    value,
    unit,
    provenance,
    confidence,
    sampledAtEpochMs,
    freshness,
    unavailableReason,
  ];
}
