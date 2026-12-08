import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/router.dart';
import '../../../domain/alerts/alert_models.dart';
import '../../../domain/assistant/assistant_model_provider.dart';
import '../../../domain/assistant/assistant_models.dart';
import '../../../domain/assistant/assistant_orchestrator.dart';
import '../../../domain/assistant/assistant_tool_registry.dart';
import '../../../domain/assistant/local_language_model_provider.dart';
import '../../../domain/evidence/evidence_evaluator.dart';
import '../../../domain/evidence/personalized_calibration_engine.dart';
import '../../../domain/forecast/baseline_predictor.dart';
import '../../../domain/forecast/forecast_engine.dart';
import '../../../domain/models/calibration_profile.dart';
import '../../../domain/models/device_capability_profile.dart';
import '../../../domain/models/mission_plan.dart';
import '../../../domain/models/provenance.dart';
import '../../../domain/models/recommendation_decision.dart';
import '../../../domain/policy/policy_engine.dart';
import '../../../domain/policy/what_if_models.dart';
import '../../../domain/policy/what_if_simulator.dart';
import '../../../domain/ports/local_language_model_port.dart';
import '../../../domain/ports/safe_action_port.dart';
import '../../../domain/replay/deterministic_replay_provider.dart';
import '../../alerts/presentation/alerts_controller.dart';
import '../../evidence/presentation/evidence_summary_provider.dart';
import '../../mission/presentation/mission_twin_controller.dart';
import '../../settings/presentation/settings_controller.dart';
import '../../shell/application/app_services_provider.dart';
import '../../shell/presentation/shell_state_providers.dart';
import '../../telemetry/presentation/battery_center_controller.dart';
import '../../telemetry/presentation/battery_center_state.dart';
import 'assistant_context_provider.dart';

/// Connects the 10 allowlisted typed BatteryTwin tools directly to existing
/// Riverpod controllers & pure domain engines — never duplicating math and never
/// bypassing SQLite/Settings/Android boundaries.
class BatteryTwinToolGateway implements AssistantToolGateway {
  BatteryTwinToolGateway(this._ref);

  final Ref _ref;

  @override
  Future<AssistantToolExecutionResult> getLiveBatteryState() async {
    final battery = _ref.read(batteryCenterControllerProvider);
    final snap = battery.snapshot;
    if (snap == null) {
      return const AssistantToolExecutionResult(
        toolName: 'get_live_battery_state',
        ok: false,
        summary: 'No battery telemetry snapshot available yet.',
        payload: {'available': false},
        provenanceTags: [ProvenanceKind.unavailable],
        errorCode: 'NO_SNAPSHOT',
      );
    }

    final socText = snap.socPct.isAvailable
        ? '${snap.socPct.value}%'
        : 'Unavailable (${snap.socPct.unavailableReason ?? "not reported"})';
    final tempText = snap.temperatureC.isAvailable
        ? '${snap.temperatureC.value!.toStringAsFixed(1)} °C'
        : 'Unavailable (${snap.temperatureC.unavailableReason ?? "sensor unavailable"})';
    final saverText = switch (snap.isOsPowerSaveMode.value) {
      true => 'ON',
      false => 'OFF',
      null => 'Unavailable',
    };

    final missingSignals = <String>[
      if (!snap.socPct.isAvailable) 'Battery %',
      if (!snap.temperatureC.isAvailable) 'Battery temp',
      if (!snap.chargeCounterUah.isAvailable) 'Charge counter (µAh)',
      if (!snap.currentNowUa.isAvailable) 'Instant current (µA)',
    ];

    final sourcePrefix = snap.sourceType == TelemetrySource.replayScenario
        ? 'Simulated Replay (${battery.activeReplayScenario.title})'
        : snap.provenanceDefault.label;

    final chargeLabel = snap.chargeState.value?.label ?? 'Unavailable';
    final plugLabel = snap.plugSource.value?.label ?? 'Unavailable';
    final chargeDb = snap.chargeState.value?.dbValue;
    final plugDb = snap.plugSource.value?.dbValue;

    return AssistantToolExecutionResult(
      toolName: 'get_live_battery_state',
      ok: true,
      summary:
          'Battery: $socText · $chargeLabel ($plugLabel) · '
          'Temp: $tempText · System Saver: $saverText · '
          'Freshness: ${snap.freshnessState.label} ($sourcePrefix).',
      payload: {
        'soc_pct': snap.socPct.value,
        'charge_state': chargeDb,
        'plug_source': plugDb,
        'temperature_c': snap.temperatureC.value,
        'os_power_save': snap.isOsPowerSaveMode.value,
        'freshness': snap.freshnessState.dbValue,
        'provenance': snap.provenanceDefault.dbValue,
        'source_type': snap.sourceType.dbValue,
        'missing_signals': missingSignals,
      },
      provenanceTags: [snap.provenanceDefault],
    );
  }

