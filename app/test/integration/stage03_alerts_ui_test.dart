import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/app/app.dart';
import 'package:stay_on/data/db/stay_on_sql_executor.dart';
import 'package:stay_on/data/preferences/stay_on_preferences.dart';
import 'package:stay_on/domain/alerts/alert_models.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/ports/evidence_export_port.dart';
import 'package:stay_on/domain/ports/notification_port.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/features/shell/application/app_services_provider.dart';

import '../support/win_sqlite_executor.dart';

class _Stage03FakeHost
    implements
        TelemetryPort,
        SafeActionPort,
        LifecyclePort,
        EvidenceExportPort {
  _Stage03FakeHost({required this.capabilities, required this.snapshot});

  DeviceCapabilityProfile capabilities;
  TelemetrySnapshot snapshot;
  bool isJobScheduled = false;
  bool requiresChargingConstraint = false;
  final _controller = StreamController<TelemetrySnapshot>.broadcast();

  void pushSnapshot(TelemetrySnapshot next) {
    snapshot = next;
    _controller.add(next);
  }

  void dispose() {
    _controller.close();
  }

  @override
  Future<DeviceCapabilityProfile> probeCapabilities() async => capabilities;

  @override
  Future<TelemetrySnapshot> getSnapshot({
    DeviceCapabilityProfile? capabilities,
  }) async => snapshot;

  @override
  Stream<TelemetrySnapshot> observeChanges() => _controller.stream;

  @override
  Future<bool> canResolveSettingsIntent(SettingsTarget target) async => true;

  @override
  Future<ActionExecutionResult> openSettingsScreen(
    SettingsTarget target,
  ) async => ActionExecutionResult(
    status: ActionExecutionStatus.settingsOpened,
    target: target.channelValue,
  );

  @override
  Future<ActionExecutionResult> setSelfPollingMode(
    SelfPollingMode mode,
  ) async =>
      const ActionExecutionResult(status: ActionExecutionStatus.executedInApp);

  @override
  Future<ActionExecutionResult> updateSelfWorkConstraints({
    required bool requiresCharging,
  }) async {
    requiresChargingConstraint = requiresCharging;
    return const ActionExecutionResult(
      status: ActionExecutionStatus.executedInApp,
    );
  }

  @override
  Future<ActionExecutionResult> setOwnLocationPriority({
    required bool enabledBalanced,
  }) async =>
      const ActionExecutionResult(status: ActionExecutionStatus.executedInApp);

  @override
  Future<ActionExecutionResult> schedulePeriodicCheckIn({
    int intervalMinutes = LifecyclePort.minPeriodicMinutes,
    bool requiresCharging = false,
  }) async {
    isJobScheduled = true;
    requiresChargingConstraint = requiresCharging;
    return const ActionExecutionResult(
      status: ActionExecutionStatus.executedInApp,
      message: 'Opportunistic 15+ min check-in scheduled.',
    );
  }

  @override
  Future<ActionExecutionResult> cancelPeriodicCheckIn() async {
    isJobScheduled = false;
    return const ActionExecutionResult(
      status: ActionExecutionStatus.executedInApp,
      message: 'Background check-in turned off.',
    );
  }

  @override
  Future<BackgroundCheckInMeta> getLastBackgroundRunMeta() async =>
      BackgroundCheckInMeta(
        isScheduled: isJobScheduled,
        requiresCharging: requiresChargingConstraint,
        runCount: isJobScheduled ? 2 : 0,
        lastRunEpochMs: isJobScheduled
            ? snapshot.capturedAtEpochMs - 900000
            : null,
      );

  @override
  Future<List<TelemetrySnapshot>> drainPendingBackgroundCheckIns() async =>
      const [];

  @override
  Future<ExportExecutionResult> exportSanitizedFile({
    required String fileName,
    required String mimeType,
    required String content,
    required ExportMode mode,
  }) async => const ExportExecutionResult(
    status: ExportStatus.saved,
    fileName: 'ok.json',
    message: 'ok',
  );
}

class _Stage03FakeNotificationPort implements NotificationPort {
  _Stage03FakeNotificationPort({required this.status});

  NotificationPlatformStatus status;
  NotificationPlatformStatus? nextRequestStatus;
  int requestCount = 0;
  final List<AlertNotificationRequest> shownNotifications = [];
  final List<int> canceledIds = [];
  final List<String?> openedSettingsChannels = [];
  final List<Map<String, Object?>> syncedBgConfigs = [];
  NotificationTapEvent? initialTap;
  final _tapController = StreamController<NotificationTapEvent>.broadcast();

