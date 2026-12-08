import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/stay_on_tokens.dart';
import '../../../core/widgets/candy_button.dart';
import '../../../core/widgets/status_state_views.dart';
import '../../../core/widgets/sticker_card.dart';
import '../../../domain/alerts/alert_models.dart';
import '../../../domain/alerts/alert_rules_service.dart';
import '../../../domain/ports/notification_port.dart';
import '../../telemetry/presentation/battery_center_controller.dart';
import 'alerts_controller.dart';

/// Scannable Stage 03 Battery Alerts configuration card embedded in
/// `Settings -> 3. Battery alerts`.
class BatteryAlertsSection extends ConsumerWidget {
  const BatteryAlertsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final textTheme = Theme.of(context).textTheme;
    final alerts = ref.watch(alertsControllerProvider);
    final ctrl = ref.read(alertsControllerProvider.notifier);
    final batteryState = ref.watch(batteryCenterControllerProvider);
    final status =
        alerts.platformStatus ?? NotificationPlatformStatus.unavailableHost;

    final String lastBgStr = batteryState.backgroundMeta?.lastRunEpochMs != null
        ? 'Last check-in ${AlertRulesService.formatTimeLabel(batteryState.backgroundMeta!.lastRunEpochMs!)} (${batteryState.backgroundMeta!.runCount} runs · Android delays work)'
        : 'No background check-in recorded yet (Android delays periodic jobs)';

