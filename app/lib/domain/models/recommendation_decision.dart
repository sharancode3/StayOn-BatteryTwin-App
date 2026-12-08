import 'package:equatable/equatable.dart';

import 'provenance.dart';

/// Persisted recommendation, settings handoff, or what-if commitment
/// (`05-data-model.md` Table 7).
class RecommendationDecision extends Equatable {
  RecommendationDecision({
    required this.decisionId,
    required this.forecastRunId,
    required this.actionCode,
    required this.actionTier,
    required this.provenance,
    required this.tradeoffSummary,
    required this.benefitDirection,
    this.deltaBaseSocSimulated,
    this.simulatedRiskBand,
    required this.decisionStatus,
    this.userConfirmedAtMs,
    this.revertedAtMs,
  }) {
    if (decisionId.trim().isEmpty || forecastRunId.trim().isEmpty) {
      throw ArgumentError('decisionId and forecastRunId must be non-empty');
    }
    if (actionCode.trim().isEmpty) {
      throw ArgumentError.value(actionCode, 'actionCode', 'Cannot be empty');
    }
    const allowedProvenances = {
      ProvenanceKind.measuredOsApi,
      ProvenanceKind.simulated,
      ProvenanceKind.userEntered,
    };
    if (!allowedProvenances.contains(provenance)) {
      throw ArgumentError.value(
        provenance,
        'provenance',
        'RecommendationDecision allows only measuredOsApi, simulated, or userEntered',
      );
    }
    if (actionTier == ActionTier.directSelfControl &&
        deltaBaseSocSimulated != null) {
      throw ArgumentError(
        'Direct app self-control should keep deltaBaseSocSimulated == null',
      );
    }
  }

  final String decisionId;
  final String forecastRunId;
  final String actionCode;
  final ActionTier actionTier;
  final ProvenanceKind provenance;
  final String tradeoffSummary;
  final String benefitDirection;
  final double? deltaBaseSocSimulated;
  final RiskBand? simulatedRiskBand;
  final DecisionStatus decisionStatus;
  final int? userConfirmedAtMs;
  final int? revertedAtMs;

  @override
  List<Object?> get props => [
    decisionId,
    forecastRunId,
    actionCode,
    actionTier,
    provenance,
    tradeoffSummary,
    benefitDirection,
    deltaBaseSocSimulated,
    simulatedRiskBand,
    decisionStatus,
    userConfirmedAtMs,
    revertedAtMs,
  ];
}
