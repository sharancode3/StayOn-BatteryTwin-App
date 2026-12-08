import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/app/app.dart';
import 'package:stay_on/data/preferences/stay_on_preferences.dart';
import 'package:stay_on/domain/alerts/alert_models.dart';
import 'package:stay_on/domain/alerts/alert_rules_service.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/ports/evidence_export_port.dart';
import 'package:stay_on/domain/ports/notification_port.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/features/settings/presentation/settings_controller.dart';
import 'package:stay_on/features/shell/application/app_services_provider.dart';

class _Stage04ContractHost
    implements
        TelemetryPort,
        SafeActionPort,
        LifecyclePort,
        EvidenceExportPort,
        NotificationPort {
  _Stage04ContractHost({required this.capabilities, required this.snapshot});

  DeviceCapabilityProfile capabilities;
  TelemetrySnapshot snapshot;
  bool resolveSettingsIntents = true;
  final List<int> scheduledIntervals = [];
  final List<SettingsTarget> openedTargets = [];
  int permissionRequests = 0;
  NotificationPlatformStatus notifStatus = const NotificationPlatformStatus(
    sdkInt: 35,
    runtimePermissionRequired: true,
    permissionState: NotificationPermissionState.notRequested,
    areNotificationsEnabled: true,
    channels: [
      NotificationChannelInfo(
        channelId: 'battery_alerts',
        name: 'Battery',
        description: 'Battery alerts',
        isCreated: true,
        isBlocked: false,
      ),
      NotificationChannelInfo(
        channelId: 'plan_risk_alerts',
        name: 'Plan risk',
        description: 'Plan risk alerts',
        isCreated: true,
        isBlocked: false,
      ),
      NotificationChannelInfo(
        channelId: 'temperature_alerts',
        name: 'Temperature',
        description: 'Temperature alerts',
        isCreated: true,
        isBlocked: false,
      ),
    ],
  );

  final _telemetryStream = StreamController<TelemetrySnapshot>.broadcast();
  final _tapStream = StreamController<NotificationTapEvent>.broadcast();

  void dispose() {
    _telemetryStream.close();
    _tapStream.close();
  }

  @override
  Future<DeviceCapabilityProfile> probeCapabilities() async => capabilities;

  @override
  Future<TelemetrySnapshot> getSnapshot({
    DeviceCapabilityProfile? capabilities,
  }) async => snapshot;

  @override
  Stream<TelemetrySnapshot> observeChanges() => _telemetryStream.stream;

  @override
  Future<bool> canResolveSettingsIntent(SettingsTarget target) async =>
      resolveSettingsIntents;

  @override
  Future<ActionExecutionResult> openSettingsScreen(
    SettingsTarget target,
  ) async {
    if (!resolveSettingsIntents) {
      return ActionExecutionResult(
        status: ActionExecutionStatus.intentNotResolved,
        target: target.channelValue,
        fallbackGuide: target.manualFallbackGuide,
      );
    }
    openedTargets.add(target);
    return ActionExecutionResult(
      status: ActionExecutionStatus.settingsOpened,
      target: target.channelValue,
    );
  }

  @override
  Future<ActionExecutionResult> setSelfPollingMode(
    SelfPollingMode mode,
  ) async =>
      const ActionExecutionResult(status: ActionExecutionStatus.executedInApp);

  @override
  Future<ActionExecutionResult> updateSelfWorkConstraints({
    required bool requiresCharging,
  }) async =>
      const ActionExecutionResult(status: ActionExecutionStatus.executedInApp);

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
    scheduledIntervals.add(intervalMinutes);
    return const ActionExecutionResult(
      status: ActionExecutionStatus.executedInApp,
      message: 'Scheduled 15+ min JobScheduler check-in.',
    );
  }

  @override
  Future<ActionExecutionResult> cancelPeriodicCheckIn() async =>
      const ActionExecutionResult(status: ActionExecutionStatus.executedInApp);

  @override
  Future<BackgroundCheckInMeta> getLastBackgroundRunMeta() async =>
      const BackgroundCheckInMeta(
        isScheduled: false,
        requiresCharging: false,
        runCount: 0,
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

  @override
  Future<NotificationPlatformStatus> getStatus() async => notifStatus;

  @override
  Future<NotificationPlatformStatus> requestPermission() async {
    permissionRequests++;
    notifStatus = NotificationPlatformStatus(
      sdkInt: notifStatus.sdkInt,
      runtimePermissionRequired: notifStatus.runtimePermissionRequired,
      permissionState: NotificationPermissionState.granted,
      areNotificationsEnabled: true,
      channels: notifStatus.channels,
    );
    return notifStatus;
  }

  @override
  Future<bool> showAlertNotification(AlertNotificationRequest request) async =>
      true;

  @override
  Future<void> cancelAlertNotification(int notificationId) async {}

  @override
  Future<ActionExecutionResult> openNotificationSettings({
    String? channelId,
  }) async => ActionExecutionResult(
    status: ActionExecutionStatus.settingsOpened,
    target: channelId ?? 'APP_NOTIFICATIONS',
  );

  @override
  Future<NotificationTapEvent?> consumeInitialTapEvent() async => null;

  @override
  Stream<NotificationTapEvent> observeTapEvents() => _tapStream.stream;

  @override
  Future<void> syncBackgroundAlertConfig(Map<String, Object?> config) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Stage 04 — Settings, Alerts, and Safe Optimization verification', () {
    test(
      'AndroidManifest and Kotlin handlers preserve narrow permission & JobScheduler bounds',
      () {
        final manifest = File(
          'android/app/src/main/AndroidManifest.xml',
        ).readAsStringSync();
        expect(manifest, contains('android.permission.ACCESS_NETWORK_STATE'));
        expect(manifest, contains('android.permission.POST_NOTIFICATIONS'));
        for (final forbidden in const [
          'PACKAGE_USAGE_STATS',
          'QUERY_ALL_PACKAGES',
          'WRITE_SETTINGS',
          'REQUEST_IGNORE_BATTERY_OPTIMIZATIONS',
          'WAKE_LOCK',
          'SCHEDULE_EXACT_ALARM',
          'USE_EXACT_ALARM',
          'FOREGROUND_SERVICE',
          'RECEIVE_BOOT_COMPLETED',
        ]) {
          expect(manifest, isNot(contains(forbidden)));
        }

        final telemetryKt = File(
          'android/app/src/main/kotlin/dev/stayon/stay_on/TelemetryReader.kt',
        ).readAsStringSync();
        for (final target in SettingsTarget.values) {
          expect(telemetryKt, contains(target.channelValue));
          expect(telemetryKt, contains(target.manualFallbackGuide));
        }

        final jobKt = File(
          'android/app/src/main/kotlin/dev/stayon/stay_on/SnapshotCheckInJobService.kt',
        ).readAsStringSync();
        expect(jobKt, contains('MIN_INTERVAL_MIN = 15L'));
        expect(
          jobKt,
          contains('setRequiredNetworkType(JobInfo.NETWORK_TYPE_NONE)'),
        );
        expect(jobKt, contains('setRequiresBatteryNotLow(true)'));
      },
    );

    test('AlertRulesService never reports unavailable SOC or temp as safe', () {
      final now = DateTime.now().millisecondsSinceEpoch;
      final unavailableSnap = TelemetrySnapshot.fromRawPlatform(
        snapshotId: 's04_unavail',
        sourceType: TelemetrySource.liveDevice,
        capturedAtEpochMs: now,
        elapsedRealtimeMs: 60000,
        freshnessState: FreshnessState.fresh,
        rawCapacityPct: null,
        chargeState: ChargeState.unknown,
        plugSource: PlugSource.unplugged,
        networkTransport: NetTransport.unavailable,
      );

      final output = AlertRulesService.evaluate(
        settings: const AlertSettings(
          lowBatteryEnabled: true,
          temperatureEnabled: true,
        ),
        currentStates: const {},
        context: AlertEvaluationContext(
          nowEpochMs: now,
          snapshot: unavailableSnap,
          permissionGranted: true,
          appNotificationsEnabled: true,
          blockedChannelIds: const {},
        ),
      );

      final lowDetail = output.details[AlertRuleType.lowBattery]!;
      final tempDetail = output.details[AlertRuleType.batteryTemperature]!;
      expect(lowDetail.status, AlertRuleStatus.sensorUnavailable);
      expect(lowDetail.summary, contains('not assumed safe'));
      expect(tempDetail.status, AlertRuleStatus.sensorUnavailable);
      expect(tempDetail.summary, contains('not assumed safe'));
      expect(output.notificationsToSend, isEmpty);
    });

    testWidgets(
      'Settings groups, detail info sheets, temperature guidance citation, and >=15m check-in contract work cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        SharedPreferences.setMockInitialValues({});
        final now = DateTime.now().millisecondsSinceEpoch;
        final host = _Stage04ContractHost(
          capabilities: DeviceCapabilityProfile.unprobed(
            coarseDeviceKey: 'Pixel_Stage04_API35',
            probedAtEpochMs: now,
          ),
          snapshot: TelemetrySnapshot.fromRawPlatform(
            snapshotId: 's04_live',
            sourceType: TelemetrySource.liveDevice,
            capturedAtEpochMs: now,
            elapsedRealtimeMs: 60000,
            freshnessState: FreshnessState.fresh,
            rawCapacityPct: 72,
            chargeState: ChargeState.discharging,
            plugSource: PlugSource.unplugged,
            rawVoltageMv: 3890,
            rawTemperatureC: 33.4,
            isOsPowerSaveMode: false,
            networkTransport: NetTransport.wifi,
          ),
        );
        addTearDown(host.dispose);

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: ProviderScope(
              overrides: [
                telemetryPortProvider.overrideWithValue(host),
                safeActionPortProvider.overrideWithValue(host),
                lifecyclePortProvider.overrideWithValue(host),
                evidenceExportPortProvider.overrideWithValue(host),
                notificationPortProvider.overrideWithValue(host),
                stayOnDatabaseProvider.overrideWith((ref) async => null),
                preferencesStoreProvider.overrideWithValue(
                  SharedPrefsStayOnStore(SharedPreferences.getInstance),
                ),
              ],
              child: const StayOnApp(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Permission must NOT be requested on fresh startup.
        expect(host.permissionRequests, 0);

        final container = ProviderScope.containerOf(
          tester.element(find.byType(StayOnApp)),
        );
        expect(
          container.read(settingsControllerProvider).themeMode,
          ThemeMode.light,
        );

        await tester.tap(find.byTooltip('Settings').first);
        await tester.pumpAndSettle();

        // Monitoring background toggle uses >= 15 min floor.
        await tester.tap(find.text('Opportunistic background check-in'));
        await tester.pumpAndSettle();
        expect(host.scheduledIntervals, [15]);

        // Alerts info sheet explains bounds & temperature citation.
        final alertsInfoFinder = find.byTooltip(
          'About alert rules & thermal guidance',
        );
        await tester.scrollUntilVisible(
          alertsInfoFinder,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(alertsInfoFinder);
        await tester.pumpAndSettle();
        await tester.tap(alertsInfoFinder);
        await tester.pumpAndSettle();
        expect(find.text('Battery alerts & thermal guidance'), findsOneWidget);
        expect(find.textContaining('TRD §3'), findsOneWidget);
        expect(find.textContaining('Long et al., 2026'), findsOneWidget);
        await tester.tap(find.text('Got it'));
        await tester.pumpAndSettle();

        // Scroll to Battery temperature rule and enable it -> prompts permission on first alert.
        final tempRuleFinder = find.text('Battery temperature (Android API)');
        await tester.scrollUntilVisible(
          tempRuleFinder,
          240,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(tempRuleFinder);
        await tester.pumpAndSettle();

        expect(find.text('Allow battery alert notifications?'), findsOneWidget);
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        expect(host.permissionRequests, 1);

        // Temperature guidance is cited, editable, non-universal, and not instant.
        expect(
          find.textContaining('TRD §3 / Long et al., 2026'),
          findsOneWidget,
        );
        expect(find.textContaining('Editable guidance'), findsWidgets);
        expect(
          find.textContaining('not a universal danger boundary'),
          findsOneWidget,
        );
        expect(find.textContaining('instant safety monitor'), findsOneWidget);

        // Assistant & Privacy info sheets exist cleanly.
        final assistantInfo = find.byTooltip(
          'About Stay On Assistant runtime & privacy',
        );
        await tester.scrollUntilVisible(
          assistantInfo,
          240,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(assistantInfo);
        await tester.pumpAndSettle();
        expect(find.text('Assistant runtime & privacy'), findsOneWidget);
        await tester.tap(find.text('Got it'));
        await tester.pumpAndSettle();

        final privacyInfo = find.byTooltip('About local storage & data wipe');
        await tester.scrollUntilVisible(
          privacyInfo,
          240,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(privacyInfo);
        await tester.pumpAndSettle();
        expect(find.text('Local privacy & clear-data scope'), findsOneWidget);
        await tester.tap(find.text('Got it'));
        await tester.pumpAndSettle();
      },
    );
  });
}
