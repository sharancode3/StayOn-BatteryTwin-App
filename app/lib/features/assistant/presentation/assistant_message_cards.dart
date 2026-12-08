import 'package:flutter/material.dart';

import '../../../core/theme/stay_on_tokens.dart';
import '../../../core/widgets/accessible_chart_frame.dart';
import '../../../core/widgets/candy_button.dart';
import '../../../core/widgets/provenance_badge.dart';
import '../../../core/widgets/sticker_card.dart';
import '../../../domain/assistant/assistant_models.dart';
import '../../../domain/models/mission_plan.dart';
import '../../../domain/models/provenance.dart';
import '../../../domain/policy/what_if_models.dart';
import '../../../domain/ports/safe_action_port.dart';

/// Selectable clarification chips/cards for network, quality, duration,
/// reserve, or archetype choice.
class AssistantClarificationCard extends StatelessWidget {
  const AssistantClarificationCard({
    super.key,
    required this.prompt,
    required this.onSelectChip,
  });

  final AssistantClarificationPrompt prompt;
  final ValueChanged<AssistantClarificationChip> onSelectChip;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final textTheme = Theme.of(context).textTheme;
    return StickerCard(
      isFlat: true,
      backgroundColor: p.violetTint,
      padding: const EdgeInsets.all(StayOnTokens.space3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (prompt.editableDefaultsNote != null) ...[
            Text(
              prompt.editableDefaultsNote!,
              style: textTheme.labelMedium?.copyWith(color: p.inkSecondary),
            ),
            const SizedBox(height: StayOnTokens.space2),
          ],
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space1,
            children: [
              for (final chip in prompt.options)
                ActionChip(
                  label: Text(chip.label),
                  backgroundColor: p.cardSurface,
                  side: BorderSide(color: p.borderStrong),
                  onPressed: () => onSelectChip(chip),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Editable ordered-segment preview card letting the user tweak durations,
/// network, brightness/quality, importance, and reserve before tapping
/// `Run forecast`.
class AssistantEditableDraftCard extends StatefulWidget {
  const AssistantEditableDraftCard({
    super.key,
    required this.initialPlan,
    required this.onRunForecast,
    this.measuredFreshnessLine,
    this.assumptionsLine,
    this.isSimulated = false,
    this.onUseLivePhone,
  });

  final MissionPlan initialPlan;
  final ValueChanged<MissionPlan> onRunForecast;
  final String? measuredFreshnessLine;
  final String? assumptionsLine;
  final bool isSimulated;
  final VoidCallback? onUseLivePhone;

  @override
  State<AssistantEditableDraftCard> createState() =>
      _AssistantEditableDraftCardState();
}

class _AssistantEditableDraftCardState
    extends State<AssistantEditableDraftCard> {
  late MissionPlan _draft;
  bool _expandedEdit = false;
  bool _hasUnsavedEdits = false;

  @override
  void initState() {
    super.initState();
    _draft = widget.initialPlan;
  }

  @override
  void didUpdateWidget(covariant AssistantEditableDraftCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialPlan != widget.initialPlan) {
      _draft = widget.initialPlan;
      _hasUnsavedEdits = false;
    }
  }

  void _updateSegment(int index, MissionSegment nextSeg) {
    final list = List<MissionSegment>.from(_draft.segments);
    list[index] = nextSeg;
    final activeDur = list
        .where((s) => !s.isStandbyPadding)
        .fold<int>(0, (s, e) => s + e.durationMin);
    final nextHorizon = _draft.horizonMin >= activeDur
        ? _draft.horizonMin
        : activeDur.clamp(5, 1440);
    final now = DateTime.now().millisecondsSinceEpoch;
    final nonPadding = list.where((s) => !s.isStandbyPadding).toList();
    final updatedSegments = nonPadding.isNotEmpty ? nonPadding : list;
    final normalizedSegments = <MissionSegment>[
      for (int i = 0; i < updatedSegments.length; i++)
        updatedSegments[i].copyWith(seqOrder: i),
    ];
    setState(() {
      _hasUnsavedEdits = true;
      _draft = MissionPlan(
        missionId: _draft.missionId,
        title: _draft.title,
        isPreset: false,
        horizonMin: nextHorizon,
        reserveSocPct: _draft.reserveSocPct,
        createdAtEpochMs: _draft.createdAtEpochMs,
        updatedAtEpochMs: now >= _draft.createdAtEpochMs
            ? now
            : _draft.createdAtEpochMs,
        segments: normalizedSegments,
      ).withStandbyPadding();
    });
  }

  void _stepReserve(int delta) {
    final nextRes = (_draft.reserveSocPct + delta).clamp(5, 50);
    final now = DateTime.now().millisecondsSinceEpoch;
    setState(() {
      _hasUnsavedEdits = true;
      _draft = MissionPlan(
        missionId: _draft.missionId,
        title: _draft.title,
        isPreset: false,
        horizonMin: _draft.horizonMin,
        reserveSocPct: nextRes,
        createdAtEpochMs: _draft.createdAtEpochMs,
        updatedAtEpochMs: now >= _draft.createdAtEpochMs
            ? now
            : _draft.createdAtEpochMs,
        segments: _draft.segments,
      );
    });
  }

  void _resetEdits() {
    setState(() {
      _draft = widget.initialPlan;
      _hasUnsavedEdits = false;
      _expandedEdit = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final textTheme = Theme.of(context).textTheme;
    final activeSegments = _draft.segments
        .where(
          (s) => !s.isStandbyPadding && s.taskType != MissionTaskType.standby,
        )
        .toList();
    final visibleSegs = activeSegments.isNotEmpty
        ? activeSegments
        : _draft.segments;

    return StickerCard(
      isFlat: true,
      backgroundColor: p.surfaceMuted,
      padding: const EdgeInsets.all(StayOnTokens.space3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Activity plan draft (unsaved)',
                  style: textTheme.titleSmall?.copyWith(color: p.inkPrimary),
                ),
              ),
              TextButton.icon(
                onPressed: () => setState(() => _expandedEdit = !_expandedEdit),
                icon: Icon(
                  _expandedEdit ? Icons.expand_less : Icons.edit_outlined,
                  size: 16,
                ),
                label: Text(_expandedEdit ? 'Done editing' : 'Edit'),
              ),
            ],
          ),
          if (widget.measuredFreshnessLine != null) ...[
            const SizedBox(height: 2),
            Text(
              widget.measuredFreshnessLine!,
              style: textTheme.bodySmall?.copyWith(
                color: widget.isSimulated ? p.berryInk : p.inkPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (widget.assumptionsLine != null) ...[
            const SizedBox(height: 2),
            Text(
              widget.assumptionsLine!,
              style: textTheme.bodySmall?.copyWith(color: p.inkSecondary),
            ),
          ],
          if (_expandedEdit || _hasUnsavedEdits)
            Text(
              'You told us · Defaults if omitted: Medium screen · Normal temperature${_draft.unallocatedHorizonMin > 0 ? " · ${_draft.unallocatedHorizonMin}m standby padding" : ""}.',
              style: textTheme.labelSmall?.copyWith(color: p.inkSecondary),
            ),
          if (_hasUnsavedEdits) ...[
            const SizedBox(height: 6),
            Text(
              'Assumptions changed — previous forecast is stale until you tap Run forecast.',
              style: textTheme.labelMedium?.copyWith(
                color: p.berryInk,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          for (int i = 0; i < visibleSegs.length; i++) ...[
            const SizedBox(height: 6),
            _DraftSegmentRow(
              index: i,
              segment: visibleSegs[i],
              editable: _expandedEdit,
              onChanged: (next) {
                final realIdx = _draft.segments.indexOf(visibleSegs[i]);
                if (realIdx >= 0) _updateSegment(realIdx, next);
              },
            ),
          ],
          const SizedBox(height: StayOnTokens.space2),
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Horizon: ${_draft.horizonMin}m · Reserve floor: ${_draft.reserveSocPct}%',
                style: textTheme.labelLarge,
              ),
              if (_expandedEdit) ...[
                IconButton(
                  tooltip: 'Decrease reserve 5%',
                  icon: const Icon(Icons.remove_circle_outline, size: 20),
                  onPressed: _draft.reserveSocPct > 5
                      ? () => _stepReserve(-5)
                      : null,
                ),
                IconButton(
                  tooltip: 'Increase reserve 5%',
                  icon: const Icon(Icons.add_circle_outline, size: 20),
                  onPressed: _draft.reserveSocPct < 50
                      ? () => _stepReserve(5)
                      : null,
                ),
              ],
            ],
          ),
          const SizedBox(height: StayOnTokens.space2),
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space1,
            children: [
              CandyPrimaryButton(
                label: 'Run forecast',
                icon: Icons.play_arrow_rounded,
                onPressed: () => widget.onRunForecast(_draft),
              ),
              if (_hasUnsavedEdits)
                CandySecondaryButton(
                  label: 'Reset draft',
                  icon: Icons.undo,
                  onPressed: _resetEdits,
                ),
              if (widget.isSimulated && widget.onUseLivePhone != null)
                ActionChip(
                  label: const Text('Use live phone'),
                  onPressed: widget.onUseLivePhone,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DraftSegmentRow extends StatelessWidget {
  const _DraftSegmentRow({
    required this.index,
    required this.segment,
    required this.editable,
    required this.onChanged,
  });

  final int index;
  final MissionSegment segment;
  final bool editable;
  final ValueChanged<MissionSegment> onChanged;

  NetworkSignalTier _nextNetwork(NetworkSignalTier cur) {
    return switch (cur) {
      NetworkSignalTier.wifiGood => NetworkSignalTier.fourGGood,
      NetworkSignalTier.fourGGood => NetworkSignalTier.fiveGGood,
      NetworkSignalTier.fiveGGood => NetworkSignalTier.cellularWeak,
      NetworkSignalTier.cellularWeak => NetworkSignalTier.offline,
      NetworkSignalTier.offline => NetworkSignalTier.wifiGood,
    };
  }

  BrightnessTier _nextBrightness(BrightnessTier cur) {
    return switch (cur) {
      BrightnessTier.low => BrightnessTier.medium,
      BrightnessTier.medium => BrightnessTier.high,
      BrightnessTier.high => BrightnessTier.low,
    };
  }

  SegmentPriority _nextPriority(SegmentPriority cur) {
    return switch (cur) {
      SegmentPriority.normal => SegmentPriority.critical,
      SegmentPriority.critical => SegmentPriority.deferrable,
      SegmentPriority.deferrable => SegmentPriority.normal,
    };
  }

  MissionTaskType _nextCategory(MissionTaskType cur) {
    const order = MissionTaskType.values;
    final idx = order.indexOf(cur);
    return order[(idx + 1) % order.length];
  }

  ThermalAssumption _nextThermal(ThermalAssumption cur) {
    return switch (cur) {
      ThermalAssumption.coolNormal => ThermalAssumption.warmOutdoor,
      ThermalAssumption.warmOutdoor => ThermalAssumption.hotThrottling,
      ThermalAssumption.hotThrottling => ThermalAssumption.coolNormal,
    };
  }

  CameraTier _nextCamera(CameraTier cur) {
    return switch (cur) {
      CameraTier.none => CameraTier.photoPreview,
      CameraTier.photoPreview => CameraTier.video1080p,
      CameraTier.video1080p => CameraTier.video4k,
      CameraTier.video4k => CameraTier.none,
    };
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: StayOnTokens.space2,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: p.cardSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.borderMuted),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${index + 1}. ${segment.effectiveLabel} • ${segment.durationMin} min',
            style: textTheme.labelLarge,
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              if (editable)
                _SegmentChip(
                  label: 'Type: ${segment.taskType.label}',
                  onTap: () => onChanged(
                    segment.copyWith(taskType: _nextCategory(segment.taskType)),
                  ),
                ),
              _SegmentChip(
                label: segment.networkSignalTier.label,
                onTap: editable
                    ? () => onChanged(
                        segment.copyWith(
                          networkSignalTier: _nextNetwork(
                            segment.networkSignalTier,
                          ),
                        ),
                      )
                    : null,
              ),
              _SegmentChip(
                label: 'Screen: ${segment.brightnessTier.label}',
                onTap: editable
                    ? () => onChanged(
                        segment.copyWith(
                          brightnessTier: _nextBrightness(
                            segment.brightnessTier,
                          ),
                        ),
                      )
                    : null,
              ),
              if (editable ||
                  segment.thermalAssumption != ThermalAssumption.coolNormal)
                _SegmentChip(
                  label: 'Temp: ${segment.thermalAssumption.label}',
                  onTap: editable
                      ? () => onChanged(
                          segment.copyWith(
                            thermalAssumption: _nextThermal(
                              segment.thermalAssumption,
                            ),
                          ),
                        )
                      : null,
                ),
              if (segment.cameraTier != CameraTier.none ||
                  segment.taskType == MissionTaskType.cameraVideo)
                _SegmentChip(
                  label: 'Cam: ${segment.cameraTier.label}',
                  onTap: editable
                      ? () => onChanged(
                          segment.copyWith(
                            cameraTier: _nextCamera(segment.cameraTier),
                          ),
                        )
                      : null,
                ),
              if (editable || segment.priority != SegmentPriority.normal)
                _SegmentChip(
                  label: segment.priority.label,
                  onTap: editable
                      ? () => onChanged(
                          segment.copyWith(
                            priority: _nextPriority(segment.priority),
                          ),
                        )
                      : null,
                ),
              if (editable) ...[
                _SegmentChip(
                  label: '-15m',
                  onTap: segment.durationMin > 15
                      ? () => onChanged(
                          segment.copyWith(
                            durationMin: segment.durationMin - 15,
                          ),
                        )
                      : null,
                ),
                _SegmentChip(
                  label: '+15m',
                  onTap: segment.durationMin <= 1425
                      ? () => onChanged(
                          segment.copyWith(
                            durationMin: segment.durationMin + 15,
                          ),
                        )
                      : null,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _SegmentChip extends StatelessWidget {
  const _SegmentChip({required this.label, this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: onTap != null ? p.violetTint : p.surfaceMuted,
        borderRadius: BorderRadius.circular(StayOnTokens.radiusPill),
        border: Border.all(color: p.borderMuted),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: p.inkPrimary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    if (onTap == null) return child;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(StayOnTokens.radiusPill),
      child: child,
    );
  }
}

/// Grounded Forecast Result Card assembled straight from `MissionForecastResult`.
class AssistantForecastResultCard extends StatefulWidget {
  const AssistantForecastResultCard({
    super.key,
    required this.attachment,
    required this.onSavePlan,
    required this.onCompareScenario,
    this.onReturnToLivePhone,
  });

  final AssistantForecastAttachment attachment;
  final VoidCallback onSavePlan;
  final ValueChanged<String> onCompareScenario;
  final VoidCallback? onReturnToLivePhone;

  @override
  State<AssistantForecastResultCard> createState() =>
      _AssistantForecastResultCardState();
}

class _AssistantForecastResultCardState
    extends State<AssistantForecastResultCard> {
  bool _showAssumptions = false;
  bool _showTimelineChart = false;
  bool _showTable = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final textTheme = Theme.of(context).textTheme;
    final fc = widget.attachment.forecast;
    final base = fc.baselineProjection;

    return StickerCard(
      padding: const EdgeInsets.all(StayOnTokens.space3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ProvenanceBadge.provenance(
                fc.isSimulated ? ProvenanceKind.simulated : fc.provenance,
                compact: true,
              ),
              ProvenanceBadge.risk(fc.riskBand, compact: true),
              Text(
                'Freshness: ${widget.attachment.freshnessState.label}',
                style: textTheme.labelMedium?.copyWith(color: p.inkSecondary),
              ),
            ],
          ),
          const SizedBox(height: StayOnTokens.space2),
          Text(
            'Expected ending battery: ${fc.lowEndSoc.round()}% – ${fc.highEndSoc.round()}% (mid ${fc.baseEndSoc.round()}%)',
            style: textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            widget.attachment.measuredSummary ??
                'Measured now: ${fc.startSocPct}% · Reserve goal: ${fc.reserveSocPct}%',
            style: textTheme.bodySmall?.copyWith(color: p.inkSecondary),
          ),
          if (widget.attachment.userAssumptionsSummary != null) ...[
            const SizedBox(height: 2),
            Text(
              widget.attachment.userAssumptionsSummary!,
              style: textTheme.bodySmall?.copyWith(color: p.inkPrimary),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            base.isAvailable && base.projectedEndSocPct != null
                ? 'Plan forecast: ${fc.baseEndSoc.round()}% · Recent-rate baseline: ${base.projectedEndSocPct!.round()}% (${base.ratePctPerHr?.toStringAsFixed(1)}%/hr over ${base.windowMinutes.toStringAsFixed(0)}m)'
                : 'Plan forecast: ${fc.baseEndSoc.round()}% · Recent-rate baseline: Unavailable (${base.reason ?? "needs >=10m clean unplugged readings"})',
            style: textTheme.bodySmall?.copyWith(color: p.inkPrimary),
          ),
          if (fc.confidenceRationale.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              'Confidence: ${fc.confidenceBand.label} — ${fc.confidenceRationale}',
              style: textTheme.labelSmall?.copyWith(color: p.inkSecondary),
            ),
          ],
          const SizedBox(height: StayOnTokens.space1),
          Wrap(
            spacing: StayOnTokens.space1,
            children: [
              TextButton.icon(
                onPressed: () =>
                    setState(() => _showTimelineChart = !_showTimelineChart),
                icon: Icon(
                  _showTimelineChart ? Icons.expand_less : Icons.show_chart,
                  size: 16,
                ),
                label: Text(
                  _showTimelineChart ? 'Hide timeline' : 'Show timeline chart',
                ),
              ),
              TextButton.icon(
                onPressed: () =>
                    setState(() => _showAssumptions = !_showAssumptions),
                icon: Icon(
                  _showAssumptions ? Icons.expand_less : Icons.expand_more,
                  size: 16,
                ),
                label: Text(
                  _showAssumptions ? 'Hide drivers' : 'Segments & assumptions',
                ),
              ),
            ],
          ),
          if (_showTimelineChart && fc.trajectory.length >= 2) ...[
            const SizedBox(height: 4),
            AccessibleChartFrame(
              forecast: fc,
              showTable: _showTable,
              compact: true,
              showHeader: false,
              onToggleView: (next) => setState(() => _showTable = next),
              emptyExplanation: 'Timeline unavailable.',
            ),
          ],
          if (_showAssumptions) ...[
            const SizedBox(height: 4),
            for (final drv in widget.attachment.segmentDrivers)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text('• $drv', style: textTheme.bodySmall),
              ),
            for (final a in widget.attachment.assumptions)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text('• $a', style: textTheme.bodySmall),
              ),
          ],
          const SizedBox(height: StayOnTokens.space2),
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space1,
            children: [
              ActionChip(
                label: const Text('Save plan locally'),
                onPressed: widget.onSavePlan,
              ),
              ActionChip(
                label: const Text('Compare offline/Wi-Fi'),
                onPressed: () => widget.onCompareScenario('offline_wifi_prep'),
              ),
              ActionChip(
                label: const Text('Cap brightness'),
                onPressed: () => widget.onCompareScenario('cap_brightness'),
              ),
              if (fc.isSimulated && widget.onReturnToLivePhone != null)
                ActionChip(
                  label: const Text('Use live phone'),
                  onPressed: widget.onReturnToLivePhone,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Before/After What-If Comparison Card preserving Critical tasks with Reset.
class AssistantWhatIfComparisonCard extends StatelessWidget {
  const AssistantWhatIfComparisonCard({
    super.key,
    required this.scenario,
    required this.onReset,
  });

  final WhatIfScenarioResult scenario;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final textTheme = Theme.of(context).textTheme;
    final orig = scenario.originalForecast;
    final sim = scenario.scenarioForecast;
    final delta = scenario.simulatedDeltaBaseSocPct.round();

    return StickerCard(
      isFlat: true,
      backgroundColor: p.emeraldTint,
      padding: const EdgeInsets.all(StayOnTokens.space3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space1,
            children: [
              const _TierLabelPill(label: 'Simulation only'),
              Text(
                '${delta >= 0 ? "+" : ""}$delta% mid shift',
                style: textTheme.labelLarge?.copyWith(color: p.emeraldInk),
              ),
            ],
          ),
          const SizedBox(height: StayOnTokens.space2),
          Text(
            'Before: ${orig.lowEndSoc.round()}%–${orig.highEndSoc.round()}% (mid ${orig.baseEndSoc.round()}%) -> '
            'After: ${sim.lowEndSoc.round()}%–${sim.highEndSoc.round()}% (mid ${sim.baseEndSoc.round()}%)',
            style: textTheme.bodyMedium?.copyWith(
              color: p.inkPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (scenario.modifiedTaskSummaries.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Changed: ${scenario.modifiedTaskSummaries.join("; ")}',
              style: textTheme.bodySmall,
            ),
          ],
          if (scenario.preservedCriticalTasks.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Protected Critical tasks: ${scenario.preservedCriticalTasks.join(", ")}',
              style: textTheme.bodySmall?.copyWith(color: p.emeraldInk),
            ),
          ],
          const SizedBox(height: StayOnTokens.space2),
          CandySecondaryButton(
            label: 'Undo / Reset comparison',
            icon: Icons.undo,
            onPressed: onReset,
          ),
        ],
      ),
    );
  }
}

/// Recommendation/Action Card with explicit boundary tags:
/// `Simulation only`, `Stay On only`, `Open Android Settings`,
/// `Needs your confirmation`, or `Unavailable`.
class AssistantRecommendationsCard extends StatelessWidget {
  const AssistantRecommendationsCard({
    super.key,
    required this.planRecs,
    this.appRec,
    this.settingsRecs = const [],
    required this.onSimulate,
    required this.onProposeStayOnSaver,
    required this.onProposeOpenSettings,
  });

  final List<PolicyRecommendation> planRecs;
  final PolicyRecommendation? appRec;
  final List<PolicyRecommendation> settingsRecs;
  final ValueChanged<String> onSimulate;
  final VoidCallback onProposeStayOnSaver;
  final ValueChanged<SettingsTarget> onProposeOpenSettings;

  String _tierLabelFor(ControlType type) {
    return switch (type) {
      ControlType.simulated || ControlType.userPlanChange => 'Simulation only',
      ControlType.directSelfControl => 'Stay On only',
      ControlType.settingsHandoff => 'Open Android Settings',
    };
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final textTheme = Theme.of(context).textTheme;
    final items = <PolicyRecommendation>[
      ...planRecs.take(3),
      ?appRec,
      ...settingsRecs.take(2),
    ];

    if (items.isEmpty) {
      return StickerCard(
        isFlat: true,
        backgroundColor: p.surfaceMuted,
        child: Row(
          children: const [
            _TierLabelPill(label: 'Unavailable'),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'No safe optimization changes available for this state.',
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        for (final rec in items)
          Padding(
            padding: const EdgeInsets.only(bottom: StayOnTokens.space2),
            child: StickerCard(
              padding: const EdgeInsets.all(StayOnTokens.space3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _TierLabelPill(label: _tierLabelFor(rec.controlType)),
                  const SizedBox(height: 6),
                  Text(rec.title, style: textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(rec.qualityTradeoff, style: textTheme.bodySmall),
                  const SizedBox(height: StayOnTokens.space2),
                  if (rec.controlType == ControlType.userPlanChange ||
                      rec.controlType == ControlType.simulated)
                    ActionChip(
                      label: const Text('Simulate change'),
                      onPressed: () => onSimulate(_mapActionToWhatIf(rec)),
                    )
                  else if (rec.controlType == ControlType.directSelfControl)
                    ActionChip(
                      label: const Text('Review Stay On Saver'),
                      onPressed: onProposeStayOnSaver,
                    )
                  else if (rec.settingsTarget != null)
                    ActionChip(
                      label: const Text('Open Android Settings…'),
                      onPressed: () =>
                          onProposeOpenSettings(rec.settingsTarget!),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  String _mapActionToWhatIf(PolicyRecommendation rec) {
    if (rec.actionCode.contains('4K')) return 'video_4k_to_1080p';
    if (rec.actionCode.contains('BRIGHTNESS')) return 'cap_brightness';
    if (rec.actionCode.contains('DEFER')) return 'defer_deferrable';
    return 'offline_wifi_prep';
  }
}

/// Explicit Confirmation Card (`Needs your confirmation`) for saving plans,
/// changing settings/alerts, or opening Android Settings.
class AssistantConfirmationCard extends StatelessWidget {
  const AssistantConfirmationCard({
    super.key,
    required this.proposal,
    required this.onConfirm,
    required this.onCancel,
  });

  final AssistantToolCallProposal proposal;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final textTheme = Theme.of(context).textTheme;
    return StickerCard(
      isFlat: true,
      backgroundColor: p.amberTint,
      padding: const EdgeInsets.all(StayOnTokens.space3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _TierLabelPill(label: 'Needs your confirmation'),
          const SizedBox(height: 6),
          Text(proposal.previewSummary, style: textTheme.bodyMedium),
          const SizedBox(height: StayOnTokens.space2),
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space1,
            children: [
              CandyPrimaryButton(
                label: 'Confirm',
                icon: Icons.check,
                onPressed: onConfirm,
              ),
              CandySecondaryButton(
                label: 'Cancel',
                icon: Icons.close,
                onPressed: onCancel,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TierLabelPill extends StatelessWidget {
  const _TierLabelPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: p.cardSurface,
        borderRadius: BorderRadius.circular(StayOnTokens.radiusPill),
        border: Border.all(color: p.borderStrong),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: p.inkPrimary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
