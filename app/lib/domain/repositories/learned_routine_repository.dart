import '../evidence/routine_pattern_learner.dart';

/// Persistence contract for locally derived routine/charge-window patterns.
abstract interface class LearnedRoutineRepository {
  Future<List<LearnedRoutinePattern>> listPatterns({
    bool includeDeleted = false,
  });

  Future<void> upsertPattern(LearnedRoutinePattern pattern);

  Future<void> markDeleted(String patternId, {required int updatedAtEpochMs});
}
