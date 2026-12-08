import '../models/mission_plan.dart';

/// Transactional persistence port for [MissionPlan] and ordered [MissionSegment]s.
abstract interface class MissionRepository {
  Future<void> saveMission(MissionPlan plan);
  Future<MissionPlan?> getMission(String missionId);
  Future<List<MissionPlan>> listActiveMissions();
  Future<void> softDeleteMission(
    String missionId, {
    required int updatedAtEpochMs,
  });
  Future<void> hardDeleteMission(String missionId);
}
