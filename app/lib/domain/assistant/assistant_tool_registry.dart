import '../models/mission_plan.dart';
import '../models/provenance.dart';
import '../ports/safe_action_port.dart';
import 'assistant_models.dart';

/// Typed result envelope returned by any allowlisted tool execution.
class AssistantToolExecutionResult {
  const AssistantToolExecutionResult({
    required this.toolName,
    required this.ok,
    required this.summary,
    required this.payload,
    this.provenanceTags = const [],
    this.forecastAttachment,
    this.routeNavigated,
    this.handoffTarget,
    this.errorCode,
  });

  final String toolName;
  final bool ok;
  final String summary;
  final Map<String, Object?> payload;
  final List<ProvenanceKind> provenanceTags;
  final AssistantForecastAttachment? forecastAttachment;
  final AssistantAllowedRoute? routeNavigated;
  final SettingsTarget? handoffTarget;
  final String? errorCode;
}

/// Abstract port connecting the pure-domain [AssistantOrchestrator] and
/// [AssistantToolRegistry] to existing BatteryTwin use cases.
abstract interface class AssistantToolGateway {
  Future<AssistantToolExecutionResult> getLiveBatteryState();

  Future<AssistantToolExecutionResult> getRecentBatteryTrend();

  Future<AssistantToolExecutionResult> draftActivityPlan({
    required String draftId,
    required String title,
    required List<Map<String, Object?>> segments,
    required int reserveSocPct,
    int? horizonMin,
    required bool saveToDatabase,
  });

  Future<AssistantToolExecutionResult> runBatteryForecast({
    MissionPlan? overridePlan,
  });

  Future<AssistantToolExecutionResult> comparePlanScenario({
    required String changeCode,
    MissionPlan? overridePlan,
  });

  Future<AssistantToolExecutionResult> getSafeRecommendations({
    MissionPlan? overridePlan,
  });

  Future<AssistantToolExecutionResult> navigateTo({
    required AssistantAllowedRoute route,
  });

  Future<AssistantToolExecutionResult> readOrUpdatePreference({
    required AssistantPreferenceKey key,
    required bool isUpdate,
    Object? value,
  });

  Future<AssistantToolExecutionResult> openAndroidSettings({
    required SettingsTarget target,
  });

  Future<AssistantToolExecutionResult> readHistorySummary();
}

/// Schema contract for one allowlisted BatteryTwin tool.
class AssistantToolDefinition {
  const AssistantToolDefinition({
    required this.name,
    required this.description,
    required this.category,
    required this.defaultConfirmationLevel,
    required this.requiredKeys,
    required this.optionalKeys,
  });

  final String name;
  final String description;
  final AssistantToolCategory category;
  final AssistantConfirmationLevel defaultConfirmationLevel;
  final Set<String> requiredKeys;
  final Set<String> optionalKeys;

  Set<String> get allowedKeys => {...requiredKeys, ...optionalKeys};
}

/// Schema validation outcome before dispatch.
class ToolValidationOutcome {
  const ToolValidationOutcome._({
    required this.isValid,
    this.definition,
    this.confirmationLevel = AssistantConfirmationLevel.none,
    this.errorMessage,
    this.normalizedArgs = const {},
  });

  factory ToolValidationOutcome.valid({
    required AssistantToolDefinition definition,
    required AssistantConfirmationLevel confirmationLevel,
    required Map<String, Object?> normalizedArgs,
  }) => ToolValidationOutcome._(
    isValid: true,
    definition: definition,
    confirmationLevel: confirmationLevel,
    normalizedArgs: normalizedArgs,
  );

  factory ToolValidationOutcome.invalid(String reason) =>
      ToolValidationOutcome._(isValid: false, errorMessage: reason);

  final bool isValid;
  final AssistantToolDefinition? definition;
  final AssistantConfirmationLevel confirmationLevel;
  final String? errorMessage;
  final Map<String, Object?> normalizedArgs;
}

/// Strict allowlist of the 10 real BatteryTwin tools.
///
/// Explicitly excludes force-stopping apps, toggling Android Battery Saver
/// directly, altering third-party apps, silent data erasure, granting
/// permissions, raw SQL, shell commands, or arbitrary URL launching.
abstract final class AssistantToolRegistry {
  static const List<String> whatIfSupportedCodes = [
    'offline_wifi_prep',
    'video_4k_to_1080p',
    'cap_brightness',
    'defer_deferrable',
    'weak_signal',
  ];

