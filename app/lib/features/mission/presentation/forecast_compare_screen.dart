import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/formatters/battery_formatters.dart';
import '../../../core/theme/stay_on_tokens.dart';
import '../../../core/widgets/accessible_chart_frame.dart';
import '../../../core/widgets/candy_button.dart';
import '../../../core/widgets/provenance_badge.dart';
import '../../../core/widgets/section_header.dart';
import '../../../core/widgets/status_state_views.dart';
import '../../../core/widgets/sticker_card.dart';
import '../../../domain/forecast/forecast_models.dart';
import '../../../domain/models/provenance.dart';
import '../../shell/presentation/shell_state_providers.dart';
import '../../telemetry/presentation/battery_center_controller.dart';
import '../../telemetry/presentation/battery_center_state.dart';
import 'mission_step_switcher.dart';
import 'mission_twin_controller.dart';

/// S3 — Forecast result & conventional baseline comparison (`WF-06`), Step 2
/// inside the `Plan` destination.
class ForecastCompareScreen extends ConsumerStatefulWidget {
  const ForecastCompareScreen({super.key});

  @override
  ConsumerState<ForecastCompareScreen> createState() =>
      _ForecastCompareScreenState();
}

class _ForecastCompareScreenState extends ConsumerState<ForecastCompareScreen> {
  String? _animatingRunId;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final missionState = ref.watch(missionTwinControllerProvider);
    final controller = ref.read(missionTwinControllerProvider.notifier);
    final batteryState = ref.watch(batteryCenterControllerProvider);
    final showTable = ref.watch(forecastTableViewProvider);
    final forecast = missionState.latestForecast;
    final revealedIds = ref.watch(revealedForecastRunIdsProvider);