    return StickerCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (alerts.statusMessage != null) ...[
            ActionFeedbackBanner.fromMessage(alerts.statusMessage!),
            const SizedBox(height: StayOnTokens.space3),
          ],
          _PermissionAndChannelBanner(
            status: status,
            onRequestPermission: ctrl.requestPermissionExplicitly,
            onOpenAppSettings: () => ctrl.openNotificationSettings(),
            onOpenChannelSettings: (chId) =>
                ctrl.openNotificationSettings(channelId: chId),
          ),
          const SizedBox(height: StayOnTokens.space3),
          StickerCard(
            isFlat: true,
            backgroundColor: p.surfaceMuted,
            padding: const EdgeInsets.all(StayOnTokens.space3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.schedule_outlined, size: 18, color: p.inkSecondary),
                const SizedBox(width: StayOnTokens.space2),
                Expanded(
                  child: Text(
                    batteryState.isBackgroundCheckInScheduled
                        ? 'Background alerts share your 15+ min schedule. $lastBgStr.'
                        : 'Alerts check only while Stay On is open (or 15+ min check-ins above).',
                    style: textTheme.bodyMedium?.copyWith(color: p.inkPrimary),
                  ),
                ),
              ],
            ),
          ),
          const Divider(),

          // Rule 1: Low battery level
          _RuleHeaderToggle(
            title: 'Low battery level',
            subtitle:
                'At <= ${alerts.settings.lowBatteryThresholdPct}% (resets +${AlertSettings.lowBatteryHysteresisPct}% or on charge).',
            enabled: alerts.settings.lowBatteryEnabled,
            onChanged: (next) =>
                _handleRuleToggle(context, ref, AlertRuleType.lowBattery, next),
          ),
          if (alerts.settings.lowBatteryEnabled) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Threshold: ${alerts.settings.lowBatteryThresholdPct}%',
                    style: textTheme.labelLarge,
                  ),
                ),
                Text(
                  '${AlertSettings.minLowBatteryPct}–${AlertSettings.maxLowBatteryPct}%',
                  style: textTheme.bodyMedium,
                ),
              ],
            ),
            Slider(
              value: alerts.settings.lowBatteryThresholdPct.toDouble(),
              min: AlertSettings.minLowBatteryPct.toDouble(),
              max: AlertSettings.maxLowBatteryPct.toDouble(),
              divisions:
                  AlertSettings.maxLowBatteryPct -
                  AlertSettings.minLowBatteryPct,
              label: '${alerts.settings.lowBatteryThresholdPct}%',
              onChanged: (v) => ctrl.setLowBatteryThreshold(v.round()),
            ),
          ],
          _RuleDetailRow(
            detail: alerts.ruleDetails[AlertRuleType.lowBattery],
            onAck: () => ctrl.acknowledgeRule(AlertRuleType.lowBattery),
            onSnooze: () => ctrl.snoozeRule(
              AlertRuleType.lowBattery,
              const Duration(minutes: 30),
            ),
          ),
          const Divider(),

          // Rule 2: Plan forecast below reserve
          _RuleHeaderToggle(
            title: 'Plan forecast below reserve',
            subtitle: 'Checks live forecast against reserve (off for demos).',
            enabled: alerts.settings.forecastRiskEnabled,
            onChanged: (next) => _handleRuleToggle(
              context,
              ref,
              AlertRuleType.forecastBelowReserve,
              next,
            ),
          ),
          _RuleDetailRow(
            detail: alerts.ruleDetails[AlertRuleType.forecastBelowReserve],
            onAck: () =>
                ctrl.acknowledgeRule(AlertRuleType.forecastBelowReserve),
            onSnooze: () => ctrl.snoozeRule(
              AlertRuleType.forecastBelowReserve,
              const Duration(minutes: 30),
            ),
          ),
          const Divider(),

          // Rule 3: Battery temperature (Android BatteryManager API)
          _RuleHeaderToggle(
            title: 'Battery temperature (Android API)',
            subtitle:
                'Editable guidance (suggested ${AlertSettings.suggestedTemperatureC.toStringAsFixed(1)} °C; Unavailable != safe).',
            enabled: alerts.settings.temperatureEnabled,
            onChanged: (next) => _handleRuleToggle(
              context,
              ref,
              AlertRuleType.batteryTemperature,
              next,
            ),
          ),
          if (alerts.settings.temperatureEnabled) ...[
            const SizedBox(height: StayOnTokens.space1),
            Wrap(
              spacing: StayOnTokens.space2,
              runSpacing: StayOnTokens.space1,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Trigger at:', style: textTheme.labelLarge),
                IconButton.outlined(
                  tooltip: 'Decrease temperature threshold',
                  constraints: const BoxConstraints(
                    minWidth: StayOnTokens.minTouchTarget,
                    minHeight: StayOnTokens.minTouchTarget,
                  ),
                  onPressed:
                      alerts.settings.temperatureThresholdC >
                          AlertSettings.minTemperatureC
                      ? () => ctrl.setTemperatureThreshold(
                          alerts.settings.temperatureThresholdC - 0.5,
                        )
                      : null,
                  icon: const Icon(Icons.remove),
                ),
                Text(
                  '${alerts.settings.temperatureThresholdC.toStringAsFixed(1)} °C',
                  style: textTheme.titleMedium,
                ),
                IconButton.outlined(
                  tooltip: 'Increase temperature threshold',
                  constraints: const BoxConstraints(
                    minWidth: StayOnTokens.minTouchTarget,
                    minHeight: StayOnTokens.minTouchTarget,
                  ),
                  onPressed:
                      alerts.settings.temperatureThresholdC <
                          AlertSettings.maxTemperatureC
                      ? () => ctrl.setTemperatureThreshold(
                          alerts.settings.temperatureThresholdC + 0.5,
                        )
                      : null,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            Text(
              'Resets <= ${(alerts.settings.temperatureThresholdC - AlertSettings.temperatureHysteresisC).toStringAsFixed(1)} °C. Editable guidance (TRD §3 / Long et al., 2026) — not a universal danger boundary or instant safety monitor.',
              style: textTheme.bodyMedium,
            ),
          ],
          _RuleDetailRow(
            detail: alerts.ruleDetails[AlertRuleType.batteryTemperature],
            onAck: () => ctrl.acknowledgeRule(AlertRuleType.batteryTemperature),
            onSnooze: () => ctrl.snoozeRule(
              AlertRuleType.batteryTemperature,
              const Duration(minutes: 30),
            ),
          ),
          const Divider(),

          // Rule 4: Optional high-risk / stale observation reminder
          _RuleHeaderToggle(
            title: 'Stale observation reminder',
            subtitle: 'Reminds when reading is >30m old.',
            enabled: alerts.settings.staleDataEnabled,
            onChanged: (next) =>
                _handleRuleToggle(context, ref, AlertRuleType.staleData, next),
          ),
          _RuleDetailRow(
            detail: alerts.ruleDetails[AlertRuleType.staleData],
            onAck: () => ctrl.acknowledgeRule(AlertRuleType.staleData),
            onSnooze: () => ctrl.snoozeRule(
              AlertRuleType.staleData,
              const Duration(minutes: 30),
            ),
          ),
          const Divider(),

          // Delivery bounds: Cooldown & Quiet hours
          Text('Alert cooldown', style: textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Minimum gap after reset before repeat alerts (critical escalation still notifies).',
            style: textTheme.bodyMedium,
          ),
          const SizedBox(height: StayOnTokens.space2),
          Wrap(
            spacing: StayOnTokens.space2,
            runSpacing: StayOnTokens.space2,
            children: [
              for (final mins in const [15, 30, 60, 120])
                ChoiceChip(
                  label: Text('${mins}m'),
                  selected: alerts.settings.cooldownMinutes == mins,
                  onSelected: (_) => ctrl.setCooldownMinutes(mins),
                ),
            ],
          ),
          const SizedBox(height: StayOnTokens.space2),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Quiet hours', style: textTheme.titleMedium),
            subtitle: Text(
              alerts.settings.quietHoursEnabled
                  ? 'Holds non-critical alerts ${_formatHour(alerts.settings.quietStartHour)}–${_formatHour(alerts.settings.quietEndHour)}.'
                  : 'Off — alerts deliver anytime when triggered.',
              style: textTheme.bodyMedium,
            ),
            value: alerts.settings.quietHoursEnabled,
            onChanged: (next) => ctrl.setQuietHours(enabled: next),
          ),
          if (alerts.settings.quietHoursEnabled)
            Wrap(
              spacing: StayOnTokens.space2,
              runSpacing: StayOnTokens.space1,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Start:', style: textTheme.labelLarge),
                IconButton.outlined(
                  tooltip: 'Earlier quiet start hour',
                  constraints: const BoxConstraints(
                    minWidth: StayOnTokens.minTouchTarget,
                    minHeight: StayOnTokens.minTouchTarget,
                  ),
                  onPressed: () => ctrl.setQuietHours(
                    startHour: (alerts.settings.quietStartHour + 23) % 24,
                  ),
                  icon: const Icon(Icons.chevron_left),
                ),
                Text(
                  _formatHour(alerts.settings.quietStartHour),
                  style: textTheme.titleMedium,
                ),
                IconButton.outlined(
                  tooltip: 'Later quiet start hour',
                  constraints: const BoxConstraints(
                    minWidth: StayOnTokens.minTouchTarget,
                    minHeight: StayOnTokens.minTouchTarget,
                  ),
                  onPressed: () => ctrl.setQuietHours(
                    startHour: (alerts.settings.quietStartHour + 1) % 24,
                  ),
                  icon: const Icon(Icons.chevron_right),
                ),
                Text('End:', style: textTheme.labelLarge),
                IconButton.outlined(
                  tooltip: 'Earlier quiet end hour',
                  constraints: const BoxConstraints(
                    minWidth: StayOnTokens.minTouchTarget,
                    minHeight: StayOnTokens.minTouchTarget,
                  ),
                  onPressed: () => ctrl.setQuietHours(
                    endHour: (alerts.settings.quietEndHour + 23) % 24,
                  ),
                  icon: const Icon(Icons.chevron_left),
                ),
                Text(
                  _formatHour(alerts.settings.quietEndHour),
                  style: textTheme.titleMedium,
                ),
                IconButton.outlined(
                  tooltip: 'Later quiet end hour',
                  constraints: const BoxConstraints(
                    minWidth: StayOnTokens.minTouchTarget,
                    minHeight: StayOnTokens.minTouchTarget,
                  ),
                  onPressed: () => ctrl.setQuietHours(
                    endHour: (alerts.settings.quietEndHour + 1) % 24,
                  ),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          const SizedBox(height: StayOnTokens.space3),
          CandySecondaryButton(
            label: 'Send test alert',
            icon: Icons.notifications_active_outlined,
            onPressed: () {
              StayOnTokens.triggerSelectionHaptic(context);
              ctrl.sendTestNotification();
            },
          ),
        ],
      ),
    );
  }

  static String _formatHour(int hour) =>
      '${hour.toString().padLeft(2, '0')}:00';

  Future<void> _handleRuleToggle(
    BuildContext context,
    WidgetRef ref,
    AlertRuleType rule,
    bool enabled,
  ) async {
    final ctrl = ref.read(alertsControllerProvider.notifier);
    if (!enabled) {
      await ctrl.setRuleEnabled(rule, false);
      return;
    }

    final alerts = ref.read(alertsControllerProvider);
    final status =
        alerts.platformStatus ?? NotificationPlatformStatus.unavailableHost;

    // On Android 13+ (or when runtime permission is still ungranted before enabling
    // the first alert), explain why Stay On wants POST_NOTIFICATIONS first.
    final bool needsPrompt =
        !alerts.settings.hasAnyRuleEnabled &&
        status.runtimePermissionRequired &&
        (status.permissionState == NotificationPermissionState.notRequested ||
            status.permissionState == NotificationPermissionState.denied);

    if (needsPrompt && context.mounted) {
      final decision = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Allow battery alert notifications?'),
          content: const Text(
            'Stay On only notifies you when an opted-in threshold crosses (low battery, plan reserve risk, Android battery temperature, or stale readings).\n\nNo continuous polling or AI runs in the background. If you decline notifications, every in-app screen and status check remains usable.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('cancel'),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('in_app_only'),
              child: const Text('In-app only'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop('allow'),
              child: const Text('Continue'),
            ),
          ],
        ),
      );
      if (decision == null || decision == 'cancel') {
        return;
      }
      if (decision == 'allow') {
        await ctrl.requestPermissionExplicitly();
      }
    }

    await ctrl.setRuleEnabled(rule, true);
  }
}