  void emitTap(NotificationTapEvent tap) => _tapController.add(tap);

  void dispose() => _tapController.close();

  @override
  Future<NotificationPlatformStatus> getStatus() async => status;

  @override
  Future<NotificationPlatformStatus> requestPermission() async {
    requestCount++;
    if (nextRequestStatus != null) {
      status = nextRequestStatus!;
    }
    return status;
  }

  @override
  Future<bool> showAlertNotification(AlertNotificationRequest request) async {
    if (!status.canPostNotifications ||
        status.blockedChannelIds.contains(request.channelId)) {
      return false;
    }
    shownNotifications.add(request);
    return true;
  }

  @override
  Future<void> cancelAlertNotification(int notificationId) async {
    canceledIds.add(notificationId);
  }

  @override
  Future<ActionExecutionResult> openNotificationSettings({
    String? channelId,
  }) async {
    openedSettingsChannels.add(channelId);
    return const ActionExecutionResult(
      status: ActionExecutionStatus.settingsOpened,
    );
  }

  @override
  Future<NotificationTapEvent?> consumeInitialTapEvent() async {
    final t = initialTap;
    initialTap = null;
    return t;
  }

  @override
  Stream<NotificationTapEvent> observeTapEvents() => _tapController.stream;

  @override
  Future<void> syncBackgroundAlertConfig(Map<String, Object?> config) async {
    syncedBgConfigs.add(config);
  }
}

NotificationPlatformStatus _api33Status(
  NotificationPermissionState perm, {
  bool appEnabled = true,
  bool batteryChannelBlocked = false,
}) {
  return NotificationPlatformStatus(
    sdkInt: 36,
    runtimePermissionRequired: true,
    permissionState: perm,
    areNotificationsEnabled: appEnabled,
    channels: [
      NotificationChannelInfo(
        channelId: 'battery_alerts',
        name: 'Battery',
        description: 'Battery desc',
        isCreated: true,
        isBlocked: batteryChannelBlocked,
      ),
      const NotificationChannelInfo(
        channelId: 'plan_risk_alerts',
        name: 'Plan risk',
        description: 'Plan risk desc',
        isCreated: true,
        isBlocked: false,
      ),
      const NotificationChannelInfo(
        channelId: 'temperature_alerts',
        name: 'Temperature',
        description: 'Temp desc',
        isCreated: true,
        isBlocked: false,
      ),
    ],
  );
}

NotificationPlatformStatus _api32Status({bool appEnabled = true}) {
  return NotificationPlatformStatus(
    sdkInt: 32,
    runtimePermissionRequired: false,
    permissionState: NotificationPermissionState.granted,
    areNotificationsEnabled: appEnabled,
    channels: const [
      NotificationChannelInfo(
        channelId: 'battery_alerts',
        name: 'Battery',
        description: 'Battery desc',
        isCreated: true,
        isBlocked: false,
      ),
      NotificationChannelInfo(
        channelId: 'plan_risk_alerts',
        name: 'Plan risk',
        description: 'Plan risk desc',
        isCreated: true,
        isBlocked: false,
      ),
      NotificationChannelInfo(
        channelId: 'temperature_alerts',
        name: 'Temperature',
        description: 'Temp desc',
        isCreated: true,
        isBlocked: false,
      ),
    ],
  );
}

