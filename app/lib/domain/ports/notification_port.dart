import 'package:equatable/equatable.dart';

import '../alerts/alert_models.dart';
import 'safe_action_port.dart';

enum NotificationPermissionState {
  granted('GRANTED'),
  notRequested('NOT_REQUESTED'),
  denied('DENIED'),
  permanentlyDenied('PERMANENTLY_DENIED'),
  unavailable('UNAVAILABLE');

  const NotificationPermissionState(this.code);
  final String code;

  static NotificationPermissionState fromCode(String? raw) {
    for (final v in values) {
      if (v.code == raw) return v;
    }
    return unavailable;
  }
}

class NotificationChannelInfo extends Equatable {
  const NotificationChannelInfo({
    required this.channelId,
    required this.name,
    required this.description,
    required this.isCreated,
    required this.isBlocked,
  });

  final String channelId;
  final String name;
  final String description;
  final bool isCreated;
  final bool isBlocked;

  @override
  List<Object?> get props => [
    channelId,
    name,
    description,
    isCreated,
    isBlocked,
  ];
}

class NotificationPlatformStatus extends Equatable {
  const NotificationPlatformStatus({
    required this.sdkInt,
    required this.runtimePermissionRequired,
    required this.permissionState,
    required this.areNotificationsEnabled,
    required this.channels,
  });

  static const NotificationPlatformStatus unavailableHost =
      NotificationPlatformStatus(
        sdkInt: 0,
        runtimePermissionRequired: true,
        permissionState: NotificationPermissionState.unavailable,
        areNotificationsEnabled: false,
        channels: [],
      );

  final int sdkInt;
  final bool runtimePermissionRequired;
  final NotificationPermissionState permissionState;
  final bool areNotificationsEnabled;
  final List<NotificationChannelInfo> channels;

  bool get canPostNotifications =>
      permissionState == NotificationPermissionState.granted &&
      areNotificationsEnabled;

  Set<String> get blockedChannelIds => {
    for (final ch in channels)
      if (ch.isBlocked) ch.channelId,
  };

  @override
  List<Object?> get props => [
    sdkInt,
    runtimePermissionRequired,
    permissionState,
    areNotificationsEnabled,
    channels,
  ];
}

class NotificationTapEvent extends Equatable {
  const NotificationTapEvent({
    required this.targetRoute,
    required this.title,
    required this.body,
    required this.contextSummary,
    this.ruleType,
    this.nextActionHint,
    this.offerAssistant = true,
    this.suggestedSettingsConfirmation,
    this.capturedAtEpochMs,
  });

  final String targetRoute;
  final String title;
  final String body;
  final String contextSummary;
  final AlertRuleType? ruleType;
  final String? nextActionHint;
  final bool offerAssistant;
  final String? suggestedSettingsConfirmation;
  final int? capturedAtEpochMs;

  @override
  List<Object?> get props => [
    targetRoute,
    title,
    body,
    contextSummary,
    ruleType,
    nextActionHint,
    offerAssistant,
    suggestedSettingsConfirmation,
    capturedAtEpochMs,
  ];
}

/// Port for OS notification channels, contextual permission checks, notification
/// posting, and safe notification tap routing.
abstract interface class NotificationPort {
  Future<NotificationPlatformStatus> getStatus();

  Future<NotificationPlatformStatus> requestPermission();

  Future<bool> showAlertNotification(AlertNotificationRequest request);

  Future<void> cancelAlertNotification(int notificationId);

  Future<ActionExecutionResult> openNotificationSettings({String? channelId});

  Future<NotificationTapEvent?> consumeInitialTapEvent();

  Stream<NotificationTapEvent> observeTapEvents();

  Future<void> syncBackgroundAlertConfig(Map<String, Object?> config);
}
