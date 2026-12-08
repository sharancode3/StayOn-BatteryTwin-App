import 'dart:convert';

import '../ports/safe_action_port.dart';
import 'assistant_activity_parser.dart';
import 'assistant_models.dart';
import 'assistant_tool_registry.dart';

/// Bounded prompt bundle passed to any [AssistantModelProvider].
/// Never contains raw SQLite tables, device identifiers, or unbounded chat logs.
class AssistantPromptBundle {
  const AssistantPromptBundle({
    required this.userMessage,
    required this.boundedHistorySummaries,
    required this.contextSummary,
    required this.budget,
    required this.allowlistedToolNames,
  });

  final String userMessage;
  final List<String> boundedHistorySummaries;
  final AssistantContextSummary contextSummary;
  final AssistantBudgetConfig budget;
  final List<String> allowlistedToolNames;
}

class ProposedToolInvocation {
  const ProposedToolInvocation({
    required this.toolName,
    required this.arguments,
  });

  final String toolName;
  final Map<String, Object?> arguments;
}

/// Typed structured plan parsed from model output (either rule-based or local LLM).
class AssistantModelPlan {
  const AssistantModelPlan({
    this.toolCalls = const [],
    this.clarificationNeeded,
    this.directReply,
    this.stopAppsBoundaryReply = false,
    this.unsupportedReason,
  });

  final List<ProposedToolInvocation> toolCalls;
  final AssistantClarificationPrompt? clarificationNeeded;
  final String? directReply;
  final bool stopAppsBoundaryReply;
  final String? unsupportedReason;

  /// Parses strict JSON emitted by a language model runtime.
  /// Returns `null` if JSON is malformed, tries to smuggle unknown/forbidden
  /// fields/tools, or exceeds bounded tool call limits.
  static AssistantModelPlan? tryParseJson(
    String rawJson, {
    required AssistantBudgetConfig budget,
  }) {
    final trimmed = rawJson.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.length > budget.maxOutputTokens * 6) {
      return null;
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      return null;
    }

    if (decoded is! Map) return null;
    final map = decoded.cast<String, Object?>();

    // Fail closed if an LLM tries to emit fabricated prediction numbers directly.
    const forbiddenNumericKeys = {
      'low_end_soc',
      'base_end_soc',
      'high_end_soc',
      'success_probability',
      'app_wh',
      'battery_mah',
    };
    for (final k in map.keys) {
      if (forbiddenNumericKeys.contains(k)) return null;
    }

    final rawCalls = map['tool_calls'];
    final List<ProposedToolInvocation> parsedCalls = [];
    if (rawCalls != null) {
      if (rawCalls is! List) return null;
      if (rawCalls.length > budget.maxToolCallsPerTurn) return null;
      for (final entry in rawCalls) {
        if (entry is! Map) return null;
        final name = entry['tool'];
        final args = entry['arguments'];
        if (name is! String || !AssistantToolRegistry.isAllowlisted(name)) {
          return null;
        }
        if (args is! Map) return null;
        final typedArgs = Map<String, Object?>.from(args);
        final validation = AssistantToolRegistry.validateCall(name, typedArgs);
        if (!validation.isValid) {
          return null;
        }
        parsedCalls.add(
          ProposedToolInvocation(toolName: name, arguments: typedArgs),
        );
      }
    }

    final reply = map['reply'];
    if (reply != null && reply is! String) return null;

    if (parsedCalls.isEmpty && (reply == null || reply.toString().isEmpty)) {
      return null;
    }

    return AssistantModelPlan(
      toolCalls: parsedCalls,
      directReply: reply as String?,
    );
  }
}

/// Pluggable intent-to-tool planning backend.
///
/// Stage 05 provides [DeterministicRuleAssistantModel] as the zero-LLM default;
/// Stage 07+ can plug an on-device LiteRT-LM/Gemma implementation behind this
/// same contract without altering BatteryTwin math or security gates.
abstract interface class AssistantModelProvider {
  String get providerId;
  bool get usesLocalLlm;

  Future<AssistantModelPlan?> planTurn({required AssistantPromptBundle prompt});
}

/// Fast, offline deterministic planner requiring zero LLM compute.
class DeterministicRuleAssistantModel implements AssistantModelProvider {
  const DeterministicRuleAssistantModel();

  @override
  String get providerId => 'deterministic-rule-v1';

  @override
  bool get usesLocalLlm => false;

