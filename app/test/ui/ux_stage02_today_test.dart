import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/app/app.dart';
import 'package:stay_on/core/formatters/battery_formatters.dart';
import 'package:stay_on/data/preferences/stay_on_preferences.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/provenanced_value.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/features/shell/application/app_services_provider.dart';

class _Stage02MockPort implements TelemetryPort, SafeActionPort {
  _Stage02MockPort({
    required this.snapshot,
    required this.capabilities,
    this.throwPluginError = false,
  });

  TelemetrySnapshot snapshot;
  DeviceCapabilityProfile capabilities;
  final bool throwPluginError;
  final StreamController<TelemetrySnapshot> controller =
      StreamController<TelemetrySnapshot>.broadcast();

  @override
  Future<DeviceCapabilityProfile> probeCapabilities() async {
    if (throwPluginError) {
      throw MissingPluginException('No hardware plugin in test');
    }
    return capabilities;
  }

  @override
  Future<TelemetrySnapshot> getSnapshot({
    DeviceCapabilityProfile? capabilities,
  }) async {
    if (throwPluginError) {
      throw MissingPluginException('No hardware plugin in test');
    }
    return snapshot;
  }

  @override
  Stream<TelemetrySnapshot> observeChanges() => controller.stream;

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

  Future<void> dispose() => controller.close();
}

TelemetrySnapshot _snap({
  required int nowMs,
  int soc = 64,
  ChargeState chargeState = ChargeState.discharging,
  PlugSource plug = PlugSource.unplugged,
  int? currentUa,
  double? tempC = 30.5,
  ThermalSeverity thermal = ThermalSeverity.none,
  bool? osSaver,
}) {
  return TelemetrySnapshot.fromRawPlatform(
    snapshotId: 'snap_$nowMs',
    sourceType: TelemetrySource.liveDevice,
    capturedAtEpochMs: nowMs,
    elapsedRealtimeMs: 600000,
    freshnessState: FreshnessState.fresh,
    rawCapacityPct: soc,
    chargeState: chargeState,
    plugSource: plug,
    rawVoltageMv: 3880,
    rawTemperatureC: tempC,
    rawChargeCounterUah: null,
    rawCurrentNowUa: currentUa,
    rawEnergyCounterNwh: null,
    thermalSeverity: thermal,
    batteryHealthCat: HealthCategory.good,
    isOsPowerSaveMode: osSaver,
    networkTransport: NetTransport.wifi,
  );
}

