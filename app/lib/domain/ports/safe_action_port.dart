import 'package:equatable/equatable.dart';

import '../models/telemetry_snapshot.dart';

enum SettingsTarget {
  batterySaver('BATTERY_SAVER', 'Open Settings -> Battery -> Battery Saver'),
  display('DISPLAY', 'Open Settings -> Display'),
  location('LOCATION', 'Open Settings -> Location'),
  wifiNetwork('WIFI_NETWORK', 'Open Settings -> Network & internet -> Wi-Fi'),
  usageAccess(
    'USAGE_ACCESS',
    'Open Settings -> Apps -> Special app access -> Usage access',
  ),
  batteryOptimization(
    'BATTERY_OPTIMIZATION',
    'Open Settings -> Apps -> Special app access -> Battery optimization',
  );

  const SettingsTarget(this.channelValue, this.manualFallbackGuide);
  final String channelValue;
  final String manualFallbackGuide;
}

enum SelfPollingMode {
  normal('NORMAL', 10),
  saver('SAVER', 60);

  const SelfPollingMode(this.channelValue, this.intervalSeconds);
  final String channelValue;
  final int intervalSeconds;
}

enum ActionExecutionStatus {
  executedInApp('EXECUTED_IN_APP'),
  settingsOpened('SETTINGS_OPENED'),
  intentNotResolved('INTENT_NOT_RESOLVED'),
  rejectedInvalidArgument('REJECTED_INVALID_ARGUMENT'),
  rejectedByOs('REJECTED_BY_OS');

  const ActionExecutionStatus(this.code);
  final String code;
}

class ActionExecutionResult extends Equatable {
  const ActionExecutionResult({
    required this.status,
    this.target,
    this.fallbackGuide,
    this.message,
  });

  final ActionExecutionStatus status;
  final String? target;
  final String? fallbackGuide;
  final String? message;

  bool get succeeded =>
      status == ActionExecutionStatus.executedInApp ||
      status == ActionExecutionStatus.settingsOpened;

  @override
  List<Object?> get props => [status, target, fallbackGuide, message];
}

class BackgroundCheckInMeta extends Equatable {
  const BackgroundCheckInMeta({
    required this.isScheduled,
    required this.requiresCharging,
    required this.runCount,
    this.lastRunEpochMs,
    this.lastSocPct,
    this.lastPlugSource,
  });

  final bool isScheduled;
  final bool requiresCharging;
  final int runCount;
  final int? lastRunEpochMs;
  final int? lastSocPct;
  final String? lastPlugSource;

  @override
  List<Object?> get props => [
    isScheduled,
    requiresCharging,
    runCount,
    lastRunEpochMs,
    lastSocPct,
    lastPlugSource,
  ];
}

/// Port for app-owned throttling and explicit OS Settings handoffs (`02-system-architecture.md` §4.3).
abstract interface class SafeActionPort {
  Future<bool> canResolveSettingsIntent(SettingsTarget target);
  Future<ActionExecutionResult> openSettingsScreen(SettingsTarget target);
  Future<ActionExecutionResult> setSelfPollingMode(SelfPollingMode mode);
  Future<ActionExecutionResult> updateSelfWorkConstraints({
    required bool requiresCharging,
  });
  Future<ActionExecutionResult> setOwnLocationPriority({
    required bool enabledBalanced,
  });
}

/// Port for opportunistic OS background check-ins (`JobScheduler >= 15 min`).
abstract interface class LifecyclePort {
  static const int minPeriodicMinutes = 15;

  Future<ActionExecutionResult> schedulePeriodicCheckIn({
    int intervalMinutes = minPeriodicMinutes,
    bool requiresCharging = false,
  });

  Future<ActionExecutionResult> cancelPeriodicCheckIn();

  Future<BackgroundCheckInMeta> getLastBackgroundRunMeta();

  Future<List<TelemetrySnapshot>> drainPendingBackgroundCheckIns();
}