  @override
  Future<AssistantModelPlan?> planTurn({
    required AssistantPromptBundle prompt,
  }) async {
    final parsed = AssistantActivityParser.parse(prompt.userMessage);
    switch (parsed.intentKind) {
      case ParsedIntentKind.stopBackgroundAppsQuestion:
        return const AssistantModelPlan(stopAppsBoundaryReply: true);

      case ParsedIntentKind.unsupportedDestructive:
        return const AssistantModelPlan(
          unsupportedReason:
              'Stay On cannot run SQL, shell commands, wipe all data from chat, grant permissions, or open external web links.',
        );

      case ParsedIntentKind.batteryLongevityQuery:
        return const AssistantModelPlan(
          toolCalls: [
            ProposedToolInvocation(
              toolName: 'get_live_battery_state',
              arguments: {},
            ),
            ProposedToolInvocation(
              toolName: 'get_recent_battery_trend',
              arguments: {},
            ),
          ],
          clarificationNeeded: AssistantClarificationPrompt(
            clarificationId: 'clarify_longevity_next',
            fieldKey: 'preset_prompt',
            question:
                'Want a custom duration estimate for your current battery?',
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
        );

      case ParsedIntentKind.batteryStatusQuery:
        return const AssistantModelPlan(
          toolCalls: [
            ProposedToolInvocation(
              toolName: 'get_live_battery_state',
              arguments: {},
            ),
            ProposedToolInvocation(
              toolName: 'get_recent_battery_trend',
              arguments: {},
            ),
          ],
        );

      case ParsedIntentKind.nextChargeForecast:
        return const AssistantModelPlan(
          toolCalls: [
            ProposedToolInvocation(
              toolName: 'run_battery_forecast',
              arguments: {},
            ),
            ProposedToolInvocation(
              toolName: 'get_recent_battery_trend',
              arguments: {},
            ),
          ],
        );

      case ParsedIntentKind.planStarterPrompt:
        return const AssistantModelPlan(
          clarificationNeeded: AssistantClarificationPrompt(
            clarificationId: 'clarify_starter_plan',
            fieldKey: 'preset_prompt',
            question:
                'Pick a sample activity plan or type your own (for example: "Maps 35m and YouTube 1h on Wi-Fi"):',
            options: [
              AssistantClarificationChip(
                id: 'starter_yt',
                label: 'Stream video 2h (keep 15%)',
                fieldKey: 'preset_prompt',
                value: 'Can I stream for 2 hours and keep 15%?',
              ),
              AssistantClarificationChip(
                id: 'starter_trip',
                label: 'YouTube 2h + Maps 35m + Video call',
                fieldKey: 'preset_prompt',
                value:
                    'YouTube for two hours, Maps for 35 minutes, and then a video call; keep at least 15%',
              ),
              AssistantClarificationChip(
                id: 'starter_call',
                label: 'Video call 45m on 5G',
                fieldKey: 'preset_prompt',
                value: 'Video call for 45 minutes on 5G and keep 20%',
              ),
            ],
          ),
        );

      case ParsedIntentKind.recentTrendQuery:
        return const AssistantModelPlan(
          toolCalls: [
            ProposedToolInvocation(
              toolName: 'get_recent_battery_trend',
              arguments: {},
            ),
          ],
        );

      case ParsedIntentKind.historySummary:
        return const AssistantModelPlan(
          toolCalls: [
            ProposedToolInvocation(
              toolName: 'read_history_summary',
              arguments: {},
            ),
          ],
        );

      case ParsedIntentKind.exportOrClearConfirmation:
        return AssistantModelPlan(
          toolCalls: [
            ProposedToolInvocation(
              toolName: 'navigate_to',
              arguments: {'route': AssistantAllowedRoute.history.path},
            ),
          ],
        );

      case ParsedIntentKind.chatPrivacyInfo:
        return const AssistantModelPlan(
          directReply:
              'Ask Stay On is always ephemeral: chat messages stay in memory only while the assistant is open and clear automatically when closed.',
        );

      case ParsedIntentKind.whatIfCompare:
        return AssistantModelPlan(
          toolCalls: [
            ProposedToolInvocation(
              toolName: 'compare_plan_scenario',
              arguments: {
                'change_code': parsed.whatIfChangeCode ?? 'offline_wifi_prep',
              },
            ),
          ],
        );

      case ParsedIntentKind.safeRecommendations:
        return const AssistantModelPlan(
          toolCalls: [
            ProposedToolInvocation(
              toolName: 'get_safe_recommendations',
              arguments: {},
            ),
          ],
        );

      case ParsedIntentKind.navigateRoute:
        final route = parsed.targetRoute ?? AssistantAllowedRoute.today;
        return AssistantModelPlan(
          toolCalls: [
            ProposedToolInvocation(
              toolName: 'navigate_to',
              arguments: {'route': route.path},
            ),
          ],
        );

      case ParsedIntentKind.updatePreference:
        final key = parsed.preferenceKey;
        if (key == null) return const AssistantModelPlan();
        return AssistantModelPlan(
          toolCalls: [
            ProposedToolInvocation(
              toolName: 'read_or_update_preference',
              arguments: {
                'operation': 'update',
                'key': key.keyName,
                'value': parsed.preferenceValue,
              },
            ),
          ],
        );

      case ParsedIntentKind.openSettingsHandoff:
        final target = parsed.targetSettings ?? SettingsTarget.batterySaver;
        return AssistantModelPlan(
          toolCalls: [
            ProposedToolInvocation(
              toolName: 'open_android_settings',
              arguments: {'target': target.channelValue},
            ),
          ],
        );

      case ParsedIntentKind.activityPlanForecast:
      case ParsedIntentKind.batteryStretchGoal:
      case ParsedIntentKind.unknownOrAmbiguous:
        // Activity planning, stretch checks & clarifications are handled by the
        // stateful orchestrator loop so draft IDs and chips stay synchronized.
        return const AssistantModelPlan();
    }
  }
}
