import '../../domain/models/mission_plan.dart';
import '../../domain/models/provenance.dart';

abstract final class MissionMapper {
  static Map<String, Object?> missionToRow(MissionPlan plan) {
    return {
      'mission_id': plan.missionId,
      'title': plan.title,
      'is_preset': plan.isPreset ? 1 : 0,
      'preset_code': plan.presetCode,
      'horizon_min': plan.horizonMin,
      'next_charge_epoch_ms': plan.nextChargeEpochMs,
      'reserve_soc_pct': plan.reserveSocPct,
      'created_at_epoch_ms': plan.createdAtEpochMs,
      'updated_at_epoch_ms': plan.updatedAtEpochMs,
      'is_deleted': plan.isDeleted ? 1 : 0,
    };
  }

  static Map<String, Object?> segmentToRow(MissionSegment seg) {
    return {
      'segment_id': seg.segmentId,
      'mission_id': seg.missionId,
      'seq_order': seg.seqOrder,
      'task_type': seg.taskType.dbValue,
      'duration_min': seg.durationMin,
      'priority': seg.priority.dbValue,
      'brightness_tier': seg.brightnessTier.dbValue,
      'network_signal_tier': seg.networkSignalTier.dbValue,
      'camera_tier': seg.cameraTier.dbValue,
      'thermal_assumption': seg.thermalAssumption.dbValue,
      'display_label': seg.displayLabel,
    };
  }

  static MissionSegment segmentFromRow(Map<String, Object?> row) {
    final rawLabel = row['display_label'] as String?;
    final taskType = MissionTaskType.fromDb(row['task_type'] as String);
    return MissionSegment(
      segmentId: row['segment_id'] as String,
      missionId: row['mission_id'] as String,
      seqOrder: row['seq_order'] as int,
      taskType: taskType,
      durationMin: row['duration_min'] as int,
      priority: SegmentPriority.fromDb(row['priority'] as String),
      brightnessTier: BrightnessTier.fromDb(row['brightness_tier'] as String),
      networkSignalTier: NetworkSignalTier.fromDb(
        row['network_signal_tier'] as String,
      ),
      cameraTier: CameraTier.fromDb(row['camera_tier'] as String),
      thermalAssumption: ThermalAssumption.fromDb(
        row['thermal_assumption'] as String,
      ),
      displayLabel: rawLabel,
      isStandbyPadding:
          taskType == MissionTaskType.standby &&
          rawLabel == 'Standby until next charge',
    );
  }

  static MissionPlan missionFromRows(
    Map<String, Object?> missionRow,
    List<Map<String, Object?>> segmentRows,
  ) {
    final segments = segmentRows.map(segmentFromRow).toList();
    return MissionPlan(
      missionId: missionRow['mission_id'] as String,
      title: missionRow['title'] as String,
      isPreset: (missionRow['is_preset'] as int) == 1,
      presetCode: missionRow['preset_code'] as String?,
      horizonMin: missionRow['horizon_min'] as int,
      nextChargeEpochMs: missionRow['next_charge_epoch_ms'] as int?,
      reserveSocPct: missionRow['reserve_soc_pct'] as int,
      createdAtEpochMs: missionRow['created_at_epoch_ms'] as int,
      updatedAtEpochMs: missionRow['updated_at_epoch_ms'] as int,
      isDeleted: (missionRow['is_deleted'] as int) == 1,
      segments: segments,
    );
  }
}
