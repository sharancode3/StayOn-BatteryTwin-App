import 'package:equatable/equatable.dart';

import '../forecast/forecast_models.dart';
import '../models/mission_plan.dart';
import '../models/telemetry_snapshot.dart';

/// Supported user-controlled battery and plan alert rules (`Stage 03`).
enum AlertRuleType {
  lowBattery(
    id: 'low_battery',
    channelId: 'battery_alerts',
    label: 'Low battery level',
  ),
  forecastBelowReserve(
    id: 'forecast_below_reserve',
    channelId: 'plan_risk_alerts',
    label: 'Plan forecast below reserve',
  ),
  batteryTemperature(
    id: 'battery_temperature',
    channelId: 'temperature_alerts',
    label: 'Battery temperature (Android API)',
  ),
  staleData(
    id: 'stale_data',
    channelId: 'battery_alerts',
    label: 'Stale telemetry reminder',
  );

  const AlertRuleType({
    required this.id,
    required this.channelId,
    required this.label,
  });

  final String id;
  final String channelId;
  final String label;

  static AlertRuleType? fromId(String? raw) {
    for (final v in values) {
      if (v.id == raw) return v;
    }
    return null;
  }
}

/// Honest runtime status for each rule — never fakes "all safe" on missing data.
enum AlertRuleStatus {
  disabled,
  readyMonitoring,
  triggered,
  cooledDown,
  snoozed,
  quietHoursSuppressed,
  acknowledged,
  sensorUnavailable,
  staleTelemetry,
  missingOrSimulatedPlan,
  permissionBlocked,
  channelBlocked,
}

/// User-configured Stage 03 alert thresholds and delivery bounds.
/// All rules default OFF (`false`) on fresh install (opt-in only).
class AlertSettings extends Equatable {
  const AlertSettings({
    this.lowBatteryEnabled = false,
    this.lowBatteryThresholdPct = defaultLowBatteryPct,
    this.forecastRiskEnabled = false,
    this.temperatureEnabled = false,
    this.temperatureThresholdC = suggestedTemperatureC,
    this.staleDataEnabled = false,
    this.cooldownMinutes = defaultCooldownMin,
    this.quietHoursEnabled = false,
    this.quietStartHour = defaultQuietStartHour,
    this.quietEndHour = defaultQuietEndHour,
  });

  static const int minLowBatteryPct = 5;
  static const int maxLowBatteryPct = 50;
  static const int defaultLowBatteryPct = 20;
  static const int lowBatteryHysteresisPct = 4;

  /// Suggested editable pack thermistor starting point read via Android's
  /// `BatteryManager` (`EXTRA_TEMPERATURE`) — not CPU/SoC temperature. Handset
  /// comfort and thermal-throttling margins vary; edit or disable anytime.
  static const double minTemperatureC = 35.0;
  static const double maxTemperatureC = 50.0;
  static const double suggestedTemperatureC = 42.0;
  static const double temperatureHysteresisC = 2.0;

  static const double forecastReserveClearMarginPct = 3.0;

  static const int minCooldownMin = 15;
  static const int maxCooldownMin = 240;
  static const int defaultCooldownMin = 60;

  static const int defaultQuietStartHour = 22;
  static const int defaultQuietEndHour = 7;

  static const int criticalBatteryFloorPct = 5;
  static const int criticalBatteryExtraDropPct = 10;
  static const double criticalTemperatureExtraC = 5.0;

  final bool lowBatteryEnabled;
  final int lowBatteryThresholdPct;
  final bool forecastRiskEnabled;
  final bool temperatureEnabled;
  final double temperatureThresholdC;
  final bool staleDataEnabled;
  final int cooldownMinutes;
  final bool quietHoursEnabled;
  final int quietStartHour;
  final int quietEndHour;

  bool get hasAnyRuleEnabled =>
      lowBatteryEnabled ||
      forecastRiskEnabled ||
      temperatureEnabled ||
      staleDataEnabled;

