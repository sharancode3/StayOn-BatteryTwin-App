import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/stay_on_tokens.dart';
import '../../../core/widgets/candy_button.dart';
import '../../../core/widgets/provenance_badge.dart';
import '../../../core/widgets/section_header.dart';
import '../../../core/widgets/settings_gear_button.dart';
import '../../../core/widgets/status_state_views.dart';
import '../../../core/widgets/sticker_card.dart';
import '../../../domain/evidence/diagnostic_ring_buffer.dart';
import '../../../domain/evidence/evidence_evaluator.dart';
import '../../../domain/evidence/routine_pattern_learner.dart';
import '../../../domain/models/calibration_profile.dart';
import '../../../domain/models/device_capability_profile.dart';
import '../../../domain/models/forecast_run.dart';
import '../../../domain/models/mission_plan.dart';
import '../../../domain/models/provenance.dart';
import '../../../domain/ports/evidence_export_port.dart';
import '../../assistant/presentation/ask_stay_on_button.dart';
import '../../mission/presentation/mission_twin_controller.dart';
import '../../shell/presentation/shell_state_providers.dart';
import 'evidence_summary_provider.dart';
import 'history_run_detail_sheet.dart';

enum _HistoryPartition { plans, simulated }

/// Stage 06 History, Evidence & Privacy screen (`WF-11`, `WF-12`):
/// puts human-scale plans, predicted vs observed clarity, and plain-language
/// phone learning status first, while housing technical metrics, exclusions,
/// audit tables, and privacy/export controls cleanly below.
class EvidencePrivacyScreen extends ConsumerStatefulWidget {
  const EvidencePrivacyScreen({super.key});

  @override
  ConsumerState<EvidencePrivacyScreen> createState() =>
      _EvidencePrivacyScreenState();
}

class _EvidencePrivacyScreenState extends ConsumerState<EvidencePrivacyScreen> {
  _HistoryPartition _selectedPartition = _HistoryPartition.plans;
  bool _showHistoryAsTable = false;

  @override
  Widget build(BuildContext context) {
    final summaryAsync = ref.watch(evidenceSummaryProvider);
    final summary = summaryAsync.valueOrNull;
    final actionState = ref.watch(evidenceActionControllerProvider);
    final actionCtrl = ref.read(evidenceActionControllerProvider.notifier);

    final cal = summary?.calibration;
    final caps = summary?.capabilities;
    final metrics = summary?.metrics;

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
              title: 'History',
              subtitle:
                  'Past plans, real phone results, and phone learning status.',
              trailing: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                runSpacing: 4,
                children: const [
                  AskStayOnButton(
                    sourceRoute: '/history',
                    screenContextLabel: 'History',
                  ),
                  SettingsGearButton(),
                ],
              ),
            ),
            const SizedBox(height: StayOnTokens.space4),
            _PersonalizationStatusCard(metrics: metrics),
            if (metrics != null) ...[
              const SizedBox(height: StayOnTokens.space3),
              _UserAccuracySummaryCard(metrics: metrics),
            ],
            const SizedBox(height: StayOnTokens.space4),
            if (summary != null)
              _RecentPlansSection(
                summary: summary,
                selectedPartition: _selectedPartition,
                onSelectPartition: (next) {
                  setState(() => _selectedPartition = next);
                },
                onOpenDetail: (run) {
                  final ExcludedRunRecord? excluded = metrics?.excludedRuns
                      .where((e) => e.runId == run.runId)
                      .firstOrNull;
                  HistoryRunDetailSheet.show(
                    context,
                    run: run,
                    mission: summary.missionsById[run.missionId],
                    excludedReason: excluded,
                    onConfirmAdherence: (adherence) =>
                        actionCtrl.confirmRunActivityAdherence(
                          runId: run.runId,
                          adherence: adherence,
                        ),
                  );
                },
                onConfirmAdherence: (run, adherence) =>
                    actionCtrl.confirmRunActivityAdherence(
                      runId: run.runId,
                      adherence: adherence,
                    ),
              )
            else
              const StatusStateCard(
                title: 'Loading history',
                message: 'Reading your saved plans from this phone...',
                provenance: ProvenanceKind.unavailable,
              ),
            if (summary != null && summary.learnedRoutines.isNotEmpty) ...[
              const SizedBox(height: StayOnTokens.space4),
              _LearnedRoutinesCard(
                routines: summary.learnedRoutines,
                onApplyRoutine: (routine) {
                  ref
                      .read(missionTwinControllerProvider.notifier)
                      .applyLearnedRoutine(routine);
                  ref.read(missionWorkspaceStepProvider.notifier).state =
                      MissionWorkspaceStep.planner;
                  context.go('/plan');
                },
                onEditRoutine: (routine) =>
                    _editRoutineDialog(context, actionCtrl, routine),
                onDeleteRoutine: (patternId) =>
                    actionCtrl.deleteLearnedRoutine(patternId),
              ),
            ],
            const SizedBox(height: StayOnTokens.space4),
            if (summary != null)
              _TechnicalAuditDisclosureCard(
                summary: summary,
                cal: cal,
                caps: caps,
                metrics: metrics!,
                actionState: actionState,
                showAsTable: _showHistoryAsTable,
                onToggleTable: (next) {
                  setState(() => _showHistoryAsTable = next);
                },
                onOpenSettings: () => context.push('/settings'),
                onPruneNow: actionCtrl.runRetentionPrune,
                onExportJsonSaf: () => actionCtrl.exportSanitizedEvidence(
                  asCsv: false,
                  mode: ExportMode.saveSaf,
                ),
                onExportCsvSaf: () => actionCtrl.exportSanitizedEvidence(
                  asCsv: true,
                  mode: ExportMode.saveSaf,
                ),
                onShareJson: () => actionCtrl.exportSanitizedEvidence(
                  asCsv: false,
                  mode: ExportMode.share,
                ),
                onClearAll: () => _confirmClearAll(context, ref),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmClearAll(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear All Local Data?'),
        content: const Text(
          'This permanently deletes all saved battery readings, your planned and simulated runs, recommendation history, diagnostic logs, and preferences from this phone, and resets phone learning back to defaults. Exported files already saved outside Stay On are unaffected. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Erase All Data'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    await ref
        .read(evidenceActionControllerProvider.notifier)
        .clearAllLocalData();

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'All local history cleared • Phone learning reset to defaults.',
          ),
        ),
      );
    }
  }

  Future<void> _editRoutineDialog(
    BuildContext context,
    EvidenceActionController actionCtrl,
    LearnedRoutinePattern routine,
  ) async {
    int nextHorizon = routine.typicalHorizonMin;
    int nextReserve = routine.typicalReservePct;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Edit "${routine.label}"'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Typical window before charge: $nextHorizon min'),
              Slider(
                value: nextHorizon.toDouble().clamp(15, 360),
                min: 15,
                max: 360,
                divisions: 23,
                label: '${nextHorizon}m',
                onChanged: (v) => setDialogState(
                  () => nextHorizon = ((v / 15).round() * 15).clamp(15, 1440),
                ),
              ),
              Text('Safety reserve: $nextReserve%'),
              Slider(
                value: nextReserve.toDouble().clamp(5, 50),
                min: 5,
                max: 50,
                divisions: 9,
                label: '$nextReserve%',
                onChanged: (v) => setDialogState(
                  () => nextReserve = ((v / 5).round() * 5).clamp(5, 50),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Save changes'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) {
      await actionCtrl.updateLearnedRoutine(
        routine.copyWith(
          typicalHorizonMin: nextHorizon,
          typicalReservePct: nextReserve,
        ),
      );
    }
  }
}