  @override
  Future<AssistantToolExecutionResult> getRecentBatteryTrend() async {
    final battery = _ref.read(batteryCenterControllerProvider);
    final snap = battery.snapshot;
    final caps = battery.capabilities ?? DeviceCapabilityProfile.unprobed();
    final cal = battery.calibration ?? CalibrationProfile.initial();
    final plan = _ref.read(missionTwinControllerProvider).activeDraft;

    if (snap == null) {
      return const AssistantToolExecutionResult(
        toolName: 'get_recent_battery_trend',
        ok: false,
        summary: 'No battery readings recorded yet — cannot compute a trend.',
        payload: {'sample_count': 0},
        provenanceTags: [ProvenanceKind.unavailable],
      );
    }

    final proj = BaselinePredictor.predict(
      currentSnapshot: snap,
      trailingSamples: battery.trailingSamples,
      capabilities: caps,
      calibration: cal,
      horizonMin: plan.horizonMin,
      reserveSocPct: plan.reserveSocPct,
    );

    if (!proj.isAvailable || proj.ratePctPerHr == null) {
      return AssistantToolExecutionResult(
        toolName: 'get_recent_battery_trend',
        ok: true,
        summary:
            'Recent trend unavailable (${proj.reason ?? "insufficient clean unplugged samples"}) — '
            'Stay On refuses to extrapolate without enough fresh unplugged readings.',
        payload: {
          'available': false,
          'sample_count': battery.trailingSamples.length,
          'reason': proj.reason,
        },
        provenanceTags: [ProvenanceKind.unavailable],
      );
    }

    return AssistantToolExecutionResult(
      toolName: 'get_recent_battery_trend',
      ok: true,
      summary:
          'Recent unplugged drain rate: ${proj.ratePctPerHr!.toStringAsFixed(1)}%/hr '
          '(${proj.sampleCount} samples over ${proj.windowMinutes.toStringAsFixed(0)} min, '
          'confidence: ${proj.confidence.label}).',
      payload: {
        'available': true,
        'rate_pct_per_hr': proj.ratePctPerHr,
        'low_rate_pct_per_hr': proj.lowRatePctPerHr,
        'high_rate_pct_per_hr': proj.highRatePctPerHr,
        'sample_count': proj.sampleCount,
        'window_minutes': proj.windowMinutes,
        'confidence': proj.confidence.dbValue,
      },
      provenanceTags: [proj.provenance],
    );
  }

