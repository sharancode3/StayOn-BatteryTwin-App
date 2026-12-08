import '../../domain/evidence/routine_pattern_learner.dart';
import '../../domain/models/provenance.dart';
import '../../domain/repositories/learned_routine_repository.dart';
import '../db/stay_on_sql_executor.dart';

class SqliteLearnedRoutineRepository implements LearnedRoutineRepository {
  const SqliteLearnedRoutineRepository(this._db);

  final StayOnSqlDatabase _db;

  @override
  Future<List<LearnedRoutinePattern>> listPatterns({
    bool includeDeleted = false,
  }) async {
    final rows = await _db.rawQuery(
      includeDeleted
          ? 'SELECT * FROM learned_routines ORDER BY updated_at_epoch_ms DESC;'
          : 'SELECT * FROM learned_routines WHERE is_deleted = 0 ORDER BY updated_at_epoch_ms DESC;',
    );
    return rows.map(_fromRow).toList();
  }

  @override
  Future<void> upsertPattern(LearnedRoutinePattern pattern) async {
    await _db.rawInsert(
      '''
INSERT OR REPLACE INTO learned_routines (
  pattern_id,
  label,
  time_bucket,
  dominant_task_type,
  typical_horizon_min,
  typical_reserve_pct,
  supporting_run_count,
  confidence_label,
  is_user_edited,
  is_deleted,
  updated_at_epoch_ms
) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
''',
      [
        pattern.patternId,
        pattern.label,
        pattern.timeBucket,
        pattern.dominantTaskType.dbValue,
        pattern.typicalHorizonMin,
        pattern.typicalReservePct,
        pattern.supportingRunCount,
        pattern.confidenceLabel,
        pattern.isUserEdited ? 1 : 0,
        pattern.isDeleted ? 1 : 0,
        pattern.updatedAtEpochMs,
      ],
    );
  }

  @override
  Future<void> markDeleted(
    String patternId, {
    required int updatedAtEpochMs,
  }) async {
    final updated = await _db.rawUpdate(
      '''
UPDATE learned_routines
SET is_deleted = 1,
    is_user_edited = 1,
    updated_at_epoch_ms = ?
WHERE pattern_id = ?;
''',
      [updatedAtEpochMs, patternId],
    );
    if (updated == 0) {
      await upsertPattern(
        LearnedRoutinePattern(
          patternId: patternId,
          label: 'Deleted routine',
          timeBucket: 'Morning',
          dominantTaskType: MissionTaskType.standby,
          typicalHorizonMin: 60,
          typicalReservePct: 15,
          supportingRunCount: 0,
          confidenceLabel: 'Dismissed',
          isUserEdited: true,
          isDeleted: true,
          updatedAtEpochMs: updatedAtEpochMs,
        ),
      );
    }
  }

  static LearnedRoutinePattern _fromRow(Map<String, Object?> row) {
    return LearnedRoutinePattern(
      patternId: row['pattern_id'] as String,
      label: row['label'] as String,
      timeBucket: row['time_bucket'] as String,
      dominantTaskType: MissionTaskType.fromDb(
        row['dominant_task_type'] as String,
      ),
      typicalHorizonMin: row['typical_horizon_min'] as int,
      typicalReservePct: row['typical_reserve_pct'] as int,
      supportingRunCount: row['supporting_run_count'] as int,
      confidenceLabel: row['confidence_label'] as String,
      isUserEdited: (row['is_user_edited'] as int) == 1,
      isDeleted: (row['is_deleted'] as int) == 1,
      updatedAtEpochMs: row['updated_at_epoch_ms'] as int,
    );
  }
}
