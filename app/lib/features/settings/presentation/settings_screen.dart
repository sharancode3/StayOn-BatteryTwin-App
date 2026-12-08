import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/stay_on_tokens.dart';
import '../../../core/widgets/candy_button.dart';
import '../../../core/widgets/provenance_badge.dart';
import '../../../core/widgets/section_header.dart';
import '../../../core/widgets/status_state_views.dart';
import '../../../core/widgets/sticker_card.dart';
import '../../../data/db/schema_sql.dart';
import '../../../domain/models/provenance.dart';
import '../../../domain/ports/evidence_export_port.dart';
import '../../../domain/ports/local_language_model_port.dart';
import '../../alerts/presentation/alert_tap_banner.dart';
import '../../alerts/presentation/alerts_controller.dart';
import '../../alerts/presentation/battery_alerts_section.dart';
import '../../assistant/application/assistant_controller.dart';
import '../../assistant/presentation/ask_stay_on_button.dart';
import '../../evidence/presentation/evidence_summary_provider.dart';
import '../../shell/application/app_services_provider.dart';
import '../../shell/presentation/shell_state_providers.dart';
import '../../telemetry/presentation/battery_center_controller.dart';
import '../../telemetry/presentation/battery_center_state.dart';
import 'settings_controller.dart';

/// Dedicated Stage 02/03 Settings Center (`/settings`):
/// groups Appearance, Battery monitoring, Battery alerts,
/// Stay On Assistant preferences, Safe Optimize boundary, Privacy/Data actions,
/// and About/Permissions in scannable, theme-adaptive sections.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref
          .read(alertsControllerProvider.notifier)
          .refreshPlatformStatus(alsoEvaluate: false),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final textTheme = Theme.of(context).textTheme;
    final settings = ref.watch(settingsControllerProvider);
    final settingsCtrl = ref.read(settingsControllerProvider.notifier);
    final batteryState = ref.watch(batteryCenterControllerProvider);
    final batteryCtrl = ref.read(batteryCenterControllerProvider.notifier);
    final reducedMotionEffective =
        ref.watch(reducedMotionPreferenceProvider) || settings.reducedMotion;
    final summary = ref.watch(evidenceSummaryProvider).valueOrNull;
    final evidenceState = ref.watch(evidenceActionControllerProvider);
    final evidenceCtrl = ref.read(evidenceActionControllerProvider.notifier);

    final bool isReplay = batteryState.mode == TelemetryMode.replayScenario;
    final String foregroundRateLabel = isReplay
        ? 'Paused while viewing demo trace'
        : (batteryState.isStayOnSaverOn
              ? 'Every 60s while app is open (Stay On Saver)'
              : 'Every 10s while app is open (Standard)');

    final bgMeta = batteryState.backgroundMeta;
    final String bgSummary = settings.backgroundCheckInOptIn
        ? (bgMeta != null && bgMeta.isScheduled
              ? 'Enabled (15+ min minimum interval${bgMeta.requiresCharging ? " · charging only" : ""})'
              : 'Enabled in preferences (Android schedules best-effort 15+ min checks)')
        : 'Off — readings run only while Stay On is open';

    final int calWindows = batteryState.calibration?.sampleCountN ?? 0;
    final String? combinedFeedback =
        settings.statusMessage ?? evidenceState.statusMessage;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: p.inkPrimary),
          tooltip: 'Back',
          constraints: const BoxConstraints(
            minWidth: StayOnTokens.minTouchTarget,
            minHeight: StayOnTokens.minTouchTarget,
          ),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/');
            }
          },
        ),
        title: const Text('Settings'),
        actions: const [
          AskStayOnButton(
            sourceRoute: '/settings',
            screenContextLabel: 'Settings',
          ),
          SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            StayOnTokens.space4,
            StayOnTokens.space2,
            StayOnTokens.space4,
            StayOnTokens.space8,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (combinedFeedback != null) ...[
                ActionFeedbackBanner.fromMessage(combinedFeedback),
                const SizedBox(height: StayOnTokens.space4),
              ],
              const AlertTapContextBanner(),
              if (ref.watch(alertsControllerProvider).pendingTapBanner != null)
                const SizedBox(height: StayOnTokens.space4),

              // 1. Appearance
              const SectionHeader(
                title: '1. Appearance',
                subtitle: 'Theme and reduced motion for this device.',
              ),
              const SizedBox(height: StayOnTokens.space2),
              StickerCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Theme', style: textTheme.titleMedium),
                    const SizedBox(height: StayOnTokens.space2),
                    Wrap(
                      spacing: StayOnTokens.space2,
                      runSpacing: StayOnTokens.space2,
                      children: [
                        ChoiceChip(
                          label: const Text('Light'),
                          selected: settings.themeMode == ThemeMode.light,
                          onSelected: (_) =>
                              settingsCtrl.setThemeMode(ThemeMode.light),
                        ),
                        ChoiceChip(
                          label: const Text('System'),
                          selected: settings.themeMode == ThemeMode.system,
                          onSelected: (_) =>
                              settingsCtrl.setThemeMode(ThemeMode.system),
                        ),
                        ChoiceChip(
                          label: const Text('Dark'),
                          selected: settings.themeMode == ThemeMode.dark,
                          onSelected: (_) =>
                              settingsCtrl.setThemeMode(ThemeMode.dark),
                        ),
                      ],
                    ),
                    const Divider(),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'Reduced motion',
                        style: textTheme.titleMedium,
                      ),
                      subtitle: Text(
                        reducedMotionEffective
                            ? 'Minimized transitions ON'
                            : 'Standard transitions (also honors OS setting)',
                        style: textTheme.bodyMedium,
                      ),
                      value: reducedMotionEffective,
                      onChanged: settingsCtrl.setReducedMotion,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: StayOnTokens.space4),

              // 2. Battery monitoring
              SectionHeader(
                title: '2. Battery monitoring',
                subtitle: 'Refresh pace and optional background checks.',
                trailing: _SettingsInfoButton(
                  tooltip: 'About battery monitoring timing',
                  title: 'Battery monitoring bounds',
                  body:
                      'Live polling updates only while Stay On is open (10s standard, 60s in Stay On Saver). Optional background check-ins use Android JobScheduler (>=15 min floor) and Android may delay jobs under Doze.',
                ),
              ),
              const SizedBox(height: StayOnTokens.space2),
              StickerCard(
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
                          Text(
                            'Foreground: $foregroundRateLabel',
                            style: textTheme.titleMedium,
                          ),
                          ProvenanceBadge.controlType(
                            ControlType.directSelfControl,
                            compact: true,
                          ),
                        ],
                      ),
                    ),
                    const Divider(),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'Stay On Saver',
                        style: textTheme.titleMedium,
                      ),
                      subtitle: Text(
                        batteryState.isStayOnSaverOn
                            ? 'ON (this app only): 60s refresh & reduced motion'
                            : 'OFF: 10s foreground refresh while open',
                        style: textTheme.bodyMedium,
                      ),
                      value: batteryState.isStayOnSaverOn,
                      onChanged: (next) =>
                          batteryCtrl.setStayOnSaverEnabled(next),
                    ),
                    const Divider(),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'Opportunistic background check-in',
                        style: textTheme.titleMedium,
                      ),
                      subtitle: Text(bgSummary, style: textTheme.bodyMedium),
                      value: settings.backgroundCheckInOptIn,
                      onChanged: settingsCtrl.setBackgroundCheckInOptIn,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: StayOnTokens.space4),

              // 3. Battery alerts
              const SectionHeader(
                title: '3. Battery alerts',
                subtitle:
                    'Opt-in thresholds, hysteresis, cooldowns, and OS status.',
                trailing: _SettingsInfoButton(
                  tooltip: 'About alert rules & thermal guidance',
                  title: 'Battery alerts & thermal guidance',
                  body:
                      'All alerts start OFF and ask notification permission only when you turn on your first rule. Hysteresis (+4% SOC / -2.0 °C / +3% reserve margin), cooldowns, and quiet hours prevent repeat noise while allowing newly critical levels through.\n\nTemperature guidance (42.0 °C suggested) adapts TRD §3 thermal tiers (Long et al., 2026) on Android BatteryManager pack thermistors — treat it as editable guidance, not a universal hardware danger limit or instant monitor.',
                ),
              ),
              const SizedBox(height: StayOnTokens.space2),
              const BatteryAlertsSection(),
              const SizedBox(height: StayOnTokens.space4),

              // 4. Stay On Assistant
              const SectionHeader(
                title: '4. Stay On Assistant',
                subtitle:
                    'Offline planner status, battery guardrails, and chat scope.',
                trailing: _SettingsInfoButton(
                  tooltip: 'About Stay On Assistant runtime & privacy',
                  title: 'Assistant runtime & privacy',
                  body:
                      'Authoritative estimates always come from the deterministic bt-hybrid-v1.0 model and live OS telemetry — never invented by free-form AI text.\n\nAsk Stay On runs ephemerally in memory and clears when closed without saving transcripts. If an optional on-device language model is ever installed and enabled, low-battery/thermal guardrails skip it at <=15% SOC, Battery Saver, or moderate+ heat (active each launch).',
                ),
              ),
              const SizedBox(height: StayOnTokens.space2),
              Consumer(
                builder: (context, innerRef, _) {
                  final modelStatus = innerRef
                      .watch(localModelStatusProvider)
                      .maybeWhen(
                        data: (v) => v,
                        orElse: () => LocalModelStatus.notBundledFallback,
                      );
                  final allowLowBatteryOverride = innerRef.watch(
                    localModelAllowLowBatteryOverrideProvider,
                  );
                  final guardrailSkipReason =
                      LocalModelGuardrailEvaluator.evaluateSkipReason(
                        snapshot: batteryState.snapshot,
                        allowLowBatteryOverride: allowLowBatteryOverride,
                      );
                  final ramText = modelStatus.totalRamMb != null
                      ? ' · RAM ${(modelStatus.totalRamMb! / 1024).toStringAsFixed(1)} GB (${modelStatus.supportedAbiArm64 ? "arm64-v8a" : "non-arm64"})'
                      : '';
                  final String statusSummary;
                  if (modelStatus.state == LocalModelAvailabilityState.ready) {
                    statusSummary =
                        'Offline language model ready (${modelStatus.modelIdentifier}). Deterministic BatteryTwin checks still validate every tool call.';
                  } else if (modelStatus.state ==
                      LocalModelAvailabilityState.unsupportedOnPhone) {
                    statusSummary =
                        'Offline assistant · language model not supported on this phone; deterministic planner bt-hybrid-v1.0 active offline.';
                  } else {
                    statusSummary =
                        'Offline assistant · language model not installed; deterministic planner bt-hybrid-v1.0 active offline.';
                  }

                  return StickerCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: StayOnTokens.space2,
                          runSpacing: StayOnTokens.space1,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'AI & Model Status',
                              style: textTheme.titleMedium,
                            ),
                            ProvenanceBadge.provenance(
                              ProvenanceKind.modelEstimate,
                              compact: true,
                            ),
                            Chip(
                              visualDensity: VisualDensity.compact,
                              label: Text(modelStatus.state.label),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(statusSummary, style: textTheme.bodyMedium),
                        const SizedBox(height: 4),
                        Text(
                          'Runtime: ${modelStatus.runtimeVersion} · Storage: ${modelStatus.formattedStorage}$ramText',
                          style: textTheme.bodySmall?.copyWith(
                            color: p.inkSecondary,
                          ),
                        ),
                        if (modelStatus.lastError != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            modelStatus.lastError!,
                            style: textTheme.bodySmall?.copyWith(
                              color: p.inkSecondary,
                            ),
                          ),
                        ],
                        if (guardrailSkipReason != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            guardrailSkipReason,
                            style: textTheme.bodySmall?.copyWith(
                              color: p.berryInk,
                            ),
                          ),
                        ],
                        const SizedBox(height: StayOnTokens.space1),
                        Text(
                          'Ephemeral chat: Ask Stay On stays in memory while open and clears on close · Deterministic bt-hybrid-v1.0 math.',
                          style: textTheme.bodySmall?.copyWith(
                            color: p.inkSecondary,
                          ),
                        ),
                        const Divider(),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'Allow optional local language model',
                            style: textTheme.titleMedium,
                          ),
                          subtitle: Text(
                            'Used only when installed & compatible.',
                            style: textTheme.bodyMedium,
                          ),
                          value: settings.assistantLocalModelOptIn,
                          onChanged: settingsCtrl.setAssistantLocalModelOptIn,
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            'Use low-battery & thermal guardrail',
                            style: textTheme.titleMedium,
                          ),
                          subtitle: Text(
                            'Skips optional model at <= 15%, Battery Saver, or heat.',
                            style: textTheme.bodyMedium,
                          ),
                          value: !allowLowBatteryOverride,
                          onChanged: (enforceGuardrail) {
                            innerRef
                                    .read(
                                      localModelAllowLowBatteryOverrideProvider
                                          .notifier,
                                    )
                                    .state =
                                !enforceGuardrail;
                          },
                        ),
                        const Divider(),
                        const SizedBox(height: StayOnTokens.space2),
                        CandySecondaryButton(
                          label: 'Delete installed model files',
                          icon: Icons.folder_delete_outlined,
                          onPressed: () async {
                            final updated = await innerRef
                                .read(localLanguageModelPortProvider)
                                .deleteInstalledModel();
                            innerRef.invalidate(localModelStatusProvider);
                            settingsCtrl.setStatusMessage(
                              updated.state == LocalModelAvailabilityState.error
                                  ? (updated.lastError ??
                                        'Could not delete model files.')
                                  : 'Removed any local model files on device (${updated.formattedStorage} remaining); offline assistant remains ready.',
                            );
                          },
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: StayOnTokens.space4),

              // 5. Optimize
              const SectionHeader(
                title: '5. Optimize',
                subtitle:
                    'Plan tradeoffs and safe device actions live on Improve.',
              ),
              const SizedBox(height: StayOnTokens.space2),
              CandySecondaryButton(
                label: 'Open Improve & Safe Actions',
                icon: Icons.tune_outlined,
                onPressed: () => context.go('/improve'),
              ),
              const SizedBox(height: StayOnTokens.space4),

              // 6. Privacy and data
              const SectionHeader(
                title: '6. Privacy and data',
                subtitle:
                    'Local storage, sanitized exports, and full data wipe.',
                trailing: _SettingsInfoButton(
                  tooltip: 'About local storage & data wipe',
                  title: 'Local privacy & clear-data scope',
                  body:
                      'Observations, plans, forecasts, and calibration remain on this phone inside private SQLite with Android cloud backups disabled and a 30-day rolling prune. Stay On reads zero accounts, IMEI, GPS, or installed-app inventories.\n\nClear All Local Data wipes SQLite records, preferences, alert state, scheduled check-ins, and local model files; files already saved via Android Share/SAF remain untouched.',
                ),
              ),
              const SizedBox(height: StayOnTokens.space2),
              StickerCard(
                isFlat: true,
                backgroundColor: p.emeraldTint,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Stored only on this phone in SQLite (backups disabled, 30-day rolling prune, zero accounts, IMEI, GPS, or installed-app lists).',
                      style: textTheme.bodyMedium?.copyWith(
                        color: p.inkPrimary,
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
                          onPressed: evidenceState.isBusy
                              ? null
                              : () => evidenceCtrl.exportSanitizedEvidence(
                                  asCsv: false,
                                  mode: ExportMode.saveSaf,
                                ),
                        ),
                        CandySecondaryButton(
                          label: 'Save CSV (SAF)',
                          icon: Icons.table_chart_outlined,
                          onPressed: evidenceState.isBusy
                              ? null
                              : () => evidenceCtrl.exportSanitizedEvidence(
                                  asCsv: true,
                                  mode: ExportMode.saveSaf,
                                ),
                        ),
                        CandySecondaryButton(
                          label: 'Share JSON',
                          icon: Icons.share_outlined,
                          onPressed: evidenceState.isBusy
                              ? null
                              : () => evidenceCtrl.exportSanitizedEvidence(
                                  asCsv: false,
                                  mode: ExportMode.share,
                                ),
                        ),
                        CandySecondaryButton(
                          label: 'Prune >30d Samples',
                          icon: Icons.cleaning_services_outlined,
                          onPressed: evidenceState.isBusy
                              ? null
                              : evidenceCtrl.runRetentionPrune,
                        ),
                      ],
                    ),
                    const SizedBox(height: StayOnTokens.space3),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.berryInk,
                          side: BorderSide(color: p.berryInk, width: 2),
                          minimumSize: const Size(
                            StayOnTokens.minTouchTarget,
                            StayOnTokens.minTouchTarget,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              StayOnTokens.radiusCard,
                            ),
                          ),
                        ),
                        onPressed: evidenceState.isBusy
                            ? null
                            : () => _confirmClearAll(context, ref),
                        icon: const Icon(Icons.delete_forever_outlined),
                        label: const Text('Clear All Local Data'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: StayOnTokens.space4),

              // 7. About and permissions
              SectionHeader(
                title: '7. About and permissions',
                subtitle: 'Version, declared access, and limits.',
                trailing: _SettingsInfoButton(
                  tooltip: 'About declared Android permissions',
                  title: 'Permissions & Android limits',
                  body:
                      'Stay On declares ACCESS_NETWORK_STATE (Wi-Fi vs Cellular only) and requests POST_NOTIFICATIONS only when you turn on alerts. Zero location, UsageStats, exact alarms, wake locks, or app-killing APIs.',
                ),
              ),
              const SizedBox(height: StayOnTokens.space2),
              StickerCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _AboutRow(
                      label: 'Application',
                      value: 'Stay On — A BatteryTwin · v1.0.0+1',
                    ),
                    const SizedBox(height: 6),
                    _AboutRow(
                      label: 'Energy engine',
                      value: calWindows == 0
                          ? 'bt-hybrid-v1.0 (0 confirmed windows)'
                          : 'bt-hybrid-v1.0 ($calWindows confirmed window(s))',
                    ),
                    const SizedBox(height: 6),
                    _AboutRow(
                      label: 'Database schema',
                      value: summary != null
                          ? 'Local SQLite v${StayOnSchemaSql.currentVersion} (${summary.measuredRuns.length} plan runs saved)'
                          : 'Local SQLite v${StayOnSchemaSql.currentVersion} (offline)',
                    ),
                    const SizedBox(height: StayOnTokens.space3),
                    CandySecondaryButton(
                      label: 'Open History & Technical Evidence',
                      icon: Icons.history_outlined,
                      onPressed: () => context.go('/history'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmClearAll(BuildContext context, WidgetRef ref) async {
    final p = context.palette;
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
            style: FilledButton.styleFrom(
              backgroundColor: p.berryInk,
              foregroundColor: p.cardSurface,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Erase All Data'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref
          .read(evidenceActionControllerProvider.notifier)
          .clearAllLocalData();
    }
  }
}

class _AboutRow extends StatelessWidget {
  const _AboutRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: textTheme.labelMedium),
        const SizedBox(height: 2),
        Text(value, style: textTheme.bodyMedium?.copyWith(color: p.inkPrimary)),
      ],
    );
  }
}

class _SettingsInfoButton extends StatelessWidget {
  const _SettingsInfoButton({
    required this.tooltip,
    required this.title,
    required this.body,
  });

  final String tooltip;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      constraints: const BoxConstraints(
        minWidth: StayOnTokens.minTouchTarget,
        minHeight: StayOnTokens.minTouchTarget,
      ),
      icon: Icon(Icons.info_outline, color: context.palette.inkSecondary),
      onPressed: () {
        showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(title),
            content: Text(body),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Got it'),
              ),
            ],
          ),
        );
      },
    );
  }
}