  @override
  Future<AssistantToolExecutionResult> draftActivityPlan({
    required String draftId,
    required String title,
    required List<Map<String, Object?>> segments,
    required int reserveSocPct,
    int? horizonMin,
    required bool saveToDatabase,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final builtSegments = <MissionSegment>[];
    int totalDur = 0;

    for (int i = 0; i < segments.length; i++) {
      final raw = segments[i];
      final arch =
          ActivityArchetype.tryParse(raw['archetype'] as String? ?? '') ??
          ActivityArchetype.socialFeed;
      final dur = (raw['duration_min'] as int? ?? 30).clamp(1, 1440);
      totalDur += dur;

      final netStr = raw['network_tier'] as String?;
      final netTier = netStr != null
          ? NetworkSignalTier.fromDb(netStr)
          : NetworkSignalTier.wifiGood;
      final brightStr = raw['brightness_tier'] as String?;
      final brightTier = brightStr != null
          ? BrightnessTier.fromDb(brightStr)
          : BrightnessTier.medium;
      final camStr = raw['camera_tier'] as String?;
      final camTier = camStr != null
          ? CameraTier.fromDb(camStr)
          : arch.defaultCameraTier;
      final thermStr = raw['thermal_tier'] as String?;
      final thermTier = thermStr != null
          ? ThermalAssumption.fromDb(thermStr)
          : ThermalAssumption.coolNormal;
      final rawLabel = (raw['user_label'] as String?)?.trim();

      builtSegments.add(
        MissionSegment(
          segmentId: 'seg_${draftId}_$i',
          missionId: draftId,
          seqOrder: i,
          taskType: arch.missionTaskType,
          durationMin: dur,
          priority: arch == ActivityArchetype.navigation
              ? SegmentPriority.critical
              : SegmentPriority.normal,
          brightnessTier: brightTier,
          networkSignalTier: netTier,
          cameraTier: camTier,
          thermalAssumption: thermTier,
          displayLabel: rawLabel != null && rawLabel.isNotEmpty
              ? rawLabel
              : null,
        ),
      );
    }

    final horizon =
        (horizonMin != null && horizonMin >= totalDur ? horizonMin : totalDur)
            .clamp(5, 1440);
    final plan = MissionPlan(
      missionId: draftId,
      title: title,
      isPreset: false,
      horizonMin: horizon,
      nextChargeEpochMs: nowMs + horizon * 60000,
      reserveSocPct: reserveSocPct.clamp(5, 50),
      createdAtEpochMs: nowMs,
      updatedAtEpochMs: nowMs,
      segments: builtSegments,
    ).withStandbyPadding();

    final missionCtrl = _ref.read(missionTwinControllerProvider.notifier);
    missionCtrl.applyExternalUnsavedDraft(plan);

    if (saveToDatabase) {
      final saved = await missionCtrl.saveMissionAndForecast();
      return AssistantToolExecutionResult(
        toolName: 'draft_activity_plan',
        ok: saved,
        summary: saved
            ? 'Saved plan "${plan.title}" (${plan.reserveSocPct}% reserve) locally to SQLite.'
            : 'Could not save plan "${plan.title}" locally (SQLite unavailable or forecast missing).',
        payload: {'mission_plan': plan, 'saved': saved},
        provenanceTags: const [ProvenanceKind.userEntered],
      );
    }

    return AssistantToolExecutionResult(
      toolName: 'draft_activity_plan',
      ok: true,
      summary:
          'Prepared unsaved draft "${plan.title}" (${plan.horizonMin}m, ${plan.reserveSocPct}% reserve).',
      payload: {'mission_plan': plan, 'saved': false},
      provenanceTags: const [ProvenanceKind.userEntered],
    );
  }

  @override
  Future<AssistantToolExecutionResult> runBatteryForecast({
    MissionPlan? overridePlan,
  }) async {
    final battery = _ref.read(batteryCenterControllerProvider);
    final snap = battery.snapshot;
    if (snap == null || !snap.socPct.isAvailable) {
      return const AssistantToolExecutionResult(
        toolName: 'run_battery_forecast',
        ok: false,
        summary: 'Starting battery % is unavailable; cannot compute forecast.',
        payload: {'error': 'SOC_UNAVAILABLE'},
        provenanceTags: [ProvenanceKind.unavailable],
        errorCode: 'SOC_UNAVAILABLE',
      );
    }
    if (snap.freshnessState == FreshnessState.stale) {
      return const AssistantToolExecutionResult(
        toolName: 'run_battery_forecast',
        ok: false,
        summary:
            'Latest battery snapshot is stale (>30m). Refresh readings before running a forecast.',
        payload: {'error': 'STALE_SNAPSHOT'},
        provenanceTags: [ProvenanceKind.unavailable],
        errorCode: 'STALE_SNAPSHOT',
      );
    }

    final missionCtrl = _ref.read(missionTwinControllerProvider.notifier);
    final plan =
        overridePlan ?? _ref.read(missionTwinControllerProvider).activeDraft;
    final caps = battery.capabilities ?? DeviceCapabilityProfile.unprobed();
    final cal = battery.calibration ?? CalibrationProfile.initial();
    final isReplay = battery.mode == TelemetryMode.replayScenario;
    final replayRate = isReplay
        ? DeterministicReplayProvider.loadFixture(
            battery.activeReplayScenario,
          ).simulatedBaselineRatePctPerHr
        : null;

    final evidenceAudit = _ref
        .read(evidenceSummaryProvider)
        .valueOrNull
        ?.metrics
        .personalizationAudit;
    final Map<int, double>? contextOverrides =
        evidenceAudit != null && evidenceAudit.useContextCalibration
        ? PersonalizedCalibrationEvaluator.segmentAlphaOverridesForPlan(
            plan: plan,
            scalarProfile: cal,
            audit: evidenceAudit,
          )
        : null;
    final String calMethodNote = contextOverrides != null
        ? 'Validated coarse context calibration active (selected via LORO check over ${evidenceAudit!.confirmedRunCount} confirmed runs).'
        : (cal.sampleCountN == 0
              ? 'Not enough confirmed runs yet — using generic device prior & wide range.'
              : 'Using simpler scalar alpha_dev (${cal.alphaDev.toStringAsFixed(2)}) across ${cal.sampleCountN} clean window(s).');

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final result = ForecastEngine.run(
      runId: 'asst_run_${plan.missionId}_$nowMs',
      currentSnapshot: snap,
      capabilities: caps,
      missionPlan: plan,
      calibration: cal,
      trailingSamples: battery.trailingSamples,
      seed: isReplay
          ? DeterministicReplayProvider.loadFixture(
              battery.activeReplayScenario,
            ).seed
          : null,
      simulatedBaselineRateOverridePctPerHr: replayRate,
      segmentAlphaOverrides: contextOverrides,
      calibrationMethodNote: calMethodNote,
    );

    if (overridePlan != null) {
      missionCtrl.applyExternalUnsavedDraft(plan, forecast: result);
    } else {
      missionCtrl.runForecast();
    }

    final tempLabel = snap.temperatureC.isAvailable
        ? '${snap.temperatureC.value!.toStringAsFixed(1)}°C'
        : 'Not available';
    final counterLabel =
        caps.supportsChargeCounter && snap.chargeCounterUah.isAvailable
        ? 'Charge counter active'
        : 'Not available (1% integer SOC only)';
    final String measuredSummary =
        'Measured now: ${snap.socPct.value}% (${snap.freshnessState.label}), '
        'temp $tempLabel, energy counter $counterLabel.';
    final String userSummary =
        'You told us: ${plan.segments.map((s) => "${s.effectiveLabel} ${s.durationMin}m").join(" -> ")} '
        '(keep ${plan.reserveSocPct}%, horizon ${plan.horizonMin}m).';

    final attachment = AssistantForecastAttachment(
      forecast: result,
      plan: plan,
      capturedAtEpochMs: snap.capturedAtEpochMs,
      freshnessState: snap.freshnessState,
      sourceType: snap.sourceType,
      assumptions: result.assumptions,
      segmentDrivers: [
        for (final seg in result.segmentSummaries)
          seg.isStandbyPadding
              ? 'Standby until next charge (${seg.durationMin}m): ~${seg.modeledDeltaSocPct.toStringAsFixed(1)}% modeled'
              : '${seg.displayLabel} (${seg.durationMin}m · ${seg.networkSignalTier.label} · ${seg.brightnessTier.label}): ~${seg.modeledDeltaSocPct.toStringAsFixed(1)}% modeled (${(seg.sharePct * 100).round()}% share)',
      ],
      measuredSummary: measuredSummary,
      userAssumptionsSummary: userSummary,
      intervalDisclaimer:
          evidenceAudit?.intervalDisclaimer ??
          'Low–High range is a modeled sensitivity band from research priors, not a calibrated probability interval.',
    );

    return AssistantToolExecutionResult(
      toolName: 'run_battery_forecast',
      ok: true,
      summary:
          'Modeled outcome: ${result.lowEndSoc.round()}%–${result.highEndSoc.round()}% '
          '(mid ${result.baseEndSoc.round()}%) vs ${result.reserveSocPct}% reserve -> '
          '${result.riskBand.label}. Provenance: ${result.provenance.label}.',
      payload: {'forecast': result},
      provenanceTags: [result.provenance],
      forecastAttachment: attachment,
    );
  }

  @override
  Future<AssistantToolExecutionResult> comparePlanScenario({
    required String changeCode,
    MissionPlan? overridePlan,
  }) async {
    final battery = _ref.read(batteryCenterControllerProvider);
    final snap = battery.snapshot;
    if (snap == null || !snap.socPct.isAvailable) {
      return const AssistantToolExecutionResult(
        toolName: 'compare_plan_scenario',
        ok: false,
        summary: 'Starting battery % unavailable for scenario simulation.',
        payload: {'error': 'SOC_UNAVAILABLE'},
        provenanceTags: [ProvenanceKind.unavailable],
      );
    }
    if (snap.freshnessState == FreshnessState.stale) {
      return const AssistantToolExecutionResult(
        toolName: 'compare_plan_scenario',
        ok: false,
        summary:
            'Battery reading is stale — refresh before simulating scenarios.',
        payload: {'error': 'STALE_SNAPSHOT'},
        provenanceTags: [ProvenanceKind.unavailable],
      );
    }

    final missionState = _ref.read(missionTwinControllerProvider);
    final plan = overridePlan ?? missionState.activeDraft;
    final caps = battery.capabilities ?? DeviceCapabilityProfile.unprobed();
    final cal = battery.calibration ?? CalibrationProfile.initial();

    final baseForecast =
        missionState.latestForecast ??
        ForecastEngine.run(
          runId: 'asst_base_${plan.missionId}',
          currentSnapshot: snap,
          capabilities: caps,
          missionPlan: plan,
          calibration: cal,
          trailingSamples: battery.trailingSamples,
        );

    final config = switch (changeCode) {
      'video_4k_to_1080p' => const WhatIfScenarioConfig(
        stepDownVideo4kTo1080p: true,
      ),
      'cap_brightness' => const WhatIfScenarioConfig(
        capBrightnessToMedium: true,
      ),
      'defer_deferrable' => const WhatIfScenarioConfig(
        deferDeferrableTasks: true,
      ),
      'weak_signal' => const WhatIfScenarioConfig(
        signalAssumption: WhatIfSignalAssumption.weakRetrying,
      ),
      _ => const WhatIfScenarioConfig(prepareOfflineContentOnWifi: true),
    };

    final sim = WhatIfSimulator.forkAndSimulate(
      originalPlan: plan,
      originalForecast: baseForecast,
      startSnapshot: snap,
      capabilities: caps,
      calibration: cal,
      trailingSamples: battery.trailingSamples,
      config: config,
      protectCriticalSegments: true,
    );

    final fc = sim.scenarioForecast;
    final changed = sim.modifiedTaskSummaries.isEmpty
        ? 'No eligible segments changed'
        : sim.modifiedTaskSummaries.join('; ');
    final critical = sim.preservedCriticalTasks.isEmpty
        ? 'None locked'
        : sim.preservedCriticalTasks.join(', ');

    final scenarioLabel = switch (changeCode) {
      'video_4k_to_1080p' => 'Step 4K video down to 1080p',
      'cap_brightness' => 'Cap brightness at Medium',
      'defer_deferrable' => 'Defer optional tasks',
      'weak_signal' => 'Stress-test weak cellular signal',
      _ => 'Pre-download maps & media on Wi-Fi',
    };

    // Record explicit Simulated comparison strictly under Simulated provenance
    // without overwriting user saved plans or touching calibration/accuracy.
    try {
      final forecastRepo = await _ref.read(forecastRepoProvider.future);
      final missionRepo = await _ref.read(missionRepoProvider.future);
      final recRepo = await _ref.read(recommendationRepoProvider.future);
      if (forecastRepo != null && missionRepo != null) {
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        await missionRepo.saveMission(sim.scenarioPlan);
        await forecastRepo.saveForecastRun(
          fc.toForecastRun(
            createdAtEpochMs: nowMs,
            runKind: ForecastRunKind.deterministicReplay,
          ),
        );
        if (recRepo != null) {
          await recRepo.saveDecision(
            RecommendationDecision(
              decisionId: 'adec_${fc.runId}',
              forecastRunId: fc.runId,
              actionCode: changeCode.toUpperCase(),
              actionTier: ActionTier.simulatedUserPlan,
              provenance: ProvenanceKind.simulated,
              tradeoffSummary: changed,
              benefitDirection:
                  '${sim.simulatedDeltaBaseSocPct >= 0 ? "+" : ""}${sim.simulatedDeltaBaseSocPct.round()}% simulated mid shift',
              deltaBaseSocSimulated: sim.simulatedDeltaBaseSocPct,
              simulatedRiskBand: fc.riskBand,
              decisionStatus: DecisionStatus.proposed,
            ),
          );
        }
        _ref.invalidate(evidenceSummaryProvider);
      }
    } catch (_) {}

    return AssistantToolExecutionResult(
      toolName: 'compare_plan_scenario',
      ok: true,
      summary:
          'Simulated "$scenarioLabel": expected ending ${fc.lowEndSoc.round()}%–'
          '${fc.highEndSoc.round()}% (mid ${fc.baseEndSoc.round()}%, ${fc.riskBand.label}; '
          'shift ${sim.simulatedDeltaBaseSocPct >= 0 ? "+" : ""}${sim.simulatedDeltaBaseSocPct.round()}%). '
          'Changed: $changed. Protected Critical: $critical.',
      payload: {
        'scenario': sim,
        'changed': sim.changedParameters,
        'preserved_critical': sim.preservedCriticalTasks,
      },
      provenanceTags: const [ProvenanceKind.simulated],
      forecastAttachment: AssistantForecastAttachment(
        forecast: fc,
        plan: sim.scenarioPlan,
        capturedAtEpochMs: snap.capturedAtEpochMs,
        freshnessState: snap.freshnessState,
        sourceType: snap.sourceType,
        assumptions: fc.assumptions,
        segmentDrivers: sim.modifiedTaskSummaries,
        whatIfComparison: sim,
      ),
    );
  }

  @override
  Future<AssistantToolExecutionResult> getSafeRecommendations({
    MissionPlan? overridePlan,
  }) async {
    final battery = _ref.read(batteryCenterControllerProvider);
    final snap = battery.snapshot;
    if (snap == null || !snap.socPct.isAvailable) {
      return const AssistantToolExecutionResult(
        toolName: 'get_safe_recommendations',
        ok: false,
        summary: 'Starting battery % unavailable; cannot rank plan changes.',
        payload: {'recommendations': <PolicyRecommendation>[]},
        provenanceTags: [ProvenanceKind.unavailable],
      );
    }

    final missionState = _ref.read(missionTwinControllerProvider);
    final plan = overridePlan ?? missionState.activeDraft;
    final caps = battery.capabilities ?? DeviceCapabilityProfile.unprobed();
    final cal = battery.calibration ?? CalibrationProfile.initial();

    final baseForecast =
        missionState.latestForecast ??
        ForecastEngine.run(
          runId: 'asst_pol_${plan.missionId}',
          currentSnapshot: snap,
          capabilities: caps,
          missionPlan: plan,
          calibration: cal,
          trailingSamples: battery.trailingSamples,
        );

    final policy = PolicyEngine.evaluate(
      originalPlan: plan,
      originalForecast: baseForecast,
      startSnapshot: snap,
      capabilities: caps,
      calibration: cal,
      trailingSamples: battery.trailingSamples,
      isStayOnSaverOn: battery.isStayOnSaverOn,
    );

    final topText = policy.planRecommendations
        .take(3)
        .map(
          (r) =>
              '• [${r.controlType.label}] ${r.title} — ${r.benefitDirection} (${r.qualityTradeoff})',
        )
        .join('\n');

    return AssistantToolExecutionResult(
      toolName: 'get_safe_recommendations',
      ok: true,
      summary: topText.isNotEmpty
          ? 'Safe options preserving Critical tasks:\n$topText'
          : (policy.emptyGuidanceMessage ??
                'No low-disruption plan cuts improve your reserve further.'),
      payload: {
        'recommendations': policy.planRecommendations,
        'app_recommendation': policy.appSelfControlRecommendation,
        'settings_recommendations': policy.settingsHandoffRecommendations,
        'filtered_out': policy.filteredOutReasons,
      },
      provenanceTags: const [ProvenanceKind.simulated],
    );
  }

  @override
  Future<AssistantToolExecutionResult> navigateTo({
    required AssistantAllowedRoute route,
  }) async {
    try {
      if (route == AssistantAllowedRoute.plan) {
        _ref.read(missionWorkspaceStepProvider.notifier).state =
            MissionWorkspaceStep.planner;
      } else if (route == AssistantAllowedRoute.forecast) {
        _ref.read(missionWorkspaceStepProvider.notifier).state =
            MissionWorkspaceStep.forecast;
      }
      final router = _ref.read(appRouterProvider);
      if (route == AssistantAllowedRoute.settings) {
        unawaited(router.push(route.path));
      } else {
        router.go(route.path);
      }
      _ref.read(assistantCurrentRouteProvider.notifier).state = route.path;
      return AssistantToolExecutionResult(
        toolName: 'navigate_to',
        ok: true,
        summary: 'Opened ${route.label} (${route.path}).',
        payload: {'route': route.path},
        routeNavigated: route,
      );
    } catch (_) {
      return AssistantToolExecutionResult(
        toolName: 'navigate_to',
        ok: false,
        summary: 'Navigation target ${route.path} unavailable on this host.',
        payload: {'route': route.path},
        errorCode: 'NAVIGATION_FAILED',
      );
    }
  }

  @override
  Future<AssistantToolExecutionResult> readOrUpdatePreference({
    required AssistantPreferenceKey key,
    required bool isUpdate,
    Object? value,
  }) async {
    final settings = _ref.read(settingsControllerProvider);
    final settingsCtrl = _ref.read(settingsControllerProvider.notifier);
    final battery = _ref.read(batteryCenterControllerProvider);
    final batteryCtrl = _ref.read(batteryCenterControllerProvider.notifier);
    final alerts = _ref.read(alertsControllerProvider);
    final alertsCtrl = _ref.read(alertsControllerProvider.notifier);

    if (!isUpdate) {
      final Object currentVal = switch (key) {
        AssistantPreferenceKey.themeMode => AppSettingsState.encodeThemeMode(
          settings.themeMode,
        ),
        AssistantPreferenceKey.reducedMotion => settings.reducedMotion,
        AssistantPreferenceKey.stayOnSaver => battery.isStayOnSaverOn,
        AssistantPreferenceKey.backgroundCheckIn =>
          settings.backgroundCheckInOptIn,
        AssistantPreferenceKey.assistantLocalModel =>
          settings.assistantLocalModelOptIn,
        AssistantPreferenceKey.lowBatteryAlert =>
          alerts.settings.lowBatteryEnabled,
        AssistantPreferenceKey.forecastAlert =>
          alerts.settings.forecastRiskEnabled,
        AssistantPreferenceKey.tempAlert => alerts.settings.temperatureEnabled,
      };
      return AssistantToolExecutionResult(
        toolName: 'read_or_update_preference',
        ok: true,
        summary: '${key.keyName} is currently $currentVal.',
        payload: {'key': key.keyName, 'value': currentVal},
      );
    }

    switch (key) {
      case AssistantPreferenceKey.themeMode:
        final mode = AppSettingsState.parseThemeMode(value as String);
        await settingsCtrl.setThemeMode(mode);
        break;
      case AssistantPreferenceKey.reducedMotion:
        await settingsCtrl.setReducedMotion(value as bool);
        break;
      case AssistantPreferenceKey.stayOnSaver:
        await batteryCtrl.setStayOnSaverEnabled(value as bool);
        break;
      case AssistantPreferenceKey.backgroundCheckIn:
        await settingsCtrl.setBackgroundCheckInOptIn(value as bool);
        break;
      case AssistantPreferenceKey.assistantLocalModel:
        await settingsCtrl.setAssistantLocalModelOptIn(value as bool);
        break;
      case AssistantPreferenceKey.lowBatteryAlert:
        await alertsCtrl.setRuleEnabled(
          AlertRuleType.lowBattery,
          value as bool,
        );
        break;
      case AssistantPreferenceKey.forecastAlert:
        await alertsCtrl.setRuleEnabled(
          AlertRuleType.forecastBelowReserve,
          value as bool,
        );
        break;
      case AssistantPreferenceKey.tempAlert:
        await alertsCtrl.setRuleEnabled(
          AlertRuleType.batteryTemperature,
          value as bool,
        );
        break;
    }

    return AssistantToolExecutionResult(
      toolName: 'read_or_update_preference',
      ok: true,
      summary: 'Updated ${key.keyName} -> $value via Settings.',
      payload: {'key': key.keyName, 'value': value},
    );
  }

  @override
  Future<AssistantToolExecutionResult> openAndroidSettings({
    required SettingsTarget target,
  }) async {
    final batteryCtrl = _ref.read(batteryCenterControllerProvider.notifier);
    final res = await batteryCtrl.openSystemSettings(target);

    if (res.status == ActionExecutionStatus.settingsOpened) {
      return AssistantToolExecutionResult(
        toolName: 'open_android_settings',
        ok: true,
        summary:
            'Opened Android ${target.channelValue} Settings for you to review (Stay On does not modify Android settings itself).',
        payload: {'status': 'settings_opened', 'target': target.channelValue},
        handoffTarget: target,
      );
    }

    return AssistantToolExecutionResult(
      toolName: 'open_android_settings',
      ok: false,
      summary:
          res.fallbackGuide ??
          'Could not open ${target.channelValue} automatically (${target.manualFallbackGuide}).',
      payload: {
        'status': 'intent_not_resolved',
        'target': target.channelValue,
        'fallback_guide': res.fallbackGuide ?? target.manualFallbackGuide,
      },
      handoffTarget: target,
      errorCode: 'INTENT_NOT_RESOLVED',
    );
  }

  @override
  Future<AssistantToolExecutionResult> readHistorySummary() async {
    final data = _ref.read(evidenceSummaryProvider).valueOrNull;
    final battery = _ref.read(batteryCenterControllerProvider);
    final metrics =
        data?.metrics ??
        EvidenceEvaluator.compute(
          measuredRuns: const [],
          simulatedRuns: const [],
          calibration: battery.calibration,
          capabilities: battery.capabilities,
        );

    final maeText =
        metrics.hasMeasuredEvidence && metrics.windowedDeltaSocMaePct != null
        ? ' · Completed-run MAE: ${metrics.windowedDeltaSocMaePct!.toStringAsFixed(1)}%'
        : '';

    return AssistantToolExecutionResult(
      toolName: 'read_history_summary',
      ok: true,
      summary:
          'Local history summary (${metrics.coarseDeviceScope}): '
          '${metrics.completedMeasuredCount} confirmed plan runs, '
          '${metrics.pendingMeasuredCount} active/awaiting confirmation, '
          '${metrics.simulatedRunCount} isolated simulated runs. '
          '${metrics.calibrationStatusLabel}$maeText.',
      payload: {
        'completed_measured_count': metrics.completedMeasuredCount,
        'pending_measured_count': metrics.pendingMeasuredCount,
        'simulated_run_count': metrics.simulatedRunCount,
        'calibration_status': metrics.calibrationStatusLabel,
        'is_locally_calibrated': metrics.isLocallyCalibrated,
        if (metrics.hasMeasuredEvidence)
          'mae_pct': metrics.windowedDeltaSocMaePct,
      },
      provenanceTags: const [ProvenanceKind.modelEstimate],
    );
  }
}

final localModelAllowLowBatteryOverrideProvider = StateProvider<bool>(
  (ref) => false,
);

final localModelStatusProvider = FutureProvider<LocalModelStatus>((ref) async {
  return ref.watch(localLanguageModelPortProvider).getStatus();
});

final assistantModelProvider = Provider<AssistantModelProvider>((ref) {
  return PortBackedLocalAssistantModel(
    port: ref.watch(localLanguageModelPortProvider),
    isOptedIn: () =>
        ref.read(settingsControllerProvider).assistantLocalModelOptIn,
    allowLowBatteryOverride: () =>
        ref.read(localModelAllowLowBatteryOverrideProvider),
  );
});

final assistantToolGatewayProvider = Provider<AssistantToolGateway>((ref) {
  return BatteryTwinToolGateway(ref);
});

final assistantOrchestratorProvider = Provider<AssistantOrchestrator>((ref) {
  return AssistantOrchestrator(
    gateway: ref.watch(assistantToolGatewayProvider),
    modelProvider: ref.watch(assistantModelProvider),
  );
});

final assistantControllerProvider =
    StateNotifierProvider<AssistantController, AssistantSessionState>((ref) {
      return AssistantController(ref);
    });

/// Presentation-ready controller managing bounded chat turns, clarifications,
/// explicit confirmations, and ephemeral no-save mode.
class AssistantController extends StateNotifier<AssistantSessionState> {
  AssistantController(this._ref)
    : super(const AssistantSessionState(ephemeralNoSave: true));

