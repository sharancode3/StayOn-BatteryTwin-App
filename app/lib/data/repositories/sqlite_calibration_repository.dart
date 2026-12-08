import '../../domain/models/calibration_profile.dart';
import '../../domain/repositories/calibration_repository.dart';
import '../db/stay_on_sql_executor.dart';
import '../mappers/calibration_profile_mapper.dart';

class SqliteCalibrationRepository implements CalibrationRepository {
  const SqliteCalibrationRepository(this._db);

  final StayOnSqlDatabase _db;

  @override
  Future<CalibrationProfile?> getProfile() async {
    final rows = await _db.rawQuery(
      'SELECT * FROM calibration_profiles WHERE profile_id = 1 LIMIT 1;',
    );
    if (rows.isEmpty) return null;
    return CalibrationProfileMapper.fromRow(rows.first);
  }

  @override
  Future<void> saveProfile(CalibrationProfile profile) async {
    if (profile.lastCleanSampleId != null) {
      final matches = await _db.rawQuery(
        '''
SELECT source_type, is_calibration_eligible FROM battery_samples
WHERE sample_id = ? LIMIT 1;
''',
        [profile.lastCleanSampleId],
      );
      if (matches.isEmpty) {
        throw StateError(
          'Calibration lastCleanSampleId ${profile.lastCleanSampleId} does not exist',
        );
      }
      final source = matches.first['source_type'] as String;
      final eligible = (matches.first['is_calibration_eligible'] as int) == 1;
      if (source != 'LIVE_DEVICE' || !eligible) {
        throw StateError(
          'Simulated or ineligible sample (${profile.lastCleanSampleId}) cannot anchor calibration_profiles',
        );
      }
    }

    final row = CalibrationProfileMapper.toRow(profile);
    await _db.rawInsert(
      '''
INSERT OR REPLACE INTO calibration_profiles (
  profile_id,
  coarse_device_key,
  model_version,
  alpha_dev,
  sample_count_n,
  residual_ema_pct,
  residual_std_pct,
  effective_energy_mwh,
  last_clean_sample_id,
  last_updated_epoch_ms,
  last_skip_reason
) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
''',
      [
        row['profile_id'],
        row['coarse_device_key'],
        row['model_version'],
        row['alpha_dev'],
        row['sample_count_n'],
        row['residual_ema_pct'],
        row['residual_std_pct'],
        row['effective_energy_mwh'],
        row['last_clean_sample_id'],
        row['last_updated_epoch_ms'],
        row['last_skip_reason'],
      ],
    );
  }

  @override
  Future<void> resetProfile({
    required String coarseDeviceKey,
    required int nowEpochMs,
  }) async {
    final fresh = CalibrationProfile.initial(
      coarseDeviceKey: coarseDeviceKey,
      updatedAtEpochMs: nowEpochMs,
    );
    await saveProfile(fresh);
  }
}
