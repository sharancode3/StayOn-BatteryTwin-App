import 'package:flutter/material.dart';

import '../../../core/theme/stay_on_tokens.dart';
import '../../../core/widgets/provenance_badge.dart';
import '../../../domain/evidence/evidence_evaluator.dart';
import '../../../domain/models/forecast_run.dart';
import '../../../domain/models/mission_plan.dart';
import '../../../domain/models/provenance.dart';

const List<String> _monthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Formats an epoch timestamp in local wall-clock time using concise labels
/// (`Dec 6, 12:30`) without external localization dependencies.
String formatHistoryTimestamp(int epochMs) {
  final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
  final month = _monthNames[(dt.month - 1).clamp(0, 11)];
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  return '$month ${dt.day}, $hh:$mm';
}

/// Maps [RiskBand] + [reserveSocPct] into plain user-facing outcome copy.
String describeVerdictForHistory(RiskBand riskBand, {int reservePct = 15}) {
  return switch (riskBand) {
    RiskBand.comfortable => 'Likely to fit (above $reservePct% reserve)',
    RiskBand.tightMargin => 'Tight margin (near $reservePct% reserve)',
    RiskBand.atRisk => 'May drop below $reservePct% reserve',
    RiskBand.unlikely => 'Not enough charge to finish plan',
  };
}

/// Modal detail sheet inspecting a single saved [ForecastRun] alongside its
/// optional [MissionPlan] segments, keeping modeled/simulated predictions
/// strictly separate from any real observed phone outcome.
class HistoryRunDetailSheet extends StatefulWidget {
  const HistoryRunDetailSheet({
    super.key,
    required this.run,
    this.mission,
    this.excludedReason,
    this.onConfirmAdherence,
  });

  final ForecastRun run;
  final MissionPlan? mission;
  final ExcludedRunRecord? excludedReason;
  final Future<bool> Function(ActivityAdherence adherence)? onConfirmAdherence;

  static Future<void> show(
    BuildContext context, {
    required ForecastRun run,
    MissionPlan? mission,
    ExcludedRunRecord? excludedReason,
    Future<bool> Function(ActivityAdherence adherence)? onConfirmAdherence,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.palette.cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(StayOnTokens.radiusCard),
        ),
      ),
      builder: (_) => HistoryRunDetailSheet(
        run: run,
        mission: mission,
        excludedReason: excludedReason,
        onConfirmAdherence: onConfirmAdherence,
      ),
    );
  }

  @override
  State<HistoryRunDetailSheet> createState() => _HistoryRunDetailSheetState();
}

class _HistoryRunDetailSheetState extends State<HistoryRunDetailSheet> {
  late ActivityAdherence _adherence = widget.run.activityAdherence;
  bool _submitting = false;

  Future<void> _handleConfirm(ActivityAdherence choice) async {
    if (_submitting || widget.onConfirmAdherence == null) return;
    setState(() => _submitting = true);
    final ok = await widget.onConfirmAdherence!(choice);
    if (!mounted) return;
    setState(() {
      _submitting = false;
      if (ok) _adherence = choice;
    });
  }

