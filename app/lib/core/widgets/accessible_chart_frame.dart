import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../domain/forecast/forecast_models.dart';
import '../../domain/models/provenance.dart';
import '../theme/stay_on_tokens.dart';
import 'provenance_badge.dart';
import 'sticker_card.dart';

/// Flat, accessible `fl_chart` comparison visualization comparing the
/// Conventional Baseline (dashed slate) against BatteryTwin P50 Base (solid
/// violet) + Low/High uncertainty band + Reserve line, paired with a toggleable
/// numeric data table for screen readers and precision inspection.
class AccessibleChartFrame extends StatelessWidget {
  const AccessibleChartFrame({
    super.key,
    required this.showTable,
    required this.onToggleView,
    required this.emptyExplanation,
    this.forecast,
    this.comparisonForecast,
    this.comparisonLabel = 'Scenario Twin (Simulated)',
    this.compact = false,
    this.showHeader = true,
    this.playEntranceReveal = false,
  });

  final bool showTable;
  final ValueChanged<bool> onToggleView;
  final String emptyExplanation;
  final MissionForecastResult? forecast;
  final MissionForecastResult? comparisonForecast;
  final String comparisonLabel;
  final bool compact;
  final bool showHeader;
  final bool playEntranceReveal;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final hasData = forecast != null && forecast!.trajectory.isNotEmpty;
    final hasComparison =
        hasData &&
        comparisonForecast != null &&
        comparisonForecast!.trajectory.isNotEmpty;
    final provenance = !hasData
        ? ProvenanceKind.unavailable
        : (hasComparison || forecast!.isSimulated
              ? ProvenanceKind.simulated
              : ProvenanceKind.modelEstimate);

    final String spokenChartSummary = hasData
        ? 'Trajectory chart from ${forecast!.startSocPct}% start over ${forecast!.horizonMin} minutes. '
              'Original Twin median ends at ${forecast!.baseEndSoc.round()}%, range ${forecast!.lowEndSoc.round()}% to ${forecast!.highEndSoc.round()}%. '
              '${hasComparison ? "Simulated Scenario median ends at ${comparisonForecast!.baseEndSoc.round()}%, range ${comparisonForecast!.lowEndSoc.round()}% to ${comparisonForecast!.highEndSoc.round()}%. " : ""}'
              'Target reserve is ${forecast!.reserveSocPct}%.'
        : emptyExplanation;