  final Ref _ref;
  int _requestSeq = 0;

  void cancelActiveRequest() {
    _requestSeq++;
    if (mounted && state.isProcessing) {
      state = state.copyWith(isProcessing: false);
    }
  }

  Future<void> unloadLocalModelOnClose() async {
    cancelActiveRequest();
    try {
      final port = _ref.read(localLanguageModelPortProvider);
      await port.cancelActive();
      await port.releaseMemory();
    } catch (_) {}
  }

  Future<void> sendMessage(String text) async {
    if (text.trim().isEmpty || state.isProcessing) return;
    final token = ++_requestSeq;
    state = state.copyWith(isProcessing: true);
    try {
      final orchestrator = _ref.read(assistantOrchestratorProvider);
      final context = _ref.read(assistantContextProvider);
      final next = await orchestrator.handleUserMessage(
        rawInput: text,
        session: state,
        context: context,
      );
      if (token != _requestSeq) return;
      state = next.copyWith(isProcessing: false);
    } catch (_) {
      if (token != _requestSeq) return;
      state = state.copyWith(isProcessing: false);
    }
  }

  Future<void> selectClarificationChip(AssistantClarificationChip chip) async {
    if (state.isProcessing) return;
    final token = ++_requestSeq;
    state = state.copyWith(isProcessing: true);
    try {
      final orchestrator = _ref.read(assistantOrchestratorProvider);
      final context = _ref.read(assistantContextProvider);
      final next = await orchestrator.answerClarification(
        chip: chip,
        session: state,
        context: context,
      );
      if (token != _requestSeq) return;
      state = next.copyWith(isProcessing: false);
    } catch (_) {
      if (token != _requestSeq) return;
      state = state.copyWith(isProcessing: false);
    }
  }