class _PermissionAndChannelBanner extends StatelessWidget {
  const _PermissionAndChannelBanner({
    required this.status,
    required this.onRequestPermission,
    required this.onOpenAppSettings,
    required this.onOpenChannelSettings,
  });

  final NotificationPlatformStatus status;
  final VoidCallback onRequestPermission;
  final VoidCallback onOpenAppSettings;
  final void Function(String channelId) onOpenChannelSettings;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final textTheme = Theme.of(context).textTheme;
    final blockedChannels = status.channels.where((c) => c.isBlocked).toList();

    final String headline;
    final Color bg;
    if (status.permissionState == NotificationPermissionState.unavailable) {
      headline =
          'OS notification channels unavailable on this host — rules still evaluate in-app.';
      bg = p.surfaceMuted;
    } else if (!status.areNotificationsEnabled &&
        (!status.runtimePermissionRequired ||
            status.permissionState == NotificationPermissionState.granted)) {
      headline =
          'App notifications are turned off in Android Settings. In-app features and alert states remain active.';
      bg = p.amberTint;
    } else if (status.permissionState == NotificationPermissionState.granted) {
      headline = blockedChannels.isEmpty
          ? (status.runtimePermissionRequired
                ? 'Permission granted (Android 13+) · Channels: Battery, Plan risk, Temperature.'
                : 'Notifications active (Android 12 or lower) · Channels: Battery, Plan risk, Temperature.')
          : 'Permission granted, but ${blockedChannels.map((c) => c.name).join(", ")} channel muted in Android Settings.';
      bg = blockedChannels.isEmpty ? p.emeraldTint : p.amberTint;
    } else if (status.permissionState ==
        NotificationPermissionState.notRequested) {
      headline =
          'Notification permission: Not requested yet. Enabling your first alert explains and asks cleanly.';
      bg = p.surfaceMuted;
    } else if (status.permissionState == NotificationPermissionState.denied) {
      headline =
          'Notification permission denied — in-app alerts remain usable.';
      bg = p.amberTint;
    } else {
      headline =
          'Notification permission blocked or revoked in Android Settings — open Notification Settings to allow.';
      bg = p.berryTint;
    }