    return StickerCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showHeader) ...[
            Wrap(
              spacing: StayOnTokens.space2,
              runSpacing: StayOnTokens.space2,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(
                  spacing: StayOnTokens.space2,
                  runSpacing: StayOnTokens.space1,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Discharge Trajectory', style: textTheme.titleMedium),
                    ProvenanceBadge.provenance(provenance, compact: true),
                  ],
                ),
                _ModeToggle(showTable: showTable, onChanged: onToggleView),
              ],
            ),
            const SizedBox(height: StayOnTokens.space3),
          ] else ...[
            Wrap(
              spacing: StayOnTokens.space2,
              runSpacing: StayOnTokens.space1,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Timeline trajectory', style: textTheme.labelLarge),
                _ModeToggle(showTable: showTable, onChanged: onToggleView),
              ],
            ),
            const SizedBox(height: StayOnTokens.space2),
          ],
          if (!hasData && !showTable)
            _EmptyChartCanvas(explanation: emptyExplanation)
          else if (!hasData && showTable)
            _EmptyForecastTable(explanation: emptyExplanation)
          else if (showTable)
            _PopulatedForecastTable(
              forecast: forecast!,
              comparisonForecast: comparisonForecast,
            )
          else
            Semantics(
              label: spokenChartSummary,
              child: ExcludeSemantics(
                child: _OneShotTrajectoryReveal(
                  revealKey: forecast!.runId,
                  enabled: playEntranceReveal,
                  child: _FlatTwinComparisonChart(
                    forecast: forecast!,
                    comparisonForecast: comparisonForecast,
                    compact: compact,
                  ),
                ),
              ),
            ),
          const SizedBox(height: StayOnTokens.space3),
          Wrap(
            spacing: StayOnTokens.space4,
            runSpacing: StayOnTokens.space2,
            children: [
              _LegendItem(
                color: context.palette.inkSecondary,
                label: hasData && forecast!.baselineProjection.isAvailable
                    ? 'Recent-rate guess (dashed grey)'
                    : 'Recent-rate guess (unavailable)',
              ),
              _LegendItem(
                color: context.palette.violetAccent,
                label: hasComparison
                    ? 'Original plan median (solid line)'
                    : 'Plan median (solid line)',
              ),
              if (hasComparison)
                _LegendItem(
                  color: context.palette.emeraldInk,
                  label: comparisonLabel,
                ),
              _LegendItem(
                color: context.palette.violetTint,
                label: 'Expected range (shaded band)',
              ),
              _LegendItem(
                color: context.palette.berryInk,
                label: hasData
                    ? 'Reserve target (${forecast!.reserveSocPct}% dotted)'
                    : 'Reserve target (dotted)',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FlatTwinComparisonChart extends StatelessWidget {
  const _FlatTwinComparisonChart({
    required this.forecast,
    this.comparisonForecast,
    this.compact = false,
  });

  final MissionForecastResult forecast;
  final MissionForecastResult? comparisonForecast;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final pts = forecast.trajectory;
    final maxX = math.max(1, forecast.horizonMin).toDouble();

    final lowSpots = [
      for (final p in pts) FlSpot(p.minuteOffset.toDouble(), p.lowSocPct),
    ];
    final highSpots = [
      for (final p in pts) FlSpot(p.minuteOffset.toDouble(), p.highSocPct),
    ];
    final baseSpots = [
      for (final p in pts) FlSpot(p.minuteOffset.toDouble(), p.baseSocPct),
    ];
    final baselineSpots = [
      for (final p in pts)
        if (p.baselineSocPct != null)
          FlSpot(p.minuteOffset.toDouble(), p.baselineSocPct!),
    ];

    final List<LineChartBarData> lineBars = [
      // Index 0: Low bound (subtle outline for BetweenBarsData fill)
      LineChartBarData(
        spots: lowSpots,
        isCurved: false,
        color: p.violetAccent.withAlpha(110),
        barWidth: 1.5,
        dotData: const FlDotData(show: false),
      ),
      // Index 1: High bound
      LineChartBarData(
        spots: highSpots,
        isCurved: false,
        color: p.violetAccent.withAlpha(110),
        barWidth: 1.5,
        dotData: const FlDotData(show: false),
      ),
      // Index 2: Plan median (solid 3 dp violet)
      LineChartBarData(
        spots: baseSpots,
        isCurved: false,
        color: p.violetAccent,
        barWidth: 3.0,
        dotData: const FlDotData(show: true),
      ),
      if (baselineSpots.length >= 2)
        LineChartBarData(
          spots: baselineSpots,
          isCurved: false,
          color: p.inkSecondary,
          barWidth: 2.5,
          dashArray: const [6, 4],
          dotData: const FlDotData(show: false),
        ),
      if (comparisonForecast != null &&
          comparisonForecast!.trajectory.length >= 2)
        LineChartBarData(
          spots: [
            for (final pt in comparisonForecast!.trajectory)
              FlSpot(pt.minuteOffset.toDouble(), pt.baseSocPct),
          ],
          isCurved: false,
          color: p.emeraldInk,
          barWidth: 3.0,
          dashArray: const [8, 4],
          dotData: const FlDotData(show: true),
        ),
    ];

    final reserveY = forecast.reserveSocPct.toDouble();
    final boundaries = forecast.segmentSummaries
        .where((s) => s.endMin > 0 && s.endMin < forecast.horizonMin)
        .toList();

    return SizedBox(
      height: compact ? 168 : 222,
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.only(top: 8, right: 14, bottom: 4),
        child: LineChart(
          LineChartData(
            minX: 0,
            maxX: maxX,
            minY: 0,
            maxY: 100,
            clipData: const FlClipData.all(),
            gridData: FlGridData(
              show: true,
              drawVerticalLine: false,
              horizontalInterval: 25,
              getDrawingHorizontalLine: (_) =>
                  FlLine(color: p.borderMuted, strokeWidth: 1),
            ),
            borderData: FlBorderData(
              show: true,
              border: Border(
                left: BorderSide(color: p.borderStrong, width: 1.5),
                bottom: BorderSide(color: p.borderStrong, width: 1.5),
              ),
            ),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              rightTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  interval: 25,
                  reservedSize: 38,
                  getTitlesWidget: (val, meta) => Text(
                    '${val.toInt()}%',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: p.inkSecondary,
                      fontFeatures: StayOnTokens.tabularFigures,
                    ),
                  ),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  interval: math.max(15, (maxX / 3).roundToDouble()),
                  reservedSize: 30,
                  getTitlesWidget: (val, meta) => Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '${val.toInt()}m',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: p.inkSecondary,
                        fontFeatures: StayOnTokens.tabularFigures,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            extraLinesData: ExtraLinesData(
              verticalLines: [
                for (final b in boundaries)
                  VerticalLine(
                    x: b.endMin.toDouble(),
                    color: p.inkSecondary.withAlpha(140),
                    strokeWidth: 1.5,
                    dashArray: const [3, 3],
                    label: VerticalLineLabel(
                      show: !compact,
                      alignment: Alignment.topLeft,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: p.inkSecondary,
                        backgroundColor: p.cardSurface,
                      ),
                      labelResolver: (_) => '${b.endMin}m',
                    ),
                  ),
              ],
              horizontalLines: [
                HorizontalLine(
                  y: reserveY,
                  color: p.berryInk,
                  strokeWidth: 2,
                  dashArray: const [4, 4],
                  label: HorizontalLineLabel(
                    show: true,
                    alignment: Alignment.topRight,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: p.berryInk,
                      backgroundColor: p.cardSurface,
                    ),
                    labelResolver: (_) => '${forecast.reserveSocPct}% Reserve',
                  ),
                ),
              ],
            ),
            betweenBarsData: [
              BetweenBarsData(
                fromIndex: 0,
                toIndex: 1,
                color: p.violetAccent.withAlpha(46),
              ),
            ],
            lineBarsData: lineBars,
            lineTouchData: const LineTouchData(enabled: false),
          ),
          duration: Duration.zero,
        ),
      ),
    );
  }
}