    if (forecast != null &&
        !revealedIds.contains(forecast.runId) &&
        _animatingRunId != forecast.runId) {
      final reduceMotion = StayOnTokens.shouldReduceMotion(context);
      _animatingRunId = reduceMotion ? null : forecast.runId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref
            .read(revealedForecastRunIdsProvider.notifier)
            .update((s) => {...s, forecast.runId});
      });
    }
    final bool playOneShotReveal =
        forecast != null && _animatingRunId == forecast.runId;

    final bool isReplay = batteryState.mode == TelemetryMode.replayScenario;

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
            const MissionStepSwitcher(
              activeStep: MissionWorkspaceStep.forecast,
            ),
            if (forecast != null) ...[
              const SizedBox(height: StayOnTokens.space3),
              SectionHeader(
                title: 'Forecast result',
                subtitle:
                    '${missionState.activeDraft.title} • ${BatteryFormatters.formatMinutesShort(missionState.activeDraft.horizonMin)} • Keep ${missionState.activeDraft.reserveSocPct}%',
              ),
            ],
            if (isReplay) ...[
              const SizedBox(height: StayOnTokens.space3),
              StickerCard(
                isFlat: true,
                backgroundColor: context.palette.berryTint,
                child: Row(
                  children: [
                    Icon(
                      Icons.science_outlined,
                      color: context.palette.berryInk,
                    ),
                    const SizedBox(width: StayOnTokens.space2),
                    Expanded(
                      child: Text(
                        'Simulated Sample Trace — modeled example drain, not live battery measurements.',
                        style: textTheme.bodyMedium?.copyWith(
                          color: context.palette.berryInk,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: StayOnTokens.space3),
            if (forecast == null) ...[
              if (missionState.isDirty)
                StatusStateCard(
                  title: 'Plan changed — run forecast to update',
                  message:
                      'You edited this plan after the previous forecast. Run the updated forecast to check your battery reserve.',
                  provenance: ProvenanceKind.unavailable,
                  actionLabel: 'Run updated forecast',
                  onAction: controller.runForecast,
                )
              else
                StickerCard(
                  isFlat: true,
                  backgroundColor: context.palette.canvasBg,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Run a plan first', style: textTheme.titleLarge),
                      const SizedBox(height: StayOnTokens.space1),
                      Text(
                        'Build or pick a plan for ${missionState.activeDraft.title} (${BatteryFormatters.formatMinutesShort(missionState.activeDraft.horizonMin)}), then run a forecast to see whether your battery will reach your next charge.',
                        style: textTheme.bodyMedium,
                      ),
                      const SizedBox(height: StayOnTokens.space3),
                      Wrap(
                        spacing: StayOnTokens.space2,
                        runSpacing: StayOnTokens.space2,
                        children: [
                          CandyPrimaryButton(
                            label: 'Run forecast now',
                            icon: Icons.bolt_outlined,
                            onPressed: controller.runForecast,
                          ),
                          CandySecondaryButton(
                            label: 'Create or update plan',
                            icon: Icons.edit_calendar_outlined,
                            onPressed: () {
                              ref
                                  .read(missionWorkspaceStepProvider.notifier)
                                  .state = MissionWorkspaceStep
                                  .planner;
                              context.go('/plan');
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              if (missionState.isDirty) ...[
                const SizedBox(height: StayOnTokens.space3),
                CandySecondaryButton(
                  label: 'Edit plan',
                  icon: Icons.edit_outlined,
                  isFullWidth: true,
                  onPressed: () {
                    ref.read(missionWorkspaceStepProvider.notifier).state =
                        MissionWorkspaceStep.planner;
                    context.go('/plan');
                  },
                ),
              ],
            ] else ...[
              _VerdictHeroCard(
                forecast: forecast,
                playReveal: playOneShotReveal,
              ),
              const SizedBox(height: StayOnTokens.space3),
              CandyPrimaryButton(
                label: 'Compare improvements',
                icon: Icons.tune_outlined,
                onPressed: () => context.go('/improve'),
              ),
              const SizedBox(height: StayOnTokens.space2),
              Wrap(
                spacing: StayOnTokens.space2,
                runSpacing: StayOnTokens.space2,
                children: [
                  CandySecondaryButton(
                    label: 'Edit plan',
                    icon: Icons.edit_outlined,
                    onPressed: () {
                      ref.read(missionWorkspaceStepProvider.notifier).state =
                          MissionWorkspaceStep.planner;
                      context.go('/plan');
                    },
                  ),
                  CandySecondaryButton(
                    label: missionState.isSavedRun
                        ? 'Saved to History'
                        : (missionState.isSaving
                              ? 'Saving...'
                              : 'Save to History'),
                    icon: Icons.save_outlined,
                    onPressed: missionState.isSaving
                        ? null
                        : () {
                            StayOnTokens.triggerSelectionHaptic(context);
                            controller.saveMissionAndForecast();
                          },
                  ),
                ],
              ),
              if (missionState.transientNotice != null) ...[
                const SizedBox(height: StayOnTokens.space2),
                ActionFeedbackBanner.fromMessage(missionState.transientNotice!),
              ],
              const SizedBox(height: StayOnTokens.space4),
              _WhyForecastCard(forecast: forecast),
              if (forecast.segmentSummaries.isNotEmpty) ...[
                const SizedBox(height: StayOnTokens.space4),
                _SegmentBreakdownCard(summaries: forecast.segmentSummaries),
              ],
              const SizedBox(height: StayOnTokens.space4),
              AccessibleChartFrame(
                forecast: forecast,
                showTable: showTable,
                playEntranceReveal: playOneShotReveal,
                onToggleView: (next) {
                  ref.read(forecastTableViewProvider.notifier).state = next;
                },
                emptyExplanation: 'Comparison curves unavailable.',
              ),
              const SizedBox(height: StayOnTokens.space4),
              _ForecastDetailsAccordion(
                forecast: forecast,
                calibrationSummary: BatteryFormatters.formatCalibrationSummary(
                  batteryState.calibration,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _VerdictHeroCard extends StatelessWidget {
  const _VerdictHeroCard({required this.forecast, required this.playReveal});

  final MissionForecastResult forecast;
  final bool playReveal;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isAlert =
        forecast.riskBand == RiskBand.atRisk ||
        forecast.riskBand == RiskBand.unlikely;

    final String verdictQuestionAnswer = switch (forecast.riskBand) {
      RiskBand.comfortable =>
        'Likely to finish above your ${forecast.reserveSocPct}% reserve',
      RiskBand.tightMargin =>
        'Close call — may dip near your ${forecast.reserveSocPct}% reserve',
      RiskBand.atRisk =>
        'May drop below your ${forecast.reserveSocPct}% reserve',
      RiskBand.unlikely =>
        'Unlikely to keep your ${forecast.reserveSocPct}% reserve',
    };

    final baseline = forecast.baselineProjection;
    final bool hasValidBaseline =
        baseline.isAvailable && baseline.projectedEndSocPct != null;

    return StickerCard(
      isHero: !isAlert,
      isAlert: isAlert,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _SignatureAnimatedVerdictPill(
                riskBand: forecast.riskBand,
                animateOnce: playReveal,
                runId: forecast.runId,
              ),
              ProvenanceBadge.provenance(forecast.provenance, compact: true),
            ],
          ),
          const SizedBox(height: StayOnTokens.space2),
          _OneShotSummaryFocus(
            runId: forecast.runId,
            animateOnce: playReveal,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(verdictQuestionAnswer, style: textTheme.titleLarge),
                const SizedBox(height: StayOnTokens.space1),
                Text(
                  '${forecast.lowEndSoc.round()}% – ${forecast.highEndSoc.round()}%',
                  style: textTheme.displayLarge,
                ),
                const SizedBox(height: 2),
                Text(
                  'Expected ending range · middle ${forecast.baseEndSoc.round()}% (goal ${forecast.reserveSocPct}%)',
                  style: textTheme.bodyMedium?.copyWith(
                    color: context.palette.inkPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: StayOnTokens.space3),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _ComparisonStatTile(
                  title: 'Plan forecast',
                  value: '${forecast.baseEndSoc.round()}%',
                  caption: 'Uses your activity mix',
                ),
              ),
              const SizedBox(width: StayOnTokens.space2),
              Expanded(
                child: _ComparisonStatTile(
                  title: 'Recent-rate guess',
                  value: hasValidBaseline
                      ? '~${baseline.projectedEndSocPct!.round()}%'
                      : 'Unavailable',
                  caption: hasValidBaseline
                      ? 'Repeats ${baseline.ratePctPerHr!.toStringAsFixed(1)}%/hr rate'
                      : 'Needs steady history',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ComparisonStatTile extends StatelessWidget {
  const _ComparisonStatTile({
    required this.title,
    required this.value,
    required this.caption,
  });

  final String title;
  final String value;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(StayOnTokens.space2),
      decoration: BoxDecoration(
        color: context.palette.cardSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.palette.borderMuted),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: textTheme.labelMedium),
          const SizedBox(height: 2),
          Text(
            value,
            style: textTheme.titleLarge?.copyWith(
              fontFeatures: StayOnTokens.tabularFigures,
            ),
          ),
          const SizedBox(height: 2),
          Text(caption, style: textTheme.bodySmall),
        ],
      ),
    );
  }
}

/// Signature UI animation (`06-ui-ux-spec.md` §2.2): gentle 320 ms pop strictly
/// once per newly revealed forecast runId, collapsed under reduced motion.
class _SignatureAnimatedVerdictPill extends StatefulWidget {
  const _SignatureAnimatedVerdictPill({
    required this.riskBand,
    required this.animateOnce,
    required this.runId,
  });

  final RiskBand riskBand;
  final bool animateOnce;
  final String runId;

  @override
  State<_SignatureAnimatedVerdictPill> createState() =>
      _SignatureAnimatedVerdictPillState();
}

class _SignatureAnimatedVerdictPillState
    extends State<_SignatureAnimatedVerdictPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
      value: widget.animateOnce ? 0.0 : 1.0,
    );
    _scale = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.90, end: 1.04), weight: 65),
      TweenSequenceItem(tween: Tween(begin: 1.04, end: 1.00), weight: 35),
    ]).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOut));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.animateOnce || StayOnTokens.shouldReduceMotion(context)) {
      _anim.value = 1.0;
    } else if (_anim.status == AnimationStatus.dismissed) {
      _anim.forward();
    }
  }

  @override
  void didUpdateWidget(covariant _SignatureAnimatedVerdictPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.runId != oldWidget.runId) {
      if (widget.animateOnce && !StayOnTokens.shouldReduceMotion(context)) {
        _anim.forward(from: 0.0);
      } else {
        _anim.value = 1.0;
      }
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.animateOnce || StayOnTokens.shouldReduceMotion(context)) {
      return ProvenanceBadge.risk(widget.riskBand);
    }
    return ScaleTransition(
      scale: _scale,
      child: ProvenanceBadge.risk(widget.riskBand),
    );
  }
}

/// Moves the forecast range & reserve focus smoothly into view once per run.
class _OneShotSummaryFocus extends StatefulWidget {
  const _OneShotSummaryFocus({
    required this.runId,
    required this.animateOnce,
    required this.child,
  });

  final String runId;
  final bool animateOnce;
  final Widget child;

  @override
  State<_OneShotSummaryFocus> createState() => _OneShotSummaryFocusState();
}

class _OneShotSummaryFocusState extends State<_OneShotSummaryFocus>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: StayOnTokens.durationSignature,
      value: widget.animateOnce ? 0.0 : 1.0,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.animateOnce || StayOnTokens.shouldReduceMotion(context)) {
      _controller.value = 1.0;
    } else if (_controller.status == AnimationStatus.dismissed) {
      _controller.forward();
    }
  }

  @override
  void didUpdateWidget(covariant _OneShotSummaryFocus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.runId != oldWidget.runId) {
      if (widget.animateOnce && !StayOnTokens.shouldReduceMotion(context)) {
        _controller.forward(from: 0.0);
      } else {
        _controller.value = 1.0;
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.animateOnce || StayOnTokens.shouldReduceMotion(context)) {
      return widget.child;
    }
    final curved = CurvedAnimation(
      parent: _controller,
      curve: StayOnTokens.curveEmphasized,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.08),
          end: Offset.zero,
        ).animate(curved),
        child: widget.child,
      ),
    );
  }
}

