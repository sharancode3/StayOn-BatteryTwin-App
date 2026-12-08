import 'dart:async';
import 'dart:convert';

import '../ports/local_language_model_port.dart';
import 'assistant_model_provider.dart';

/// Bridges an optional [LocalLanguageModelPort] behind [AssistantModelProvider]
/// while enforcing user opt-in, low-battery/thermal guardrails, strict JSON
/// schema validation, timeout/cancellation bounds, and instant deterministic fallback.
class PortBackedLocalAssistantModel implements AssistantModelProvider {
  PortBackedLocalAssistantModel({
    required this.port,
    required this.isOptedIn,
    required this.allowLowBatteryOverride,
    this.fallback = const DeterministicRuleAssistantModel(),
  });

  final LocalLanguageModelPort port;
  final bool Function() isOptedIn;
  final bool Function() allowLowBatteryOverride;
  final AssistantModelProvider fallback;

  @override
  String get providerId => 'local-llm-port-v1';

  @override
  bool get usesLocalLlm => isOptedIn();

  @override
  Future<AssistantModelPlan?> planTurn({
    required AssistantPromptBundle prompt,
  }) async {
    if (!isOptedIn()) {
      return fallback.planTurn(prompt: prompt);
    }

    final guardrailReason = LocalModelGuardrailEvaluator.evaluateSkipReason(
      snapshot: prompt.contextSummary.snapshot,
      allowLowBatteryOverride: allowLowBatteryOverride(),
    );
    if (guardrailReason != null) {
      return null;
    }

    final status = await port.prepareIfEligible(optedIn: true);
    if (status.state != LocalModelAvailabilityState.ready) {
      return null;
    }

    final compactPromptPayload = jsonEncode({
      'message': prompt.userMessage,
      'route': prompt.contextSummary.currentRoute,
      'tools': prompt.allowlistedToolNames,
      'max_output_tokens': prompt.budget.maxOutputTokens,
    });

    // Leave headroom before the outer orchestrator deadline so timeout cleanly
    // invokes port.cancelActive() rather than racing the outer Future.timeout.
    final Duration innerTimeout =
        prompt.budget.modelTimeout > const Duration(milliseconds: 30)
        ? Duration(
            milliseconds: (prompt.budget.modelTimeout.inMilliseconds * 4) ~/ 5,
          )
        : prompt.budget.modelTimeout;

    try {
      final rawJson = await port
          .generateStructuredPlanJson(
            promptJson: compactPromptPayload,
            timeout: innerTimeout,
          )
          .timeout(innerTimeout);
      if (rawJson == null) return null;
      return AssistantModelPlan.tryParseJson(rawJson, budget: prompt.budget);
    } on TimeoutException {
      await port.cancelActive();
      return null;
    } catch (_) {
      return null;
    }
  }
}
