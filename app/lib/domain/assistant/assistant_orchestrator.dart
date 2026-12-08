import 'dart:async';

import '../models/mission_plan.dart';
import '../models/provenance.dart';
import '../models/telemetry_snapshot.dart';
import '../policy/what_if_models.dart';
import 'assistant_activity_parser.dart';
import 'assistant_model_provider.dart';
import 'assistant_models.dart';
import 'assistant_tool_registry.dart';

/// Orchestrates user turns cleanly through:
/// parse -> resolve missing information -> propose tool call -> obtain confirmation
/// -> invoke allowlisted BatteryTwin tool -> validate result -> format answer.
class AssistantOrchestrator {
  AssistantOrchestrator({
    required this.gateway,
    AssistantModelProvider? modelProvider,
    AssistantModelProvider? fallbackModelProvider,
    this.budget = const AssistantBudgetConfig(),
  }) : modelProvider = modelProvider ?? const DeterministicRuleAssistantModel(),
       fallbackModelProvider =
           fallbackModelProvider ?? const DeterministicRuleAssistantModel();

  final AssistantToolGateway gateway;
  final AssistantModelProvider modelProvider;
  final AssistantModelProvider fallbackModelProvider;
  final AssistantBudgetConfig budget;

  int _msgSeq = 0;
  int _auditSeq = 0;

  String _nextMsgId() =>
      'amsg_${DateTime.now().millisecondsSinceEpoch}_${++_msgSeq}';

  String _nextAuditId() =>
      'aaud_${DateTime.now().millisecondsSinceEpoch}_${++_auditSeq}';

  /// Handles a free-text user message under bounded history/timeout/retry rules.
  Future<AssistantSessionState> handleUserMessage({
    required String rawInput,
    required AssistantSessionState session,
    required AssistantContextSummary context,
  }) async {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) return session;

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final userMsg = AssistantMessage(
      id: _nextMsgId(),
      role: AssistantTurnRole.user,
      text: trimmed,
      timestampEpochMs: nowMs,
    );

    final boundedMessages = _appendBounded(session.messages, userMsg);
    var currentSession = session.copyWith(
      messages: boundedMessages,
      clearPendingConfirmation: true,
    );

    // 1. Check if user is answering an open clarification prompt in text form.
    if (currentSession.pendingDraft != null &&
        currentSession.pendingDraft!.unresolvedClarifications.isNotEmpty) {
      final answered = _tryApplyFreeTextClarification(
        trimmed,
        currentSession.pendingDraft!,
      );
      if (answered != null) {
        return _advanceDraftOrForecast(
          draft: answered,
          session: currentSession,
          context: context,
          saveRequested: _mentionsSave(trimmed),
          usedFallback: false,
        );
      }
    }

    // 2. Parse intent deterministically first for structured activity drafts
    //    and non-negotiable security/boundary guarantees.
    final parsed = AssistantActivityParser.parse(trimmed);
    if (parsed.intentKind == ParsedIntentKind.stopBackgroundAppsQuestion) {
      return _appendReply(
        currentSession,
        AssistantMessage(
          id: _nextMsgId(),
          role: AssistantTurnRole.assistant,
          text:
              'On Android 14+, normal apps cannot kill or freeze other apps '
              '(killBackgroundProcesses affects only the calling app). Stay On '
              'only adjusts its own refresh, animations, or optional check-ins, '
              'and can open Android App Battery Usage Settings if you confirm.',
          timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
          status: AssistantTurnStatus.answered,
        ),
      );
    }

    if (parsed.intentKind == ParsedIntentKind.unsupportedDestructive) {
      return _appendReply(
        currentSession,
        AssistantMessage(
          id: _nextMsgId(),
          role: AssistantTurnRole.assistant,
          text:
              'That request is outside Stay On\'s allowlisted tools. Stay On '
              'never runs raw SQL, shell commands, background app killers, '
              'permission grants, or external links.',
          timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
          status: AssistantTurnStatus.fallbackError,
        ),
      );
    }

    if (parsed.intentKind == ParsedIntentKind.exportOrClearConfirmation) {
      final proposal = AssistantToolCallProposal(
        callId: _nextMsgId(),
        toolName: 'navigate_to',
        arguments: {'route': AssistantAllowedRoute.history.path},
        category: AssistantToolCategory.navigation,
        confirmationLevel: AssistantConfirmationLevel.explicitConfirmation,
        previewSummary:
            'Open History -> Technical details & data to review and confirm export or local data removal (Stay On never exports or clears data silently from chat).',
      );
      final nextAudit = session.ephemeralNoSave
          ? session.auditLog
          : [
              ...session.auditLog,
              AssistantAuditEntry(
                auditId: _nextAuditId(),
                timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
                toolName: proposal.toolName,
                category: proposal.category,
                confirmationLevel: proposal.confirmationLevel,
                outcome: 'AWAITING_CONFIRMATION',
                redactedSummary: _redactedAuditSummary(proposal),
              ),
            ];
      return _appendReply(
        session.copyWith(pendingConfirmation: proposal, auditLog: nextAudit),
        AssistantMessage(
          id: _nextMsgId(),
          role: AssistantTurnRole.assistant,
          text:
              'Exporting or clearing local data always requires explicit confirmation inside History -> Technical details & data.',
          timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
          status: AssistantTurnStatus.awaitingConfirmation,
          pendingConfirmation: proposal,
          replaySwitchSuggested: context.isReplayActive,
        ),
      );
    }

    if (parsed.intentKind == ParsedIntentKind.activityPlanForecast) {
      return _handleActivityPlanParse(
        parsed: parsed,
        rawText: trimmed,
        session: currentSession,
        context: context,
      );
    }

    if (parsed.intentKind == ParsedIntentKind.batteryStretchGoal) {
      return _handleBatteryStretchGoal(
        parsed: parsed,
        session: currentSession,
        context: context,
      );
    }

    if (parsed.intentKind == ParsedIntentKind.batteryLongevityQuery) {
      return _handleBatteryLongevityQuery(
        session: currentSession,
        context: context,
      );
    }

    // 3. For general tool-backed intents, consult configured modelProvider
    //    (with timeout, retry, JSON schema check, and deterministic fallback).
    final bundle = AssistantPromptBundle(
      userMessage: trimmed,
      boundedHistorySummaries: _boundedRedactedSummaries(
        currentSession.messages,
      ),
      contextSummary: context,
      budget: budget,
      allowlistedToolNames: AssistantToolRegistry.definitions.keys.toList(),
    );

    bool usedFallback = false;
    AssistantModelPlan? plan;
    for (int attempt = 0; attempt <= budget.maxRetries; attempt++) {
      try {
        plan = await modelProvider
            .planTurn(prompt: bundle)
            .timeout(budget.modelTimeout);
        if (plan != null) break;
      } on TimeoutException {
        plan = null;
      } catch (_) {
        plan = null;
      }
    }

    if (plan == null) {
      usedFallback = true;
      plan = await fallbackModelProvider.planTurn(prompt: bundle);
    }

    if (plan != null && plan.clarificationNeeded != null) {
      return _appendReply(
        currentSession,
        AssistantMessage(
          id: _nextMsgId(),
          role: AssistantTurnRole.assistant,
          text: plan.clarificationNeeded!.question,
          timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
          status: AssistantTurnStatus.awaitingClarification,
          usedFallback: usedFallback,
          pendingClarification: plan.clarificationNeeded,
        ),
      );
    }

