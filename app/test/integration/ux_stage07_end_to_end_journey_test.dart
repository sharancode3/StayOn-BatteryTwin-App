import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/app/app.dart';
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
import 'package:stay_on/features/shell/application/app_services_provider.dart';

import '../support/win_sqlite_executor.dart';

class _Stage07JourneyHost
    implements
        TelemetryPort,
        SafeActionPort,
        EvidenceExportPort,
        LifecyclePort {
  _Stage07JourneyHost({required this.snapshot, required this.capabilities});

  TelemetrySnapshot snapshot;
  DeviceCapabilityProfile capabilities;
  SettingsTarget? lastOpenedTarget;
  final StreamController<TelemetrySnapshot> _controller =
      StreamController<TelemetrySnapshot>.broadcast();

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
  ) async {
    lastOpenedTarget = target;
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
      const ActionExecutionResult(status: ActionExecutionStatus.rejectedByOs);

  @override
  Future<ActionExecutionResult> schedulePeriodicCheckIn({
    int intervalMinutes = 15,
    bool requiresCharging = false,
  }) async =>
      const ActionExecutionResult(status: ActionExecutionStatus.executedInApp);

  @override
  Future<ActionExecutionResult> cancelPeriodicCheckIn({
    bool clearMeta = false,
  }) async =>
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
  }) async => ExportExecutionResult(
    status: ExportStatus.saved,
    fileName: fileName,
    message: 'Saved $fileName cleanly.',
  );

  Future<void> dispose() => _controller.close();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'Complete 9-step Stage 07 end-to-end journey works at 1.3x text scale, preserves routes/state, re-reads OS Settings return, and wipes cleanly',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = await WinSqliteDatabase.openInMemory();
      addTearDown(() async => db.close());

      final prefs = SharedPrefsStayOnStore(SharedPreferences.getInstance);
      final capRepo = SqliteDeviceCapabilityRepository(db);
      final sampleRepo = SqliteBatterySampleRepository(db);
      final calRepo = SqliteCalibrationRepository(db);
      final missionRepo = SqliteMissionRepository(db);
      final forecastRepo = SqliteForecastRepository(db);
      final recRepo = SqliteRecommendationRepository(db);
      final adminRepo = SqliteLocalDataAdminRepository(db, prefs);

      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final caps = DeviceCapabilityProfile(
        coarseDeviceKey: 'Pixel_Journey_API35',
        supportsChargeCounter: true,
        supportsCurrentNow: false,
        supportsCurrentAverage: false,
        supportsEnergyCounter: false,
        supportsThermalStatus: true,
        supportsCycleCount: false,
        currentSignConvention: CurrentSignConvention.unknown,
        probedAtEpochMs: nowMs,
      );
      final host = _Stage07JourneyHost(
        capabilities: caps,
        snapshot: TelemetrySnapshot.fromRawPlatform(
          snapshotId: 'live_j1',
          sourceType: TelemetrySource.liveDevice,
          capturedAtEpochMs: nowMs,
          elapsedRealtimeMs: 300000,
          freshnessState: FreshnessState.fresh,
          rawCapacityPct: 48,
          chargeState: ChargeState.discharging,
          plugSource: PlugSource.unplugged,
          rawVoltageMv: 3820,
          rawTemperatureC: 30.5,
          rawChargeCounterUah: 2100000,
          thermalSeverity: ThermalSeverity.none,
          batteryHealthCat: HealthCategory.good,
          isOsPowerSaveMode: false,
          networkTransport: NetTransport.cellular,
        ),
      );
      addTearDown(host.dispose);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 844),
            textScaler: TextScaler.linear(1.3),
          ),
          child: ProviderScope(
            overrides: [
              telemetryPortProvider.overrideWithValue(host),
              safeActionPortProvider.overrideWithValue(host),
              lifecyclePortProvider.overrideWithValue(host),
              evidenceExportPortProvider.overrideWithValue(host),
              stayOnDatabaseProvider.overrideWith((_) async => db),
              deviceCapabilityRepoProvider.overrideWith((_) async => capRepo),
              batterySampleRepoProvider.overrideWith((_) async => sampleRepo),
              calibrationRepoProvider.overrideWith((_) async => calRepo),
              missionRepoProvider.overrideWith((_) async => missionRepo),
              forecastRepoProvider.overrideWith((_) async => forecastRepo),
              recommendationRepoProvider.overrideWith((_) async => recRepo),
              localDataAdminRepoProvider.overrideWith((_) async => adminRepo),
              preferencesStoreProvider.overrideWithValue(prefs),
            ],
            child: const StayOnApp(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Step 1: Today explains purpose + non-blocking Battery & Device Check + primary CTA.
      expect(find.text('Stay On'), findsOneWidget);
      expect(
        find.text('Check whether your plans fit before your next charge.'),
        findsOneWidget,
      );
      expect(find.text('Battery & Device Check'), findsOneWidget);
      expect(find.text('48%'), findsOneWidget);
      expect(
        tester
            .getSize(find.widgetWithText(InkWell, 'Plan next activity'))
            .height,
        greaterThanOrEqualTo(StayOnTokens.minTouchTarget),
      );

      // Step 2: Today -> Plan -> choose preset & run forecast.
      await tester.tap(find.text('Plan next activity'));
      await tester.pumpAndSettle();
      expect(find.text('Plan before your next charge'), findsOneWidget);

      final presetChip = find.textContaining('90-min Navigation');
      await tester.ensureVisible(presetChip);
      await tester.tap(presetChip);
      await tester.pumpAndSettle();

      final seeForecastCta = find.text('See battery forecast');
      await tester.ensureVisible(seeForecastCta);
      await tester.tap(seeForecastCta);
      await tester.pumpAndSettle();

      // Step 3: Clear verdict, range, reserve, and Why this forecast without opening technical details.
      expect(find.text('Forecast result'), findsOneWidget);
      expect(find.text('Plan forecast'), findsOneWidget);
      expect(find.text('Why this forecast?'), findsOneWidget);

      // Step 4: Compare improvements -> apply a low-disruption simulated option & inspect quality cost.
      final improveCta = find.text('Compare improvements');
      await tester.ensureVisible(improveCta);
      await tester.tap(improveCta);
      await tester.pumpAndSettle();
      expect(find.text('Original vs. Simulated change'), findsOneWidget);

      final simOptionBtn = find.text('Simulate this change').first;
      await tester.ensureVisible(simOptionBtn);
      await tester.pumpAndSettle();
      await tester.tap(simOptionBtn);
      await tester.pumpAndSettle();
      expect(find.text('Active in preview'), findsOneWidget);
      expect(find.textContaining('Cost / tradeoff'), findsWidgets);
      expect(find.textContaining('Simulated'), findsWidgets);

      // Step 5 & 6: Return to Plan via bottom tab (preserves /plan/forecast result!),
      // reselect active Plan tab (keeps /plan/forecast), then edit plan & recompute!
      await tester.tap(find.text('Plan'));
      await tester.pumpAndSettle();
      expect(find.text('Forecast result'), findsOneWidget);
      await tester.tap(find.text('Plan'));
      await tester.pumpAndSettle();
      expect(find.text('Forecast result'), findsOneWidget);

      final editPlanBtn = find.text('Edit plan');
      await tester.ensureVisible(editPlanBtn);
      await tester.tap(editPlanBtn);
      await tester.pumpAndSettle();
      expect(find.text('Plan before your next charge'), findsOneWidget);

      final incHorizon = find.byTooltip('Increase Next Charge Horizon');
      await tester.ensureVisible(incHorizon);
      await tester.tap(incHorizon);
      await tester.pumpAndSettle();
      expect(find.text('1h 45m'), findsOneWidget);

      final updatedForecastBtn = find.text('See battery forecast');
      await tester.ensureVisible(updatedForecastBtn);
      await tester.tap(updatedForecastBtn);
      await tester.pumpAndSettle();
      expect(find.text('Forecast result'), findsOneWidget);
      final saveBtn = find.text('Save to History');
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();
      expect(find.text('Saved to History'), findsOneWidget);

      // Step 6 & 7: Switch to History and inspect plain-language learning + saved pending plan.
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(find.text('Not enough reliable history yet'), findsOneWidget);
      expect(find.text('Your Plans (1)'), findsOneWidget);
      expect(find.text('Observed outcome: Not collected yet'), findsOneWidget);
      expect(find.text('No measured accuracy results yet'), findsOneWidget);

      // Open Settings from History -> scroll Reduced motion into view -> toggle Switch -> return cleanly.
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      final motionTile = find.widgetWithText(SwitchListTile, 'Reduced motion');
      await Scrollable.ensureVisible(
        tester.element(motionTile),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      final beforeMotion = tester.widget<SwitchListTile>(motionTile).value;
      expect(beforeMotion, isFalse);
      final reduceSwitch = find.descendant(
        of: motionTile,
        matching: find.byType(Switch),
      );
      await tester.tap(reduceSwitch);
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(motionTile).value,
        isTrue,
        reason:
            'Tapping Switch inside Reduced motion should flip value to true',
      );
      expect(
        MediaQuery.disableAnimationsOf(tester.element(motionTile)),
        isTrue,
      );
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      // Step 8: Use OS Settings handoff on Improve, simulate return with OS Battery Saver ON,
      // verify live OS state re-read cleanly.
      await tester.tap(find.text('Improve'));
      await tester.pumpAndSettle();
      final osBtn = find.text('Open OS Battery Saver');
      await tester.ensureVisible(osBtn);
      await tester.tap(osBtn);
      await tester.pumpAndSettle();
      expect(host.lastOpenedTarget, SettingsTarget.batterySaver);

      host.snapshot = TelemetrySnapshot.fromRawPlatform(
        snapshotId: 'live_j2_after_os',
        sourceType: TelemetrySource.liveDevice,
        capturedAtEpochMs: nowMs + 15000,
        elapsedRealtimeMs: 315000,
        freshnessState: FreshnessState.fresh,
        rawCapacityPct: 48,
        chargeState: ChargeState.discharging,
        plugSource: PlugSource.unplugged,
        rawVoltageMv: 3820,
        rawTemperatureC: 30.5,
        rawChargeCounterUah: 2100000,
        thermalSeverity: ThermalSeverity.none,
        batteryHealthCat: HealthCategory.good,
        isOsPowerSaveMode: true,
        networkTransport: NetTransport.cellular,
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(
        find.text('System Battery Saver is ON (Measured after return)'),
        findsOneWidget,
      );

      // Step 9: Expand Technical details & data -> Clear All Local Data -> confirm Erase All Data.
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      final techDetails = find.text('Technical details & data');
      await tester.ensureVisible(techDetails);
      await tester.tap(techDetails);
      await tester.pumpAndSettle();
      final clearBtn = find.text('Clear All Local Data');
      await tester.ensureVisible(clearBtn);
      await tester.tap(clearBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Erase All Data'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Your Plans (0)'), findsOneWidget);
      expect(find.text('Not enough reliable history yet'), findsOneWidget);
      expect(find.text('Default assumptions'), findsOneWidget);
      expect(await forecastRepo.listForecastHistory(), isEmpty);
      expect((await calRepo.getProfile())?.sampleCountN, 0);

      // Allow wipe confirmation SnackBar to dismiss, then return to Plan -> Create a plan -> Today.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Plan'));
      await tester.pumpAndSettle();
      expect(find.text('Run a plan first'), findsOneWidget);
      expect(find.text('Forecast result'), findsNothing);
      final createPlanBtn = find.text('Create or update plan');
      await Scrollable.ensureVisible(
        tester.element(createPlanBtn),
        alignment: 0.3,
      );
      await tester.pumpAndSettle();
      await tester.tap(createPlanBtn);
      await tester.pumpAndSettle();
      expect(find.text('Plan before your next charge'), findsOneWidget);
      await tester.tap(find.text('Today'));
      await tester.pumpAndSettle();
      expect(find.text('Battery & Device Check'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
