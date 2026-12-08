import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/app/app.dart';
import 'package:stay_on/data/preferences/stay_on_preferences.dart';
import 'package:stay_on/data/repositories/sqlite_calibration_repository.dart';
import 'package:stay_on/data/repositories/sqlite_forecast_repository.dart';
import 'package:stay_on/data/repositories/sqlite_mission_repository.dart';
import 'package:stay_on/data/repositories/sqlite_recommendation_repository.dart';
import 'package:stay_on/domain/models/calibration_profile.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/features/shell/application/app_services_provider.dart';

import '../support/win_sqlite_executor.dart';

class _Stage06MockPlatform implements TelemetryPort, SafeActionPort {
  _Stage06MockPlatform({
    required this.snapshot,
    required this.capabilities,
    this.resolveSettingsIntent = true,
  });

  TelemetrySnapshot snapshot;
  DeviceCapabilityProfile capabilities;
  bool resolveSettingsIntent;
  SelfPollingMode? lastPollingMode;
  bool? lastRequiresCharging;
  final List<SettingsTarget> openedTargets = [];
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
  }) async {
    lastRequiresCharging = requiresCharging;
    return const ActionExecutionResult(
      status: ActionExecutionStatus.executedInApp,
    );
  }

  Future<void> dispose() => _controller.close();
}

