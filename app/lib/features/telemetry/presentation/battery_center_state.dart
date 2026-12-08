import 'package:equatable/equatable.dart';

import '../../../domain/forecast/forecast_models.dart';
import '../../../domain/models/calibration_profile.dart';
import '../../../domain/models/device_capability_profile.dart';
import '../../../domain/models/provenanced_value.dart';
import '../../../domain/models/telemetry_snapshot.dart';
import '../../../domain/ports/safe_action_port.dart';
import '../../../domain/ports/telemetry_port.dart';
import '../../../domain/replay/deterministic_replay_provider.dart';

enum TelemetryMode { liveDevice, replayScenario }

class SelfSaverTransitionLog extends Equatable {
  const SelfSaverTransitionLog({
    required this.enabled,
    required this.previousPollingSec,
    required this.currentPollingSec,
    required this.requiresChargingBackground,
    required this.reducedMotionApplied,
    required this.recordedAtEpochMs,
    required this.statusLabel,
  });

  final bool enabled;
  final int previousPollingSec;
  final int currentPollingSec;
  final bool requiresChargingBackground;
  final bool reducedMotionApplied;
  final int recordedAtEpochMs;
  final String statusLabel;

  @override
  List<Object?> get props => [
    enabled,
    previousPollingSec,
    currentPollingSec,
    requiresChargingBackground,
    reducedMotionApplied,
    recordedAtEpochMs,
    statusLabel,
  ];
}

class BatteryCenterUiState extends Equatable {
  const BatteryCenterUiState({
    this.isLoading = true,
    this.errorMessage,
    this.mode = TelemetryMode.liveDevice,
    this.activeReplayScenario = ReplayScenarioId.navCamera4k90m,
    this.capabilities,
    this.snapshot,
    this.trailingSamples = const [],
    this.baseline,
    this.calibration,
    this.isStayOnSaverOn = false,
    this.lastSaverTransition,
    this.onboardingDismissed = false,
    this.settingsFeedbackMessage,
    this.settingsIntentUnavailable = false,
    this.liveOsPowerSaveObserved,
    this.lastUpdatedNowEpochMs = 0,
    this.isFirstRunCheck = false,
    this.previousObservationEpochMs,
    this.historyGapMs,
    this.backgroundMeta,
  });

  final bool isLoading;
  final String? errorMessage;
  final TelemetryMode mode;
  final ReplayScenarioId activeReplayScenario;
  final DeviceCapabilityProfile? capabilities;
  final TelemetrySnapshot? snapshot;
  final List<TelemetrySnapshot> trailingSamples;
  final BaselineProjection? baseline;
  final CalibrationProfile? calibration;
  final bool isStayOnSaverOn;
  final SelfSaverTransitionLog? lastSaverTransition;
  final bool onboardingDismissed;
  final String? settingsFeedbackMessage;
  final bool settingsIntentUnavailable;
  final bool? liveOsPowerSaveObserved;
  final int lastUpdatedNowEpochMs;
  final bool isFirstRunCheck;
  final int? previousObservationEpochMs;
  final int? historyGapMs;
  final BackgroundCheckInMeta? backgroundMeta;

  bool get hasHistoryGap => historyGapMs != null && historyGapMs! > 0;
  bool get isBackgroundCheckInScheduled => backgroundMeta?.isScheduled ?? false;

  ProvenancedValue<double>? get derivedInstantPowerMw {
    final s = snapshot;
    final c = capabilities;
    if (s == null || c == null) return null;
    return PowerDerivation.deriveValidatedInstantPowerMw(
      snapshot: s,
      capabilities: c,
    );
  }

  BatteryCenterUiState copyWith({
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
    TelemetryMode? mode,
    ReplayScenarioId? activeReplayScenario,
    DeviceCapabilityProfile? capabilities,
    TelemetrySnapshot? snapshot,
    List<TelemetrySnapshot>? trailingSamples,
    BaselineProjection? baseline,
    bool clearBaseline = false,
    CalibrationProfile? calibration,
    bool? isStayOnSaverOn,
    SelfSaverTransitionLog? lastSaverTransition,
    bool clearSaverTransition = false,
    bool? onboardingDismissed,
    String? settingsFeedbackMessage,
    bool clearSettingsFeedback = false,
    bool? settingsIntentUnavailable,
    bool? liveOsPowerSaveObserved,
    int? lastUpdatedNowEpochMs,
    bool? isFirstRunCheck,
    int? previousObservationEpochMs,
    int? historyGapMs,
    bool clearHistoryGap = false,
    BackgroundCheckInMeta? backgroundMeta,
  }) {
    return BatteryCenterUiState(
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      mode: mode ?? this.mode,
      activeReplayScenario: activeReplayScenario ?? this.activeReplayScenario,
      capabilities: capabilities ?? this.capabilities,
      snapshot: snapshot ?? this.snapshot,
      trailingSamples: trailingSamples ?? this.trailingSamples,
      baseline: clearBaseline ? null : (baseline ?? this.baseline),
      calibration: calibration ?? this.calibration,
      isStayOnSaverOn: isStayOnSaverOn ?? this.isStayOnSaverOn,
      lastSaverTransition: clearSaverTransition
          ? null
          : (lastSaverTransition ?? this.lastSaverTransition),
      onboardingDismissed: onboardingDismissed ?? this.onboardingDismissed,
      settingsFeedbackMessage: clearSettingsFeedback
          ? null
          : (settingsFeedbackMessage ?? this.settingsFeedbackMessage),
      settingsIntentUnavailable:
          settingsIntentUnavailable ?? this.settingsIntentUnavailable,
      liveOsPowerSaveObserved:
          liveOsPowerSaveObserved ?? this.liveOsPowerSaveObserved,
      lastUpdatedNowEpochMs:
          lastUpdatedNowEpochMs ?? this.lastUpdatedNowEpochMs,
      isFirstRunCheck: isFirstRunCheck ?? this.isFirstRunCheck,
      previousObservationEpochMs:
          previousObservationEpochMs ?? this.previousObservationEpochMs,
      historyGapMs: clearHistoryGap
          ? null
          : (historyGapMs ?? this.historyGapMs),
      backgroundMeta: backgroundMeta ?? this.backgroundMeta,
    );
  }

  @override
  List<Object?> get props => [
    isLoading,
    errorMessage,
    mode,
    activeReplayScenario,
    capabilities,
    snapshot,
    trailingSamples,
    baseline,
    calibration,
    isStayOnSaverOn,
    lastSaverTransition,
    onboardingDismissed,
    settingsFeedbackMessage,
    settingsIntentUnavailable,
    liveOsPowerSaveObserved,
    lastUpdatedNowEpochMs,
    isFirstRunCheck,
    previousObservationEpochMs,
    historyGapMs,
    backgroundMeta,
  ];
}