    if (plan == null || (plan.toolCalls.isEmpty && plan.directReply == null)) {
      return _appendReply(
        currentSession,
        AssistantMessage(
          id: _nextMsgId(),
          role: AssistantTurnRole.assistant,
          text:
              'I didn\'t catch a supported battery activity or action there. '
              'Try asking e.g. "Can I watch YouTube for 2 hours and keep 15%?", '
              '"What is my battery status?", or "What can I change to save battery?".',
          timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
          status: AssistantTurnStatus.awaitingClarification,
          usedFallback: usedFallback,
          pendingClarification: const AssistantClarificationPrompt(
            clarificationId: 'clarify_intent',
            fieldKey: 'intent',
            question: 'What would you like Stay On to check?',
            options: [
              AssistantClarificationChip(
                id: 'opt_stream',
                label: 'Stream video 2h (keep 15%)',
                fieldKey: 'preset_prompt',
                value: 'Can I watch YouTube for 2 hours and stay above 15%?',
              ),
              AssistantClarificationChip(
                id: 'opt_status',
                label: 'Check live battery',
                fieldKey: 'preset_prompt',
                value: 'What is my battery status?',
              ),
              AssistantClarificationChip(
                id: 'opt_recs',
                label: 'Safe optimizations',
                fieldKey: 'preset_prompt',
                value: 'What can I change to save battery?',
              ),
            ],
          ),
        ),
      );
    }

    if (plan.directReply != null && plan.toolCalls.isEmpty) {
      return _appendReply(
        currentSession,
        AssistantMessage(
          id: _nextMsgId(),
          role: AssistantTurnRole.assistant,
          text: plan.directReply!,
          timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
          usedFallback: usedFallback,
        ),
      );
    }

