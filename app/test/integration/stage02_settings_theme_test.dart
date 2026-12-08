import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/app/app.dart';
import 'package:stay_on/app/router.dart';
import 'package:stay_on/core/theme/stay_on_tokens.dart';
import 'package:stay_on/data/preferences/stay_on_preferences.dart';
import 'package:stay_on/data/repositories/sqlite_battery_sample_repository.dart';
import 'package:stay_on/data/repositories/sqlite_calibration_repository.dart';
import 'package:stay_on/data/repositories/sqlite_device_capability_repository.dart';
import 'package:stay_on/data/repositories/sqlite_forecast_repository.dart';
import 'package:stay_on/data/repositories/sqlite_local_data_admin_repository.dart';
import 'package:stay_on/data/repositories/sqlite_mission_repository.dart';
import 'package:stay_on/data/repositories/sqlite_recommendation_repository.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/ports/evidence_export_port.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/features/settings/presentation/settings_controller.dart';
import 'package:stay_on/features/shell/application/app_services_provider.dart';

import '../support/win_sqlite_executor.dart';

class _Stage02FakeHost
    implements
        TelemetryPort,
        SafeActionPort,
        LifecyclePort,
        EvidenceExportPort {
  _Stage02FakeHost({required this.capabilities, required this.snapshot});

  final DeviceCapabilityProfile capabilities;
  final TelemetrySnapshot snapshot;
  bool isJobScheduled = false;
  bool lastRequiresCharging = false;
  final StreamController<TelemetrySnapshot> _stream =
      StreamController<TelemetrySnapshot>.broadcast();

  @override
  Future<DeviceCapabilityProfile> probeCapabilities() async => capabilities;

  @override
  Future<TelemetrySnapshot> getSnapshot({
    DeviceCapabilityProfile? capabilities,
  }) async => snapshot;

  @override
  Stream<TelemetrySnapshot> observeChanges() => _stream.stream;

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
  }) async {
    lastRequiresCharging = requiresCharging;
    return const ActionExecutionResult(
      status: ActionExecutionStatus.executedInApp,
    );
  }

  @override
  Future<ActionExecutionResult> schedulePeriodicCheckIn({
    int intervalMinutes = LifecyclePort.minPeriodicMinutes,
    bool requiresCharging = false,
  }) async {
    isJobScheduled = true;
    lastRequiresCharging = requiresCharging;
    return const ActionExecutionResult(
      status: ActionExecutionStatus.executedInApp,
    );
  }

  @override
  Future<ActionExecutionResult> cancelPeriodicCheckIn() async {
    isJobScheduled = false;
    return const ActionExecutionResult(
      status: ActionExecutionStatus.executedInApp,
    );
  }

  @override
  Future<BackgroundCheckInMeta> getLastBackgroundRunMeta() async =>
      BackgroundCheckInMeta(
        isScheduled: isJobScheduled,
        requiresCharging: lastRequiresCharging,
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
    message: 'Exported mock settings test file.',
    fileName: 'mock.json',
  );

  void dispose() {
    _stream.close();
  }
}

Widget _buildStage02TestApp({
  required WinSqliteDatabase db,
  required _Stage02FakeHost host,
  required StayOnPreferencesStore prefs,
}) {
  return ProviderScope(
    overrides: [
      telemetryPortProvider.overrideWithValue(host),
      safeActionPortProvider.overrideWithValue(host),
      lifecyclePortProvider.overrideWithValue(host),
      evidenceExportPortProvider.overrideWithValue(host),
      preferencesStoreProvider.overrideWithValue(prefs),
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
    ],
    child: const StayOnApp(),
  );
}

