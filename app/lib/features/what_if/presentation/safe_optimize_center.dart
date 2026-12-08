import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/stay_on_tokens.dart';
import '../../../core/widgets/candy_button.dart';
import '../../../core/widgets/provenance_badge.dart';
import '../../../core/widgets/sticker_card.dart';
import '../../../domain/models/mission_plan.dart';
import '../../../domain/models/provenance.dart';
import '../../../domain/ports/safe_action_port.dart';
import '../../settings/presentation/settings_controller.dart';
import '../../telemetry/presentation/battery_center_controller.dart';
import 'what_if_controller.dart';

/// Honest explanation of why Stay On never claims to kill or clean other
/// installed apps, paired with user-selected "keep needed in background" notes.
class SafeOptimizeBoundaryCard extends ConsumerStatefulWidget {
  const SafeOptimizeBoundaryCard({super.key});

  @override
  ConsumerState<SafeOptimizeBoundaryCard> createState() =>
      _SafeOptimizeBoundaryCardState();
}

class _SafeOptimizeBoundaryCardState
    extends ConsumerState<SafeOptimizeBoundaryCard> {
  static const List<String> _neededCategories = [
    'Messaging & Calls',
    'Navigation',
    'Security & Find Device',
    'Accessibility & Health',
    'Work & Calendar',
  ];

  bool _showBoundaryDetails = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final textTheme = Theme.of(context).textTheme;
    final whatIfState = ref.watch(whatIfControllerProvider);
    final whatIfCtrl = ref.read(whatIfControllerProvider.notifier);

    return StickerCard(
      isFlat: true,
      backgroundColor: p.surfaceMuted,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(Icons.shield_outlined, size: 20, color: p.inkPrimary),
              Text('Safe Optimize Boundaries', style: textTheme.titleMedium),
            ],
          ),
          const SizedBox(height: StayOnTokens.space1),
          Text(
            'Tunes only Stay On itself or opens chosen Android Settings — never kills other apps.',
            style: textTheme.bodyMedium?.copyWith(color: p.inkPrimary),
          ),
          const SizedBox(height: StayOnTokens.space2),
          OutlinedButton.icon(
            icon: Icon(
              _showBoundaryDetails ? Icons.expand_less : Icons.help_outline,
              size: 18,
            ),
            label: Text(
              _showBoundaryDetails
                  ? 'Hide Android background explanation'
                  : 'Why Stay On does not stop other apps',
            ),
            onPressed: () {
              setState(() => _showBoundaryDetails = !_showBoundaryDetails);
            },
          ),
          if (_showBoundaryDetails) ...[
            const SizedBox(height: StayOnTokens.space2),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(StayOnTokens.space3),
              decoration: BoxDecoration(
                color: p.cardSurface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.borderMuted),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'On Android 14+, normal apps cannot kill or freeze other apps (killBackgroundProcesses affects only the calling app). Android restarts essential services anyway, and killing cached apps can increase restart drain.',
                    style: textTheme.bodyMedium?.copyWith(color: p.inkPrimary),
                  ),
                  const SizedBox(height: StayOnTokens.space2),
                  Text(
                    'Apps you want to keep active in background (your reminder list before editing Android Settings):',
                    style: textTheme.labelLarge,
                  ),
                  const SizedBox(height: StayOnTokens.space1),
                  Wrap(
                    spacing: StayOnTokens.space1,
                    runSpacing: StayOnTokens.space1,
                    children: [
                      for (final cat in _neededCategories)
                        FilterChip(
                          label: Text(cat),
                          selected: whatIfState.keptBackgroundIntents.contains(
                            cat,
                          ),
                          onSelected: (_) =>
                              whatIfCtrl.toggleKeepBackgroundIntent(cat),
                        ),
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

/// Before/After Preview and Undo for ALL Stay On-owned compute/work controls
/// (`This app` tier): refresh cadence, animations, optional check-ins, and
/// reduced-compute Assistant mode. Never claims whole-phone % savings.
class ThisAppOptimizeBundleCard extends ConsumerWidget {
  const ThisAppOptimizeBundleCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final battery = ref.watch(batteryCenterControllerProvider);
    final settings = ref.watch(settingsControllerProvider);
    final whatIf = ref.watch(whatIfControllerProvider);
    final whatIfCtrl = ref.read(whatIfControllerProvider.notifier);

    final bool refreshSlow = battery.isStayOnSaverOn;
    final bool motionReduced =
        settings.reducedMotion || battery.isStayOnSaverOn;
    final bool bgPaused = !settings.backgroundCheckInOptIn;
    final bool reducedComputeAssistant = !settings.assistantLocalModelOptIn;
    final bool allOptimized =
        refreshSlow && motionReduced && bgPaused && reducedComputeAssistant;

    return StickerCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space1,
            children: [
              ProvenanceBadge.provenance(
                ProvenanceKind.measuredOsApi,
                compact: true,
              ),
              ProvenanceBadge.controlType(
                ControlType.directSelfControl,
                compact: true,
              ),
              Text('Stay On App Controls', style: textTheme.titleLarge),
            ],
          ),
          const SizedBox(height: StayOnTokens.space1),
          Text(
            'Applies only to Stay On\'s own process (zero whole-phone % claims):',
            style: textTheme.bodyMedium,
          ),
          const SizedBox(height: StayOnTokens.space2),
          _BeforeAfterLine(
            label: 'Foreground refresh',
            before: refreshSlow ? '10s (Standard)' : 'Current: 10s',
            after: '60s while Today is open',
            active: refreshSlow,
          ),
          _BeforeAfterLine(
            label: 'Optional animations',
            before: motionReduced ? 'Standard motion' : 'Current: Standard',
            after: 'Reduced motion inside Stay On',
            active: motionReduced,
          ),
          _BeforeAfterLine(
            label: 'Background check-in',
            before: bgPaused ? 'Off' : 'Current: 15m+ scheduled',
            after: 'Paused (zero background wakeups)',
            active: bgPaused,
          ),
          _BeforeAfterLine(
            label: 'Assistant mode',
            before: reducedComputeAssistant
                ? 'Deterministic offline'
                : 'Optional model allowed',
            after: 'Offline deterministic only',
            active: reducedComputeAssistant,
          ),
          const SizedBox(height: StayOnTokens.space2),
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space2,
            children: [
              CandyPrimaryButton(
                label: allOptimized
                    ? 'Stay On optimizations active'
                    : 'Apply Stay On optimizations',
                icon: Icons.energy_savings_leaf_outlined,
                onPressed: allOptimized
                    ? null
                    : whatIfCtrl.applyStayOnOwnOptimizeBundle,
              ),
              if (whatIf.canUndoOwnAppOptimize)
                CandySecondaryButton(
                  label: 'Undo Stay On optimizations',
                  icon: Icons.undo,
                  onPressed: whatIfCtrl.undoStayOnOwnOptimizeBundle,
                ),
              TextButton.icon(
                onPressed: () => context.push('/settings'),
                icon: const Icon(Icons.settings_outlined, size: 18),
                label: const Text('Individual switches in Settings'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Curated user checklist and destination-confirmed Android Settings handoffs
/// (`Android setting you control`) for background app battery pages, Wi-Fi,
/// and offline content preparation.
class CuratedAndroidOptimizeChecklist extends ConsumerStatefulWidget {
  const CuratedAndroidOptimizeChecklist({super.key, required this.plan});

  final MissionPlan plan;

  @override
  ConsumerState<CuratedAndroidOptimizeChecklist> createState() =>
      _CuratedAndroidOptimizeChecklistState();
}

class _CuratedAndroidOptimizeChecklistState
    extends ConsumerState<CuratedAndroidOptimizeChecklist> {
  bool _offlinePrepChecked = false;
  bool _screenTimeoutChecked = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final textTheme = Theme.of(context).textTheme;
    final keptIntents = ref
        .watch(whatIfControllerProvider)
        .keptBackgroundIntents;

    return StickerCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Curated Device & Prep Checklist', style: textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            'Every Android Settings action asks for confirmation before opening and never claims Stay On changed Android on its own.',
            style: textTheme.bodyMedium,
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Pre-download maps, music, or video over Wi-Fi',
              style: textTheme.titleMedium,
            ),
            subtitle: Text(
              'Reduces heavy cellular radio drain during travel without killing background apps.',
              style: textTheme.bodyMedium,
            ),
            value: _offlinePrepChecked,
            onChanged: (v) => setState(() => _offlinePrepChecked = v ?? false),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Keep display timeout concise & auto-brightness reasonable',
              style: textTheme.titleMedium,
            ),
            subtitle: Text(
              'Check outdoors before long sessions.',
              style: textTheme.bodyMedium,
            ),
            value: _screenTimeoutChecked,
            onChanged: (v) =>
                setState(() => _screenTimeoutChecked = v ?? false),
          ),
          const Divider(),
          if (keptIntents.isNotEmpty) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(StayOnTokens.space2),
              decoration: BoxDecoration(
                color: p.emeraldTint,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'Keeping active in background per your choice: ${keptIntents.join(", ")}.',
                style: textTheme.bodyMedium?.copyWith(
                  color: p.inkPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: StayOnTokens.space2),
          ],
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space2,
            children: [
              CandySecondaryButton(
                label: 'Battery Optimization…',
                icon: Icons.open_in_new,
                onPressed: () => _confirmAndOpenTarget(
                  context,
                  target: SettingsTarget.batteryOptimization,
                  destinationTitle: 'Android Battery Optimization Settings',
                  explanation:
                      'Opens Android\'s per-app battery optimization list so you can choose which non-essential apps to restrict manually. Keep needed apps (${keptIntents.isEmpty ? "Messaging, Navigation" : keptIntents.join(", ")}) unrestricted.',
                ),
              ),
              CandySecondaryButton(
                label: 'Network & Wi-Fi…',
                icon: Icons.wifi_outlined,
                onPressed: () => _confirmAndOpenTarget(
                  context,
                  target: SettingsTarget.wifiNetwork,
                  destinationTitle: 'Android Wi-Fi & Network Settings',
                  explanation:
                      'Opens Android Wi-Fi Settings so you can connect to Wi-Fi before heavy downloads or trips. Stay On cannot toggle radios automatically.',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _confirmAndOpenTarget(
    BuildContext context, {
    required SettingsTarget target,
    required String destinationTitle,
    required String explanation,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Open $destinationTitle?'),
        content: Text(explanation),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Open Android Settings'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref
          .read(batteryCenterControllerProvider.notifier)
          .openSystemSettings(target);
    }
  }
}

class _BeforeAfterLine extends StatelessWidget {
  const _BeforeAfterLine({
    required this.label,
    required this.before,
    required this.after,
    required this.active,
  });

  final String label;
  final String before;
  final String after;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            active ? Icons.check_circle_outline : Icons.radio_button_unchecked,
            size: 18,
            color: active ? p.emeraldInk : p.inkSecondary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$label: $before -> $after',
              style: textTheme.bodyMedium?.copyWith(color: p.inkPrimary),
            ),
          ),
        ],
      ),
    );
  }
}
