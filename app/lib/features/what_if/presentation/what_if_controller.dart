import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/forecast/forecast_models.dart';
import '../../../domain/models/calibration_profile.dart';
import '../../../domain/models/device_capability_profile.dart';
import '../../../domain/models/mission_plan.dart';
import '../../../domain/models/provenance.dart';
import '../../../domain/policy/policy_engine.dart';
import '../../../domain/policy/what_if_models.dart';
import '../../../domain/policy/what_if_simulator.dart';
import '../../mission/presentation/mission_twin_controller.dart';
import '../../settings/presentation/settings_controller.dart';
import '../../shell/application/app_services_provider.dart';
import '../../telemetry/presentation/battery_center_controller.dart';
import '../../telemetry/presentation/battery_center_state.dart';

class StayOnOptimizeBundleSnapshot extends Equatable {
  const StayOnOptimizeBundleSnapshot({
    required this.priorSaverEnabled,
    required this.priorReducedMotion,
    required this.priorBackgroundCheckInOptIn,
    required this.priorAssistantLocalModelOptIn,
  });

  final bool priorSaverEnabled;
  final bool priorReducedMotion;
  final bool priorBackgroundCheckInOptIn;
  final bool priorAssistantLocalModelOptIn;

  @override
  List<Object?> get props => [
    priorSaverEnabled,
    priorReducedMotion,
    priorBackgroundCheckInOptIn,
    priorAssistantLocalModelOptIn,
  ];
}

class WhatIfSandboxState extends Equatable {
  const WhatIfSandboxState({
    this.config = const WhatIfScenarioConfig(),
    this.undoStack = const [],
    this.originalPlan,
    this.originalForecast,
    this.scenarioResult,
    this.policyResult,
    this.isAdopting = false,
    this.adoptedDecisionId,
    this.adoptedForecastRunId,
    this.preAdoptionPlan,
    this.preAdoptionForecast,
    this.dismissedRecommendationCodes = const {},
    this.keptBackgroundIntents = const {'Messaging & Calls', 'Navigation'},
    this.priorOptimizeBundle,
    this.feedbackMessage,
  });

  final WhatIfScenarioConfig config;
  final List<WhatIfScenarioConfig> undoStack;
  final MissionPlan? originalPlan;
  final MissionForecastResult? originalForecast;
  final WhatIfScenarioResult? scenarioResult;
  final PolicyEvaluationResult? policyResult;
  final bool isAdopting;
  final String? adoptedDecisionId;
  final String? adoptedForecastRunId;
  final MissionPlan? preAdoptionPlan;
  final MissionForecastResult? preAdoptionForecast;
  final Set<String> dismissedRecommendationCodes;
  final Set<String> keptBackgroundIntents;
  final StayOnOptimizeBundleSnapshot? priorOptimizeBundle;
  final String? feedbackMessage;

  bool get canUndoSandbox => undoStack.isNotEmpty;
  bool get canResetSandbox => config.hasAnyChange;
  bool get canAdoptPlan =>
      scenarioResult != null &&
      config.hasAdoptablePlanEdits &&
      scenarioResult!.changedParameters.isNotEmpty;
  bool get canUndoAdopt => preAdoptionPlan != null && adoptedDecisionId != null;
  bool get canUndoOwnAppOptimize => priorOptimizeBundle != null;

