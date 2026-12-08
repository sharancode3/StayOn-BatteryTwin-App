import '../forecast/forecast_models.dart';
import '../models/calibration_profile.dart';
import '../models/device_capability_profile.dart';
import '../models/mission_plan.dart';
import '../models/provenance.dart';
import '../models/telemetry_snapshot.dart';
import '../ports/safe_action_port.dart';
import 'what_if_models.dart';
import 'what_if_simulator.dart';

/// Constrained, explainable recommendation policy selector (`03-TRD.md` §8 & `WF-07`).
///
/// Uses a transparent lexicographic filter with zero hidden weights or numeric
/// optimization scores:
/// 1. Reject actions that degrade/remove `Critical` tasks without user editing.
/// 2. Reject plan reductions that worsen risk/reserve margin or yield zero gain.
/// 3. Rank remaining options strictly by least-disruptive tier first, then
///    qualitative RiskBand improvement, then qualitative BenefitDirection tier.
/// 4. Mark incomparable/tied options as comparable alternatives rather than
///    fabricating an artificial rank difference.
abstract final class PolicyEngine {
  static PolicyEvaluationResult evaluate({
    required MissionPlan originalPlan,
    required MissionForecastResult originalForecast,
    required TelemetrySnapshot startSnapshot,
    required DeviceCapabilityProfile capabilities,
    required CalibrationProfile calibration,
    required List<TelemetrySnapshot> trailingSamples,
    required bool isStayOnSaverOn,
  }) {
    final List<String> rejectedReasons = <String>[];
    final List<PolicyRecommendation> eligiblePlanOptions =
        <PolicyRecommendation>[];

    final String criticalSummary = _describeCriticalTasks(originalPlan);

    // Candidate 1: Prepare offline maps / Wi-Fi pre-cache (lowest non-quality plan disruption)
    final bool hasAnyCellularTask = originalPlan.segments.any(
      (s) =>
          s.taskType != MissionTaskType.standby &&
          s.taskType != MissionTaskType.voiceAudio &&
          (s.networkSignalTier == NetworkSignalTier.cellularWeak ||
              s.networkSignalTier == NetworkSignalTier.fiveGGood ||
              s.networkSignalTier == NetworkSignalTier.fourGGood),
    );
    if (hasAnyCellularTask) {
      final hasEligibleCellularTarget = originalPlan.segments.any(
        (s) =>
            s.taskType != MissionTaskType.standby &&
            s.taskType != MissionTaskType.voiceAudio &&
            (s.networkSignalTier == NetworkSignalTier.cellularWeak ||
                s.networkSignalTier == NetworkSignalTier.fiveGGood ||
                s.networkSignalTier == NetworkSignalTier.fourGGood) &&
            (s.taskType == MissionTaskType.navigation ||
                s.priority != SegmentPriority.critical),
      );
      if (!hasEligibleCellularTarget) {
        rejectedReasons.add(
          'Offline/Wi-Fi prep skipped: active cellular task is marked Critical.',
        );
      } else {
        final sim = WhatIfSimulator.forkAndSimulate(
          originalPlan: originalPlan,
          originalForecast: originalForecast,
          startSnapshot: startSnapshot,
          capabilities: capabilities,
          calibration: calibration,
          trailingSamples: trailingSamples,
          config: const WhatIfScenarioConfig(prepareOfflineContentOnWifi: true),
          protectCriticalSegments: true,
        );
        _evaluateCandidateAndCollect(
          actionCode: 'SIM_OFFLINE_MAPS_PREP',
          title: 'Pre-download maps & media on Wi-Fi',
          changeConsidered:
              'Switch cellular navigation/uploads to offline pre-cached mode before departure',
          controlType: ControlType.userPlanChange,
          disruptionTier: DisruptionTier.contextPrepNoQualityLoss,
          qualityTradeoff:
              'Requires downloading before leaving Wi-Fi; disables live rerouting/cloud sync mid-trip.',
          criticalSummary: criticalSummary,
          sim: sim,
          eligibleOut: eligiblePlanOptions,
          rejectedReasonsOut: rejectedReasons,
        );
      }
    }

    // Candidate 2: Step down 4K Video -> 1080p
    final bool has4kSegment = originalPlan.segments.any(
      (s) => s.cameraTier == CameraTier.video4k,
    );
    if (has4kSegment) {
      final bool hasNonCritical4k = originalPlan.segments.any(
        (s) =>
            s.cameraTier == CameraTier.video4k &&
            s.priority != SegmentPriority.critical,
      );
      if (!hasNonCritical4k) {
        rejectedReasons.add(
          'Switch 4K -> 1080p rejected: Camera/Video is marked Critical (edit manually in Plan if desired).',
        );
      } else {
        final sim = WhatIfSimulator.forkAndSimulate(
          originalPlan: originalPlan,
          originalForecast: originalForecast,
          startSnapshot: startSnapshot,
          capabilities: capabilities,
          calibration: calibration,
          trailingSamples: trailingSamples,
          config: const WhatIfScenarioConfig(stepDownVideo4kTo1080p: true),
          protectCriticalSegments: true,
        );
        _evaluateCandidateAndCollect(
          actionCode: 'SIM_VIDEO_4K_TO_1080P',
          title: 'Lower video capture from 4K to 1080p',
          changeConsidered: 'Change non-critical 4K camera segments to 1080p',
          controlType: ControlType.userPlanChange,
          disruptionTier: DisruptionTier.fidelityReduction,
          qualityTradeoff:
              'Lower video sharpness (1080p instead of 4K); Navigation GPS untouched.',
          criticalSummary: criticalSummary,
          sim: sim,
          eligibleOut: eligiblePlanOptions,
          rejectedReasonsOut: rejectedReasons,
        );
      }
    }

    // Candidate 3: Cap Display Brightness High -> Medium on non-critical segments
    final bool hasHighBrightness = originalPlan.segments.any(
      (s) =>
          s.taskType != MissionTaskType.standby &&
          s.brightnessTier == BrightnessTier.high,
    );
    if (hasHighBrightness) {
      final bool hasNonCriticalHighBrightness = originalPlan.segments.any(
        (s) =>
            s.taskType != MissionTaskType.standby &&
            s.brightnessTier == BrightnessTier.high &&
            s.priority != SegmentPriority.critical,
      );
      if (!hasNonCriticalHighBrightness) {
        rejectedReasons.add(
          'Screen brightness cap skipped: only Critical segments use High brightness.',
        );
      } else {
        final sim = WhatIfSimulator.forkAndSimulate(
          originalPlan: originalPlan,
          originalForecast: originalForecast,
          startSnapshot: startSnapshot,
          capabilities: capabilities,
          calibration: calibration,
          trailingSamples: trailingSamples,
          config: const WhatIfScenarioConfig(capBrightnessToMedium: true),
          protectCriticalSegments: true,
        );
        _evaluateCandidateAndCollect(
          actionCode: 'SIM_CAP_BRIGHTNESS_MEDIUM',
          title: 'Reduce non-critical brightness to Medium',
          changeConsidered:
              'Adjust planned High screen brightness segments to Medium (~60%)',
          controlType: ControlType.userPlanChange,
          disruptionTier: DisruptionTier.fidelityReduction,
          qualityTradeoff:
              'Screen is dimmer outdoors during camera/social segments; Critical tasks stay bright.',
          criticalSummary: criticalSummary,
          sim: sim,
          eligibleOut: eligiblePlanOptions,
          rejectedReasonsOut: rejectedReasons,
        );
      }
    }

    // Candidate 4: Defer Deferrable tasks until next charge
    final bool hasDeferrableActive = originalPlan.segments.any(
      (s) =>
          s.priority == SegmentPriority.deferrable &&
          s.taskType != MissionTaskType.standby,
    );
    if (hasDeferrableActive) {
      final sim = WhatIfSimulator.forkAndSimulate(
        originalPlan: originalPlan,
        originalForecast: originalForecast,
        startSnapshot: startSnapshot,
        capabilities: capabilities,
        calibration: calibration,
        trailingSamples: trailingSamples,
        config: const WhatIfScenarioConfig(deferDeferrableTasks: true),
        protectCriticalSegments: true,
      );
      _evaluateCandidateAndCollect(
        actionCode: 'SIM_DEFER_DEFERRABLE',
        title: 'Defer optional tasks until next charge',
        changeConsidered:
            'Replace Deferrable segments with Standby until reaching charger',
        controlType: ControlType.userPlanChange,
        disruptionTier: DisruptionTier.deferNonCritical,
        qualityTradeoff:
            'Delays optional browsing/streaming until plugged in; Critical & Normal tasks untouched.',
        criticalSummary: criticalSummary,
        sim: sim,
        eligibleOut: eligiblePlanOptions,
        rejectedReasonsOut: rejectedReasons,
      );
    }

    // Candidate 5: Simulated Weak 5G Stress Test (`SIMULATED` axis, non-plan advisory)
    // Purely informative stress-test kept separate unless signal optimization applies;
    // lexicographic ranking applies strictly to improvement options above.

    // Lexicographic sort (zero opaque weights):
    // 1. DisruptionTier ascending (least disruptive first)
    // 2. Whether RiskBand improves over original
    // 3. BenefitDirectionTier ascending (Substantial -> Modest -> Minor)
    eligiblePlanOptions.sort((a, b) {
      final tierCmp = a.disruptionTier.orderIndex.compareTo(
        b.disruptionTier.orderIndex,
      );
      if (tierCmp != 0) return tierCmp;

      final aImprovedRisk =
          (a.simulatedRiskBand?.index ?? originalForecast.riskBand.index) <
          originalForecast.riskBand.index;
      final bImprovedRisk =
          (b.simulatedRiskBand?.index ?? originalForecast.riskBand.index) <
          originalForecast.riskBand.index;
      if (aImprovedRisk != bImprovedRisk) {
        return aImprovedRisk ? -1 : 1;
      }

      return a.benefitTier.index.compareTo(b.benefitTier.index);
    });

    // Mark tied / incomparable options explicitly rather than fabricating scores.
    final List<PolicyRecommendation> annotatedPlanOptions = [];
    for (int i = 0; i < eligiblePlanOptions.length; i++) {
      final cur = eligiblePlanOptions[i];
      bool tiedWithPrev = false;
      if (i > 0) {
        final prev = eligiblePlanOptions[i - 1];
        tiedWithPrev =
            prev.disruptionTier == cur.disruptionTier &&
            prev.benefitTier == cur.benefitTier &&
            prev.simulatedRiskBand == cur.simulatedRiskBand;
      }
      annotatedPlanOptions.add(
        PolicyRecommendation(
          actionCode: cur.actionCode,
          title: cur.title,
          changeConsidered: cur.changeConsidered,
          controlType: cur.controlType,
          disruptionTier: cur.disruptionTier,
          provenance: cur.provenance,
          preservedCriticalSummary: cur.preservedCriticalSummary,
          affectedTasksSummary: cur.affectedTasksSummary,
          qualityTradeoff: cur.qualityTradeoff,
          benefitDirection: cur.benefitDirection,
          benefitTier: cur.benefitTier,
          riskDirectionSummary: cur.riskDirectionSummary,
          confidenceAndAssumptions: cur.confidenceAndAssumptions,
          isEligible: cur.isEligible,
          rejectionReason: cur.rejectionReason,
          isTiedWithPrevious: tiedWithPrev,
          configPatch: cur.configPatch,
          simulatedLowEndSoc: cur.simulatedLowEndSoc,
          simulatedBaseEndSoc: cur.simulatedBaseEndSoc,
          simulatedHighEndSoc: cur.simulatedHighEndSoc,
          simulatedDeltaBaseSoc: cur.simulatedDeltaBaseSoc,
          simulatedRiskBand: cur.simulatedRiskBand,
          settingsTarget: cur.settingsTarget,
        ),
      );
    }

    // Own-App Direct Self-Control (`DIRECT_SELF_CONTROL`)
    final appSelfControl = PolicyRecommendation(
      actionCode: isStayOnSaverOn
          ? 'STAY_ON_SAVER_ACTIVE'
          : 'ENABLE_STAY_ON_SAVER',
      title: 'Stay On Saver (This app only)',
      changeConsidered: isStayOnSaverOn
          ? 'Active: 60s foreground refresh cadence and reduced in-app animations'
          : 'Slow Stay On foreground refresh from 10s to 60s and reduce in-app UI animations',
      controlType: ControlType.directSelfControl,
      disruptionTier: DisruptionTier.ownAppSafe,
      provenance: ProvenanceKind.measuredOsApi,
      preservedCriticalSummary:
          'All mission tasks and other apps untouched — affects Stay On only.',
      affectedTasksSummary: 'Stay On foreground refresh & animations only',
      qualityTradeoff:
          'Battery level card refreshes every 60s instead of 10s and animations settle immediately inside Stay On.',
      benefitDirection: BenefitDirectionTier.appOnlyNoDeviceClaim.label,
      benefitTier: BenefitDirectionTier.appOnlyNoDeviceClaim,
      riskDirectionSummary:
          'Reduces Stay On UI work while open; does not change System Battery Saver or other apps.',
      confidenceAndAssumptions:
          'Direct app state (${isStayOnSaverOn ? "ON" : "OFF"}). Measured locally with zero system privilege.',
      isEligible: true,
    );

    // User-Guided Android Settings Handoffs (`SETTINGS_HANDOFF`)
    final bool isOsSaverOn = startSnapshot.isOsPowerSaveMode.value == true;
    final settingsCards = <PolicyRecommendation>[
      PolicyRecommendation(
        actionCode: 'HANDOFF_OS_BATTERY_SAVER',
        title: isOsSaverOn
            ? 'System Battery Saver is ON'
            : 'Review Android Battery Saver Settings',
        changeConsidered: isOsSaverOn
            ? 'Android PowerManager reports System Battery Saver is already active'
            : 'Open Android OS Battery Saver screen for your manual review',
        controlType: ControlType.settingsHandoff,
        disruptionTier: DisruptionTier.osHandoff,
        provenance: ProvenanceKind.measuredOsApi,
        preservedCriticalSummary: criticalSummary,
        affectedTasksSummary:
            'System-level throttling (controlled solely by Android OS)',
        qualityTradeoff:
            'Android may limit background sync, location, or refresh rate until turned off.',
        benefitDirection: BenefitDirectionTier.manualOsDependent.label,
        benefitTier: BenefitDirectionTier.manualOsDependent,
        riskDirectionSummary:
            'Opening Settings does not assume toggled; Stay On re-reads OS state on return.',
        confidenceAndAssumptions:
            'Read-only PowerManager.isPowerSaveMode observation. Requires manual user toggle in Android.',
        isEligible: true,
        settingsTarget: SettingsTarget.batterySaver,
      ),
      PolicyRecommendation(
        actionCode: 'HANDOFF_OS_DISPLAY_SETTINGS',
        title: 'Review Android Display Brightness Settings',
        changeConsidered:
            'Open Android Display settings to adjust screen brightness manually',
        controlType: ControlType.settingsHandoff,
        disruptionTier: DisruptionTier.osHandoff,
        provenance: ProvenanceKind.measuredOsApi,
        preservedCriticalSummary: criticalSummary,
        affectedTasksSummary:
            'Device screen brightness / timeout (manual Android setting)',
        qualityTradeoff:
            'Lower screen brightness saves display draw at reduced outdoor glare visibility.',
        benefitDirection: BenefitDirectionTier.manualOsDependent.label,
        benefitTier: BenefitDirectionTier.manualOsDependent,
        riskDirectionSummary:
            'User decides inside Android Settings; no silent brightness mutation.',
        confidenceAndAssumptions:
            'Launched via Settings.ACTION_DISPLAY_SETTINGS if supported by device ROM.',
        isEligible: true,
        settingsTarget: SettingsTarget.display,
      ),
    ];

    final String? emptyGuidance = annotatedPlanOptions.isEmpty
        ? 'No low-impact non-critical task cuts remain that improve this forecast. '
              'Consider charging briefly before departure, manually editing segments in Plan, '
              'or adjusting your safety reserve.'
        : null;

    return PolicyEvaluationResult(
      planRecommendations: List<PolicyRecommendation>.unmodifiable(
        annotatedPlanOptions,
      ),
      appSelfControlRecommendation: appSelfControl,
      settingsHandoffRecommendations: List<PolicyRecommendation>.unmodifiable(
        settingsCards,
      ),
      filteredOutReasons: List<String>.unmodifiable(rejectedReasons),
      emptyGuidanceMessage: emptyGuidance,
    );
  }

