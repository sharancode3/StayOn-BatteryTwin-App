import '../../domain/models/forecast_run.dart';
import '../../domain/models/provenance.dart';
import '../../domain/repositories/forecast_repository.dart';
import '../db/stay_on_sql_executor.dart';
import '../mappers/forecast_run_mapper.dart';

class SqliteForecastRepository implements ForecastRepository {
  SqliteForecastRepository(this._db);

  final StayOnSqlDatabase _db;
  int _pendingSaveRevision = 0;

  int get pendingSaveRevision => _pendingSaveRevision;

  @override
  Future<void> saveForecastRun(ForecastRun run) async {
    final row = ForecastRunMapper.toRow(run);
    final updated = await _db.rawUpdate(
      '''
UPDATE forecast_runs
SET mission_id = ?,
    model_version = ?,
    run_kind = ?,
    is_simulated = ?,
    provenance = ?,
    start_sample_id = ?,
    start_soc_pct = ?,
    baseline_end_soc_pct = ?,
    baseline_rate_pct_per_hr = ?,
    baseline_status = ?,
    twin_low_end_soc = ?,
    twin_base_end_soc = ?,
    twin_high_end_soc = ?,
    risk_band = ?,
    confidence_band = ?,
    confidence_rationale = ?,
    uncertainty_drivers_json = ?,
    observed_end_soc_pct = ?,
    observed_end_epoch_ms = ?,
    observed_delta_soc_pct = ?,
    validation_status = ?,
    end_sample_id = ?,
    activity_adherence = ?,
    adherence_confirmed_at_ms = ?,
    created_at_epoch_ms = ?
WHERE run_id = ?;
''',
      [
        row['mission_id'],
        row['model_version'],
        row['run_kind'],
        row['is_simulated'],
        row['provenance'],
        row['start_sample_id'],
        row['start_soc_pct'],
        row['baseline_end_soc_pct'],
        row['baseline_rate_pct_per_hr'],
        row['baseline_status'],
        row['twin_low_end_soc'],
        row['twin_base_end_soc'],
        row['twin_high_end_soc'],
        row['risk_band'],
        row['confidence_band'],
        row['confidence_rationale'],
        row['uncertainty_drivers_json'],
        row['observed_end_soc_pct'],
        row['observed_end_epoch_ms'],
        row['observed_delta_soc_pct'],
        row['validation_status'],
        row['end_sample_id'],
        row['activity_adherence'],
        row['adherence_confirmed_at_ms'],
        row['created_at_epoch_ms'],
        row['run_id'],
      ],
    );
    if (updated == 0) {
      await _db.rawInsert(
        '''
INSERT INTO forecast_runs (
  run_id,
  mission_id,
  model_version,
  run_kind,
  is_simulated,
  provenance,
  start_sample_id,
  start_soc_pct,
  baseline_end_soc_pct,
  baseline_rate_pct_per_hr,
  baseline_status,
  twin_low_end_soc,
  twin_base_end_soc,
  twin_high_end_soc,
  risk_band,
  confidence_band,
  confidence_rationale,
  uncertainty_drivers_json,
  observed_end_soc_pct,
  observed_end_epoch_ms,
  observed_delta_soc_pct,
  validation_status,
  end_sample_id,
  activity_adherence,
  adherence_confirmed_at_ms,
  created_at_epoch_ms
) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
''',
        [
          row['run_id'],
          row['mission_id'],
          row['model_version'],
          row['run_kind'],
          row['is_simulated'],
          row['provenance'],
          row['start_sample_id'],
          row['start_soc_pct'],
          row['baseline_end_soc_pct'],
          row['baseline_rate_pct_per_hr'],
          row['baseline_status'],
          row['twin_low_end_soc'],
          row['twin_base_end_soc'],
          row['twin_high_end_soc'],
          row['risk_band'],
          row['confidence_band'],
          row['confidence_rationale'],
          row['uncertainty_drivers_json'],
          row['observed_end_soc_pct'],
          row['observed_end_epoch_ms'],
          row['observed_delta_soc_pct'],
          row['validation_status'],
          row['end_sample_id'],
          row['activity_adherence'],
          row['adherence_confirmed_at_ms'],
          row['created_at_epoch_ms'],
        ],
      );
    }
    if (!run.isSimulated && run.validationStatus == ValidationStatus.pending) {
      _pendingSaveRevision++;
    }
  }