  Future<void> runForecastForEditedPlan(
    MissionPlan editedPlan, {
    bool saveRequestedAfterForecast = false,
  }) async {
    if (state.isProcessing) return;
    final token = ++_requestSeq;
    state = state.copyWith(isProcessing: true);
    try {
      final orchestrator = _ref.read(assistantOrchestratorProvider);
      final context = _ref.read(assistantContextProvider);
      final next = await orchestrator.runDraftForecast(
        draftPlan: editedPlan,
        session: state,
        context: context,
        saveRequestedAfterForecast: saveRequestedAfterForecast,
      );
      if (token != _requestSeq) return;
      state = next.copyWith(isProcessing: false);
    } catch (_) {
      if (token != _requestSeq) return;
      state = state.copyWith(isProcessing: false);
    }
  }

  Future<void> runWhatIfComparison(
    MissionPlan? basePlan,
    String changeCode,
  ) async {
    if (state.isProcessing) return;
    final token = ++_requestSeq;
    state = state.copyWith(isProcessing: true);
    try {
      final gateway = _ref.read(assistantToolGatewayProvider);
      final context = _ref.read(assistantContextProvider);
      final result = await gateway.comparePlanScenario(
        changeCode: changeCode,
        overridePlan: basePlan,
      );
      if (token != _requestSeq) return;
      final msg = AssistantMessage(
        id: 'amsg_sim_${DateTime.now().millisecondsSinceEpoch}',
        role: AssistantTurnRole.assistant,
        text: result.summary,
        timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
        status: result.ok
            ? AssistantTurnStatus.answered
            : AssistantTurnStatus.blockedUnavailable,
        provenanceTags: result.provenanceTags,
        forecastAttachment: result.forecastAttachment,
        replaySwitchSuggested: context.isReplayActive,
      );
      state = state.copyWith(
        messages: [...state.messages, msg],
        isProcessing: false,
      );
    } catch (_) {
      if (token != _requestSeq) return;
      state = state.copyWith(isProcessing: false);
    }
  }