  bool isRuleEnabled(AlertRuleType type) {
    return switch (type) {
      AlertRuleType.lowBattery => lowBatteryEnabled,
      AlertRuleType.forecastBelowReserve => forecastRiskEnabled,
      AlertRuleType.batteryTemperature => temperatureEnabled,
      AlertRuleType.staleData => staleDataEnabled,
    };
  }

  AlertSettings copyWithRuleEnabled(AlertRuleType type, bool enabled) {
    return switch (type) {
      AlertRuleType.lowBattery => copyWith(lowBatteryEnabled: enabled),
      AlertRuleType.forecastBelowReserve => copyWith(
        forecastRiskEnabled: enabled,
      ),
      AlertRuleType.batteryTemperature => copyWith(temperatureEnabled: enabled),
      AlertRuleType.staleData => copyWith(staleDataEnabled: enabled),
    };
  }

  AlertSettings copyWith({
    bool? lowBatteryEnabled,
    int? lowBatteryThresholdPct,
    bool? forecastRiskEnabled,
    bool? temperatureEnabled,
    double? temperatureThresholdC,
    bool? staleDataEnabled,
    int? cooldownMinutes,
    bool? quietHoursEnabled,
    int? quietStartHour,
    int? quietEndHour,
  }) {
    return AlertSettings(
      lowBatteryEnabled: lowBatteryEnabled ?? this.lowBatteryEnabled,
      lowBatteryThresholdPct:
          (lowBatteryThresholdPct ?? this.lowBatteryThresholdPct).clamp(
            minLowBatteryPct,
            maxLowBatteryPct,
          ),
      forecastRiskEnabled: forecastRiskEnabled ?? this.forecastRiskEnabled,
      temperatureEnabled: temperatureEnabled ?? this.temperatureEnabled,
      temperatureThresholdC: double.parse(
        (temperatureThresholdC ?? this.temperatureThresholdC)
            .clamp(minTemperatureC, maxTemperatureC)
            .toStringAsFixed(1),
      ),
      staleDataEnabled: staleDataEnabled ?? this.staleDataEnabled,
      cooldownMinutes: (cooldownMinutes ?? this.cooldownMinutes).clamp(
        minCooldownMin,
        maxCooldownMin,
      ),
      quietHoursEnabled: quietHoursEnabled ?? this.quietHoursEnabled,
      quietStartHour: (quietStartHour ?? this.quietStartHour).clamp(0, 23),
      quietEndHour: (quietEndHour ?? this.quietEndHour).clamp(0, 23),
    );
  }

  Map<String, Object?> toJsonMap() => {
    'lowBatteryEnabled': lowBatteryEnabled,
    'lowBatteryThresholdPct': lowBatteryThresholdPct,
    'forecastRiskEnabled': forecastRiskEnabled,
    'temperatureEnabled': temperatureEnabled,
    'temperatureThresholdC': temperatureThresholdC,
    'staleDataEnabled': staleDataEnabled,
    'cooldownMinutes': cooldownMinutes,
    'quietHoursEnabled': quietHoursEnabled,
    'quietStartHour': quietStartHour,
    'quietEndHour': quietEndHour,
  };

  factory AlertSettings.fromJsonMap(Map<String, Object?> map) {
    bool readBool(String k, bool fallback) {
      final v = map[k];
      return v is bool ? v : fallback;
    }

    int readInt(String k, int fallback, int minVal, int maxVal) {
      final v = map[k];
      if (v is num) return v.round().clamp(minVal, maxVal);
      return fallback;
    }

    double readTemp(String k, double fallback) {
      final v = map[k];
      if (v is num && v.isFinite) {
        return double.parse(
          v
              .toDouble()
              .clamp(minTemperatureC, maxTemperatureC)
              .toStringAsFixed(1),
        );
      }
      return fallback;
    }

    return AlertSettings(
      lowBatteryEnabled: readBool('lowBatteryEnabled', false),
      lowBatteryThresholdPct: readInt(
        'lowBatteryThresholdPct',
        defaultLowBatteryPct,
        minLowBatteryPct,
        maxLowBatteryPct,
      ),
      forecastRiskEnabled: readBool('forecastRiskEnabled', false),
      temperatureEnabled: readBool('temperatureEnabled', false),
      temperatureThresholdC: readTemp(
        'temperatureThresholdC',
        suggestedTemperatureC,
      ),
      staleDataEnabled: readBool('staleDataEnabled', false),
      cooldownMinutes: readInt(
        'cooldownMinutes',
        defaultCooldownMin,
        minCooldownMin,
        maxCooldownMin,
      ),
      quietHoursEnabled: readBool('quietHoursEnabled', false),
      quietStartHour: readInt('quietStartHour', defaultQuietStartHour, 0, 23),
      quietEndHour: readInt('quietEndHour', defaultQuietEndHour, 0, 23),
    );
  }

