/// Canonical provenance, telemetry, mission, forecast, calibration, and policy
/// vocabularies aligned with `03-TRD.md` §4.1 and `05-data-model.md` §4.1–4.2.
enum ProvenanceKind {
  measuredOsApi('measuredOsApi', 'Measured (OS API)'),
  observedProxy('observedProxy', 'Observed Proxy'),
  userEntered('userEntered', 'User-Entered'),
  modelEstimate('modelEstimate', 'Model Estimate'),
  simulated('simulated', 'Simulated'),
  unavailable('unavailable', 'Unavailable');

  const ProvenanceKind(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static ProvenanceKind fromDb(String raw) {
    return values.firstWhere(
      (e) => e.dbValue == raw,
      orElse: () => throw FormatException('Unknown ProvenanceKind: $raw'),
    );
  }
}

enum TelemetrySource {
  liveDevice('LIVE_DEVICE', 'Live device'),
  replayScenario('REPLAY_SCENARIO', 'Replay scenario');

  const TelemetrySource(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static TelemetrySource fromDb(String raw) {
    return values.firstWhere(
      (e) => e.dbValue == raw,
      orElse: () => throw FormatException('Unknown TelemetrySource: $raw'),
    );
  }
}

enum FreshnessState {
  fresh('fresh', 'Fresh'),
  aging('aging', 'Aging'),
  stale('stale', 'Stale');

  const FreshnessState(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static FreshnessState fromDb(String raw) {
    return values.firstWhere(
      (e) => e.dbValue == raw,
      orElse: () => throw FormatException('Unknown FreshnessState: $raw'),
    );
  }
}

enum ChargeState {
  charging('charging', 'Charging'),
  discharging('discharging', 'Discharging'),
  full('full', 'Full'),
  notCharging('notCharging', 'Not charging'),
  unknown('unknown', 'Unknown');

  const ChargeState(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static ChargeState fromDb(String raw) {
    return values.firstWhere(
      (e) => e.dbValue == raw,
      orElse: () => throw FormatException('Unknown ChargeState: $raw'),
    );
  }
}

enum PlugSource {
  unplugged('unplugged', 'Unplugged'),
  ac('ac', 'AC'),
  usb('usb', 'USB'),
  wireless('wireless', 'Wireless'),
  unknown('unknown', 'Unknown');

  const PlugSource(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static PlugSource fromDb(String raw) {
    return values.firstWhere(
      (e) => e.dbValue == raw,
      orElse: () => throw FormatException('Unknown PlugSource: $raw'),
    );
  }
}

enum ThermalSeverity {
  none('none', 'Normal'),
  light('light', 'Light'),
  moderate('moderate', 'Moderate'),
  severe('severe', 'Severe'),
  critical('critical', 'Critical'),
  unavailable('unavailable', 'Unavailable');

  const ThermalSeverity(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static ThermalSeverity fromDb(String raw) {
    return values.firstWhere(
      (e) => e.dbValue == raw,
      orElse: () => throw FormatException('Unknown ThermalSeverity: $raw'),
    );
  }
}

enum HealthCategory {
  good('good', 'Good'),
  overheat('overheat', 'Overheat'),
  dead('dead', 'Dead'),
  overVoltage('overVoltage', 'Over-voltage'),
  cold('cold', 'Cold'),
  unknown('unknown', 'Unknown');

  const HealthCategory(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static HealthCategory fromDb(String raw) {
    return values.firstWhere(
      (e) => e.dbValue == raw,
      orElse: () => throw FormatException('Unknown HealthCategory: $raw'),
    );
  }
}

enum NetTransport {
  wifi('wifi', 'Wi-Fi'),
  cellular('cellular', 'Cellular'),
  none('none', 'Offline'),
  other('other', 'Other'),
  unavailable('unavailable', 'Unavailable');

  const NetTransport(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static NetTransport fromDb(String raw) {
    return values.firstWhere(
      (e) => e.dbValue == raw,
      orElse: () => throw FormatException('Unknown NetTransport: $raw'),
    );
  }
}

enum CurrentSignConvention {
  negativeIsDischarge('NEGATIVE_IS_DISCHARGE'),
  positiveIsDischarge('POSITIVE_IS_DISCHARGE'),
  unknown('UNKNOWN');

