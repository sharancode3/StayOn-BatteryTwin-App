import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/formatters/battery_formatters.dart';
import '../../../core/theme/stay_on_tokens.dart';
import '../../../core/widgets/candy_button.dart';
import '../../../core/widgets/provenance_badge.dart';
import '../../../core/widgets/section_header.dart';
import '../../../core/widgets/status_state_views.dart';
import '../../../core/widgets/sticker_card.dart';
import '../../../domain/models/mission_plan.dart';
import '../../../domain/models/provenance.dart';
import '../../shell/presentation/shell_state_providers.dart';
import 'mission_step_switcher.dart';
import 'mission_twin_controller.dart';

/// S2 — Mission Planner & Ordered Activity Segment Editor (`WF-05`).
class MissionPlannerScreen extends ConsumerStatefulWidget {
  const MissionPlannerScreen({super.key});

  @override
  ConsumerState<MissionPlannerScreen> createState() =>
      _MissionPlannerScreenState();
}

class _MissionPlannerScreenState extends ConsumerState<MissionPlannerScreen> {
  final Set<String> _knownSegmentIds = <String>{};
  bool _seededInitialSegments = false;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(missionTwinControllerProvider);
    final controller = ref.read(missionTwinControllerProvider.notifier);
    final plan = state.activeDraft;
    final textTheme = Theme.of(context).textTheme;

