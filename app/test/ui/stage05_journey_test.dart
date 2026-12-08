import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/app/app.dart';
import 'package:stay_on/data/preferences/stay_on_preferences.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/features/shell/application/app_services_provider.dart';

class _MockStage05HardwarePort implements TelemetryPort, SafeActionPort {
  _MockStage05HardwarePort({
    required this.snapshot,
    required this.capabilities,
    this.intentResolved = false,
  });

  TelemetrySnapshot snapshot;
  DeviceCapabilityProfile capabilities;
  final bool intentResolved;
  final StreamController<TelemetrySnapshot> _controller =
      StreamController<TelemetrySnapshot>.broadcast();

  SelfPollingMode? lastPollingMode;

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
      intentResolved;

  @override
  Future<ActionExecutionResult> openSettingsScreen(
    SettingsTarget target,
  ) async {
    if (!intentResolved) {
      return ActionExecutionResult(
        status: ActionExecutionStatus.intentNotResolved,
        target: target.channelValue,
        fallbackGuide: target.manualFallbackGuide,
      );
    }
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

  Future<void> dispose() => _controller.close();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'Renders live missing-sensor basics, handles Settings fallback, and toggles Stay On Saver',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final mockPort = _MockStage05HardwarePort(
        intentResolved: false,
        capabilities: DeviceCapabilityProfile.unprobed(
          coarseDeviceKey: 'Mock_Moto_API31',
          probedAtEpochMs: 1796472600000,
        ),
        snapshot: TelemetrySnapshot.fromRawPlatform(
          snapshotId: 'live_m1',
          sourceType: TelemetrySource.liveDevice,
          capturedAtEpochMs: 1796472600000,
          elapsedRealtimeMs: 120000,
          freshnessState: FreshnessState.fresh,
          rawCapacityPct: 62,
          chargeState: ChargeState.discharging,
          plugSource: PlugSource.unplugged,
          rawVoltageMv: 3890,
          rawTemperatureC: 37.5,
          thermalSeverity: ThermalSeverity.unavailable,
          batteryHealthCat: HealthCategory.good,
          isOsPowerSaveMode: false,
          networkTransport: NetTransport.cellular,
        ),
      );
      addTearDown(mockPort.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            telemetryPortProvider.overrideWithValue(mockPort),
            safeActionPortProvider.overrideWithValue(mockPort),
            stayOnDatabaseProvider.overrideWith((_) async => null),
            preferencesStoreProvider.overrideWithValue(
              SharedPrefsStayOnStore(SharedPreferences.getInstance),
            ),
          ],
          child: const StayOnApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('62%'), findsOneWidget);
      expect(find.text('37.5 °C'), findsNothing);
      expect(find.textContaining('37.5 °C'), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);

      // Expand Device details to inspect raw voltage, Settings handoff, and Saver switch.
      final detailsToggle = find.text('Device details');
      await tester.ensureVisible(detailsToggle);
      await tester.tap(detailsToggle);
      await tester.pumpAndSettle();

      expect(find.text('3,890 mV'), findsOneWidget);
      expect(find.text('Unavailable'), findsWidgets);
      expect(find.text('System Battery Saver: OFF'), findsOneWidget);
      expect(
        find.textContaining('Warm battery pack (37.5 °C)'),
        findsOneWidget,
      );

      // Tap Settings button -> missing intent triggers manual fallback guide.
      final settingsBtn = find.text('Open Android Battery Saver Settings');
      await tester.ensureVisible(settingsBtn);
      await tester.tap(settingsBtn);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Open Settings -> Battery -> Battery Saver'),
        findsOneWidget,
      );

      // Toggle Stay On Saver -> calls setSelfPollingMode(SAVER) and leaves OS untouched.
      final saverSwitch = find.byType(Switch);
      await tester.ensureVisible(saverSwitch);
      await tester.tap(saverSwitch);
      await tester.pumpAndSettle();
      expect(mockPort.lastPollingMode, SelfPollingMode.saver);
    },
  );

  testWidgets(
    'Completes full P0 Mission Twin flow in Replay mode with fl_chart and table toggle',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final mockPort = _MockStage05HardwarePort(
        capabilities: DeviceCapabilityProfile.unprobed(),
        snapshot: TelemetrySnapshot.fromRawPlatform(
          snapshotId: 'live_chg',
          sourceType: TelemetrySource.liveDevice,
          capturedAtEpochMs: 1796472600000,
          elapsedRealtimeMs: 120000,
          freshnessState: FreshnessState.fresh,
          rawCapacityPct: 40,
          chargeState: ChargeState.charging,
          plugSource: PlugSource.usb,
          isOsPowerSaveMode: false,
          networkTransport: NetTransport.wifi,
        ),
      );
      addTearDown(mockPort.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            telemetryPortProvider.overrideWithValue(mockPort),
            safeActionPortProvider.overrideWithValue(mockPort),
            stayOnDatabaseProvider.overrideWith((_) async => null),
            preferencesStoreProvider.overrideWithValue(
              SharedPrefsStayOnStore(SharedPreferences.getInstance),
            ),
          ],
          child: const StayOnApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Switch S1 to Replay Scenario via Sample scenario (Demo).
      final demoToggle = find.text('Sample scenario (Demo)');
      await tester.ensureVisible(demoToggle);
      await tester.tap(demoToggle);
      await tester.pumpAndSettle();
      final replayChip = find.text('Replay Scenario (Simulated)');
      await tester.ensureVisible(replayChip);
      await tester.tap(replayChip);
      await tester.pumpAndSettle();
      expect(find.text('38%'), findsOneWidget);
      expect(find.text('Demo trace active'), findsOneWidget);
      expect(find.text('Return to live phone'), findsWidgets);

      // Quick forecast opens Step 2 Result with fl_chart LineChart and RiskBand!
      final quickBtn = find.text('Quick forecast: 90m Nav + Cam + 4K');
      await tester.ensureVisible(quickBtn);
      await tester.tap(quickBtn);
      await tester.pumpAndSettle();

      expect(find.text('Forecast result'), findsOneWidget);
      expect(find.text('Plan forecast'), findsOneWidget);
      expect(find.text('Why this forecast?'), findsOneWidget);
      expect(find.byType(LineChart), findsOneWidget);

      // Model details stay tucked inside collapsed Forecast details until expanded.
      final detailsTile = find.text('Forecast details');
      await tester.ensureVisible(detailsTile);
      await tester.tap(detailsTile);
      await tester.pumpAndSettle();
      expect(find.textContaining('bt-hybrid-v1.0'), findsOneWidget);

      // Toggle accessible numeric Table view cleanly.
      final tableBtn = find.text('Table');
      await tester.ensureVisible(tableBtn);
      await tester.tap(tableBtn);
      await tester.pumpAndSettle();
      expect(find.byType(DataTable), findsOneWidget);
      expect(find.text('90m'), findsOneWidget);

      // Navigate to Improve and confirm comparison summary carries over.
      final whatIfCta = find.text('Compare improvements');
      await tester.ensureVisible(whatIfCta);
      await tester.tap(whatIfCta);
      await tester.pumpAndSettle();
      expect(find.text('Original vs. Simulated change'), findsOneWidget);

      // Navigate to History.
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(find.text('Phone Learning'), findsOneWidget);
      final techDetails = find.text('Technical details & data');
      await tester.ensureVisible(techDetails);
      expect(techDetails, findsOneWidget);
      await tester.tap(techDetails);
      await tester.pumpAndSettle();
      final clearBtn = find.text('Clear All Local Data');
      await tester.ensureVisible(clearBtn);
      expect(clearBtn, findsOneWidget);
    },
  );
}
