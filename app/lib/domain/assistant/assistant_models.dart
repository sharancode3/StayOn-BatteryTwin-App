import 'package:equatable/equatable.dart';

import '../evidence/evidence_evaluator.dart';
import '../forecast/forecast_models.dart';
import '../models/calibration_profile.dart';
import '../models/device_capability_profile.dart';
import '../models/mission_plan.dart';
import '../models/provenance.dart';
import '../models/telemetry_snapshot.dart';
import '../policy/what_if_models.dart';
import '../ports/safe_action_port.dart';

/// Safety category classifying every tool in [AssistantToolRegistry].
enum AssistantToolCategory {
  readOnly('READ_ONLY'),
  draft('DRAFT'),
  forecastOrSimulation('FORECAST_SIMULATION'),
  navigation('NAVIGATION'),
  preferenceUpdate('PREFERENCE_UPDATE'),
  osSettingsHandoff('OS_SETTINGS_HANDOFF');

  const AssistantToolCategory(this.code);
  final String code;
}

/// Gate determining whether an assistant tool can execute immediately or waits
/// for user preview/confirmation.
enum AssistantConfirmationLevel {
  /// Safe read-only query or route navigation; never mutates state.
  none('NONE'),

  /// Builds/updates an unsaved reviewable draft plan in memory; never persists.
  reviewableDraft('REVIEWABLE_DRAFT'),

  /// Consequential action (saving plan, updating preferences/alerts, opening
  /// Android Settings) that always requires explicit user confirmation.
  explicitConfirmation('EXPLICIT_CONFIRMATION');

  const AssistantConfirmationLevel(this.code);
  final String code;
}

enum AssistantTurnRole { user, assistant }

enum AssistantTurnStatus {
  answered,
  awaitingClarification,
  awaitingConfirmation,
  blockedStale,
  blockedUnavailable,
  fallbackError,
}

/// Canonical generic activity archetypes mapped from user/app labels.
///
/// App names remain strictly user-entered labels, never measured per-app
/// watt-hour telemetry.
enum ActivityArchetype {
  streamingVideo(
    'streaming_video',
    'Streaming video',
    MissionTaskType.streaming,
    CameraTier.none,
  ),
  navigation(
    'navigation',
    'Navigation',
    MissionTaskType.navigation,
    CameraTier.none,
  ),
  videoCall(
    'video_call',
    'Video call',
    MissionTaskType.cameraVideo,
    CameraTier.photoPreview,
  ),
  socialFeed(
    'social_feed',
    'Social / Browsing',
    MissionTaskType.socialBrowsing,
    CameraTier.none,
  ),
  camera(
    'camera',
    'Camera / Video',
    MissionTaskType.cameraVideo,
    CameraTier.video1080p,
  ),
  audio('audio', 'Voice / Audio', MissionTaskType.voiceAudio, CameraTier.none),
  game(
    'game',
    'Heavy Game / 3D compute',
    MissionTaskType.cameraVideo,
    CameraTier.none,
  ),
  standby(
    'standby',
    'Standby / Screen off',
    MissionTaskType.standby,
    CameraTier.none,
  );

  const ActivityArchetype(
    this.code,
    this.label,
    this.missionTaskType,
    this.defaultCameraTier,
  );

  final String code;
  final String label;
  final MissionTaskType missionTaskType;
  final CameraTier defaultCameraTier;

  static ActivityArchetype? tryParse(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final v in values) {
      if (v.code == normalized || v.name.toLowerCase() == normalized) {
        return v;
      }
    }
    return null;
  }
}

/// Hard safety budgets bounding prompt history, generated output tokens,
/// retries, and model wait time.
class AssistantBudgetConfig extends Equatable {
  const AssistantBudgetConfig({
    this.maxTurnsInContext = 8,
    this.maxOutputTokens = 512,
    this.maxRetries = 1,
    this.modelTimeout = const Duration(seconds: 4),
    this.maxToolCallsPerTurn = 3,
  });

  final int maxTurnsInContext;
  final int maxOutputTokens;
  final int maxRetries;
  final Duration modelTimeout;
  final int maxToolCallsPerTurn;

