import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/formatters/battery_formatters.dart';
import '../../../core/theme/stay_on_tokens.dart';
import '../../../core/widgets/accessible_chart_frame.dart';
import '../../../core/widgets/candy_button.dart';
import '../../../core/widgets/provenance_badge.dart';
import '../../../core/widgets/section_header.dart';
import '../../../core/widgets/settings_gear_button.dart';
import '../../../core/widgets/status_state_views.dart';
import '../../../core/widgets/sticker_card.dart';
import '../../../domain/models/mission_plan.dart';
import '../../../domain/models/provenance.dart';
import '../../../domain/policy/what_if_models.dart';
import '../../../domain/ports/safe_action_port.dart';
import '../../assistant/presentation/ask_stay_on_button.dart';
import '../../mission/presentation/mission_twin_controller.dart';
import '../../shell/presentation/shell_state_providers.dart';
import '../../telemetry/presentation/battery_center_controller.dart';
import '../../telemetry/presentation/battery_center_state.dart';
import 'safe_optimize_center.dart';
import 'what_if_controller.dart';

/// S4 — `Improve` screen (`WF-07`, `WF-08`, `WF-09`).
///
/// Focuses on the least disruptive way to protect the user's battery reserve
/// while separating modeled simulations (`Simulate`), own-app controls
/// (`This app only`), and OS Settings handoffs (`Open Android Settings`).
class WhatIfScreen extends ConsumerStatefulWidget {
  const WhatIfScreen({super.key});

  @override
  ConsumerState<WhatIfScreen> createState() => _WhatIfScreenState();
}

class _WhatIfScreenState extends ConsumerState<WhatIfScreen> {
  bool _showAllOptions = false;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final missionState = ref.watch(missionTwinControllerProvider);
    final batteryState = ref.watch(batteryCenterControllerProvider);
    final batteryCtrl = ref.read(batteryCenterControllerProvider.notifier);
    final whatIfState = ref.watch(whatIfControllerProvider);
    final whatIfCtrl = ref.read(whatIfControllerProvider.notifier);
    final showTable = ref.watch(forecastTableViewProvider);

