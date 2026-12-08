import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/app/app.dart';
import 'package:stay_on/data/db/stay_on_sql_executor.dart';
import 'package:stay_on/data/preferences/stay_on_preferences.dart';
import 'package:stay_on/data/repositories/sqlite_battery_sample_repository.dart';
import 'package:stay_on/data/repositories/sqlite_calibration_repository.dart';
import 'package:stay_on/data/repositories/sqlite_device_capability_repository.dart';
import 'package:stay_on/data/repositories/sqlite_forecast_repository.dart';
import 'package:stay_on/data/repositories/sqlite_local_data_admin_repository.dart';
import 'package:stay_on/data/repositories/sqlite_mission_repository.dart';
import 'package:stay_on/data/repositories/sqlite_recommendation_repository.dart';
import 'package:stay_on/domain/alerts/alert_models.dart';
import 'package:stay_on/domain/assistant/assistant_activity_parser.dart';
import 'package:stay_on/domain/assistant/assistant_models.dart';
import 'package:stay_on/domain/assistant/assistant_tool_registry.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/ports/evidence_export_port.dart';
import 'package:stay_on/domain/ports/local_language_model_port.dart';
import 'package:stay_on/domain/ports/notification_port.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/features/settings/presentation/settings_controller.dart';
import 'package:stay_on/features/shell/application/app_services_provider.dart';
import 'package:stay_on/features/telemetry/presentation/battery_center_controller.dart';
import 'package:stay_on/features/telemetry/presentation/battery_center_state.dart';

import '../support/win_sqlite_executor.dart';

class _Stage03CopilotHost
    implements
        TelemetryPort,
        SafeActionPort,
        LifecyclePort,
        EvidenceExportPort,
        NotificationPort {
  _Stage03CopilotHost({required this.snapshot});

  TelemetrySnapshot snapshot;
  final List<SettingsTarget> openedSettingsTargets = [];
  bool periodicScheduled = false;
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
  }) async => snapshot;

  @override
  Stream<TelemetrySnapshot> observeChanges() => _snapCtrl.stream;

  @override
  Future<bool> canResolveSettingsIntent(SettingsTarget target) async => true;

  @override
  Future<ActionExecutionResult> openSettingsScreen(
    SettingsTarget target,
  ) async {
    openedSettingsTargets.add(target);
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
  }) async {
    periodicScheduled = true;
    return const ActionExecutionResult(
      status: ActionExecutionStatus.executedInApp,
    );
  }

  @override
  Future<ActionExecutionResult> cancelPeriodicCheckIn() async {
    periodicScheduled = false;
    return const ActionExecutionResult(
      status: ActionExecutionStatus.executedInApp,
    );
  }

  @override
  Future<BackgroundCheckInMeta> getLastBackgroundRunMeta() async =>
      BackgroundCheckInMeta(
        isScheduled: periodicScheduled,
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
    fileName: 'copilot.json',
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

class _Stage03NoLlmPort implements LocalLanguageModelPort {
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

TelemetrySnapshot _liveSnap({int? soc = 70}) =>
    TelemetrySnapshot.fromRawPlatform(
      snapshotId: 'live_stage03_$soc',
      sourceType: TelemetrySource.liveDevice,
      capturedAtEpochMs: DateTime.now().millisecondsSinceEpoch,
      elapsedRealtimeMs: 120000,
      freshnessState: FreshnessState.fresh,
      rawCapacityPct: soc,
      chargeState: ChargeState.discharging,
      plugSource: PlugSource.unplugged,
      rawVoltageMv: 3890,
      rawTemperatureC: 30.0,
      thermalSeverity: ThermalSeverity.none,
      isOsPowerSaveMode: false,
      networkTransport: NetTransport.wifi,
    );

Widget _buildCopilotApp({
  required _Stage03CopilotHost host,
  required StayOnSqlDatabase db,
  required SharedPrefsStayOnStore prefs,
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
        localLanguageModelPortProvider.overrideWithValue(_Stage03NoLlmPort()),
        stayOnDatabaseProvider.overrideWith((_) async => db),
        deviceCapabilityRepoProvider.overrideWith(
          (_) async => SqliteDeviceCapabilityRepository(db),
        ),
        batterySampleRepoProvider.overrideWith(
          (_) async => SqliteBatterySampleRepository(db),
        ),
        calibrationRepoProvider.overrideWith(
          (_) async => SqliteCalibrationRepository(db),
        ),
        missionRepoProvider.overrideWith(
          (_) async => SqliteMissionRepository(db),
        ),
        forecastRepoProvider.overrideWith(
          (_) async => SqliteForecastRepository(db),
        ),
        recommendationRepoProvider.overrideWith(
          (_) async => SqliteRecommendationRepository(db),
        ),
        localDataAdminRepoProvider.overrideWith(
          (_) async => SqliteLocalDataAdminRepository(db, prefs),
        ),
        preferencesStoreProvider.overrideWithValue(prefs),
      ],
      child: const StayOnApp(),
    ),
  );
}