  void resetWhatIfComparison(String messageId) {
    final nextMessages = state.messages
        .where((m) => m.id != messageId)
        .toList();
    state = state.copyWith(messages: nextMessages);
  }

  void proposeSavePlan(MissionPlan plan) {
    final rawSegments = plan.segments
        .where((s) => !s.isStandbyPadding)
        .map(
          (s) => <String, Object?>{
            'user_label': s.displayLabel ?? s.taskType.label,
            'archetype': _archetypeForTask(s.taskType).code,
            'duration_min': s.durationMin,
            'network_tier': s.networkSignalTier.dbValue,
            'brightness_tier': s.brightnessTier.dbValue,
            'camera_tier': s.cameraTier.dbValue,
            'thermal_tier': s.thermalAssumption.dbValue,
          },
        )
        .toList();
    final proposal = AssistantToolCallProposal(
      callId: 'aprop_save_${DateTime.now().millisecondsSinceEpoch}',
      toolName: 'draft_activity_plan',
      arguments: {
        'draft_id': plan.missionId,
        'title': plan.title,
        'segments': rawSegments,
        'reserve_soc_pct': plan.reserveSocPct,
        'horizon_min': plan.horizonMin,
        'save_to_db': true,
      },
      category: AssistantToolCategory.draft,
      confirmationLevel: AssistantConfirmationLevel.explicitConfirmation,
      previewSummary:
          'Save "${plan.title}" (${plan.reserveSocPct}% reserve) locally on this phone.',
    );
    final confirmMsg = AssistantMessage(
      id: 'amsg_save_${DateTime.now().millisecondsSinceEpoch}',
      role: AssistantTurnRole.assistant,
      text: 'Confirm if you want to save this plan locally to History:',
      timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
      status: AssistantTurnStatus.awaitingConfirmation,
      pendingConfirmation: proposal,
    );
    state = state.copyWith(
      pendingConfirmation: proposal,
      messages: [...state.messages, confirmMsg],
    );
  }

