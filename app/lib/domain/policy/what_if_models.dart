import 'package:equatable/equatable.dart';

import '../forecast/forecast_models.dart';
import '../forecast/workload_catalog.dart';
import '../models/mission_plan.dart';
import '../models/provenance.dart';
import '../models/recommendation_decision.dart';
import '../ports/safe_action_port.dart';

/// Qualitative disruption ordering used strictly in lexicographic order
/// (never converted to hidden numeric recommendation weights).
enum DisruptionTier {
  ownAppSafe(0, 'Zero user-task impact (Stay On app only)'),
  contextPrepNoQualityLoss(1, 'Preparation only (no core feature drop)'),
  fidelityReduction(2, 'Lower media/display fidelity on non-critical tasks'),
  deferNonCritical(3, 'Defer non-critical tasks until next charge'),
  osHandoff(4, 'User-controlled Android Settings screen');

  const DisruptionTier(this.orderIndex, this.label);
  final int orderIndex;
  final String label;
}

/// Qualitative benefit tiers paired strictly with `Simulated` disclaimers.
enum BenefitDirectionTier {
  substantial('Substantial modeled draw reduction'),
  modest('Modest modeled draw reduction'),
  minor('Minor modeled draw reduction'),
  appOnlyNoDeviceClaim(
    'App-only self-control (does not model phone-wide % saving)',
  ),
  manualOsDependent('Depends on manual choice in Android Settings'),
  worseOrNeutral('No reduction (increases or leaves modeled draw unchanged)');

  const BenefitDirectionTier(this.label);
  final String label;
}

/// Signal assumption toggle inside the deterministic What-If sandbox (`SIMULATED`).
enum WhatIfSignalAssumption {
  keepOriginal('Original plan signal'),
  fourGGood('Assume 4G (Good)'),
  wifiGood('Assume Wi-Fi (Good)'),
  weakRetrying('Stress-test Weak / Retrying cellular');

  const WhatIfSignalAssumption(this.label);
  final String label;

  NetworkSignalTier? toNetworkTier() {
    return switch (this) {
      WhatIfSignalAssumption.keepOriginal => null,
      WhatIfSignalAssumption.fourGGood => NetworkSignalTier.fourGGood,
      WhatIfSignalAssumption.wifiGood => NetworkSignalTier.wifiGood,
      WhatIfSignalAssumption.weakRetrying => NetworkSignalTier.cellularWeak,
    };
  }

  SignalQuality? toSignalOverride() {
    return switch (this) {
      WhatIfSignalAssumption.keepOriginal => null,
      WhatIfSignalAssumption.fourGGood => SignalQuality.good,
      WhatIfSignalAssumption.wifiGood => SignalQuality.good,
      WhatIfSignalAssumption.weakRetrying => SignalQuality.weakRetrying,
    };
  }
}

/// Immutable counterfactual sandbox toggles (`SIMULATED` / `USER_PLAN_CHANGE`).
///
/// Leaving all fields false / keepOriginal evaluates a clone identical to the
/// original plan while preserving full scenario provenance metadata.
class WhatIfScenarioConfig extends Equatable {
  const WhatIfScenarioConfig({
    this.stepDownVideo4kTo1080p = false,
    this.capBrightnessToMedium = false,
    this.prepareOfflineContentOnWifi = false,
    this.deferDeferrableTasks = false,
    this.signalAssumption = WhatIfSignalAssumption.keepOriginal,
  });

  final bool stepDownVideo4kTo1080p;
  final bool capBrightnessToMedium;
  final bool prepareOfflineContentOnWifi;
  final bool deferDeferrableTasks;
  final WhatIfSignalAssumption signalAssumption;

  bool get hasAnyChange =>
      stepDownVideo4kTo1080p ||
      capBrightnessToMedium ||
      prepareOfflineContentOnWifi ||
      deferDeferrableTasks ||
      signalAssumption != WhatIfSignalAssumption.keepOriginal;