TelemetrySnapshot _makeLiveSnap({bool osPowerSave = false, int soc = 40}) {
  return TelemetrySnapshot.fromRawPlatform(
    snapshotId: 'live_s6_$soc',
    sourceType: TelemetrySource.liveDevice,
    capturedAtEpochMs: 1796472600000,
    elapsedRealtimeMs: 180000,
    freshnessState: FreshnessState.fresh,
    rawCapacityPct: soc,
    chargeState: ChargeState.discharging,
    plugSource: PlugSource.unplugged,
    rawVoltageMv: 3810,
    rawTemperatureC: 33.0,
    thermalSeverity: ThermalSeverity.light,
    batteryHealthCat: HealthCategory.good,
    isOsPowerSaveMode: osPowerSave,
    networkTransport: NetTransport.cellular,
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'What-If distinguishes all 4 control types, adopts/undoes via SQLite without touching calibration, handles Self-Saver & Settings return',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final db = await WinSqliteDatabase.openInMemory();
      addTearDown(() async => db.close());

      final missionRepo = SqliteMissionRepository(db);
      final forecastRepo = SqliteForecastRepository(db);
      final recRepo = SqliteRecommendationRepository(db);
      final calRepo = SqliteCalibrationRepository(db);
      await calRepo.saveProfile(
        CalibrationProfile.initial(
          coarseDeviceKey: 'Test_S6_Pixel',
          updatedAtEpochMs: 1796472600000,
        ),
      );

      final mockPlatform = _Stage06MockPlatform(
        capabilities: DeviceCapabilityProfile.unprobed(
          coarseDeviceKey: 'Test_S6_Pixel',
          probedAtEpochMs: 1796472600000,
        ),
        snapshot: _makeLiveSnap(osPowerSave: false, soc: 38),
        resolveSettingsIntent: true,
      );
      addTearDown(mockPlatform.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            telemetryPortProvider.overrideWithValue(mockPlatform),
            safeActionPortProvider.overrideWithValue(mockPlatform),
            stayOnDatabaseProvider.overrideWith((ref) async => db),
            missionRepoProvider.overrideWith((ref) async => missionRepo),
            forecastRepoProvider.overrideWith((ref) async => forecastRepo),
            recommendationRepoProvider.overrideWith((ref) async => recRepo),
            calibrationRepoProvider.overrideWith((ref) async => calRepo),
            preferencesStoreProvider.overrideWithValue(
              SharedPrefsStayOnStore(SharedPreferences.getInstance),
            ),
          ],
          child: const StayOnApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Run 90m preset from Today via Sample scenario (Demo) so forecast is active.
      final demoToggle = find.text('Sample scenario (Demo)');
      await tester.ensureVisible(demoToggle);
      await tester.tap(demoToggle);
      await tester.pumpAndSettle();
      final quickBtn = find.text('Quick forecast: 90m Nav + Cam + 4K');
      await tester.ensureVisible(quickBtn);
      await tester.tap(quickBtn);
      await tester.pumpAndSettle();

      // Navigate to Improve tab.
      await tester.tap(find.text('Improve'));
      await tester.pumpAndSettle();

      // All action boundaries visible clearly in plain language on Improve.
      expect(find.textContaining('Simulate · Plan edit'), findsWidgets);
      expect(find.textContaining('This app only'), findsWidgets);
      expect(find.textContaining('Open Android Settings'), findsWidgets);
      expect(find.text('Stay On App Controls'), findsOneWidget);
      expect(find.byType(LineChart), findsOneWidget);

      // Expand custom What-If toggles and enable 4K -> 1080p switch in sandbox preview.
      final customDisclosure = find.text('More What-If toggles & signal test');
      await tester.ensureVisible(customDisclosure);
      await tester.tap(customDisclosure);
      await tester.pumpAndSettle();
      final videoToggle = find.text('Lower 4K video to 1080p (Simulated)');
      await tester.ensureVisible(videoToggle);
      await tester.tap(videoToggle);
      await tester.pumpAndSettle();
      expect(find.textContaining('Modeled difference:'), findsOneWidget);

      // Undo restores sandbox cleanly.
      final undoBtn = find.text('Undo step');
      await tester.ensureVisible(undoBtn);
      await tester.tap(undoBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('Undid last What-If change'), findsOneWidget);

      // Apply via recommended card, adopt explicitly, then verify SQLite isolation.
      final previewBtn = find.text('Simulate this change').first;
      await tester.ensureVisible(previewBtn);
      await tester.tap(previewBtn);
      await tester.pumpAndSettle();

      final adoptBtn = find.text('Apply change to my plan');
      await tester.ensureVisible(adoptBtn);
      await tester.tap(adoptBtn);
      await tester.pumpAndSettle();

      final simRuns = await forecastRepo.listForecastHistory(isSimulated: true);
      expect(simRuns, isNotEmpty);
      final decisions = await recRepo.listDecisionsForRun(simRuns.first.runId);
      expect(decisions, isNotEmpty);
      expect(decisions.first.actionTier, ActionTier.simulatedUserPlan);
      expect(decisions.first.decisionStatus, DecisionStatus.userConfirmedPlan);

      // Calibration remains untouched (N_cal = 0, alpha_dev = 1.0).
      final calAfterAdopt = await calRepo.getProfile();
      expect(calAfterAdopt?.sampleCountN, 0);
      expect(calAfterAdopt?.alphaDev, 1.0);

      // Undo plan adoption marks decision undone cleanly.
      final undoAdoptBtn = find.text('Undo plan change');
      await tester.ensureVisible(undoAdoptBtn);
      await tester.tap(undoAdoptBtn);
      await tester.pumpAndSettle();
      final decisionsAfterUndo = await recRepo.listDecisionsForRun(
        simRuns.first.runId,
      );
      expect(decisionsAfterUndo.first.decisionStatus, DecisionStatus.undone);

      // Stay On self-controls bundle -> Apply -> Undo restores 10s cadence cleanly.
      final applyOptimizeBtn = find.text('Apply Stay On optimizations');
      await tester.ensureVisible(applyOptimizeBtn);
      await tester.tap(applyOptimizeBtn);
      await tester.pumpAndSettle();
      expect(mockPlatform.lastPollingMode, SelfPollingMode.saver);
      expect(mockPlatform.lastRequiresCharging, isNull);

      final undoOptimizeBtn = find.text('Undo Stay On optimizations');
      await tester.ensureVisible(undoOptimizeBtn);
      await tester.tap(undoOptimizeBtn);
      await tester.pumpAndSettle();
      expect(mockPlatform.lastPollingMode, SelfPollingMode.normal);
      expect(mockPlatform.lastRequiresCharging, isNull);

      // Android Settings Handoff opens Battery Saver without claiming toggled,
      // then onResume re-reads real OS state accurately.
      final openOsBtn = find.text('Open OS Battery Saver');
      await tester.ensureVisible(openOsBtn);
      await tester.tap(openOsBtn);
      await tester.pumpAndSettle();
      expect(mockPlatform.openedTargets, contains(SettingsTarget.batterySaver));
      expect(find.textContaining('Toggle manually if desired'), findsOneWidget);

      // Case 1: User returns without toggling OS Saver ON.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('System Battery Saver remains OFF'),
        findsOneWidget,
      );

      // Case 2: User opens Display / Battery Saver and toggles OS Saver ON.
      mockPlatform.snapshot = _makeLiveSnap(osPowerSave: true, soc: 38);
      await tester.ensureVisible(openOsBtn);
      await tester.tap(openOsBtn);
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          'System Battery Saver is ON (Measured after return)',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Renders cleanly on narrow 320dp screen at 1.35x text scaling with OEM Settings fallback',
    (tester) async {
      tester.view.physicalSize = const Size(320, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final mockPlatform = _Stage06MockPlatform(
        capabilities: DeviceCapabilityProfile.unprobed(
          coarseDeviceKey: 'Narrow_OEM_API28',
          probedAtEpochMs: 1796472600000,
        ),
        snapshot: _makeLiveSnap(osPowerSave: false, soc: 38),
        resolveSettingsIntent: false,
      );
      addTearDown(mockPlatform.dispose);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.35)),
          child: ProviderScope(
            overrides: [
              telemetryPortProvider.overrideWithValue(mockPlatform),
              safeActionPortProvider.overrideWithValue(mockPlatform),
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

      final demoToggle = find.text('Sample scenario (Demo)');
      await tester.ensureVisible(demoToggle);
      await tester.tap(demoToggle);
      await tester.pumpAndSettle();
      final quickBtn = find.text('Quick forecast: 90m Nav + Cam + 4K');
      await tester.ensureVisible(quickBtn);
      await tester.tap(quickBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Improve'));
      await tester.pumpAndSettle();

      final openOsBtn = find.text('Open OS Battery Saver');
      await tester.ensureVisible(openOsBtn);
      await tester.tap(openOsBtn);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Open Settings -> Battery -> Battery Saver'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