  WhatIfSandboxState copyWith({
    WhatIfScenarioConfig? config,
    List<WhatIfScenarioConfig>? undoStack,
    MissionPlan? originalPlan,
    MissionForecastResult? originalForecast,
    WhatIfScenarioResult? scenarioResult,
    PolicyEvaluationResult? policyResult,
    bool clearScenario = false,
    bool? isAdopting,
    String? adoptedDecisionId,
    String? adoptedForecastRunId,
    MissionPlan? preAdoptionPlan,
    MissionForecastResult? preAdoptionForecast,
    bool clearAdoptionUndo = false,
    Set<String>? dismissedRecommendationCodes,
    Set<String>? keptBackgroundIntents,
    StayOnOptimizeBundleSnapshot? priorOptimizeBundle,
    bool clearPriorOptimizeBundle = false,
    String? feedbackMessage,
    bool clearFeedback = false,
  }) {
    return WhatIfSandboxState(
      config: config ?? this.config,
      undoStack: undoStack ?? this.undoStack,
      originalPlan: clearScenario ? null : (originalPlan ?? this.originalPlan),
      originalForecast: clearScenario
          ? null
          : (originalForecast ?? this.originalForecast),
      scenarioResult: clearScenario
          ? null
          : (scenarioResult ?? this.scenarioResult),
      policyResult: clearScenario ? null : (policyResult ?? this.policyResult),
      isAdopting: isAdopting ?? this.isAdopting,
      adoptedDecisionId: clearAdoptionUndo
          ? null
          : (adoptedDecisionId ?? this.adoptedDecisionId),
      adoptedForecastRunId: clearAdoptionUndo
          ? null
          : (adoptedForecastRunId ?? this.adoptedForecastRunId),
      preAdoptionPlan: clearAdoptionUndo
          ? null
          : (preAdoptionPlan ?? this.preAdoptionPlan),
      preAdoptionForecast: clearAdoptionUndo
          ? null
          : (preAdoptionForecast ?? this.preAdoptionForecast),
      dismissedRecommendationCodes:
          dismissedRecommendationCodes ?? this.dismissedRecommendationCodes,
      keptBackgroundIntents:
          keptBackgroundIntents ?? this.keptBackgroundIntents,
      priorOptimizeBundle: clearPriorOptimizeBundle
          ? null
          : (priorOptimizeBundle ?? this.priorOptimizeBundle),
      feedbackMessage: clearFeedback
          ? null
          : (feedbackMessage ?? this.feedbackMessage),
    );
  }

  @override
  List<Object?> get props => [
    config,
    undoStack,
    originalPlan,
    originalForecast,
    scenarioResult,
    policyResult,
    isAdopting,
    adoptedDecisionId,
    adoptedForecastRunId,
    preAdoptionPlan,
    preAdoptionForecast,
    dismissedRecommendationCodes,
    keptBackgroundIntents,
    priorOptimizeBundle,
    feedbackMessage,
  ];
}

final whatIfControllerProvider =
    StateNotifierProvider<WhatIfController, WhatIfSandboxState>((ref) {
      final ctrl = WhatIfController(ref);
      ref.listen<MissionWorkspaceState>(missionTwinControllerProvider, (
        prev,
        next,
      ) {
        if (prev?.latestForecast != next.latestForecast ||
            prev?.hasCurrentForecast != next.hasCurrentForecast ||
            prev?.activeDraft != next.activeDraft) {
          ctrl.onInputsChanged();
        }
      });
      ref.listen<BatteryCenterUiState>(batteryCenterControllerProvider, (
        prev,
        next,
      ) {
        if (prev?.snapshot?.socPct.value != next.snapshot?.socPct.value ||
            prev?.snapshot?.chargeState.value !=
                next.snapshot?.chargeState.value ||
            prev?.snapshot?.thermalSeverity.value !=
                next.snapshot?.thermalSeverity.value ||
            prev?.calibration != next.calibration ||
            prev?.capabilities != next.capabilities ||
            prev?.isStayOnSaverOn != next.isStayOnSaverOn ||
            prev?.mode != next.mode) {
          ctrl.onInputsChanged();
        }
      });
      ctrl.onInputsChanged();
      return ctrl;
    });

/// Presentation controller for `S4` What-If Sandbox & Safe Policy Ranking.
///
/// Keeps counterfactual drafts strictly in memory unless the user explicitly
/// confirms `Adopt Adapted Plan`. Never modifies measured calibration.
class WhatIfController extends StateNotifier<WhatIfSandboxState> {
  WhatIfController(this._ref) : super(const WhatIfSandboxState());

  final Ref _ref;

  void onInputsChanged() {
    _recompute(config: state.config, undoStack: state.undoStack);
  }

