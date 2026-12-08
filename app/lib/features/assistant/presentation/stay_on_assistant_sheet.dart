import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/stay_on_tokens.dart';
import '../../../core/widgets/sticker_card.dart';
import '../../../domain/assistant/assistant_models.dart';
import '../../../domain/models/mission_plan.dart';
import '../../../domain/models/provenance.dart';
import '../../../domain/policy/what_if_models.dart';
import '../../../domain/ports/local_language_model_port.dart';
import '../../../domain/ports/safe_action_port.dart';
import '../../settings/presentation/settings_controller.dart';
import '../../shell/application/app_services_provider.dart';
import '../../telemetry/presentation/battery_center_controller.dart';
import '../../telemetry/presentation/battery_center_state.dart';
import '../application/assistant_context_provider.dart';
import '../application/assistant_controller.dart';
import 'assistant_message_cards.dart';

/// Full-height modal chat experience connected to the typed BatteryTwin
/// orchestrator and all allowlisted tools.
class StayOnAssistantSheet extends ConsumerStatefulWidget {
  const StayOnAssistantSheet({super.key, required this.screenContextLabel});

  final String screenContextLabel;

  static Future<void> show(
    BuildContext context, {
    required String sourceRoute,
    required String screenContextLabel,
  }) async {
    final container = ProviderScope.containerOf(context);
    container.read(assistantCurrentRouteProvider.notifier).state = sourceRoute;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder: (_) =>
          StayOnAssistantSheet(screenContextLabel: screenContextLabel),
    );
  }

  @override
  ConsumerState<StayOnAssistantSheet> createState() =>
      _StayOnAssistantSheetState();
}

class _StayOnAssistantSheetState extends ConsumerState<StayOnAssistantSheet> {
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  late final LocalLanguageModelPort _localModelPort;
  late final AssistantController _assistantCtrl;

  static const List<String> _starterPrompts = [
    'Will I make it to my next charge?',
    'Can I stream for 2 hours and keep 15%?',
    'Can I use my mobile for another 2 hours?',
    'Is there a way I can use my present battery for 6 hours?',
    'Plan these activities',
    'What is using battery?',
    'Help me optimize safely',
  ];

  @override
  void initState() {
    super.initState();
    _localModelPort = ref.read(localLanguageModelPortProvider);
    _assistantCtrl = ref.read(assistantControllerProvider.notifier);
  }