  static final Map<String, AssistantToolDefinition> definitions = {
    'get_live_battery_state': const AssistantToolDefinition(
      name: 'get_live_battery_state',
      description:
          'Reads current snapshot, freshness, provenance, and missing-signal reasons.',
      category: AssistantToolCategory.readOnly,
      defaultConfirmationLevel: AssistantConfirmationLevel.none,
      requiredKeys: {},
      optionalKeys: {},
    ),
    'get_recent_battery_trend': const AssistantToolDefinition(
      name: 'get_recent_battery_trend',
      description:
          'Reads local trailing discharge aggregate without extrapolating insufficient data.',
      category: AssistantToolCategory.readOnly,
      defaultConfirmationLevel: AssistantConfirmationLevel.none,
      requiredKeys: {},
      optionalKeys: {},
    ),
    'draft_activity_plan': const AssistantToolDefinition(
      name: 'draft_activity_plan',
      description:
          'Converts named activities/durations into an unsaved plan draft.',
      category: AssistantToolCategory.draft,
      defaultConfirmationLevel: AssistantConfirmationLevel.reviewableDraft,
      requiredKeys: {'draft_id', 'title', 'segments', 'reserve_soc_pct'},
      optionalKeys: {'horizon_min', 'save_to_db'},
    ),
    'run_battery_forecast': const AssistantToolDefinition(
      name: 'run_battery_forecast',
      description:
          'Runs deterministic ForecastEngine on current snapshot and confirmed plan.',
      category: AssistantToolCategory.forecastOrSimulation,
      defaultConfirmationLevel: AssistantConfirmationLevel.none,
      requiredKeys: {},
      optionalKeys: {'draft_id'},
    ),
    'compare_plan_scenario': const AssistantToolDefinition(
      name: 'compare_plan_scenario',
      description:
          'Calls WhatIfSimulator returning changed assumptions, protected tasks, and simulated delta.',
      category: AssistantToolCategory.forecastOrSimulation,
      defaultConfirmationLevel: AssistantConfirmationLevel.none,
      requiredKeys: {'change_code'},
      optionalKeys: {'draft_id'},
    ),
    'get_safe_recommendations': const AssistantToolDefinition(
      name: 'get_safe_recommendations',
      description:
          'Calls PolicyEngine returning ranked action tiers and tradeoffs.',
      category: AssistantToolCategory.forecastOrSimulation,
      defaultConfirmationLevel: AssistantConfirmationLevel.none,
      requiredKeys: {},
      optionalKeys: {'draft_id'},
    ),
    'navigate_to': const AssistantToolDefinition(
      name: 'navigate_to',
      description: 'Navigates strictly to known Stay On routes.',
      category: AssistantToolCategory.navigation,
      defaultConfirmationLevel: AssistantConfirmationLevel.none,
      requiredKeys: {'route'},
      optionalKeys: {},
    ),
    'read_or_update_preference': const AssistantToolDefinition(
      name: 'read_or_update_preference',
      description:
          'Reads or proposes updates to allowlisted Stay On Settings/Alert preferences.',
      category: AssistantToolCategory.preferenceUpdate,
      defaultConfirmationLevel: AssistantConfirmationLevel.none,
      requiredKeys: {'operation', 'key'},
      optionalKeys: {'value'},
    ),
    'open_android_settings': const AssistantToolDefinition(
      name: 'open_android_settings',
      description:
          'Opens one supported Android Settings target after user confirmation.',
      category: AssistantToolCategory.osSettingsHandoff,
      defaultConfirmationLevel: AssistantConfirmationLevel.explicitConfirmation,
      requiredKeys: {'target'},
      optionalKeys: {},
    ),
    'read_history_summary': const AssistantToolDefinition(
      name: 'read_history_summary',
      description:
          'Reads minimal local calibration and verified-run summary aggregates.',
      category: AssistantToolCategory.readOnly,
      defaultConfirmationLevel: AssistantConfirmationLevel.none,
      requiredKeys: {},
      optionalKeys: {},
    ),
  };

  static bool isAllowlisted(String toolName) =>
      definitions.containsKey(toolName.trim());