class _SegmentBreakdownCard extends StatelessWidget {
  const _SegmentBreakdownCard({required this.summaries});

  final List<SegmentTimelineSummary> summaries;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return StickerCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Modeled Activity Timeline', style: textTheme.titleMedium),
              ProvenanceBadge.provenance(
                ProvenanceKind.modelEstimate,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Ordered end-to-end estimate across your activities and any standby padding (generic categories only, not per-app watt-hours).',
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: StayOnTokens.space2),
          for (final seg in summaries) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: StayOnTokens.space2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 68,
                    child: Text(
                      '${seg.startMin}–${seg.endMin}m',
                      style: textTheme.labelMedium?.copyWith(
                        fontFeatures: StayOnTokens.tabularFigures,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      seg.isStandbyPadding
                          ? '${seg.displayLabel} (${seg.durationMin}m screen off)'
                          : '${seg.displayLabel} · ${seg.networkSignalTier.label} · ${seg.brightnessTier.label} screen',
                      style: textTheme.bodyMedium,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '~${seg.modeledDeltaSocPct.toStringAsFixed(1)}%',
                    style: textTheme.labelLarge?.copyWith(
                      fontFeatures: StayOnTokens.tabularFigures,
                    ),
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

class _WhyForecastCard extends StatelessWidget {
  const _WhyForecastCard({required this.forecast});

  final MissionForecastResult forecast;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final shares = forecast.subsystemBreakdown.shares.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final baselineAvailable = forecast.baselineProjection.isAvailable;

    return StickerCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Why this forecast?', style: textTheme.titleMedium),
              ProvenanceBadge.provenance(forecast.provenance, compact: true),
            ],
          ),
          const SizedBox(height: StayOnTokens.space2),
          Text(
            baselineAvailable
                ? forecast.divergenceExplanation
                : 'Recent-rate baseline unavailable (${forecast.baselineProjection.reason ?? "needs steady drain data"}), so this range reflects your planned activities.',
            style: textTheme.bodyMedium?.copyWith(
              color: context.palette.inkPrimary,
            ),
          ),
          const Divider(height: StayOnTokens.space3),
          Text(
            'Main energy drivers in your plan',
            style: textTheme.titleMedium,
          ),
          const SizedBox(height: StayOnTokens.space2),
          for (final entry in shares)
            if (entry.value > 0.005) ...[
              _DriverShareBar(
                label: _subsystemLabel(entry.key),
                share: entry.value,
              ),
              const SizedBox(height: StayOnTokens.space2),
            ],
        ],
      ),
    );
  }

  String _subsystemLabel(String key) {
    return switch (key) {
      'camera' => 'Camera & Video',
      'display' => 'Screen & Brightness',
      'network' => 'Cellular / Wi-Fi Signal',
      'cpu' => 'Apps & Processing',
      'location' => 'GPS Navigation',
      _ => 'Background Standby',
    };
  }
}