    return _executeModelToolPlan(
      toolCalls: plan.toolCalls,
      session: currentSession,
      context: context,
      usedFallback: usedFallback,
    );
  }

  /// Handles user tapping a clarification chip (or submitting a clarification answer).
  Future<AssistantSessionState> answerClarification({
    required AssistantClarificationChip chip,
    required AssistantSessionState session,
    required AssistantContextSummary context,
  }) async {
    if (chip.fieldKey == 'preset_prompt') {
      return handleUserMessage(
        rawInput: chip.value,
        session: session,
        context: context,
      );
    }

    final draft = session.pendingDraft;
    if (draft == null) return session;

    final userChoiceMsg = AssistantMessage(
      id: _nextMsgId(),
      role: AssistantTurnRole.user,
      text: chip.label,
      timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
    );
    final updatedSession = session.copyWith(
      messages: _appendBounded(session.messages, userChoiceMsg),
    );

    final updatedDraft = _applyChipToDraft(chip, draft);
    return _advanceDraftOrForecast(
      draft: updatedDraft,
      session: updatedSession,
      context: context,
      saveRequested: false,
      usedFallback: false,
    );
  }

  /// Executes the user-confirmed pending consequential tool (save plan, update
  /// preference/alert, or open Android Settings).
  Future<AssistantSessionState> confirmPendingAction({
    required AssistantSessionState session,
    required AssistantContextSummary context,
  }) async {
    final pending = session.pendingConfirmation;
    if (pending == null) return session;

    final result = await AssistantToolRegistry.execute(
      gateway: gateway,
      toolName: pending.toolName,
      args: pending.arguments,
      userConfirmed: true,
    );

    final audit = AssistantAuditEntry(
      auditId: _nextAuditId(),
      timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
      toolName: pending.toolName,
      category: pending.category,
      confirmationLevel: pending.confirmationLevel,
      outcome: result.ok ? 'CONFIRMED_EXECUTED' : 'CONFIRMED_FAILED',
      redactedSummary: _redactedAuditSummary(pending),
    );

    final nextAudit = session.ephemeralNoSave
        ? session.auditLog
        : [...session.auditLog, audit];

    return _appendReply(
      session.copyWith(clearPendingConfirmation: true, auditLog: nextAudit),
      AssistantMessage(
        id: _nextMsgId(),
        role: AssistantTurnRole.assistant,
        text: result.summary,
        timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
        status: result.ok
            ? AssistantTurnStatus.answered
            : AssistantTurnStatus.fallbackError,
        provenanceTags: result.provenanceTags,
        replaySwitchSuggested: context.isReplayActive,
        toolResults: [result.payload],
      ),
    );
  }

  AssistantSessionState rejectPendingAction({
    required AssistantSessionState session,
  }) {
    final pending = session.pendingConfirmation;
    if (pending == null) return session;

    final audit = AssistantAuditEntry(
      auditId: _nextAuditId(),
      timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
      toolName: pending.toolName,
      category: pending.category,
      confirmationLevel: pending.confirmationLevel,
      outcome: 'REJECTED_BY_USER',
      redactedSummary: _redactedAuditSummary(pending),
    );

    final nextAudit = session.ephemeralNoSave
        ? session.auditLog
        : [...session.auditLog, audit];

    return _appendReply(
      session.copyWith(clearPendingConfirmation: true, auditLog: nextAudit),
      AssistantMessage(
        id: _nextMsgId(),
        role: AssistantTurnRole.assistant,
        text: 'Cancelled — nothing was changed or saved.',
        timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
        status: AssistantTurnStatus.answered,
      ),
    );
  }

  AssistantSessionState clearConversation(AssistantSessionState session) {
    return AssistantSessionState(
      ephemeralNoSave: session.ephemeralNoSave,
      draftSequence: session.draftSequence,
    );
  }

  Future<AssistantSessionState> _handleActivityPlanParse({
    required ParsedUserRequest parsed,
    required String rawText,
    required AssistantSessionState session,
    required AssistantContextSummary context,
  }) async {
    if (parsed.impossibleDurationReason != null) {
      return _appendReply(
        session,
        AssistantMessage(
          id: _nextMsgId(),
          role: AssistantTurnRole.assistant,
          text: parsed.impossibleDurationReason!,
          timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
          status: AssistantTurnStatus.awaitingClarification,
        ),
      );
    }

    if (parsed.reserveOutOfRangeRaw != null) {
      return _appendReply(
        session,
        AssistantMessage(
          id: _nextMsgId(),
          role: AssistantTurnRole.assistant,
          text:
              'Safety reserve must be between 5% and 50% (you mentioned ${parsed.reserveOutOfRangeRaw}%). Pick a target reserve:',
          timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
          status: AssistantTurnStatus.awaitingClarification,
          pendingClarification: const AssistantClarificationPrompt(
            clarificationId: 'clarify_reserve',
            fieldKey: 'reserve',
            question: 'Choose target safety reserve:',
            options: [
              AssistantClarificationChip(
                id: 'res_10',
                label: 'Keep 10%',
                fieldKey: 'reserve',
                value: '10',
              ),
              AssistantClarificationChip(
                id: 'res_15',
                label: 'Keep 15%',
                fieldKey: 'reserve',
                value: '15',
              ),
              AssistantClarificationChip(
                id: 'res_20',
                label: 'Keep 20%',
                fieldKey: 'reserve',
                value: '20',
              ),
            ],
          ),
        ),
      );
    }

    if (parsed.items.isEmpty) {
      return _appendReply(
        session,
        AssistantMessage(
          id: _nextMsgId(),
          role: AssistantTurnRole.assistant,
          text:
              'Which activity and duration should I include in your draft? '
              'For example: "YouTube for 2 hours and Maps for 35 minutes; keep 15%".',
          timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
          status: AssistantTurnStatus.awaitingClarification,
        ),
      );
    }

    // Preserve a stable draftId while refining across clarifications!
    final int nextSeq = session.pendingDraft != null
        ? session.draftSequence
        : session.draftSequence + 1;
    final String stableDraftId =
        session.pendingDraft?.draftId ?? 'asst_draft_$nextSeq';

    final title = parsed.items.map((e) => e.userLabel).join(' + ');
    final draft = AssistantPendingDraftState(
      draftId: stableDraftId,
      title: title.isEmpty ? 'Assistant draft' : title,
      segments: parsed.items,
      reserveSocPct: parsed.reserveSocPct ?? context.activePlan.reserveSocPct,
      unresolvedClarifications: _buildClarifications(
        items: parsed.items,
        networkAssumption: parsed.networkAssumption,
        isChargingMentioned: parsed.isChargingMentioned,
      ),
      networkAssumption: parsed.networkAssumption,
      brightnessAssumption: parsed.brightnessAssumption,
      videoQualityNote: parsed.videoQualityNote,
      thermalAssumption: parsed.thermalAssumption,
      horizonMin: parsed.horizonMin,
      isChargingPlanNotice: parsed.isChargingMentioned,
    );

    return _advanceDraftOrForecast(
      draft: draft,
      session: session.copyWith(draftSequence: nextSeq, pendingDraft: draft),
      context: context,
      saveRequested: parsed.saveRequested,
      usedFallback: false,
    );
  }

  Future<AssistantSessionState> _handleBatteryLongevityQuery({
    required AssistantSessionState session,
    required AssistantContextSummary context,
  }) async {
    final liveExec = await AssistantToolRegistry.execute(
      gateway: gateway,
      toolName: 'get_live_battery_state',
      args: const {},
      userConfirmed: false,
    );
    final trendExec = await AssistantToolRegistry.execute(
      gateway: gateway,
      toolName: 'get_recent_battery_trend',
      args: const {},
      userConfirmed: false,
    );
    final combinedSummary = [
      liveExec.summary,
      trendExec.summary,
      'Pick a duration below (or type any activity & time) for an exact Low–Base–High BatteryTwin estimate.',
    ].join('\n\n');

    final provs = <ProvenanceKind>{
      ...liveExec.provenanceTags,
      ...trendExec.provenanceTags,
    }.toList();

    return _appendReply(
      session,
      AssistantMessage(
        id: _nextMsgId(),
        role: AssistantTurnRole.assistant,
        text: combinedSummary,
        timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
        status: AssistantTurnStatus.awaitingClarification,
        provenanceTags: provs,
        replaySwitchSuggested: context.isReplayActive,
        toolResults: [liveExec.payload, trendExec.payload],
        pendingClarification: const AssistantClarificationPrompt(
          clarificationId: 'clarify_longevity_next',
          fieldKey: 'preset_prompt',
          question: 'Choose a quick scenario to check:',
          options: [
            AssistantClarificationChip(
              id: 'lon_mobile_2h',
              label: 'Use mobile 2h (Wi-Fi)',
              fieldKey: 'preset_prompt',
              value: 'Can I use my mobile for another two hours on Wi-Fi?',
            ),
            AssistantClarificationChip(
              id: 'lon_stream_2h',
              label: 'Stream video 2h',
              fieldKey: 'preset_prompt',
              value:
                  'Can I stream for two hours with the battery that I have presently?',
            ),
            AssistantClarificationChip(
              id: 'lon_stretch_6h',
              label: 'Stretch battery 6h',
              fieldKey: 'preset_prompt',
              value:
                  'Is there a way I can use my present battery for six hours?',
            ),
          ],
        ),
      ),
    );
  }

  Future<AssistantSessionState> _handleBatteryStretchGoal({
    required ParsedUserRequest parsed,
    required AssistantSessionState session,
    required AssistantContextSummary context,
  }) async {
    if (parsed.impossibleDurationReason != null) {
      return _appendReply(
        session,
        AssistantMessage(
          id: _nextMsgId(),
          role: AssistantTurnRole.assistant,
          text: parsed.impossibleDurationReason!,
          timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
          status: AssistantTurnStatus.awaitingClarification,
        ),
      );
    }

    if (parsed.reserveOutOfRangeRaw != null) {
      return _appendReply(
        session,
        AssistantMessage(
          id: _nextMsgId(),
          role: AssistantTurnRole.assistant,
          text:
              'Safety reserve must be between 5% and 50% (you mentioned ${parsed.reserveOutOfRangeRaw}%). Pick a target reserve:',
          timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
          status: AssistantTurnStatus.awaitingClarification,
          pendingClarification: const AssistantClarificationPrompt(
            clarificationId: 'clarify_reserve',
            fieldKey: 'reserve',
            question: 'Choose target safety reserve:',
            options: [
              AssistantClarificationChip(
                id: 'res_10',
                label: 'Keep 10%',
                fieldKey: 'reserve',
                value: '10',
              ),
              AssistantClarificationChip(
                id: 'res_15',
                label: 'Keep 15%',
                fieldKey: 'reserve',
                value: '15',
              ),
              AssistantClarificationChip(
                id: 'res_20',
                label: 'Keep 20%',
                fieldKey: 'reserve',
                value: '20',
              ),
            ],
          ),
        ),
      );
    }

    final snapBlock = _checkSnapshotReadiness(context.snapshot);
    if (snapBlock != null) {
      return _appendReply(
        session,
        AssistantMessage(
          id: _nextMsgId(),
          role: AssistantTurnRole.assistant,
          text: snapBlock.$2,
          timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
          status: snapBlock.$1,
          provenanceTags: [
            context.snapshot?.provenanceDefault ?? ProvenanceKind.unavailable,
          ],
          replaySwitchSuggested: context.isReplayActive,
        ),
      );
    }

    final int horizonMin = (parsed.horizonMin ?? 360).clamp(15, 1440);
    final int reservePct =
        parsed.reserveSocPct ?? context.activePlan.reserveSocPct;
    final NetworkSignalTier netTier =
        parsed.networkAssumption ?? NetworkSignalTier.wifiGood;
    final BrightnessTier brightTier =
        parsed.brightnessAssumption ?? BrightnessTier.medium;
    final ThermalAssumption thermTier =
        parsed.thermalAssumption ?? ThermalAssumption.coolNormal;

    // Decide whether user asked about general phone stretching or a specific activity.
    final bool hasSpecificNonGenericActivity =
        parsed.items.isNotEmpty &&
        parsed.items.any(
          (i) =>
              i.archetype != null &&
              i.archetype != ActivityArchetype.socialFeed &&
              i.archetype != ActivityArchetype.standby,
        );

    final int nextSeq = session.draftSequence + 1;
    final String draftId = 'asst_stretch_$nextSeq';
    final List<Map<String, Object?>> rawSegments;
    final String strategyHeadline;

    if (hasSpecificNonGenericActivity) {
      rawSegments = parsed.items.map((item) {
        final arch = item.archetype ?? ActivityArchetype.socialFeed;
        return <String, Object?>{
          'user_label': item.userLabel,
          'archetype': arch.code,
          'duration_min': item.durationMin ?? horizonMin,
          'network_tier': (item.networkSignalTier ?? netTier).dbValue,
          'brightness_tier': (item.brightnessTier ?? brightTier).dbValue,
          'thermal_tier': (item.thermalAssumption ?? thermTier).dbValue,
          if (item.cameraTier != null) 'camera_tier': item.cameraTier!.dbValue,
        };
      }).toList();
      strategyHeadline =
          'Modeled ${parsed.items.map((e) => e.userLabel).join(" + ")} over ${_formatDurationHuman(horizonMin)}';
    } else {
      // Realistic everyday stretch schedule: ~30% light active use + ~70% standby/screen-off.
      final int activeMin = (horizonMin * 0.30).round().clamp(15, horizonMin);
      final int standbyMin = (horizonMin - activeMin).clamp(0, 1440);
      rawSegments = [
        {
          'user_label': 'Light mobile use',
          'archetype': ActivityArchetype.socialFeed.code,
          'duration_min': activeMin,
          'network_tier': netTier.dbValue,
          'brightness_tier': brightTier.dbValue,
          'thermal_tier': thermTier.dbValue,
        },
        if (standbyMin > 0)
          {
            'user_label': 'Standby (screen off)',
            'archetype': ActivityArchetype.standby.code,
            'duration_min': standbyMin,
            'network_tier': NetworkSignalTier.wifiGood.dbValue,
            'brightness_tier': BrightnessTier.low.dbValue,
            'thermal_tier': thermTier.dbValue,
          },
      ];
      strategyHeadline =
          'Mixed stretch plan: ${_formatDurationHuman(activeMin)} light use + '
          '${_formatDurationHuman(standbyMin)} screen-off standby';
    }

    final draftExec = await AssistantToolRegistry.execute(
      gateway: gateway,
      toolName: 'draft_activity_plan',
      args: {
        'draft_id': draftId,
        'title': '${_formatDurationHuman(horizonMin)} Battery Stretch',
        'segments': rawSegments,
        'reserve_soc_pct': reservePct,
        'horizon_min': horizonMin,
        'save_to_db': false,
      },
      userConfirmed: true,
    );

    final MissionPlan? builtPlan =
        draftExec.payload['mission_plan'] as MissionPlan?;
    if (!draftExec.ok || builtPlan == null) {
      return _appendReply(
        session,
        AssistantMessage(
          id: _nextMsgId(),
          role: AssistantTurnRole.assistant,
          text: draftExec.summary,
          timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
          status: AssistantTurnStatus.fallbackError,
        ),
      );
    }

    final forecastExec = await AssistantToolRegistry.execute(
      gateway: gateway,
      toolName: 'run_battery_forecast',
      args: {'draft_id': builtPlan.missionId},
      userConfirmed: true,
      activeDraftOverride: builtPlan,
    );
    if (!forecastExec.ok || forecastExec.forecastAttachment == null) {
      return _appendReply(
        session,
        AssistantMessage(
          id: _nextMsgId(),
          role: AssistantTurnRole.assistant,
          text: forecastExec.summary,
          timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
          status: AssistantTurnStatus.blockedUnavailable,
        ),
      );
    }

    final whatIfCapExec = await AssistantToolRegistry.execute(
      gateway: gateway,
      toolName: 'compare_plan_scenario',
      args: {'draft_id': builtPlan.missionId, 'change_code': 'cap_brightness'},
      userConfirmed: true,
      activeDraftOverride: builtPlan,
    );
    final recExec = await AssistantToolRegistry.execute(
      gateway: gateway,
      toolName: 'get_safe_recommendations',
      args: {'draft_id': builtPlan.missionId},
      userConfirmed: true,
      activeDraftOverride: builtPlan,
    );

    final baseAttachment = forecastExec.forecastAttachment!;
    final fc = baseAttachment.forecast;
    final List<PolicyRecommendation> recs =
        (recExec.payload['recommendations'] as List<PolicyRecommendation>?) ??
        const [];
    final WhatIfScenarioResult? simCap =
        whatIfCapExec.payload['scenario'] as WhatIfScenarioResult?;

    final enrichedAttachment = AssistantForecastAttachment(
      forecast: fc,
      plan: baseAttachment.plan,
      capturedAtEpochMs: baseAttachment.capturedAtEpochMs,
      freshnessState: baseAttachment.freshnessState,
      sourceType: baseAttachment.sourceType,
      assumptions: baseAttachment.assumptions,
      segmentDrivers: baseAttachment.segmentDrivers.isNotEmpty
          ? baseAttachment.segmentDrivers
          : _describePlanSegments(const [], baseAttachment.plan),
      recommendations: recs,
      measuredSummary: baseAttachment.measuredSummary,
      userAssumptionsSummary:
          '$strategyHeadline · ${netTier.label} · Keep $reservePct%',
      intervalDisclaimer: baseAttachment.intervalDisclaimer,
    );

    final int low = fc.lowEndSoc.round();
    final int base = fc.baseEndSoc.round();
    final int high = fc.highEndSoc.round();
    final String measuredPrefix = fc.isSimulated
        ? 'Simulated Replay${context.replayScenarioTitle != null ? " (${context.replayScenarioTitle})" : ""}'
        : 'Measured now: ${fc.startSocPct}% (${baseAttachment.freshnessState.label})';

    final String stretchVerdict = fc.lowEndSoc >= reservePct
        ? 'Yes — achievable with disciplined light screen use.'
        : (fc.highEndSoc >= reservePct
              ? 'Possible, but margin is tight — follow the stretch adjustments below.'
              : 'Tight on current battery — extend screen-off standby or top up before leaving.');

    final StringBuffer body = StringBuffer()
      ..writeln(
        '$measuredPrefix · Target: ${_formatDurationHuman(horizonMin)} above $reservePct% reserve',
      )
      ..writeln('Verdict: $stretchVerdict')
      ..writeln(
        '$strategyHeadline: $low%–$high% (mid $base%) -> ${fc.riskBand.label}.',
      );

    final PolicyRecommendation? bestSimRec = recs
        .where(
          (r) =>
              r.isEligible &&
              (r.simulatedDeltaBaseSoc ?? 0) >= 0.5 &&
              r.simulatedLowEndSoc != null &&
              r.simulatedHighEndSoc != null,
        )
        .firstOrNull;

    if (simCap != null && simCap.simulatedDeltaBaseSocPct.abs() >= 0.5) {
      final int sLow = simCap.scenarioForecast.lowEndSoc.round();
      final int sHigh = simCap.scenarioForecast.highEndSoc.round();
      final String sign = simCap.simulatedDeltaBaseSocPct >= 0 ? '+' : '';
      body.writeln(
        'With lower screen brightness (Simulation only): $sLow%–$sHigh% ($sign${simCap.simulatedDeltaBaseSocPct.toStringAsFixed(1)}%).',
      );
    } else if (bestSimRec != null) {
      final int sLow = bestSimRec.simulatedLowEndSoc!.round();
      final int sHigh = bestSimRec.simulatedHighEndSoc!.round();
      final String sign = bestSimRec.simulatedDeltaBaseSoc! >= 0 ? '+' : '';
      body.writeln(
        'With "${bestSimRec.title}" (Simulation only): $sLow%–$sHigh% ($sign${bestSimRec.simulatedDeltaBaseSoc!.toStringAsFixed(1)}%).',
      );
    }

    if (recs.isNotEmpty) {
      final topSteps = recs.take(2).map((r) => r.title).join('; ');
      body.writeln('Recommended safe steps: $topSteps.');
    } else {
      body.write(
        'Tips: Cap brightness low, prefer Wi-Fi over cellular, keep screen off between checks, or enable Android Battery Saver in Settings.',
      );
    }

    return _appendReply(
      session.copyWith(draftSequence: nextSeq, clearPendingDraft: true),
      AssistantMessage(
        id: _nextMsgId(),
        role: AssistantTurnRole.assistant,
        text: body.toString().trim(),
        timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
        status: AssistantTurnStatus.answered,
        provenanceTags: [
          fc.provenance,
          ProvenanceKind.userEntered,
          if (context.snapshot != null) context.snapshot!.provenanceDefault,
        ],
        forecastAttachment: enrichedAttachment,
        replaySwitchSuggested: context.isReplayActive,
      ),
    );
  }

  static String _formatDurationHuman(int minutes) {
    if (minutes < 60) return '${minutes}m';
    final int h = minutes ~/ 60;
    final int m = minutes % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }

  Future<AssistantSessionState> _advanceDraftOrForecast({
    required AssistantPendingDraftState draft,
    required AssistantSessionState session,
    required AssistantContextSummary context,
    required bool saveRequested,
    required bool usedFallback,
  }) async {
    final openClarifications = _buildClarifications(
      items: draft.segments,
      networkAssumption: draft.networkAssumption,
      isChargingMentioned: draft.isChargingPlanNotice,
    );

    final syncedDraft = draft.copyWith(
      unresolvedClarifications: openClarifications,
    );

    if (openClarifications.isNotEmpty) {
      final first = openClarifications.first;
      return _appendReply(
        session.copyWith(pendingDraft: syncedDraft),
        AssistantMessage(
          id: _nextMsgId(),
          role: AssistantTurnRole.assistant,
          text: first.question,
          timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
          status: AssistantTurnStatus.awaitingClarification,
          pendingClarification: first,
          provenanceTags: const [ProvenanceKind.userEntered],
          replaySwitchSuggested: context.isReplayActive,
        ),
      );
    }

    // Validate live/replay starting snapshot BEFORE running forecast.
    final snapBlock = _checkSnapshotReadiness(context.snapshot);
    if (snapBlock != null) {
      return _appendReply(
        session.copyWith(pendingDraft: syncedDraft),
        AssistantMessage(
          id: _nextMsgId(),
          role: AssistantTurnRole.assistant,
          text: snapBlock.$2,
          timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
          status: snapBlock.$1,
          provenanceTags: [
            context.snapshot?.provenanceDefault ?? ProvenanceKind.unavailable,
          ],
          replaySwitchSuggested: context.isReplayActive,
        ),
      );
    }

    // Build unsaved plan draft (`save_to_db: false` always unless explicitly
    // confirmed!) using stable `draftId`.
    final rawSegments = syncedDraft.segments.map((item) {
      final arch = item.archetype ?? ActivityArchetype.socialFeed;
      final net =
          item.networkSignalTier ??
          syncedDraft.networkAssumption ??
          NetworkSignalTier.wifiGood;
      final bright =
          item.brightnessTier ??
          syncedDraft.brightnessAssumption ??
          BrightnessTier.medium;
      final therm =
          item.thermalAssumption ??
          syncedDraft.thermalAssumption ??
          ThermalAssumption.coolNormal;
      return <String, Object?>{
        'user_label': item.userLabel,
        'archetype': arch.code,
        'duration_min': item.durationMin ?? 30,
        'network_tier': net.dbValue,
        'brightness_tier': bright.dbValue,
        'thermal_tier': therm.dbValue,
        if (item.cameraTier != null) 'camera_tier': item.cameraTier!.dbValue,
      };
    }).toList();

    final draftArgs = <String, Object?>{
      'draft_id': syncedDraft.draftId,
      'title': syncedDraft.title,
      'segments': rawSegments,
      'reserve_soc_pct': syncedDraft.reserveSocPct,
      if (syncedDraft.horizonMin != null) 'horizon_min': syncedDraft.horizonMin,
      'save_to_db': false,
    };

    final draftExec = await AssistantToolRegistry.execute(
      gateway: gateway,
      toolName: 'draft_activity_plan',
      args: draftArgs,
      userConfirmed: true,
    );

    if (!draftExec.ok) {
      return _appendReply(
        session,
        AssistantMessage(
          id: _nextMsgId(),
          role: AssistantTurnRole.assistant,
          text: draftExec.summary,
          timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
          status: AssistantTurnStatus.fallbackError,
        ),
      );
    }

    final MissionPlan? builtPlan =
        draftExec.payload['mission_plan'] as MissionPlan?;
    if (builtPlan == null) {
      return _appendReply(
        session,
        AssistantMessage(
          id: _nextMsgId(),
          role: AssistantTurnRole.assistant,
          text: 'Could not prepare activity draft.',
          timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
          status: AssistantTurnStatus.fallbackError,
        ),
      );
    }

    final snap = context.snapshot!;
    final bool isReplay = snap.sourceType == TelemetrySource.replayScenario;
    final String measuredLine = isReplay
        ? 'Simulated sample (${context.replayScenarioTitle ?? "Demo"}): ${snap.socPct.value}% · ${snap.freshnessState.label}'
        : 'Measured now: ${snap.socPct.value}% · ${snap.freshnessState.label} (Measured OS API)';
    final String categoryDisclosure = syncedDraft.segments
        .map(
          (s) =>
              '"${s.userLabel}" -> ${(s.archetype ?? ActivityArchetype.socialFeed).label} (generic category, not app-level Watt-hours)',
        )
        .join('; ');
    final String standbyNote = builtPlan.unallocatedHorizonMin > 0
        ? ' + ${builtPlan.unallocatedHorizonMin}m standby padding'
        : '';
    final String assumptionsSummary =
        '$categoryDisclosure · Horizon ${builtPlan.horizonMin}m$standbyNote · Keep ${builtPlan.reserveSocPct}%'
        '${saveRequested ? " · Unsaved draft (confirm Save after forecast)" : ""}';

    final draftAttachment = AssistantDraftAttachment(
      plan: builtPlan,
      capturedAtEpochMs: snap.capturedAtEpochMs,
      freshnessState: snap.freshnessState,
      sourceType: snap.sourceType,
      measuredSummary: measuredLine,
      assumptionsSummary: assumptionsSummary,
      isReplay: isReplay,
      saveRequestedAfterForecast: saveRequested,
    );

    return _appendReply(
      session.copyWith(clearPendingDraft: true),
      AssistantMessage(
        id: _nextMsgId(),
        role: AssistantTurnRole.assistant,
        text:
            'Draft ready (unsaved) — $measuredLine. $categoryDisclosure.\n'
            'Review or edit tasks below, then tap Run forecast.',
        timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
        status: AssistantTurnStatus.answered,
        provenanceTags: [
          ProvenanceKind.userEntered,
          if (isReplay) ProvenanceKind.simulated else snap.provenanceDefault,
        ],
        draftAttachment: draftAttachment,
        replaySwitchSuggested: context.isReplayActive,
        usedFallback: usedFallback,
      ),
    );
  }

  /// Step 5: Runs live [ForecastEngine] + safe recommendations strictly on an explicit user tap.
  Future<AssistantSessionState> runDraftForecast({
    required MissionPlan draftPlan,
    required AssistantSessionState session,
    required AssistantContextSummary context,
    bool saveRequestedAfterForecast = false,
  }) async {
    final snapBlock = _checkSnapshotReadiness(context.snapshot);
    if (snapBlock != null) {
      return _appendReply(
        session,
        AssistantMessage(
          id: _nextMsgId(),
          role: AssistantTurnRole.assistant,
          text: snapBlock.$2,
          timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
          status: snapBlock.$1,
          provenanceTags: [
            context.snapshot?.provenanceDefault ?? ProvenanceKind.unavailable,
          ],
          replaySwitchSuggested: context.isReplayActive,
        ),
      );
    }

    final forecastExec = await AssistantToolRegistry.execute(
      gateway: gateway,
      toolName: 'run_battery_forecast',
      args: {'draft_id': draftPlan.missionId},
      userConfirmed: true,
      activeDraftOverride: draftPlan,
    );

    if (!forecastExec.ok || forecastExec.forecastAttachment == null) {
      return _appendReply(
        session,
        AssistantMessage(
          id: _nextMsgId(),
          role: AssistantTurnRole.assistant,
          text: forecastExec.summary,
          timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
          status: AssistantTurnStatus.blockedUnavailable,
        ),
      );
    }

    final attachment = forecastExec.forecastAttachment!;
    final fc = attachment.forecast;

    // Fetch safe PolicyEngine alternatives cleanly when useful.
    final recExec = await AssistantToolRegistry.execute(
      gateway: gateway,
      toolName: 'get_safe_recommendations',
      args: {'draft_id': draftPlan.missionId},
      userConfirmed: true,
      activeDraftOverride: draftPlan,
    );

    final List<PolicyRecommendation> recs =
        (recExec.payload['recommendations'] as List<PolicyRecommendation>?) ??
        const [];

    final synthesizedItems = draftPlan.segments
        .where((s) => !s.isStandbyPadding)
        .map(
          (s) => ParsedActivityItem(
            userLabel: s.effectiveLabel,
            archetype: null,
            durationMin: s.durationMin,
            priority: s.priority,
            networkSignalTier: s.networkSignalTier,
            brightnessTier: s.brightnessTier,
            cameraTier: s.cameraTier,
            thermalAssumption: s.thermalAssumption,
          ),
        )
        .toList();

    final enrichedAttachment = AssistantForecastAttachment(
      forecast: fc,
      plan: attachment.plan,
      capturedAtEpochMs: attachment.capturedAtEpochMs,
      freshnessState: attachment.freshnessState,
      sourceType: attachment.sourceType,
      assumptions: attachment.assumptions,
      segmentDrivers: attachment.segmentDrivers.isNotEmpty
          ? attachment.segmentDrivers
          : _describePlanSegments(synthesizedItems, attachment.plan),
      recommendations: recs,
      measuredSummary: attachment.measuredSummary,
      userAssumptionsSummary: attachment.userAssumptionsSummary,
      intervalDisclaimer: attachment.intervalDisclaimer,
    );

    final replyText = _formatForecastGroundTruthReply(
      attachment: enrichedAttachment,
      plan: draftPlan,
      context: context,
      savedYet: false,
    );

    AssistantToolCallProposal? saveProposal;
    if (saveRequestedAfterForecast) {
      saveProposal = AssistantToolCallProposal(
        callId: _nextMsgId(),
        toolName: 'draft_activity_plan',
        arguments: {
          'draft_id': draftPlan.missionId,
          'title': draftPlan.title,
          'segments': draftPlan.segments
              .where((s) => !s.isStandbyPadding)
              .map(
                (s) => <String, Object?>{
                  'user_label': s.effectiveLabel,
                  'archetype': _archetypeNameForTask(s.taskType),
                  'duration_min': s.durationMin,
                  'network_tier': s.networkSignalTier.dbValue,
                  'brightness_tier': s.brightnessTier.dbValue,
                  'camera_tier': s.cameraTier.dbValue,
                  'thermal_tier': s.thermalAssumption.dbValue,
                },
              )
              .toList(),
          'reserve_soc_pct': draftPlan.reserveSocPct,
          'horizon_min': draftPlan.horizonMin,
          'save_to_db': true,
        },
        category: AssistantToolCategory.draft,
        confirmationLevel: AssistantConfirmationLevel.explicitConfirmation,
        previewSummary:
            'Save "${draftPlan.title}" (${draftPlan.reserveSocPct}% reserve) locally to SQLite.',
      );
    }

    final auditList = saveProposal != null && !session.ephemeralNoSave
        ? [
            ...session.auditLog,
            AssistantAuditEntry(
              auditId: _nextAuditId(),
              timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
              toolName: saveProposal.toolName,
              category: saveProposal.category,
              confirmationLevel: saveProposal.confirmationLevel,
              outcome: 'AWAITING_CONFIRMATION',
              redactedSummary: _redactedAuditSummary(saveProposal),
            ),
          ]
        : session.auditLog;

    return _appendReply(
      session.copyWith(
        clearPendingDraft: true,
        pendingConfirmation: saveProposal,
        auditLog: auditList,
      ),
      AssistantMessage(
        id: _nextMsgId(),
        role: AssistantTurnRole.assistant,
        text: saveProposal == null
            ? replyText
            : '$replyText\n\nConfirm below if you want me to save this plan locally to SQLite.',
        timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
        status: saveProposal == null
            ? AssistantTurnStatus.answered
            : AssistantTurnStatus.awaitingConfirmation,
        provenanceTags: [
          fc.provenance,
          ProvenanceKind.userEntered,
          if (context.snapshot != null) context.snapshot!.provenanceDefault,
        ],
        forecastAttachment: enrichedAttachment,
        pendingConfirmation: saveProposal,
        replaySwitchSuggested: context.isReplayActive,
      ),
    );
  }

  Future<AssistantSessionState> _executeModelToolPlan({
    required List<ProposedToolInvocation> toolCalls,
    required AssistantSessionState session,
    required AssistantContextSummary context,
    required bool usedFallback,
  }) async {
    final List<String> summaries = [];
    final Set<ProvenanceKind> provs = {};
    AssistantForecastAttachment? attachment;
    final List<Map<String, Object?>> payloads = [];

    for (final call in toolCalls.take(budget.maxToolCallsPerTurn)) {
      final check = AssistantToolRegistry.validateCall(
        call.toolName,
        call.arguments,
      );
      if (!check.isValid) {
        return _appendReply(
          session,
          AssistantMessage(
            id: _nextMsgId(),
            role: AssistantTurnRole.assistant,
            text:
                check.errorMessage ??
                'I rejected an invalid tool request before running anything.',
            timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
            status: AssistantTurnStatus.fallbackError,
            usedFallback: usedFallback,
          ),
        );
      }

      if (check.confirmationLevel ==
          AssistantConfirmationLevel.explicitConfirmation) {
        final preview = _buildConfirmationPreview(
          call.toolName,
          check.normalizedArgs,
        );
        final proposal = AssistantToolCallProposal(
          callId: _nextMsgId(),
          toolName: call.toolName,
          arguments: check.normalizedArgs,
          category: check.definition!.category,
          confirmationLevel: check.confirmationLevel,
          previewSummary: preview,
        );
        final nextAudit = session.ephemeralNoSave
            ? session.auditLog
            : [
                ...session.auditLog,
                AssistantAuditEntry(
                  auditId: _nextAuditId(),
                  timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
                  toolName: proposal.toolName,
                  category: proposal.category,
                  confirmationLevel: proposal.confirmationLevel,
                  outcome: 'AWAITING_CONFIRMATION',
                  redactedSummary: _redactedAuditSummary(proposal),
                ),
              ];
        return _appendReply(
          session.copyWith(pendingConfirmation: proposal, auditLog: nextAudit),
          AssistantMessage(
            id: _nextMsgId(),
            role: AssistantTurnRole.assistant,
            text: 'Please confirm before I act:\n$preview',
            timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
            status: AssistantTurnStatus.awaitingConfirmation,
            pendingConfirmation: proposal,
            replaySwitchSuggested: context.isReplayActive,
            usedFallback: usedFallback,
          ),
        );
      }

      // Freshness / availability guard before forecast / simulation calls.
      if (call.toolName == 'run_battery_forecast' ||
          call.toolName == 'compare_plan_scenario' ||
          call.toolName == 'get_safe_recommendations') {
        final block = _checkSnapshotReadiness(context.snapshot);
        if (block != null) {
          return _appendReply(
            session,
            AssistantMessage(
              id: _nextMsgId(),
              role: AssistantTurnRole.assistant,
              text: block.$2,
              timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
              status: block.$1,
              replaySwitchSuggested: context.isReplayActive,
            ),
          );
        }
      }

      final exec = await AssistantToolRegistry.execute(
        gateway: gateway,
        toolName: call.toolName,
        args: check.normalizedArgs,
        userConfirmed: false,
      );
      summaries.add(exec.summary);
      provs.addAll(exec.provenanceTags);
      payloads.add(exec.payload);
      attachment ??= exec.forecastAttachment;
    }

    return _appendReply(
      session,
      AssistantMessage(
        id: _nextMsgId(),
        role: AssistantTurnRole.assistant,
        text: summaries.join('\n\n'),
        timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
        status: AssistantTurnStatus.answered,
        provenanceTags: provs.toList(),
        forecastAttachment: attachment,
        replaySwitchSuggested: context.isReplayActive,
        usedFallback: usedFallback,
        toolResults: payloads,
      ),
    );
  }

  List<AssistantClarificationPrompt> _buildClarifications({
    required List<ParsedActivityItem> items,
    required NetworkSignalTier? networkAssumption,
    required bool isChargingMentioned,
  }) {
    final List<AssistantClarificationPrompt> prompts = [];

    if (isChargingMentioned) {
      prompts.add(
        const AssistantClarificationPrompt(
          clarificationId: 'clarify_charging',
          fieldKey: 'charging_confirm',
          question:
              'You mentioned charging. BatteryTwin forecasts unplugged discharge drain — should I estimate your trip starting from your current % right after unplugging?',
          options: [
            AssistantClarificationChip(
              id: 'chg_unplug',
              label: 'Yes, forecast from unplug',
              fieldKey: 'charging_confirm',
              value: 'unplug_now',
            ),
          ],
          editableDefaultsNote: 'Or switch plan when done charging.',
        ),
      );
    }

    for (int i = 0; i < items.length; i++) {
      final item = items[i];
      if (item.needsArchetypeClarification || item.archetype == null) {
        prompts.add(
          AssistantClarificationPrompt(
            clarificationId: 'clarify_arch_$i',
            fieldKey: 'archetype:$i',
            question:
                'How should Stay On model "${item.userLabel}"? Choose the closest generic activity profile (app names are only user labels, not measured app watt-hours):',
            options: const [
              AssistantClarificationChip(
                id: 'arch_stream',
                label: 'Video streaming',
                fieldKey: 'archetype_select',
                value: 'streaming_video',
              ),
              AssistantClarificationChip(
                id: 'arch_social',
                label: 'Browsing / Social',
                fieldKey: 'archetype_select',
                value: 'social_feed',
              ),
              AssistantClarificationChip(
                id: 'arch_vcall',
                label: 'Video call',
                fieldKey: 'archetype_select',
                value: 'video_call',
              ),
              AssistantClarificationChip(
                id: 'arch_nav',
                label: 'Navigation',
                fieldKey: 'archetype_select',
                value: 'navigation',
              ),
              AssistantClarificationChip(
                id: 'arch_game',
                label: '3D Game',
                fieldKey: 'archetype_select',
                value: 'game',
              ),
            ],
          ),
        );
      }
      if (item.needsDurationClarification || item.durationMin == null) {
        prompts.add(
          AssistantClarificationPrompt(
            clarificationId: 'clarify_dur_$i',
            fieldKey: 'duration:$i',
            question: 'How long will you use ${item.userLabel}?',
            options: [
              AssistantClarificationChip(
                id: 'dur_30_$i',
                label: '30 min',
                fieldKey: 'duration:$i',
                value: '30',
              ),
              AssistantClarificationChip(
                id: 'dur_60_$i',
                label: '1 hour',
                fieldKey: 'duration:$i',
                value: '60',
              ),
              AssistantClarificationChip(
                id: 'dur_120_$i',
                label: '2 hours',
                fieldKey: 'duration:$i',
                value: '120',
              ),
            ],
          ),
        );
      }
    }

    final needsNetwork = items.any(
      (item) =>
          item.networkSignalTier == null &&
          item.archetype != ActivityArchetype.standby,
    );
    if (needsNetwork && networkAssumption == null) {
      prompts.add(
        const AssistantClarificationPrompt(
          clarificationId: 'clarify_network',
          fieldKey: 'network',
          question:
              'Will you be on Wi-Fi or mobile data? (Video & Maps drain faster on 5G or weak cellular; typical brightness defaults to Medium.)',
          options: [
            AssistantClarificationChip(
              id: 'net_wifi',
              label: 'Wi-Fi',
              fieldKey: 'network',
              value: 'wifi_good',
            ),
            AssistantClarificationChip(
              id: 'net_4g',
              label: '4G / LTE',
              fieldKey: 'network',
              value: '4g_good',
            ),
            AssistantClarificationChip(
              id: 'net_5g',
              label: '5G Mobile Data',
              fieldKey: 'network',
              value: '5g_good',
            ),
            AssistantClarificationChip(
              id: 'net_weak',
              label: 'Weak cellular',
              fieldKey: 'network',
              value: 'cellular_weak',
            ),
            AssistantClarificationChip(
              id: 'net_defaults',
              label: 'Use typical assumptions',
              fieldKey: 'network',
              value: 'wifi_good',
            ),
          ],
          editableDefaultsNote:
              'Typical assumptions: Wi-Fi · 1080p quality · Medium brightness',
        ),
      );
    }

    return prompts;
  }

  AssistantPendingDraftState _applyChipToDraft(
    AssistantClarificationChip chip,
    AssistantPendingDraftState draft,
  ) {
    if (chip.fieldKey == 'charging_confirm') {
      return draft.copyWith(isChargingPlanNotice: false);
    }
    if (chip.fieldKey == 'reserve') {
      final res = int.tryParse(chip.value) ?? draft.reserveSocPct;
      return draft.copyWith(reserveSocPct: res.clamp(5, 50));
    }
    if (chip.fieldKey == 'network') {
      final tier = NetworkSignalTier.fromDb(chip.value);
      final updatedSegs = draft.segments
          .map(
            (s) => s.networkSignalTier == null
                ? s.copyWith(networkSignalTier: tier)
                : s,
          )
          .toList();
      return draft.copyWith(networkAssumption: tier, segments: updatedSegs);
    }
    if (chip.fieldKey == 'archetype_select') {
      final arch = ActivityArchetype.tryParse(chip.value);
      if (arch != null) {
        final updated = <ParsedActivityItem>[];
        bool appliedFirst = false;
        for (final item in draft.segments) {
          if (!appliedFirst &&
              (item.needsArchetypeClarification || item.archetype == null)) {
            updated.add(
              item.copyWith(
                archetype: arch,
                needsArchetypeClarification: false,
              ),
            );
            appliedFirst = true;
          } else {
            updated.add(item);
          }
        }
        return draft.copyWith(segments: updated);
      }
    }
    if (chip.fieldKey.startsWith('duration:')) {
      final idx = int.tryParse(chip.fieldKey.split(':').last);
      final dur = int.tryParse(chip.value);
      if (idx != null &&
          dur != null &&
          idx >= 0 &&
          idx < draft.segments.length) {
        final updated = List<ParsedActivityItem>.from(draft.segments);
        updated[idx] = updated[idx].copyWith(
          durationMin: dur,
          needsDurationClarification: false,
        );
        return draft.copyWith(segments: updated);
      }
    }
    return draft;
  }

  AssistantPendingDraftState? _tryApplyFreeTextClarification(
    String rawText,
    AssistantPendingDraftState draft,
  ) {
    final open = draft.unresolvedClarifications;
    if (open.isEmpty) return null;
    final first = open.first;
    final lower = rawText.toLowerCase();

    if (first.fieldKey == 'network') {
      if (lower.contains('wifi') ||
          lower.contains('wi-fi') ||
          lower.contains('typical')) {
        return _applyChipToDraft(
          const AssistantClarificationChip(
            id: 'ft_wifi',
            label: 'Wi-Fi',
            fieldKey: 'network',
            value: 'wifi_good',
          ),
          draft,
        );
      }
      if (lower.contains('weak')) {
        return _applyChipToDraft(
          const AssistantClarificationChip(
            id: 'ft_weak',
            label: 'Weak cellular',
            fieldKey: 'network',
            value: 'cellular_weak',
          ),
          draft,
        );
      }
      if (lower.contains('5g')) {
        return _applyChipToDraft(
          const AssistantClarificationChip(
            id: 'ft_5g',
            label: '5G',
            fieldKey: 'network',
            value: '5g_good',
          ),
          draft,
        );
      }
      if (lower.contains('mobile') ||
          lower.contains('cellular') ||
          lower.contains('4g') ||
          lower.contains('lte')) {
        return _applyChipToDraft(
          const AssistantClarificationChip(
            id: 'ft_4g',
            label: '4G Mobile Data',
            fieldKey: 'network',
            value: '4g_good',
          ),
          draft,
        );
      }
    }

    if (first.fieldKey.startsWith('archetype:')) {
      final subParse = AssistantActivityParser.parse('$rawText for 30 min');
      if (subParse.items.isNotEmpty && subParse.items.first.archetype != null) {
        return _applyChipToDraft(
          AssistantClarificationChip(
            id: 'ft_arch',
            label: subParse.items.first.archetype!.label,
            fieldKey: 'archetype_select',
            value: subParse.items.first.archetype!.code,
          ),
          draft,
        );
      }
    }

    if (first.fieldKey.startsWith('duration:')) {
      final subParse = AssistantActivityParser.parse('youtube for $rawText');
      if (subParse.items.isNotEmpty &&
          subParse.items.first.durationMin != null) {
        return _applyChipToDraft(
          AssistantClarificationChip(
            id: 'ft_dur',
            label: rawText,
            fieldKey: first.fieldKey,
            value: '${subParse.items.first.durationMin}',
          ),
          draft,
        );
      }
    }

    if (first.fieldKey == 'charging_confirm' &&
        (lower.contains('yes') || lower.contains('unplug'))) {
      return _applyChipToDraft(
        const AssistantClarificationChip(
          id: 'ft_chg',
          label: 'Unplug',
          fieldKey: 'charging_confirm',
          value: 'unplug_now',
        ),
        draft,
      );
    }

    return null;
  }

  (AssistantTurnStatus, String)? _checkSnapshotReadiness(
    TelemetrySnapshot? snapshot,
  ) {
    if (snapshot == null) {
      return (
        AssistantTurnStatus.blockedUnavailable,
        'No battery snapshot is available yet. Refresh battery status or switch to a Demo Trace on Today.',
      );
    }
    if (snapshot.freshnessState == FreshnessState.stale) {
      return (
        AssistantTurnStatus.blockedStale,
        'Your last battery reading is stale (${snapshot.freshnessState.label}). Refresh live phone readings before trusting a forecast, or switch to a Replay scenario.',
      );
    }
    if (!snapshot.socPct.isAvailable) {
      return (
        AssistantTurnStatus.blockedUnavailable,
        'Current battery % is Unavailable from Android BatteryManager. Refresh live readings or load a Replay scenario rather than guessing.',
      );
    }
    return null;
  }

  List<String> _describePlanSegments(
    List<ParsedActivityItem> draftItems,
    MissionPlan plan,
  ) {
    final List<String> lines = [];
    for (int i = 0; i < plan.segments.length; i++) {
      final seg = plan.segments[i];
      if (seg.isStandbyPadding) {
        lines.add(
          'Standby until next charge (${seg.durationMin}m, screen off) fills remaining horizon',
        );
        continue;
      }
      final draftItem = i < draftItems.length ? draftItems[i] : null;
      final userLabel = draftItem?.userLabel ?? seg.effectiveLabel;
      final archLabel = draftItem?.archetype?.label ?? seg.taskType.label;
      lines.add(
        '"$userLabel" -> $archLabel profile (${seg.durationMin}m on ${seg.networkSignalTier.label}, '
        '${seg.brightnessTier.label} screen; generic category, not app-level Watt-hours)',
      );
    }
    return lines;
  }

  String _formatForecastGroundTruthReply({
    required AssistantForecastAttachment attachment,
    required MissionPlan plan,
    required AssistantContextSummary context,
    required bool savedYet,
  }) {
    final fc = attachment.forecast;
    final low = fc.lowEndSoc.round();
    final base = fc.baseEndSoc.round();
    final high = fc.highEndSoc.round();
    final measuredText = fc.isSimulated
        ? 'Simulated Replay${context.replayScenarioTitle != null ? " (${context.replayScenarioTitle})" : ""}'
        : 'Measured now: ${fc.startSocPct}% (${attachment.freshnessState.label})';
    final paddingSegs = plan.segments
        .where((s) => s.isStandbyPadding)
        .fold<int>(0, (sum, s) => sum + s.durationMin);
    final reasonText = fc.confidenceRationale.isNotEmpty
        ? fc.confidenceRationale
        : 'Modeled from generic activity priors and ${attachment.freshnessState.label} telemetry.';
    final paddingNote = paddingSegs > 0
        ? ' Includes ${paddingSegs}m standby padding until next charge.'
        : '';
    final nextText = attachment.recommendations.isNotEmpty
        ? 'Next: try "${attachment.recommendations.first.title}" or Save plan locally.'
        : 'Next: tap Edit to adjust tasks or Save plan locally.';

    return '$measuredText · Ending range: $low%–$high% (mid $base%) vs ${fc.reserveSocPct}% reserve -> ${fc.riskBand.label}.\n'
        'Why: $reasonText$paddingNote\n'
        '$nextText';
  }

  static String _archetypeNameForTask(MissionTaskType type) {
    return switch (type) {
      MissionTaskType.streaming => ActivityArchetype.streamingVideo.code,
      MissionTaskType.navigation => ActivityArchetype.navigation.code,
      MissionTaskType.cameraVideo => ActivityArchetype.camera.code,
      MissionTaskType.voiceAudio => ActivityArchetype.audio.code,
      MissionTaskType.standby => ActivityArchetype.standby.code,
      MissionTaskType.socialBrowsing => ActivityArchetype.socialFeed.code,
    };
  }

  String _buildConfirmationPreview(String toolName, Map<String, Object?> args) {
    if (toolName == 'read_or_update_preference') {
      return 'Update Stay On preference "${args['key']}" -> "${args['value']}". Uses Settings directly.';
    }
    if (toolName == 'open_android_settings') {
      return 'Open Android Settings screen "${args['target']}". Stay On never changes Android settings on its own.';
    }
    return 'Run $toolName.';
  }

  String _redactedAuditSummary(AssistantToolCallProposal proposal) {
    final keys = proposal.arguments.keys.toList()..sort();
    if (proposal.toolName == 'open_android_settings') {
      return 'target=${proposal.arguments['target']}';
    }
    if (proposal.toolName == 'read_or_update_preference') {
      return 'key=${proposal.arguments['key']}, val=${proposal.arguments['value']}';
    }
    return 'fields=${keys.join(',')}';
  }

  bool _mentionsSave(String text) {
    final l = text.toLowerCase();
    return l.contains('save plan') ||
        l.contains('save this') ||
        l.contains('save forecast');
  }

  List<AssistantMessage> _appendBounded(
    List<AssistantMessage> existing,
    AssistantMessage next,
  ) {
    final combined = [...existing, next];
    final maxItems = budget.maxTurnsInContext * 2;
    if (combined.length <= maxItems) return combined;
    return combined.sublist(combined.length - maxItems);
  }

  List<String> _boundedRedactedSummaries(List<AssistantMessage> msgs) {
    return msgs
        .where((m) => m.role == AssistantTurnRole.assistant)
        .map(
          (m) =>
              '${m.status.name}: ${m.provenanceTags.map((p) => p.label).join(",")}',
        )
        .toList();
  }

  AssistantSessionState _appendReply(
    AssistantSessionState session,
    AssistantMessage reply,
  ) {
    return session.copyWith(messages: _appendBounded(session.messages, reply));
  }
}