Widget _buildStage03TestApp({
  required StayOnSqlDatabase db,
  required _Stage03FakeHost host,
  required StayOnPreferencesStore prefs,
  required _Stage03FakeNotificationPort notifPort,
}) {
  return ProviderScope(
    overrides: [
      stayOnDatabaseProvider.overrideWith((ref) async => db),
      telemetryPortProvider.overrideWithValue(host),
      safeActionPortProvider.overrideWithValue(host),
      lifecyclePortProvider.overrideWithValue(host),
      evidenceExportPortProvider.overrideWithValue(host),
      preferencesStoreProvider.overrideWithValue(prefs),
      notificationPortProvider.overrideWithValue(notifPort),
    ],
    child: const StayOnApp(),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Android 13+ contextual permission grant/deny, channel block, threshold trigger, tap confirmation & relaunch work cleanly',
    (tester) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 1.35;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final db = await WinSqliteDatabase.openInMemory();
      addTearDown(() async => db.close());

      SharedPreferences.setMockInitialValues({
        'stayon.has_completed_first_run_check': true,
      });
      final prefs = SharedPrefsStayOnStore(SharedPreferences.getInstance);
      final host = _Stage03FakeHost(
        capabilities: DeviceCapabilityProfile.unprobed(
          coarseDeviceKey: 'Pixel_Test_API36',
          probedAtEpochMs: nowMs,
        ),
        snapshot: TelemetrySnapshot.fromRawPlatform(
          snapshotId: 's_init',
          sourceType: TelemetrySource.liveDevice,
          capturedAtEpochMs: nowMs,
          elapsedRealtimeMs: 600000,
          freshnessState: FreshnessState.fresh,
          rawCapacityPct: 45,
          chargeState: ChargeState.discharging,
          plugSource: PlugSource.unplugged,
          rawTemperatureC: null,
          networkTransport: NetTransport.wifi,
        ),
      );
      addTearDown(host.dispose);

      final notifPort = _Stage03FakeNotificationPort(
        status: _api33Status(NotificationPermissionState.notRequested),
      )..nextRequestStatus = _api33Status(NotificationPermissionState.denied);
      addTearDown(notifPort.dispose);

      await tester.pumpWidget(
        _buildStage03TestApp(
          db: db,
          host: host,
          prefs: prefs,
          notifPort: notifPort,
        ),
      );
      await tester.pumpAndSettle();

      // Zero permission requests on launch!
      expect(notifPort.requestCount, 0);

      // Navigate to Settings -> opening Settings does NOT request permission either!
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(notifPort.requestCount, 0);
      expect(
        find.textContaining('Notification permission: Not requested yet'),
        findsOneWidget,
      );

      // Enable first alert ('Low battery level') -> explains why first!
      final lowToggle = find.text('Low battery level');
      await tester.ensureVisible(lowToggle);
      await tester.tap(lowToggle);
      await tester.pumpAndSettle();
      expect(find.text('Allow battery alert notifications?'), findsOneWidget);

      // Continue requests POST_NOTIFICATIONS -> simulated deny keeps rule & app usable!
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(notifPort.requestCount, 1);
      expect(
        find.textContaining('Notification permission denied'),
        findsOneWidget,
      );

      // All core destinations remain 100% usable even with denied permission!
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);
      await tester.tap(find.text('Plan'));
      await tester.pumpAndSettle();
      expect(find.text('Plan before your next charge'), findsOneWidget);

      // Return to Settings, grant permission, verify test notification & live breach trigger!
      final planGear = find.byTooltip('Settings');
      await tester.ensureVisible(planGear);
      await tester.tap(planGear);
      await tester.pumpAndSettle();

      notifPort.nextRequestStatus = _api33Status(
        NotificationPermissionState.granted,
      );
      final allowBtn = find.text('Allow notifications');
      await tester.ensureVisible(allowBtn);
      await tester.tap(allowBtn);
      await tester.pumpAndSettle();
      expect(notifPort.requestCount, 2);

      // Enable battery temperature too and check sensor-unavailable honesty!
      final tempToggle = find.text('Battery temperature (Android API)');
      await tester.ensureVisible(tempToggle);
      await tester.tap(tempToggle);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('sensor unavailable', findRichText: false),
        findsWidgets,
      );

      // Send test alert!
      final testBtn = find.text('Send test alert');
      await tester.ensureVisible(testBtn);
      await tester.tap(testBtn);
      await tester.pumpAndSettle();
      expect(
        notifPort.shownNotifications.any((n) => n.notificationId == 4199),
        isTrue,
      );

      // Push live battery drop to 18% -> fires single Low Battery notification + shows Acknowledge!
      final nextMs = DateTime.now().millisecondsSinceEpoch;
      host.pushSnapshot(
        TelemetrySnapshot.fromRawPlatform(
          snapshotId: 's_drop_18',
          sourceType: TelemetrySource.liveDevice,
          capturedAtEpochMs: nextMs,
          elapsedRealtimeMs: 620000,
          freshnessState: FreshnessState.fresh,
          rawCapacityPct: 18,
          chargeState: ChargeState.discharging,
          plugSource: PlugSource.unplugged,
          networkTransport: NetTransport.wifi,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        notifPort.shownNotifications.where(
          (n) =>
              n.ruleType == AlertRuleType.lowBattery &&
              n.notificationId == 4101,
        ),
        hasLength(1),
      );

      final ackBtn = find.text('Acknowledge');
      await tester.ensureVisible(ackBtn);
      await tester.tap(ackBtn);
      await tester.pumpAndSettle();
      expect(notifPort.canceledIds, contains(4101));

      // Verify channel-block state handling!
      notifPort.status = _api33Status(
        NotificationPermissionState.granted,
        batteryChannelBlocked: true,
      );
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Unmute Battery'), findsOneWidget);
      await tester.ensureVisible(find.text('Unmute Battery'));
      await tester.tap(find.text('Unmute Battery'));
      await tester.pumpAndSettle();
      expect(notifPort.openedSettingsChannels, contains('battery_alerts'));

      // Notification tap routes safely, offers Assistant context, & confirms Stay On Saver!
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      notifPort.emitTap(
        const NotificationTapEvent(
          targetRoute: '/improve',
          ruleType: AlertRuleType.lowBattery,
          title: 'Low battery: 18% remaining',
          body: 'Measured 18% <= 20%.',
          contextSummary: 'Battery dropped to 18% (threshold 20%).',
          nextActionHint: 'Review Stay On Saver.',
          suggestedSettingsConfirmation: 'stay_on_saver',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Low battery: 18% remaining'), findsOneWidget);
      await tester.tap(find.text('Ask Assistant (with context)'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close assistant'), findsOneWidget);
      expect(
        find.textContaining('Battery dropped to 18% (threshold 20%)'),
        findsWidgets,
      );
      await tester.tap(find.byTooltip('Close assistant'));
      await tester.pumpAndSettle();

      // Settings change only occurs after explicit confirmation!
      await tester.tap(find.text('Turn on Stay On Saver…'));
      await tester.pumpAndSettle();
      expect(find.text('Turn on Stay On Saver?'), findsOneWidget);
      await tester.tap(find.text('Confirm Stay On Saver'));
      await tester.pumpAndSettle();
      expect(find.text('Low battery: 18% remaining'), findsNothing);

      // Cold relaunch restores persisted alert rules!
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        _buildStage03TestApp(
          db: db,
          host: host,
          prefs: prefs,
          notifPort: notifPort,
        ),
      );
      await tester.pumpAndSettle();
      expect((await prefs.getAlertSettings()).lowBatteryEnabled, isTrue);

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Android 12 path requires no runtime dialog & Clear All Local Data resets alert state',
    (tester) async {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final db = await WinSqliteDatabase.openInMemory();
      addTearDown(() async => db.close());

      SharedPreferences.setMockInitialValues({
        'stayon.has_completed_first_run_check': true,
      });
      final prefs = SharedPrefsStayOnStore(SharedPreferences.getInstance);
      final host = _Stage03FakeHost(
        capabilities: DeviceCapabilityProfile.unprobed(
          coarseDeviceKey: 'OldPhone_API32',
          probedAtEpochMs: nowMs,
        ),
        snapshot: TelemetrySnapshot.fromRawPlatform(
          snapshotId: 's_api32',
          sourceType: TelemetrySource.liveDevice,
          capturedAtEpochMs: nowMs,
          elapsedRealtimeMs: 600000,
          freshnessState: FreshnessState.fresh,
          rawCapacityPct: 60,
          chargeState: ChargeState.discharging,
          plugSource: PlugSource.unplugged,
          networkTransport: NetTransport.wifi,
        ),
      );
      addTearDown(host.dispose);

      final notifPort = _Stage03FakeNotificationPort(status: _api32Status());
      addTearDown(notifPort.dispose);

      await tester.pumpWidget(
        _buildStage03TestApp(
          db: db,
          host: host,
          prefs: prefs,
          notifPort: notifPort,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Android 12 or lower'), findsOneWidget);

      final lowToggle = find.text('Low battery level');
      await tester.ensureVisible(lowToggle);
      await tester.tap(lowToggle);
      await tester.pumpAndSettle();
      // Zero runtime dialog shown on Android 12!
      expect(find.text('Allow battery alert notifications?'), findsNothing);
      expect(notifPort.requestCount, 0);
      expect((await prefs.getAlertSettings()).lowBatteryEnabled, isTrue);

      // Clear All Local Data resets all alerts back to OFF!
      final clearBtn = find.text('Clear All Local Data');
      await tester.ensureVisible(clearBtn);
      await tester.tap(clearBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Erase All Data'));
      await tester.pumpAndSettle();
      expect((await prefs.getAlertSettings()).hasAnyRuleEnabled, isFalse);

      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('1. Appearance'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Battery & Device Check'), findsOneWidget);
    },
  );
}