  @override
  List<Object?> get props => [
    lowBatteryEnabled,
    lowBatteryThresholdPct,
    forecastRiskEnabled,
    temperatureEnabled,
    temperatureThresholdC,
    staleDataEnabled,
    cooldownMinutes,
    quietHoursEnabled,
    quietStartHour,
    quietEndHour,
  ];
}

/// Minimal persisted finite-state/hysteresis entry per alert rule.
class AlertRuleStateEntry extends Equatable {
  const AlertRuleStateEntry({
    this.isTriggered = false,
    this.acknowledgedCurrent = false,
    this.criticalFiredForEpisode = false,
    this.lastTriggeredEpochMs,
    this.lastClearedEpochMs,
    this.snoozedUntilEpochMs,
    this.lastDedupKey,
  });

  final bool isTriggered;
  final bool acknowledgedCurrent;
  final bool criticalFiredForEpisode;
  final int? lastTriggeredEpochMs;
  final int? lastClearedEpochMs;
  final int? snoozedUntilEpochMs;
  final String? lastDedupKey;

  AlertRuleStateEntry copyWith({
    bool? isTriggered,
    bool? acknowledgedCurrent,
    bool? criticalFiredForEpisode,
    int? lastTriggeredEpochMs,
    int? lastClearedEpochMs,
    int? snoozedUntilEpochMs,
    bool clearSnooze = false,
    String? lastDedupKey,
    bool clearDedupKey = false,
  }) {
    return AlertRuleStateEntry(
      isTriggered: isTriggered ?? this.isTriggered,
      acknowledgedCurrent: acknowledgedCurrent ?? this.acknowledgedCurrent,
      criticalFiredForEpisode:
          criticalFiredForEpisode ?? this.criticalFiredForEpisode,
      lastTriggeredEpochMs: lastTriggeredEpochMs ?? this.lastTriggeredEpochMs,
      lastClearedEpochMs: lastClearedEpochMs ?? this.lastClearedEpochMs,
      snoozedUntilEpochMs: clearSnooze
          ? null
          : (snoozedUntilEpochMs ?? this.snoozedUntilEpochMs),
      lastDedupKey: clearDedupKey ? null : (lastDedupKey ?? this.lastDedupKey),
    );
  }

  Map<String, Object?> toJsonMap() => {
    'isTriggered': isTriggered,
    'acknowledgedCurrent': acknowledgedCurrent,
    'criticalFiredForEpisode': criticalFiredForEpisode,
    'lastTriggeredEpochMs': lastTriggeredEpochMs,
    'lastClearedEpochMs': lastClearedEpochMs,
    'snoozedUntilEpochMs': snoozedUntilEpochMs,
    'lastDedupKey': lastDedupKey,
  };

  factory AlertRuleStateEntry.fromJsonMap(Map<String, Object?> map) {
    int? readInt(String k) {
      final v = map[k];
      return v is num ? v.toInt() : null;
    }

    return AlertRuleStateEntry(
      isTriggered: map['isTriggered'] is bool
          ? map['isTriggered']! as bool
          : false,
      acknowledgedCurrent: map['acknowledgedCurrent'] is bool
          ? map['acknowledgedCurrent']! as bool
          : false,
      criticalFiredForEpisode: map['criticalFiredForEpisode'] is bool
          ? map['criticalFiredForEpisode']! as bool
          : false,
      lastTriggeredEpochMs: readInt('lastTriggeredEpochMs'),
      lastClearedEpochMs: readInt('lastClearedEpochMs'),
      snoozedUntilEpochMs: readInt('snoozedUntilEpochMs'),
      lastDedupKey: map['lastDedupKey'] is String
          ? map['lastDedupKey']! as String
          : null,
    );
  }

