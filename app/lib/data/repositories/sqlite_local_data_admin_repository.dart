import '../../domain/models/calibration_profile.dart';
import '../../domain/models/forecast_run.dart';
import '../../domain/models/mission_plan.dart';
import '../../domain/models/recommendation_decision.dart';
import '../../domain/repositories/local_data_admin_repository.dart';
import '../db/stay_on_sql_executor.dart';
import '../mappers/calibration_profile_mapper.dart';
import '../mappers/recommendation_decision_mapper.dart';
import '../preferences/stay_on_preferences.dart';
import 'sqlite_battery_sample_repository.dart';
import 'sqlite_calibration_repository.dart';
import 'sqlite_device_capability_repository.dart';
import 'sqlite_forecast_repository.dart';
import 'sqlite_mission_repository.dart';

class SqliteLocalDataAdminRepository implements LocalDataAdminRepository {
  SqliteLocalDataAdminRepository(this._db, this._preferences)
    : _capabilities = SqliteDeviceCapabilityRepository(_db),
      _samples = SqliteBatterySampleRepository(_db),
      _calibration = SqliteCalibrationRepository(_db),
      _missions = SqliteMissionRepository(_db),
      _forecasts = SqliteForecastRepository(_db);

  final StayOnSqlDatabase _db;
  final StayOnPreferencesStore _preferences;
  final SqliteDeviceCapabilityRepository _capabilities;
  final SqliteBatterySampleRepository _samples;
  final SqliteCalibrationRepository _calibration;
  final SqliteMissionRepository _missions;
  final SqliteForecastRepository _forecasts;

  @override
  Future<int> runRetentionPrune({required int nowEpochMs}) {
    final cutoffEpochMs = nowEpochMs - LocalDataAdminRepository.thirtyDaysMs;
    return _samples.pruneExpiredSamples(cutoffEpochMs: cutoffEpochMs);
  }

  @override
  Future<void> clearAllLocalData({
    required String coarseDeviceKey,
    required int nowEpochMs,
  }) async {
    final initialCal = CalibrationProfile.initial(
      coarseDeviceKey: coarseDeviceKey,
      updatedAtEpochMs: nowEpochMs,
    );
    final calRow = CalibrationProfileMapper.toRow(initialCal);

    await _db.runInTransaction((txn) async {
      await txn.rawDelete('DELETE FROM recommendation_decisions;');
      await txn.rawDelete('DELETE FROM forecast_runs;');
      await txn.rawDelete('DELETE FROM mission_segments;');
      await txn.rawDelete('DELETE FROM missions;');
      await txn.rawDelete('DELETE FROM learned_routines;');
      await txn.rawDelete('DELETE FROM battery_samples;');
      await txn.rawDelete('DELETE FROM calibration_profiles;');
      await txn.rawDelete('DELETE FROM device_capabilities;');
      await txn.rawInsert(
        '''
INSERT INTO calibration_profiles (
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
          calRow['profile_id'],
          calRow['coarse_device_key'],
          calRow['model_version'],
          calRow['alpha_dev'],
          calRow['sample_count_n'],
          calRow['residual_ema_pct'],
          calRow['residual_std_pct'],
          calRow['effective_energy_mwh'],
          calRow['last_clean_sample_id'],
          calRow['last_updated_epoch_ms'],
          calRow['last_skip_reason'],
        ],
      );
    }, immediate: true);

    await _preferences.clearAll();
  }

  @override
  Future<SanitizedEvidenceExport> prepareSanitizedExport({
    required int exportedAtEpochMs,
    bool includeSimulated = true,
  }) async {
    final capability = await _capabilities.getProfile();
    final calibration = await _calibration.getProfile();
    final List<MissionPlan> activeMissions = await _missions
        .listActiveMissions();
    final List<ForecastRun> runs = await _forecasts.listForecastHistory(
      isSimulated: includeSimulated ? null : false,
      limit: 200,
    );

    final Map<String, MissionPlan> missionsById = {
      for (final m in activeMissions) m.missionId: m,
    };
    for (final r in runs) {
      if (!missionsById.containsKey(r.missionId)) {
        final missing = await _missions.getMission(r.missionId);
        if (missing != null) {
          missionsById[missing.missionId] = missing;
        }
      }
    }
    final List<MissionPlan> missions = missionsById.values.toList();

    final runIds = runs.map((r) => r.runId).toSet();
    final List<RecommendationDecision> decisions = [];
    for (final id in runIds) {
      final rows = await _db.rawQuery(
        'SELECT * FROM recommendation_decisions WHERE forecast_run_id = ?;',
        [id],
      );
      decisions.addAll(rows.map(RecommendationDecisionMapper.fromRow));
    }

    return SanitizedEvidenceExport(
      exportedAtEpochMs: exportedAtEpochMs,
      capabilityProfile: capability,
      calibrationProfile: calibration,
      missions: missions,
      forecastRuns: runs,
      decisions: decisions,
    );
  }
}
