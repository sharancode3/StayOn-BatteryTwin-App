import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/stay_on_tokens.dart';
import '../../../core/widgets/sticker_card.dart';
import '../../../domain/ports/notification_port.dart';
import '../../../domain/ports/safe_action_port.dart';
import '../../assistant/application/assistant_context_provider.dart';
import '../../assistant/application/assistant_controller.dart';
import '../../assistant/presentation/stay_on_assistant_sheet.dart';
import '../../telemetry/presentation/battery_center_controller.dart';
import 'alerts_controller.dart';

/// Contextual alert card displayed when a user taps a Stay On notification
/// (`Stage 03`). Offers Assistant context preview and requires explicit user
/// confirmation before altering any Stay On or OS setting.
class AlertTapContextBanner extends ConsumerWidget {
  const AlertTapContextBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tap = ref.watch(alertsControllerProvider).pendingTapBanner;
    if (tap == null) return const SizedBox.shrink();

    final p = context.palette;
    final textTheme = Theme.of(context).textTheme;
    final ctrl = ref.read(alertsControllerProvider.notifier);

    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          StayOnTokens.space4,
          StayOnTokens.space2,
          StayOnTokens.space4,
          0,
        ),
        child: StickerCard(
          isFlat: true,
          backgroundColor: p.amberTint,
          padding: const EdgeInsets.all(StayOnTokens.space3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.notifications_active_outlined,
                    size: 20,
                    color: p.inkPrimary,
                  ),
                  const SizedBox(width: StayOnTokens.space2),
                  Expanded(
                    child: Text(
                      tap.title,
                      style: textTheme.titleMedium?.copyWith(
                        color: p.inkPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Dismiss alert banner',
                    constraints: const BoxConstraints(
                      minWidth: StayOnTokens.minTouchTarget,
                      minHeight: StayOnTokens.minTouchTarget,
                    ),
                    onPressed: ctrl.dismissTapBanner,
                    icon: Icon(Icons.close, color: p.inkPrimary),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                tap.contextSummary.isNotEmpty ? tap.contextSummary : tap.body,
                style: textTheme.bodyMedium?.copyWith(color: p.inkPrimary),
              ),
              const SizedBox(height: StayOnTokens.space2),
              Wrap(
                spacing: StayOnTokens.space2,
                runSpacing: StayOnTokens.space1,
                children: [
                  if (tap.offerAssistant)
                    OutlinedButton.icon(
                      icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                      label: const Text('Ask Assistant (with context)'),
                      onPressed: () =>
                          _openAssistantWithAlertContext(context, ref, tap),
                    ),
                  if (tap.suggestedSettingsConfirmation == 'stay_on_saver')
                    FilledButton(
                      onPressed: () => _confirmSaverAction(context, ref),
                      child: const Text('Turn on Stay On Saver…'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openAssistantWithAlertContext(
    BuildContext context,
    WidgetRef ref,
    NotificationTapEvent tap,
  ) async {
    ref.read(assistantIncludeScreenContextProvider.notifier).state = true;
    final ctrl = ref.read(assistantControllerProvider.notifier);
    final summary = tap.contextSummary.isNotEmpty
        ? tap.contextSummary
        : tap.body;
    final prompt =
        'Alert "${tap.title}": $summary ${tap.nextActionHint ?? "Help me optimize safely"}';
    unawaited(ctrl.sendMessage(prompt));
    await StayOnAssistantSheet.show(
      context,
      sourceRoute: tap.targetRoute,
      screenContextLabel: 'Alert · ${tap.title}',
    );
  }

  Future<void> _confirmSaverAction(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Turn on Stay On Saver?'),
        content: const Text(
          'This slows Stay On\'s own foreground refresh (10s -> 60s), enables reduced motion, and adds a charging constraint to optional background check-ins. It never modifies Android System Battery Saver or other apps.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: () async {
              Navigator.of(ctx).pop(false);
              await ref
                  .read(batteryCenterControllerProvider.notifier)
                  .openSystemSettings(SettingsTarget.batterySaver);
            },
            child: const Text('Open Android Settings'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Confirm Stay On Saver'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref
          .read(alertsControllerProvider.notifier)
          .confirmStayOnSaverFromAlert();
    }
  }
}