  static void _evaluateCandidateAndCollect({
    required String actionCode,
    required String title,
    required String changeConsidered,
    required ControlType controlType,
    required DisruptionTier disruptionTier,
    required String qualityTradeoff,
    required String criticalSummary,
    required WhatIfScenarioResult sim,
    required List<PolicyRecommendation> eligibleOut,
    required List<String> rejectedReasonsOut,
  }) {
    final double deltaBase = sim.simulatedDeltaBaseSocPct;
    final originalRisk = sim.originalForecast.riskBand;
    final simRisk = sim.scenarioForecast.riskBand;

    // Gate 2: Reject if changes do not make mission safer or decrease margin.
    if (simRisk.index > originalRisk.index || deltaBase <= 0.2) {
      rejectedReasonsOut.add(
        '$title skipped: modeled improvement is negligible or does not help reach reserve.',
      );
      return;
    }

    final BenefitDirectionTier benefitTier;
    if (deltaBase >= 8.0) {
      benefitTier = BenefitDirectionTier.substantial;
    } else if (deltaBase >= 3.0) {
      benefitTier = BenefitDirectionTier.modest;
    } else {
      benefitTier = BenefitDirectionTier.minor;
    }

    final String riskDirection = simRisk != originalRisk
        ? 'Simulated risk shifts ${originalRisk.label} -> ${simRisk.label}'
        : 'Simulated risk stays ${simRisk.label} (${sim.scenarioForecast.baseEndSoc.round()}% Base vs ${sim.scenarioForecast.reserveSocPct}% reserve)';

    eligibleOut.add(
      PolicyRecommendation(
        actionCode: actionCode,
        title: title,
        changeConsidered: changeConsidered,
        controlType: controlType,
        disruptionTier: disruptionTier,
        provenance: ProvenanceKind.simulated,
        preservedCriticalSummary: criticalSummary,
        affectedTasksSummary: sim.modifiedTaskSummaries.isEmpty
            ? 'No segments changed'
            : sim.modifiedTaskSummaries.join('; '),
        qualityTradeoff: qualityTradeoff,
        benefitDirection:
            '${benefitTier.label} (+${deltaBase.round()}% modeled Base shift — Simulated, not measured)',
        benefitTier: benefitTier,
        riskDirectionSummary: riskDirection,
        confidenceAndAssumptions:
            'Confidence: ${sim.scenarioForecast.confidenceBand.label} • Seed ${sim.seed} • ${sim.scenarioForecast.confidenceRationale}',
        isEligible: true,
        configPatch: sim.config,
        simulatedLowEndSoc: sim.scenarioForecast.lowEndSoc,
        simulatedBaseEndSoc: sim.scenarioForecast.baseEndSoc,
        simulatedHighEndSoc: sim.scenarioForecast.highEndSoc,
        simulatedDeltaBaseSoc: deltaBase,
        simulatedRiskBand: simRisk,
      ),
    );
  }

  static String _describeCriticalTasks(MissionPlan plan) {
    final crit = plan.segments
        .where((s) => s.priority == SegmentPriority.critical)
        .map((s) => '${s.taskType.label} (${s.durationMin}m)')
        .toList();
    if (crit.isEmpty) {
      return 'No Critical segments pinned; non-critical changes checked against reserve.';
    }
    return 'Critical preserved: ${crit.join(', ')}';
  }
}