  @override
  void dispose() {
    _assistantCtrl.cancelActiveRequest();
    Future<void>.microtask(() {
      if (_assistantCtrl.mounted) {
        _assistantCtrl.clearConversation();
      }
    });
    unawaited(_localModelPort.cancelActive());
    unawaited(_localModelPort.releaseMemory());
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitText([String? overrideText]) async {
    final raw = (overrideText ?? _inputCtrl.text).trim();
    if (raw.isEmpty) return;
    if (overrideText == null) _inputCtrl.clear();
    await ref.read(assistantControllerProvider.notifier).sendMessage(raw);
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
      }
    });
  }

  String _formatClockTime(int epochMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final textTheme = Theme.of(context).textTheme;
    final session = ref.watch(assistantControllerProvider);
    final ctrl = ref.read(assistantControllerProvider.notifier);
    final includeScreen = ref.watch(assistantIncludeScreenContextProvider);
    final battery = ref.watch(batteryCenterControllerProvider);
    final batteryCtrl = ref.read(batteryCenterControllerProvider.notifier);
    final settings = ref.watch(settingsControllerProvider);
    final allowLowBatteryOverride = ref.watch(
      localModelAllowLowBatteryOverrideProvider,
    );
    final modelStatus = ref
        .watch(localModelStatusProvider)
        .maybeWhen(
          data: (v) => v,
          orElse: () => LocalModelStatus.notBundledFallback,
        );
    final guardrailSkipReason = LocalModelGuardrailEvaluator.evaluateSkipReason(
      snapshot: battery.snapshot,
      allowLowBatteryOverride: allowLowBatteryOverride,
    );
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;

    final String activeContextText = includeScreen
        ? 'Context: ${widget.screenContextLabel}'
        : 'Asking without screen context';
    final String modelBadgeText;
    if (settings.assistantLocalModelOptIn && guardrailSkipReason != null) {
      modelBadgeText = 'Deterministic · Guardrail active';
    } else if (settings.assistantLocalModelOptIn &&
        modelStatus.state == LocalModelAvailabilityState.ready) {
      modelBadgeText = 'Offline local model · Ready';
    } else if (modelStatus.state ==
        LocalModelAvailabilityState.unsupportedOnPhone) {
      modelBadgeText = 'Offline · Model unsupported';
    } else {
      modelBadgeText = 'Offline · No LLM installed';
    }

    return AnimatedPadding(
      duration: StayOnTokens.shouldReduceMotion(context)
          ? Duration.zero
          : const Duration(milliseconds: 120),
      padding: EdgeInsets.only(bottom: viewInsetsBottom),
      child: FractionallySizedBox(
        heightFactor: 0.92,
        child: Material(
          color: p.canvasBg,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              // Header strip
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                decoration: BoxDecoration(
                  color: p.cardSurface,
                  border: Border(bottom: BorderSide(color: p.borderStrong)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.auto_awesome_outlined,
                          size: 20,
                          color: p.violetAccent,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Ask Stay On',
                            style: textTheme.titleLarge,
                          ),
                        ),
                        if (session.messages.isNotEmpty)
                          IconButton(
                            tooltip: 'Clear conversation',
                            icon: Icon(
                              Icons.delete_outline,
                              color: p.inkSecondary,
                            ),
                            onPressed: ctrl.clearConversation,
                          ),
                        IconButton(
                          tooltip: 'Close assistant',
                          icon: Icon(Icons.close, color: p.inkPrimary),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: StayOnTokens.space2,
                      runSpacing: StayOnTokens.space1,
                      children: [
                        ActionChip(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          avatar: Icon(
                            includeScreen
                                ? Icons.layers_outlined
                                : Icons.layers_clear_outlined,
                            size: 16,
                          ),
                          label: Text(activeContextText),
                          onPressed: () {
                            ref
                                    .read(
                                      assistantIncludeScreenContextProvider
                                          .notifier,
                                    )
                                    .state =
                                !includeScreen;
                          },
                        ),
                        Chip(
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          avatar: const Icon(
                            Icons.offline_bolt_outlined,
                            size: 16,
                          ),
                          label: Text(modelBadgeText),
                        ),
                      ],
                    ),
                    if (session.messages.isEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        modelStatus.state != LocalModelAvailabilityState.ready
                            ? (guardrailSkipReason ??
                                  'Offline assistant · language model not installed · Ephemeral chat clears when closed.')
                            : 'Ephemeral chat clears automatically when closed.',
                        style: textTheme.bodySmall?.copyWith(
                          color: p.inkSecondary,
                        ),
                      ),
                    ],
                    if (battery.mode == TelemetryMode.replayScenario) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: StayOnTokens.space2,
                        runSpacing: StayOnTokens.space1,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Simulated sample active — not your live phone.',
                            style: textTheme.labelMedium?.copyWith(
                              color: p.berryInk,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          ActionChip(
                            visualDensity: VisualDensity.compact,
                            label: const Text('Use live phone'),
                            onPressed: () => batteryCtrl.setTelemetryMode(
                              TelemetryMode.liveDevice,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),

              // Conversation body or empty starter state
              Expanded(
                child: ClipRect(
                  child: session.messages.isEmpty
                      ? ListView(
                          padding: const EdgeInsets.all(StayOnTokens.space3),
                          children: [
                            StickerCard(
                              isFlat: true,
                              backgroundColor: p.surfaceMuted,
                              padding: const EdgeInsets.all(
                                StayOnTokens.space3,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Ask about your battery or upcoming activities',
                                    style: textTheme.titleMedium,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Stay On checks live sensors locally, models activity plans, and asks before saving or opening Android Settings. Ephemeral chat clears when closed.',
                                    style: textTheme.bodySmall?.copyWith(
                                      color: p.inkSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: StayOnTokens.space2),
                            Text('Try asking:', style: textTheme.labelLarge),
                            const SizedBox(height: StayOnTokens.space2),
                            Wrap(
                              spacing: StayOnTokens.space2,
                              runSpacing: StayOnTokens.space1,
                              children: [
                                for (final prompt in _starterPrompts)
                                  ActionChip(
                                    label: Text(prompt),
                                    backgroundColor: p.cardSurface,
                                    side: BorderSide(color: p.borderStrong),
                                    onPressed: () => _submitText(prompt),
                                  ),
                              ],
                            ),
                          ],
                        )
                      : ListView.builder(
                          controller: _scrollCtrl,
                          padding: const EdgeInsets.all(StayOnTokens.space4),
                          itemCount: session.messages.length,
                          itemBuilder: (context, index) {
                            final msg = session.messages[index];
                            final isLast = index == session.messages.length - 1;
                            return Padding(
                              padding: const EdgeInsets.only(
                                bottom: StayOnTokens.space3,
                              ),
                              child: _AssistantMessageBlock(
                                msg: msg,
                                timeLabel: _formatClockTime(
                                  msg.timestampEpochMs,
                                ),
                                pendingConfirmation: isLast
                                    ? session.pendingConfirmation
                                    : null,
                                onSelectClarification: (chip) async {
                                  await ctrl.selectClarificationChip(chip);
                                  _scrollToBottom();
                                },
                                onRunForecastForDraft:
                                    (plan, {bool saveAfter = false}) async {
                                      await ctrl.runForecastForEditedPlan(
                                        plan,
                                        saveRequestedAfterForecast: saveAfter,
                                      );
                                      _scrollToBottom();
                                    },
                                onSavePlan: (plan) {
                                  ctrl.proposeSavePlan(plan);
                                  _scrollToBottom();
                                },
                                onCompareScenario: (plan, code) async {
                                  await ctrl.runWhatIfComparison(plan, code);
                                  _scrollToBottom();
                                },
                                onResetComparison: () =>
                                    ctrl.resetWhatIfComparison(msg.id),
                                onProposeStayOnSaver: () {
                                  ctrl.proposeStayOnSaverToggle(
                                    !battery.isStayOnSaverOn,
                                  );
                                  _scrollToBottom();
                                },
                                onProposeOpenSettings: (target) {
                                  ctrl.proposeOpenSettings(target);
                                  _scrollToBottom();
                                },
                                onConfirm: () async {
                                  await ctrl.confirmPendingAction();
                                  _scrollToBottom();
                                },
                                onReject: ctrl.rejectPendingAction,
                                onRefreshBattery: () =>
                                    batteryCtrl.refreshNow(),
                                onSwitchToLivePhone: () => batteryCtrl
                                    .setTelemetryMode(TelemetryMode.liveDevice),
                              ),
                            );
                          },
                        ),
                ),
              ),

              if (session.isProcessing)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: p.violetTint,
                    border: Border(top: BorderSide(color: p.borderMuted)),
                  ),
                  child: Row(
                    children: [
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Checking phone data…',
                          style: textTheme.labelLarge,
                        ),
                      ),
                      TextButton(
                        onPressed: ctrl.cancelActiveRequest,
                        child: const Text('Cancel'),
                      ),
                    ],
                  ),
                ),

              // Keyboard-safe bottom composer
              SafeArea(
                top: false,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                  decoration: BoxDecoration(
                    color: p.cardSurface,
                    border: Border(top: BorderSide(color: p.borderStrong)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          label: 'Ask Stay On message input',
                          textField: true,
                          child: TextField(
                            controller: _inputCtrl,
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => _submitText(),
                            minLines: 1,
                            maxLines: 3,
                            decoration: const InputDecoration(
                              hintText: 'Ask about battery or activities…',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        tooltip: 'Send message',
                        constraints: const BoxConstraints(
                          minWidth: StayOnTokens.minTouchTarget,
                          minHeight: StayOnTokens.minTouchTarget,
                        ),
                        onPressed: session.isProcessing
                            ? null
                            : () => _submitText(),
                        icon: const Icon(Icons.send_rounded),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AssistantMessageBlock extends StatelessWidget {
  const _AssistantMessageBlock({
    required this.msg,
    required this.timeLabel,
    required this.pendingConfirmation,
    required this.onSelectClarification,
    required this.onRunForecastForDraft,
    required this.onSavePlan,
    required this.onCompareScenario,
    required this.onResetComparison,
    required this.onProposeStayOnSaver,
    required this.onProposeOpenSettings,
    required this.onConfirm,
    required this.onReject,
    required this.onRefreshBattery,
    required this.onSwitchToLivePhone,
  });

  final AssistantMessage msg;
  final String timeLabel;
  final AssistantToolCallProposal? pendingConfirmation;
  final ValueChanged<AssistantClarificationChip> onSelectClarification;
  final void Function(MissionPlan plan, {bool saveAfter}) onRunForecastForDraft;
  final ValueChanged<MissionPlan> onSavePlan;
  final void Function(MissionPlan? plan, String code) onCompareScenario;
  final VoidCallback onResetComparison;
  final VoidCallback onProposeStayOnSaver;
  final ValueChanged<SettingsTarget> onProposeOpenSettings;
  final VoidCallback onConfirm;
  final VoidCallback onReject;
  final VoidCallback onRefreshBattery;
  final VoidCallback onSwitchToLivePhone;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final textTheme = Theme.of(context).textTheme;
    final isUser = msg.role == AssistantTurnRole.user;

    if (isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 320),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: p.primaryActionBg,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                msg.text,
                style: textTheme.bodyMedium?.copyWith(color: p.onPrimaryAction),
              ),
              const SizedBox(height: 2),
              Text(
                timeLabel,
                style: textTheme.labelSmall?.copyWith(
                  color: p.onPrimaryAction.withValues(alpha: 0.78),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final draftAtt = msg.draftAttachment;
    final forecastAtt = msg.forecastAttachment;
    final whatIf = forecastAtt?.whatIfComparison;

    // Extract optional policy recommendations from tool payloads cleanly.
    List<PolicyRecommendation> planRecs = const [];
    PolicyRecommendation? appRec;
    List<PolicyRecommendation> settingsRecs = const [];
    for (final payload in msg.toolResults) {
      if (payload['recommendations'] is List<PolicyRecommendation>) {
        planRecs = payload['recommendations'] as List<PolicyRecommendation>;
      }
      if (payload['app_recommendation'] is PolicyRecommendation) {
        appRec = payload['app_recommendation'] as PolicyRecommendation;
      }
      if (payload['settings_recommendations'] is List<PolicyRecommendation>) {
        settingsRecs =
            payload['settings_recommendations'] as List<PolicyRecommendation>;
      }
    }

    final hasRecsPayload =
        planRecs.isNotEmpty || appRec != null || settingsRecs.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StickerCard(
          isFlat: true,
          backgroundColor: p.cardSurface,
          padding: const EdgeInsets.all(StayOnTokens.space3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      msg.usedFallback
                          ? 'Stay On (Offline fallback)'
                          : 'Stay On Assistant · $timeLabel',
                      style: textTheme.labelMedium?.copyWith(
                        color: p.inkSecondary,
                      ),
                    ),
                  ),
                  if (msg.provenanceTags.isNotEmpty &&
                      msg.provenanceTags.first == ProvenanceKind.simulated)
                    Text(
                      'Simulated',
                      style: textTheme.labelSmall?.copyWith(
                        color: p.berryInk,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(msg.text, style: textTheme.bodyMedium),
              if (msg.status == AssistantTurnStatus.blockedStale ||
                  msg.status == AssistantTurnStatus.blockedUnavailable) ...[
                const SizedBox(height: StayOnTokens.space2),
                Wrap(
                  spacing: StayOnTokens.space2,
                  children: [
                    ActionChip(
                      label: const Text('Refresh battery check'),
                      onPressed: onRefreshBattery,
                    ),
                    if (msg.replaySwitchSuggested)
                      ActionChip(
                        label: const Text('Use live phone'),
                        onPressed: onSwitchToLivePhone,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (msg.pendingClarification != null) ...[
          const SizedBox(height: StayOnTokens.space2),
          AssistantClarificationCard(
            prompt: msg.pendingClarification!,
            onSelectChip: onSelectClarification,
          ),
        ],
        if (draftAtt != null) ...[
          const SizedBox(height: StayOnTokens.space2),
          AssistantEditableDraftCard(
            initialPlan: draftAtt.plan,
            measuredFreshnessLine: draftAtt.measuredSummary,
            assumptionsLine: draftAtt.assumptionsSummary,
            isSimulated: draftAtt.isReplay,
            onUseLivePhone: onSwitchToLivePhone,
            onRunForecast: (plan) => onRunForecastForDraft(
              plan,
              saveAfter: draftAtt.saveRequestedAfterForecast,
            ),
          ),
        ],
        if (forecastAtt != null && whatIf == null) ...[
          const SizedBox(height: StayOnTokens.space2),
          AssistantEditableDraftCard(
            initialPlan: forecastAtt.plan,
            isSimulated: forecastAtt.forecast.isSimulated,
            onUseLivePhone: onSwitchToLivePhone,
            onRunForecast: (plan) => onRunForecastForDraft(plan),
          ),
          const SizedBox(height: StayOnTokens.space2),
          AssistantForecastResultCard(
            attachment: forecastAtt,
            onSavePlan: () => onSavePlan(forecastAtt.plan),
            onCompareScenario: (code) =>
                onCompareScenario(forecastAtt.plan, code),
            onReturnToLivePhone: msg.replaySwitchSuggested
                ? onSwitchToLivePhone
                : null,
          ),
        ],
        if (whatIf != null) ...[
          const SizedBox(height: StayOnTokens.space2),
          AssistantWhatIfComparisonCard(
            scenario: whatIf,
            onReset: onResetComparison,
          ),
        ],
        if (hasRecsPayload) ...[
          const SizedBox(height: StayOnTokens.space2),
          AssistantRecommendationsCard(
            planRecs: planRecs,
            appRec: appRec,
            settingsRecs: settingsRecs,
            onSimulate: (code) => onCompareScenario(forecastAtt?.plan, code),
            onProposeStayOnSaver: onProposeStayOnSaver,
            onProposeOpenSettings: onProposeOpenSettings,
          ),
        ],
        if (pendingConfirmation != null &&
            msg.status == AssistantTurnStatus.awaitingConfirmation) ...[
          const SizedBox(height: StayOnTokens.space2),
          AssistantConfirmationCard(
            proposal: pendingConfirmation!,
            onConfirm: onConfirm,
            onCancel: onReject,
          ),
        ],
      ],
    );
  }
}