  const CurrentSignConvention(this.dbValue);
  final String dbValue;

  static CurrentSignConvention fromDb(String raw) {
    return values.firstWhere(
      (e) => e.dbValue == raw,
      orElse: () =>
          throw FormatException('Unknown CurrentSignConvention: $raw'),
    );
  }
}

enum RiskBand {
  comfortable('comfortable', 'Comfortable'),
  tightMargin('tightMargin', 'Tight margin'),
  atRisk('atRisk', 'At risk'),
  unlikely('unlikely', 'Unlikely');

  const RiskBand(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static RiskBand fromDb(String raw) {
    return values.firstWhere(
      (e) => e.dbValue == raw,
      orElse: () => throw FormatException('Unknown RiskBand: $raw'),
    );
  }
}

enum ConfidenceBand {
  high('high', 'High'),
  medium('medium', 'Medium'),
  low('low', 'Low'),
  uncalibrated('uncalibrated', 'Uncalibrated');

  const ConfidenceBand(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static ConfidenceBand fromDb(String raw) {
    return values.firstWhere(
      (e) => e.dbValue == raw,
      orElse: () => throw FormatException('Unknown ConfidenceBand: $raw'),
    );
  }
}

enum MissionTaskType {
  navigation('navigation', 'Navigation'),
  cameraVideo('camera_video', 'Camera / Video'),
  streaming('streaming', 'Streaming'),
  socialBrowsing('social_browsing', 'Social / Browsing'),
  voiceAudio('voice_audio', 'Voice / Audio'),
  standby('standby', 'Standby');

  const MissionTaskType(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static MissionTaskType fromDb(String raw) {
    return values.firstWhere(
      (e) => e.dbValue == raw,
      orElse: () => throw FormatException('Unknown MissionTaskType: $raw'),
    );
  }
}

enum SegmentPriority {
  critical('critical', 'Critical'),
  normal('normal', 'Normal'),
  deferrable('deferrable', 'Deferrable');

  const SegmentPriority(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static SegmentPriority fromDb(String raw) {
    return values.firstWhere(
      (e) => e.dbValue == raw,
      orElse: () => throw FormatException('Unknown SegmentPriority: $raw'),
    );
  }
}

enum BrightnessTier {
  low('low', 'Low'),
  medium('medium', 'Medium'),
  high('high', 'High');

  const BrightnessTier(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static BrightnessTier fromDb(String raw) {
    return values.firstWhere(
      (e) => e.dbValue == raw,
      orElse: () => throw FormatException('Unknown BrightnessTier: $raw'),
    );
  }
}

enum NetworkSignalTier {
  wifiGood('wifi_good', 'Wi-Fi (Good)'),
  fourGGood('4g_good', '4G (Good)'),
  fiveGGood('5g_good', '5G (Good)'),
  cellularWeak('cellular_weak', 'Cellular (Weak)'),
  offline('offline', 'Offline');

  const NetworkSignalTier(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static NetworkSignalTier fromDb(String raw) {
    return values.firstWhere(
      (e) => e.dbValue == raw,
      orElse: () => throw FormatException('Unknown NetworkSignalTier: $raw'),
    );
  }
}

enum CameraTier {
  none('none', 'None'),
  photoPreview('photo_preview', 'Photo preview'),
  video1080p('video_1080p', 'Video 1080p'),
  video4k('video_4k', 'Video 4K');

  const CameraTier(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static CameraTier fromDb(String raw) {
    return values.firstWhere(
      (e) => e.dbValue == raw,
      orElse: () => throw FormatException('Unknown CameraTier: $raw'),
    );
  }
}

enum ThermalAssumption {
  coolNormal('cool_normal', 'Cool / Normal'),
  warmOutdoor('warm_outdoor', 'Warm outdoor'),
  hotThrottling('hot_throttling', 'Hot / Throttling');

  const ThermalAssumption(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static ThermalAssumption fromDb(String raw) {
    return values.firstWhere(
      (e) => e.dbValue == raw,
      orElse: () => throw FormatException('Unknown ThermalAssumption: $raw'),
    );
  }
}

enum ForecastRunKind {
  liveForecast('LIVE_FORECAST'),
  timedValidation('TIMED_VALIDATION'),
  deterministicReplay('DETERMINISTIC_REPLAY');