  @override
  Future<ForecastRun?> getForecastRun(String runId) async {
    final rows = await _db.rawQuery(
      'SELECT * FROM forecast_runs WHERE run_id = ? LIMIT 1;',
      [runId],
    );
    if (rows.isEmpty) return null;
    return ForecastRunMapper.fromRow(rows.first);
  }

  @override
  Future<List<ForecastRun>> listForecastHistory({
    bool? isSimulated,
    int limit = 50,
  }) async {
    final List<Map<String, Object?>> rows;
    if (isSimulated == null) {
      rows = await _db.rawQuery(
        'SELECT * FROM forecast_runs ORDER BY created_at_epoch_ms DESC LIMIT ?;',
        [limit],
      );
    } else {
      rows = await _db.rawQuery(
        '''
SELECT * FROM forecast_runs
WHERE is_simulated = ?
ORDER BY created_at_epoch_ms DESC
LIMIT ?;
''',
        [isSimulated ? 1 : 0, limit],
      );
    }
    return rows.map(ForecastRunMapper.fromRow).toList();
  }

  @override
  Future<List<ForecastRun>> listMeasuredEvaluations({int limit = 50}) async {
    final rows = await _db.rawQuery(
      '''
SELECT * FROM forecast_runs
WHERE is_simulated = 0
  AND validation_status = 'COMPLETED_CLEAN'
ORDER BY created_at_epoch_ms DESC
LIMIT ?;
''',
      [limit],
    );
    return rows.map(ForecastRunMapper.fromRow).toList();
  }

  @override
  Future<void> recordObservedValidation({
    required String runId,
    required int observedEndSocPct,
    required int observedEndEpochMs,
    required double observedDeltaSocPct,
    required ValidationStatus validationStatus,
    String? endSampleId,
  }) async {
    if (validationStatus == ValidationStatus.simulatedOnly) {
      throw ArgumentError(
        'Observed validation cannot use ValidationStatus.simulatedOnly',
      );
    }
    final existing = await getForecastRun(runId);
    if (existing == null) {
      throw StateError('ForecastRun $runId not found');
    }
    if (existing.isSimulated) {
      throw StateError(
        'Refusing to record live observed outcomes onto simulated ForecastRun $runId',
      );
    }
    await _db.rawUpdate(
      '''
UPDATE forecast_runs
SET observed_end_soc_pct = ?,
    observed_end_epoch_ms = ?,
    observed_delta_soc_pct = ?,
    validation_status = ?,
    end_sample_id = ?
WHERE run_id = ? AND is_simulated = 0;
''',
      [
        observedEndSocPct,
        observedEndEpochMs,
        observedDeltaSocPct,
        validationStatus.dbValue,
        endSampleId,
        runId,
      ],
    );
  }

  @override
  Future<void> recordActivityAdherence({
    required String runId,
    required ActivityAdherence adherence,
    required int confirmedAtEpochMs,
  }) async {
    final existing = await getForecastRun(runId);
    if (existing == null) {
      throw StateError('ForecastRun $runId not found');
    }
    if (existing.isSimulated) {
      throw StateError(
        'Refusing to record activity adherence onto simulated ForecastRun $runId',
      );
    }
    await _db.rawUpdate(
      '''
UPDATE forecast_runs
SET activity_adherence = ?,
    adherence_confirmed_at_ms = ?
WHERE run_id = ? AND is_simulated = 0;
''',
      [adherence.dbValue, confirmedAtEpochMs, runId],
    );
  }
}
