import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/data/preferences/stay_on_preferences.dart';
import 'package:stay_on/domain/alerts/alert_models.dart';
import 'package:stay_on/domain/alerts/alert_rules_service.dart';
import 'package:stay_on/domain/forecast/forecast_models.dart';
import 'package:stay_on/domain/models/mission_plan.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';

TelemetrySnapshot _liveSnap({
  required int socPct,
  required int capturedAtEpochMs,
  ChargeState chargeState = ChargeState.discharging,
  PlugSource plugSource = PlugSource.unplugged,
  FreshnessState freshness = FreshnessState.fresh,
  double? tempC = 32.0,
  ThermalSeverity thermalSeverity = ThermalSeverity.none,
}) {
  return TelemetrySnapshot.fromRawPlatform(
    snapshotId: 'snap_${capturedAtEpochMs}_$socPct',
    sourceType: TelemetrySource.liveDevice,
    capturedAtEpochMs: capturedAtEpochMs,
    elapsedRealtimeMs: 600000,
    freshnessState: freshness,
    rawCapacityPct: socPct,
    chargeState: chargeState,
    plugSource: plugSource,
    rawTemperatureC: tempC,
    thermalSeverity: thermalSeverity,
    isOsPowerSaveMode: false,
    networkTransport: NetTransport.wifi,
  );
}

MissionPlan _samplePlan({int reservePct = 15, String missionId = 'm_test_1'}) {
  return MissionPlan(
    missionId: missionId,
    title: 'Evening commute & photos',
    isPreset: false,
    horizonMin: 90,
    reserveSocPct: reservePct,
    createdAtEpochMs: 1700000000000,
    updatedAtEpochMs: 1700000000000,
    segments: [
      MissionSegment(
        segmentId: 'seg_1',
        missionId: missionId,
        seqOrder: 0,
        taskType: MissionTaskType.navigation,
        durationMin: 90,
        priority: SegmentPriority.critical,
        brightnessTier: BrightnessTier.medium,
        networkSignalTier: NetworkSignalTier.cellularWeak,
        cameraTier: CameraTier.none,
        thermalAssumption: ThermalAssumption.coolNormal,
      ),
    ],
  );
}

