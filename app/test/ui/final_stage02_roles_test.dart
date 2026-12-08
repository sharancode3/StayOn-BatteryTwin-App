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
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/ports/evidence_export_port.dart';
import 'package:stay_on/domain/ports/local_language_model_port.dart';
import 'package:stay_on/domain/ports/notification_port.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/features/shell/application/app_services_provider.dart';

import '../support/win_sqlite_executor.dart';

class _Stage02FakeHost
    implements
        TelemetryPort,
        SafeActionPort,
        LifecyclePort,
        EvidenceExportPort,
        NotificationPort {
  _Stage02FakeHost({required this.snapshot});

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
    fileName: 'stage02.json',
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

class _Stage02FakeModel implements LocalLanguageModelPort {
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
  snapshotId: 'live_stage02_1',
  sourceType: TelemetrySource.liveDevice,
  capturedAtEpochMs: DateTime.now().millisecondsSinceEpoch,
  elapsedRealtimeMs: 60000,
  freshnessState: FreshnessState.fresh,
  rawCapacityPct: 74,
  chargeState: ChargeState.discharging,
  plugSource: PlugSource.unplugged,
  rawVoltageMv: 3910,
  rawTemperatureC: 31.2,
  thermalSeverity: ThermalSeverity.none,
  isOsPowerSaveMode: false,
  networkTransport: NetTransport.wifi,
);

Widget _buildApp({
  required _Stage02FakeHost host,
  required StayOnSqlDatabase db,
  required SharedPrefsStayOnStore prefs,
  double textScale = 1.0,
}) {
  return MediaQuery(
    data: MediaQueryData(
      disableAnimations: true,
      textScaler: TextScaler.linear(textScale),
    ),
    child: ProviderScope(
      overrides: [
        telemetryPortProvider.overrideWithValue(host),
        safeActionPortProvider.overrideWithValue(host),
        lifecyclePortProvider.overrideWithValue(host),
        evidenceExportPortProvider.overrideWithValue(host),
        notificationPortProvider.overrideWithValue(host),
        localLanguageModelPortProvider.overrideWithValue(_Stage02FakeModel()),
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
  group('Stage 02 — Screen roles & information clutter removal', () {
    testWidgets(
      'Today, Plan, Forecast Result, Improve, History, and Settings each keep one clean role',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        SharedPreferences.setMockInitialValues({
          'stayon.has_completed_first_run_check': true,
        });
        final prefs = SharedPrefsStayOnStore(SharedPreferences.getInstance);
        final db = await WinSqliteDatabase.openInMemory();
        addTearDown(() async => db.close());

        final host = _Stage02FakeHost(snapshot: _liveSnap());
        addTearDown(host.dispose);

        await tester.pumpWidget(_buildApp(host: host, db: db, prefs: prefs));
        await tester.pumpAndSettle();

        // TODAY: First viewport concise, technical scalars & demo collapsed, Ask Stay On present.
        expect(find.text('Stay On'), findsOneWidget);
        expect(find.text('74%'), findsOneWidget);
        expect(find.text('Plan next activity'), findsOneWidget);
        expect(find.text('Ask Stay On'), findsWidgets);
        expect(find.text('Battery & Device Check'), findsOneWidget);
        expect(find.text('3,910 mV'), findsNothing);
        expect(find.text('Demo trace active'), findsNothing);

        // Toggle sample replay -> slim Simulated banner with Return to live phone appears cleanly.
        final demoToggle = find.text('Sample scenario (Demo)');
        await tester.ensureVisible(demoToggle);
        await tester.tap(demoToggle);
        await tester.pumpAndSettle();
        final replayBtn = find.text('Replay Scenario (Simulated)');
        await tester.ensureVisible(replayBtn);
        await tester.tap(replayBtn);
        await tester.pumpAndSettle();
        expect(find.text('Demo trace active'), findsOneWidget);
        expect(find.text('Return to live phone'), findsWidgets);
        await tester.tap(find.text('Return to live phone').first);
        await tester.pumpAndSettle();
        expect(find.text('Demo trace active'), findsNothing);

        // PLAN: Steppers + chips without redundant Horizon/Reserve Sliders.
        await tester.tap(find.text('Plan next activity'));
        await tester.pumpAndSettle();
        expect(find.byType(Slider), findsNothing);

        // Pick 90-min preset so Improve yields multiple ranked options cleanly.
        final presetChip = find.text('90-min Navigation + Camera + 4K Video');
        await tester.ensureVisible(presetChip);
        await tester.tap(presetChip);
        await tester.pumpAndSettle();

        final forecastBtn = find.text('See battery forecast');
        await tester.ensureVisible(forecastBtn);
        await tester.tap(forecastBtn);
        await tester.pumpAndSettle();

        // FORECAST RESULT: Side-by-side comparison cards + single top provenance pill.
        expect(find.text('Plan forecast'), findsOneWidget);
        expect(find.text('Recent-rate guess'), findsOneWidget);

        // IMPROVE: Leads with #1 option + See more options, no duplicate switches.
        final compareBtn = find.text('Compare improvements');
        await tester.ensureVisible(compareBtn);
        await tester.tap(compareBtn);
        await tester.pumpAndSettle();
        expect(find.text('Original plan'), findsOneWidget);
        expect(find.text('No change yet'), findsOneWidget);
        expect(find.text('Simulate this change'), findsNWidgets(1));
        expect(find.textContaining('See more options ('), findsOneWidget);
        final simBtn = find.text('Simulate this change');
        await tester.ensureVisible(simBtn);
        await tester.tap(simBtn);
        await tester.pumpAndSettle();
        expect(find.text('Simulated preview'), findsOneWidget);
        expect(find.text('Individual switches in Settings'), findsOneWidget);
        expect(find.text('Reduced-compute Assistant mode'), findsNothing);

        // HISTORY: Accuracy & Recent Plans visible; empty Learned Routines hidden;
        // LORO & technical audit/export/delete collapsed under Technical details & data.
        await tester.tap(find.text('History'));
        await tester.pumpAndSettle();
        expect(find.text('Phone Learning'), findsOneWidget);
        expect(find.text('Learned Routines'), findsNothing);
        expect(find.text('Technical details & data'), findsOneWidget);
        expect(find.text('Personalization Validation (LORO)'), findsNothing);
        expect(find.byType(Switch), findsNothing);

        final techToggle = find.text('Technical details & data');
        await tester.ensureVisible(techToggle);
        await tester.tap(techToggle);
        await tester.pumpAndSettle();
        expect(find.text('Personalization Validation (LORO)'), findsOneWidget);

        // SETTINGS: Info button opens monitoring bounds dialog; Optimize section links cleanly.
        final settingsGear = find.byTooltip('Settings');
        await tester.ensureVisible(settingsGear);
        await tester.tap(settingsGear);
        await tester.pumpAndSettle();
        final infoIcon = find.byIcon(Icons.info_outline).first;
        await tester.ensureVisible(infoIcon);
        await tester.tap(infoIcon);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.tap(find.text('Got it'));
        await tester.pumpAndSettle();

        final openImproveBtn = find.text('Open Improve & Safe Actions');
        await tester.ensureVisible(openImproveBtn);
        await tester.tap(openImproveBtn);
        await tester.pumpAndSettle();
        expect(find.text('Original vs. Simulated change'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Renders all Stage 02 screens cleanly on narrow 320dp viewport at 1.6x text scale',
      (tester) async {
        tester.view.physicalSize = const Size(320, 700);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        SharedPreferences.setMockInitialValues({
          'stayon.has_completed_first_run_check': true,
        });
        final prefs = SharedPrefsStayOnStore(SharedPreferences.getInstance);
        final db = await WinSqliteDatabase.openInMemory();
        addTearDown(() async => db.close());

        final host = _Stage02FakeHost(snapshot: _liveSnap());
        addTearDown(host.dispose);

        await tester.pumpWidget(
          _buildApp(host: host, db: db, prefs: prefs, textScale: 1.6),
        );
        await tester.pumpAndSettle();

        for (final tab in ['Plan', 'Improve', 'History', 'Today']) {
          await tester.tap(
            find.descendant(
              of: find.byType(NavigationBar),
              matching: find.text(tab),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'Overflow on $tab');
        }

        final settingsGear = find.byTooltip('Settings');
        await tester.ensureVisible(settingsGear);
        await tester.tap(settingsGear);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'Overflow on Settings');
      },
    );
  });
}
