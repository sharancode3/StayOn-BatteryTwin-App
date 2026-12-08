import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/app/app.dart';
import 'package:stay_on/app/router.dart';
import 'package:stay_on/data/preferences/stay_on_preferences.dart';
import 'package:stay_on/domain/alerts/alert_models.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/ports/evidence_export_port.dart';
import 'package:stay_on/domain/ports/local_language_model_port.dart';
import 'package:stay_on/domain/ports/notification_port.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/features/assistant/application/assistant_controller.dart';
import 'package:stay_on/features/mission/presentation/mission_twin_controller.dart';
import 'package:stay_on/features/settings/presentation/settings_controller.dart';
import 'package:stay_on/features/shell/application/app_services_provider.dart';
import 'package:stay_on/features/telemetry/presentation/battery_center_controller.dart';
import 'package:stay_on/features/telemetry/presentation/battery_center_state.dart';

class _TriageFakeHost
    implements
        TelemetryPort,
        SafeActionPort,
        LifecyclePort,
        EvidenceExportPort,
        NotificationPort {
  _TriageFakeHost({required this.snapshot});

  final TelemetrySnapshot snapshot;
  final StreamController<TelemetrySnapshot> _snapCtrl =
      StreamController<TelemetrySnapshot>.broadcast();
  final StreamController<NotificationTapEvent> _tapCtrl =
      StreamController<NotificationTapEvent>.broadcast();

  void dispose() {
    _snapCtrl.close();
    _tapCtrl.close();
  }

  @override
  Future<DeviceCapabilityProfile> probeCapabilities() async =>
      DeviceCapabilityProfile.unprobed();

  @override
  Future<TelemetrySnapshot> getSnapshot({
    DeviceCapabilityProfile? capabilities,
  }) async => snapshot;

  @override
  Stream<TelemetrySnapshot> observeChanges() => _snapCtrl.stream;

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
  Future<ActionExecutionResult> setOwnLocationPriority({
    required bool enabledBalanced,
  }) async =>
      const ActionExecutionResult(status: ActionExecutionStatus.executedInApp);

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
  Future<ActionExecutionResult> schedulePeriodicCheckIn({
    int intervalMinutes = LifecyclePort.minPeriodicMinutes,
    bool requiresCharging = false,
  }) async =>
      const ActionExecutionResult(status: ActionExecutionStatus.executedInApp);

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
    fileName: 'triage.json',
    message: 'ok',
  );

  @override
  Future<NotificationPlatformStatus> getStatus() async =>
      const NotificationPlatformStatus(
        sdkInt: 36,
        runtimePermissionRequired: true,
        permissionState: NotificationPermissionState.notRequested,
        areNotificationsEnabled: true,
        channels: [],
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
  Stream<NotificationTapEvent> observeTapEvents() => _tapCtrl.stream;

  @override
  Future<void> syncBackgroundAlertConfig(Map<String, Object?> config) async {}
}

class _FakeModelPort implements LocalLanguageModelPort {
  @override
  Future<LocalModelStatus> getStatus() async =>
      LocalModelStatus.notBundledFallback;

  @override
  Future<LocalModelStatus> prepareIfEligible({required bool optedIn}) async =>
      LocalModelStatus.notBundledFallback;

  @override
  Future<String?> generateStructuredPlanJson({
    required String promptJson,
    required Duration timeout,
  }) async => null;

  @override
  Future<void> cancelActive() async {}

  @override
  Future<void> releaseMemory() async {}

  @override
  Future<LocalModelStatus> deleteInstalledModel() async =>
      LocalModelStatus.notBundledFallback;
}

TelemetrySnapshot _liveSnap() => TelemetrySnapshot.fromRawPlatform(
  snapshotId: 'live_triage_1',
  sourceType: TelemetrySource.liveDevice,
  capturedAtEpochMs: DateTime.now().millisecondsSinceEpoch,
  elapsedRealtimeMs: 60000,
  freshnessState: FreshnessState.fresh,
  rawCapacityPct: 72,
  chargeState: ChargeState.discharging,
  plugSource: PlugSource.unplugged,
  rawVoltageMv: 3880,
  isOsPowerSaveMode: false,
  networkTransport: NetTransport.wifi,
);

Widget _buildTriageApp(
  _TriageFakeHost host, {
  AppSettingsState? initialSettingsSeed,
}) {
  return MediaQuery(
    data: const MediaQueryData(disableAnimations: true),
    child: ProviderScope(
      overrides: [
        if (initialSettingsSeed != null)
          initialAppSettingsProvider.overrideWithValue(initialSettingsSeed),
        telemetryPortProvider.overrideWithValue(host),
        safeActionPortProvider.overrideWithValue(host),
        lifecyclePortProvider.overrideWithValue(host),
        evidenceExportPortProvider.overrideWithValue(host),
        notificationPortProvider.overrideWithValue(host),
        localLanguageModelPortProvider.overrideWithValue(_FakeModelPort()),
        stayOnDatabaseProvider.overrideWith((_) async => null),
        preferencesStoreProvider.overrideWithValue(
          SharedPrefsStayOnStore(SharedPreferences.getInstance),
        ),
      ],
      child: const StayOnApp(),
    ),
  );
}