  bool get hasAdoptablePlanEdits =>
      stepDownVideo4kTo1080p ||
      capBrightnessToMedium ||
      prepareOfflineContentOnWifi ||
      deferDeferrableTasks;

  String get deterministicKey =>
      'cam4k=${stepDownVideo4kTo1080p ? 1 : 0}|'
      'bright=${capBrightnessToMedium ? 1 : 0}|'
      'offline=${prepareOfflineContentOnWifi ? 1 : 0}|'
      'defer=${deferDeferrableTasks ? 1 : 0}|'
      'sig=${signalAssumption.name}';

  WhatIfScenarioConfig copyWith({
    bool? stepDownVideo4kTo1080p,
    bool? capBrightnessToMedium,
    bool? prepareOfflineContentOnWifi,
    bool? deferDeferrableTasks,
    WhatIfSignalAssumption? signalAssumption,
  }) {
    return WhatIfScenarioConfig(
      stepDownVideo4kTo1080p:
          stepDownVideo4kTo1080p ?? this.stepDownVideo4kTo1080p,
      capBrightnessToMedium:
          capBrightnessToMedium ?? this.capBrightnessToMedium,
      prepareOfflineContentOnWifi:
          prepareOfflineContentOnWifi ?? this.prepareOfflineContentOnWifi,
      deferDeferrableTasks: deferDeferrableTasks ?? this.deferDeferrableTasks,
      signalAssumption: signalAssumption ?? this.signalAssumption,
    );
  }

  @override
  List<Object?> get props => [
    stepDownVideo4kTo1080p,
    capBrightnessToMedium,
    prepareOfflineContentOnWifi,
    deferDeferrableTasks,
    signalAssumption,
  ];
}

/// Domain-level forked counterfactual scenario carrying provenance, seed,
/// modified inputs, and simulated `ForecastEngine` comparison output.
class WhatIfScenarioResult extends Equatable {
  const WhatIfScenarioResult({
    required this.scenarioId,
    required this.originalMissionId,
    required this.seed,
    required this.provenance,
    required this.config,
    required this.changedParameters,
    required this.preservedCriticalTasks,
    required this.modifiedTaskSummaries,
    required this.scenarioPlan,
    required this.originalForecast,
    required this.scenarioForecast,
  });

  final String scenarioId;
  final String originalMissionId;
  final int seed;
  final ProvenanceKind provenance;
  final WhatIfScenarioConfig config;
  final List<String> changedParameters;
  final List<String> preservedCriticalTasks;
  final List<String> modifiedTaskSummaries;
  final MissionPlan scenarioPlan;
  final MissionForecastResult originalForecast;
  final MissionForecastResult scenarioForecast;

  /// Modeled difference between Scenario Twin Base SOC and Original Twin Base
  /// SOC (`Simulated` only — never a measured battery saving).
  double get simulatedDeltaBaseSocPct =>
      scenarioForecast.baseEndSoc - originalForecast.baseEndSoc;

  bool get improvesRiskBand =>
      scenarioForecast.riskBand.index < originalForecast.riskBand.index;

  bool get preservesCriticalSegments =>
      preservedCriticalTasks.isNotEmpty ||
      !scenarioPlan.segments.any((s) => s.priority == SegmentPriority.critical);

  @override
  List<Object?> get props => [
    scenarioId,
    originalMissionId,
    seed,
    provenance,
    config,
    changedParameters,
    preservedCriticalTasks,
    modifiedTaskSummaries,
    scenarioPlan,
    originalForecast,
    scenarioForecast,
  ];
}

/// Explainable policy recommendation or control action produced by [PolicyEngine].
class PolicyRecommendation extends Equatable {
  const PolicyRecommendation({
    required this.actionCode,
    required this.title,
    required this.changeConsidered,
    required this.controlType,
    required this.disruptionTier,
    required this.provenance,
    required this.preservedCriticalSummary,
    required this.affectedTasksSummary,
    required this.qualityTradeoff,
    required this.benefitDirection,
    required this.benefitTier,
    required this.riskDirectionSummary,
    required this.confidenceAndAssumptions,
    required this.isEligible,
    this.rejectionReason,
    this.isTiedWithPrevious = false,
    this.configPatch,
    this.simulatedLowEndSoc,
    this.simulatedBaseEndSoc,
    this.simulatedHighEndSoc,
    this.simulatedDeltaBaseSoc,
    this.simulatedRiskBand,
    this.settingsTarget,
  });

