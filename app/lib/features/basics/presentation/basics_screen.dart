import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/formatters/battery_formatters.dart';
import '../../../core/theme/stay_on_tokens.dart';
import '../../../core/widgets/candy_button.dart';
import '../../../core/widgets/isometric_mission_hero.dart';
import '../../../core/widgets/provenance_badge.dart';
import '../../../core/widgets/section_header.dart';
import '../../../core/widgets/settings_gear_button.dart';
import '../../../core/widgets/status_state_views.dart';
import '../../../core/widgets/sticker_card.dart';
import '../../../domain/models/calibration_profile.dart';
import '../../../domain/models/device_capability_profile.dart';
import '../../../domain/models/provenance.dart';
import '../../../domain/models/telemetry_snapshot.dart';
import '../../../domain/ports/safe_action_port.dart';
import '../../../domain/replay/deterministic_replay_provider.dart';
import '../../assistant/presentation/ask_stay_on_button.dart';
import '../../mission/presentation/mission_twin_controller.dart';
import '../../shell/presentation/shell_state_providers.dart';
import '../../telemetry/presentation/battery_center_controller.dart';
import '../../telemetry/presentation/battery_center_state.dart';

/// S1 — `Today` screen: answers what the app does, live battery state,
/// automatic Battery & Device Check, and next action cleanly (`WF-01`–`WF-04`).
class BasicsScreen extends ConsumerStatefulWidget {
  const BasicsScreen({super.key});

  @override
  ConsumerState<BasicsScreen> createState() => _BasicsScreenState();
}

class _BasicsScreenState extends ConsumerState<BasicsScreen> {
  final ScrollController _scrollController = ScrollController();
  bool _deviceDetailsExpanded = false;
  bool _demoSectionExpanded = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final state = ref.watch(batteryCenterControllerProvider);
    final controller = ref.read(batteryCenterControllerProvider.notifier);
    final snap = state.snapshot;
    final caps = state.capabilities;
    final bool isReplay = state.mode == TelemetryMode.replayScenario;

    final FreshnessState? freshness = snap?.freshnessState;
    final bool isCharging = snap?.isChargingOrPlugged ?? false;