  @override
  Widget build(BuildContext context) {
    final run = widget.run;
    final mission = widget.mission;
    final excludedReason = widget.excludedReason;
    final textTheme = Theme.of(context).textTheme;
    final bool isLegacy = EvidenceEvaluator.isLegacySyntheticPassiveRun(
      run: run,
      mission: mission,
    );
    final int reservePct =
        mission?.reserveSocPct ?? EvidenceEvaluator.standardReservePct;
    final String planTitle = isLegacy
        ? 'Legacy automatic passive window'
        : (mission?.title ?? 'Saved battery plan');

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      builder: (context, scrollController) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              StayOnTokens.space4,
              StayOnTokens.space3,
              StayOnTokens.space3,
              StayOnTokens.space2,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(planTitle, style: textTheme.headlineMedium),
                      const SizedBox(height: 2),
                      Text(
                        '${formatHistoryTimestamp(run.createdAtEpochMs)} · '
                        '${mission != null ? "${mission.horizonMin} min plan" : "Saved run"} · '
                        'Reserve $reservePct%',
                        style: textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Close details',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: SingleChildScrollView(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(
                StayOnTokens.space4,
                StayOnTokens.space3,
                StayOnTokens.space4,
                StayOnTokens.space6,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: StayOnTokens.space2,
                    runSpacing: StayOnTokens.space1,
                    children: [
                      ProvenanceBadge.provenance(run.provenance, compact: true),
                      ProvenanceBadge.risk(run.riskBand, compact: true),
                      if (isLegacy)
                        _TagPill(
                          label: 'Legacy unverified',
                          background: context.palette.amberTint,
                          foreground: context.palette.inkPrimary,
                        ),
                    ],
                  ),
                  if (isLegacy) ...[
                    const SizedBox(height: StayOnTokens.space3),
                    _CalloutBox(
                      background: context.palette.amberTint,
                      borderColor: context.palette.amberCaution,
                      title: 'Legacy passive record (excluded from accuracy)',
                      body:
                          'This entry came from an earlier passive window without a confirmed activity plan. It is preserved only for transparency and does not count toward measured accuracy.',
                    ),
                  ],
                  const SizedBox(height: StayOnTokens.space4),
                  Semantics(
                    container: true,
                    label:
                        '${run.isSimulated ? "Simulated" : "Modeled"} forecast: '
                        'Started at ${run.startSocPct} percent. '
                        'Predicted ending range ${run.twinLowEndSoc.round()} to ${run.twinHighEndSoc.round()} percent '
                        'around ${run.twinBaseEndSoc.round()} percent baseline.',
                    child: _DetailSectionCard(
                      title: run.isSimulated
                          ? 'Forecast at plan time (Simulated)'
                          : 'Forecast at plan time (Model Estimate)',
                      badge: ProvenanceBadge.provenance(
                        run.provenance,
                        compact: true,
                      ),
                      background: run.isSimulated
                          ? context.palette.berryTint
                          : context.palette.violetTint,
                      borderColor: run.isSimulated
                          ? context.palette.berryInk
                          : context.palette.violetAccent,
                      children: [
                        Text(
                          describeVerdictForHistory(
                            run.riskBand,
                            reservePct: reservePct,
                          ),
                          style: textTheme.titleMedium,
                        ),
                        const SizedBox(height: StayOnTokens.space2),
                        _DetailRow(
                          label: 'Starting battery',
                          value: '${run.startSocPct}%',
                        ),
                        _DetailRow(
                          label: 'Predicted range at end',
                          value:
                              '${run.twinLowEndSoc.round()}%–${run.twinHighEndSoc.round()}% (mid ${run.twinBaseEndSoc.round()}%)',
                        ),
                        _DetailRow(
                          label: 'Recent-rate comparison',
                          value: run.baselineEndSocPct != null
                              ? '${run.baselineEndSocPct!.round()}% (${run.baselineRatePctPerHr?.toStringAsFixed(1) ?? "--"}%/h)'
                              : 'Unavailable (${run.baselineStatus})',
                        ),
                        const SizedBox(height: StayOnTokens.space1),
                        Text(
                          run.confidenceRationale,
                          style: textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: StayOnTokens.space3),
                  _ObservedOutcomeSection(
                    run: run,
                    excludedReason: excludedReason,
                    effectiveAdherence: _adherence,
                    isSubmittingAdherence: _submitting,
                    onConfirmAdherence: widget.onConfirmAdherence == null
                        ? null
                        : _handleConfirm,
                  ),
                  const SizedBox(height: StayOnTokens.space3),
                  _PlannedActivitiesSection(mission: mission),
                  if (run.uncertaintyDrivers.isNotEmpty) ...[
                    const SizedBox(height: StayOnTokens.space3),
                    _DetailSectionCard(
                      title: 'Assumptions & uncertainty drivers',
                      background: context.palette.canvasBg,
                      borderColor: context.palette.borderMuted,
                      children: [
                        for (final d in run.uncertaintyDrivers)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              '• ${d.label} (${d.impactLevel})',
                              style: textTheme.bodyMedium,
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: StayOnTokens.space3),
                  Text(
                    'Model ${run.modelVersion} · Confidence: ${run.confidenceBand.label} · Status: ${run.validationStatus.dbValue}',
                    style: textTheme.labelMedium,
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

class _ObservedOutcomeSection extends StatelessWidget {
  const _ObservedOutcomeSection({
    required this.run,
    this.excludedReason,
    required this.effectiveAdherence,
    required this.isSubmittingAdherence,
    this.onConfirmAdherence,
  });

  final ForecastRun run;
  final ExcludedRunRecord? excludedReason;
  final ActivityAdherence effectiveAdherence;
  final bool isSubmittingAdherence;
  final Future<void> Function(ActivityAdherence adherence)? onConfirmAdherence;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final bool hasObserved =
        !run.isSimulated &&
        run.validationStatus == ValidationStatus.completedClean &&
        run.observedEndSocPct != null;

    if (run.isSimulated) {
      return _DetailSectionCard(
        title: 'Observed phone result',
        badge: ProvenanceBadge.provenance(
          ProvenanceKind.unavailable,
          compact: true,
        ),
        background: context.palette.surfaceMuted,
        borderColor: context.palette.borderMuted,
        children: [
          Text(
            'Simulated example only — never generates real phone readings and does not count toward accuracy.',
            style: textTheme.bodyMedium,
          ),
        ],
      );
    }

    if (hasObserved) {
      final String endTimeText = run.observedEndEpochMs != null
          ? formatHistoryTimestamp(run.observedEndEpochMs!)
          : 'Recorded';
      return Semantics(
        container: true,
        label:
            'Observed phone measurement: ended at ${run.observedEndSocPct} percent, '
            'battery used ${run.observedDeltaSocPct?.toStringAsFixed(1) ?? "unknown"} percent.',
        child: _DetailSectionCard(
          title: 'Observed phone result',
          badge: ProvenanceBadge.provenance(
            ProvenanceKind.measuredOsApi,
            compact: true,
          ),
          background: context.palette.emeraldTint,
          borderColor: context.palette.emeraldInk,
          children: [
            _DetailRow(
              label: 'Actual ending battery',
              value: '${run.observedEndSocPct}%',
            ),
            _DetailRow(
              label: 'Actual battery used',
              value: run.observedDeltaSocPct != null
                  ? '${run.observedDeltaSocPct!.toStringAsFixed(1)}%'
                  : 'Unavailable',
            ),
            _DetailRow(label: 'Recorded at', value: endTimeText),
            _DetailRow(
              label: 'Activity adherence',
              value: effectiveAdherence.label,
            ),
            if (effectiveAdherence == ActivityAdherence.unconfirmed) ...[
              const SizedBox(height: 8),
              Text(
                'Confirm whether real phone use matched your plan before allowing model tuning:',
                style: textTheme.bodyMedium?.copyWith(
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
                      onPressed:
                          isSubmittingAdherence || onConfirmAdherence == null
                          ? null
                          : () => onConfirmAdherence!(opt),
                    ),
                ],
              ),
            ],
            if (excludedReason != null &&
                effectiveAdherence == run.activityAdherence) ...[
              const SizedBox(height: 6),
              Text(
                'Accuracy note: ${excludedReason!.explanation}',
                style: textTheme.bodyMedium,
              ),
            ],
          ],
        ),
      );
    }

    final String statusHeadline = switch (run.validationStatus) {
      ValidationStatus.pending => 'Not collected yet',
      ValidationStatus.skippedCharged => 'Skipped — plugged in during plan',
      ValidationStatus.skippedStale =>
        'Skipped — gap or phone restart during plan',
      ValidationStatus.completedClean => 'Observation incomplete',
      ValidationStatus.simulatedOnly => 'Simulated example only',
    };
    final String statusExplain = switch (run.validationStatus) {
      ValidationStatus.pending =>
        'Keep the phone unplugged through the plan window and reopen Stay On to check what actually happened.',
      ValidationStatus.skippedCharged =>
        'Charging changed the battery level during this window, so drain accuracy was not measured.',
      ValidationStatus.skippedStale =>
        'Stay On could not observe the full unplugged window cleanly due to a background gap or device restart.',
      ValidationStatus.completedClean =>
        'No complete end-of-window reading was available.',
      ValidationStatus.simulatedOnly => 'Simulated run.',
    };

    return Semantics(
      container: true,
      label: 'Observed phone result: $statusHeadline. $statusExplain',
      child: _DetailSectionCard(
        title: 'Observed phone result',
        badge: ProvenanceBadge.provenance(
          ProvenanceKind.unavailable,
          compact: true,
        ),
        background: context.palette.surfaceMuted,
        borderColor: context.palette.borderMuted,
        children: [
          Text(statusHeadline, style: textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(statusExplain, style: textTheme.bodyMedium),
        ],
      ),
    );
  }
}

class _PlannedActivitiesSection extends StatelessWidget {
  const _PlannedActivitiesSection({required this.mission});

  final MissionPlan? mission;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return _DetailSectionCard(
      title: 'Planned activities',
      background: context.palette.canvasBg,
      borderColor: context.palette.borderMuted,
      children: [
        if (mission == null || mission!.segments.isEmpty)
          Text(
            'Activity details are unavailable for this archived run.',
            style: textTheme.bodyMedium,
          )
        else
          for (final s in mission!.segments)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                '• ${s.taskType.label} (${s.durationMin}m) · '
                'Brightness ${s.brightnessTier.label} · '
                '${s.networkSignalTier.label}'
                '${s.cameraTier == CameraTier.none ? "" : " · ${s.cameraTier.label}"}',
                style: textTheme.bodyMedium,
              ),
            ),
      ],
    );
  }
}

class _DetailSectionCard extends StatelessWidget {
  const _DetailSectionCard({
    required this.title,
    this.badge,
    required this.background,
    required this.borderColor,
    required this.children,
  });

  final String title;
  final Widget? badge;
  final Color background;
  final Color borderColor;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(StayOnTokens.space3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(StayOnTokens.radiusChip),
        border: Border.all(color: borderColor, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(title, style: textTheme.titleMedium),
              ?badge,
            ],
          ),
          const SizedBox(height: StayOnTokens.space2),
          ...children,
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: textTheme.bodyMedium)),
          const SizedBox(width: StayOnTokens.space2),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
                fontFeatures: StayOnTokens.tabularFigures,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CalloutBox extends StatelessWidget {
  const _CalloutBox({
    required this.background,
    required this.borderColor,
    required this.title,
    required this.body,
  });

  final Color background;
  final Color borderColor;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(StayOnTokens.space3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(StayOnTokens.radiusChip),
        border: Border.all(color: borderColor, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(body, style: textTheme.bodyMedium),
        ],
      ),
    );
  }
}

class _TagPill extends StatelessWidget {
  const _TagPill({
    required this.label,
    required this.background,
    required this.foreground,
  });

  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(StayOnTokens.radiusChip),
        border: Border.all(color: foreground, width: 1.5),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: foreground,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