  @override
  List<Object?> get props => [
    maxTurnsInContext,
    maxOutputTokens,
    maxRetries,
    modelTimeout,
    maxToolCallsPerTurn,
  ];
}

class AssistantClarificationChip extends Equatable {
  const AssistantClarificationChip({
    required this.id,
    required this.label,
    required this.fieldKey,
    required this.value,
  });

  final String id;
  final String label;
  final String fieldKey;
  final String value;

  @override
  List<Object?> get props => [id, label, fieldKey, value];
}

class AssistantClarificationPrompt extends Equatable {
  const AssistantClarificationPrompt({
    required this.clarificationId,
    required this.fieldKey,
    required this.question,
    required this.options,
    this.allowFreeText = true,
    this.editableDefaultsNote,
  });

  final String clarificationId;
  final String fieldKey;
  final String question;
  final List<AssistantClarificationChip> options;
  final bool allowFreeText;
  final String? editableDefaultsNote;

  @override
  List<Object?> get props => [
    clarificationId,
    fieldKey,
    question,
    options,
    allowFreeText,
    editableDefaultsNote,
  ];
}

class AssistantToolCallProposal extends Equatable {
  const AssistantToolCallProposal({
    required this.callId,
    required this.toolName,
    required this.arguments,
    required this.category,
    required this.confirmationLevel,
    required this.previewSummary,
  });

  final String callId;
  final String toolName;
  final Map<String, Object?> arguments;
  final AssistantToolCategory category;
  final AssistantConfirmationLevel confirmationLevel;
  final String previewSummary;

  @override
  List<Object?> get props => [
    callId,
    toolName,
    arguments,
    category,
    confirmationLevel,
    previewSummary,
  ];
}

/// Validated forecast artifact attached directly to assistant responses.
/// Numbers always come directly from [forecast]; never model-generated.
/// Unsaved editable draft prepared for user review BEFORE executing `ForecastEngine`.
class AssistantDraftAttachment extends Equatable {
  const AssistantDraftAttachment({
    required this.plan,
    required this.capturedAtEpochMs,
    required this.freshnessState,
    required this.sourceType,
    required this.measuredSummary,
    this.assumptionsSummary,
    this.isReplay = false,
    this.saveRequestedAfterForecast = false,
  });

  final MissionPlan plan;
  final int capturedAtEpochMs;
  final FreshnessState freshnessState;
  final TelemetrySource sourceType;
  final String measuredSummary;
  final String? assumptionsSummary;
  final bool isReplay;
  final bool saveRequestedAfterForecast;

  @override
  List<Object?> get props => [
    plan,
    capturedAtEpochMs,
    freshnessState,
    sourceType,
    measuredSummary,
    assumptionsSummary,
    isReplay,
    saveRequestedAfterForecast,
  ];
}

class AssistantForecastAttachment extends Equatable {
  const AssistantForecastAttachment({
    required this.forecast,
    required this.plan,
    required this.capturedAtEpochMs,
    required this.freshnessState,
    required this.sourceType,
    required this.assumptions,
    required this.segmentDrivers,
    this.whatIfComparison,
    this.recommendations = const [],
    this.measuredSummary,
    this.userAssumptionsSummary,
    this.intervalDisclaimer,
  });

  final MissionForecastResult forecast;
  final MissionPlan plan;
  final int capturedAtEpochMs;
  final FreshnessState freshnessState;
  final TelemetrySource sourceType;
  final List<String> assumptions;
  final List<String> segmentDrivers;
  final WhatIfScenarioResult? whatIfComparison;
  final List<PolicyRecommendation> recommendations;
  final String? measuredSummary;
  final String? userAssumptionsSummary;
  final String? intervalDisclaimer;

  @override
  List<Object?> get props => [
    forecast,
    plan,
    capturedAtEpochMs,
    freshnessState,
    sourceType,
    assumptions,
    segmentDrivers,
    whatIfComparison,
    recommendations,
    measuredSummary,
    userAssumptionsSummary,
    intervalDisclaimer,
  ];
}

/// Redacted local audit entry for consequential proposed or executed tool calls.
/// Never stores raw user chat text, PII, or raw sample tables.
class AssistantAuditEntry extends Equatable {
  const AssistantAuditEntry({
    required this.auditId,
    required this.timestampEpochMs,
    required this.toolName,
    required this.category,
    required this.confirmationLevel,
    required this.outcome,
    required this.redactedSummary,
  });