  void _recompute({
    required WhatIfScenarioConfig config,
    required List<WhatIfScenarioConfig> undoStack,
    String? feedbackMessage,
    bool clearFeedback = false,
  }) {
    final missionState = _ref.read(missionTwinControllerProvider);
    final batteryState = _ref.read(batteryCenterControllerProvider);
    final originalForecast = missionState.latestForecast;
    final snapshot = batteryState.snapshot;

    if (originalForecast == null ||
        !missionState.hasCurrentForecast ||
        snapshot == null ||
        !snapshot.socPct.isAvailable) {
      state = state.copyWith(
        config: const WhatIfScenarioConfig(),
        undoStack: const [],
        clearScenario: true,
        clearAdoptionUndo: true,
        feedbackMessage: feedbackMessage,
        clearFeedback: clearFeedback,
      );
      return;
    }

    final originalPlan = missionState.activeDraft;
    final caps =
        batteryState.capabilities ?? DeviceCapabilityProfile.unprobed();
    final cal = batteryState.calibration ?? CalibrationProfile.initial();

    final scenarioResult = WhatIfSimulator.forkAndSimulate(
      originalPlan: originalPlan,
      originalForecast: originalForecast,
      startSnapshot: snapshot,
      capabilities: caps,
      calibration: cal,
      trailingSamples: batteryState.trailingSamples,
      config: config,
      protectCriticalSegments: true,
    );

    final policyResult = PolicyEngine.evaluate(
      originalPlan: originalPlan,
      originalForecast: originalForecast,
      startSnapshot: snapshot,
      capabilities: caps,
      calibration: cal,
      trailingSamples: batteryState.trailingSamples,
      isStayOnSaverOn: batteryState.isStayOnSaverOn,
    );

    state = state.copyWith(
      config: config,
      undoStack: undoStack,
      originalPlan: originalPlan,
      originalForecast: originalForecast,
      scenarioResult: scenarioResult,
      policyResult: policyResult,
      feedbackMessage: feedbackMessage,
      clearFeedback: clearFeedback,
    );
  }

  void _applyConfigChange(WhatIfScenarioConfig nextConfig, {String? feedback}) {
    if (nextConfig == state.config) return;
    final nextStack = [...state.undoStack, state.config];
    _recompute(
      config: nextConfig,
      undoStack: nextStack,
      feedbackMessage: feedback,
      clearFeedback: feedback == null,
    );
  }

  void toggleVideoStepDown(bool enabled) {
    _applyConfigChange(state.config.copyWith(stepDownVideo4kTo1080p: enabled));
  }

  void toggleBrightnessCap(bool enabled) {
    _applyConfigChange(state.config.copyWith(capBrightnessToMedium: enabled));
  }

  void toggleOfflinePrep(bool enabled) {
    _applyConfigChange(
      state.config.copyWith(prepareOfflineContentOnWifi: enabled),
    );
  }

  void toggleDeferDeferrable(bool enabled) {
    _applyConfigChange(state.config.copyWith(deferDeferrableTasks: enabled));
  }

  void setSignalAssumption(WhatIfSignalAssumption assumption) {
    _applyConfigChange(state.config.copyWith(signalAssumption: assumption));
  }

  void applyPolicyRecommendation(PolicyRecommendation rec) {
    final patch = rec.configPatch;
    if (patch == null) return;
    final merged = state.config.copyWith(
      stepDownVideo4kTo1080p:
          state.config.stepDownVideo4kTo1080p || patch.stepDownVideo4kTo1080p,
      capBrightnessToMedium:
          state.config.capBrightnessToMedium || patch.capBrightnessToMedium,
      prepareOfflineContentOnWifi:
          state.config.prepareOfflineContentOnWifi ||
          patch.prepareOfflineContentOnWifi,
      deferDeferrableTasks:
          state.config.deferDeferrableTasks || patch.deferDeferrableTasks,
      signalAssumption:
          patch.signalAssumption != WhatIfSignalAssumption.keepOriginal
          ? patch.signalAssumption
          : state.config.signalAssumption,
    );
    _applyConfigChange(
      merged,
      feedback: 'Applied "${rec.title}" to Simulated preview (not saved yet).',
    );
  }

  void undoLastSandboxChange() {
    if (state.undoStack.isEmpty) return;
    final nextStack = List<WhatIfScenarioConfig>.from(state.undoStack);
    final previous = nextStack.removeLast();
    _recompute(
      config: previous,
      undoStack: nextStack,
      feedbackMessage: 'Undid last What-If change.',
    );
  }

  void resetSandbox() {
    if (!state.config.hasAnyChange && state.undoStack.isEmpty) return;
    _recompute(
      config: const WhatIfScenarioConfig(),
      undoStack: const [],
      feedbackMessage: 'Reset What-If sandbox to original mission.',
    );
  }