    final String ageText = snap == null
        ? 'No reading yet'
        : (isReplay
              ? 'Sample scenario snapshot'
              : BatteryFormatters.formatRelativeAge(
                  snap.capturedAtEpochMs,
                  state.lastUpdatedNowEpochMs > 0
                      ? state.lastUpdatedNowEpochMs
                      : snap.capturedAtEpochMs,
                ));

    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(
          StayOnTokens.space4,
          StayOnTokens.space4,
          StayOnTokens.space4,
          StayOnTokens.space8,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _HeaderStrip(
              freshness: freshness,
              isCharging: isCharging,
              isReplay: isReplay,
              onRefresh: controller.refreshNow,
            ),
            if (isReplay) ...[
              const SizedBox(height: StayOnTokens.space3),
              _CompactSimulatedBanner(
                onReturnLive: () =>
                    controller.setTelemetryMode(TelemetryMode.liveDevice),
              ),
            ],
            const SizedBox(height: StayOnTokens.space4),
            _HeroBatteryCard(
              state: state,
              onPlanNext: () {
                ref.read(missionWorkspaceStepProvider.notifier).state =
                    MissionWorkspaceStep.planner;
                context.go('/plan');
              },
            ),
            if (state.errorMessage != null && !isReplay) ...[
              const SizedBox(height: StayOnTokens.space3),
              StatusStateCard(
                title: 'Live telemetry unavailable here',
                message: state.errorMessage!,
                provenance: ProvenanceKind.unavailable,
                actionLabel: 'Open sample scenario (Demo)',
                onAction: () =>
                    controller.setTelemetryMode(TelemetryMode.replayScenario),
              ),
            ],
            const SizedBox(height: StayOnTokens.space4),
            _BatteryDeviceCheckCard(state: state, ageText: ageText),
            const SizedBox(height: StayOnTokens.space4),
            _CollapsibleSectionCard(
              title: 'Device details',
              subtitle:
                  'Voltage, current, sensor support, model version, and Battery Saver controls',
              expanded: _deviceDetailsExpanded,
              onToggle: () {
                setState(() {
                  _deviceDetailsExpanded = !_deviceDetailsExpanded;
                });
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _DeviceMetadataSummary(caps: caps, cal: state.calibration),
                  const SizedBox(height: StayOnTokens.space3),
                  _TelemetryGrid(state: state),
                  const SizedBox(height: StayOnTokens.space4),
                  _BatterySaverBoundaryCard(
                    snap: snap,
                    isStayOnSaverOn: state.isStayOnSaverOn,
                    settingsFeedback: state.settingsFeedbackMessage,
                    onOpenSystemSaver: () => controller.openSystemSettings(
                      SettingsTarget.batterySaver,
                    ),
                    onToggleStayOnSaver: controller.setStayOnSaverEnabled,
                  ),
                  const SizedBox(height: StayOnTokens.space4),
                  _RecentDrainSignalsCard(
                    snap: snap,
                    cues: BatteryFormatters.summarizeDrainCues(
                      snapshot: snap,
                      baseline: state.baseline,
                    ),
                    isReplay: isReplay,
                    onOpenSystemUsage: () => controller.openSystemSettings(
                      SettingsTarget.batterySaver,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: StayOnTokens.space4),
            _CollapsibleSectionCard(
              title: 'Sample scenario (Demo)',
              subtitle: isReplay
                  ? 'Switch simulated demo scenarios or return to your live phone'
                  : 'Explore a simulated 90-minute trip without affecting live phone history',
              expanded: _demoSectionExpanded,
              onToggle: () {
                setState(() {
                  _demoSectionExpanded = !_demoSectionExpanded;
                });
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Sample scenarios use fixed simulated data so you can preview forecasts and tradeoffs anytime without affecting your real phone history or calibration.',
                    style: textTheme.bodyMedium,
                  ),
                  if (isReplay) ...[
                    const SizedBox(height: StayOnTokens.space2),
                    Wrap(
                      spacing: StayOnTokens.space2,
                      runSpacing: StayOnTokens.space1,
                      children: [
                        for (final id
                            in DeterministicReplayProvider.allScenarioIds)
                          ChoiceChip(
                            showCheckmark: false,
                            label: Text(id.title),
                            selected: state.activeReplayScenario == id,
                            onSelected: (_) =>
                                controller.loadReplayScenario(id),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: StayOnTokens.space3),
                  Wrap(
                    spacing: StayOnTokens.space2,
                    runSpacing: StayOnTokens.space2,
                    children: [
                      if (!isReplay)
                        CandySecondaryButton(
                          label: 'Replay Scenario (Simulated)',
                          icon: Icons.science_outlined,
                          onPressed: () {
                            controller.setTelemetryMode(
                              TelemetryMode.replayScenario,
                            );
                            if (_scrollController.hasClients) {
                              _scrollController.jumpTo(0);
                            }
                          },
                        )
                      else
                        CandySecondaryButton(
                          label: 'Return to live phone',
                          icon: Icons.sensors,
                          onPressed: () {
                            controller.setTelemetryMode(
                              TelemetryMode.liveDevice,
                            );
                            if (_scrollController.hasClients) {
                              _scrollController.jumpTo(0);
                            }
                          },
                        ),
                      if (snap != null)
                        CandySecondaryButton(
                          label: 'Quick forecast: 90m Nav + Cam + 4K',
                          icon: Icons.flash_on_outlined,
                          onPressed: () {
                            ref
                                .read(missionTwinControllerProvider.notifier)
                                .selectPreset(ReplayScenarioId.navCamera4k90m);
                            ref
                                .read(missionTwinControllerProvider.notifier)
                                .runForecast();
                            ref
                                    .read(missionWorkspaceStepProvider.notifier)
                                    .state =
                                MissionWorkspaceStep.forecast;
                            context.go('/plan/forecast');
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderStrip extends StatelessWidget {
  const _HeaderStrip({
    required this.freshness,
    required this.isCharging,
    required this.isReplay,
    required this.onRefresh,
  });

  final FreshnessState? freshness;
  final bool isCharging;
  final bool isReplay;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: StayOnTokens.space2,
              runSpacing: StayOnTokens.space1,
              children: [
                Text('Stay On', style: textTheme.headlineMedium),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 2,
                  runSpacing: 2,
                  children: [
                    const AskStayOnButton(
                      sourceRoute: '/',
                      screenContextLabel: 'Today',
                    ),
                    IconButton(
                      onPressed: onRefresh,
                      tooltip: 'Refresh battery check',
                      constraints: const BoxConstraints(
                        minWidth: StayOnTokens.minTouchTarget,
                        minHeight: StayOnTokens.minTouchTarget,
                      ),
                      icon: Icon(
                        Icons.refresh,
                        color: context.palette.inkPrimary,
                      ),
                    ),
                    const SettingsGearButton(),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: StayOnTokens.space1),
          if (isReplay)
            ProvenanceBadge.provenance(ProvenanceKind.simulated, compact: true)
          else
            ProvenanceBadge.freshness(
              freshness,
              isCharging: isCharging,
              compact: true,
            ),
          const SizedBox(height: StayOnTokens.space1),
          Text(
            'Check whether your plans fit before your next charge.',
            style: textTheme.bodyLarge?.copyWith(
              color: context.palette.inkPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactSimulatedBanner extends StatelessWidget {
  const _CompactSimulatedBanner({required this.onReturnLive});

  final VoidCallback onReturnLive;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return StickerCard(
      isFlat: true,
      backgroundColor: context.palette.berryTint,
      padding: const EdgeInsets.symmetric(
        horizontal: StayOnTokens.space3,
        vertical: StayOnTokens.space2,
      ),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          spacing: StayOnTokens.space2,
          runSpacing: StayOnTokens.space1,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ProvenanceBadge.provenance(
                  ProvenanceKind.simulated,
                  compact: true,
                ),
                const SizedBox(width: StayOnTokens.space2),
                Flexible(
                  child: Text(
                    'Demo trace active',
                    style: textTheme.bodyMedium?.copyWith(
                      color: context.palette.berryInk,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            TextButton.icon(
              onPressed: onReturnLive,
              style: TextButton.styleFrom(
                foregroundColor: context.palette.berryInk,
                padding: const EdgeInsets.symmetric(
                  horizontal: StayOnTokens.space2,
                  vertical: 6,
                ),
                minimumSize: const Size(0, StayOnTokens.minTouchTarget),
              ),
              icon: const Icon(Icons.sensors, size: 18),
              label: const Text('Return to live phone'),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroBatteryCard extends StatelessWidget {
  const _HeroBatteryCard({required this.state, required this.onPlanNext});

  final BatteryCenterUiState state;
  final VoidCallback onPlanNext;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final snap = state.snapshot;
    final base = state.baseline;
    final bool hasSnap = snap != null;
    final bool isReplay = state.mode == TelemetryMode.replayScenario;

    final String socText = BatteryFormatters.formatSocDisplay(snap?.socPct);
    final String chargeSubtitle;
    if (!hasSnap) {
      chargeSubtitle = state.isLoading
          ? 'Checking device battery state...'
          : 'Battery state unavailable';
    } else if (snap.isChargingOrPlugged) {
      chargeSubtitle =
          '${snap.chargeState.value?.label ?? "Charging"} · ${snap.plugSource.value?.label ?? "Plugged in"}';
    } else {
      chargeSubtitle =
          '${snap.chargeState.value?.label ?? "Discharging"} · ${snap.plugSource.value?.label ?? "Unplugged"}';
    }

    final String? insightLine;
    if (isReplay) {
      insightLine =
          'Simulated sample loaded — preview how Stay On models an upcoming plan.';
    } else if (!hasSnap) {
      insightLine =
          'Live readings unavailable right now. Build a plan below using defaults.';
    } else if (snap.isChargingOrPlugged) {
      insightLine =
          'Charging now — plan upcoming activities before unplugging.';
    } else if (base != null && base.isAvailable) {
      insightLine =
          'Recent drain estimate: ${BatteryFormatters.formatTteRange(base)} left (changes with active apps).';
    } else {
      insightLine = null;
    }

    final int? socValue = snap?.socPct.isAvailable == true
        ? snap!.socPct.value
        : null;
    final bool isFreshLive =
        snap != null &&
        !isReplay &&
        snap.sourceType == TelemetrySource.liveDevice &&
        snap.freshnessState == FreshnessState.fresh &&
        socValue != null;

    return StickerCard(
      isHero: true,
      semanticLabel:
          '${BatteryFormatters.formatSocSemantics(snap?.socPct)}. $chargeSubtitle.${insightLine != null ? " $insightLine" : ""}',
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
                    _AnimatedSocReadout(
                      socPct: socValue,
                      fallbackText: socText,
                      isFreshLive: isFreshLive,
                    ),
                    const SizedBox(height: StayOnTokens.space1),
                    Text(chargeSubtitle, style: textTheme.titleMedium),
                  ],
                ),
              ),
              const SizedBox(width: StayOnTokens.space3),
              IsometricMissionHero(
                socPct: socValue,
                isFreshLive: isFreshLive,
                isCharging: snap?.isChargingOrPlugged ?? false,
                isSimulated: isReplay,
              ),
            ],
          ),
          if (insightLine != null) ...[
            const SizedBox(height: StayOnTokens.space2),
            Text(
              insightLine,
              style: textTheme.bodyMedium?.copyWith(
                color: context.palette.inkPrimary,
              ),
            ),
          ],
          const SizedBox(height: StayOnTokens.space3),
          CandyPrimaryButton(
            label: 'Plan next activity',
            icon: Icons.route_outlined,
            onPressed: onPlanNext,
          ),
        ],
      ),
    );
  }
}

/// Smoothly counts integer SOC transitions strictly when fresh live `%`
/// changes, snapping immediately when unchanged, stale, simulated, or under
/// reduced motion. Screen readers always read the parent card's target SOC.
class _AnimatedSocReadout extends StatefulWidget {
  const _AnimatedSocReadout({
    required this.socPct,
    required this.fallbackText,
    required this.isFreshLive,
  });

  final int? socPct;
  final String fallbackText;
  final bool isFreshLive;

  @override
  State<_AnimatedSocReadout> createState() => _AnimatedSocReadoutState();
}

class _AnimatedSocReadoutState extends State<_AnimatedSocReadout>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late int? _fromSoc;
  late int? _toSoc;

  @override
  void initState() {
    super.initState();
    _fromSoc = widget.socPct;
    _toSoc = widget.socPct;
    _controller = AnimationController(
      vsync: this,
      duration: StayOnTokens.durationStandard,
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(covariant _AnimatedSocReadout oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.socPct;
    final bool changed =
        next != oldWidget.socPct && next != null && oldWidget.socPct != null;
    final bool canAnimate =
        changed &&
        widget.isFreshLive &&
        !StayOnTokens.shouldReduceMotion(context);

    if (!canAnimate) {
      _fromSoc = next;
      _toSoc = next;
      _controller.value = 1.0;
      return;
    }

    _fromSoc = _renderedSoc ?? oldWidget.socPct;
    _toSoc = next;
    _controller.duration = StayOnTokens.durationStandard;
    _controller.forward(from: 0.0);
  }

  int? get _renderedSoc {
    if (_toSoc == null) return null;
    if (_fromSoc == null || _controller.value >= 1.0) return _toSoc;
    final t = StayOnTokens.curveEmphasized.transform(_controller.value);
    return (_fromSoc! + (_toSoc! - _fromSoc!) * t).round();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final displayLarge = Theme.of(context).textTheme.displayLarge;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final shown = _renderedSoc != null
            ? '$_renderedSoc%'
            : widget.fallbackText;
        return ExcludeSemantics(child: Text(shown, style: displayLarge));
      },
    );
  }
}

class _BatteryDeviceCheckCard extends StatelessWidget {
  const _BatteryDeviceCheckCard({required this.state, required this.ageText});

  final BatteryCenterUiState state;
  final String ageText;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final snap = state.snapshot;
    final cal = state.calibration;
    final int nCal = cal?.sampleCountN ?? 0;

    final String saverText = BatteryFormatters.formatSystemSaverState(
      snap?.isOsPowerSaveMode,
    );

    final ThermalSeverity? thermal = snap?.thermalSeverity.value;
    final double? tempC = snap?.temperatureC.value;
    final bool thermalWarning =
        thermal == ThermalSeverity.moderate ||
        thermal == ThermalSeverity.severe ||
        thermal == ThermalSeverity.critical ||
        (tempC != null && tempC >= 38.0);
    final String? thermalLine;
    if (snap == null) {
      thermalLine = null;
    } else if (thermalWarning) {
      final parts = <String>[
        if (thermal != null && thermal != ThermalSeverity.unavailable)
          thermal.label,
        if (tempC != null) '${tempC.toStringAsFixed(1)} °C',
      ];
      thermalLine = parts.join(' • ');
    } else if (snap.temperatureC.isAvailable) {
      thermalLine =
          '${BatteryFormatters.formatTempDisplay(snap.temperatureC)} · Normal';
    } else {
      thermalLine = 'Unavailable';
    }

    final String learningLine;
    if (state.hasHistoryGap) {
      final gapLabel = BatteryFormatters.formatMinutesShort(
        (state.historyGapMs! / 60000).round().clamp(1, 99999),
      );
      learningLine = 'Gap of $gapLabel skipped in learning';
    } else if (nCal == 0) {
      learningLine =
          'Still learning this phone (early forecasts use starter priors)';
    } else {
      learningLine = 'Calibrated from $nCal confirmed window(s)';
    }

    final String checkTag = state.hasHistoryGap
        ? 'History gap'
        : (state.isFirstRunCheck || nCal == 0 ? 'Still learning' : 'Checked');

    return StickerCard(
      isFlat: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: StayOnTokens.space2,
              runSpacing: StayOnTokens.space1,
              children: [
                Text('Battery & Device Check', style: textTheme.titleMedium),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: StayOnTokens.space2,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: state.hasHistoryGap
                        ? context.palette.amberTint
                        : context.palette.surfaceMuted,
                    borderRadius: BorderRadius.circular(
                      StayOnTokens.radiusPill,
                    ),
                    border: Border.all(
                      color: context.palette.borderStrong,
                      width: 1.5,
                    ),
                  ),
                  child: Text(
                    checkTag,
                    style: textTheme.labelSmall?.copyWith(
                      color: context.palette.inkPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: StayOnTokens.space2),
          _CheckRow(label: 'System Battery Saver', value: saverText),
          if (thermalLine != null)
            _CheckRow(
              label: thermalWarning ? 'Thermal warning' : 'Temperature',
              value: thermalLine,
              highlightWarning: thermalWarning,
            ),
          _CheckRow(label: 'Phone learning · $ageText', value: learningLine),
        ],
      ),
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({
    required this.label,
    required this.value,
    this.highlightWarning = false,
  });

  final String label;
  final String value;
  final bool highlightWarning;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: StayOnTokens.space2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: textTheme.labelMedium?.copyWith(color: p.inkSecondary),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: textTheme.bodyMedium?.copyWith(
              color: highlightWarning ? p.berryInk : p.inkPrimary,
              fontWeight: highlightWarning ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _CollapsibleSectionCard extends StatelessWidget {
  const _CollapsibleSectionCard({
    required this.title,
    required this.subtitle,
    required this.expanded,
    required this.onToggle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final bool expanded;
  final VoidCallback onToggle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return StickerCard(
      isFlat: true,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            button: true,
            expanded: expanded,
            label: '$title. $subtitle',
            child: InkWell(
              onTap: onToggle,
              borderRadius: BorderRadius.circular(StayOnTokens.radiusCard),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: StayOnTokens.minTouchTarget,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(StayOnTokens.space4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: textTheme.titleMedium),
                            const SizedBox(height: 2),
                            Text(subtitle, style: textTheme.bodyMedium),
                          ],
                        ),
                      ),
                      const SizedBox(width: StayOnTokens.space2),
                      Icon(
                        expanded
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        color: context.palette.inkPrimary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (expanded) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(StayOnTokens.space4),
              child: child,
            ),
          ],
        ],
      ),
    );
  }
}

class _DeviceMetadataSummary extends StatelessWidget {
  const _DeviceMetadataSummary({required this.caps, required this.cal});

  final DeviceCapabilityProfile? caps;
  final CalibrationProfile? cal;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final String deviceKey = caps?.coarseDeviceKey ?? 'Unprobed device';
    final String sensorList = caps == null
        ? 'Hardware probe pending'
        : [
            'CAPACITY %',
            if (caps!.supportsChargeCounter) 'CHARGE_COUNTER',
            if (caps!.supportsCurrentNow) 'CURRENT_NOW',
            if (caps!.supportsThermalStatus) 'THERMAL_STATUS',
            if (caps!.supportsEnergyCounter) 'ENERGY_COUNTER',
          ].join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: 'Technical Sensor Snapshot',
          subtitle:
              '$deviceKey • Model ${cal?.modelVersion ?? "bt-hybrid-v1.0"}',
        ),
        const SizedBox(height: StayOnTokens.space2),
        Text(
          'Supported signals: $sensorList',
          style: textTheme.bodyMedium?.copyWith(
            color: context.palette.inkPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          BatteryFormatters.formatCalibrationSummary(cal),
          style: textTheme.bodyMedium,
        ),
      ],
    );
  }
}

class _TelemetryGrid extends StatelessWidget {
  const _TelemetryGrid({required this.state});

  final BatteryCenterUiState state;

  @override
  Widget build(BuildContext context) {
    final snap = state.snapshot;
    final instantPower = state.derivedInstantPowerMw;
    final String fallbackCurrentDisplay =
        BatteryFormatters.formatCurrentMaDisplay(snap?.currentNowUa);
    final bool hasValidCurrentDisplay = fallbackCurrentDisplay != 'Unavailable';

    final bool showInstantPower =
        instantPower != null && instantPower.isAvailable;

    final String currentValue = showInstantPower
        ? BatteryFormatters.formatPowerMwDisplay(instantPower)
        : fallbackCurrentDisplay;
    final ProvenanceKind currentProv = showInstantPower
        ? instantPower.provenance
        : (hasValidCurrentDisplay
              ? (snap?.currentNowUa.provenance ?? ProvenanceKind.unavailable)
              : ProvenanceKind.unavailable);
    final String currentDetail = showInstantPower
        ? fallbackCurrentDisplay
        : (hasValidCurrentDisplay
              ? 'Signed battery current'
              : (snap?.currentNowUa.unavailableReason ??
                    'Unavailable on this device'));

    return LayoutBuilder(
      builder: (context, constraints) {
        final useTwoColumns = constraints.maxWidth >= 320;
        final itemWidth = useTwoColumns
            ? (constraints.maxWidth - StayOnTokens.space3) / 2
            : constraints.maxWidth;

        return Wrap(
          spacing: StayOnTokens.space3,
          runSpacing: StayOnTokens.space3,
          children: [
            SizedBox(
              width: itemWidth,
              child: _MetricTile(
                label: 'Current / Power',
                value: currentValue,
                provenance: currentProv,
                detail: currentDetail,
              ),
            ),
            SizedBox(
              width: itemWidth,
              child: _MetricTile(
                label: 'Voltage',
                value: BatteryFormatters.formatVoltageDisplay(snap?.voltageMv),
                provenance:
                    snap?.voltageMv.provenance ?? ProvenanceKind.unavailable,
                detail:
                    snap?.voltageMv.unavailableReason ??
                    'Pack potential reading',
              ),
            ),
            SizedBox(
              width: itemWidth,
              child: _MetricTile(
                label: 'Pack Temperature',
                value: BatteryFormatters.formatTempDisplay(snap?.temperatureC),
                provenance:
                    snap?.temperatureC.provenance ?? ProvenanceKind.unavailable,
                detail:
                    snap?.temperatureC.unavailableReason ??
                    'Battery thermistor',
              ),
            ),
            SizedBox(
              width: itemWidth,
              child: _MetricTile(
                label: 'Thermal Status',
                value: snap?.thermalSeverity.isAvailable == true
                    ? snap!.thermalSeverity.value!.label
                    : 'Unavailable',
                provenance:
                    snap?.thermalSeverity.provenance ??
                    ProvenanceKind.unavailable,
                detail:
                    snap?.thermalSeverity.unavailableReason ??
                    'OS thermal state',
              ),
            ),
            SizedBox(
              width: itemWidth,
              child: _MetricTile(
                label: 'Charge Counter',
                value: BatteryFormatters.formatChargeCounterMahDisplay(
                  snap?.chargeCounterUah,
                ),
                provenance:
                    snap?.chargeCounterUah.provenance ??
                    ProvenanceKind.unavailable,
                detail:
                    snap?.chargeCounterUah.unavailableReason ??
                    'Fuel-gauge coulomb counter',
              ),
            ),
            SizedBox(
              width: itemWidth,
              child: _MetricTile(
                label: 'Health Category',
                value: snap?.batteryHealthCat.isAvailable == true
                    ? snap!.batteryHealthCat.value!.label
                    : 'Unavailable',
                provenance:
                    snap?.batteryHealthCat.provenance ??
                    ProvenanceKind.unavailable,
                detail: 'Category only (OS omits SOH %)',
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.provenance,
    required this.detail,
  });

  final String label;
  final String value;
  final ProvenanceKind provenance;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return StickerCard(
      isFlat: true,
      padding: const EdgeInsets.all(StayOnTokens.space3),
      semanticLabel: '$label: $value. ${provenance.label}. $detail',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: textTheme.labelMedium),
          const SizedBox(height: StayOnTokens.space2),
          Text(
            value,
            style: textTheme.titleLarge?.copyWith(
              fontFeatures: StayOnTokens.tabularFigures,
            ),
          ),
          const SizedBox(height: StayOnTokens.space2),
          ProvenanceBadge.provenance(provenance, compact: true),
          const SizedBox(height: StayOnTokens.space1),
          Text(detail, style: textTheme.bodyMedium),
        ],
      ),
    );
  }
}

class _BatterySaverBoundaryCard extends StatelessWidget {
  const _BatterySaverBoundaryCard({
    required this.snap,
    required this.isStayOnSaverOn,
    required this.settingsFeedback,
    required this.onOpenSystemSaver,
    required this.onToggleStayOnSaver,
  });

  final TelemetrySnapshot? snap;
  final bool isStayOnSaverOn;
  final String? settingsFeedback;
  final VoidCallback onOpenSystemSaver;
  final ValueChanged<bool> onToggleStayOnSaver;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final saverVal = snap?.isOsPowerSaveMode;
    final bool? osSaver = (saverVal != null && saverVal.isAvailable)
        ? saverVal.value
        : null;
    final String osSaverText = osSaver == null
        ? 'System Battery Saver: Unavailable'
        : (osSaver ? 'System Battery Saver: ON' : 'System Battery Saver: OFF');

    return StickerCard(
      isFlat: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Battery Saver Controls', style: textTheme.titleMedium),
              ProvenanceBadge.provenance(
                saverVal?.provenance ?? ProvenanceKind.unavailable,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: StayOnTokens.space2),
          Text(osSaverText, style: textTheme.titleLarge),
          const SizedBox(height: StayOnTokens.space1),
          Text(
            osSaver == true
                ? 'Android System Battery Saver is active. Stay On observes this state read-only.'
                : 'Android restricts third-party apps from silently toggling System Battery Saver.',
            style: textTheme.bodyMedium?.copyWith(
              color: context.palette.inkPrimary,
            ),
          ),
          if (osSaver != true) ...[
            const SizedBox(height: StayOnTokens.space3),
            CandySecondaryButton(
              label: 'Open Android Battery Saver Settings',
              icon: Icons.open_in_new,
              onPressed: onOpenSystemSaver,
            ),
          ],
          if (settingsFeedback != null) ...[
            const SizedBox(height: StayOnTokens.space2),
            Text(
              settingsFeedback!,
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: context.palette.violetAccent,
              ),
            ),
          ],
          const Divider(height: StayOnTokens.space6),
          ProvenanceBadge.control(ActionTier.directSelfControl, compact: true),
          const SizedBox(height: StayOnTokens.space2),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Stay On Saver (This app only)',
              style: textTheme.titleMedium,
            ),
            subtitle: Text(
              isStayOnSaverOn
                  ? 'Active: 60s foreground refresh and reduced UI animations (background monitoring paused when closed).'
                  : 'Normal: 10s foreground refresh when open (background monitoring paused when closed).',
              style: textTheme.bodyMedium,
            ),
            value: isStayOnSaverOn,
            onChanged: onToggleStayOnSaver,
          ),
        ],
      ),
    );
  }
}

class _RecentDrainSignalsCard extends StatelessWidget {
  const _RecentDrainSignalsCard({
    required this.snap,
    required this.cues,
    required this.isReplay,
    required this.onOpenSystemUsage,
  });

  final TelemetrySnapshot? snap;
  final List<String> cues;
  final bool isReplay;
  final VoidCallback onOpenSystemUsage;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return StickerCard(
      isFlat: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space1,
            children: [
              Text(
                'Signals Associated With Recent Drain',
                style: textTheme.titleMedium,
              ),
              ProvenanceBadge.provenance(
                snap == null
                    ? ProvenanceKind.unavailable
                    : (isReplay
                          ? ProvenanceKind.simulated
                          : ProvenanceKind.observedProxy),
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: StayOnTokens.space2),
          if (cues.isEmpty)
            Text(
              'Not enough recent unplugged readings to summarize drain signals yet.',
              style: textTheme.bodyMedium,
            )
          else
            for (final cue in cues) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: StayOnTokens.space1),
                child: Text(
                  '• $cue',
                  style: textTheme.bodyMedium?.copyWith(
                    color: context.palette.inkPrimary,
                  ),
                ),
              ),
            ],
          const SizedBox(height: StayOnTokens.space2),
          Text(
            'Android limits third-party per-app Watt-hour metering. To check per-app battery use on most phones, open Settings -> Battery -> Battery usage manually (exact path varies by phone maker), or open Battery Saver settings below.',
            style: textTheme.bodyMedium,
          ),
          const SizedBox(height: StayOnTokens.space2),
          CandySecondaryButton(
            label: 'Open Battery Saver settings',
            icon: Icons.open_in_new,
            onPressed: onOpenSystemUsage,
          ),
        ],
      ),
    );
  }
}
