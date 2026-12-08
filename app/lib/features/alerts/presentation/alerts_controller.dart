import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/router.dart';
import '../../../domain/alerts/alert_models.dart';
import '../../../domain/alerts/alert_rules_service.dart';
import '../../../domain/ports/notification_port.dart';
import '../../mission/presentation/mission_twin_controller.dart';
import '../../shell/application/app_services_provider.dart';
import '../../shell/presentation/shell_state_providers.dart';
import '../../telemetry/presentation/battery_center_controller.dart';
import '../../telemetry/presentation/battery_center_state.dart';

class AlertsUiState extends Equatable {
  const AlertsUiState({
    this.settings = const AlertSettings(),
    this.ruleStates = const {},
    this.ruleDetails = const {},
    this.platformStatus,
    this.pendingTapBanner,
    this.statusMessage,
    this.isLoaded = false,
  });

  final AlertSettings settings;
  final Map<AlertRuleType, AlertRuleStateEntry> ruleStates;
  final Map<AlertRuleType, AlertEvaluationDetail> ruleDetails;
  final NotificationPlatformStatus? platformStatus;
  final NotificationTapEvent? pendingTapBanner;
  final String? statusMessage;
  final bool isLoaded;

  bool get anyRuleTriggered =>
      ruleDetails.values.any((d) => d.status == AlertRuleStatus.triggered);

  AlertsUiState copyWith({
    AlertSettings? settings,
    Map<AlertRuleType, AlertRuleStateEntry>? ruleStates,
    Map<AlertRuleType, AlertEvaluationDetail>? ruleDetails,
    NotificationPlatformStatus? platformStatus,
    NotificationTapEvent? pendingTapBanner,
    bool clearTapBanner = false,
    String? statusMessage,
    bool clearStatusMessage = false,
    bool? isLoaded,
  }) {
    return AlertsUiState(
      settings: settings ?? this.settings,
      ruleStates: ruleStates ?? this.ruleStates,
      ruleDetails: ruleDetails ?? this.ruleDetails,
      platformStatus: platformStatus ?? this.platformStatus,
      pendingTapBanner: clearTapBanner
          ? null
          : (pendingTapBanner ?? this.pendingTapBanner),
      statusMessage: clearStatusMessage
          ? null
          : (statusMessage ?? this.statusMessage),
      isLoaded: isLoaded ?? this.isLoaded,
    );
  }

  @override
  List<Object?> get props => [
    settings,
    ruleStates,
    ruleDetails,
    platformStatus,
    pendingTapBanner,
    statusMessage,
    isLoaded,
  ];
}

final alertsControllerProvider =
    StateNotifierProvider<AlertsController, AlertsUiState>((ref) {
      final ctrl = AlertsController(ref);
      ref.onDispose(ctrl.disposeController);
      return ctrl;
    });