  /// Strictly validates tool name, required keys, no unknown keys, and typed
  /// scalar/nested values before computing required confirmation gate.
  static ToolValidationOutcome validateCall(
    String rawToolName,
    Map<String, Object?> args,
  ) {
    final toolName = rawToolName.trim();
    final def = definitions[toolName];
    if (def == null) {
      return ToolValidationOutcome.invalid(
        'Tool "$rawToolName" is not allowlisted by Stay On.',
      );
    }

    for (final k in def.requiredKeys) {
      if (!args.containsKey(k) || args[k] == null) {
        return ToolValidationOutcome.invalid(
          'Missing required argument "$k" for $toolName.',
        );
      }
    }

    for (final k in args.keys) {
      if (!def.allowedKeys.contains(k)) {
        return ToolValidationOutcome.invalid(
          'Unsupported argument "$k" for $toolName.',
        );
      }
    }

    final normalized = Map<String, Object?>.from(args);
    var confirmation = def.defaultConfirmationLevel;

    switch (toolName) {
      case 'draft_activity_plan':
        final draftId = args['draft_id'];
        final title = args['title'];
        final reserve = args['reserve_soc_pct'];
        final segs = args['segments'];
        final saveToDb = args['save_to_db'] ?? false;
        if (draftId is! String || draftId.trim().isEmpty) {
          return ToolValidationOutcome.invalid('draft_id must be a string.');
        }
        if (title is! String || title.trim().isEmpty) {
          return ToolValidationOutcome.invalid('title must be a string.');
        }
        if (reserve is! int || reserve < 5 || reserve > 50) {
          return ToolValidationOutcome.invalid(
            'reserve_soc_pct must be an integer in 5..50.',
          );
        }
        if (segs is! List || segs.isEmpty || segs.length > 10) {
          return ToolValidationOutcome.invalid(
            'segments must be a non-empty list of 1..10 segments.',
          );
        }
        int totalDur = 0;
        for (final item in segs) {
          if (item is! Map) {
            return ToolValidationOutcome.invalid('Each segment must be a map.');
          }
          final archRaw = item['archetype'];
          final durRaw = item['duration_min'];
          if (archRaw is! String ||
              ActivityArchetype.tryParse(archRaw) == null) {
            return ToolValidationOutcome.invalid(
              'Segment archetype "$archRaw" is invalid.',
            );
          }
          if (durRaw is! int || durRaw < 1 || durRaw > 1440) {
            return ToolValidationOutcome.invalid(
              'Segment duration_min must be in 1..1440.',
            );
          }
          totalDur += durRaw;
        }
        if (totalDur > 1440) {
          return ToolValidationOutcome.invalid(
            'Total segment duration ($totalDur min) exceeds 1440 min limit.',
          );
        }
        final horizonArg = args['horizon_min'];
        if (horizonArg != null &&
            (horizonArg is! int ||
                horizonArg < totalDur ||
                horizonArg > 1440)) {
          return ToolValidationOutcome.invalid(
            'horizon_min must be an integer >= total segment duration ($totalDur min) and <= 1440 min.',
          );
        }
        if (saveToDb is! bool) {
          return ToolValidationOutcome.invalid('save_to_db must be a boolean.');
        }
        if (saveToDb) {
          confirmation = AssistantConfirmationLevel.explicitConfirmation;
        }
        normalized['save_to_db'] = saveToDb;
        break;

      case 'compare_plan_scenario':
        final code = args['change_code'];
        if (code is! String || !whatIfSupportedCodes.contains(code)) {
          return ToolValidationOutcome.invalid(
            'Unsupported What-If scenario "$code".',
          );
        }
        break;

      case 'navigate_to':
        final routeRaw = args['route'];
        if (routeRaw is! String ||
            AssistantAllowedRoute.tryParse(routeRaw) == null) {
          return ToolValidationOutcome.invalid(
            'Unknown navigation route "$routeRaw".',
          );
        }
        break;

      case 'read_or_update_preference':
        final op = args['operation'];
        final keyRaw = args['key'];
        if (op != 'read' && op != 'update') {
          return ToolValidationOutcome.invalid(
            'operation must be "read" or "update".',
          );
        }
        final prefKey = keyRaw is String
            ? AssistantPreferenceKey.tryParse(keyRaw)
            : null;
        if (prefKey == null) {
          return ToolValidationOutcome.invalid(
            'Unsupported preference key "$keyRaw".',
          );
        }
        if (op == 'update') {
          if (!args.containsKey('value') || args['value'] == null) {
            return ToolValidationOutcome.invalid(
              'Updating $keyRaw requires "value".',
            );
          }
          if (!_isValidPrefValue(prefKey, args['value'])) {
            return ToolValidationOutcome.invalid(
              'Invalid value "${args['value']}" for $keyRaw.',
            );
          }
          confirmation = AssistantConfirmationLevel.explicitConfirmation;
        }
        break;

      case 'open_android_settings':
        final targetRaw = args['target'];
        if (targetRaw is! String ||
            SettingsTargetAssistantLookup.tryParse(targetRaw) == null) {
          return ToolValidationOutcome.invalid(
            'Unsupported Android Settings target "$targetRaw".',
          );
        }
        confirmation = AssistantConfirmationLevel.explicitConfirmation;
        break;
    }

    return ToolValidationOutcome.valid(
      definition: def,
      confirmationLevel: confirmation,
      normalizedArgs: normalized,
    );
  }