/// Reveals the forecast trajectory left-to-right once on the initial arrival
/// of a new forecast run (`420 ms`), collapsing instantaneously under reduced motion.
class _OneShotTrajectoryReveal extends StatefulWidget {
  const _OneShotTrajectoryReveal({
    required this.revealKey,
    required this.enabled,
    required this.child,
  });

  final String revealKey;
  final bool enabled;
  final Widget child;

  @override
  State<_OneShotTrajectoryReveal> createState() =>
      _OneShotTrajectoryRevealState();
}

class _OneShotTrajectoryRevealState extends State<_OneShotTrajectoryReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: StayOnTokens.durationSignature,
      value: widget.enabled ? 0.0 : 1.0,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.enabled || StayOnTokens.shouldReduceMotion(context)) {
      _controller.value = 1.0;
    } else if (_controller.status == AnimationStatus.dismissed) {
      _controller.forward();
    }
  }

  @override
  void didUpdateWidget(covariant _OneShotTrajectoryReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.revealKey != oldWidget.revealKey ||
        (widget.enabled && !oldWidget.enabled)) {
      if (widget.enabled && !StayOnTokens.shouldReduceMotion(context)) {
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
    if (!widget.enabled || StayOnTokens.shouldReduceMotion(context)) {
      return widget.child;
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = StayOnTokens.curveEmphasized.transform(_controller.value);
        if (t >= 1.0) return child!;
        return Opacity(
          opacity: (0.25 + 0.75 * t).clamp(0.0, 1.0),
          child: ClipRect(
            child: Align(
              alignment: Alignment.centerLeft,
              widthFactor: (0.12 + 0.88 * t).clamp(0.12, 1.0),
              child: child,
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}

class _PopulatedForecastTable extends StatelessWidget {
  const _PopulatedForecastTable({
    required this.forecast,
    this.comparisonForecast,
  });

  final MissionForecastResult forecast;
  final MissionForecastResult? comparisonForecast;

  @override
  Widget build(BuildContext context) {
    final compPts = comparisonForecast?.trajectory;
    final compByMin = <int, ForecastPoint>{
      if (compPts != null)
        for (final p in compPts) p.minuteOffset: p,
    };
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: context.palette.canvasBg,
        borderRadius: BorderRadius.circular(StayOnTokens.radiusChip),
        border: Border.all(color: context.palette.borderMuted, width: 1.5),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowHeight: 40,
          dataRowMinHeight: 40,
          dataRowMaxHeight: 48,
          columns: [
            const DataColumn(label: Text('Time')),
            if (forecast.segmentSummaries.isNotEmpty)
              const DataColumn(label: Text('Activity')),
            const DataColumn(label: Text('Baseline')),
            const DataColumn(label: Text('Orig Low–High')),
            const DataColumn(label: Text('Orig Base')),
            if (compPts != null)
              const DataColumn(label: Text('Scenario [Sim]')),
          ],
          rows: [
            for (final pt in forecast.trajectory)
              DataRow(
                cells: [
                  DataCell(Text('${pt.minuteOffset}m')),
                  if (forecast.segmentSummaries.isNotEmpty)
                    DataCell(
                      Text(
                        _boundaryLabelAtMinute(
                          pt.minuteOffset,
                          forecast.segmentSummaries,
                        ),
                      ),
                    ),
                  DataCell(
                    Text(
                      pt.baselineSocPct != null
                          ? '${pt.baselineSocPct!.toStringAsFixed(0)}%'
                          : '--',
                    ),
                  ),
                  DataCell(
                    Text(
                      '${pt.lowSocPct.toStringAsFixed(0)}–${pt.highSocPct.toStringAsFixed(0)}%',
                    ),
                  ),
                  DataCell(Text('${pt.baseSocPct.toStringAsFixed(0)}%')),
                  if (compPts != null)
                    DataCell(
                      Text(
                        compByMin[pt.minuteOffset] != null
                            ? '${compByMin[pt.minuteOffset]!.baseSocPct.toStringAsFixed(0)}%'
                            : '--',
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  static String _boundaryLabelAtMinute(
    int minute,
    List<SegmentTimelineSummary> summaries,
  ) {
    if (minute == 0) return 'Start';
    final match = summaries.where((s) => s.endMin == minute).firstOrNull;
    if (match != null) return 'End ${match.displayLabel}';
    final active = summaries
        .where((s) => minute > s.startMin && minute <= s.endMin)
        .firstOrNull;
    return active?.displayLabel ?? 'Segment';
  }
}

class _ModeToggle extends StatelessWidget {
  const _ModeToggle({required this.showTable, required this.onChanged});

  final bool showTable;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: StayOnTokens.space1,
      runSpacing: StayOnTokens.space1,
      children: [
        _ToggleChip(
          label: 'Chart',
          icon: Icons.show_chart,
          selected: !showTable,
          onTap: () => onChanged(false),
        ),
        _ToggleChip(
          label: 'Table',
          icon: Icons.table_rows_outlined,
          selected: showTable,
          onTap: () => onChanged(true),
        ),
      ],
    );
  }
}

class _ToggleChip extends StatelessWidget {
  const _ToggleChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Show forecast as $label',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(StayOnTokens.radiusPill),
        child: Container(
          constraints: const BoxConstraints(
            minWidth: StayOnTokens.minTouchTarget,
            minHeight: StayOnTokens.minTouchTarget,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: StayOnTokens.space3,
            vertical: StayOnTokens.space2,
          ),
          decoration: BoxDecoration(
            color: selected ? p.violetTint : p.cardSurface,
            borderRadius: BorderRadius.circular(StayOnTokens.radiusPill),
            border: Border.all(color: p.borderStrong, width: 1.5),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? p.violetAccent : p.inkPrimary,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: selected ? p.violetAccent : p.inkPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyChartCanvas extends StatelessWidget {
  const _EmptyChartCanvas({required this.explanation});

  final String explanation;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(StayOnTokens.space4),
      decoration: BoxDecoration(
        color: p.canvasBg,
        borderRadius: BorderRadius.circular(StayOnTokens.radiusChip),
        border: Border.all(color: p.borderMuted, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.timeline, color: p.inkSecondary, size: 20),
              const SizedBox(width: StayOnTokens.space2),
              Expanded(
                child: Text(
                  'No forecast trajectory yet',
                  style: textTheme.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: StayOnTokens.space2),
          Text(
            explanation,
            style: textTheme.bodyMedium?.copyWith(color: p.inkPrimary),
          ),
        ],
      ),
    );
  }
}

class _EmptyForecastTable extends StatelessWidget {
  const _EmptyForecastTable({required this.explanation});

  final String explanation;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: p.canvasBg,
            borderRadius: BorderRadius.circular(StayOnTokens.radiusChip),
            border: Border.all(color: p.borderMuted, width: 1.5),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingRowHeight: 40,
              dataRowMinHeight: 40,
              dataRowMaxHeight: 48,
              columns: const [
                DataColumn(label: Text('Horizon')),
                DataColumn(label: Text('Baseline SOC')),
                DataColumn(label: Text('Twin P50')),
                DataColumn(label: Text('Twin Low–High')),
              ],
              rows: const [
                DataRow(
                  cells: [
                    DataCell(Text('Start')),
                    DataCell(Text('--')),
                    DataCell(Text('--')),
                    DataCell(Text('--')),
                  ],
                ),
                DataRow(
                  cells: [
                    DataCell(Text('Mission end')),
                    DataCell(Text('--')),
                    DataCell(Text('--')),
                    DataCell(Text('--')),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: StayOnTokens.space2),
        Text(explanation, style: textTheme.bodyMedium),
      ],
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: p.borderStrong, width: 1.2),
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
        ),
      ],
    );
  }
}
