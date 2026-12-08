import 'package:equatable/equatable.dart';

/// Singleton local calibration parameters for `bt-hybrid-v1.0`
/// (`05-data-model.md` Table 3).
class CalibrationProfile extends Equatable {
  CalibrationProfile({
    this.profileId = 1,
    required this.coarseDeviceKey,
    this.modelVersion = 'bt-hybrid-v1.0',
    this.alphaDev = 1.0,
    this.sampleCountN = 0,
    this.residualEmaPct = 0.0,
    this.residualStdPct = 0.0,
    this.effectiveEnergyMwh = 18000.0,
    this.lastCleanSampleId,
    required this.lastUpdatedEpochMs,
    this.lastSkipReason,
  }) {
    if (profileId <= 0) {
      throw ArgumentError.value(profileId, 'profileId', 'Must be positive');
    }
    if (coarseDeviceKey.trim().isEmpty) {
      throw ArgumentError.value(
        coarseDeviceKey,
        'coarseDeviceKey',
        'Cannot be empty',
      );
    }
    if (modelVersion.trim().isEmpty) {
      throw ArgumentError.value(
        modelVersion,
        'modelVersion',
        'Cannot be empty',
      );
    }
    if (alphaDev < 0.5 || alphaDev > 2.0 || !alphaDev.isFinite) {
      throw ArgumentError.value(
        alphaDev,
        'alphaDev',
        'alphaDev must be clamped within 0.5..2.0',
      );
    }
    if (sampleCountN < 0) {
      throw ArgumentError.value(
        sampleCountN,
        'sampleCountN',
        'sampleCountN must be >= 0',
      );
    }
    if (effectiveEnergyMwh < 5000.0 ||
        effectiveEnergyMwh > 40000.0 ||
        !effectiveEnergyMwh.isFinite) {
      throw ArgumentError.value(
        effectiveEnergyMwh,
        'effectiveEnergyMwh',
        'effectiveEnergyMwh must be in 5000.0..40000.0 mWh',
      );
    }
    if (lastUpdatedEpochMs < 0) {
      throw ArgumentError.value(
        lastUpdatedEpochMs,
        'lastUpdatedEpochMs',
        'Must be non-negative',
      );
    }
  }

  factory CalibrationProfile.initial({
    String coarseDeviceKey = 'UNPROBED_DEVICE',
    int updatedAtEpochMs = 0,
  }) {
    return CalibrationProfile(
      profileId: 1,
      coarseDeviceKey: coarseDeviceKey,
      modelVersion: 'bt-hybrid-v1.0',
      alphaDev: 1.0,
      sampleCountN: 0,
      residualEmaPct: 0.0,
      residualStdPct: 0.0,
      effectiveEnergyMwh: 18000.0,
      lastCleanSampleId: null,
      lastUpdatedEpochMs: updatedAtEpochMs,
      lastSkipReason: null,
    );
  }

  final int profileId;
  final String coarseDeviceKey;
  final String modelVersion;
  final double alphaDev;
  final int sampleCountN;
  final double residualEmaPct;
  final double residualStdPct;
  final double effectiveEnergyMwh;
  final String? lastCleanSampleId;
  final int lastUpdatedEpochMs;
  final String? lastSkipReason;

  @override
  List<Object?> get props => [
    profileId,
    coarseDeviceKey,
    modelVersion,
    alphaDev,
    sampleCountN,
    residualEmaPct,
    residualStdPct,
    effectiveEnergyMwh,
    lastCleanSampleId,
    lastUpdatedEpochMs,
    lastSkipReason,
  ];
}