  void proposeOpenSettings(SettingsTarget target) {
    final proposal = AssistantToolCallProposal(
      callId: 'aprop_os_${DateTime.now().millisecondsSinceEpoch}',
      toolName: 'open_android_settings',
      arguments: {'target': target.channelValue},
      category: AssistantToolCategory.osSettingsHandoff,
      confirmationLevel: AssistantConfirmationLevel.explicitConfirmation,
      previewSummary:
          'Open Android ${target.channelValue} Settings (Stay On never alters Android settings itself).',
    );
    final confirmMsg = AssistantMessage(
      id: 'amsg_os_${DateTime.now().millisecondsSinceEpoch}',
      role: AssistantTurnRole.assistant,
      text: 'Confirm before opening Android Settings:',
      timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
      status: AssistantTurnStatus.awaitingConfirmation,
      pendingConfirmation: proposal,
    );
    state = state.copyWith(
      pendingConfirmation: proposal,
      messages: [...state.messages, confirmMsg],
    );
  }

  void proposeStayOnSaverToggle(bool enable) {
    final proposal = AssistantToolCallProposal(
      callId: 'aprop_saver_${DateTime.now().millisecondsSinceEpoch}',
      toolName: 'read_or_update_preference',
      arguments: {
        'operation': 'update',
        'key': AssistantPreferenceKey.stayOnSaver.keyName,
        'value': enable,
      },
      category: AssistantToolCategory.preferenceUpdate,
      confirmationLevel: AssistantConfirmationLevel.explicitConfirmation,
      previewSummary:
          'Turn Stay On Saver ${enable ? "ON (60s refresh & reduced animations inside this app only)" : "OFF"}.',
    );
    final confirmMsg = AssistantMessage(
      id: 'amsg_saver_${DateTime.now().millisecondsSinceEpoch}',
      role: AssistantTurnRole.assistant,
      text: 'Confirm before updating Stay On preferences:',
      timestampEpochMs: DateTime.now().millisecondsSinceEpoch,
      status: AssistantTurnStatus.awaitingConfirmation,
      pendingConfirmation: proposal,
    );
    state = state.copyWith(
      pendingConfirmation: proposal,
      messages: [...state.messages, confirmMsg],
    );
  }