  /// Explicitly persists user-adopted scenario edits + `RecommendationDecision`
  /// strictly marked `Simulated`, never touching calibration data.
  Future<bool> adoptAdaptedPlan() async {
    final scenario = state.scenarioResult;
    final originalPlan = state.originalPlan;
    final originalForecast = state.originalForecast;
    if (scenario == null ||
        originalPlan == null ||
        originalForecast == null ||
        !state.config.hasAdoptablePlanEdits) {
      return false;
    }

    state = state.copyWith(isAdopting: true, clearFeedback: true);

    final int nowMs = DateTime.now().millisecondsSinceEpoch;
    final adoptedPlan = MissionPlan(
      missionId: originalPlan.missionId,
      title: originalPlan.title,
      isPreset: false,
      presetCode: originalPlan.presetCode,
      horizonMin: scenario.scenarioPlan.horizonMin,
      nextChargeEpochMs: scenario.scenarioPlan.nextChargeEpochMs,
      reserveSocPct: scenario.scenarioPlan.reserveSocPct,
      createdAtEpochMs: originalPlan.createdAtEpochMs,
      updatedAtEpochMs: nowMs >= originalPlan.createdAtEpochMs
          ? nowMs
          : originalPlan.createdAtEpochMs,
      segments: scenario.scenarioPlan.segments,
    ).withStandbyPadding();

    final simRun = scenario.scenarioForecast.toForecastRun(
      createdAtEpochMs: nowMs,
      runKind: ForecastRunKind.deterministicReplay,
    );
    final decisionId = 'dec_plan_${scenario.scenarioId}_$nowMs';

    // Always update active mission draft & forecast synchronously in memory.
    _ref
        .read(missionTwinControllerProvider.notifier)
        .adoptPlanFromWhatIf(
          adoptedPlan: adoptedPlan,
          updatedForecast: scenario.scenarioForecast,
        );

    String notice =
        'Adopted What-If edits into Mission Plan (Simulated projection updated; Undo available).';

    try {
      final missionRepo = await _ref.read(missionRepoProvider.future);
      final forecastRepo = await _ref.read(forecastRepoProvider.future);
      final recRepo = await _ref.read(recommendationRepoProvider.future);

      if (missionRepo != null && forecastRepo != null && recRepo != null) {
        await missionRepo.saveMission(adoptedPlan);
        await forecastRepo.saveForecastRun(simRun);
        final decision =
            PolicyRecommendation(
              actionCode:
                  'ADOPT_PLAN_${scenario.changedParameters.join("_").toUpperCase()}',
              title: 'Adopted What-If Plan',
              changeConsidered: scenario.modifiedTaskSummaries.join('; '),
              controlType: ControlType.userPlanChange,
              disruptionTier: DisruptionTier.fidelityReduction,
              provenance: ProvenanceKind.simulated,
              preservedCriticalSummary: scenario.preservedCriticalTasks.join(
                ', ',
              ),
              affectedTasksSummary: scenario.modifiedTaskSummaries.join('; '),
              qualityTradeoff: scenario.modifiedTaskSummaries.isEmpty
                  ? 'User-adopted scenario edits'
                  : scenario.modifiedTaskSummaries.join('; '),
              benefitDirection:
                  'Simulated +${scenario.simulatedDeltaBaseSocPct.round()}% modeled Base shift',
              benefitTier: BenefitDirectionTier.modest,
              riskDirectionSummary:
                  'Simulated Risk: ${scenario.scenarioForecast.riskBand.label}',
              confidenceAndAssumptions:
                  'Simulated only (Seed ${scenario.seed})',
              isEligible: true,
              simulatedDeltaBaseSoc: scenario.simulatedDeltaBaseSocPct,
              simulatedRiskBand: scenario.scenarioForecast.riskBand,
            ).toDecision(
              decisionId: decisionId,
              forecastRunId: simRun.runId,
              status: DecisionStatus.userConfirmedPlan,
              userConfirmedAtMs: nowMs,
            );
        await recRepo.saveDecision(decision);
        notice =
            'Adopted What-If edits and recorded decision locally (Simulated; isolated from calibration).';
      }
    } catch (e) {
      notice = 'Adopted in memory (SQLite persist skipped: $e).';
    }

    state = state.copyWith(
      isAdopting: false,
      config: const WhatIfScenarioConfig(),
      undoStack: const [],
      adoptedDecisionId: decisionId,
      adoptedForecastRunId: simRun.runId,
      preAdoptionPlan: originalPlan,
      preAdoptionForecast: originalForecast,
      feedbackMessage: notice,
    );
    _recompute(
      config: const WhatIfScenarioConfig(),
      undoStack: const [],
      feedbackMessage: notice,
    );
    return true;
  }