    final List<String> newIdsToSeed;
    if (!_seededInitialSegments) {
      _seededInitialSegments = true;
      _knownSegmentIds.addAll(plan.segments.map((s) => s.segmentId));
      newIdsToSeed = const [];
    } else {
      newIdsToSeed = [
        for (final s in plan.segments)
          if (!_knownSegmentIds.contains(s.segmentId)) s.segmentId,
      ];
      if (newIdsToSeed.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _knownSegmentIds.addAll(newIdsToSeed);
          }
        });
      }
    }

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
            const MissionStepSwitcher(activeStep: MissionWorkspaceStep.planner),
            const SizedBox(height: StayOnTokens.space4),
            SectionHeader(
              title: 'Plan before your next charge',
              subtitle:
                  'Choose a quick template or build your own offline schedule.',
              trailing: ProvenanceBadge.provenance(
                ProvenanceKind.userEntered,
                compact: true,
              ),
            ),
            const SizedBox(height: StayOnTokens.space3),
            StickerCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Sample templates (optional)',
                    style: textTheme.titleMedium,
                  ),
                  const SizedBox(height: StayOnTokens.space2),
                  Wrap(
                    spacing: StayOnTokens.space2,
                    runSpacing: StayOnTokens.space2,
                    children: [
                      for (final id in ReplayScenarioProviderList.presets)
                        ChoiceChip(
                          showCheckmark: false,
                          avatar: Icon(
                            Icons.bookmark_border,
                            size: 18,
                            color: plan.isPreset && plan.title == id.title
                                ? StayOnTokens.violetPrimary
                                : StayOnTokens.inkPrimary,
                          ),
                          label: Text(id.title, softWrap: true),
                          selected: plan.isPreset && plan.title == id.title,
                          onSelected: (_) => controller.selectPreset(id),
                        ),
                      ChoiceChip(
                        showCheckmark: false,
                        avatar: Icon(
                          Icons.edit_note_outlined,
                          size: 18,
                          color: !plan.isPreset
                              ? StayOnTokens.violetPrimary
                              : StayOnTokens.inkPrimary,
                        ),
                        label: const Text('Custom plan'),
                        selected: !plan.isPreset,
                        onSelected: (_) => controller.startCustomPlan(),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: StayOnTokens.space4),
            StickerCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CandyStepper(
                    label: 'Time until next charge',
                    subtitle:
                        'Around ${_formatEstimatedChargeClock(plan.horizonMin)} (${BatteryFormatters.formatMinutesShort(plan.horizonMin)} from now)',
                    valueText: BatteryFormatters.formatMinutesShort(
                      plan.horizonMin,
                    ),
                    decrementTooltip: 'Decrease Next Charge Horizon',
                    incrementTooltip: 'Increase Next Charge Horizon',
                    onDecrement: plan.horizonMin >= 20
                        ? () => controller.setHorizonMin(plan.horizonMin - 15)
                        : null,
                    onIncrement: plan.horizonMin <= 1425
                        ? () => controller.setHorizonMin(plan.horizonMin + 15)
                        : null,
                  ),
                  const SizedBox(height: StayOnTokens.space2),
                  Wrap(
                    spacing: StayOnTokens.space2,
                    runSpacing: StayOnTokens.space1,
                    children: [
                      for (final presetMin in const [45, 60, 120, 240])
                        ChoiceChip(
                          showCheckmark: false,
                          label: Text(
                            BatteryFormatters.formatMinutesShort(presetMin),
                          ),
                          selected: plan.horizonMin == presetMin,
                          onSelected: (_) =>
                              controller.setHorizonMin(presetMin),
                        ),
                    ],
                  ),
                  const Divider(),
                  CandyStepper(
                    label: 'Safety reserve target',
                    subtitle: 'Minimum % left when finished (5–50%)',
                    valueText: '${plan.reserveSocPct} %',
                    decrementTooltip: 'Decrease Safety Reserve Target',
                    incrementTooltip: 'Increase Safety Reserve Target',
                    onDecrement: plan.reserveSocPct >= 10
                        ? () => controller.setReserveSocPct(
                            plan.reserveSocPct - 5,
                          )
                        : null,
                    onIncrement: plan.reserveSocPct <= 45
                        ? () => controller.setReserveSocPct(
                            plan.reserveSocPct + 5,
                          )
                        : null,
                  ),
                ],
              ),
            ),
            const SizedBox(height: StayOnTokens.space4),
            SectionHeader(
              title: 'Activity Sequence',
              subtitle:
                  'Total assigned: ${plan.totalSegmentDurationMin} / ${plan.horizonMin} min'
                  '${plan.unallocatedHorizonMin > 0 ? " (+${plan.unallocatedHorizonMin}m standby padding)" : ""}',
            ),
            if (state.validationError != null) ...[
              const SizedBox(height: StayOnTokens.space2),
              StickerCard(
                isFlat: true,
                backgroundColor: StayOnTokens.berryTint,
                child: Text(
                  state.validationError!,
                  style: textTheme.bodyMedium?.copyWith(
                    color: StayOnTokens.berryInk,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
            if (state.transientNotice != null) ...[
              const SizedBox(height: StayOnTokens.space2),
              ActionFeedbackBanner.fromMessage(state.transientNotice!),
            ],
            const SizedBox(height: StayOnTokens.space3),
            for (int i = 0; i < plan.segments.length; i++) ...[
              _SegmentTileCard(
                key: ValueKey<String>(plan.segments[i].segmentId),
                index: i,
                totalCount: plan.segments.length,
                segment: plan.segments[i],
                animateEntrance: newIdsToSeed.contains(
                  plan.segments[i].segmentId,
                ),
                onMoveUp: i > 0
                    ? () {
                        StayOnTokens.triggerSelectionHaptic(context);
                        controller.moveSegmentUp(i);
                      }
                    : null,
                onMoveDown: i < plan.segments.length - 1
                    ? () {
                        StayOnTokens.triggerSelectionHaptic(context);
                        controller.moveSegmentDown(i);
                      }
                    : null,
                onEdit: () => _openEditSegmentSheet(
                  context,
                  controller,
                  i,
                  plan.segments[i],
                ),
                onDelete: () {
                  StayOnTokens.triggerSelectionHaptic(context);
                  final removed = controller.removeSegment(i);
                  if (removed && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: const Text('Activity segment removed'),
                        duration: const Duration(seconds: 5),
                        action: SnackBarAction(
                          label: 'Undo',
                          onPressed: () {
                            StayOnTokens.triggerSelectionHaptic(context);
                            controller.undoLastSegmentDelete();
                          },
                        ),
                      ),
                    );
                  }
                },
              ),
              const SizedBox(height: StayOnTokens.space3),
            ],
            Wrap(
              spacing: StayOnTokens.space2,
              runSpacing: StayOnTokens.space2,
              children: [
                CandySecondaryButton(
                  label: 'Add Activity Block',
                  icon: Icons.add,
                  onPressed: () {
                    StayOnTokens.triggerSelectionHaptic(context);
                    controller.addSegment();
                  },
                ),
                if (state.isDirty)
                  CandySecondaryButton(
                    label: 'Cancel Unsaved Edits',
                    icon: Icons.undo,
                    onPressed: () {
                      StayOnTokens.triggerSelectionHaptic(context);
                      controller.cancelEdits();
                    },
                  ),
              ],
            ),
            const SizedBox(height: StayOnTokens.space4),
            _PlanSummaryCard(plan: plan),
            const SizedBox(height: StayOnTokens.space4),
            CandyPrimaryButton(
              label: 'See battery forecast',
              icon: Icons.auto_graph,
              onPressed: () {
                final res = controller.runForecast();
                if (res != null) {
                  ref.read(missionWorkspaceStepProvider.notifier).state =
                      MissionWorkspaceStep.forecast;
                  context.go('/plan/forecast');
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  String _formatEstimatedChargeClock(int horizonMin) {
    final target = DateTime.now().add(Duration(minutes: horizonMin));
    final hour12 = target.hour % 12 == 0 ? 12 : target.hour % 12;
    final minute = target.minute.toString().padLeft(2, '0');
    final period = target.hour >= 12 ? 'PM' : 'AM';
    return '$hour12:$minute $period';
  }

  Future<void> _openEditSegmentSheet(
    BuildContext context,
    MissionTwinController controller,
    int index,
    MissionSegment segment,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.palette.cardSurface,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: context.palette.borderStrong, width: 2),
      ),
      builder: (ctx) => _EditSegmentSheet(
        segment: segment,
        onApply: (updated) {
          controller.updateSegment(
            index,
            taskType: updated.taskType,
            durationMin: updated.durationMin,
            priority: updated.priority,
            brightnessTier: updated.brightnessTier,
            networkSignalTier: updated.networkSignalTier,
            cameraTier: updated.cameraTier,
            thermalAssumption: updated.thermalAssumption,
          );
          Navigator.of(ctx).pop();
        },
      ),
    );
  }
}

class _SegmentTileCard extends StatefulWidget {
  const _SegmentTileCard({
    super.key,
    required this.index,
    required this.totalCount,
    required this.segment,
    this.animateEntrance = false,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onEdit,
    required this.onDelete,
  });

  final int index;
  final int totalCount;
  final MissionSegment segment;
  final bool animateEntrance;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  State<_SegmentTileCard> createState() => _SegmentTileCardState();
}

class _SegmentTileCardState extends State<_SegmentTileCard>
    with TickerProviderStateMixin {
  late final AnimationController _entranceController;
  late final AnimationController _reorderController;
  double _reorderStartY = 0.0;

  @override
  void initState() {
    super.initState();
    _entranceController = AnimationController(
      vsync: this,
      duration: StayOnTokens.durationStandard,
      value: widget.animateEntrance ? 0.0 : 1.0,
    );
    _reorderController = AnimationController(
      vsync: this,
      duration: StayOnTokens.durationStandard,
      value: 1.0,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (StayOnTokens.shouldReduceMotion(context)) {
      _entranceController.value = 1.0;
      _reorderController.value = 1.0;
    } else if (widget.animateEntrance &&
        _entranceController.status == AnimationStatus.dismissed) {
      _entranceController.forward();
    }
  }

  @override
  void didUpdateWidget(covariant _SegmentTileCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != oldWidget.index &&
        !StayOnTokens.shouldReduceMotion(context)) {
      _reorderStartY = widget.index < oldWidget.index ? 0.12 : -0.12;
      _reorderController.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _entranceController.dispose();
    _reorderController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final segment = widget.segment;
    final reduceMotion = StayOnTokens.shouldReduceMotion(context);

    final card = Semantics(
      sortKey: OrdinalSortKey(widget.index.toDouble()),
      child: StickerCard(
        isFlat: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: context.palette.violetTint,
                  child: Text(
                    '${widget.index + 1}',
                    style: textTheme.labelMedium?.copyWith(
                      color: context.palette.violetAccent,
                    ),
                  ),
                ),
                const SizedBox(width: StayOnTokens.space2),
                Expanded(
                  child: Text(
                    '${segment.effectiveLabel} • ${segment.durationMin} min',
                    style: textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: StayOnTokens.space1),
            Wrap(
              spacing: StayOnTokens.space2,
              runSpacing: StayOnTokens.space1,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (segment.priority == SegmentPriority.critical)
                  const _MiniAttrChip(
                    'Critical (protected)',
                    highlighted: true,
                  ),
                Text(
                  [
                    if (segment.priority == SegmentPriority.deferrable)
                      'Deferrable',
                    '${segment.brightnessTier.label} screen',
                    segment.networkSignalTier.label,
                    if (segment.cameraTier != CameraTier.none)
                      segment.cameraTier.label,
                    if (segment.thermalAssumption !=
                        ThermalAssumption.coolNormal)
                      segment.thermalAssumption.label,
                  ].join(' · '),
                  style: textTheme.bodySmall?.copyWith(
                    color: context.palette.inkSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: StayOnTokens.space2),
            Wrap(
              spacing: StayOnTokens.space1,
              runSpacing: StayOnTokens.space1,
              children: [
                IconButton(
                  onPressed: widget.onEdit,
                  tooltip: 'Edit ${segment.taskType.label}',
                  constraints: const BoxConstraints(
                    minWidth: StayOnTokens.minTouchTarget,
                    minHeight: StayOnTokens.minTouchTarget,
                  ),
                  icon: const Icon(Icons.edit_outlined),
                ),
                if (widget.totalCount > 1) ...[
                  IconButton(
                    onPressed: widget.onDelete,
                    tooltip: 'Delete ${segment.taskType.label}',
                    constraints: const BoxConstraints(
                      minWidth: StayOnTokens.minTouchTarget,
                      minHeight: StayOnTokens.minTouchTarget,
                    ),
                    icon: const Icon(Icons.delete_outline),
                  ),
                  IconButton(
                    onPressed: widget.onMoveUp,
                    tooltip: 'Move segment up',
                    constraints: const BoxConstraints(
                      minWidth: StayOnTokens.minTouchTarget,
                      minHeight: StayOnTokens.minTouchTarget,
                    ),
                    icon: const Icon(Icons.arrow_upward),
                  ),
                  IconButton(
                    onPressed: widget.onMoveDown,
                    tooltip: 'Move segment down',
                    constraints: const BoxConstraints(
                      minWidth: StayOnTokens.minTouchTarget,
                      minHeight: StayOnTokens.minTouchTarget,
                    ),
                    icon: const Icon(Icons.arrow_downward),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );

    if (reduceMotion) return card;

    final entranceCurve = CurvedAnimation(
      parent: _entranceController,
      curve: StayOnTokens.curveEmphasized,
    );
    final reorderCurve = CurvedAnimation(
      parent: _reorderController,
      curve: StayOnTokens.curveEmphasized,
    );

    Widget result = SlideTransition(
      position: Tween<Offset>(
        begin: Offset(0, _reorderStartY),
        end: Offset.zero,
      ).animate(reorderCurve),
      child: card,
    );

    if (widget.animateEntrance) {
      result = SizeTransition(
        sizeFactor: entranceCurve,
        alignment: Alignment.topCenter,
        child: FadeTransition(opacity: entranceCurve, child: result),
      );
    }
    return result;
  }
}

class _PlanSummaryCard extends StatelessWidget {
  const _PlanSummaryCard({required this.plan});

  final MissionPlan plan;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final criticalCount = plan.segments
        .where((s) => s.priority == SegmentPriority.critical)
        .length;
    final flexibleCount = plan.segments.length - criticalCount;

    return StickerCard(
      isFlat: true,
      backgroundColor: context.palette.surfaceMuted,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Plan summary', style: textTheme.titleMedium),
              ProvenanceBadge.provenance(
                ProvenanceKind.userEntered,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: StayOnTokens.space2),
          Text(
            '${BatteryFormatters.formatMinutesShort(plan.totalSegmentDurationMin)} active'
            '${plan.unallocatedHorizonMin > 0 ? " + ${BatteryFormatters.formatMinutesShort(plan.unallocatedHorizonMin)} standby padding" : ""}'
            ' • ${BatteryFormatters.formatMinutesShort(plan.horizonMin)} until charge • Keep ${plan.reserveSocPct}%',
            style: textTheme.bodyMedium?.copyWith(
              color: context.palette.inkPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '$criticalCount critical · $flexibleCount flexible · Tap Edit to change assumptions',
            style: textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _MiniAttrChip extends StatelessWidget {
  const _MiniAttrChip(this.label, {this.highlighted = false});

  final String label;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: highlighted
            ? context.palette.violetTint
            : context.palette.canvasBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: highlighted
              ? context.palette.violetAccent
              : context.palette.borderMuted,
        ),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: highlighted
              ? context.palette.violetAccent
              : context.palette.inkPrimary,
          fontWeight: highlighted ? FontWeight.w700 : null,
        ),
      ),
    );
  }
}

class _EditSegmentSheet extends StatefulWidget {
  const _EditSegmentSheet({required this.segment, required this.onApply});

  final MissionSegment segment;
  final ValueChanged<MissionSegment> onApply;

  @override
  State<_EditSegmentSheet> createState() => _EditSegmentSheetState();
}

class _EditSegmentSheetState extends State<_EditSegmentSheet> {
  late MissionTaskType _task;
  late int _duration;
  late SegmentPriority _priority;
  late BrightnessTier _brightness;
  late NetworkSignalTier _signal;
  late CameraTier _camera;
  late ThermalAssumption _thermal;

  @override
  void initState() {
    super.initState();
    _task = widget.segment.taskType;
    _duration = widget.segment.durationMin;
    _priority = widget.segment.priority;
    _brightness = widget.segment.brightnessTier;
    _signal = widget.segment.networkSignalTier;
    _camera = widget.segment.cameraTier;
    _thermal = widget.segment.thermalAssumption;
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          StayOnTokens.space4,
          StayOnTokens.space4,
          StayOnTokens.space4,
          MediaQuery.of(context).viewInsets.bottom + StayOnTokens.space4,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Edit Activity Segment', style: textTheme.titleLarge),
            const SizedBox(height: StayOnTokens.space3),
            CandyStepper(
              label: 'Duration',
              valueText: '$_duration min',
              onDecrement: _duration > 5
                  ? () => setState(() => _duration -= 5)
                  : null,
              onIncrement: _duration < 360
                  ? () => setState(() => _duration += 5)
                  : null,
            ),
            const SizedBox(height: StayOnTokens.space3),
            Text('Activity Type', style: textTheme.labelLarge),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final t in MissionTaskType.values)
                  ChoiceChip(
                    showCheckmark: false,
                    label: Text(t.label),
                    selected: _task == t,
                    onSelected: (_) => setState(() {
                      _task = t;
                      if (t == MissionTaskType.cameraVideo &&
                          _camera == CameraTier.none) {
                        _camera = CameraTier.video1080p;
                      } else if (t != MissionTaskType.cameraVideo) {
                        _camera = CameraTier.none;
                      }
                    }),
                  ),
              ],
            ),
            const SizedBox(height: StayOnTokens.space3),
            Text('Priority', style: textTheme.labelLarge),
            const SizedBox(height: 2),
            Text(
              'Critical blocks stay protected when testing power-saving options.',
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final p in SegmentPriority.values)
                  ChoiceChip(
                    showCheckmark: false,
                    label: Text(
                      p == SegmentPriority.critical
                          ? 'Critical (protected)'
                          : p.label,
                    ),
                    selected: _priority == p,
                    onSelected: (_) => setState(() => _priority = p),
                  ),
              ],
            ),
            const SizedBox(height: StayOnTokens.space3),
            Text('Screen & Signal', style: textTheme.labelLarge),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final b in BrightnessTier.values)
                  ChoiceChip(
                    showCheckmark: false,
                    label: Text('Screen: ${b.label}'),
                    selected: _brightness == b,
                    onSelected: (_) => setState(() => _brightness = b),
                  ),
                for (final s in NetworkSignalTier.values)
                  ChoiceChip(
                    showCheckmark: false,
                    label: Text(s.label),
                    selected: _signal == s,
                    onSelected: (_) => setState(() => _signal = s),
                  ),
              ],
            ),
            if (_task == MissionTaskType.cameraVideo ||
                _camera != CameraTier.none) ...[
              const SizedBox(height: StayOnTokens.space3),
              Text('Camera Resolution', style: textTheme.labelLarge),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final c in CameraTier.values)
                    ChoiceChip(
                      showCheckmark: false,
                      label: Text(c.label),
                      selected: _camera == c,
                      onSelected: (_) => setState(() => _camera = c),
                    ),
                ],
              ),
            ],
            const SizedBox(height: StayOnTokens.space2),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(
                'More conditions (optional)',
                style: textTheme.labelLarge,
              ),
              subtitle: Text(
                'Phone warmth: ${_thermal.label}',
                style: textTheme.bodySmall,
              ),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: StayOnTokens.space2),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final th in ThermalAssumption.values)
                          ChoiceChip(
                            showCheckmark: false,
                            label: Text(th.label),
                            selected: _thermal == th,
                            onSelected: (_) => setState(() => _thermal = th),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: StayOnTokens.space4),
            CandyPrimaryButton(
              label: 'Save Segment Changes',
              onPressed: () {
                widget.onApply(
                  widget.segment.copyWith(
                    taskType: _task,
                    durationMin: _duration,
                    priority: _priority,
                    brightnessTier: _brightness,
                    networkSignalTier: _signal,
                    cameraTier: _camera,
                    thermalAssumption: _thermal,
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
