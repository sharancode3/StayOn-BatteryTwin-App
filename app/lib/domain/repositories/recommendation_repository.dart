import '../models/provenance.dart';
import '../models/recommendation_decision.dart';

/// Persistence port for user-confirmed actions, settings handoffs, and simulations.
abstract interface class RecommendationRepository {
  Future<void> saveDecision(RecommendationDecision decision);
  Future<List<RecommendationDecision>> listDecisionsForRun(
    String forecastRunId,
  );
  Future<void> updateDecisionStatus({
    required String decisionId,
    required DecisionStatus status,
    int? userConfirmedAtMs,
    int? revertedAtMs,
  });
}