  const ForecastRunKind(this.dbValue);
  final String dbValue;

  static ForecastRunKind fromDb(String raw) {
    return values.firstWhere(
      (e) => e.dbValue == raw,
      orElse: () => throw FormatException('Unknown ForecastRunKind: $raw'),
    );
  }
}

enum ValidationStatus {
  pending('PENDING'),
  completedClean('COMPLETED_CLEAN'),
  skippedCharged('SKIPPED_CHARGED'),
  skippedStale('SKIPPED_STALE'),
  simulatedOnly('SIMULATED_ONLY');

  const ValidationStatus(this.dbValue);
  final String dbValue;

  static ValidationStatus fromDb(String raw) {
    return values.firstWhere(
      (e) => e.dbValue == raw,
      orElse: () => throw FormatException('Unknown ValidationStatus: $raw'),
    );
  }
}

enum ActionTier {
  directSelfControl('DIRECT_SELF_CONTROL', 'App control'),
  settingsHandoff('SETTINGS_HANDOFF', 'Android Settings'),
  simulatedUserPlan('SIMULATED_USER_PLAN', 'Simulation only');

  const ActionTier(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static ActionTier fromDb(String raw) {
    return values.firstWhere(
      (e) => e.dbValue == raw,
      orElse: () => throw FormatException('Unknown ActionTier: $raw'),
    );
  }
}

/// Explicit UI and domain control-boundary classification distinguishing all
/// four interaction classes required by Stage 06 (`04-workflows.md` /
/// `07-platform-capabilities.md`).
enum ControlType {
  simulated('SIMULATED', 'Simulate only'),
  directSelfControl('DIRECT_SELF_CONTROL', 'This app only'),
  settingsHandoff('SETTINGS_HANDOFF', 'Open Android Settings'),
  userPlanChange('USER_PLAN_CHANGE', 'Simulate · Plan edit');

  const ControlType(this.code, this.label);
  final String code;
  final String label;

  ActionTier toActionTier() {
    return switch (this) {
      ControlType.directSelfControl => ActionTier.directSelfControl,
      ControlType.settingsHandoff => ActionTier.settingsHandoff,
      ControlType.simulated ||
      ControlType.userPlanChange => ActionTier.simulatedUserPlan,
    };
  }

  static ControlType fromCode(String raw) {
    return values.firstWhere(
      (e) => e.code == raw,
      orElse: () => throw FormatException('Unknown ControlType: $raw'),
    );
  }
}

enum DecisionStatus {
  proposed('PROPOSED'),
  appliedInApp('APPLIED_IN_APP'),
  handoffOpened('HANDOFF_OPENED'),
  userConfirmedPlan('USER_CONFIRMED_PLAN'),
  dismissed('DISMISSED'),
  undone('UNDONE');

  const DecisionStatus(this.dbValue);
  final String dbValue;

  static DecisionStatus fromDb(String raw) {
    return values.firstWhere(
      (e) => e.dbValue == raw,
      orElse: () => throw FormatException('Unknown DecisionStatus: $raw'),
    );
  }
}

/// Post-horizon user confirmation of whether actual device activity matched the
/// planned mission before any run may enter workload calibration (`alpha_dev`)
/// or aggregate accuracy scoring.
enum ActivityAdherence {
  unconfirmed('UNCONFIRMED', 'Awaiting confirmation'),
  matchedPlan('MATCHED_PLAN', 'Matched plan'),
  partlyMatched('PARTLY_MATCHED', 'Partly matched'),
  differentActivity('DIFFERENT_ACTIVITY', 'Different activity'),
  unknown('UNKNOWN', "I don't know");

  const ActivityAdherence(this.dbValue, this.label);
  final String dbValue;
  final String label;

  bool get isConfirmed => this != unconfirmed;
  bool get entersCalibration => this == matchedPlan;

  static ActivityAdherence fromDb(String? raw) {
    if (raw == null || raw.isEmpty) return ActivityAdherence.unconfirmed;
    return values.firstWhere(
      (e) => e.dbValue == raw,
      orElse: () => throw FormatException('Unknown ActivityAdherence: $raw'),
    );
  }
}