void main() {
  group('Stage 01 Priority A — Theme default & persistence', () {
    test(
      'no preference -> light, explicit light/system/dark preserved, corrupt -> light',
      () async {
        // 1. Clean install (no preference key) -> light
        SharedPreferences.setMockInitialValues({});
        final store = SharedPrefsStayOnStore(SharedPreferences.getInstance);
        expect(await store.getThemeModeName(), 'light');

        // 2. Explicit saved system -> system
        SharedPreferences.setMockInitialValues({'theme_mode_pref': 'system'});
        expect(await store.getThemeModeName(), 'system');

        // 3. Explicit saved dark -> dark
        SharedPreferences.setMockInitialValues({'theme_mode_pref': 'dark'});
        expect(await store.getThemeModeName(), 'dark');

        // 4. Explicit saved light -> light
        SharedPreferences.setMockInitialValues({'theme_mode_pref': 'light'});
        expect(await store.getThemeModeName(), 'light');

        // 5. Corrupt or unknown values -> light
        SharedPreferences.setMockInitialValues({'theme_mode_pref': 'neon'});
        expect(await store.getThemeModeName(), 'light');
        SharedPreferences.setMockInitialValues({'theme_mode_pref': 999});
        expect(await store.getThemeModeName(), 'light');

        // 6. Persistence round-trip
        await store.setThemeModeName('system');
        expect(await store.getThemeModeName(), 'system');
        await store.setThemeModeName('dark');
        expect(await store.getThemeModeName(), 'dark');
        await store.setThemeModeName('light');
        expect(await store.getThemeModeName(), 'light');
      },
    );

    testWidgets(
      'First frame renders Light on fresh install even in OS dark mode; seeded Dark renders Dark on frame 1',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

        // Fresh install while platform OS is Dark -> must be Light immediately on frame 1.
        SharedPreferences.setMockInitialValues({});
        tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
        final host = _TriageFakeHost(snapshot: _liveSnap());
        addTearDown(host.dispose);

        await tester.pumpWidget(_buildTriageApp(host));
        expect(
          Theme.of(tester.element(find.byType(NavigationBar))).brightness,
          Brightness.light,
        );
        await tester.pumpAndSettle();
        expect(
          Theme.of(tester.element(find.byType(NavigationBar))).brightness,
          Brightness.light,
        );

        // Preloaded seed (simulating main() restart after Dark selection) -> Dark on frame 1!
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        SharedPreferences.setMockInitialValues({'theme_mode_pref': 'dark'});
        tester.platformDispatcher.platformBrightnessTestValue =
            Brightness.light;
        await tester.pumpWidget(
          _buildTriageApp(
            host,
            initialSettingsSeed: const AppSettingsState(
              themeMode: ThemeMode.dark,
              isLoaded: true,
            ),
          ),
        );
        expect(
          Theme.of(tester.element(find.byType(NavigationBar))).brightness,
          Brightness.dark,
        );
        await tester.pumpAndSettle();
        expect(
          Theme.of(tester.element(find.byType(NavigationBar))).brightness,
          Brightness.dark,
        );
      },
    );
  });

  group('Stage 01 Priorities B & C — Honest claims & core correctness', () {
    testWidgets(
      'Opens in live mode, neutral initial draft, honest Settings/LLM truth, ephemeral chat discards on close, and compact empty states',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        SharedPreferences.setMockInitialValues({});
        final host = _TriageFakeHost(snapshot: _liveSnap());
        addTearDown(host.dispose);

        await tester.pumpWidget(_buildTriageApp(host));
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(NavigationBar)),
        );

        // Priority C: opens in liveDevice, never replayScenario.
        expect(
          container.read(batteryCenterControllerProvider).mode,
          TelemetryMode.liveDevice,
        );
        // Priority C: initial planner draft is neutral Everyday plan, not 4K camera replay.
        final initPlan = container
            .read(missionTwinControllerProvider)
            .activeDraft;
        expect(initPlan.presetCode, 'STARTER_NEUTRAL');
        expect(initPlan.isPreset, isFalse);

        // Priority C: empty Forecast / Improve states are compact & actionable.
        container.read(appRouterProvider).go('/plan/forecast');
        await tester.pumpAndSettle();
        expect(find.text('Run forecast now'), findsOneWidget);
        expect(find.text('Create or update plan'), findsOneWidget);

        await tester.tap(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.text('Improve'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Open Plan'), findsOneWidget);
        expect(find.text('Battery Optimization…'), findsOneWidget);

        // Priority B: Ask Stay On shows no-LLM status, keeps turns while open, discards on close.
        await tester.tap(find.text('Ask Stay On').first);
        await tester.pumpAndSettle();
        expect(find.text('Offline · No LLM installed'), findsOneWidget);
        expect(find.textContaining('Ephemeral chat clears'), findsWidgets);

        await tester.tap(find.text('What is using battery?'));
        await tester.pumpAndSettle();
        expect(
          container.read(assistantControllerProvider).messages,
          isNotEmpty,
        );

        await tester.tap(find.byTooltip('Close assistant'));
        await tester.pumpAndSettle();
        expect(container.read(assistantControllerProvider).messages, isEmpty);

        // Settings shows honest LLM & ephemeral privacy truth without dead persistence controls.
        await tester.tap(find.byTooltip('Settings').first);
        await tester.pumpAndSettle();
        expect(find.text('Keep assistant chat history locally'), findsNothing);
        expect(find.text('Clear assistant history'), findsNothing);
        expect(
          find.textContaining(
            'Offline assistant · language model not installed',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
