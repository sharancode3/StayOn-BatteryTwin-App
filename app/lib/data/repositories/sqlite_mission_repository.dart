import '../../domain/models/mission_plan.dart';
import '../../domain/repositories/mission_repository.dart';
import '../db/stay_on_sql_executor.dart';
import '../mappers/mission_mapper.dart';

class SqliteMissionRepository implements MissionRepository {
  const SqliteMissionRepository(this._db);

  final StayOnSqlDatabase _db;

  @override
  Future<void> saveMission(MissionPlan plan) async {
    final missionRow = MissionMapper.missionToRow(plan);
    await _db.runInTransaction((txn) async {
      final updated = await txn.rawUpdate(
        '''
UPDATE missions
SET title = ?,
    is_preset = ?,
    preset_code = ?,
    horizon_min = ?,
    next_charge_epoch_ms = ?,
    reserve_soc_pct = ?,
    created_at_epoch_ms = ?,
    updated_at_epoch_ms = ?,
    is_deleted = ?
WHERE mission_id = ?;
''',
        [
          missionRow['title'],
          missionRow['is_preset'],
          missionRow['preset_code'],
          missionRow['horizon_min'],
          missionRow['next_charge_epoch_ms'],
          missionRow['reserve_soc_pct'],
          missionRow['created_at_epoch_ms'],
          missionRow['updated_at_epoch_ms'],
          missionRow['is_deleted'],
          missionRow['mission_id'],
        ],
      );
      if (updated == 0) {
        await txn.rawInsert(
          '''
INSERT INTO missions (
  mission_id,
  title,
  is_preset,
  preset_code,
  horizon_min,
  next_charge_epoch_ms,
  reserve_soc_pct,
  created_at_epoch_ms,
  updated_at_epoch_ms,
  is_deleted
) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
''',
          [
            missionRow['mission_id'],
            missionRow['title'],
            missionRow['is_preset'],
            missionRow['preset_code'],
            missionRow['horizon_min'],
            missionRow['next_charge_epoch_ms'],
            missionRow['reserve_soc_pct'],
            missionRow['created_at_epoch_ms'],
            missionRow['updated_at_epoch_ms'],
            missionRow['is_deleted'],
          ],
        );
      }

      await txn.rawDelete(
        'DELETE FROM mission_segments WHERE mission_id = ?;',
        [plan.missionId],
      );

      for (final seg in plan.segments) {
        final segRow = MissionMapper.segmentToRow(seg);
        await txn.rawInsert(
          '''
INSERT INTO mission_segments (
  segment_id,
  mission_id,
  seq_order,
  task_type,
  duration_min,
  priority,
  brightness_tier,
  network_signal_tier,
  camera_tier,
  thermal_assumption,
  display_label
) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
''',
          [
            segRow['segment_id'],
            segRow['mission_id'],
            segRow['seq_order'],
            segRow['task_type'],
            segRow['duration_min'],
            segRow['priority'],
            segRow['brightness_tier'],
            segRow['network_signal_tier'],
            segRow['camera_tier'],
            segRow['thermal_assumption'],
            segRow['display_label'],
          ],
        );
      }
    });
  }

  @override
  Future<MissionPlan?> getMission(String missionId) async {
    final missionRows = await _db.rawQuery(
      'SELECT * FROM missions WHERE mission_id = ? LIMIT 1;',
      [missionId],
    );
    if (missionRows.isEmpty) return null;

    final segRows = await _db.rawQuery(
      'SELECT * FROM mission_segments WHERE mission_id = ? ORDER BY seq_order ASC;',
      [missionId],
    );
    return MissionMapper.missionFromRows(missionRows.first, segRows);
  }

  @override
  Future<List<MissionPlan>> listActiveMissions() async {
    final missionRows = await _db.rawQuery(
      'SELECT * FROM missions WHERE is_deleted = 0 ORDER BY updated_at_epoch_ms DESC;',
    );
    final List<MissionPlan> plans = [];
    for (final mRow in missionRows) {
      final id = mRow['mission_id'] as String;
      final segRows = await _db.rawQuery(
        'SELECT * FROM mission_segments WHERE mission_id = ? ORDER BY seq_order ASC;',
        [id],
      );
      plans.add(MissionMapper.missionFromRows(mRow, segRows));
    }
    return plans;
  }

  @override
  Future<void> softDeleteMission(
    String missionId, {
    required int updatedAtEpochMs,
  }) async {
    await _db.rawUpdate(
      'UPDATE missions SET is_deleted = 1, updated_at_epoch_ms = ? WHERE mission_id = ?;',
      [updatedAtEpochMs, missionId],
    );
  }

  @override
  Future<void> hardDeleteMission(String missionId) async {
    await _db.rawDelete('DELETE FROM missions WHERE mission_id = ?;', [
      missionId,
    ]);
  }
}