void main() {
  test(
    'SharedPrefsStayOnStore persists theme/preferences and recovers safely from malformed values',
    () async {
      SharedPreferences.setMockInitialValues({
        'theme_mode_pref': 42, // malformed int instead of string
        'reduced_motion_pref': 'yes', // malformed string instead of bool
        'bg_checkin_opt_in_pref': 1,
        'assistant_local_model_opt_in_pref': 'broken',
        'assistant_save_history_pref': 99,
      });
      final store = SharedPrefsStayOnStore(SharedPreferences.getInstance);

      expect(await store.getThemeModeName(), 'light');
      expect(await store.getReducedMotion(), isFalse);
      expect(await store.getBackgroundCheckInOptIn(), isFalse);
      expect(await store.getAssistantLocalModelOptIn(), isFalse);

      await store.setThemeModeName('dark');
      await store.setReducedMotion(true);
      await store.setBackgroundCheckInOptIn(true);
      await store.setAssistantLocalModelOptIn(true);

      expect(await store.getThemeModeName(), 'dark');
      expect(await store.getReducedMotion(), isTrue);
      expect(await store.getBackgroundCheckInOptIn(), isTrue);
      expect(await store.getAssistantLocalModelOptIn(), isTrue);
    },
  );

  testWidgets(
    'Settings is reachable from all 4 destinations with back restoration and 4-tab bar preserved',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final db = await WinSqliteDatabase.openInMemory();
      addTearDown(() async => db.close());
      SharedPreferences.setMockInitialValues({
        'stayon.has_completed_first_run_check': true,
      });
      final prefs = SharedPrefsStayOnStore(SharedPreferences.getInstance);
      final host = _Stage02FakeHost(
        capabilities: DeviceCapabilityProfile.unprobed(probedAtEpochMs: nowMs),
        snapshot: TelemetrySnapshot.fromRawPlatform(
          snapshotId: 's_nav',
          sourceType: TelemetrySource.liveDevice,
          capturedAtEpochMs: nowMs,
          elapsedRealtimeMs: 120000,
          freshnessState: FreshnessState.fresh,
          rawCapacityPct: 72,
          chargeState: ChargeState.discharging,
          plugSource: PlugSource.unplugged,
          networkTransport: NetTransport.wifi,
        ),
      );
      addTearDown(host.dispose);

      await tester.pumpWidget(
        _buildStage02TestApp(db: db, host: host, prefs: prefs),
      );
      await tester.pumpAndSettle();

      // Still strictly 4 destinations in bottom NavigationBar.
      final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(navBar.destinations.length, 4);

      for (final tabLabel in const ['Today', 'Plan', 'Improve', 'History']) {
        await tester.tap(find.text(tabLabel).last);
        await tester.pumpAndSettle();
        final gear = find.byTooltip('Settings');
        expect(gear, findsOneWidget);
        await tester.tap(gear);
        await tester.pumpAndSettle();

        expect(find.text('Settings'), findsOneWidget);
        expect(find.text('1. Appearance'), findsOneWidget);

        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(find.text('Settings'), findsNothing);
      }

      // /plan/forecast -> Settings -> Back preserves Step 2 result route!
      final container = ProviderScope.containerOf(
        tester.element(find.byType(NavigationBar)),
      );
      container.read(appRouterProvider).go('/plan/forecast');
      await tester.pumpAndSettle();
      expect(find.text('Step 2 of 2 · Result'), findsOneWidget);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Step 2 of 2 · Result'), findsOneWidget);

      // Direct /settings entry falls back cleanly to Today when popped/backed.
      container.read(appRouterProvider).go('/settings');
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Battery & Device Check'), findsOneWidget);
    },
  );

  testWidgets(
    'Theme switching (System/Light/Dark), Reduced Motion persistence, Stay On Saver & narrow 1.6x layout work across cold restart',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final db = await WinSqliteDatabase.openInMemory();
      addTearDown(() async => db.close());
      SharedPreferences.setMockInitialValues({
        'stayon.has_completed_first_run_check': true,
      });
      final prefs = SharedPrefsStayOnStore(SharedPreferences.getInstance);
      final host = _Stage02FakeHost(
        capabilities: DeviceCapabilityProfile.unprobed(probedAtEpochMs: nowMs),
        snapshot: TelemetrySnapshot.fromRawPlatform(
          snapshotId: 's_theme',
          sourceType: TelemetrySource.liveDevice,
          capturedAtEpochMs: nowMs,
          elapsedRealtimeMs: 120000,
          freshnessState: FreshnessState.fresh,
          rawCapacityPct: 68,
          chargeState: ChargeState.discharging,
          plugSource: PlugSource.unplugged,
          networkTransport: NetTransport.wifi,
        ),
      );
      addTearDown(host.dispose);

      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

      // Fresh install (no saved theme preference) starts strictly Light even if OS is Dark!
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpWidget(
        _buildStage02TestApp(db: db, host: host, prefs: prefs),
      );
      expect(
        Theme.of(tester.element(find.byType(StayOnApp))).brightness,
        Brightness.light,
      );
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.byType(NavigationBar))).brightness,
        Brightness.light,
      );

      // Open Settings and choose System explicitly; System then tracks platform brightness.
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      final sysChip = find.text('System');
      await tester.ensureVisible(sysChip);
      await tester.tap(sysChip);
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.text('Settings'))).brightness,
        Brightness.dark,
      );
      expect(
        Theme.of(
          tester.element(find.text('Settings')),
        ).extension<StayOnPalette>()?.canvasBg,
        StayOnPalette.dark.canvasBg,
      );

      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await tester.pumpAndSettle();
      expect(
        Theme.of(tester.element(find.text('Settings'))).brightness,
        Brightness.light,
      );

      // Switch explicitly to Dark and turn on Reduced Motion + Background Check-In.

      expect(find.text('1. Appearance'), findsOneWidget);
      expect(find.text('2. Battery monitoring'), findsOneWidget);
      final darkChip = find.text('Dark');
      await tester.ensureVisible(darkChip);
      await tester.tap(darkChip);
      await tester.pumpAndSettle();

      expect(
        Theme.of(tester.element(find.text('Settings'))).brightness,
        Brightness.dark,
      );

      final reducedSwitch = find.text('Reduced motion');
      await tester.ensureVisible(reducedSwitch);
      await tester.tap(reducedSwitch);
      await tester.pumpAndSettle();
      expect(
        MediaQuery.disableAnimationsOf(tester.element(find.text('Settings'))),
        isTrue,
      );

      final bgSwitch = find.text('Opportunistic background check-in');
      await tester.ensureVisible(bgSwitch);
      await tester.tap(bgSwitch);
      await tester.pumpAndSettle();
      expect(host.isJobScheduled, isTrue);

      final saverSwitch = find.text('Stay On Saver');
      await tester.ensureVisible(saverSwitch);
      await tester.tap(saverSwitch);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('ON (this app only): 60s refresh'),
        findsOneWidget,
      );

      // Scroll through remaining groups (3..7) at 360x640 + 1.6x text scale verifying zero overflow.
      final alertsHeader = find.text('3. Battery alerts');
      await tester.ensureVisible(alertsHeader);
      expect(find.text('Send test alert'), findsOneWidget);

      final assistantHeader = find.text('4. Stay On Assistant');
      await tester.ensureVisible(assistantHeader);
      expect(
        find.textContaining('Offline assistant · language model not installed'),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'Ephemeral chat: Ask Stay On stays in memory while open',
        ),
        findsOneWidget,
      );
      expect(find.text('Keep assistant chat history locally'), findsNothing);
      expect(find.text('Clear assistant history'), findsNothing);

      final optimizeHeader = find.text('5. Optimize');
      await tester.ensureVisible(optimizeHeader);
      expect(find.text('Open Improve & Safe Actions'), findsOneWidget);

      final privacyHeader = find.text('6. Privacy and data');
      await tester.ensureVisible(privacyHeader);
      expect(find.text('Clear All Local Data'), findsOneWidget);

      final aboutHeader = find.text('7. About and permissions');
      await tester.ensureVisible(aboutHeader);
      expect(find.textContaining('v1.0.0+1'), findsOneWidget);

      // Verify persisted preferences and cold relaunch restoration!
      final settingsSnapshot = ProviderScope.containerOf(
        tester.element(find.text('Settings')),
      ).read(settingsControllerProvider);
      expect(settingsSnapshot.themeMode, ThemeMode.dark);
      expect(settingsSnapshot.reducedMotion, isTrue);
      expect(settingsSnapshot.backgroundCheckInOptIn, isTrue);

      // Simulate cold relaunch with brand new ProviderScope + StayOnApp backed by same SharedPreferences.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(390, 844);
      tester.platformDispatcher.textScaleFactorTestValue = 1.0;
      await tester.pumpWidget(
        _buildStage02TestApp(db: db, host: host, prefs: prefs),
      );
      await tester.pumpAndSettle();

      final relaunchedNav = tester.element(find.byType(NavigationBar));
      expect(Theme.of(relaunchedNav).brightness, Brightness.dark);
      expect(MediaQuery.disableAnimationsOf(relaunchedNav), isTrue);

      // History stays focused without duplicating Settings switches, while Settings holds Reduced motion.
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(find.text('Reduced motion enabled'), findsNothing);

      // Clear All Local Data from Settings resets theme + reducedMotion back to defaults.
      final historyGear = find.byTooltip('Settings');
      await tester.ensureVisible(historyGear);
      await tester.tap(historyGear);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<SwitchListTile>(
              find.widgetWithText(SwitchListTile, 'Reduced motion'),
            )
            .value,
        isTrue,
      );
      final clearBtn = find.text('Clear All Local Data');
      await tester.ensureVisible(clearBtn);
      await tester.tap(clearBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Erase All Data'));
      await tester.pumpAndSettle();

      final resetState = ProviderScope.containerOf(
        tester.element(find.text('Settings')),
      ).read(settingsControllerProvider);
      expect(resetState.themeMode, ThemeMode.light);
      expect(resetState.reducedMotion, isFalse);
      expect(resetState.backgroundCheckInOptIn, isFalse);
      expect(
        Theme.of(tester.element(find.text('Settings'))).brightness,
        Brightness.light,
      );

      expect(tester.takeException(), isNull);
    },
  );
}
