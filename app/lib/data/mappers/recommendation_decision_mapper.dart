import '../../domain/models/provenance.dart';
import '../../domain/models/recommendation_decision.dart';

abstract final class RecommendationDecisionMapper {
  static Map<String, Object?> toRow(RecommendationDecision decision) {
    return {
      'decision_id': decision.decisionId,
      'forecast_run_id': decision.forecastRunId,
      'action_code': decision.actionCode,
      'action_tier': decision.actionTier.dbValue,
      'provenance': decision.provenance.dbValue,
      'tradeoff_summary': decision.tradeoffSummary,
      'benefit_direction': decision.benefitDirection,
      'delta_base_soc_simulated': decision.deltaBaseSocSimulated,
      'simulated_risk_band': decision.simulatedRiskBand?.dbValue,
      'decision_status': decision.decisionStatus.dbValue,
      'user_confirmed_at_ms': decision.userConfirmedAtMs,
      'reverted_at_ms': decision.revertedAtMs,
    };
  }

  static RecommendationDecision fromRow(Map<String, Object?> row) {
    final simBandRaw = row['simulated_risk_band'] as String?;
    return RecommendationDecision(
      decisionId: row['decision_id'] as String,
      forecastRunId: row['forecast_run_id'] as String,
      actionCode: row['action_code'] as String,
      actionTier: ActionTier.fromDb(row['action_tier'] as String),
      provenance: ProvenanceKind.fromDb(row['provenance'] as String),
      tradeoffSummary: row['tradeoff_summary'] as String,
      benefitDirection: row['benefit_direction'] as String,
      deltaBaseSocSimulated: (row['delta_base_soc_simulated'] as num?)
          ?.toDouble(),
      simulatedRiskBand: simBandRaw == null
          ? null
          : RiskBand.fromDb(simBandRaw),
      decisionStatus: DecisionStatus.fromDb(row['decision_status'] as String),
      userConfirmedAtMs: row['user_confirmed_at_ms'] as int?,
      revertedAtMs: row['reverted_at_ms'] as int?,
    );
  }
}