class _PersonalizationStatusCard extends StatelessWidget {
  const _PersonalizationStatusCard({required this.metrics});

  final MeasuredEvidenceMetrics? metrics;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final String headline =
        metrics?.personalizationLabel ?? 'Not enough reliable history yet';
    final String explanation =
        metrics?.personalizationSummary ??
        'Using standard battery assumptions until you complete unplugged plans on this phone.';
    final int completed = metrics?.completedMeasuredCount ?? 0;

    return Semantics(
      label: '$headline. $explanation',
      child: StickerCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: StayOnTokens.space2,
              runSpacing: StayOnTokens.space1,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Phone Learning', style: textTheme.titleMedium),
                _InlineChip(
                  label: completed == 0
                      ? 'Default assumptions'
                      : '$completed verified ${completed == 1 ? "plan" : "plans"}',
                  background: completed > 0
                      ? context.palette.emeraldTint
                      : context.palette.surfaceMuted,
                  borderColor: completed > 0
                      ? context.palette.emeraldInk
                      : context.palette.borderMuted,
                ),
              ],
            ),
            const SizedBox(height: StayOnTokens.space2),
            Text(
              headline,
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: context.palette.inkPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(explanation, style: textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}

class _LearnedRoutinesCard extends StatelessWidget {
  const _LearnedRoutinesCard({
    required this.routines,
    required this.onApplyRoutine,
    required this.onEditRoutine,
    required this.onDeleteRoutine,
  });

  final List<LearnedRoutinePattern> routines;
  final ValueChanged<LearnedRoutinePattern> onApplyRoutine;
  final ValueChanged<LearnedRoutinePattern> onEditRoutine;
  final ValueChanged<String> onDeleteRoutine;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return StickerCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Learned Routines', style: textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Derived only from confirmed repeated plans saved on this phone. Location, Calendar, and UsageStats stay off by default and are never collected silently.',
            style: textTheme.bodySmall?.copyWith(
              color: context.palette.inkSecondary,
            ),
          ),
          const SizedBox(height: StayOnTokens.space2),
          if (routines.isEmpty)
            Text(
              'Not enough repeated confirmed plans yet to suggest a routine.',
              style: textTheme.bodyMedium,
            )
          else
            for (final routine in routines)
              Padding(
                padding: const EdgeInsets.only(bottom: StayOnTokens.space2),
                child: Container(
                  padding: const EdgeInsets.all(StayOnTokens.space2),
                  decoration: BoxDecoration(
                    color: context.palette.canvasBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: context.palette.borderMuted),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${routine.label} · ~${routine.typicalHorizonMin}m · Keep ${routine.typicalReservePct}%',
                        style: textTheme.titleSmall,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Confidence: ${routine.confidenceLabel}${routine.isUserEdited ? " · Edited by you" : ""}',
                        style: textTheme.bodySmall,
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: StayOnTokens.space2,
                        runSpacing: StayOnTokens.space1,
                        children: [
                          ActionChip(
                            label: const Text('Use in Plan'),
                            onPressed: () => onApplyRoutine(routine),
                          ),
                          ActionChip(
                            label: const Text('Edit'),
                            onPressed: () => onEditRoutine(routine),
                          ),
                          ActionChip(
                            label: const Text('Delete'),
                            onPressed: () => onDeleteRoutine(routine.patternId),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _RecentPlansSection extends StatelessWidget {
  const _RecentPlansSection({
    required this.summary,
    required this.selectedPartition,
    required this.onSelectPartition,
    required this.onOpenDetail,
    required this.onConfirmAdherence,
  });

  final EvidenceSummaryData summary;
  final _HistoryPartition selectedPartition;
  final ValueChanged<_HistoryPartition> onSelectPartition;
  final ValueChanged<ForecastRun> onOpenDetail;
  final Future<bool> Function(ForecastRun run, ActivityAdherence adherence)
  onConfirmAdherence;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final bool isPlansTab = selectedPartition == _HistoryPartition.plans;
    final List<ForecastRun> runs = isPlansTab
        ? summary.measuredRuns
        : summary.simulatedRuns;

    return StickerCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Recent Plans', style: textTheme.titleMedium),
          const SizedBox(height: StayOnTokens.space2),
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space2,
            children: [
              ChoiceChip(
                label: Text('Your Plans (${summary.measuredRuns.length})'),
                selected: isPlansTab,
                onSelected: (_) => onSelectPartition(_HistoryPartition.plans),
              ),
              ChoiceChip(
                label: Text('Simulated (${summary.simulatedRuns.length})'),
                selected: !isPlansTab,
                onSelected: (_) =>
                    onSelectPartition(_HistoryPartition.simulated),
              ),
            ],
          ),
          const SizedBox(height: StayOnTokens.space3),
          if (runs.isEmpty)
            Text(
              isPlansTab
                  ? 'No saved phone plans yet. Run a live forecast on Plan to record a prediction and compare what actually happens.'
                  : 'No simulated examples saved yet. Try Sample scenario (Demo) on Today or What-If improvements on Improve.',
              style: textTheme.bodyMedium,
            )
          else
            Column(
              children: [
                for (final run in runs) ...[
                  _CompactPlanRunCard(
                    key: ValueKey<String>(run.runId),
                    run: run,
                    mission: summary.missionsById[run.missionId],
                    onTap: () => onOpenDetail(run),
                    onConfirmAdherence: (adherence) =>
                        onConfirmAdherence(run, adherence),
                  ),
                  const SizedBox(height: StayOnTokens.space2),
                ],
              ],
            ),
          if (isPlansTab && summary.legacyPassiveRuns.isNotEmpty) ...[
            const SizedBox(height: StayOnTokens.space2),
            Material(
              color: context.palette.amberTint,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(StayOnTokens.radiusChip),
                side: BorderSide(
                  color: context.palette.amberCaution,
                  width: 1.5,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: ExpansionTile(
                tilePadding: const EdgeInsets.symmetric(
                  horizontal: StayOnTokens.space3,
                  vertical: 2,
                ),
                childrenPadding: const EdgeInsets.fromLTRB(
                  StayOnTokens.space3,
                  0,
                  StayOnTokens.space3,
                  StayOnTokens.space3,
                ),
                title: Text(
                  'Legacy Passive Records (${summary.legacyPassiveRuns.length})',
                  style: textTheme.titleMedium,
                ),
                subtitle: Text(
                  'Unverified older passive windows — excluded from plans and accuracy.',
                  style: textTheme.bodyMedium,
                ),
                children: [
                  for (final run in summary.legacyPassiveRuns) ...[
                    const SizedBox(height: StayOnTokens.space2),
                    _CompactPlanRunCard(
                      run: run,
                      mission: summary.missionsById[run.missionId],
                      isLegacyOverride: true,
                      onTap: () => onOpenDetail(run),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CompactPlanRunCard extends StatelessWidget {
  const _CompactPlanRunCard({
    super.key,
    required this.run,
    this.mission,
    this.isLegacyOverride = false,
    required this.onTap,
    this.onConfirmAdherence,
  });

  final ForecastRun run;
  final MissionPlan? mission;
  final bool isLegacyOverride;
  final VoidCallback onTap;
  final Future<bool> Function(ActivityAdherence adherence)? onConfirmAdherence;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final int reservePct =
        mission?.reserveSocPct ?? EvidenceEvaluator.standardReservePct;
    final bool isLegacy =
        isLegacyOverride ||
        EvidenceEvaluator.isLegacySyntheticPassiveRun(
          run: run,
          mission: mission,
        );
    final String title = isLegacy
        ? 'Legacy automatic passive window'
        : (mission?.title ?? 'Saved battery plan');
    final String dateText = formatHistoryTimestamp(run.createdAtEpochMs);

    final String forecastLine = run.isSimulated
        ? 'Simulated forecast: ${run.startSocPct}% -> ${run.twinLowEndSoc.round()}–${run.twinHighEndSoc.round()}% (Reserve $reservePct%)'
        : 'Forecast: ${run.startSocPct}% -> ${run.twinLowEndSoc.round()}–${run.twinHighEndSoc.round()}% (Reserve $reservePct%)';

    final String outcomeLine;
    final bool hasObserved =
        !run.isSimulated &&
        run.validationStatus == ValidationStatus.completedClean &&
        run.observedEndSocPct != null;
    if (hasObserved) {
      outcomeLine =
          'Observed on phone: ${run.observedEndSocPct}% (${run.observedDeltaSocPct?.toStringAsFixed(1) ?? "--"}% used)';
    } else if (run.isSimulated) {
      outcomeLine = 'Simulated example — no real phone reading';
    } else {
      outcomeLine = switch (run.validationStatus) {
        ValidationStatus.pending => 'Observed outcome: Not collected yet',
        ValidationStatus.skippedCharged =>
          'Skipped: Plugged into charger during plan',
        ValidationStatus.skippedStale =>
          'Skipped: Gap or phone restart during plan',
        ValidationStatus.completedClean => 'Observed outcome: Incomplete',
        ValidationStatus.simulatedOnly => 'Simulated example',
      };
    }

    return Semantics(
      button: true,
      label: '$title, $dateText. $forecastLine. $outcomeLine. Tap for details.',
      child: Material(
        color: run.isSimulated
            ? context.palette.berryTint
            : (isLegacy
                  ? context.palette.surfaceMuted
                  : context.palette.canvasBg),
        borderRadius: BorderRadius.circular(StayOnTokens.radiusChip),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(StayOnTokens.radiusChip),
          child: Container(
            width: double.infinity,
            constraints: const BoxConstraints(
              minHeight: StayOnTokens.minTouchTarget,
            ),
            padding: const EdgeInsets.all(StayOnTokens.space3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(StayOnTokens.radiusChip),
              border: Border.all(
                color: run.isSimulated
                    ? context.palette.berryInk
                    : (isLegacy
                          ? context.palette.amberCaution
                          : context.palette.borderMuted),
                width: 1.5,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: textTheme.titleMedium),
                          const SizedBox(height: 2),
                          Text(
                            '$dateText · ${run.riskBand.label}',
                            style: textTheme.labelMedium,
                          ),
                        ],
                      ),
                    ),
                    if (run.isSimulated) ...[
                      const SizedBox(width: StayOnTokens.space2),
                      ProvenanceBadge.provenance(
                        ProvenanceKind.simulated,
                        compact: true,
                      ),
                    ] else if (isLegacy) ...[
                      const SizedBox(width: StayOnTokens.space2),
                      _InlineChip(
                        label: 'Legacy',
                        background: context.palette.amberTint,
                        borderColor: context.palette.amberCaution,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: StayOnTokens.space1),
                Text(forecastLine, style: textTheme.bodyMedium),
                const SizedBox(height: 2),
                Text(
                  outcomeLine,
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: hasObserved
                        ? context.palette.emeraldInk
                        : context.palette.inkPrimary,
                  ),
                ),
                if (hasObserved && !isLegacy) ...[
                  const SizedBox(height: StayOnTokens.space2),
                  if (run.activityAdherence ==
                      ActivityAdherence.unconfirmed) ...[
                    Text(
                      'Did your real phone usage match this plan? Confirm before tuning your model:',
                      style: textTheme.labelMedium?.copyWith(
                        color: context.palette.inkPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: StayOnTokens.space1,
                      runSpacing: StayOnTokens.space1,
                      children: [
                        for (final opt in const [
                          ActivityAdherence.matchedPlan,
                          ActivityAdherence.partlyMatched,
                          ActivityAdherence.differentActivity,
                          ActivityAdherence.unknown,
                        ])
                          ActionChip(
                            label: Text(opt.label),
                            onPressed: onConfirmAdherence == null
                                ? null
                                : () => onConfirmAdherence!(opt),
                          ),
                      ],
                    ),
                  ] else
                    Text(
                      run.activityAdherence.entersCalibration
                          ? 'Activity confirmed: ${run.activityAdherence.label} · Eligible for phone tuning'
                          : 'Activity confirmed: ${run.activityAdherence.label} · Observed outcome kept; excluded from model tuning',
                      style: textTheme.labelMedium?.copyWith(
                        color: run.activityAdherence.entersCalibration
                            ? context.palette.emeraldInk
                            : context.palette.inkSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _UserAccuracySummaryCard extends StatelessWidget {
  const _UserAccuracySummaryCard({required this.metrics});

  final MeasuredEvidenceMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    if (!metrics.hasMeasuredEvidence) {
      final bool hasSingleRun = metrics.completedMeasuredCount == 1;
      return StatusStateCard(
        title: hasSingleRun
            ? 'No aggregate accuracy scores yet'
            : 'No measured accuracy results yet',
        message:
            metrics.insufficientReason ??
            'No measured accuracy results yet. Complete at least ${EvidenceEvaluator.minAccuracyRunCount} non-overlapping unplugged plans on this phone.',
        provenance: ProvenanceKind.unavailable,
      );
    }

    final int n = metrics.completedMeasuredCount;
    return Semantics(
      label:
          'Measured forecast accuracy over $n real plans: '
          'average error ${metrics.windowedDeltaSocMaePct!.toStringAsFixed(1)} percentage points. '
          '${metrics.intervalHitCount} of $n actual results landed inside the predicted range.',
      child: StickerCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'How accurate past plans were ($n real plans)',
              style: textTheme.titleMedium,
            ),
            const SizedBox(height: StayOnTokens.space1),
            Text(
              'Average error: ±${metrics.windowedDeltaSocMaePct!.toStringAsFixed(1)} percentage points · '
              '${metrics.intervalHitCount} of $n stayed inside the predicted range.',
              style: textTheme.bodyMedium,
            ),
            if (n < 15) ...[
              const SizedBox(height: 4),
              Text(
                'Early sample ($n runs): treat this as an estimate for this phone only.',
                style: textTheme.labelMedium,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TechnicalAuditDisclosureCard extends StatelessWidget {
  const _TechnicalAuditDisclosureCard({
    required this.summary,
    required this.cal,
    required this.caps,
    required this.metrics,
    required this.actionState,
    required this.showAsTable,
    required this.onToggleTable,
    required this.onOpenSettings,
    required this.onPruneNow,
    required this.onExportJsonSaf,
    required this.onExportCsvSaf,
    required this.onShareJson,
    required this.onClearAll,
  });

  final EvidenceSummaryData summary;
  final CalibrationProfile? cal;
  final DeviceCapabilityProfile? caps;
  final MeasuredEvidenceMetrics metrics;
  final EvidenceActionState actionState;
  final bool showAsTable;
  final ValueChanged<bool> onToggleTable;
  final VoidCallback onOpenSettings;
  final VoidCallback onPruneNow;
  final VoidCallback onExportJsonSaf;
  final VoidCallback onExportCsvSaf;
  final VoidCallback onShareJson;
  final VoidCallback onClearAll;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final int nCal = cal?.sampleCountN ?? 0;

    return StickerCard(
      isFlat: true,
      backgroundColor: context.palette.surfaceMuted,
      padding: EdgeInsets.zero,
      child: Material(
        type: MaterialType.transparency,
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(
            horizontal: StayOnTokens.space3,
            vertical: StayOnTokens.space1,
          ),
          childrenPadding: const EdgeInsets.fromLTRB(
            StayOnTokens.space3,
            0,
            StayOnTokens.space3,
            StayOnTokens.space3,
          ),
          title: Text('Technical details & data', style: textTheme.titleMedium),
          subtitle: Text(
            'Calibration scalars, LORO validation, audit log, table, export & delete.',
            style: textTheme.bodySmall,
          ),
          children: [
            if (metrics.personalizationAudit != null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(StayOnTokens.space3),
                decoration: BoxDecoration(
                  color: context.palette.cardSurface,
                  borderRadius: BorderRadius.circular(StayOnTokens.radiusChip),
                  border: Border.all(
                    color: context.palette.borderMuted,
                    width: 1.5,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Personalization Validation (LORO)',
                      style: textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      metrics.personalizationAudit!.statusMessage,
                      style: textTheme.bodyMedium,
                    ),
                    if (metrics
                            .personalizationAudit!
                            .hasEnoughRunsForComparison &&
                        metrics.personalizationAudit!.scalarStats != null &&
                        metrics.personalizationAudit!.candidateStats !=
                            null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Prior MAE ${metrics.personalizationAudit!.priorStats!.maePct.toStringAsFixed(1)}% · '
                        'Scalar MAE ${metrics.personalizationAudit!.scalarStats!.maePct.toStringAsFixed(1)}% · '
                        'Context MAE ${metrics.personalizationAudit!.candidateStats!.maePct.toStringAsFixed(1)}%',
                        style: textTheme.bodySmall?.copyWith(
                          fontFeatures: StayOnTokens.tabularFigures,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: StayOnTokens.space3),
            ],
            _TechnicalCalibrationBlock(
              cal: cal,
              caps: caps,
              statusLabel: metrics.calibrationStatusLabel,
              nCal: nCal,
            ),
            const SizedBox(height: StayOnTokens.space3),
            _TechnicalMetricsBlock(metrics: metrics),
            const SizedBox(height: StayOnTokens.space3),
            _ExcludedRunsBlock(metrics: metrics),
            const SizedBox(height: StayOnTokens.space3),
            _TechnicalTableBlock(
              summary: summary,
              showAsTable: showAsTable,
              onToggleTable: onToggleTable,
            ),
            const SizedBox(height: StayOnTokens.space3),
            _DiagnosticAuditBlock(entries: summary.diagnostics),
            const SizedBox(height: StayOnTokens.space3),
            _PrivacyAndControlsSection(
              summary: summary,
              actionState: actionState,
              onOpenSettings: onOpenSettings,
              onPruneNow: onPruneNow,
              onExportJsonSaf: onExportJsonSaf,
              onExportCsvSaf: onExportCsvSaf,
              onShareJson: onShareJson,
              onClearAll: onClearAll,
            ),
          ],
        ),
      ),
    );
  }
}

class _TechnicalCalibrationBlock extends StatelessWidget {
  const _TechnicalCalibrationBlock({
    required this.cal,
    required this.caps,
    required this.statusLabel,
    required this.nCal,
  });

  final CalibrationProfile? cal;
  final DeviceCapabilityProfile? caps;
  final String statusLabel;
  final int nCal;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(StayOnTokens.space3),
      decoration: BoxDecoration(
        color: context.palette.cardSurface,
        borderRadius: BorderRadius.circular(StayOnTokens.radiusChip),
        border: Border.all(color: context.palette.borderMuted, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Device Calibration Status', style: textTheme.titleMedium),
              ProvenanceBadge.provenance(
                nCal > 0
                    ? ProvenanceKind.modelEstimate
                    : ProvenanceKind.unavailable,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: StayOnTokens.space1),
          Text(
            '$statusLabel — updates only on confirmed unplugged user plans (5–120m with ChargeCounter >= 50 mAh, or 15–120m with >= 2% drop).',
            style: textTheme.bodyMedium,
          ),
          const SizedBox(height: StayOnTokens.space2),
          _KeyValueRow(
            label: 'Model version',
            value: cal?.modelVersion ?? 'bt-hybrid-v1.0',
          ),
          const Divider(),
          _KeyValueRow(
            label: 'Clean discharge windows (N_cal)',
            value: '$nCal window(s)',
          ),
          const Divider(),
          _KeyValueRow(
            label: 'Residual scalar (alpha_dev [0.50–2.00])',
            value: cal == null
                ? '1.00 (Default prior)'
                : cal!.alphaDev.toStringAsFixed(2),
          ),
          const Divider(),
          _KeyValueRow(
            label: 'Effective pack energy prior',
            value: cal == null
                ? '18,000 mWh (nominal)'
                : '${cal!.effectiveEnergyMwh.round()} mWh',
          ),
          const Divider(),
          _KeyValueRow(
            label: 'Coarse device scope',
            value: caps?.coarseDeviceKey ?? cal?.coarseDeviceKey ?? 'Unprobed',
          ),
          const Divider(),
          _KeyValueRow(
            label: 'Hardware gauge',
            value: caps == null
                ? 'Unavailable'
                : (caps!.supportsChargeCounter
                      ? 'CHARGE_COUNTER Active'
                      : 'CAPACITY %-only mode'),
          ),
          if (cal?.lastSkipReason != null) ...[
            const Divider(),
            _KeyValueRow(
              label: 'Latest rejected calibration interval',
              value: cal!.lastSkipReason!,
            ),
          ],
        ],
      ),
    );
  }
}

class _TechnicalMetricsBlock extends StatelessWidget {
  const _TechnicalMetricsBlock({required this.metrics});

  final MeasuredEvidenceMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    if (!metrics.hasMeasuredEvidence) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(StayOnTokens.space3),
        decoration: BoxDecoration(
          color: context.palette.cardSurface,
          borderRadius: BorderRadius.circular(StayOnTokens.radiusChip),
          border: Border.all(color: context.palette.borderMuted, width: 1.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Measured Evaluation (Gated — ${metrics.completedMeasuredCount} / ${EvidenceEvaluator.minAccuracyRunCount} required)',
              style: textTheme.titleMedium,
            ),
            const SizedBox(height: StayOnTokens.space1),
            Text(
              '${metrics.insufficientReason ?? "No measured accuracy results yet."} '
              'Simulated runs (${metrics.simulatedRunCount}) and legacy passive runs (${metrics.legacyExcludedCount}) are excluded.',
              style: textTheme.bodyMedium,
            ),
          ],
        ),
      );
    }

    final int n = metrics.completedMeasuredCount;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(StayOnTokens.space3),
      decoration: BoxDecoration(
        color: context.palette.cardSurface,
        borderRadius: BorderRadius.circular(StayOnTokens.radiusChip),
        border: Border.all(color: context.palette.borderMuted, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space1,
            children: [
              Text(
                'Measured Evaluation (N = $n runs)',
                style: textTheme.titleMedium,
              ),
              ProvenanceBadge.provenance(
                ProvenanceKind.measuredOsApi,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: StayOnTokens.space1),
          Text(
            'Non-overlapping, non-legacy COMPLETED_CLEAN runs on ${metrics.coarseDeviceScope} '
            '(${metrics.minWindowMinutes ?? 0}–${metrics.maxWindowMinutes ?? 0}m).',
            style: textTheme.bodyMedium,
          ),
          const SizedBox(height: StayOnTokens.space2),
          _KeyValueRow(
            label: 'Windowed ΔSOC MAE (N = $n)',
            value:
                '${metrics.windowedDeltaSocMaePct!.toStringAsFixed(1)} %-pts',
          ),
          const Divider(),
          _KeyValueRow(
            label: 'Windowed ΔSOC RMSE (N = $n)',
            value:
                '${metrics.windowedDeltaSocRmsePct!.toStringAsFixed(1)} %-pts',
          ),
          if (metrics.matchedBaselineMaePct != null) ...[
            const Divider(),
            _KeyValueRow(
              label:
                  'Stage-0 Baseline MAE (N = ${metrics.matchedBaselineCount})',
              value:
                  '${metrics.matchedBaselineMaePct!.toStringAsFixed(1)} %-pts',
            ),
          ],
          const Divider(),
          _KeyValueRow(
            label: '[Low, High] interval hit count',
            value: '${metrics.intervalHitCount} / $n runs',
          ),
          const Divider(),
          _KeyValueRow(
            label: 'Reserve feasibility agreement',
            value: '${metrics.feasibilityAgreedCount} / $n runs',
          ),
          const Divider(),
          _KeyValueRow(
            label: 'Reserve cutoff observation',
            value: metrics.reserveCutoffNote,
          ),
        ],
      ),
    );
  }
}

class _ExcludedRunsBlock extends StatelessWidget {
  const _ExcludedRunsBlock({required this.metrics});

  final MeasuredEvidenceMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(StayOnTokens.space3),
      decoration: BoxDecoration(
        color: context.palette.cardSurface,
        borderRadius: BorderRadius.circular(StayOnTokens.radiusChip),
        border: Border.all(color: context.palette.borderMuted, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Excluded Runs & Guardrails', style: textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Simulated: ${metrics.simulatedRunCount} · '
            'Legacy passive: ${metrics.legacyExcludedCount} · '
            'Overlapping: ${metrics.overlappingExcludedCount} · '
            'Pending: ${metrics.pendingMeasuredCount} · '
            'Skipped: ${metrics.skippedMeasuredCount}',
            style: textTheme.bodyMedium,
          ),
          if (metrics.excludedRuns.isNotEmpty) ...[
            const SizedBox(height: StayOnTokens.space2),
            for (final ex in metrics.excludedRuns.take(6))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '• [${ex.reasonCode}] ${ex.runId}: ${ex.explanation}',
                  style: textTheme.bodyMedium,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _TechnicalTableBlock extends StatelessWidget {
  const _TechnicalTableBlock({
    required this.summary,
    required this.showAsTable,
    required this.onToggleTable,
  });

  final EvidenceSummaryData summary;
  final bool showAsTable;
  final ValueChanged<bool> onToggleTable;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final allRuns = [
      ...summary.measuredRuns,
      ...summary.legacyPassiveRuns,
      ...summary.simulatedRuns,
    ];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(StayOnTokens.space3),
      decoration: BoxDecoration(
        color: context.palette.cardSurface,
        borderRadius: BorderRadius.circular(StayOnTokens.radiusChip),
        border: Border.all(color: context.palette.borderMuted, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Run Audit Table', style: textTheme.titleMedium),
              ActionChip(
                avatar: Icon(
                  showAsTable
                      ? Icons.visibility_off_outlined
                      : Icons.table_rows_outlined,
                  size: 16,
                ),
                label: Text(showAsTable ? 'Hide Table' : 'Table View'),
                onPressed: () => onToggleTable(!showAsTable),
              ),
            ],
          ),
          if (showAsTable) ...[
            const SizedBox(height: StayOnTokens.space2),
            if (allRuns.isEmpty)
              Text(
                'No stored runs to tabulate yet.',
                style: textTheme.bodyMedium,
              )
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowHeight: 40,
                  dataRowMinHeight: 44,
                  dataRowMaxHeight: 56,
                  columns: const [
                    DataColumn(label: Text('Partition')),
                    DataColumn(label: Text('Provenance')),
                    DataColumn(label: Text('Status')),
                    DataColumn(label: Text('Start -> [L..B..H]')),
                    DataColumn(label: Text('Observed / Sim')),
                    DataColumn(label: Text('Model')),
                  ],
                  rows: [
                    for (final r in allRuns)
                      DataRow(
                        cells: [
                          DataCell(
                            Text(
                              r.isSimulated
                                  ? 'Simulated'
                                  : (EvidenceEvaluator.isLegacySyntheticPassiveRun(
                                          run: r,
                                          mission:
                                              summary.missionsById[r.missionId],
                                        )
                                        ? 'Legacy'
                                        : 'Live'),
                            ),
                          ),
                          DataCell(Text(r.provenance.label)),
                          DataCell(Text(r.validationStatus.dbValue)),
                          DataCell(
                            Text(
                              '${r.startSocPct}% -> ${r.twinLowEndSoc.round()}..${r.twinBaseEndSoc.round()}..${r.twinHighEndSoc.round()}%',
                            ),
                          ),
                          DataCell(
                            Text(
                              r.observedEndSocPct != null
                                  ? '${r.observedEndSocPct}% (${r.observedDeltaSocPct?.toStringAsFixed(1) ?? "--"}% Δ)'
                                  : (r.isSimulated
                                        ? '${(r.startSocPct - r.twinBaseEndSoc).toStringAsFixed(1)}% sim'
                                        : 'Pending / Censored'),
                            ),
                          ),
                          DataCell(Text(r.modelVersion)),
                        ],
                      ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _DiagnosticAuditBlock extends StatelessWidget {
  const _DiagnosticAuditBlock({required this.entries});

  final List<DiagnosticEntry> entries;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(StayOnTokens.space3),
      decoration: BoxDecoration(
        color: context.palette.cardSurface,
        borderRadius: BorderRadius.circular(StayOnTokens.radiusChip),
        border: Border.all(color: context.palette.borderMuted, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Non-PII Calibration & Retention Log (${entries.length})',
            style: textTheme.titleMedium,
          ),
          const SizedBox(height: StayOnTokens.space1),
          if (entries.isEmpty)
            Text(
              'No calibration intervals audited yet in this session.',
              style: textTheme.bodyMedium,
            )
          else
            for (final e in entries.take(6))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '• [${e.code}] ${e.summary}',
                  style: textTheme.bodyMedium,
                ),
              ),
        ],
      ),
    );
  }
}

class _PrivacyAndControlsSection extends StatelessWidget {
  const _PrivacyAndControlsSection({
    required this.summary,
    required this.actionState,
    required this.onOpenSettings,
    required this.onPruneNow,
    required this.onExportJsonSaf,
    required this.onExportCsvSaf,
    required this.onShareJson,
    required this.onClearAll,
  });

  final EvidenceSummaryData? summary;
  final EvidenceActionState actionState;
  final VoidCallback onOpenSettings;
  final VoidCallback onPruneNow;
  final VoidCallback onExportJsonSaf;
  final VoidCallback onExportCsvSaf;
  final VoidCallback onShareJson;
  final VoidCallback onClearAll;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return StickerCard(
      isFlat: true,
      backgroundColor: context.palette.emeraldTint,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.verified_user_outlined,
                color: context.palette.inkPrimary,
              ),
              const SizedBox(width: StayOnTokens.space2),
              Expanded(
                child: Text(
                  'Privacy, Export & Data Controls',
                  style: textTheme.titleMedium,
                ),
              ),
              TextButton(
                onPressed: onOpenSettings,
                child: const Text('Settings'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Stored snapshots — Live: ${summary?.liveSampleCount ?? 0} · Simulated: ${summary?.replaySampleCount ?? 0}',
            style: textTheme.labelMedium?.copyWith(
              color: context.palette.inkPrimary,
            ),
          ),
          const SizedBox(height: StayOnTokens.space3),
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space2,
            children: [
              CandySecondaryButton(
                label: 'Save JSON (SAF)',
                icon: Icons.download_outlined,
                onPressed: actionState.isBusy ? null : onExportJsonSaf,
              ),
              CandySecondaryButton(
                label: 'Save CSV (SAF)',
                icon: Icons.table_chart_outlined,
                onPressed: actionState.isBusy ? null : onExportCsvSaf,
              ),
              CandySecondaryButton(
                label: 'Share JSON',
                icon: Icons.share_outlined,
                onPressed: actionState.isBusy ? null : onShareJson,
              ),
              CandySecondaryButton(
                label: 'Prune >30d Samples',
                icon: Icons.cleaning_services_outlined,
                onPressed: actionState.isBusy ? null : onPruneNow,
              ),
            ],
          ),
          if (actionState.statusMessage != null) ...[
            const SizedBox(height: StayOnTokens.space2),
            Text(
              actionState.statusMessage!,
              style: textTheme.bodyMedium?.copyWith(
                color: context.palette.inkPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          const SizedBox(height: StayOnTokens.space3),
          CandySecondaryButton(
            label: 'Clear All Local Data',
            icon: Icons.delete_forever_outlined,
            isFullWidth: true,
            onPressed: actionState.isBusy ? null : onClearAll,
          ),
        ],
      ),
    );
  }
}

class _InlineChip extends StatelessWidget {
  const _InlineChip({
    required this.label,
    required this.background,
    required this.borderColor,
  });

  final String label;
  final Color background;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(StayOnTokens.radiusChip),
        border: Border.all(color: borderColor, width: 1.5),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: context.palette.inkPrimary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _KeyValueRow extends StatelessWidget {
  const _KeyValueRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final bool stackVertically = value.length > 18;
    if (stackVertically) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: textTheme.bodyMedium?.copyWith(
              color: context.palette.inkPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: textTheme.titleMedium?.copyWith(
              fontFeatures: StayOnTokens.tabularFigures,
            ),
          ),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 5,
          child: Text(
            label,
            style: textTheme.bodyMedium?.copyWith(
              color: StayOnTokens.inkPrimary,
            ),
          ),
        ),
        const SizedBox(width: StayOnTokens.space2),
        Expanded(
          flex: 4,
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: textTheme.titleMedium?.copyWith(
              fontFeatures: StayOnTokens.tabularFigures,
            ),
          ),
        ),
      ],
    );
  }
}