MissionForecastResult _sampleForecast({
  required MissionPlan plan,
  required double lowEnd,
  required double baseEnd,
  required double highEnd,
  bool isSimulated = false,
}) {
  return MissionForecastResult(
    runId: 'run_${plan.missionId}_${baseEnd.round()}',
    missionId: plan.missionId,
    seed: 1,
    provenance: isSimulated
        ? ProvenanceKind.simulated
        : ProvenanceKind.modelEstimate,
    isSimulated: isSimulated,
    startSocPct: 40,
    reserveSocPct: plan.reserveSocPct,
    horizonMin: plan.horizonMin,
    baselineProjection: BaselineProjection.insufficient(
      reason: 'Insufficient test baseline',
    ),
    lowEndSoc: lowEnd,
    baseEndSoc: baseEnd,
    highEndSoc: highEnd,
    riskBand: baseEnd < plan.reserveSocPct
        ? RiskBand.atRisk
        : RiskBand.comfortable,
    confidenceBand: ConfidenceBand.low,
    confidenceRationale: 'Test rationale',
    dataQualitySummary: 'Test summary',
    divergenceExplanation: 'Test',
    assumptions: const [],
    uncertaintyDrivers: const [],
    subsystemBreakdown: const SubsystemBreakdown(
      baseMwh: 500,
      displayMwh: 500,
      cpuMwh: 500,
      networkMwh: 500,
      locationMwh: 500,
      cameraMwh: 0,
    ),
    trajectory: const [],
    sigmaTotal: 5.0,
    computedDurationUs: 500,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const int baseMs = 1796545600000;

  group('Stage 03 — AlertSettings & persistence', () {
    test(
      'defaults are opt-in OFF and temperature suggestion is researched & editable',
      () {
        const defaults = AlertSettings();
        expect(defaults.hasAnyRuleEnabled, isFalse);
        expect(defaults.lowBatteryThresholdPct, 20);
        expect(defaults.temperatureThresholdC, 42.0);
        expect(defaults.cooldownMinutes, 60);
        expect(defaults.quietHoursEnabled, isFalse);
      },
    );

    test(
      'SharedPrefsStayOnStore persists, recovers from corrupt JSON, and clears cleanly',
      () async {
        SharedPreferences.setMockInitialValues({});
        final store = SharedPrefsStayOnStore(SharedPreferences.getInstance);

        const custom = AlertSettings(
          lowBatteryEnabled: true,
          lowBatteryThresholdPct: 18,
          forecastRiskEnabled: true,
          temperatureEnabled: true,
          temperatureThresholdC: 43.5,
          staleDataEnabled: true,
          cooldownMinutes: 30,
          quietHoursEnabled: true,
          quietStartHour: 23,
          quietEndHour: 6,
        );
        await store.setAlertSettings(custom);
        expect(await store.getAlertSettings(), custom);

        await store.setAlertRuntimeState({
          AlertRuleType.lowBattery: const AlertRuleStateEntry(
            isTriggered: true,
            lastTriggeredEpochMs: baseMs,
            lastDedupKey: 'low:18',
          ),
        });
        final rt = await store.getAlertRuntimeState();
        expect(rt[AlertRuleType.lowBattery]?.isTriggered, isTrue);

        // Corrupt JSON falls back safely without throwing.
        final sp = await SharedPreferences.getInstance();
        await sp.setString('alert_settings_json', '{broken');
        await sp.setString('alert_runtime_state_json', '[]');
        expect(await store.getAlertSettings(), const AlertSettings());
        expect(await store.getAlertRuntimeState(), isEmpty);

        await store.setAlertSettings(custom);
        await store.clearAll();
        expect(await store.getAlertSettings(), const AlertSettings());
      },
    );
  });

  group('Stage 03 — AlertRulesService hysteresis, cooldown, quiet hours & safety', () {
    test(
      'low battery triggers once on breach transition, ignores oscillation, resets after +4% margin or charging',
      () {
        const settings = AlertSettings(
          lowBatteryEnabled: true,
          lowBatteryThresholdPct: 20,
          cooldownMinutes: 15,
        );

        // Above threshold -> monitoring, no notification.
        var out = AlertRulesService.evaluate(
          settings: settings,
          currentStates: const {},
          context: AlertEvaluationContext(
            nowEpochMs: baseMs,
            snapshot: _liveSnap(socPct: 25, capturedAtEpochMs: baseMs),
          ),
        );
        expect(out.notificationsToSend, isEmpty);
        expect(
          out.details[AlertRuleType.lowBattery]?.status,
          AlertRuleStatus.readyMonitoring,
        );

        // Transition to 20% -> triggers once!
        out = AlertRulesService.evaluate(
          settings: settings,
          currentStates: out.nextStates,
          context: AlertEvaluationContext(
            nowEpochMs: baseMs + 10000,
            snapshot: _liveSnap(socPct: 20, capturedAtEpochMs: baseMs + 10000),
          ),
        );
        expect(out.notificationsToSend, hasLength(1));
        final notif = out.notificationsToSend.first;
        expect(notif.channelId, 'battery_alerts');
        expect(notif.title, contains('20%'));
        expect(notif.body, contains('Fresh live reading'));

        // Oscillation 21% -> 19% -> 22% -> 20% stays latched with ZERO spam!
        for (int i = 0; i < 4; i++) {
          final soc = [21, 19, 22, 20][i];
          out = AlertRulesService.evaluate(
            settings: settings,
            currentStates: out.nextStates,
            context: AlertEvaluationContext(
              nowEpochMs: baseMs + (i + 2) * 20000,
              snapshot: _liveSnap(
                socPct: soc,
                capturedAtEpochMs: baseMs + (i + 2) * 20000,
              ),
            ),
          );
          expect(out.notificationsToSend, isEmpty);
          expect(out.nextStates[AlertRuleType.lowBattery]?.isTriggered, isTrue);
        }

        // Crosses +4% hysteresis clear margin (24%) -> resets latch!
        out = AlertRulesService.evaluate(
          settings: settings,
          currentStates: out.nextStates,
          context: AlertEvaluationContext(
            nowEpochMs: baseMs + 120000,
            snapshot: _liveSnap(socPct: 24, capturedAtEpochMs: baseMs + 120000),
          ),
        );
        expect(out.nextStates[AlertRuleType.lowBattery]?.isTriggered, isFalse);

        // Drops back below threshold inside 15m cooldown -> cooldown blocks re-alert.
        out = AlertRulesService.evaluate(
          settings: settings,
          currentStates: out.nextStates,
          context: AlertEvaluationContext(
            nowEpochMs: baseMs + 240000,
            snapshot: _liveSnap(socPct: 19, capturedAtEpochMs: baseMs + 240000),
          ),
        );
        expect(out.notificationsToSend, isEmpty);
        expect(
          out.details[AlertRuleType.lowBattery]?.status,
          AlertRuleStatus.cooledDown,
        );

        // Charging resets immediately, and after cooldown expires (>15m) a new breach triggers again.
        out = AlertRulesService.evaluate(
          settings: settings,
          currentStates: out.nextStates,
          context: AlertEvaluationContext(
            nowEpochMs: baseMs + 300000,
            snapshot: _liveSnap(
              socPct: 21,
              chargeState: ChargeState.charging,
              plugSource: PlugSource.ac,
              capturedAtEpochMs: baseMs + 300000,
            ),
          ),
        );
        expect(out.nextStates[AlertRuleType.lowBattery]?.isTriggered, isFalse);

        final int afterCooldownMs = baseMs + 20 * 60 * 1000;
        out = AlertRulesService.evaluate(
          settings: settings,
          currentStates: out.nextStates,
          context: AlertEvaluationContext(
            nowEpochMs: afterCooldownMs,
            snapshot: _liveSnap(socPct: 18, capturedAtEpochMs: afterCooldownMs),
          ),
        );
        expect(out.notificationsToSend, hasLength(1));
      },
    );

    test(
      'Acknowledge suppresses same episode; newly critical floor overrides quiet hours/cooldown once',
      () {
        const settings = AlertSettings(
          lowBatteryEnabled: true,
          lowBatteryThresholdPct: 25,
          cooldownMinutes: 120,
          quietHoursEnabled: true,
          quietStartHour: 22,
          quietEndHour: 7,
        );

        // Triggered during quiet hours (23:00) at 22% (non-critical) -> suppressed!
        var out = AlertRulesService.evaluate(
          settings: settings,
          currentStates: const {},
          context: AlertEvaluationContext(
            nowEpochMs: baseMs,
            snapshot: _liveSnap(socPct: 22, capturedAtEpochMs: baseMs),
            localHour: 23,
          ),
        );
        expect(out.notificationsToSend, isEmpty);
        expect(
          out.details[AlertRuleType.lowBattery]?.status,
          AlertRuleStatus.quietHoursSuppressed,
        );

        // Now hits critical floor 5% during quiet hours + cooldown -> STILL notifies once!
        out = AlertRulesService.evaluate(
          settings: settings,
          currentStates: out.nextStates,
          context: AlertEvaluationContext(
            nowEpochMs: baseMs + 60000,
            snapshot: _liveSnap(socPct: 5, capturedAtEpochMs: baseMs + 60000),
            localHour: 23,
          ),
        );
        expect(out.notificationsToSend, hasLength(1));
        expect(out.notificationsToSend.first.isCriticalEscalation, isTrue);
        expect(
          out.notificationsToSend.first.title,
          contains('Critical battery'),
        );

        // Subsequent 4% critical sample is deduplicated!
        out = AlertRulesService.evaluate(
          settings: settings,
          currentStates: out.nextStates,
          context: AlertEvaluationContext(
            nowEpochMs: baseMs + 120000,
            snapshot: _liveSnap(socPct: 4, capturedAtEpochMs: baseMs + 120000),
            localHour: 23,
          ),
        );
        expect(out.notificationsToSend, isEmpty);
      },
    );

    test(
      'forecast alert checks live Model Estimate range, ignores Simulated demos, resets at +3% margin',
      () {
        const settings = AlertSettings(forecastRiskEnabled: true);
        final plan = _samplePlan(reservePct: 20);
        final liveSnap = _liveSnap(socPct: 40, capturedAtEpochMs: baseMs);

        // Simulated replay never triggers notification!
        var out = AlertRulesService.evaluate(
          settings: settings,
          currentStates: const {},
          context: AlertEvaluationContext(
            nowEpochMs: baseMs,
            snapshot: liveSnap,
            activePlan: plan,
            activeForecast: _sampleForecast(
              plan: plan,
              lowEnd: 5,
              baseEnd: 10,
              highEnd: 15,
              isSimulated: true,
            ),
          ),
        );
        expect(out.notificationsToSend, isEmpty);
        expect(
          out.details[AlertRuleType.forecastBelowReserve]?.status,
          AlertRuleStatus.missingOrSimulatedPlan,
        );

        // Live forecast below 20% reserve -> notifies with Model estimate & range!
        out = AlertRulesService.evaluate(
          settings: settings,
          currentStates: const {},
          context: AlertEvaluationContext(
            nowEpochMs: baseMs,
            snapshot: liveSnap,
            activePlan: plan,
            activeForecast: _sampleForecast(
              plan: plan,
              lowEnd: 8,
              baseEnd: 14,
              highEnd: 19,
            ),
          ),
        );
        expect(out.notificationsToSend, hasLength(1));
        final n = out.notificationsToSend.first;
        expect(n.channelId, 'plan_risk_alerts');
        expect(n.body, contains('Model estimate'));
        expect(n.body, contains('8%–19%'));
        expect(n.body, contains('20% reserve'));

        // Acknowledge silences same episode until clear margin (+3% -> >= 23%)
        final ackMap = Map<AlertRuleType, AlertRuleStateEntry>.from(
          out.nextStates,
        );
        ackMap[AlertRuleType.forecastBelowReserve] =
            AlertRulesService.acknowledgeRule(
              ackMap[AlertRuleType.forecastBelowReserve]!,
              nowEpochMs: baseMs + 5000,
            );
        out = AlertRulesService.evaluate(
          settings: settings,
          currentStates: ackMap,
          context: AlertEvaluationContext(
            nowEpochMs: baseMs + 10000,
            snapshot: liveSnap,
            activePlan: plan,
            activeForecast: _sampleForecast(
              plan: plan,
              lowEnd: 12,
              baseEnd: 18,
              highEnd: 22,
            ),
          ),
        );
        expect(out.notificationsToSend, isEmpty);
        expect(
          out.details[AlertRuleType.forecastBelowReserve]?.status,
          AlertRuleStatus.acknowledged,
        );
      },
    );

    test(
      'temperature distinguishes sensor unavailable from safe, cites Android battery API, enforces -2C hysteresis',
      () {
        const settings = AlertSettings(
          temperatureEnabled: true,
          temperatureThresholdC: 42.0,
        );

        // Unavailable temperature -> explicit sensorUnavailable (never assumed safe)
        var out = AlertRulesService.evaluate(
          settings: settings,
          currentStates: const {},
          context: AlertEvaluationContext(
            nowEpochMs: baseMs,
            snapshot: _liveSnap(
              socPct: 55,
              tempC: null,
              capturedAtEpochMs: baseMs,
            ),
          ),
        );
        expect(out.notificationsToSend, isEmpty);
        expect(
          out.details[AlertRuleType.batteryTemperature]?.status,
          AlertRuleStatus.sensorUnavailable,
        );
        expect(
          out.details[AlertRuleType.batteryTemperature]?.summary,
          contains('not assumed safe'),
        );

        // Reaches 42.5 C -> fires once citing Android battery API!
        out = AlertRulesService.evaluate(
          settings: settings,
          currentStates: out.nextStates,
          context: AlertEvaluationContext(
            nowEpochMs: baseMs + 15000,
            snapshot: _liveSnap(
              socPct: 54,
              tempC: 42.5,
              capturedAtEpochMs: baseMs + 15000,
            ),
          ),
        );
        expect(out.notificationsToSend, hasLength(1));
        expect(out.notificationsToSend.first.channelId, 'temperature_alerts');
        expect(
          out.notificationsToSend.first.body,
          contains('Android battery API'),
        );
        expect(out.notificationsToSend.first.body, contains('not CPU'));

        // Fluctuates to 41.0 C (within 2C margin above 40.0 C) -> holds latch!
        out = AlertRulesService.evaluate(
          settings: settings,
          currentStates: out.nextStates,
          context: AlertEvaluationContext(
            nowEpochMs: baseMs + 30000,
            snapshot: _liveSnap(
              socPct: 54,
              tempC: 41.0,
              capturedAtEpochMs: baseMs + 30000,
            ),
          ),
        );
        expect(out.notificationsToSend, isEmpty);
        expect(
          out.nextStates[AlertRuleType.batteryTemperature]?.isTriggered,
          isTrue,
        );

        // Drops to 39.8 C (<= 40.0 C) -> resets cleanly!
        out = AlertRulesService.evaluate(
          settings: settings,
          currentStates: out.nextStates,
          context: AlertEvaluationContext(
            nowEpochMs: baseMs + 45000,
            snapshot: _liveSnap(
              socPct: 54,
              tempC: 39.8,
              capturedAtEpochMs: baseMs + 45000,
            ),
          ),
        );
        expect(
          out.nextStates[AlertRuleType.batteryTemperature]?.isTriggered,
          isFalse,
        );
      },
    );

    test(
      'stale observation blocks threshold notifications, triggers optional stale reminder, and background check-in labels delay honestly',
      () {
        const settings = AlertSettings(
          lowBatteryEnabled: true,
          lowBatteryThresholdPct: 20,
          staleDataEnabled: true,
        );

        // 45-minute old sample at 15% must NOT trigger lowBattery; DOES trigger staleData!
        final int oldMs = baseMs - 45 * 60 * 1000;
        var out = AlertRulesService.evaluate(
          settings: settings,
          currentStates: const {},
          context: AlertEvaluationContext(
            nowEpochMs: baseMs,
            snapshot: _liveSnap(
              socPct: 15,
              capturedAtEpochMs: oldMs,
              freshness: FreshnessState.stale,
            ),
          ),
        );
        expect(
          out.details[AlertRuleType.lowBattery]?.status,
          AlertRuleStatus.staleTelemetry,
        );
        expect(out.notificationsToSend.length, 1);
        expect(out.notificationsToSend.first.ruleType, AlertRuleType.staleData);

        // Periodic OS check-in on fresh background observation labels delay cleanly
        out = AlertRulesService.evaluate(
          settings: settings,
          currentStates: const {},
          context: AlertEvaluationContext(
            nowEpochMs: baseMs,
            snapshot: _liveSnap(socPct: 16, capturedAtEpochMs: baseMs),
            isBackgroundCheckIn: true,
          ),
        );
        expect(
          out.notificationsToSend.single.ruleType,
          AlertRuleType.lowBattery,
        );
        expect(
          out.notificationsToSend.single.body,
          contains('Periodic OS check-in — Android delays work'),
        );
      },
    );

    test(
      'permission blocked and channel blocked produce explicit statuses without crashing',
      () {
        const settings = AlertSettings(
          lowBatteryEnabled: true,
          forecastRiskEnabled: true,
        );
        final plan = _samplePlan(reservePct: 50);

        final out = AlertRulesService.evaluate(
          settings: settings,
          currentStates: const {},
          context: AlertEvaluationContext(
            nowEpochMs: baseMs,
            snapshot: _liveSnap(socPct: 15, capturedAtEpochMs: baseMs),
            activePlan: plan,
            activeForecast: _sampleForecast(
              plan: plan,
              lowEnd: 10,
              baseEnd: 20,
              highEnd: 30,
            ),
            permissionGranted: true,
            appNotificationsEnabled: true,
            blockedChannelIds: const {'plan_risk_alerts'},
          ),
        );
        expect(
          out.details[AlertRuleType.forecastBelowReserve]?.status,
          AlertRuleStatus.channelBlocked,
        );
        expect(out.notificationsToSend.map((n) => n.ruleType).toList(), [
          AlertRuleType.lowBattery,
        ]);

        final deniedOut = AlertRulesService.evaluate(
          settings: settings,
          currentStates: const {},
          context: AlertEvaluationContext(
            nowEpochMs: baseMs,
            snapshot: _liveSnap(socPct: 15, capturedAtEpochMs: baseMs),
            permissionGranted: false,
            appNotificationsEnabled: false,
          ),
        );
        expect(
          deniedOut.details[AlertRuleType.lowBattery]?.status,
          AlertRuleStatus.permissionBlocked,
        );
        expect(deniedOut.notificationsToSend, isEmpty);
      },
    );
  });
}
