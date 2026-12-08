import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/app/app.dart';
import 'package:stay_on/data/preferences/stay_on_preferences.dart';
import 'package:stay_on/domain/alerts/alert_models.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/ports/evidence_export_port.dart';
import 'package:stay_on/domain/ports/notification_port.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/domain/replay/deterministic_replay_provider.dart';
import 'package:stay_on/features/mission/presentation/mission_twin_controller.dart';
import 'package:stay_on/features/settings/presentation/settings_controller.dart';
import 'package:stay_on/features/shell/application/app_services_provider.dart';

class _Stage04OptimizeFakeHost
    implements
        TelemetryPort,
        SafeActionPort,
        LifecyclePort,
        EvidenceExportPort {
  _Stage04OptimizeFakeHost({
    required this.snapshot,
    required this.capabilities,
  });

  TelemetrySnapshot snapshot;
  final DeviceCapabilityProfile capabilities;
  bool resolveSettingsIntent = true;
  SelfPollingMode? lastPollingMode;
  bool isJobScheduled = true;
  int cancelCheckInCalls = 0;
  int getSnapshotCalls = 0;
  final List<SettingsTarget> openedTargets = [];
  final _controller = StreamController<TelemetrySnapshot>.broadcast();

  void dispose() => _controller.close();

  @override
  Future<DeviceCapabilityProfile> probeCapabilities() async => capabilities;

  @override
  Future<TelemetrySnapshot> getSnapshot({
    DeviceCapabilityProfile? capabilities,
  }) async {
    getSnapshotCalls++;
    return snapshot;
  }

  @override
  Stream<TelemetrySnapshot> observeChanges() => _controller.stream;

  @override
  Future<bool> canResolveSettingsIntent(SettingsTarget target) async =>
      resolveSettingsIntent;

  @override
  Future<ActionExecutionResult> openSettingsScreen(
    SettingsTarget target,
  ) async {
    if (!resolveSettingsIntent) {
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
  Future<ActionExecutionResult> setOwnLocationPriority({
    required bool enabledBalanced,
  }) async =>
      const ActionExecutionResult(status: ActionExecutionStatus.executedInApp);

  @override
  Future<ActionExecutionResult> setSelfPollingMode(SelfPollingMode mode) async {
    lastPollingMode = mode;
    return const ActionExecutionResult(
      status: ActionExecutionStatus.executedInApp,
    );
  }

  @override
  Future<ActionExecutionResult> updateSelfWorkConstraints({
    required bool requiresCharging,
  }) async =>
      const ActionExecutionResult(status: ActionExecutionStatus.executedInApp);

  @override
  Future<ActionExecutionResult> schedulePeriodicCheckIn({
    int intervalMinutes = LifecyclePort.minPeriodicMinutes,
    bool requiresCharging = false,
  }) async {
    isJobScheduled = true;
    return const ActionExecutionResult(
      status: ActionExecutionStatus.executedInApp,
      message: 'Scheduled.',
    );
  }

  @override
  Future<ActionExecutionResult> cancelPeriodicCheckIn() async {
    cancelCheckInCalls++;
    isJobScheduled = false;
    return const ActionExecutionResult(
      status: ActionExecutionStatus.executedInApp,
      message: 'Cancelled.',
    );
  }

  @override
  Future<BackgroundCheckInMeta> getLastBackgroundRunMeta() async =>
      BackgroundCheckInMeta(
        isScheduled: isJobScheduled,
        requiresCharging: false,
        runCount: 1,
        lastRunEpochMs: snapshot.capturedAtEpochMs - 60000,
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

class _NoopNotificationPort implements NotificationPort {
  final _tapController = StreamController<NotificationTapEvent>.broadcast();

  void dispose() => _tapController.close();

  @override
  Future<NotificationPlatformStatus> getStatus() async =>
      const NotificationPlatformStatus(
        sdkInt: 36,
        runtimePermissionRequired: true,
        permissionState: NotificationPermissionState.granted,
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

  @override
  Future<NotificationPlatformStatus> requestPermission() => getStatus();

  @override
  Future<bool> showAlertNotification(AlertNotificationRequest request) async =>
      true;

  @override
  Future<void> cancelAlertNotification(int notificationId) async {}

  @override
  Future<ActionExecutionResult> openNotificationSettings({
    String? channelId,
  }) async =>
      const ActionExecutionResult(status: ActionExecutionStatus.settingsOpened);

  @override
  Future<NotificationTapEvent?> consumeInitialTapEvent() async => null;

  @override
  Stream<NotificationTapEvent> observeTapEvents() => _tapController.stream;

  @override
  Future<void> syncBackgroundAlertConfig(Map<String, Object?> config) async {}
}

TelemetrySnapshot _liveSnap({int soc = 64, bool powerSave = false}) {
  return TelemetrySnapshot.fromRawPlatform(
    snapshotId: 'live_stage04_${soc}_$powerSave',
    sourceType: TelemetrySource.liveDevice,
    capturedAtEpochMs: DateTime.now().millisecondsSinceEpoch,
    elapsedRealtimeMs: 120000,
    freshnessState: FreshnessState.fresh,
    rawCapacityPct: soc,
    chargeState: ChargeState.discharging,
    plugSource: PlugSource.unplugged,
    rawVoltageMv: 3850,
    isOsPowerSaveMode: powerSave,
    networkTransport: NetTransport.cellular,
  );
}

Widget _buildApp(
  _Stage04OptimizeFakeHost host, {
  required _NoopNotificationPort notifications,
}) {
  return MediaQuery(
    data: const MediaQueryData(disableAnimations: true),
    child: ProviderScope(
      overrides: [
        telemetryPortProvider.overrideWithValue(host),
        safeActionPortProvider.overrideWithValue(host),
        lifecyclePortProvider.overrideWithValue(host),
        evidenceExportPortProvider.overrideWithValue(host),
        notificationPortProvider.overrideWithValue(notifications),
        stayOnDatabaseProvider.overrideWith((_) async => null),
        preferencesStoreProvider.overrideWithValue(
          SharedPrefsStayOnStore(SharedPreferences.getInstance),
        ),
      ],
      child: const StayOnApp(),
    ),
  );
}

Future<void> _scrollAndTapText(WidgetTester tester, String label) async {
  final finder = find.text(label);
  await tester.scrollUntilVisible(
    finder,
    220,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'Stage 04 — Android boundary explainer, zero forbidden permissions, keep-needed intents, and Apply/Undo for all Stay On controls',
    (tester) async {
      // Verify AndroidManifest.xml declares zero forbidden background-killer or spying permissions.
      final manifest = File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync();
      expect(manifest.contains('QUERY_ALL_PACKAGES'), isFalse);
      expect(manifest.contains('PACKAGE_USAGE_STATS'), isFalse);
      expect(manifest.contains('KILL_BACKGROUND_PROCESSES'), isFalse);
      expect(manifest.contains('BIND_ACCESSIBILITY_SERVICE'), isFalse);

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final host = _Stage04OptimizeFakeHost(
        snapshot: _liveSnap(soc: 62),
        capabilities: DeviceCapabilityProfile.unprobed(),
      );
      final notifications = _NoopNotificationPort();
      addTearDown(host.dispose);
      addTearDown(notifications.dispose);

      await tester.pumpWidget(_buildApp(host, notifications: notifications));
      await tester.pumpAndSettle();

      // Enable background check-in & local model opt-in via SettingsController
      // so Apply Stay On optimizations reverses a non-optimized starting state.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NavigationBar)),
      );
      final settingsCtrl = container.read(settingsControllerProvider.notifier);
      await settingsCtrl.setBackgroundCheckInOptIn(true);
      await settingsCtrl.setAssistantLocalModelOptIn(true);
      await tester.pumpAndSettle();

      // Navigate to Improve.
      await tester.tap(find.text('Improve'));
      await tester.pumpAndSettle();

      expect(find.text('Safe Optimize Boundaries'), findsOneWidget);
      expect(find.textContaining('apps cleaned'), findsNothing);
      expect(find.textContaining('RAM freed'), findsNothing);
      expect(find.textContaining('phone battery saved'), findsNothing);

      // Expand "Why Stay On does not stop other apps" and choose needed apps.
      await _scrollAndTapText(tester, 'Why Stay On does not stop other apps');
      expect(find.textContaining('killBackgroundProcesses'), findsOneWidget);
      await _scrollAndTapText(tester, 'Work & Calendar');
      await _scrollAndTapText(tester, 'Security & Find Device');

      // Apply Stay On optimizations (Before/After bundle: 60s refresh, reduced motion,
      // cancel periodic check-in, and reduced-compute Assistant mode).
      await _scrollAndTapText(tester, 'Apply Stay On optimizations');
      expect(host.lastPollingMode, SelfPollingMode.saver);
      expect(host.cancelCheckInCalls, 1);
      final afterApplySettings = container.read(settingsControllerProvider);
      expect(afterApplySettings.reducedMotion, isTrue);
      expect(afterApplySettings.backgroundCheckInOptIn, isFalse);
      expect(afterApplySettings.assistantLocalModelOptIn, isFalse);
      expect(find.text('Stay On optimizations active'), findsOneWidget);

      // Undo restores exact prior Stay On configuration.
      await _scrollAndTapText(tester, 'Undo Stay On optimizations');
      expect(host.lastPollingMode, SelfPollingMode.normal);
      final afterUndoSettings = container.read(settingsControllerProvider);
      expect(afterUndoSettings.reducedMotion, isFalse);
      expect(afterUndoSettings.backgroundCheckInOptIn, isTrue);
      expect(afterUndoSettings.assistantLocalModelOptIn, isTrue);

      // Scroll down to Curated Checklist to verify the user's kept-apps note is surfaced.
      await tester.scrollUntilVisible(
        find.text('Curated Device & Prep Checklist'),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Keeping active in background per your choice:'),
        findsOneWidget,
      );
      expect(find.textContaining('Work & Calendar'), findsWidgets);
      expect(find.textContaining('Security & Find Device'), findsWidgets);
    },
  );

  testWidgets(
    'Stage 04 — Critical preservation, recommendation Ignore/Restore, destination confirmation, fallback guide & OS return re-read',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final host = _Stage04OptimizeFakeHost(
        snapshot: _liveSnap(soc: 42, powerSave: false),
        capabilities: DeviceCapabilityProfile.unprobed(),
      );
      final notifications = _NoopNotificationPort();
      addTearDown(host.dispose);
      addTearDown(notifications.dispose);

      await tester.pumpWidget(_buildApp(host, notifications: notifications));
      await tester.pumpAndSettle();

      // Seed a multi-activity preset where Navigation (segment 0) is Critical
      // and optional segments offer valid plan-only tradeoffs.
      await tester.tap(find.text('Plan'));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NavigationBar)),
      );
      final missionCtrl = container.read(
        missionTwinControllerProvider.notifier,
      );
      missionCtrl.selectPreset(ReplayScenarioId.navCamera4k90m);
      missionCtrl.setHorizonMin(120);
      missionCtrl.updateSegment(
        2,
        durationMin: 30,
        priority: SegmentPriority.deferrable,
        brightnessTier: BrightnessTier.high,
        networkSignalTier: NetworkSignalTier.fiveGGood,
      );
      missionCtrl.runForecast();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Improve'));
      await tester.pumpAndSettle();

      // Check action tiers & Critical preservation copy.
      expect(find.text('Simulate · Plan edit'), findsWidgets);
      expect(
        find.textContaining('Navigation (45m)', findRichText: true),
        findsWidgets,
      );

      // Ignore the top ranked recommendation -> list updates cleanly; Restore brings it back.
      final ignoreBtns = find.text('Ignore');
      expect(ignoreBtns, findsWidgets);
      await tester.scrollUntilVisible(
        ignoreBtns.first,
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(ignoreBtns.first);
      await tester.pumpAndSettle();
      expect(find.text('Restore ignored options (1)'), findsOneWidget);

      await _scrollAndTapText(tester, 'Restore ignored options (1)');
      expect(find.text('Restore ignored options (1)'), findsNothing);

      // Check direct self-control and OS settings tiers lower on the screen.
      await tester.scrollUntilVisible(
        find.text('Stay On App Controls'),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('This app only'), findsOneWidget);

      // Destination confirmation: Cancel does NOT launch Android Settings.
      await _scrollAndTapText(tester, 'Battery Optimization…');
      expect(
        find.text('Open Android Battery Optimization Settings?'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(host.openedTargets, isEmpty);

      // Confirm opens SettingsTarget.batteryOptimization.
      final callsBeforeReturn = host.getSnapshotCalls;
      await _scrollAndTapText(tester, 'Battery Optimization…');
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Open Android Settings'),
        ),
      );
      await tester.pumpAndSettle();
      expect(host.openedTargets, [SettingsTarget.batteryOptimization]);

      // Simulate returning from Android Settings with Battery Saver now ON.
      host.snapshot = _liveSnap(soc: 42, powerSave: true);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(host.getSnapshotCalls, greaterThan(callsBeforeReturn));

      // Network & Wi-Fi handoff when OEM missing -> shows honest fallback text.
      host.resolveSettingsIntent = false;
      await _scrollAndTapText(tester, 'Network & Wi-Fi…');
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Open Android Settings'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Android Settings (you decide)'),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Open Android Settings'), findsOneWidget);
      expect(
        find.textContaining('System Battery Saver: ON (Measured OS API)'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Open Settings -> Network & internet -> Wi-Fi'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Stage 04 — Narrow 320dp at 1.35x text scale in Light & Dark themes renders without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final host = _Stage04OptimizeFakeHost(
        snapshot: _liveSnap(soc: 55),
        capabilities: DeviceCapabilityProfile.unprobed(),
      );
      final notifications = _NoopNotificationPort();
      addTearDown(host.dispose);
      addTearDown(notifications.dispose);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            disableAnimations: true,
            textScaler: TextScaler.linear(1.35),
          ),
          child: ProviderScope(
            overrides: [
              telemetryPortProvider.overrideWithValue(host),
              safeActionPortProvider.overrideWithValue(host),
              lifecyclePortProvider.overrideWithValue(host),
              evidenceExportPortProvider.overrideWithValue(host),
              notificationPortProvider.overrideWithValue(notifications),
              stayOnDatabaseProvider.overrideWith((_) async => null),
              preferencesStoreProvider.overrideWithValue(
                SharedPrefsStayOnStore(SharedPreferences.getInstance),
              ),
            ],
            child: const StayOnApp(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Improve'),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(NavigationBar)),
      );
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        await container
            .read(settingsControllerProvider.notifier)
            .setThemeMode(mode);
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Battery Optimization…'),
          220,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Battery Optimization…'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      }
    },
  );
}