  final String auditId;
  final int timestampEpochMs;
  final String toolName;
  final AssistantToolCategory category;
  final AssistantConfirmationLevel confirmationLevel;
  final String outcome;
  final String redactedSummary;

  @override
  List<Object?> get props => [
    auditId,
    timestampEpochMs,
    toolName,
    category,
    confirmationLevel,
    outcome,
    redactedSummary,
  ];
}

/// Minimal context handed to the assistant from current screen & app providers.
class AssistantContextSummary extends Equatable {
  const AssistantContextSummary({
    required this.currentRoute,
    required this.snapshot,
    required this.capabilities,
    required this.calibration,
    required this.trailingSamples,
    required this.activePlan,
    required this.latestForecast,
    required this.isStayOnSaverOn,
    required this.themeModeName,
    required this.reducedMotion,
    required this.backgroundCheckInOptIn,
    required this.assistantLocalModelOptIn,
    required this.alertsEnabledCount,
    this.historyMetrics,
    this.replayScenarioTitle,
  });

  final String currentRoute;
  final TelemetrySnapshot? snapshot;
  final DeviceCapabilityProfile? capabilities;
  final CalibrationProfile? calibration;
  final List<TelemetrySnapshot> trailingSamples;
  final MissionPlan activePlan;
  final MissionForecastResult? latestForecast;
  final bool isStayOnSaverOn;
  final String themeModeName;
  final bool reducedMotion;
  final bool backgroundCheckInOptIn;
  final bool assistantLocalModelOptIn;
  final int alertsEnabledCount;
  final MeasuredEvidenceMetrics? historyMetrics;
  final String? replayScenarioTitle;

  bool get isReplayActive =>
      snapshot?.sourceType == TelemetrySource.replayScenario;

  @override
  List<Object?> get props => [
    currentRoute,
    snapshot,
    capabilities,
    calibration,
    trailingSamples,
    activePlan,
    latestForecast,
    isStayOnSaverOn,
    themeModeName,
    reducedMotion,
    backgroundCheckInOptIn,
    assistantLocalModelOptIn,
    alertsEnabledCount,
    historyMetrics,
    replayScenarioTitle,
  ];
}

class AssistantPendingDraftState extends Equatable {
  const AssistantPendingDraftState({
    required this.draftId,
    required this.title,
    required this.segments,
    required this.reserveSocPct,
    required this.unresolvedClarifications,
    this.networkAssumption,
    this.brightnessAssumption,
    this.videoQualityNote,
    this.thermalAssumption,
    this.horizonMin,
    this.isChargingPlanNotice = false,
  });

  final String draftId;
  final String title;
  final List<ParsedActivityItem> segments;
  final int reserveSocPct;
  final List<AssistantClarificationPrompt> unresolvedClarifications;
  final NetworkSignalTier? networkAssumption;
  final BrightnessTier? brightnessAssumption;
  final String? videoQualityNote;
  final ThermalAssumption? thermalAssumption;
  final int? horizonMin;
  final bool isChargingPlanNotice;

  AssistantPendingDraftState copyWith({
    String? title,
    List<ParsedActivityItem>? segments,
    int? reserveSocPct,
    List<AssistantClarificationPrompt>? unresolvedClarifications,
    NetworkSignalTier? networkAssumption,
    BrightnessTier? brightnessAssumption,
    String? videoQualityNote,
    ThermalAssumption? thermalAssumption,
    int? horizonMin,
    bool? isChargingPlanNotice,
  }) {
    return AssistantPendingDraftState(
      draftId: draftId,
      title: title ?? this.title,
      segments: segments ?? this.segments,
      reserveSocPct: reserveSocPct ?? this.reserveSocPct,
      unresolvedClarifications:
          unresolvedClarifications ?? this.unresolvedClarifications,
      networkAssumption: networkAssumption ?? this.networkAssumption,
      brightnessAssumption: brightnessAssumption ?? this.brightnessAssumption,
      videoQualityNote: videoQualityNote ?? this.videoQualityNote,
      thermalAssumption: thermalAssumption ?? this.thermalAssumption,
      horizonMin: horizonMin ?? this.horizonMin,
      isChargingPlanNotice: isChargingPlanNotice ?? this.isChargingPlanNotice,
    );
  }