class _DriverShareBar extends StatelessWidget {
  const _DriverShareBar({required this.label, required this.share});

  final String label;
  final double share;

  @override
  Widget build(BuildContext context) {
    final pct = (share * 100).round();
    return Semantics(
      label: '$label: $pct percent of modeled plan drain',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: context.palette.inkPrimary,
                  ),
                ),
              ),
              Text(
                '$pct%',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontFeatures: StayOnTokens.tabularFigures,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: share.clamp(0.0, 1.0),
              minHeight: 8,
              backgroundColor: context.palette.surfaceMuted,
              valueColor: AlwaysStoppedAnimation<Color>(
                context.palette.violetAccent,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ForecastDetailsAccordion extends StatelessWidget {
  const _ForecastDetailsAccordion({
    required this.forecast,
    required this.calibrationSummary,
  });

  final MissionForecastResult forecast;
  final String calibrationSummary;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final baseline = forecast.baselineProjection;

    return StickerCard(
      isFlat: true,
      backgroundColor: context.palette.amberTint,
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
        title: Text('Forecast details', style: textTheme.titleMedium),
        subtitle: Text(
          'Model, calibration, uncertainty drivers, and assumptions',
          style: textTheme.bodySmall,
        ),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Engine: ${forecast.modelVersion} • $calibrationSummary • Seed ${forecast.seed}',
                  style: textTheme.bodyMedium?.copyWith(
                    color: context.palette.inkPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: StayOnTokens.space1),
                Text(
                  'Baseline status: ${baseline.status.dbValue} (${baseline.sampleCount} samples, ${baseline.windowMinutes.round()}m window) • Total spread sigma: ${forecast.sigmaTotal.toStringAsFixed(1)}%',
                  style: textTheme.bodySmall,
                ),
                const SizedBox(height: StayOnTokens.space1),
                Text(
                  'Confidence (${forecast.confidenceBand.label}): ${forecast.confidenceRationale}',
                  style: textTheme.bodySmall,
                ),
                const SizedBox(height: StayOnTokens.space1),
                Text(forecast.dataQualitySummary, style: textTheme.bodySmall),
                const SizedBox(height: StayOnTokens.space2),
                for (final driver in forecast.uncertaintyDrivers)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '• ${driver.label}',
                      style: textTheme.bodyMedium?.copyWith(
                        color: context.palette.inkPrimary,
                      ),
                    ),
                  ),
                for (final assumption in forecast.assumptions)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text('• $assumption', style: textTheme.bodyMedium),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
