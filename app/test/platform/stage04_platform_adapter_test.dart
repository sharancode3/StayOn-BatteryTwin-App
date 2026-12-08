import 'dart:async';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/data/preferences/stay_on_preferences.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/domain/validators/telemetry_interval_validator.dart';
import 'package:stay_on/platform/android_telemetry_adapter.dart';
import 'package:stay_on/platform/lifecycle_telemetry_coordinator.dart';

class _FakeTelemetryAndActions implements TelemetryPort, SafeActionPort {
  DeviceCapabilityProfile nextCaps = DeviceCapabilityProfile.unprobed(
    coarseDeviceKey: 'Pixel_Mock_API35',
    probedAtEpochMs: 1000,
  );
  late TelemetrySnapshot nextSnapshot;
  final StreamController<TelemetrySnapshot> controller =
      StreamController<TelemetrySnapshot>.broadcast();
  SelfPollingMode? lastPollingMode;
  bool? lastRequiresCharging;
  int probeCalls = 0;

  @override
  Future<DeviceCapabilityProfile> probeCapabilities() async {
    probeCalls++;
    return nextCaps;
  }

  @override
  Future<TelemetrySnapshot> getSnapshot({
    DeviceCapabilityProfile? capabilities,
  }) async {
    return nextSnapshot;
  }

  @override
  Stream<TelemetrySnapshot> observeChanges() => controller.stream;

  @override
  Future<bool> canResolveSettingsIntent(SettingsTarget target) async => true;

  @override
  Future<ActionExecutionResult> openSettingsScreen(
    SettingsTarget target,
  ) async {
    return ActionExecutionResult(
      status: ActionExecutionStatus.settingsOpened,
      target: target.channelValue,
    );
  }