Widget _wrapApp(_Stage02MockPort port, {double textScale = 1.0}) {
  return MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
    child: ProviderScope(
      overrides: [
        telemetryPortProvider.overrideWithValue(port),
        safeActionPortProvider.overrideWithValue(port),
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
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'Zero/negligible microamp current never renders 0 mA and missing OS Saver stays Unavailable',
    () {
      final tinySnap = _snap(
        nowMs: 1796472600000,
        currentUa: 350, // < 1 mA, previously rounded to "0 mA"
        osSaver: null,
      );
      expect(tinySnap.currentNowUa.isAvailable, isFalse);
      expect(
        BatteryFormatters.formatCurrentMaDisplay(tinySnap.currentNowUa),
        'Unavailable',
      );
      expect(
        BatteryFormatters.formatCurrentMaDisplay(
          ProvenancedValue<int>.measured(
            value: 200,
            unit: DomainUnits.microamps,
            sampledAtEpochMs: 1000,
          ),
        ),
        'Unavailable',
      );
      expect(tinySnap.isOsPowerSaveMode.isAvailable, isFalse);
      expect(
        BatteryFormatters.formatSystemSaverState(tinySnap.isOsPowerSaveMode),
        'Unavailable',
      );
    },
  );

  testWidgets(
    'First-run check shows purpose, cold-start copy, missing Saver as Unavailable, collapsed details, and hides Replay by default',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const nowMs = 1796472600000;
      final port = _Stage02MockPort(
        capabilities: DeviceCapabilityProfile.unprobed(
          coarseDeviceKey: 'Pixel_Check_API35',
          probedAtEpochMs: nowMs,
        ),
        snapshot: _snap(
          nowMs: nowMs,
          soc: 58,
          currentUa: 300, // negligible -> must become Unavailable, NOT "0 mA"
          tempC: null,
          thermal: ThermalSeverity.unavailable,
          osSaver: null, // missing PowerManager -> Unavailable, NOT "Off"
        ),
      );
      addTearDown(port.dispose);

      await tester.pumpWidget(_wrapApp(port));
      await tester.pumpAndSettle();

      // Clear purpose in first screen & primary CTA above fold.
      expect(
        find.text('Check whether your plans fit before your next charge.'),
        findsOneWidget,
      );
      final planBtn = find.text('Plan next activity');
      expect(planBtn, findsOneWidget);
      expect(tester.getTopLeft(planBtn).dy, lessThan(800));

      // Replay chips are hidden from ordinary home flow.
      expect(find.text('Replay Scenario (Simulated)'), findsNothing);
      expect(find.text('Demo trace active'), findsNothing);
      expect(find.text('Return to live phone'), findsNothing);

      // Cold-start & check copy present; missing Saver is NOT shown as Off; zero mA never appears.
      expect(find.text('Battery & Device Check'), findsOneWidget);
      expect(find.text('Still learning'), findsOneWidget);
      expect(find.textContaining('Still learning this phone'), findsWidgets);
      expect(find.text('0 mA'), findsNothing);
      expect(find.text('Off'), findsNothing);
      expect(find.text('Unavailable'), findsWidgets);

      // Raw technical fields are collapsed initially and expand on tap.
      expect(find.text('3,880 mV'), findsNothing);
      final detailsToggle = find.text('Device details');
      await tester.ensureVisible(detailsToggle);
      await tester.tap(detailsToggle);
      await tester.pumpAndSettle();

      expect(find.text('3,880 mV'), findsOneWidget);
      expect(find.text('0 mA'), findsNothing);
      expect(find.text('System Battery Saver: Unavailable'), findsOneWidget);
    },
  );

  testWidgets(
    'Returning user after >30m gap shows history gap while keeping newly fetched snapshot Fresh',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const nowMs = 1796472600000;
      SharedPreferences.setMockInitialValues({
        'last_observation_epoch_ms': nowMs - 75 * 60 * 1000, // 75m earlier
      });

      final port = _Stage02MockPort(
        capabilities: DeviceCapabilityProfile.unprobed(
          coarseDeviceKey: 'Pixel_Return_API35',
          probedAtEpochMs: nowMs,
        ),
        snapshot: _snap(
          nowMs: nowMs,
          soc: 74,
          chargeState: ChargeState.discharging,
          plug: PlugSource.unplugged,
          osSaver: false,
        ),
      );
      addTearDown(port.dispose);

      await tester.pumpWidget(_wrapApp(port));
      await tester.pumpAndSettle();

      // Current observation is Fresh even though persisted interval had a 75m gap.
      expect(find.text('Fresh'), findsOneWidget);
      expect(find.text('History gap'), findsOneWidget);
      expect(find.textContaining('1h 15m'), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);
      expect(find.textContaining('Discharging'), findsWidgets);

      // Update live snapshot to Charging (AC) -> shows Charging cleanly.
      port.snapshot = _snap(
        nowMs: nowMs + 10000,
        soc: 82,
        chargeState: ChargeState.charging,
        plug: PlugSource.ac,
        osSaver: false,
      );
      await tester.tap(find.byTooltip('Refresh battery check'));
      await tester.pumpAndSettle();
      expect(find.text('Charging'), findsOneWidget);
      expect(find.textContaining('82%'), findsWidgets);
    },
  );

  testWidgets(
    'Telemetry error degrades cleanly at 1.6x text scaling with Plan access unblocked',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const nowMs = 1796472600000;
      final port = _Stage02MockPort(
        capabilities: DeviceCapabilityProfile.unprobed(probedAtEpochMs: nowMs),
        snapshot: _snap(nowMs: nowMs),
        throwPluginError: true,
      );
      addTearDown(port.dispose);

      await tester.pumpWidget(_wrapApp(port, textScale: 1.6));
      await tester.pumpAndSettle();

      expect(find.text('-- %'), findsOneWidget);
      expect(find.text('Plan next activity'), findsOneWidget);
      expect(find.text('Open sample scenario (Demo)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