  @override
  List<Object?> get props => [
    draftId,
    title,
    segments,
    reserveSocPct,
    unresolvedClarifications,
    networkAssumption,
    brightnessAssumption,
    videoQualityNote,
    thermalAssumption,
    horizonMin,
    isChargingPlanNotice,
  ];
}

class ParsedActivityItem extends Equatable {
  const ParsedActivityItem({
    required this.userLabel,
    required this.archetype,
    required this.durationMin,
    this.priority = SegmentPriority.normal,
    this.networkSignalTier,
    this.brightnessTier,
    this.cameraTier,
    this.thermalAssumption,
    this.needsArchetypeClarification = false,
    this.needsDurationClarification = false,
  });

  final String userLabel;
  final ActivityArchetype? archetype;
  final int? durationMin;
  final SegmentPriority priority;
  final NetworkSignalTier? networkSignalTier;
  final BrightnessTier? brightnessTier;
  final CameraTier? cameraTier;
  final ThermalAssumption? thermalAssumption;
  final bool needsArchetypeClarification;
  final bool needsDurationClarification;

  ParsedActivityItem copyWith({
    String? userLabel,
    ActivityArchetype? archetype,
    int? durationMin,
    SegmentPriority? priority,
    NetworkSignalTier? networkSignalTier,
    BrightnessTier? brightnessTier,
    CameraTier? cameraTier,
    ThermalAssumption? thermalAssumption,
    bool? needsArchetypeClarification,
    bool? needsDurationClarification,
  }) {
    return ParsedActivityItem(
      userLabel: userLabel ?? this.userLabel,
      archetype: archetype ?? this.archetype,
      durationMin: durationMin ?? this.durationMin,
      priority: priority ?? this.priority,
      networkSignalTier: networkSignalTier ?? this.networkSignalTier,
      brightnessTier: brightnessTier ?? this.brightnessTier,
      cameraTier: cameraTier ?? this.cameraTier,
      thermalAssumption: thermalAssumption ?? this.thermalAssumption,
      needsArchetypeClarification:
          needsArchetypeClarification ?? this.needsArchetypeClarification,
      needsDurationClarification:
          needsDurationClarification ?? this.needsDurationClarification,
    );
  }

  @override
  List<Object?> get props => [
    userLabel,
    archetype,
    durationMin,
    priority,
    networkSignalTier,
    brightnessTier,
    cameraTier,
    thermalAssumption,
    needsArchetypeClarification,
    needsDurationClarification,
  ];
}

class AssistantMessage extends Equatable {
  const AssistantMessage({
    required this.id,
    required this.role,
    required this.text,
    required this.timestampEpochMs,
    this.status = AssistantTurnStatus.answered,
    this.provenanceTags = const [],
    this.draftAttachment,
    this.forecastAttachment,
    this.pendingClarification,
    this.pendingConfirmation,
    this.replaySwitchSuggested = false,
    this.usedFallback = false,
    this.toolResults = const [],
  });

  final String id;
  final AssistantTurnRole role;
  final String text;
  final int timestampEpochMs;
  final AssistantTurnStatus status;
  final List<ProvenanceKind> provenanceTags;
  final AssistantDraftAttachment? draftAttachment;
  final AssistantForecastAttachment? forecastAttachment;
  final AssistantClarificationPrompt? pendingClarification;
  final AssistantToolCallProposal? pendingConfirmation;
  final bool replaySwitchSuggested;
  final bool usedFallback;
  final List<Map<String, Object?>> toolResults;

  @override
  List<Object?> get props => [
    id,
    role,
    text,
    timestampEpochMs,
    status,
    provenanceTags,
    draftAttachment,
    forecastAttachment,
    pendingClarification,
    pendingConfirmation,
    replaySwitchSuggested,
    usedFallback,
    toolResults,
  ];
}

class AssistantSessionState extends Equatable {
  const AssistantSessionState({
    this.messages = const [],
    this.pendingDraft,
    this.pendingConfirmation,
    this.isProcessing = false,
    this.auditLog = const [],
    this.ephemeralNoSave = true,
    this.draftSequence = 0,
  });

