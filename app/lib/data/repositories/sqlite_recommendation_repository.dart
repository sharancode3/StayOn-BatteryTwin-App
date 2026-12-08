import '../../domain/models/provenance.dart';
import '../../domain/models/recommendation_decision.dart';
import '../../domain/repositories/recommendation_repository.dart';
import '../db/stay_on_sql_executor.dart';
import '../mappers/recommendation_decision_mapper.dart';

class SqliteRecommendationRepository implements RecommendationRepository {
  const SqliteRecommendationRepository(this._db);

  final StayOnSqlDatabase _db;

  @override
  Future<void> saveDecision(RecommendationDecision decision) async {
    final row = RecommendationDecisionMapper.toRow(decision);
    await _db.rawInsert(
      '''
INSERT OR REPLACE INTO recommendation_decisions (
  decision_id,
  forecast_run_id,
  action_code,
  action_tier,
  provenance,
  tradeoff_summary,
  benefit_direction,
  delta_base_soc_simulated,
  simulated_risk_band,
  decision_status,
  user_confirmed_at_ms,
  reverted_at_ms
) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
''',
      [
        row['decision_id'],
        row['forecast_run_id'],
        row['action_code'],
        row['action_tier'],
        row['provenance'],
        row['tradeoff_summary'],
        row['benefit_direction'],
        row['delta_base_soc_simulated'],
        row['simulated_risk_band'],
        row['decision_status'],
        row['user_confirmed_at_ms'],
        row['reverted_at_ms'],
      ],
    );
  }

  @override
  Future<List<RecommendationDecision>> listDecisionsForRun(
    String forecastRunId,
  ) async {
    final rows = await _db.rawQuery(
      'SELECT * FROM recommendation_decisions WHERE forecast_run_id = ?;',
      [forecastRunId],
    );
    return rows.map(RecommendationDecisionMapper.fromRow).toList();
  }

  @override
  Future<void> updateDecisionStatus({
    required String decisionId,
    required DecisionStatus status,
    int? userConfirmedAtMs,
    int? revertedAtMs,
  }) async {
    await _db.rawUpdate(
      '''
UPDATE recommendation_decisions
SET decision_status = ?,
    user_confirmed_at_ms = COALESCE(?, user_confirmed_at_ms),
    reverted_at_ms = COALESCE(?, reverted_at_ms)
WHERE decision_id = ?;
''',
      [status.dbValue, userConfirmedAtMs, revertedAtMs, decisionId],
    );
  }
}