/// Coordinates Stage 03 alert evaluation from the existing foreground telemetry
/// stream, live mission forecasts, and OS notification permission/channels.
class AlertsController extends StateNotifier<AlertsUiState>
    with WidgetsBindingObserver {
  AlertsController(this._ref) : super(const AlertsUiState()) {
    try {
      WidgetsBinding.instance.addObserver(this);
    } catch (_) {}
    _setupListeners();
    unawaited(initialize());
  }

  final Ref _ref;
  StreamSubscription<NotificationTapEvent>? _tapSub;
  Future<void> _serialChain = Future<void>.value();
  bool _disposed = false;

  void _setupListeners() {
    _ref.listen<BatteryCenterUiState>(batteryCenterControllerProvider, (
      prev,
      next,
    ) {
      final bool signalChanged =
          prev == null ||
          prev.mode != next.mode ||
          prev.snapshot?.socPct.value != next.snapshot?.socPct.value ||
          prev.snapshot?.chargeState.value !=
              next.snapshot?.chargeState.value ||
          prev.snapshot?.temperatureC.value !=
              next.snapshot?.temperatureC.value ||
          prev.snapshot?.thermalSeverity.value !=
              next.snapshot?.thermalSeverity.value ||
          prev.snapshot?.freshnessState != next.snapshot?.freshnessState ||
          state.settings.staleDataEnabled;
      if (signalChanged) {
        unawaited(evaluateNow());
      }
    });

    _ref.listen<MissionWorkspaceState>(missionTwinControllerProvider, (
      prev,
      next,
    ) {
      if (prev?.latestForecast != next.latestForecast ||
          prev?.activeDraft != next.activeDraft) {
        unawaited(evaluateNow());
      }
    });
  }

  Future<void> initialize() async {
    try {
      final prefs = _ref.read(preferencesStoreProvider);
      final savedSettings = await prefs.getAlertSettings();
      final savedRuntime = await prefs.getAlertRuntimeState();
      if (_disposed) return;

      NotificationPlatformStatus? platformStatus;
      try {
        platformStatus = await _ref.read(notificationPortProvider).getStatus();
      } catch (_) {}

      if (_disposed) return;
      state = state.copyWith(
        settings: savedSettings,
        ruleStates: savedRuntime,
        platformStatus: platformStatus,
        isLoaded: true,
      );

      if (platformStatus != null &&
          platformStatus.permissionState !=
              NotificationPermissionState.unavailable) {
        await _syncBackgroundConfig(savedSettings);
        await _bindTapEvents();
      }
      await evaluateNow();
    } catch (_) {
      if (!_disposed) {
        state = state.copyWith(isLoaded: true);
      }
    }
  }

  Future<void> _bindTapEvents() async {
    final port = _ref.read(notificationPortProvider);
    _tapSub?.cancel();
    _tapSub = port.observeTapEvents().listen(
      _handleNotificationTap,
      onError: (_) {},
    );
    try {
      final initialTap = await port.consumeInitialTapEvent();
      if (initialTap != null) {
        _handleNotificationTap(initialTap);
      }
    } catch (_) {}
  }

  void _handleNotificationTap(NotificationTapEvent tap) {
    if (_disposed) return;
    state = state.copyWith(pendingTapBanner: tap);
    try {
      final router = _ref.read(appRouterProvider);
      switch (tap.targetRoute) {
        case '/plan/forecast':
          _ref.read(missionWorkspaceStepProvider.notifier).state =
              MissionWorkspaceStep.forecast;
          router.go('/plan/forecast');
          break;
        case '/plan':
          _ref.read(missionWorkspaceStepProvider.notifier).state =
              MissionWorkspaceStep.planner;
          router.go('/plan');
          break;
        case '/improve':
          router.go('/improve');
          break;
        case '/history':
          router.go('/history');
          break;
        case '/settings':
          router.push('/settings');
          break;
        default:
          router.go('/');
      }
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(refreshPlatformStatus(alsoEvaluate: true));
    }
  }

  Future<NotificationPlatformStatus> refreshPlatformStatus({
    bool alsoEvaluate = true,
  }) async {
    NotificationPlatformStatus status;
    try {
      status = await _ref.read(notificationPortProvider).getStatus();
    } catch (_) {
      status = NotificationPlatformStatus.unavailableHost;
    }
    if (!_disposed) {
      state = state.copyWith(platformStatus: status);
      if (alsoEvaluate) {
        await evaluateNow();
      }
    }
    return status;
  }

  Future<NotificationPlatformStatus> requestPermissionExplicitly() async {
    NotificationPlatformStatus status;
    try {
      status = await _ref.read(notificationPortProvider).requestPermission();
    } catch (_) {
      status = NotificationPlatformStatus.unavailableHost;
    }
    if (!_disposed) {
      final String msg = switch (status.permissionState) {
        NotificationPermissionState.granted =>
          status.areNotificationsEnabled
              ? 'Notifications allowed on Android.'
              : 'App notifications are turned off in Android Settings; in-app alerts remain active.',
        NotificationPermissionState.denied =>
          'Notification permission denied — in-app alert monitoring stays usable.',
        NotificationPermissionState.permanentlyDenied =>
          'Notifications blocked in Android Settings — open Notification Settings to allow alerts, or use in-app alerts.',
        NotificationPermissionState.notRequested =>
          'Notification permission not granted yet.',
        NotificationPermissionState.unavailable =>
          'OS notification channels unavailable on this host; evaluating alerts in-app.',
      };
      state = state.copyWith(platformStatus: status, statusMessage: msg);
      await evaluateNow();
    }
    return status;
  }

  Future<void> setRuleEnabled(AlertRuleType rule, bool enabled) async {
    final nextSettings = state.settings.copyWithRuleEnabled(rule, enabled);
    state = state.copyWith(settings: nextSettings, clearStatusMessage: true);
    if (!enabled) {
      final clearedMap = Map<AlertRuleType, AlertRuleStateEntry>.from(
        state.ruleStates,
      );
      clearedMap[rule] = const AlertRuleStateEntry();
      state = state.copyWith(ruleStates: clearedMap);
      try {
        await _ref
            .read(notificationPortProvider)
            .cancelAlertNotification(
              AlertRulesService.notificationIdForRule(rule),
            );
      } catch (_) {}
    }
    await _persistSettingsAndSync(nextSettings);
    await evaluateNow();
  }

  Future<void> setLowBatteryThreshold(int pct) async {
    final nextSettings = state.settings.copyWith(lowBatteryThresholdPct: pct);
    state = state.copyWith(settings: nextSettings, clearStatusMessage: true);
    await _persistSettingsAndSync(nextSettings);
    await evaluateNow();
  }

  Future<void> setTemperatureThreshold(double tempC) async {
    final nextSettings = state.settings.copyWith(temperatureThresholdC: tempC);
    state = state.copyWith(settings: nextSettings, clearStatusMessage: true);
    await _persistSettingsAndSync(nextSettings);
    await evaluateNow();
  }

  Future<void> setCooldownMinutes(int minutes) async {
    final nextSettings = state.settings.copyWith(cooldownMinutes: minutes);
    state = state.copyWith(settings: nextSettings, clearStatusMessage: true);
    await _persistSettingsAndSync(nextSettings);
    await evaluateNow();
  }

  Future<void> setQuietHours({
    bool? enabled,
    int? startHour,
    int? endHour,
  }) async {
    final nextSettings = state.settings.copyWith(
      quietHoursEnabled: enabled,
      quietStartHour: startHour,
      quietEndHour: endHour,
    );
    state = state.copyWith(settings: nextSettings, clearStatusMessage: true);
    await _persistSettingsAndSync(nextSettings);
    await evaluateNow();
  }

  Future<void> acknowledgeRule(AlertRuleType rule) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final current = state.ruleStates[rule] ?? const AlertRuleStateEntry();
    final updated = AlertRulesService.acknowledgeRule(
      current,
      nowEpochMs: nowMs,
    );
    final nextMap = Map<AlertRuleType, AlertRuleStateEntry>.from(
      state.ruleStates,
    )..[rule] = updated;
    state = state.copyWith(
      ruleStates: nextMap,
      statusMessage: 'Acknowledged ${rule.label} until condition resets.',
    );
    try {
      await _ref.read(preferencesStoreProvider).setAlertRuntimeState(nextMap);
      await _ref
          .read(notificationPortProvider)
          .cancelAlertNotification(
            AlertRulesService.notificationIdForRule(rule),
          );
    } catch (_) {}
    await evaluateNow();
  }

  Future<void> snoozeRule(AlertRuleType rule, Duration duration) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final current = state.ruleStates[rule] ?? const AlertRuleStateEntry();
    final updated = AlertRulesService.snoozeRule(
      current,
      nowEpochMs: nowMs,
      duration: duration,
    );
    final nextMap = Map<AlertRuleType, AlertRuleStateEntry>.from(
      state.ruleStates,
    )..[rule] = updated;
    state = state.copyWith(
      ruleStates: nextMap,
      statusMessage:
          'Snoozed ${rule.label} for ${duration.inMinutes}m (newly critical levels still alert).',
    );
    try {
      await _ref.read(preferencesStoreProvider).setAlertRuntimeState(nextMap);
      await _ref
          .read(notificationPortProvider)
          .cancelAlertNotification(
            AlertRulesService.notificationIdForRule(rule),
          );
    } catch (_) {}
    await evaluateNow();
  }

  Future<void> openNotificationSettings({String? channelId}) async {
    final res = await _ref
        .read(notificationPortProvider)
        .openNotificationSettings(channelId: channelId);
    if (!_disposed) {
      state = state.copyWith(
        statusMessage:
            res.message ??
            res.fallbackGuide ??
            'Open Android Settings -> Apps -> Stay On -> Notifications',
      );
    }
  }

  Future<void> sendTestNotification() async {
    final status = await refreshPlatformStatus(alsoEvaluate: false);
    if (!status.canPostNotifications) {
      state = state.copyWith(
        statusMessage:
            status.permissionState == NotificationPermissionState.unavailable
            ? 'Notification posting unavailable on this host.'
            : 'Notification permission or OS app notifications are off — open Notification Settings or grant access first.',
      );
      return;
    }
    if (status.blockedChannelIds.contains(AlertRuleType.lowBattery.channelId)) {
      state = state.copyWith(
        statusMessage:
            'The "Battery" notification channel is muted in Android Settings — unmute it to receive battery alerts.',
      );
      return;
    }

    final batteryState = _ref.read(batteryCenterControllerProvider);
    final snap = batteryState.snapshot;
    final int nowMs = DateTime.now().millisecondsSinceEpoch;
    final String obsSummary = snap == null
        ? 'No battery sample read yet.'
        : '${snap.socPct.isAvailable ? "${snap.socPct.value}%" : "Battery % unavailable"} · ${AlertRulesService.freshnessSuffix(snap, isBackgroundCheckIn: false)}';

    final testRequest = AlertNotificationRequest(
      notificationId: 4199,
      channelId: AlertRuleType.lowBattery.channelId,
      ruleType: AlertRuleType.lowBattery,
      title: 'Stay On test notification',
      body:
          'Test only — alerts are working. Latest check: $obsSummary. Tapping opens Stay On with context without changing any setting.',
      dedupKey: 'test:$nowMs',
      targetRoute: '/settings',
      contextSummary: 'Test notification from Settings ($obsSummary).',
      nextActionHint:
          'Alerts will trigger only when an opted-in threshold crosses.',
      capturedAtEpochMs: snap?.capturedAtEpochMs ?? nowMs,
      offerAssistant: true,
    );

    final posted = await _ref
        .read(notificationPortProvider)
        .showAlertNotification(testRequest);
    if (!_disposed) {
      state = state.copyWith(
        statusMessage: posted
            ? 'Test alert sent to the Battery channel.'
            : 'Could not post test notification — check Android channel and notification settings.',
      );
    }
  }

  Future<void> evaluateNow({
    bool isBackgroundCheckIn = false,
    int? explicitHour,
  }) {
    final next = _serialChain.then(
      (_) => _runEvaluation(
        isBackgroundCheckIn: isBackgroundCheckIn,
        explicitHour: explicitHour,
      ),
    );
    _serialChain = next.catchError((_) {});
    return next;
  }

  Future<void> _runEvaluation({
    required bool isBackgroundCheckIn,
    int? explicitHour,
  }) async {
    if (_disposed) return;
    if (!state.settings.hasAnyRuleEnabled &&
        state.ruleDetails.length == AlertRuleType.values.length &&
        state.ruleDetails.values.every(
          (d) => d.status == AlertRuleStatus.disabled,
        )) {
      return;
    }
    final batteryState = _ref.read(batteryCenterControllerProvider);
    final missionState = _ref.read(missionTwinControllerProvider);
    final platformStatus =
        state.platformStatus ?? NotificationPlatformStatus.unavailableHost;

    final int nowMs = DateTime.now().millisecondsSinceEpoch;
    final evalContext = AlertEvaluationContext(
      nowEpochMs: nowMs,
      snapshot: batteryState.snapshot,
      activePlan: missionState.latestForecast != null
          ? missionState.activeDraft
          : null,
      activeForecast: missionState.hasCurrentForecast
          ? missionState.latestForecast
          : null,
      permissionGranted:
          !platformStatus.runtimePermissionRequired ||
          platformStatus.permissionState == NotificationPermissionState.granted,
      appNotificationsEnabled:
          platformStatus.permissionState ==
              NotificationPermissionState.unavailable
          ? true
          : platformStatus.areNotificationsEnabled,
      blockedChannelIds: platformStatus.blockedChannelIds,
      isBackgroundCheckIn: isBackgroundCheckIn,
      localHour: explicitHour,
    );

    final output = AlertRulesService.evaluate(
      settings: state.settings,
      currentStates: state.ruleStates,
      context: evalContext,
    );

    final bool statesChanged = output.nextStates != state.ruleStates;
    if (!_disposed) {
      state = state.copyWith(
        ruleStates: output.nextStates,
        ruleDetails: output.details,
      );
    }

    if (statesChanged) {
      try {
        await _ref
            .read(preferencesStoreProvider)
            .setAlertRuntimeState(output.nextStates);
      } catch (_) {}
    }

    final port = _ref.read(notificationPortProvider);
    for (final req in output.notificationsToSend) {
      try {
        await port.showAlertNotification(req);
      } catch (_) {}
    }
  }

  void dismissTapBanner() {
    state = state.copyWith(clearTapBanner: true);
  }

  Future<void> confirmStayOnSaverFromAlert() async {
    await _ref
        .read(batteryCenterControllerProvider.notifier)
        .setStayOnSaverEnabled(true);
    if (!_disposed) {
      state = state.copyWith(
        clearTapBanner: true,
        statusMessage: 'Stay On Saver turned ON (10s -> 60s in this app only).',
      );
    }
  }

  Future<void> resetAfterDataWipe() async {
    final port = _ref.read(notificationPortProvider);
    final bool hostHasNotifications =
        state.platformStatus != null &&
        state.platformStatus!.permissionState !=
            NotificationPermissionState.unavailable;
    final previousRuleStates = state.ruleStates;

    if (!_disposed) {
      state = state.copyWith(
        settings: const AlertSettings(),
        ruleStates: const {},
        ruleDetails: const {},
        clearTapBanner: true,
        clearStatusMessage: true,
      );
    }

    if (hostHasNotifications) {
      await Future.wait(<Future<void>>[
        for (final rule in AlertRuleType.values)
          if (previousRuleStates[rule]?.lastTriggeredEpochMs != null)
            port
                .cancelAlertNotification(
                  AlertRulesService.notificationIdForRule(rule),
                )
                .catchError((_) {}),
        port.cancelAlertNotification(4199).catchError((_) {}),
        _syncBackgroundConfig(const AlertSettings()),
      ]);
    }
    await evaluateNow();
  }

  Future<void> _persistSettingsAndSync(AlertSettings settings) async {
    try {
      await _ref.read(preferencesStoreProvider).setAlertSettings(settings);
    } catch (_) {}
    await _syncBackgroundConfig(settings);
  }

  Future<void> _syncBackgroundConfig(AlertSettings settings) async {
    try {
      await _ref
          .read(notificationPortProvider)
          .syncBackgroundAlertConfig(settings.toJsonMap());
    } catch (_) {}
  }

  void disposeController() {
    _disposed = true;
    _tapSub?.cancel();
    try {
      WidgetsBinding.instance.removeObserver(this);
    } catch (_) {}
  }
}