  static bool _isValidPrefValue(AssistantPreferenceKey key, Object? val) {
    if (key == AssistantPreferenceKey.themeMode) {
      return val is String && const {'system', 'light', 'dark'}.contains(val);
    }
    return val is bool;
  }

  /// Dispatches an already-validated and authorization-checked tool call.
  static Future<AssistantToolExecutionResult> execute({
    required AssistantToolGateway gateway,
    required String toolName,
    required Map<String, Object?> args,
    required bool userConfirmed,
    MissionPlan? activeDraftOverride,
  }) async {
    final check = validateCall(toolName, args);
    if (!check.isValid) {
      return AssistantToolExecutionResult(
        toolName: toolName,
        ok: false,
        summary: check.errorMessage ?? 'Invalid tool arguments.',
        payload: {'error': check.errorMessage},
        errorCode: 'INVALID_TOOL_ARGUMENTS',
      );
    }
    if (check.confirmationLevel ==
            AssistantConfirmationLevel.explicitConfirmation &&
        !userConfirmed) {
      return AssistantToolExecutionResult(
        toolName: toolName,
        ok: false,
        summary: 'Confirmation required before executing $toolName.',
        payload: {'requires_confirmation': true},
        errorCode: 'CONFIRMATION_REQUIRED',
      );
    }

    final nArgs = check.normalizedArgs;
    switch (toolName) {
      case 'get_live_battery_state':
        return gateway.getLiveBatteryState();
      case 'get_recent_battery_trend':
        return gateway.getRecentBatteryTrend();
      case 'draft_activity_plan':
        final rawSegs = (nArgs['segments'] as List)
            .cast<Map<String, Object?>>();
        return gateway.draftActivityPlan(
          draftId: nArgs['draft_id'] as String,
          title: nArgs['title'] as String,
          segments: rawSegs,
          reserveSocPct: nArgs['reserve_soc_pct'] as int,
          horizonMin: nArgs['horizon_min'] as int?,
          saveToDatabase: nArgs['save_to_db'] as bool? ?? false,
        );
      case 'run_battery_forecast':
        return gateway.runBatteryForecast(overridePlan: activeDraftOverride);
      case 'compare_plan_scenario':
        return gateway.comparePlanScenario(
          changeCode: nArgs['change_code'] as String,
          overridePlan: activeDraftOverride,
        );
      case 'get_safe_recommendations':
        return gateway.getSafeRecommendations(
          overridePlan: activeDraftOverride,
        );
      case 'navigate_to':
        final route = AssistantAllowedRoute.tryParse(nArgs['route'] as String)!;
        return gateway.navigateTo(route: route);
      case 'read_or_update_preference':
        final prefKey = AssistantPreferenceKey.tryParse(
          nArgs['key'] as String,
        )!;
        final isUpdate = nArgs['operation'] == 'update';
        return gateway.readOrUpdatePreference(
          key: prefKey,
          isUpdate: isUpdate,
          value: nArgs['value'],
        );
      case 'open_android_settings':
        final target = SettingsTargetAssistantLookup.tryParse(
          nArgs['target'] as String,
        )!;
        return gateway.openAndroidSettings(target: target);
      case 'read_history_summary':
        return gateway.readHistorySummary();
      default:
        return AssistantToolExecutionResult(
          toolName: toolName,
          ok: false,
          summary: 'Tool "$toolName" is not implemented.',
          payload: const {},
          errorCode: 'UNKNOWN_TOOL',
        );
    }
  }
}