    return StickerCard(
      isFlat: true,
      backgroundColor: bg,
      padding: const EdgeInsets.all(StayOnTokens.space3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            headline,
            style: textTheme.bodyMedium?.copyWith(
              color: p.inkPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (status.permissionState !=
                  NotificationPermissionState.unavailable &&
              (!status.canPostNotifications || blockedChannels.isNotEmpty)) ...[
            const SizedBox(height: StayOnTokens.space2),
            Wrap(
              spacing: StayOnTokens.space2,
              runSpacing: StayOnTokens.space1,
              children: [
                if (status.runtimePermissionRequired &&
                    (status.permissionState ==
                            NotificationPermissionState.notRequested ||
                        status.permissionState ==
                            NotificationPermissionState.denied))
                  OutlinedButton(
                    onPressed: onRequestPermission,
                    child: const Text('Allow notifications'),
                  ),
                if (!status.areNotificationsEnabled ||
                    status.permissionState ==
                        NotificationPermissionState.permanentlyDenied ||
                    status.permissionState ==
                        NotificationPermissionState.denied)
                  OutlinedButton(
                    onPressed: onOpenAppSettings,
                    child: const Text('Open Notification Settings'),
                  ),
                for (final ch in blockedChannels)
                  OutlinedButton(
                    onPressed: () => onOpenChannelSettings(ch.channelId),
                    child: Text('Unmute ${ch.name}'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _RuleHeaderToggle extends StatelessWidget {
  const _RuleHeaderToggle({
    required this.title,
    required this.subtitle,
    required this.enabled,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title, style: textTheme.titleMedium),
      subtitle: Text(subtitle, style: textTheme.bodyMedium),
      value: enabled,
      onChanged: onChanged,
    );
  }
}

class _RuleDetailRow extends StatelessWidget {
  const _RuleDetailRow({
    required this.detail,
    required this.onAck,
    required this.onSnooze,
  });

  final AlertEvaluationDetail? detail;
  final VoidCallback onAck;
  final VoidCallback onSnooze;

  @override
  Widget build(BuildContext context) {
    final d = detail;
    if (d == null || d.status == AlertRuleStatus.disabled) {
      return const SizedBox.shrink();
    }
    final p = context.palette;
    final textTheme = Theme.of(context).textTheme;
    final Color pillColor = switch (d.status) {
      AlertRuleStatus.triggered => d.isCritical ? p.berryTint : p.amberTint,
      AlertRuleStatus.sensorUnavailable ||
      AlertRuleStatus.staleTelemetry ||
      AlertRuleStatus.permissionBlocked ||
      AlertRuleStatus.channelBlocked => p.amberTint,
      AlertRuleStatus.readyMonitoring => p.emeraldTint,
      _ => p.surfaceMuted,
    };

    return Padding(
      padding: const EdgeInsets.only(top: StayOnTokens.space1),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(
          horizontal: StayOnTokens.space2,
          vertical: StayOnTokens.space2,
        ),
        decoration: BoxDecoration(
          color: pillColor,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              d.summary,
              style: textTheme.bodyMedium?.copyWith(
                color: p.inkPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (d.status == AlertRuleStatus.triggered) ...[
              const SizedBox(height: StayOnTokens.space1),
              Wrap(
                spacing: StayOnTokens.space2,
                runSpacing: StayOnTokens.space1,
                children: [
                  TextButton(
                    onPressed: onAck,
                    child: const Text('Acknowledge'),
                  ),
                  TextButton(
                    onPressed: onSnooze,
                    child: const Text('Snooze 30m'),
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