  final String actionCode;
  final String title;
  final String changeConsidered;
  final ControlType controlType;
  final DisruptionTier disruptionTier;
  final ProvenanceKind provenance;
  final String preservedCriticalSummary;
  final String affectedTasksSummary;
  final String qualityTradeoff;
  final String benefitDirection;
  final BenefitDirectionTier benefitTier;
  final String riskDirectionSummary;
  final String confidenceAndAssumptions;
  final bool isEligible;
  final String? rejectionReason;
  final bool isTiedWithPrevious;
  final WhatIfScenarioConfig? configPatch;
  final double? simulatedLowEndSoc;
  final double? simulatedBaseEndSoc;
  final double? simulatedHighEndSoc;
  final double? simulatedDeltaBaseSoc;
  final RiskBand? simulatedRiskBand;
  final SettingsTarget? settingsTarget;

  RecommendationDecision toDecision({
    required String decisionId,
    required String forecastRunId,
    required DecisionStatus status,
    int? userConfirmedAtMs,
    int? revertedAtMs,
  }) {
    final tier = controlType.toActionTier();
    return RecommendationDecision(
      decisionId: decisionId,
      forecastRunId: forecastRunId,
      actionCode: actionCode,
      actionTier: tier,
      provenance: provenance,
      tradeoffSummary: qualityTradeoff,
      benefitDirection: benefitDirection,
      deltaBaseSocSimulated: tier == ActionTier.directSelfControl
          ? null
          : simulatedDeltaBaseSoc,
      simulatedRiskBand: tier == ActionTier.directSelfControl
          ? null
          : simulatedRiskBand,
      decisionStatus: status,
      userConfirmedAtMs: userConfirmedAtMs,
      revertedAtMs: revertedAtMs,
    );
  }

  @override
  List<Object?> get props => [
    actionCode,
    title,
    changeConsidered,
    controlType,
    disruptionTier,
    provenance,
    preservedCriticalSummary,
    affectedTasksSummary,
    qualityTradeoff,
    benefitDirection,
    benefitTier,
    riskDirectionSummary,
    confidenceAndAssumptions,
    isEligible,
    rejectionReason,
    isTiedWithPrevious,
    configPatch,
    simulatedLowEndSoc,
    simulatedBaseEndSoc,
    simulatedHighEndSoc,
    simulatedDeltaBaseSoc,
    simulatedRiskBand,
    settingsTarget,
  ];
}

class PolicyEvaluationResult extends Equatable {
  const PolicyEvaluationResult({
    required this.planRecommendations,
    required this.appSelfControlRecommendation,
    required this.settingsHandoffRecommendations,
    required this.filteredOutReasons,
    required this.emptyGuidanceMessage,
  });

  /// Eligible `USER_PLAN_CHANGE` / `SIMULATED` recommendations ordered strictly
  /// by the approved lexicographic safety rules (zero opaque numeric weights).
  final List<PolicyRecommendation> planRecommendations;

  /// App-owned `DIRECT_SELF_CONTROL` (`Stay On Saver`) card.
  final PolicyRecommendation appSelfControlRecommendation;

  /// User-guided Android Settings handoffs (`SETTINGS_HANDOFF`).
  final List<PolicyRecommendation> settingsHandoffRecommendations;

  /// Plain-English reasons candidate plan edits were rejected (e.g. Critical
  /// task protection).
  final List<String> filteredOutReasons;

  /// Shown when no safe eligible non-critical plan reduction improves margin.
  final String? emptyGuidanceMessage;

  @override
  List<Object?> get props => [
    planRecommendations,
    appSelfControlRecommendation,
    settingsHandoffRecommendations,
    filteredOutReasons,
    emptyGuidanceMessage,
  ];
}
