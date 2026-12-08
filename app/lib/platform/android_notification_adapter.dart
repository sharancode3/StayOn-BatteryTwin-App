import 'package:flutter/services.dart';

import '../domain/alerts/alert_models.dart';
import '../domain/ports/notification_port.dart';
import '../domain/ports/safe_action_port.dart';

/// Method/Event channel adapter bridging `dev.batterytwin/notifications`
/// and `dev.batterytwin/notification_taps` into [NotificationPort].
class AndroidNotificationAdapter implements NotificationPort {
  AndroidNotificationAdapter({MethodChannel? channel, EventChannel? tapChannel})
    : _channel =
          channel ?? const MethodChannel('dev.batterytwin/notifications'),
      _tapChannel =
          tapChannel ?? const EventChannel('dev.batterytwin/notification_taps');

  final MethodChannel _channel;
  final EventChannel _tapChannel;

  @override
  Future<NotificationPlatformStatus> getStatus() async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>('getStatus');
      return parseStatusMap(raw);
    } on MissingPluginException {
      return NotificationPlatformStatus.unavailableHost;
    } catch (_) {
      return NotificationPlatformStatus.unavailableHost;
    }
  }

  @override
  Future<NotificationPlatformStatus> requestPermission() async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'requestPermission',
      );
      return parseStatusMap(raw);
    } on MissingPluginException {
      return NotificationPlatformStatus.unavailableHost;
    } catch (_) {
      return NotificationPlatformStatus.unavailableHost;
    }
  }

  @override
  Future<bool> showAlertNotification(AlertNotificationRequest request) async {
    try {
      final posted = await _channel
          .invokeMethod<bool>('showAlertNotification', {
            'notificationId': request.notificationId,
            'channelId': request.channelId,
            'ruleType': request.ruleType.id,
            'title': request.title,
            'body': request.body,
            'targetRoute': request.targetRoute,
            'contextSummary': request.contextSummary,
            'nextActionHint': request.nextActionHint,
            'suggestedSettingsConfirmation':
                request.suggestedSettingsConfirmation,
            'capturedAtEpochMs': request.capturedAtEpochMs,
          });
      return posted ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> cancelAlertNotification(int notificationId) async {
    try {
      await _channel.invokeMethod<void>('cancelAlertNotification', {
        'notificationId': notificationId,
      });
    } catch (_) {}
  }

  @override
  Future<ActionExecutionResult> openNotificationSettings({
    String? channelId,
  }) async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'openNotificationSettings',
        channelId != null ? {'channelId': channelId} : null,
      );
      final status = raw?['status'] as String?;
      if (status == 'SETTINGS_OPENED') {
        return ActionExecutionResult(
          status: ActionExecutionStatus.settingsOpened,
          target: channelId ?? 'APP_NOTIFICATIONS',
          message: 'Opened Android Notification Settings for review.',
        );
      }
      return ActionExecutionResult(
        status: ActionExecutionStatus.intentNotResolved,
        fallbackGuide:
            (raw?['fallback'] as String?) ??
            'Open Android Settings -> Apps -> Stay On -> Notifications',
      );
    } catch (_) {
      return const ActionExecutionResult(
        status: ActionExecutionStatus.intentNotResolved,
        fallbackGuide:
            'Open Android Settings -> Apps -> Stay On -> Notifications',
      );
    }
  }

  @override
  Future<NotificationTapEvent?> consumeInitialTapEvent() async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'consumeInitialTapEvent',
      );
      if (raw == null) return null;
      return parseTapMap(raw);
    } catch (_) {
      return null;
    }
  }

  @override
  Stream<NotificationTapEvent> observeTapEvents() {
    return _tapChannel
        .receiveBroadcastStream()
        .where((event) => event is Map)
        .map((event) => parseTapMap(event as Map<Object?, Object?>));
  }

  @override
  Future<void> syncBackgroundAlertConfig(Map<String, Object?> config) async {
    try {
      await _channel.invokeMethod<void>('syncBackgroundAlertConfig', config);
    } catch (_) {}
  }

  static NotificationPlatformStatus parseStatusMap(Map<Object?, Object?>? raw) {
    if (raw == null) return NotificationPlatformStatus.unavailableHost;
    final sdkInt = (raw['sdkInt'] as num?)?.toInt() ?? 0;
    final runtimeReq = raw['runtimePermissionRequired'] as bool? ?? true;
    final permState = NotificationPermissionState.fromCode(
      raw['permissionState'] as String?,
    );
    final enabled = raw['areNotificationsEnabled'] as bool? ?? false;
    final rawChannels = raw['channels'] as List<Object?>? ?? const [];
    final channels = <NotificationChannelInfo>[
      for (final item in rawChannels)
        if (item is Map)
          NotificationChannelInfo(
            channelId: item['channelId']?.toString() ?? '',
            name: item['name']?.toString() ?? '',
            description: item['description']?.toString() ?? '',
            isCreated: item['isCreated'] as bool? ?? false,
            isBlocked: item['isBlocked'] as bool? ?? false,
          ),
    ];
    return NotificationPlatformStatus(
      sdkInt: sdkInt,
      runtimePermissionRequired: runtimeReq,
      permissionState: permState,
      areNotificationsEnabled: enabled,
      channels: channels,
    );
  }

  static NotificationTapEvent parseTapMap(Map<Object?, Object?> raw) {
    return NotificationTapEvent(
      targetRoute: raw['targetRoute']?.toString() ?? '/',
      ruleType: AlertRuleType.fromId(raw['ruleType']?.toString()),
      title: raw['title']?.toString() ?? 'Stay On alert',
      body: raw['body']?.toString() ?? '',
      contextSummary: raw['contextSummary']?.toString() ?? '',
      nextActionHint: raw['nextActionHint']?.toString(),
      offerAssistant: true,
      suggestedSettingsConfirmation: raw['suggestedSettingsConfirmation']
          ?.toString(),
      capturedAtEpochMs: (raw['capturedAtEpochMs'] as num?)?.toInt(),
    );
  }
}
