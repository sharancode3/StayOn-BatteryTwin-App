import '../../domain/models/calibration_profile.dart';

abstract final class CalibrationProfileMapper {
  static Map<String, Object?> toRow(CalibrationProfile profile) {
    return {
      'profile_id': profile.profileId,
      'coarse_device_key': profile.coarseDeviceKey,
      'model_version': profile.modelVersion,
      'alpha_dev': profile.alphaDev,
      'sample_count_n': profile.sampleCountN,
      'residual_ema_pct': profile.residualEmaPct,
      'residual_std_pct': profile.residualStdPct,
      'effective_energy_mwh': profile.effectiveEnergyMwh,
      'last_clean_sample_id': profile.lastCleanSampleId,
      'last_updated_epoch_ms': profile.lastUpdatedEpochMs,
      'last_skip_reason': profile.lastSkipReason,
    };
  }

  static CalibrationProfile fromRow(Map<String, Object?> row) {
    return CalibrationProfile(
      profileId: row['profile_id'] as int,
      coarseDeviceKey: row['coarse_device_key'] as String,
      modelVersion: row['model_version'] as String,
      alphaDev: (row['alpha_dev'] as num).toDouble(),
      sampleCountN: row['sample_count_n'] as int,
      residualEmaPct: (row['residual_ema_pct'] as num).toDouble(),
      residualStdPct: (row['residual_std_pct'] as num).toDouble(),
      effectiveEnergyMwh: (row['effective_energy_mwh'] as num).toDouble(),
      lastCleanSampleId: row['last_clean_sample_id'] as String?,
      lastUpdatedEpochMs: row['last_updated_epoch_ms'] as int,
      lastSkipReason: row['last_skip_reason'] as String?,
    );
  }
}