  @override
  List<Object?> get props => [
    isTriggered,
    acknowledgedCurrent,
    criticalFiredForEpisode,
    lastTriggeredEpochMs,
    lastClearedEpochMs,
    snoozedUntilEpochMs,
    lastDedupKey,
  ];
}

class AlertEvaluationContext extends Equatable {
  const AlertEvaluationContext({
    required this.nowEpochMs,
    this.snapshot,
    this.activePlan,
    this.activeForecast,
    this.permissionGranted = true,
    this.appNotificationsEnabled = true,
    this.blockedChannelIds = const {},
    this.isBackgroundCheckIn = false,
    this.localHour,
  });

  final int nowEpochMs;
  final TelemetrySnapshot? snapshot;
  final MissionPlan? activePlan;
  final MissionForecastResult? activeForecast;
  final bool permissionGranted;
  final bool appNotificationsEnabled;
  final Set<String> blockedChannelIds;
  final bool isBackgroundCheckIn;

  /// Optional explicit local hour `[0..23]` for deterministic quiet-hours tests.
  final int? localHour;

  @override
  List<Object?> get props => [
    nowEpochMs,
    snapshot,
    activePlan,
    activeForecast,
    permissionGranted,
    appNotificationsEnabled,
    blockedChannelIds,
    isBackgroundCheckIn,
    localHour,
  ];
}

class AlertNotificationRequest extends Equatable {
  const AlertNotificationRequest({
    required this.notificationId,
    required this.channelId,
    required this.ruleType,
    required this.title,
    required this.body,
    required this.dedupKey,
    required this.targetRoute,
    required this.contextSummary,
    required this.nextActionHint,
    required this.capturedAtEpochMs,
    this.isCriticalEscalation = false,
    this.offerAssistant = true,
    this.suggestedSettingsConfirmation,
  });

  final int notificationId;
  final String channelId;
  final AlertRuleType ruleType;
  final String title;
  final String body;
  final String dedupKey;
  final String targetRoute;
  final String contextSummary;
  final String nextActionHint;
  final int capturedAtEpochMs;
  final bool isCriticalEscalation;
  final bool offerAssistant;

  /// Optional confirmation prompt identifier (`stay_on_saver`, `open_battery_saver`, etc.)
  /// — never applied automatically when the notification is tapped.
  final String? suggestedSettingsConfirmation;

  @override
  List<Object?> get props => [
    notificationId,
    channelId,
    ruleType,
    title,
    body,
    dedupKey,
    targetRoute,
    contextSummary,
    nextActionHint,
    capturedAtEpochMs,
    isCriticalEscalation,
    offerAssistant,
    suggestedSettingsConfirmation,
  ];
}

class AlertEvaluationDetail extends Equatable {
  const AlertEvaluationDetail({
    required this.ruleType,
    required this.status,
    required this.summary,
    this.measuredValueLabel,
    this.lastCheckedEpochMs,
    this.isCritical = false,
  });

  final AlertRuleType ruleType;
  final AlertRuleStatus status;
  final String summary;
  final String? measuredValueLabel;
  final int? lastCheckedEpochMs;
  final bool isCritical;

  @override
  List<Object?> get props => [
    ruleType,
    status,
    summary,
    measuredValueLabel,
    lastCheckedEpochMs,
    isCritical,
  ];
}

class AlertEvaluationOutput extends Equatable {
  const AlertEvaluationOutput({
    required this.nextStates,
    required this.notificationsToSend,
    required this.details,
  });

  final Map<AlertRuleType, AlertRuleStateEntry> nextStates;
  final List<AlertNotificationRequest> notificationsToSend;
  final Map<AlertRuleType, AlertEvaluationDetail> details;

  @override
  List<Object?> get props => [nextStates, notificationsToSend, details];
}