void main() {
  group('Stage 03 — Battery Mission Copilot', () {
    test(
      'Parser handles multi-sentence YouTube 2h + 70% note + 15% reserve, multi-app list, unknown apps, and export/monitoring confirmation gates',
      () {
        final single = AssistantActivityParser.parse(
          'I have 70% battery. Can I watch YouTube for two more hours and stay above 15%?',
        );
        expect(single.intentKind, ParsedIntentKind.activityPlanForecast);
        expect(single.userReportedSocPct, 70);
        expect(single.reserveSocPct, 15);
        expect(single.items.length, 1);
        expect(single.items.first.userLabel, 'Youtube');
        expect(single.items.first.archetype, ActivityArchetype.streamingVideo);
        expect(single.items.first.durationMin, 120);

        final multi = AssistantActivityParser.parse(
          'Maps 35m, YouTube 90m, video call 20m; keep 15%',
        );
        expect(multi.intentKind, ParsedIntentKind.activityPlanForecast);
        expect(multi.reserveSocPct, 15);
        expect(multi.items.length, 3);
        expect(multi.items[0].archetype, ActivityArchetype.navigation);
        expect(multi.items[0].durationMin, 35);
        expect(multi.items[1].archetype, ActivityArchetype.streamingVideo);
        expect(multi.items[1].durationMin, 90);
        expect(multi.items[2].archetype, ActivityArchetype.videoCall);
        expect(multi.items[2].durationMin, 20);

        final bgMonitor = AssistantActivityParser.parse(
          'Enable background monitoring',
        );
        expect(bgMonitor.intentKind, ParsedIntentKind.updatePreference);
        expect(
          bgMonitor.preferenceKey,
          AssistantPreferenceKey.backgroundCheckIn,
        );
        expect(bgMonitor.preferenceValue, isTrue);

        final exportReq = AssistantActivityParser.parse('Export data');
        expect(
          exportReq.intentKind,
          ParsedIntentKind.exportOrClearConfirmation,
        );
        final clearReq = AssistantActivityParser.parse('Clear data');
        expect(clearReq.intentKind, ParsedIntentKind.exportOrClearConfirmation);

        expect(AssistantToolRegistry.isAllowlisted('run_sql'), isFalse);
        expect(
          AssistantToolRegistry.isAllowlisted('kill_background_apps'),
          isFalse,
        );
      },
    );

    testWidgets(
      'End-to-end YouTube 2h, multi-app critical protection, confirmation gates, and replay Use live phone flow',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        SharedPreferences.setMockInitialValues({
          'stayon.has_completed_first_run_check': true,
        });
        final prefs = SharedPrefsStayOnStore(SharedPreferences.getInstance);
        final db = await WinSqliteDatabase.openInMemory();
        addTearDown(() async => db.close());

        final host = _Stage03CopilotHost(snapshot: _liveSnap(soc: 70));
        addTearDown(host.dispose);

        await tester.pumpWidget(
          _buildCopilotApp(host: host, db: db, prefs: prefs),
        );
        await tester.pumpAndSettle();

        // 1. Open Ask Stay On from Today -> exact Stage 03 prompt.
        await tester.tap(find.text('Ask Stay On').first);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextField).first,
          'I have 70% battery. Can I watch YouTube for two more hours and stay above 15%?',
        );
        await tester.tap(find.byTooltip('Send message'));
        await tester.pumpAndSettle();

        // Compact clarification card appears with Use typical assumptions.
        expect(find.text('Use typical assumptions'), findsOneWidget);
        await tester.tap(find.text('Use typical assumptions'));
        await tester.pumpAndSettle();

        // Step 4: Editable unsaved draft displays freshness & generic category disclosure WITHOUT calling ForecastEngine yet.
        expect(find.text('Activity plan draft (unsaved)'), findsOneWidget);
        expect(find.textContaining('Measured now: 70%'), findsWidgets);
        expect(find.textContaining('Streaming video'), findsWidgets);
        expect(
          find.textContaining('Horizon: 120m · Reserve floor: 15%'),
          findsOneWidget,
        );
        expect(find.textContaining('Expected ending battery:'), findsNothing);

        // Step 5: Explicit tap on Run forecast executes live ForecastEngine.
        final runBtn = find.text('Run forecast').last;
        await tester.ensureVisible(runBtn);
        await tester.tap(runBtn);
        await tester.pumpAndSettle();

        expect(find.textContaining('Expected ending battery:'), findsOneWidget);
        expect(find.textContaining('Plan forecast:'), findsOneWidget);
        expect(find.textContaining('Recent-rate baseline:'), findsOneWidget);
        expect(find.textContaining('Confidence:'), findsOneWidget);
        expect(find.textContaining('probability'), findsNothing);
        expect(find.text('Model Estimate'), findsOneWidget);

        // Step 7: One meaningful What-If shows Simulation only.
        final capBtn = find.text('Cap brightness').last;
        await tester.ensureVisible(capBtn);
        await tester.tap(capBtn);
        await tester.pumpAndSettle();
        expect(find.text('Simulation only'), findsWidgets);

        // Clear chat & test 3-app sequence: Maps 35m (Critical), YouTube 90m, Video call 20m; keep 15%.
        await tester.tap(find.byTooltip('Clear conversation'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextField).first,
          'Maps 35m, YouTube 90m, video call 20m; keep 15%',
        );
        await tester.tap(find.byTooltip('Send message'));
        await tester.pumpAndSettle();
        final typicalChip = find.text('Use typical assumptions');
        await Scrollable.ensureVisible(
          tester.element(typicalChip),
          alignment: 0.5,
        );
        await tester.tap(typicalChip);
        await tester.pumpAndSettle();
        final draftHeader = find.text('Activity plan draft (unsaved)').last;
        await Scrollable.ensureVisible(
          tester.element(draftHeader),
          alignment: 0.2,
        );
        await tester.pumpAndSettle();
        expect(find.text('1. Maps (Navigation) • 35 min'), findsOneWidget);
        expect(find.textContaining('2. Youtube ('), findsOneWidget);
        expect(find.textContaining('90 min'), findsWidgets);
        expect(find.textContaining('3. Video Call ('), findsOneWidget);
        expect(find.textContaining('20 min'), findsWidgets);

        final multiRunBtn = find.text('Run forecast').last;
        await Scrollable.ensureVisible(
          tester.element(multiRunBtn),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(multiRunBtn);
        await tester.pumpAndSettle();
        final multiCapBtn = find.text('Cap brightness').last;
        await Scrollable.ensureVisible(
          tester.element(multiCapBtn),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(multiCapBtn);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Protected Critical tasks: Navigation (35m)'),
          findsOneWidget,
        );

        // Unknown app triggers generic category question (no fabricated power).
        await tester.tap(find.byTooltip('Clear conversation'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextField).first,
          'I have 70% battery. Run MysteryApp for 40m on Wi-Fi',
        );
        await tester.tap(find.byTooltip('Send message'));
        await tester.pumpAndSettle();
        expect(find.text('Video streaming'), findsOneWidget);
        expect(find.text('Browsing / Social'), findsOneWidget);

        // Background monitoring requires confirmation before toggling preference.
        await tester.enterText(
          find.byType(TextField).first,
          'Enable background monitoring',
        );
        await tester.tap(find.byTooltip('Send message'));
        await tester.pumpAndSettle();
        expect(find.text('Needs your confirmation'), findsOneWidget);
        final container = ProviderScope.containerOf(
          tester.element(find.byType(NavigationBar)),
        );
        expect(
          container.read(settingsControllerProvider).backgroundCheckInOptIn,
          isFalse,
        );
        await tester.ensureVisible(find.text('Confirm'));
        await tester.tap(find.text('Confirm'));
        await tester.pumpAndSettle();
        expect(
          container.read(settingsControllerProvider).backgroundCheckInOptIn,
          isTrue,
        );

        // Export / clear data from chat also requires confirmation before navigating cleanly.
        await tester.enterText(find.byType(TextField).first, 'Export data');
        await tester.tap(find.byTooltip('Send message'));
        await tester.pumpAndSettle();
        expect(find.text('Needs your confirmation'), findsOneWidget);
        await tester.ensureVisible(find.text('Cancel'));
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // Replay mode callout inside Ask Stay On offers "Use live phone" chip.
        container
            .read(batteryCenterControllerProvider.notifier)
            .setTelemetryMode(TelemetryMode.replayScenario);
        await tester.pumpAndSettle();
        expect(find.textContaining('Simulated sample active'), findsOneWidget);
        expect(find.text('Use live phone'), findsOneWidget);
        await tester.tap(find.text('Use live phone'));
        await tester.pumpAndSettle();
        expect(
          container.read(batteryCenterControllerProvider).mode,
          TelemetryMode.liveDevice,
        );

        await tester.tap(find.byTooltip('Close assistant'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