  Future<void> confirmPendingAction() async {
    if (state.pendingConfirmation == null || state.isProcessing) return;
    final token = ++_requestSeq;
    state = state.copyWith(isProcessing: true);
    try {
      final orchestrator = _ref.read(assistantOrchestratorProvider);
      final context = _ref.read(assistantContextProvider);
      final next = await orchestrator.confirmPendingAction(
        session: state,
        context: context,
      );
      if (token != _requestSeq) return;
      state = next.copyWith(isProcessing: false);
    } catch (_) {
      if (token != _requestSeq) return;
      state = state.copyWith(isProcessing: false);
    }
  }

  static ActivityArchetype _archetypeForTask(MissionTaskType task) {
    return switch (task) {
      MissionTaskType.streaming => ActivityArchetype.streamingVideo,
      MissionTaskType.navigation => ActivityArchetype.navigation,
      MissionTaskType.cameraVideo => ActivityArchetype.camera,
      MissionTaskType.voiceAudio => ActivityArchetype.audio,
      MissionTaskType.standby => ActivityArchetype.standby,
      MissionTaskType.socialBrowsing => ActivityArchetype.socialFeed,
    };
  }

  void rejectPendingAction() {
    final orchestrator = _ref.read(assistantOrchestratorProvider);
    state = orchestrator.rejectPendingAction(session: state);
  }

  void clearConversation() {
    final orchestrator = _ref.read(assistantOrchestratorProvider);
    state = orchestrator.clearConversation(state);
  }
}