    final forecast = missionState.latestForecast;
    final hasValidForecast =
        missionState.hasCurrentForecast && forecast != null;
    final scenario = hasValidForecast ? whatIfState.scenarioResult : null;
    final policy = hasValidForecast ? whatIfState.policyResult : null;
    final String? linkedRunId = hasValidForecast && missionState.isSavedRun
        ? forecast.runId
        : null;

    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          StayOnTokens.space4,
          StayOnTokens.space4,
          StayOnTokens.space4,
          StayOnTokens.space8,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              title: 'Improve',
              subtitle:
                  'Compare safe plan tweaks, Stay On controls, or Android Settings.',
              trailing: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                runSpacing: 4,
                children: const [
                  AskStayOnButton(
                    sourceRoute: '/improve',
                    screenContextLabel: 'Improve',
                  ),
                  SettingsGearButton(),
                ],
              ),
            ),
            const SizedBox(height: StayOnTokens.space3),
            if (!hasValidForecast || scenario == null || policy == null) ...[
              StickerCard(
                isFlat: true,
                backgroundColor: context.palette.amberTint,
                padding: const EdgeInsets.symmetric(
                  horizontal: StayOnTokens.space3,
                  vertical: StayOnTokens.space2,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline,
                      color: context.palette.inkPrimary,
                      size: 20,
                    ),
                    const SizedBox(width: StayOnTokens.space2),
                    Expanded(
                      child: Text(
                        missionState.isDirty
                            ? 'Plan changed — update your forecast on Plan to refresh tradeoffs.'
                            : 'Run a forecast on Plan first to unlock custom activity tradeoffs.',
                        style: textTheme.bodyMedium?.copyWith(
                          color: context.palette.inkPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        ref.read(missionWorkspaceStepProvider.notifier).state =
                            MissionWorkspaceStep.planner;
                        context.go('/plan');
                      },
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, StayOnTokens.minTouchTarget),
                      ),
                      child: const Text('Open Plan'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: StayOnTokens.space3),
            ] else ...[
              CandySecondaryButton(
                label: 'Back to result',
                icon: Icons.arrow_back,
                onPressed: () {
                  ref.read(missionWorkspaceStepProvider.notifier).state =
                      MissionWorkspaceStep.forecast;
                  context.go('/plan/forecast');
                },
              ),
              const SizedBox(height: StayOnTokens.space3),
              _ComparisonSummaryCard(
                scenario: scenario,
                planTitle: missionState.activeDraft.title,
                whatIfState: whatIfState,
                whatIfCtrl: whatIfCtrl,
              ),
              const SizedBox(height: StayOnTokens.space4),
              _RankedPolicySection(
                policy: policy,
                activeConfig: whatIfState.config,
                dismissedCodes: whatIfState.dismissedRecommendationCodes,
                showAllOptions: _showAllOptions,
                onToggleShowAll: () =>
                    setState(() => _showAllOptions = !_showAllOptions),
                onApplyPreview: (rec) {
                  StayOnTokens.triggerSelectionHaptic(context);
                  whatIfCtrl.applyPolicyRecommendation(rec);
                },
                onDismissRecommendation: whatIfCtrl.dismissRecommendation,
                onRestoreDismissed: whatIfCtrl.restoreDismissedRecommendations,
              ),
              const SizedBox(height: StayOnTokens.space4),
              AccessibleChartFrame(
                forecast: forecast,
                comparisonForecast: scenario.config.hasAnyChange
                    ? scenario.scenarioForecast
                    : null,
                comparisonLabel: 'Simulated option',
                showTable: showTable,
                onToggleView: (next) {
                  ref.read(forecastTableViewProvider.notifier).state = next;
                },
                emptyExplanation: 'Run a Plan forecast first.',
              ),
              const SizedBox(height: StayOnTokens.space4),
              _CustomWhatIfDisclosureCard(
                whatIfState: whatIfState,
                whatIfCtrl: whatIfCtrl,
                originalPlan: missionState.activeDraft,
              ),
              const SizedBox(height: StayOnTokens.space4),
            ],
            if (whatIfState.feedbackMessage != null) ...[
              ActionFeedbackBanner.fromMessage(whatIfState.feedbackMessage!),
              const SizedBox(height: StayOnTokens.space4),
            ],
            const SafeOptimizeBoundaryCard(),
            const SizedBox(height: StayOnTokens.space4),
            const ThisAppOptimizeBundleCard(),
            const SizedBox(height: StayOnTokens.space4),
            CuratedAndroidOptimizeChecklist(plan: missionState.activeDraft),
            const SizedBox(height: StayOnTokens.space4),
            _AndroidSettingsHandoffCard(
              batteryState: batteryState,
              missionPlan: missionState.activeDraft,
              onOpenSettings: (target) => batteryCtrl.openSystemSettings(
                target,
                linkedForecastRunId: linkedRunId,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ComparisonSummaryCard extends StatefulWidget {
  const _ComparisonSummaryCard({
    required this.scenario,
    required this.planTitle,
    required this.whatIfState,
    required this.whatIfCtrl,
  });

  final WhatIfScenarioResult scenario;
  final String planTitle;
  final WhatIfSandboxState whatIfState;
  final WhatIfController whatIfCtrl;

  @override
  State<_ComparisonSummaryCard> createState() => _ComparisonSummaryCardState();
}

class _ComparisonSummaryCardState extends State<_ComparisonSummaryCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _simDeltaController;
  late WhatIfScenarioConfig _lastConfig;

  @override
  void initState() {
    super.initState();
    _lastConfig = widget.scenario.config;
    _simDeltaController = AnimationController(
      vsync: this,
      duration: StayOnTokens.durationStandard,
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(covariant _ComparisonSummaryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextConfig = widget.scenario.config;
    if (nextConfig != _lastConfig) {
      _lastConfig = nextConfig;
      if (nextConfig.hasAnyChange &&
          !StayOnTokens.shouldReduceMotion(context)) {
        _simDeltaController.forward(from: 0.0);
      } else {
        _simDeltaController.value = 1.0;
      }
    }
  }

  @override
  void dispose() {
    _simDeltaController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scenario = widget.scenario;
    final planTitle = widget.planTitle;
    final whatIfState = widget.whatIfState;
    final whatIfCtrl = widget.whatIfCtrl;
    final textTheme = Theme.of(context).textTheme;
    final orig = scenario.originalForecast;
    final sim = scenario.scenarioForecast;
    final hasChange = scenario.config.hasAnyChange;
    final double deltaBase = scenario.simulatedDeltaBaseSocPct;
    final String deltaSign = deltaBase > 0 ? '+' : '';
    final bool reduceMotion = StayOnTokens.shouldReduceMotion(context);
    final simCurve = CurvedAnimation(
      parent: _simDeltaController,
      curve: StayOnTokens.curveEmphasized,
    );

    Widget simTile = _CompareOutcomeTile(
      heading: hasChange ? 'Simulated preview' : 'No change yet',
      rangeText: '${sim.lowEndSoc.round()}% – ${sim.highEndSoc.round()}%',
      middleText: 'Middle ${sim.baseEndSoc.round()}%',
      riskBand: sim.riskBand,
      accented: hasChange,
    );
    if (!reduceMotion && hasChange) {
      simTile = FadeTransition(
        opacity: Tween<double>(begin: 0.45, end: 1.0).animate(simCurve),
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.06),
            end: Offset.zero,
          ).animate(simCurve),
          child: simTile,
        ),
      );
    }

    return Semantics(
      label:
          'Original plan ends ${orig.lowEndSoc.round()} to ${orig.highEndSoc.round()} percent ${orig.riskBand.label}. '
          'Simulated option ends ${sim.lowEndSoc.round()} to ${sim.highEndSoc.round()} percent ${sim.riskBand.label}.',
      child: StickerCard(
        isHero: hasChange && scenario.improvesRiskBand,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: StayOnTokens.space2,
              runSpacing: StayOnTokens.space1,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Original vs. Simulated change',
                  style: textTheme.titleLarge,
                ),
                ProvenanceBadge.provenance(
                  ProvenanceKind.simulated,
                  compact: true,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '$planTitle • ${BatteryFormatters.formatMinutesShort(orig.horizonMin)} • Keep ${orig.reserveSocPct}%',
              style: textTheme.bodyMedium,
            ),
            const SizedBox(height: StayOnTokens.space3),
            LayoutBuilder(
              builder: (context, constraints) {
                final origTile = _CompareOutcomeTile(
                  heading: 'Original plan',
                  rangeText:
                      '${orig.lowEndSoc.round()}% – ${orig.highEndSoc.round()}%',
                  middleText: 'Middle ${orig.baseEndSoc.round()}%',
                  riskBand: orig.riskBand,
                  accented: false,
                );
                if (constraints.maxWidth < 300) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      origTile,
                      const SizedBox(height: StayOnTokens.space2),
                      simTile,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: origTile),
                    const SizedBox(width: StayOnTokens.space2),
                    Expanded(child: simTile),
                  ],
                );
              },
            ),
            const SizedBox(height: StayOnTokens.space3),
            Semantics(
              liveRegion: hasChange,
              child: Text(
                hasChange
                    ? 'Modeled difference: $deltaSign${deltaBase.toStringAsFixed(1)}% ending battery (Simulated only)'
                    : 'Select a recommendation below to preview its reserve effect.',
                style: textTheme.bodyMedium?.copyWith(
                  color: context.palette.inkPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (scenario.preservedCriticalTasks.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Critical preserved: ${scenario.preservedCriticalTasks.join(", ")}',
                style: textTheme.bodyMedium?.copyWith(
                  color: context.palette.emeraldInk,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
            if (whatIfState.canAdoptPlan ||
                whatIfState.canUndoSandbox ||
                whatIfState.canResetSandbox ||
                whatIfState.canUndoAdopt) ...[
              const SizedBox(height: StayOnTokens.space3),
              if (whatIfState.canAdoptPlan) ...[
                CandyPrimaryButton(
                  label: whatIfState.isAdopting
                      ? 'Applying...'
                      : 'Apply change to my plan',
                  icon: Icons.check_circle_outline,
                  onPressed: whatIfState.isAdopting
                      ? null
                      : () {
                          StayOnTokens.triggerSelectionHaptic(context);
                          whatIfCtrl.adoptAdaptedPlan();
                        },
                ),
                const SizedBox(height: StayOnTokens.space2),
              ],
              Wrap(
                spacing: StayOnTokens.space2,
                runSpacing: StayOnTokens.space2,
                children: [
                  if (whatIfState.canUndoSandbox)
                    CandySecondaryButton(
                      label: 'Undo step',
                      icon: Icons.undo,
                      onPressed: () {
                        StayOnTokens.triggerSelectionHaptic(context);
                        whatIfCtrl.undoLastSandboxChange();
                      },
                    ),
                  if (whatIfState.canResetSandbox)
                    CandySecondaryButton(
                      label: 'Reset preview',
                      icon: Icons.refresh,
                      onPressed: () {
                        StayOnTokens.triggerSelectionHaptic(context);
                        whatIfCtrl.resetSandbox();
                      },
                    ),
                  if (whatIfState.canUndoAdopt)
                    CandySecondaryButton(
                      label: 'Undo plan change',
                      icon: Icons.history,
                      onPressed: () {
                        StayOnTokens.triggerSelectionHaptic(context);
                        whatIfCtrl.undoAdoptAdaptedPlan();
                      },
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CompareOutcomeTile extends StatelessWidget {
  const _CompareOutcomeTile({
    required this.heading,
    required this.rangeText,
    required this.middleText,
    required this.riskBand,
    required this.accented,
  });

  final String heading;
  final String rangeText;
  final String middleText;
  final RiskBand riskBand;
  final bool accented;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(StayOnTokens.space2),
      decoration: BoxDecoration(
        color: accented ? context.palette.violetTint : context.palette.canvasBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: accented
              ? context.palette.violetAccent
              : context.palette.borderMuted,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(heading, style: textTheme.labelMedium),
          const SizedBox(height: 2),
          Text(
            rangeText,
            style: textTheme.titleLarge?.copyWith(
              color: accented
                  ? context.palette.violetAccent
                  : context.palette.inkPrimary,
              fontFeatures: StayOnTokens.tabularFigures,
            ),
          ),
          Text(middleText, style: textTheme.bodySmall),
          const SizedBox(height: 4),
          ProvenanceBadge.risk(riskBand, compact: true),
        ],
      ),
    );
  }
}

class _RankedPolicySection extends StatelessWidget {
  const _RankedPolicySection({
    required this.policy,
    required this.activeConfig,
    required this.dismissedCodes,
    required this.showAllOptions,
    required this.onToggleShowAll,
    required this.onApplyPreview,
    required this.onDismissRecommendation,
    required this.onRestoreDismissed,
  });

  final PolicyEvaluationResult policy;
  final WhatIfScenarioConfig activeConfig;
  final Set<String> dismissedCodes;
  final bool showAllOptions;
  final VoidCallback onToggleShowAll;
  final ValueChanged<PolicyRecommendation> onApplyPreview;
  final ValueChanged<String> onDismissRecommendation;
  final VoidCallback onRestoreDismissed;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final recs = policy.planRecommendations
        .where((r) => !dismissedCodes.contains(r.actionCode))
        .toList();
    final dismissedCount = policy.planRecommendations.length - recs.length;
    final visibleCount = showAllOptions
        ? recs.length
        : math.min(1, recs.length);
    final visibleRecs = recs.take(visibleCount).toList();
    final hiddenCount = recs.length - visibleCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: StayOnTokens.space2,
          runSpacing: StayOnTokens.space1,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Best changes for this plan', style: textTheme.titleLarge),
            ProvenanceBadge.provenance(ProvenanceKind.simulated, compact: true),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Smallest safe adjustments (Critical tasks stay protected).',
          style: textTheme.bodyMedium,
        ),
        const SizedBox(height: StayOnTokens.space3),
        if (policy.emptyGuidanceMessage != null)
          StatusStateCard(
            title: 'No low-impact task cuts improve reserve',
            message: policy.emptyGuidanceMessage!,
            provenance: ProvenanceKind.simulated,
          )
        else if (recs.isEmpty && dismissedCount > 0) ...[
          StatusStateCard(
            title: 'All plan recommendations ignored',
            message:
                'Your original plan is unchanged. Restore recommendations anytime or adjust segments manually on Plan.',
            provenance: ProvenanceKind.simulated,
          ),
          const SizedBox(height: StayOnTokens.space2),
          CandySecondaryButton(
            label: 'Restore ignored options ($dismissedCount)',
            icon: Icons.refresh,
            onPressed: onRestoreDismissed,
          ),
        ] else ...[
          for (final rec in visibleRecs)
            Padding(
              padding: const EdgeInsets.only(bottom: StayOnTokens.space3),
              child: _PolicyRecommendationCard(
                rec: rec,
                isActiveInPreview: _isPatchActive(
                  rec.configPatch,
                  activeConfig,
                ),
                onApplyPreview: () => onApplyPreview(rec),
                onDismiss: () => onDismissRecommendation(rec.actionCode),
              ),
            ),
          if (recs.length > 1)
            CandySecondaryButton(
              label: showAllOptions
                  ? 'Show fewer options'
                  : 'See more options ($hiddenCount)',
              icon: showAllOptions ? Icons.expand_less : Icons.expand_more,
              onPressed: onToggleShowAll,
            ),
          if (dismissedCount > 0) ...[
            const SizedBox(height: StayOnTokens.space2),
            CandySecondaryButton(
              label: 'Restore ignored options ($dismissedCount)',
              icon: Icons.refresh,
              onPressed: onRestoreDismissed,
            ),
          ],
        ],
        if (policy.filteredOutReasons.isNotEmpty) ...[
          const SizedBox(height: StayOnTokens.space3),
          StickerCard(
            isFlat: true,
            backgroundColor: context.palette.surfaceMuted,
            padding: EdgeInsets.zero,
            child: ExpansionTile(
              tilePadding: const EdgeInsets.symmetric(
                horizontal: StayOnTokens.space4,
                vertical: StayOnTokens.space1,
              ),
              childrenPadding: const EdgeInsets.fromLTRB(
                StayOnTokens.space4,
                0,
                StayOnTokens.space4,
                StayOnTokens.space4,
              ),
              title: Text(
                'Why some options were skipped (${policy.filteredOutReasons.length})',
                style: textTheme.titleMedium,
              ),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final reason in policy.filteredOutReasons)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text('• $reason', style: textTheme.bodyMedium),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  bool _isPatchActive(
    WhatIfScenarioConfig? patch,
    WhatIfScenarioConfig active,
  ) {
    if (patch == null) return false;
    if (patch.stepDownVideo4kTo1080p && !active.stepDownVideo4kTo1080p) {
      return false;
    }
    if (patch.capBrightnessToMedium && !active.capBrightnessToMedium) {
      return false;
    }
    if (patch.prepareOfflineContentOnWifi &&
        !active.prepareOfflineContentOnWifi) {
      return false;
    }
    if (patch.deferDeferrableTasks && !active.deferDeferrableTasks) {
      return false;
    }
    return patch.hasAnyChange;
  }
}

class _PolicyRecommendationCard extends StatelessWidget {
  const _PolicyRecommendationCard({
    required this.rec,
    required this.isActiveInPreview,
    required this.onApplyPreview,
    required this.onDismiss,
  });

  final PolicyRecommendation rec;
  final bool isActiveInPreview;
  final VoidCallback onApplyPreview;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final String rangeText =
        rec.simulatedLowEndSoc != null &&
            rec.simulatedBaseEndSoc != null &&
            rec.simulatedHighEndSoc != null
        ? 'Expected end: ${rec.simulatedLowEndSoc!.round()}% – ${rec.simulatedHighEndSoc!.round()}% (mid ${rec.simulatedBaseEndSoc!.round()}%, ${rec.simulatedRiskBand?.label ?? ""})'
        : rec.riskDirectionSummary;

    return Semantics(
      label:
          '${rec.title}. Boundary ${rec.controlType.label}, ${rec.provenance.label}. '
          'What changes: ${rec.changeConsidered}. '
          'Reserve effect: $rangeText. Tradeoff: ${rec.qualityTradeoff}.',
      child: StickerCard(
        isHero: isActiveInPreview,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: StayOnTokens.space2,
              runSpacing: StayOnTokens.space1,
              children: [
                ProvenanceBadge.controlType(rec.controlType, compact: true),
                ProvenanceBadge.provenance(rec.provenance, compact: true),
              ],
            ),
            const SizedBox(height: StayOnTokens.space2),
            Text(rec.title, style: textTheme.titleMedium),
            if (rec.isTiedWithPrevious) ...[
              const SizedBox(height: 2),
              Text(
                'Comparable disruption level to the option above — choose by preference',
                style: textTheme.labelMedium?.copyWith(
                  color: context.palette.violetAccent,
                ),
              ),
            ],
            const SizedBox(height: StayOnTokens.space2),
            _FourFactRow(label: 'What changes', value: rec.changeConsidered),
            _FourFactRow(
              label: 'Reserve effect',
              value: '$rangeText • ${rec.benefitDirection}',
              highlight: true,
            ),
            _FourFactRow(label: 'Cost / tradeoff', value: rec.qualityTradeoff),
            _FourFactRow(
              label: 'Protected',
              value: rec.preservedCriticalSummary,
            ),
            const SizedBox(height: StayOnTokens.space2),
            Wrap(
              spacing: StayOnTokens.space2,
              runSpacing: StayOnTokens.space1,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                CandySecondaryButton(
                  label: isActiveInPreview
                      ? 'Active in preview'
                      : 'Simulate this change',
                  icon: isActiveInPreview
                      ? Icons.check_circle_outline
                      : Icons.visibility_outlined,
                  onPressed: isActiveInPreview ? null : onApplyPreview,
                ),
                TextButton(onPressed: onDismiss, child: const Text('Ignore')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FourFactRow extends StatelessWidget {
  const _FourFactRow({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text.rich(
        TextSpan(
          style: textTheme.bodyMedium?.copyWith(
            color: context.palette.inkPrimary,
          ),
          children: [
            TextSpan(
              text: '$label: ',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            TextSpan(
              text: value,
              style: TextStyle(
                color: highlight
                    ? context.palette.violetAccent
                    : context.palette.inkPrimary,
                fontWeight: highlight ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CustomWhatIfDisclosureCard extends StatelessWidget {
  const _CustomWhatIfDisclosureCard({
    required this.whatIfState,
    required this.whatIfCtrl,
    required this.originalPlan,
  });

  final WhatIfSandboxState whatIfState;
  final WhatIfController whatIfCtrl;
  final MissionPlan originalPlan;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final config = whatIfState.config;

    final bool hasNonCrit4k = originalPlan.segments.any(
      (s) =>
          s.cameraTier == CameraTier.video4k &&
          s.priority != SegmentPriority.critical,
    );
    final bool hasNonCritHighBright = originalPlan.segments.any(
      (s) =>
          s.brightnessTier == BrightnessTier.high &&
          s.taskType != MissionTaskType.standby &&
          s.priority != SegmentPriority.critical,
    );
    final bool hasCellularOfflineable = originalPlan.segments.any(
      (s) =>
          s.taskType != MissionTaskType.standby &&
          s.taskType != MissionTaskType.voiceAudio &&
          (s.networkSignalTier == NetworkSignalTier.fourGGood ||
              s.networkSignalTier == NetworkSignalTier.fiveGGood ||
              s.networkSignalTier == NetworkSignalTier.cellularWeak) &&
          (s.taskType == MissionTaskType.navigation ||
              s.priority != SegmentPriority.critical),
    );
    final bool hasDeferrable = originalPlan.segments.any(
      (s) =>
          s.priority == SegmentPriority.deferrable &&
          s.taskType != MissionTaskType.standby,
    );

    return StickerCard(
      padding: EdgeInsets.zero,
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(
          horizontal: StayOnTokens.space4,
          vertical: StayOnTokens.space1,
        ),
        childrenPadding: const EdgeInsets.fromLTRB(
          StayOnTokens.space4,
          0,
          StayOnTokens.space4,
          StayOnTokens.space4,
        ),
        title: Text(
          'More What-If toggles & signal test',
          style: textTheme.titleMedium,
        ),
        subtitle: Text(
          'Combine custom changes or stress-test poor signal (Simulated only)',
          style: textTheme.bodySmall,
        ),
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Lower 4K video to 1080p (Simulated)',
                  style: textTheme.titleMedium,
                ),
                subtitle: Text(
                  hasNonCrit4k
                      ? 'Lowers video sharpness on non-critical camera blocks.'
                      : 'Unavailable: no non-critical 4K camera block in this plan.',
                  style: textTheme.bodySmall,
                ),
                value: config.stepDownVideo4kTo1080p,
                onChanged: hasNonCrit4k ? whatIfCtrl.toggleVideoStepDown : null,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Lower brightness to Medium (Simulated)',
                  style: textTheme.titleMedium,
                ),
                subtitle: Text(
                  hasNonCritHighBright
                      ? 'Dimmer outdoors on non-critical tasks; Critical tasks stay bright.'
                      : 'Unavailable: no non-critical High brightness block in this plan.',
                  style: textTheme.bodySmall,
                ),
                value: config.capBrightnessToMedium,
                onChanged: hasNonCritHighBright
                    ? whatIfCtrl.toggleBrightnessCap
                    : null,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Pre-download maps & media on Wi-Fi (Simulated)',
                  style: textTheme.titleMedium,
                ),
                subtitle: Text(
                  hasCellularOfflineable
                      ? 'Needs Wi-Fi prep; keeps GPS active without live cellular rerouting.'
                      : 'Already offline or no cellular block in this plan.',
                  style: textTheme.bodySmall,
                ),
                value: config.prepareOfflineContentOnWifi,
                onChanged: hasCellularOfflineable
                    ? whatIfCtrl.toggleOfflinePrep
                    : null,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Defer optional tasks (Simulated)',
                  style: textTheme.titleMedium,
                ),
                subtitle: Text(
                  hasDeferrable
                      ? 'Moves Deferrable blocks to Standby until next charge.'
                      : 'No Deferrable activity block in this plan.',
                  style: textTheme.bodySmall,
                ),
                value: config.deferDeferrableTasks,
                onChanged: hasDeferrable
                    ? whatIfCtrl.toggleDeferDeferrable
                    : null,
              ),
              const Divider(height: StayOnTokens.space4),
              Wrap(
                spacing: StayOnTokens.space2,
                runSpacing: StayOnTokens.space1,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Signal Stress Test', style: textTheme.titleMedium),
                  ProvenanceBadge.controlType(
                    ControlType.simulated,
                    compact: true,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Model how stronger or weaker signal shifts drain — Stay On never controls your cellular radio.',
                style: textTheme.bodySmall,
              ),
              const SizedBox(height: StayOnTokens.space2),
              Wrap(
                spacing: StayOnTokens.space2,
                runSpacing: StayOnTokens.space2,
                children: [
                  for (final opt in WhatIfSignalAssumption.values)
                    ChoiceChip(
                      showCheckmark: false,
                      label: Text(opt.label),
                      selected: config.signalAssumption == opt,
                      onSelected: (_) => whatIfCtrl.setSignalAssumption(opt),
                    ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AndroidSettingsHandoffCard extends StatelessWidget {
  const _AndroidSettingsHandoffCard({
    required this.batteryState,
    required this.missionPlan,
    required this.onOpenSettings,
  });

  final BatteryCenterUiState batteryState;
  final MissionPlan missionPlan;
  final ValueChanged<SettingsTarget> onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final bool? osSaver =
        batteryState.liveOsPowerSaveObserved ??
        batteryState.snapshot?.isOsPowerSaveMode.value;
    final String saverStatusText = switch (osSaver) {
      true => 'System Battery Saver: ON (Measured OS API)',
      false => 'System Battery Saver: OFF (Measured OS API)',
      null => 'System Battery Saver: Unavailable on this host',
    };
    final bool hasNavigation = missionPlan.segments.any(
      (s) => s.taskType == MissionTaskType.navigation,
    );

    return Semantics(
      label:
          'Android Settings handoff. Boundary: Open Android Settings. '
          '$saverStatusText. Stay On cannot turn OS settings on or off directly.',
      child: StickerCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: StayOnTokens.space2,
              runSpacing: StayOnTokens.space1,
              children: [
                ProvenanceBadge.controlType(
                  ControlType.settingsHandoff,
                  compact: true,
                ),
                ProvenanceBadge.provenance(
                  osSaver == null
                      ? ProvenanceKind.unavailable
                      : ProvenanceKind.measuredOsApi,
                  compact: true,
                ),
              ],
            ),
            const SizedBox(height: StayOnTokens.space2),
            Text('Android Settings (you decide)', style: textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              '$saverStatusText · Stay On re-checks after you return.',
              style: textTheme.bodyMedium?.copyWith(
                color: osSaver == true
                    ? context.palette.emeraldInk
                    : context.palette.inkPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: StayOnTokens.space3),
            Wrap(
              spacing: StayOnTokens.space2,
              runSpacing: StayOnTokens.space2,
              children: [
                CandySecondaryButton(
                  label: 'Open OS Battery Saver',
                  icon: Icons.open_in_new,
                  onPressed: () => onOpenSettings(SettingsTarget.batterySaver),
                ),
                CandySecondaryButton(
                  label: 'Open Display Settings',
                  icon: Icons.open_in_new,
                  onPressed: () => onOpenSettings(SettingsTarget.display),
                ),
                if (hasNavigation)
                  CandySecondaryButton(
                    label: 'Open Location Settings',
                    icon: Icons.open_in_new,
                    onPressed: () => onOpenSettings(SettingsTarget.location),
                  ),
              ],
            ),
            if (batteryState.settingsFeedbackMessage != null) ...[
              const SizedBox(height: StayOnTokens.space3),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(StayOnTokens.space3),
                decoration: BoxDecoration(
                  color: batteryState.settingsIntentUnavailable
                      ? context.palette.amberTint
                      : context.palette.emeraldTint,
                  borderRadius: BorderRadius.circular(StayOnTokens.radiusChip),
                  border: Border.all(
                    color: context.palette.borderStrong,
                    width: 1.5,
                  ),
                ),
                child: Text(
                  batteryState.settingsFeedbackMessage!,
                  style: textTheme.bodyMedium?.copyWith(
                    color: context.palette.inkPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
