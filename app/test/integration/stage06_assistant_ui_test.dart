import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/app/app.dart';
import 'package:stay_on/data/preferences/stay_on_preferences.dart';
import 'package:stay_on/domain/alerts/alert_models.dart';
import 'package:stay_on/domain/assistant/assistant_model_provider.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/ports/evidence_export_port.dart';
import 'package:stay_on/domain/ports/notification_port.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/features/assistant/application/assistant_controller.dart';
import 'package:stay_on/features/mission/presentation/mission_twin_controller.dart';
import 'package:stay_on/features/settings/presentation/settings_controller.dart';
import 'package:stay_on/features/shell/application/app_services_provider.dart';

class _Stage06FakeHost
    implements
        TelemetryPort,
        SafeActionPort,
        LifecyclePort,
        EvidenceExportPort,
        NotificationPort {
  _Stage06FakeHost({required this.snapshot});

  TelemetrySnapshot snapshot;
  final List<SettingsTarget> openedTargets = [];
  int refreshCalls = 0;
  final _snapCtrl = StreamController<TelemetrySnapshot>.broadcast();
  final _tapCtrl = StreamController<NotificationTapEvent>.broadcast();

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
  }) async {
    refreshCalls++;
    return snapshot;
  }

  @override
  Stream<TelemetrySnapshot> observeChanges() => _snapCtrl.stream;

  @override
  Future<bool> canResolveSettingsIntent(SettingsTarget target) async => true;

  @override
  Future<ActionExecutionResult> openSettingsScreen(
    SettingsTarget target,
  ) async {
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
    fileName: 'ok.json',
    message: 'ok',
  );

  @override
  Future<NotificationPlatformStatus> getStatus() async =>
      const NotificationPlatformStatus(
        sdkInt: 36,
        runtimePermissionRequired: true,
        permissionState: NotificationPermissionState.granted,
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

class _SlowCancelableModel implements AssistantModelProvider {
  const _SlowCancelableModel(this.delay);

  final Duration delay;

  @override
  String get providerId => 'slow-test-model';

  @override
  bool get usesLocalLlm => false;

  @override
  Future<AssistantModelPlan?> planTurn({
    required AssistantPromptBundle prompt,
  }) async {
    await Future<void>.delayed(delay);
    return const DeterministicRuleAssistantModel().planTurn(prompt: prompt);
  }
}

TelemetrySnapshot _snap({
  int soc = 68,
  FreshnessState freshness = FreshnessState.fresh,
}) {
  return TelemetrySnapshot.fromRawPlatform(
    snapshotId: 'live_s6_$soc',
    sourceType: TelemetrySource.liveDevice,
    capturedAtEpochMs: DateTime.now().millisecondsSinceEpoch,
    elapsedRealtimeMs: 240000,
    freshnessState: freshness,
    rawCapacityPct: soc,
    chargeState: ChargeState.discharging,
    plugSource: PlugSource.unplugged,
    rawVoltageMv: 3850,
    isOsPowerSaveMode: false,
    networkTransport: NetTransport.wifi,
  );
}

Widget _buildStage06App(
  _Stage06FakeHost host, {
  AssistantModelProvider? modelOverride,
}) {
  return MediaQuery(
    data: const MediaQueryData(disableAnimations: true),
    child: ProviderScope(
      overrides: [
        telemetryPortProvider.overrideWithValue(host),
        safeActionPortProvider.overrideWithValue(host),
        lifecyclePortProvider.overrideWithValue(host),
        evidenceExportPortProvider.overrideWithValue(host),
        notificationPortProvider.overrideWithValue(host),
        stayOnDatabaseProvider.overrideWith((_) async => null),
        preferencesStoreProvider.overrideWithValue(
          SharedPrefsStayOnStore(SharedPreferences.getInstance),
        ),
        if (modelOverride != null)
          assistantModelProvider.overrideWithValue(modelOverride),
      ],
      child: const StayOnApp(),
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'Stage 06 — Ask Stay On opens from all 5 primary screens with accurate screen context and returns to same screen',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final host = _Stage06FakeHost(snapshot: _snap(soc: 74));
      addTearDown(host.dispose);

      await tester.pumpWidget(_buildStage06App(host));
      await tester.pumpAndSettle();

      Future<void> checkOpenAndClose(String expectedContext) async {
        await tester.tap(find.text('Ask Stay On').first);
        await tester.pumpAndSettle();
        expect(find.text('Context: $expectedContext'), findsOneWidget);
        await tester.tap(find.byTooltip('Close assistant'));
        await tester.pumpAndSettle();
      }

      // 1. Today
      await checkOpenAndClose('Today');

      // Toggle without screen context check inside sheet.
      await tester.tap(find.text('Ask Stay On').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Context: Today'));
      await tester.pumpAndSettle();
      expect(find.text('Asking without screen context'), findsOneWidget);
      await tester.tap(find.text('Asking without screen context'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close assistant'));
      await tester.pumpAndSettle();

      // 2. Plan
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Plan'),
        ),
      );
      await tester.pumpAndSettle();
      await checkOpenAndClose('Plan draft');

      // 3. Improve
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Improve'),
        ),
      );
      await tester.pumpAndSettle();
      await checkOpenAndClose('Improve');

      // 4. History
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('History'),
        ),
      );
      await tester.pumpAndSettle();
      await checkOpenAndClose('History');

      // 5. Settings
      await tester.tap(find.byTooltip('Settings').first);
      await tester.pumpAndSettle();
      await checkOpenAndClose('Settings');
      expect(find.text('1. Appearance'), findsOneWidget);
    },
  );

  testWidgets(
    'Stage 06 — Starter chips, clarification -> editable draft -> Run forecast -> What-If undo -> Save & Settings confirmation gates',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final host = _Stage06FakeHost(snapshot: _snap(soc: 76));
      addTearDown(host.dispose);

      await tester.pumpWidget(_buildStage06App(host));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Ask Stay On').first);
      await tester.pumpAndSettle();

      // All 5 empty starter prompt chips visible cleanly.
      expect(find.text('Will I make it to my next charge?'), findsOneWidget);
      expect(
        find.text('Can I stream for 2 hours and keep 15%?'),
        findsOneWidget,
      );
      expect(find.text('Plan these activities'), findsOneWidget);
      expect(find.text('What is using battery?'), findsOneWidget);
      expect(find.text('Help me optimize safely'), findsOneWidget);

      // Tap streaming starter prompt -> clarification chips appear.
      await tester.tap(find.text('Can I stream for 2 hours and keep 15%?'));
      await tester.pumpAndSettle();
      expect(find.text('Use typical assumptions'), findsOneWidget);

      // Pick typical assumptions -> editable draft renders WITHOUT auto-running ForecastEngine yet.
      await tester.tap(find.text('Use typical assumptions'));
      await tester.pumpAndSettle();
      expect(find.text('Activity plan draft (unsaved)'), findsOneWidget);
      expect(find.text('Run forecast'), findsOneWidget);
      expect(find.textContaining('Expected ending battery:'), findsNothing);

      // Explicit tap on Run forecast executes live ForecastEngine.
      final firstRunBtn = find.text('Run forecast').last;
      await tester.ensureVisible(firstRunBtn);
      await tester.tap(firstRunBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('Expected ending battery:'), findsOneWidget);
      expect(find.text('Model Estimate'), findsOneWidget);

      // Edit draft segment duration (+15m) & explicitly tap Run forecast.
      final editBtn = find.text('Edit').last;
      await Scrollable.ensureVisible(tester.element(editBtn), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(editBtn);
      await tester.pumpAndSettle();
      final plus15Btn = find.text('+15m').last;
      await Scrollable.ensureVisible(tester.element(plus15Btn), alignment: 0.5);
      await tester.tap(plus15Btn);
      await tester.pumpAndSettle();
      final runBtn = find.text('Run forecast').last;
      await Scrollable.ensureVisible(tester.element(runBtn), alignment: 0.5);
      await tester.tap(runBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('Expected ending battery:'), findsWidgets);
      expect(find.textContaining('135m'), findsWidgets);

      // Compare What-If scenario then Reset comparison cleanly.
      final sheetScrollable = find.byType(ListView).last;
      final capBtn = find.text('Cap brightness').last;
      await tester.ensureVisible(capBtn);
      await tester.tap(capBtn);
      await tester.pumpAndSettle();
      expect(find.text('Simulation only'), findsWidgets);
      final undoBtn = find.text('Undo / Reset comparison');
      await tester.ensureVisible(undoBtn);
      await tester.tap(undoBtn);
      await tester.pumpAndSettle();
      expect(find.text('Undo / Reset comparison'), findsNothing);

      // Save plan locally requires confirmation; Cancel preserves unsaved state.
      final saveBtn = find.text('Save plan locally').last;
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();
      expect(find.text('Needs your confirmation'), findsOneWidget);
      await tester.drag(sheetScrollable, const Offset(0, -320));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NavigationBar)),
      );
      expect(container.read(missionTwinControllerProvider).isSavedRun, isFalse);

      // Optimize safely renders explicit action tiers and OS Settings requires confirmation.
      await tester.enterText(find.byType(TextField), 'Help me optimize safely');
      await tester.tap(find.byTooltip('Send message'));
      await tester.pumpAndSettle();
      expect(find.text('Stay On only'), findsWidgets);
      expect(find.text('Open Android Settings'), findsWidgets);

      final osSettingsBtn = find.text('Open Android Settings…').first;
      await tester.ensureVisible(osSettingsBtn);
      await tester.tap(osSettingsBtn);
      await tester.pumpAndSettle();
      expect(host.openedTargets, isEmpty);
      await tester.drag(sheetScrollable, const Offset(0, -320));
      await tester.pumpAndSettle();
      final confirmOsBtn = find.text('Confirm');
      await tester.ensureVisible(confirmOsBtn);
      await tester.tap(confirmOsBtn);
      await tester.pumpAndSettle();
      expect(host.openedTargets, isNotEmpty);

      // Closing the assistant sheet discards the ephemeral in-memory conversation automatically.
      await tester.tap(find.byTooltip('Close assistant'));
      await tester.pumpAndSettle();
      expect(container.read(assistantControllerProvider).messages, isEmpty);

      // Reopening starts clean with an honest ephemeral notice and zero false persistence toggle in Settings.
      await tester.tap(find.byTooltip('Settings').first);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('4. Stay On Assistant'),
        240,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(find.text('Keep assistant chat history locally'), findsNothing);
      expect(find.text('Clear assistant history'), findsNothing);
      expect(
        find.textContaining('Offline assistant · language model not installed'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Stage 06 — Checking phone data Cancel aborts cleanly, stale state shows Refresh, and narrow 320dp + keyboard renders without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final host = _Stage06FakeHost(
        snapshot: _snap(soc: 48, freshness: FreshnessState.stale),
      );
      addTearDown(host.dispose);

      await tester.pumpWidget(
        _buildStage06App(
          host,
          modelOverride: const _SlowCancelableModel(
            Duration(milliseconds: 250),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Ask Stay On').first);
      await tester.pumpAndSettle();

      // Trigger slow model lookup -> verify Checking phone data... + Cancel aborts request.
      await tester.scrollUntilVisible(
        find.text('What is using battery?'),
        120,
        scrollable: find
            .descendant(
              of: find.byType(BottomSheet),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('What is using battery?'));
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.text('Checking phone data…'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Checking phone data…'), findsNothing);

      // Stale snapshot blocks live discharge forecast and renders Refresh action.
      await tester.enterText(
        find.byType(TextField),
        'YouTube for 1 hour on Wi-Fi; keep 15%',
      );
      await tester.tap(find.byTooltip('Send message'));
      await tester.pumpAndSettle();
      expect(find.text('Refresh battery check'), findsOneWidget);
      expect(find.textContaining('Expected ending battery:'), findsNothing);

      // Switch to Dark theme & narrow 320dp + 1.35x text scaling + keyboard viewInsets.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NavigationBar)),
      );
      await container
          .read(settingsControllerProvider.notifier)
          .setThemeMode(ThemeMode.dark);
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 220);
      addTearDown(tester.view.resetViewInsets);
      tester.platformDispatcher.textScaleFactorTestValue = 1.35;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();

      expect(find.byTooltip('Send message'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