  Future<void> undoAdoptAdaptedPlan() async {
    final priorPlan = state.preAdoptionPlan;
    final priorForecast = state.preAdoptionForecast;
    final decisionId = state.adoptedDecisionId;
    if (priorPlan == null) return;

    final int nowMs = DateTime.now().millisecondsSinceEpoch;
    _ref
        .read(missionTwinControllerProvider.notifier)
        .restorePreAdoptionPlan(
          priorPlan: priorPlan,
          priorForecast: priorForecast,
        );

    try {
      final missionRepo = await _ref.read(missionRepoProvider.future);
      final recRepo = await _ref.read(recommendationRepoProvider.future);
      if (missionRepo != null) {
        await missionRepo.saveMission(priorPlan);
      }
      if (recRepo != null && decisionId != null) {
        await recRepo.updateDecisionStatus(
          decisionId: decisionId,
          status: DecisionStatus.undone,
          revertedAtMs: nowMs,
        );
      }
    } catch (_) {}

    state = state.copyWith(
      clearAdoptionUndo: true,
      feedbackMessage: 'Undid plan adoption; restored original Mission Plan.',
    );
    _recompute(
      config: const WhatIfScenarioConfig(),
      undoStack: const [],
      feedbackMessage: 'Undid plan adoption; restored original Mission Plan.',
    );
  }

  void dismissRecommendation(String actionCode) {
    final next = Set<String>.from(state.dismissedRecommendationCodes)
      ..add(actionCode);
    state = state.copyWith(
      dismissedRecommendationCodes: next,
      feedbackMessage:
          'Recommendation ignored — your plan and device settings are unchanged.',
    );
  }

  void restoreDismissedRecommendations() {
    state = state.copyWith(
      dismissedRecommendationCodes: const {},
      feedbackMessage: 'Restored ignored recommendations.',
    );
  }

  void toggleKeepBackgroundIntent(String category) {
    final next = Set<String>.from(state.keptBackgroundIntents);
    if (!next.add(category)) {
      next.remove(category);
    }
    state = state.copyWith(keptBackgroundIntents: next);
  }

  /// Applies only Stay On-owned controls:
  /// 1) slower 60s foreground refresh + 2) reduced UI motion (`Stay On Saver`),
  /// 3) pausing optional background check-in, and 4) reduced-compute assistant
  /// mode (deterministic model only; no local LLM load).
  Future<void> applyStayOnOwnOptimizeBundle() async {
    final battery = _ref.read(batteryCenterControllerProvider);
    final settings = _ref.read(settingsControllerProvider);
    final snapshot = StayOnOptimizeBundleSnapshot(
      priorSaverEnabled: battery.isStayOnSaverOn,
      priorReducedMotion: settings.reducedMotion,
      priorBackgroundCheckInOptIn: settings.backgroundCheckInOptIn,
      priorAssistantLocalModelOptIn: settings.assistantLocalModelOptIn,
    );

    final batteryCtrl = _ref.read(batteryCenterControllerProvider.notifier);
    final settingsCtrl = _ref.read(settingsControllerProvider.notifier);
    await batteryCtrl.setStayOnSaverEnabled(true);
    if (!settings.reducedMotion) {
      await settingsCtrl.setReducedMotion(true);
    }
    if (settings.backgroundCheckInOptIn) {
      await settingsCtrl.setBackgroundCheckInOptIn(false);
    }
    if (settings.assistantLocalModelOptIn) {
      await settingsCtrl.setAssistantLocalModelOptIn(false);
    }

    state = state.copyWith(
      priorOptimizeBundle: snapshot,
      feedbackMessage:
          'Applied Stay On-only optimizations (60s refresh, reduced motion, background check-in paused, deterministic assistant). Android & other apps untouched.',
    );
  }

  Future<void> undoStayOnOwnOptimizeBundle() async {
    final prior = state.priorOptimizeBundle;
    if (prior == null) return;
    final batteryCtrl = _ref.read(batteryCenterControllerProvider.notifier);
    final settingsCtrl = _ref.read(settingsControllerProvider.notifier);

    await batteryCtrl.setStayOnSaverEnabled(prior.priorSaverEnabled);
    await settingsCtrl.setReducedMotion(prior.priorReducedMotion);
    await settingsCtrl.setBackgroundCheckInOptIn(
      prior.priorBackgroundCheckInOptIn,
    );
    await settingsCtrl.setAssistantLocalModelOptIn(
      prior.priorAssistantLocalModelOptIn,
    );

    state = state.copyWith(
      clearPriorOptimizeBundle: true,
      feedbackMessage:
          'Undid Stay On-only optimizations and restored your previous app settings.',
    );
  }
}