  @override
  Future<ActionExecutionResult> setOwnLocationPriority({
    required bool enabledBalanced,
  }) async {
    return const ActionExecutionResult(
      status: ActionExecutionStatus.executedInApp,
    );
  }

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
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AndroidTelemetryAdapter DTO & sentinel normalization', () {
    test('handles percentage-only device with sentinels and no crashes', () {
      final cap = AndroidTelemetryAdapter.parseCapabilityMap({
        'coarseDeviceKey': 'OEM_PctOnly_API28',
        'supportsChargeCounter': false,
        'supportsCurrentNow': false,
        'supportsCurrentAverage': false,
        'supportsEnergyCounter': false,
        'supportsThermalStatus': false,
        'supportsCycleCount': false,
        'supportsBatterySaverSettingsIntent': false,
        'currentSignConvention': 'UNKNOWN',
        'probedAtEpochMs': 1700000000000,
      });
      expect(cap.supportsChargeCounter, isFalse);
      expect(cap.supportsThermalStatus, isFalse);
      expect(cap.currentSignConvention, CurrentSignConvention.unknown);

      final snap = AndroidTelemetryAdapter.parseSnapshotMap({
        'snapshotId': 's1',
        'sourceType': 'LIVE_DEVICE',
        'capturedAtEpochMs': 1700000005000,
        'elapsedRealtimeMs': 120000,
        'rawCapacityPct': null,
        'extraLevel': 38,
        'extraScale': 100,
        'chargeState': 'discharging',
        'plugSource': 'unplugged',
        'rawVoltageMv': 3780,
        'rawTemperatureC': 0.0, // emulator sentinel
        'rawChargeCounterUah': null,
        'rawCurrentNowUa': null,
        'rawEnergyCounterNwh': null,
        'thermalSeverity': 'unavailable',
        'thermalUnavailableReason': 'Thermal API requires Android 10+',
        'batteryHealthCat': 'good',
        'rawCycleCount': null,
        'isOsPowerSaveMode': false,
        'networkTransport': 'wifi',
        'isEmulator': true,
      });

      expect(snap.socPct.value, 38);
      expect(snap.socPct.provenance, ProvenanceKind.measuredOsApi);
      expect(snap.temperatureC.isAvailable, isFalse);
      expect(snap.energyCounterNwh.isAvailable, isFalse);
      expect(snap.thermalSeverity.isAvailable, isFalse);
      expect(snap.batteryHealthCat.value, HealthCategory.good);
    });
  });

  group('Current sign polarity verification & PowerDerivation', () {
    TelemetrySnapshot snapWithCurrent(
      int currentUa, {
      PlugSource plug = PlugSource.unplugged,
    }) {
      return TelemetrySnapshot.fromRawPlatform(
        snapshotId: 'sc',
        sourceType: TelemetrySource.liveDevice,
        capturedAtEpochMs: 1700000000000,
        elapsedRealtimeMs: 50000,
        freshnessState: FreshnessState.fresh,
        rawCapacityPct: 55,
        chargeState: plug == PlugSource.unplugged
            ? ChargeState.discharging
            : ChargeState.charging,
        plugSource: plug,
        rawVoltageMv: 3850,
        rawCurrentNowUa: currentUa,
        isOsPowerSaveMode: false,
        networkTransport: NetTransport.wifi,
      );
    }

    test(
      'computes instant mW when sign verified and suppresses ambiguous polarity',
      () {
        final negCaps = DeviceCapabilityProfile(
          coarseDeviceKey: 'Pixel_API35',
          supportsChargeCounter: true,
          supportsCurrentNow: true,
          supportsCurrentAverage: false,
          supportsEnergyCounter: false,
          supportsThermalStatus: true,
          supportsCycleCount: false,
          currentSignConvention: CurrentSignConvention.negativeIsDischarge,
          probedAtEpochMs: 1700000000000,
        );

        final valid = PowerDerivation.deriveValidatedInstantPowerMw(
          snapshot: snapWithCurrent(-400000), // -400 mA * 3.85V = 1540 mW
          capabilities: negCaps,
        );
        expect(valid.isAvailable, isTrue);
        expect(valid.value!, closeTo(1540.0, 1e-6));

        // Contradictory positive current while unplugged must be suppressed!
        final contradicted = PowerDerivation.deriveValidatedInstantPowerMw(
          snapshot: snapWithCurrent(400000, plug: PlugSource.unplugged),
          capabilities: negCaps,
        );
        expect(contradicted.isAvailable, isFalse);

        // Unknown sign convention must suppress derived Watts.
        final unknownCaps = DeviceCapabilityProfile.unprobed();
        final unknown = PowerDerivation.deriveValidatedInstantPowerMw(
          snapshot: snapWithCurrent(-400000),
          capabilities: unknownCaps,
        );
        expect(unknown.isAvailable, isFalse);
      },
    );
  });

  group('MethodChannel contracts, error envelopes & Settings fallback', () {
    test(
      'maps INTENT_NOT_RESOLVED, SETTINGS_OPENED & <15m interval rejection cleanly',
      () async {
        const telemetryChannel = MethodChannel('dev.batterytwin/telemetry');
        const actionsChannel = MethodChannel('dev.batterytwin/actions');
        const lifecycleChannel = MethodChannel('dev.batterytwin/lifecycle');

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(telemetryChannel, (call) async {
              if (call.method == 'probeCapabilities') {
                return {
                  'coarseDeviceKey': 'OEM_ROM_API35',
                  'supportsChargeCounter': false,
                  'supportsCurrentNow': false,
                  'supportsCurrentAverage': false,
                  'supportsEnergyCounter': false,
                  'supportsThermalStatus': true,
                  'supportsCycleCount': false,
                  'supportsBatterySaverSettingsIntent': false,
                  'currentSignConvention': 'UNKNOWN',
                  'probedAtEpochMs': 1700000000000,
                };
              }
              return null;
            });

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(actionsChannel, (call) async {
              if (call.method == 'openSettingsScreen') {
                throw PlatformException(
                  code: 'INTENT_NOT_RESOLVED',
                  message: 'Android Settings target unavailable on this ROM',
                  details: {
                    'status': 'INTENT_NOT_RESOLVED',
                    'target': 'BATTERY_SAVER',
                    'fallback': 'Open Settings -> Battery -> Battery Saver',
                  },
                );
              }
              return {'status': 'EXECUTED_IN_APP'};
            });

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(lifecycleChannel, (call) async {
              if (call.method == 'schedulePeriodicCheckIn') {
                return {'status': 'EXECUTED_IN_APP'};
              }
              if (call.method == 'getLastBackgroundRunMeta') {
                return {
                  'isScheduled': true,
                  'requiresCharging': true,
                  'runCount': 2,
                  'lastRunEpochMs': 1700000123000,
                  'lastSocPct': 61,
                  'lastPlugSource': 'ac',
                };
              }
              return null;
            });

        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(telemetryChannel, null);
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(actionsChannel, null);
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(lifecycleChannel, null);
        });

        final adapter = AndroidTelemetryAdapter();
        final caps = await adapter.probeCapabilities();
        expect(caps.supportsBatterySaverSettingsIntent, isFalse);

        final res = await adapter.openSettingsScreen(
          SettingsTarget.batterySaver,
        );
        expect(res.status, ActionExecutionStatus.intentNotResolved);
        expect(res.fallbackGuide, 'Open Settings -> Battery -> Battery Saver');

        final tooFast = await adapter.schedulePeriodicCheckIn(
          intervalMinutes: 5,
        );
        expect(tooFast.status, ActionExecutionStatus.rejectedInvalidArgument);

        final validSchedule = await adapter.schedulePeriodicCheckIn(
          intervalMinutes: 15,
          requiresCharging: true,
        );
        expect(validSchedule.status, ActionExecutionStatus.executedInApp);

        final bgMeta = await adapter.getLastBackgroundRunMeta();
        expect(bgMeta.isScheduled, isTrue);
        expect(bgMeta.requiresCharging, isTrue);
        expect(bgMeta.runCount, 2);
        expect(bgMeta.lastSocPct, 61);
      },
    );
  });

  group('LifecycleTelemetryCoordinator pause/resume & Stay On Saver', () {
    test(
      'pauses listeners/timer cleanly, marks stale resume gap & toggles saver',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = SharedPrefsStayOnStore(SharedPreferences.getInstance);
        final fake = _FakeTelemetryAndActions();
        int fakeNowMs = 1700000000000;

        fake.nextSnapshot = TelemetrySnapshot.fromRawPlatform(
          snapshotId: 'snap_1',
          sourceType: TelemetrySource.liveDevice,
          capturedAtEpochMs: fakeNowMs,
          elapsedRealtimeMs: 100000,
          freshnessState: FreshnessState.fresh,
          rawCapacityPct: 72,
          chargeState: ChargeState.discharging,
          plugSource: PlugSource.unplugged,
          isOsPowerSaveMode: false,
          networkTransport: NetTransport.wifi,
        );

        TelemetrySnapshot? latestSeen;
        final coord = LifecycleTelemetryCoordinator(
          telemetryPort: fake,
          safeActionPort: fake,
          preferences: prefs,
          clockNowMs: () => fakeNowMs,
          onSnapshotObserved: (snap, _, _) {
            latestSeen = snap;
          },
        );

        await coord.startForeground(attachObserver: false);
        expect(coord.isPollingActive, isTrue);
        expect(coord.hasActiveEventStream, isTrue);
        expect(fake.lastPollingMode, SelfPollingMode.normal);
        expect(fake.probeCalls, 1);
        expect(latestSeen?.socPct.value, 72);

        // Simulate user enabling Stay On Saver and immediate undo; because no
        // background job is scheduled, background constraints are not falsely mutated.
        await coord.setStayOnSaverEnabled(true);
        expect(coord.pollingMode, SelfPollingMode.saver);
        expect(fake.lastPollingMode, SelfPollingMode.saver);
        expect(fake.lastRequiresCharging, isNull);
        expect(await prefs.getSelfSaverEnabled(), isTrue);

        await coord.setStayOnSaverEnabled(false);
        expect(coord.pollingMode, SelfPollingMode.normal);
        expect(fake.lastPollingMode, SelfPollingMode.normal);
        expect(fake.lastRequiresCharging, isNull);
        expect(await prefs.getSelfSaverEnabled(), isFalse);

        // App goes background -> timer and broadcast receiver cancel immediately.
        coord.didChangeAppLifecycleState(AppLifecycleState.paused);
        expect(coord.isPollingActive, isFalse);
        expect(coord.hasActiveEventStream, isFalse);

        // 45 minutes pass in Doze; user also toggled OS Power Saver in Settings.
        fakeNowMs += 45 * 60 * 1000;
        fake.nextSnapshot = TelemetrySnapshot.fromRawPlatform(
          snapshotId: 'snap_2',
          sourceType: TelemetrySource.liveDevice,
          capturedAtEpochMs: fakeNowMs,
          elapsedRealtimeMs: 100000 + 45 * 60 * 1000,
          freshnessState: FreshnessState.fresh,
          rawCapacityPct: 68,
          chargeState: ChargeState.discharging,
          plugSource: PlugSource.unplugged,
          isOsPowerSaveMode: true,
          networkTransport: NetTransport.wifi,
        );

        coord.didChangeAppLifecycleState(AppLifecycleState.resumed);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(coord.isPollingActive, isTrue);
        expect(coord.hasActiveEventStream, isTrue);
        expect(latestSeen?.isOsPowerSaveMode.value, isTrue);
        // Newly fetched live reading stays Fresh while history gap is modeled
        // separately in lastIntervalCheck!
        expect(latestSeen?.freshnessState, FreshnessState.fresh);
        expect(
          coord.lastIntervalCheck?.rejectReason,
          IntervalRejectReason.staleGap,
        );
        expect(coord.lastIntervalCheck?.isFreshForBaseline, isFalse);
        expect(coord.lastIntervalCheck?.wallDeltaMs, 45 * 60 * 1000);

        await coord.stop(detachObserver: false);
        await fake.controller.close();
      },
    );
  });
}