  final List<AssistantMessage> messages;
  final AssistantPendingDraftState? pendingDraft;
  final AssistantToolCallProposal? pendingConfirmation;
  final bool isProcessing;
  final List<AssistantAuditEntry> auditLog;
  final bool ephemeralNoSave;
  final int draftSequence;

  AssistantSessionState copyWith({
    List<AssistantMessage>? messages,
    AssistantPendingDraftState? pendingDraft,
    bool clearPendingDraft = false,
    AssistantToolCallProposal? pendingConfirmation,
    bool clearPendingConfirmation = false,
    bool? isProcessing,
    List<AssistantAuditEntry>? auditLog,
    bool? ephemeralNoSave,
    int? draftSequence,
  }) {
    return AssistantSessionState(
      messages: messages ?? this.messages,
      pendingDraft: clearPendingDraft
          ? null
          : (pendingDraft ?? this.pendingDraft),
      pendingConfirmation: clearPendingConfirmation
          ? null
          : (pendingConfirmation ?? this.pendingConfirmation),
      isProcessing: isProcessing ?? this.isProcessing,
      auditLog: auditLog ?? this.auditLog,
      ephemeralNoSave: ephemeralNoSave ?? this.ephemeralNoSave,
      draftSequence: draftSequence ?? this.draftSequence,
    );
  }

  @override
  List<Object?> get props => [
    messages,
    pendingDraft,
    pendingConfirmation,
    isProcessing,
    auditLog,
    ephemeralNoSave,
    draftSequence,
  ];
}

/// Supported preference keys allowlisted for `read_or_update_preference`.
enum AssistantPreferenceKey {
  themeMode('theme_mode'),
  reducedMotion('reduced_motion'),
  stayOnSaver('stay_on_saver'),
  backgroundCheckIn('background_check_in'),
  assistantLocalModel('assistant_local_model'),
  lowBatteryAlert('low_battery_alert'),
  forecastAlert('forecast_alert'),
  tempAlert('temp_alert');

  const AssistantPreferenceKey(this.keyName);
  final String keyName;

  static AssistantPreferenceKey? tryParse(String raw) {
    final norm = raw.trim().toLowerCase();
    for (final v in values) {
      if (v.keyName == norm) return v;
    }
    return null;
  }
}

/// Supported route names allowlisted for `navigate_to`.
enum AssistantAllowedRoute {
  today('/', 'Today'),
  plan('/plan', 'Plan'),
  forecast('/plan/forecast', 'Plan Result'),
  improve('/improve', 'Improve'),
  history('/history', 'History'),
  settings('/settings', 'Settings');

  const AssistantAllowedRoute(this.path, this.label);
  final String path;
  final String label;

  static AssistantAllowedRoute? tryParse(String raw) {
    final norm = raw.trim().toLowerCase();
    for (final v in values) {
      if (v.path == norm || v.label.toLowerCase() == norm || v.name == norm) {
        return v;
      }
    }
    return null;
  }
}

/// Supported OS Settings targets for `open_android_settings`.
extension SettingsTargetAssistantLookup on SettingsTarget {
  static SettingsTarget? tryParse(String raw) {
    final norm = raw.trim().toUpperCase();
    for (final t in SettingsTarget.values) {
      if (t.channelValue == norm || t.name.toUpperCase() == norm) {
        return t;
      }
    }
    return switch (norm) {
      'BATTERY_SAVER' ||
      'POWER_SAVER' ||
      'SAVER' => SettingsTarget.batterySaver,
      'DISPLAY' || 'BRIGHTNESS' || 'SCREEN' => SettingsTarget.display,
      'LOCATION' || 'GPS' => SettingsTarget.location,
      'USAGE_ACCESS' => SettingsTarget.usageAccess,
      'BATTERY_OPTIMIZATION' ||
      'APP_BATTERY_USAGE' ||
      'BACKGROUND_APPS' => SettingsTarget.batteryOptimization,
      'WIFI_NETWORK' || 'WIFI' || 'NETWORK' => SettingsTarget.wifiNetwork,
      _ => null,
    };
  }
}
