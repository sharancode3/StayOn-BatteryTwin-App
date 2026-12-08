import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/app/router.dart';
import 'package:stay_on/data/preferences/stay_on_preferences.dart';
import 'package:stay_on/domain/alerts/alert_models.dart';
import 'package:stay_on/domain/assistant/assistant_activity_parser.dart';
import 'package:stay_on/domain/assistant/assistant_model_provider.dart';
import 'package:stay_on/domain/assistant/assistant_models.dart';
import 'package:stay_on/domain/assistant/assistant_orchestrator.dart';
import 'package:stay_on/domain/assistant/assistant_tool_registry.dart';
import 'package:stay_on/domain/forecast/baseline_predictor.dart';
import 'package:stay_on/domain/forecast/forecast_engine.dart';
import 'package:stay_on/domain/models/calibration_profile.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/mission_plan.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/policy/policy_engine.dart';
import 'package:stay_on/domain/policy/what_if_models.dart';
import 'package:stay_on/domain/policy/what_if_simulator.dart';
import 'package:stay_on/domain/ports/evidence_export_port.dart';
import 'package:stay_on/domain/ports/notification_port.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/features/assistant/application/assistant_controller.dart';
import 'package:stay_on/features/mission/presentation/mission_twin_controller.dart';
import 'package:stay_on/features/settings/presentation/settings_controller.dart';
import 'package:stay_on/features/shell/application/app_services_provider.dart';
import 'package:stay_on/features/telemetry/presentation/battery_center_controller.dart';

TelemetrySnapshot _makeSnap({
  int? soc = 74,
  FreshnessState freshness = FreshnessState.fresh,
  TelemetrySource source = TelemetrySource.liveDevice,
  int ageMs = 0,
}) {
  final now = DateTime.now().millisecondsSinceEpoch - ageMs;
  if (source == TelemetrySource.replayScenario) {
    return TelemetrySnapshot.fromRawPlatform(
      snapshotId: 'rep_s5_$soc',
      sourceType: TelemetrySource.replayScenario,
      capturedAtEpochMs: now,
      elapsedRealtimeMs: 240000,
      freshnessState: freshness,
      rawCapacityPct: soc,
      chargeState: ChargeState.discharging,
      plugSource: PlugSource.unplugged,
      rawVoltageMv: 3840,
      isOsPowerSaveMode: false,
      networkTransport: NetTransport.cellular,
    );
  }
  return TelemetrySnapshot.fromRawPlatform(
    snapshotId: 'live_s5_$soc',
    sourceType: TelemetrySource.liveDevice,
    capturedAtEpochMs: now,
    elapsedRealtimeMs: 240000,
    freshnessState: freshness,
    rawCapacityPct: soc,
    chargeState: ChargeState.discharging,
    plugSource: PlugSource.unplugged,
    rawVoltageMv: 3860,
    isOsPowerSaveMode: false,
    networkTransport: NetTransport.wifi,
  );
}

MissionPlan _starterPlan() {
  final now = DateTime.now().millisecondsSinceEpoch;
  return MissionPlan(
    missionId: 'm_base_s5',
    title: 'Starter plan',
    isPreset: false,
    horizonMin: 60,
    reserveSocPct: 15,
    createdAtEpochMs: now,
    updatedAtEpochMs: now,
    segments: [
      MissionSegment(
        segmentId: 'seg_0',
        missionId: 'm_base_s5',
        seqOrder: 0,
        taskType: MissionTaskType.socialBrowsing,
        durationMin: 60,
        priority: SegmentPriority.normal,
        brightnessTier: BrightnessTier.medium,
        networkSignalTier: NetworkSignalTier.wifiGood,
        cameraTier: CameraTier.none,
        thermalAssumption: ThermalAssumption.coolNormal,
      ),
    ],
  );
}

AssistantContextSummary _ctx({required TelemetrySnapshot? snapshot}) {
  return AssistantContextSummary(
    currentRoute: '/',
    snapshot: snapshot,
    capabilities: DeviceCapabilityProfile.unprobed(),
    calibration: CalibrationProfile.initial(),
    trailingSamples: const [],
    activePlan: _starterPlan(),
    latestForecast: null,
    isStayOnSaverOn: false,
    themeModeName: 'light',
    reducedMotion: false,
    backgroundCheckInOptIn: false,
    assistantLocalModelOptIn: false,
    alertsEnabledCount: 0,
    replayScenarioTitle: snapshot?.sourceType == TelemetrySource.replayScenario
        ? 'Demo Trace'
        : null,
  );
}

class _InMemoryToolGateway implements AssistantToolGateway {
  _InMemoryToolGateway({required this.snapshot});

  TelemetrySnapshot? snapshot;
  MissionPlan? lastDraftedPlan;
  int saveCalls = 0;
  int settingsCalls = 0;
  SettingsTarget? lastOpenedSettings;
  final Map<AssistantPreferenceKey, Object?> prefs = {
    AssistantPreferenceKey.themeMode: 'system',
    AssistantPreferenceKey.lowBatteryAlert: false,
  };
  final List<AssistantAllowedRoute> navigatedRoutes = [];

  @override
  Future<AssistantToolExecutionResult> getLiveBatteryState() async {
    final s = snapshot;
    if (s == null) {
      return const AssistantToolExecutionResult(
        toolName: 'get_live_battery_state',
        ok: false,
        summary: 'No battery reading yet.',
        payload: {},
        provenanceTags: [ProvenanceKind.unavailable],
      );
    }
    return AssistantToolExecutionResult(
      toolName: 'get_live_battery_state',
      ok: true,
      summary:
          'Battery: ${s.socPct.value ?? "Unavailable"}% (${s.provenanceDefault.label})',
      payload: {'soc': s.socPct.value},
      provenanceTags: [s.provenanceDefault],
    );
  }

  @override
  Future<AssistantToolExecutionResult> getRecentBatteryTrend() async {
    return AssistantToolExecutionResult(
      toolName: 'get_recent_battery_trend',
      ok: true,
      summary: BaselinePredictor.predict(
        currentSnapshot: snapshot!,
        trailingSamples: const [],
        capabilities: DeviceCapabilityProfile.unprobed(),
        calibration: CalibrationProfile.initial(),
        horizonMin: 60,
      ).reason!,
      payload: const {'sample_count': 0},
      provenanceTags: const [ProvenanceKind.unavailable],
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
    final now = DateTime.now().millisecondsSinceEpoch;
    final built = <MissionSegment>[];
    int totalDur = 0;
    for (int i = 0; i < segments.length; i++) {
      final raw = segments[i];
      final arch = ActivityArchetype.tryParse(raw['archetype'] as String)!;
      final dur = raw['duration_min'] as int;
      totalDur += dur;
      built.add(
        MissionSegment(
          segmentId: 'seg_${draftId}_$i',
          missionId: draftId,
          seqOrder: i,
          taskType: arch.missionTaskType,
          durationMin: dur,
          priority: arch == ActivityArchetype.navigation
              ? SegmentPriority.critical
              : SegmentPriority.normal,
          brightnessTier: BrightnessTier.fromDb(
            raw['brightness_tier'] as String? ?? 'medium',
          ),
          networkSignalTier: NetworkSignalTier.fromDb(
            raw['network_tier'] as String? ?? 'wifi_good',
          ),
          cameraTier: raw['camera_tier'] != null
              ? CameraTier.fromDb(raw['camera_tier'] as String)
              : arch.defaultCameraTier,
          thermalAssumption: ThermalAssumption.coolNormal,
        ),
      );
    }
    final plan = MissionPlan(
      missionId: draftId,
      title: title,
      isPreset: false,
      horizonMin: totalDur.clamp(5, 1440),
      reserveSocPct: reserveSocPct,
      createdAtEpochMs: now,
      updatedAtEpochMs: now,
      segments: built,
    );
    lastDraftedPlan = plan;
    if (saveToDatabase) saveCalls++;
    return AssistantToolExecutionResult(
      toolName: 'draft_activity_plan',
      ok: true,
      summary: saveToDatabase ? 'Saved "$title"' : 'Drafted "$title"',
      payload: {'mission_plan': plan, 'saved': saveToDatabase},
      provenanceTags: const [ProvenanceKind.userEntered],
    );
  }

  @override
  Future<AssistantToolExecutionResult> runBatteryForecast({
    MissionPlan? overridePlan,
  }) async {
    final plan = overridePlan ?? lastDraftedPlan ?? _starterPlan();
    final snap = snapshot!;
    final result = ForecastEngine.run(
      runId: 'run_${plan.missionId}',
      currentSnapshot: snap,
      capabilities: DeviceCapabilityProfile.unprobed(),
      missionPlan: plan,
      calibration: CalibrationProfile.initial(),
      trailingSamples: const [],
    );
    return AssistantToolExecutionResult(
      toolName: 'run_battery_forecast',
      ok: true,
      summary: 'Modeled ${result.baseEndSoc.round()}%',
      payload: {'forecast': result},
      provenanceTags: [result.provenance],
      forecastAttachment: AssistantForecastAttachment(
        forecast: result,
        plan: plan,
        capturedAtEpochMs: snap.capturedAtEpochMs,
        freshnessState: snap.freshnessState,
        sourceType: snap.sourceType,
        assumptions: result.assumptions,
        segmentDrivers: const [],
      ),
    );
  }

  @override
  Future<AssistantToolExecutionResult> comparePlanScenario({
    required String changeCode,
    MissionPlan? overridePlan,
  }) async {
    final plan = overridePlan ?? lastDraftedPlan ?? _starterPlan();
    final snap = snapshot!;
    final base = ForecastEngine.run(
      runId: 'base_${plan.missionId}',
      currentSnapshot: snap,
      capabilities: DeviceCapabilityProfile.unprobed(),
      missionPlan: plan,
      calibration: CalibrationProfile.initial(),
      trailingSamples: const [],
    );
    final sim = WhatIfSimulator.forkAndSimulate(
      originalPlan: plan,
      originalForecast: base,
      startSnapshot: snap,
      capabilities: DeviceCapabilityProfile.unprobed(),
      calibration: CalibrationProfile.initial(),
      trailingSamples: const [],
      config: const WhatIfScenarioConfig(prepareOfflineContentOnWifi: true),
    );
    return AssistantToolExecutionResult(
      toolName: 'compare_plan_scenario',
      ok: true,
      summary: 'Simulated: ${sim.scenarioForecast.baseEndSoc.round()}%',
      payload: {'scenario': sim},
      provenanceTags: const [ProvenanceKind.simulated],
      forecastAttachment: AssistantForecastAttachment(
        forecast: sim.scenarioForecast,
        plan: sim.scenarioPlan,
        capturedAtEpochMs: snap.capturedAtEpochMs,
        freshnessState: snap.freshnessState,
        sourceType: snap.sourceType,
        assumptions: sim.scenarioForecast.assumptions,
        segmentDrivers: sim.modifiedTaskSummaries,
        whatIfComparison: sim,
      ),
    );
  }

  @override
  Future<AssistantToolExecutionResult> getSafeRecommendations({
    MissionPlan? overridePlan,
  }) async {
    final plan = overridePlan ?? lastDraftedPlan ?? _starterPlan();
    final snap = snapshot!;
    final base = ForecastEngine.run(
      runId: 'pol_${plan.missionId}',
      currentSnapshot: snap,
      capabilities: DeviceCapabilityProfile.unprobed(),
      missionPlan: plan,
      calibration: CalibrationProfile.initial(),
      trailingSamples: const [],
    );
    final pol = PolicyEngine.evaluate(
      originalPlan: plan,
      originalForecast: base,
      startSnapshot: snap,
      capabilities: DeviceCapabilityProfile.unprobed(),
      calibration: CalibrationProfile.initial(),
      trailingSamples: const [],
      isStayOnSaverOn: false,
    );
    return AssistantToolExecutionResult(
      toolName: 'get_safe_recommendations',
      ok: true,
      summary: 'Safe recommendations count: ${pol.planRecommendations.length}',
      payload: {'recommendations': pol.planRecommendations},
      provenanceTags: const [ProvenanceKind.simulated],
    );
  }

  @override
  Future<AssistantToolExecutionResult> navigateTo({
    required AssistantAllowedRoute route,
  }) async {
    navigatedRoutes.add(route);
    return AssistantToolExecutionResult(
      toolName: 'navigate_to',
      ok: true,
      summary: 'Opened ${route.label} (${route.path})',
      payload: {'route': route.path},
      routeNavigated: route,
    );
  }

  @override
  Future<AssistantToolExecutionResult> readOrUpdatePreference({
    required AssistantPreferenceKey key,
    required bool isUpdate,
    Object? value,
  }) async {
    if (isUpdate) prefs[key] = value;
    return AssistantToolExecutionResult(
      toolName: 'read_or_update_preference',
      ok: true,
      summary: '${key.keyName} = ${prefs[key]}',
      payload: {'key': key.keyName, 'value': prefs[key]},
    );
  }

  @override
  Future<AssistantToolExecutionResult> openAndroidSettings({
    required SettingsTarget target,
  }) async {
    settingsCalls++;
    lastOpenedSettings = target;
    return AssistantToolExecutionResult(
      toolName: 'open_android_settings',
      ok: true,
      summary:
          'Opened Android ${target.channelValue} Settings (not changed by Stay On).',
      payload: {'status': 'settings_opened', 'target': target.channelValue},
      handoffTarget: target,
    );
  }

  @override
  Future<AssistantToolExecutionResult> readHistorySummary() async {
    return const AssistantToolExecutionResult(
      toolName: 'read_history_summary',
      ok: true,
      summary: '0 completed runs',
      payload: {'completed_measured_count': 0},
      provenanceTags: [ProvenanceKind.modelEstimate],
    );
  }
}

class _BrokenTimeoutModelProvider implements AssistantModelProvider {
  _BrokenTimeoutModelProvider({this.delay});

  final Duration? delay;

  @override
  String get providerId => 'broken-llm';

  @override
  bool get usesLocalLlm => true;

  @override
  Future<AssistantModelPlan?> planTurn({
    required AssistantPromptBundle prompt,
  }) async {
    if (delay != null) {
      await Future<void>.delayed(delay!);
    }
    return null;
  }
}

class _FullHostDouble
    implements
        TelemetryPort,
        SafeActionPort,
        LifecyclePort,
        EvidenceExportPort,
        NotificationPort {
  _FullHostDouble(this.snapshot);

  TelemetrySnapshot snapshot;
  final List<SettingsTarget> openedTargets = [];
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
    fileName: 'ok.json',
    message: 'ok',
  );

  @override
  Future<NotificationPlatformStatus> getStatus() async =>
      const NotificationPlatformStatus(
        sdkInt: 36,
        runtimePermissionRequired: true,
        permissionState: NotificationPermissionState.granted,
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

void main() {
  test(
    'Stage 05 — YouTube 2h / 15% reserve flow: Wi-Fi clarification, stable draftId, ForecastEngine provenance, no silent save',
    () async {
      final gw = _InMemoryToolGateway(snapshot: _makeSnap(soc: 74));
      final orch = AssistantOrchestrator(gateway: gw);
      final ctx = _ctx(snapshot: gw.snapshot);

      // Step 1: Ambiguous network -> asks compact Wi-Fi vs mobile data chip, does NOT save or guess.
      var session = await orch.handleUserMessage(
        rawInput: 'Can I use YouTube for another two hours and keep 15%?',
        session: const AssistantSessionState(),
        context: ctx,
      );
      expect(session.pendingDraft, isNotNull);
      final draftId = session.pendingDraft!.draftId;
      expect(
        session.messages.last.status,
        AssistantTurnStatus.awaitingClarification,
      );
      final netPrompt = session.messages.last.pendingClarification!;
      expect(netPrompt.fieldKey, 'network');
      expect(netPrompt.options.any((c) => c.value == 'wifi_good'), isTrue);
      expect(gw.saveCalls, 0);

      // Step 2: User selects Wi-Fi -> prepares editable draft BEFORE calling ForecastEngine!
      final wifiChip = netPrompt.options.firstWhere(
        (c) => c.value == 'wifi_good',
      );
      final wifiSession = await orch.answerClarification(
        chip: wifiChip,
        session: session,
        context: ctx,
      );
      final wifiDraftReply = wifiSession.messages.last;
      expect(wifiDraftReply.status, AssistantTurnStatus.answered);
      expect(wifiDraftReply.forecastAttachment, isNull);
      expect(wifiDraftReply.draftAttachment, isNotNull);
      expect(wifiDraftReply.draftAttachment!.plan.missionId, draftId);
      expect(wifiDraftReply.text, contains('Streaming video'));
      expect(wifiDraftReply.text, contains('not app-level Watt-hours'));
      expect(gw.saveCalls, 0);

      // Step 2b: Explicit user tap -> runs live ForecastEngine on same draftId.
      final wifiFcSession = await orch.runDraftForecast(
        draftPlan: wifiDraftReply.draftAttachment!.plan,
        session: wifiSession,
        context: ctx,
      );
      final wifiReply = wifiFcSession.messages.last;
      expect(wifiReply.status, AssistantTurnStatus.answered);
      expect(wifiReply.forecastAttachment, isNotNull);
      expect(wifiReply.forecastAttachment!.plan.missionId, draftId);
      expect(
        wifiReply.forecastAttachment!.forecast.provenance,
        ProvenanceKind.modelEstimate,
      );
      expect(wifiReply.forecastAttachment!.forecast.reserveSocPct, 15);
      expect(wifiReply.text, isNot(contains('probability')));
      expect(gw.saveCalls, 0);

      // Step 3: Compare Wi-Fi vs 5G mobile data — 5G must drain strictly more.
      final fiveGChip = netPrompt.options.firstWhere(
        (c) => c.value == '5g_good',
      );
      final fiveGSessDraft = await orch.answerClarification(
        chip: fiveGChip,
        session: session,
        context: ctx,
      );
      final fiveGSession = await orch.runDraftForecast(
        draftPlan: fiveGSessDraft.messages.last.draftAttachment!.plan,
        session: fiveGSessDraft,
        context: ctx,
      );
      expect(
        fiveGSession.messages.last.forecastAttachment!.forecast.baseEndSoc,
        lessThan(wifiReply.forecastAttachment!.forecast.baseEndSoc),
      );
    },
  );

  test(
    'Stage 05 — Multiple app segments, ambiguous app mapping, impossible duration & charging clarifications preserve stable draftId',
    () async {
      final gw = _InMemoryToolGateway(snapshot: _makeSnap(soc: 80));
      final orch = AssistantOrchestrator(gateway: gw);
      final ctx = _ctx(snapshot: gw.snapshot);

      // Multi-activity prompt where "video call" is missing duration.
      var s1 = await orch.handleUserMessage(
        rawInput:
            'YouTube for two hours, Maps for 35 minutes, and then a video call; keep at least 15%',
        session: const AssistantSessionState(),
        context: ctx,
      );
      expect(s1.pendingDraft, isNotNull);
      final stableId = s1.pendingDraft!.draftId;
      expect(s1.pendingDraft!.segments.length, 3);
      expect(
        s1.pendingDraft!.segments[0].archetype,
        ActivityArchetype.streamingVideo,
      );
      expect(s1.pendingDraft!.segments[0].durationMin, 120);
      expect(
        s1.pendingDraft!.segments[1].archetype,
        ActivityArchetype.navigation,
      );
      expect(s1.pendingDraft!.segments[1].durationMin, 35);
      expect(
        s1.pendingDraft!.segments[2].archetype,
        ActivityArchetype.videoCall,
      );
      expect(s1.pendingDraft!.segments[2].needsDurationClarification, isTrue);

      // Answer duration chip (30 min), then network chip -> still same draftId!
      s1 = await orch.answerClarification(
        chip: s1.messages.last.pendingClarification!.options.first,
        session: s1,
        context: ctx,
      );
      expect(s1.pendingDraft!.draftId, stableId);
      expect(s1.messages.last.pendingClarification!.fieldKey, 'network');

      s1 = await orch.answerClarification(
        chip: s1.messages.last.pendingClarification!.options.first,
        session: s1,
        context: ctx,
      );
      expect(s1.messages.last.draftAttachment, isNotNull);
      expect(s1.messages.last.forecastAttachment, isNull);
      s1 = await orch.runDraftForecast(
        draftPlan: s1.messages.last.draftAttachment!.plan,
        session: s1,
        context: ctx,
      );
      expect(s1.messages.last.forecastAttachment!.plan.missionId, stableId);
      expect(
        s1.messages.last.forecastAttachment!.plan.segments
            .where((seg) => seg.taskType != MissionTaskType.standby)
            .length,
        3,
      );

      // Ambiguous unknown app ("Figma for 1 hour on Wi-Fi") asks archetype clarification.
      final sUnknown = await orch.handleUserMessage(
        rawInput: 'Figma for 1 hour on Wi-Fi',
        session: const AssistantSessionState(),
        context: ctx,
      );
      expect(
        sUnknown.messages.last.status,
        AssistantTurnStatus.awaitingClarification,
      );
      expect(
        sUnknown.messages.last.pendingClarification!.fieldKey,
        'archetype:0',
      );

      // Impossible duration (-10 minutes) refuses to fabricate a plan.
      final sNeg = await orch.handleUserMessage(
        rawInput: 'YouTube for -10 minutes',
        session: const AssistantSessionState(),
        context: ctx,
      );
      expect(
        sNeg.messages.last.status,
        AssistantTurnStatus.awaitingClarification,
      );
      expect(sNeg.messages.last.forecastAttachment, isNull);

      // Charging prompt clarifies unplug assumption rather than silently guessing.
      final sChg = await orch.handleUserMessage(
        rawInput: 'Play PUBG while charging for 1 hour on Wi-Fi',
        session: const AssistantSessionState(),
        context: ctx,
      );
      expect(
        sChg.messages.last.pendingClarification!.fieldKey,
        'charging_confirm',
      );
    },
  );

  test(
    'Stage 05 — Stale snapshot, unavailable SOC, and Simulated replay isolation',
    () async {
      // Stale snapshot (>30m) blocks numeric forecast cleanly.
      final staleSnap = _makeSnap(soc: 68, freshness: FreshnessState.stale);
      final staleGw = _InMemoryToolGateway(snapshot: staleSnap);
      final staleOrch = AssistantOrchestrator(gateway: staleGw);
      final staleRes = await staleOrch.handleUserMessage(
        rawInput: 'YouTube for 1 hour on Wi-Fi; keep 15%',
        session: const AssistantSessionState(),
        context: _ctx(snapshot: staleSnap),
      );
      expect(staleRes.messages.last.status, AssistantTurnStatus.blockedStale);
      expect(staleRes.messages.last.forecastAttachment, isNull);

      // Unavailable SOC blocks forecast cleanly without zero/50% fallback.
      final unavailSnap = _makeSnap(soc: null);
      final unavailGw = _InMemoryToolGateway(snapshot: unavailSnap);
      final unavailOrch = AssistantOrchestrator(gateway: unavailGw);
      final unavailRes = await unavailOrch.handleUserMessage(
        rawInput: 'YouTube for 1 hour on Wi-Fi; keep 15%',
        session: const AssistantSessionState(),
        context: _ctx(snapshot: unavailSnap),
      );
      expect(
        unavailRes.messages.last.status,
        AssistantTurnStatus.blockedUnavailable,
      );
      expect(unavailRes.messages.last.forecastAttachment, isNull);

      // Replay scenario keeps Simulated provenance and suggests switching to live phone.
      final repSnap = _makeSnap(
        soc: 55,
        source: TelemetrySource.replayScenario,
      );
      final repGw = _InMemoryToolGateway(snapshot: repSnap);
      final repOrch = AssistantOrchestrator(gateway: repGw);
      var repRes = await repOrch.handleUserMessage(
        rawInput: 'YouTube for 1 hour on Wi-Fi; keep 15%',
        session: const AssistantSessionState(),
        context: _ctx(snapshot: repSnap),
      );
      expect(repRes.messages.last.draftAttachment!.isReplay, isTrue);
      repRes = await repOrch.runDraftForecast(
        draftPlan: repRes.messages.last.draftAttachment!.plan,
        session: repRes,
        context: _ctx(snapshot: repSnap),
      );
      final att = repRes.messages.last.forecastAttachment!;
      expect(att.forecast.isSimulated, isTrue);
      expect(att.forecast.provenance, ProvenanceKind.simulated);
      expect(repRes.messages.last.replaySwitchSuggested, isTrue);
      expect(repRes.messages.last.text, contains('Simulated Replay'));
    },
  );

  test(
    'Stage 05 — Tool allowlist authorization, no silent save/Settings handoff, JSON tampering rejection, timeout fallback & ephemeral redaction',
    () async {
      final gw = _InMemoryToolGateway(snapshot: _makeSnap(soc: 60));

      // Reject forbidden tools and invalid arguments strictly.
      for (final forbidden in [
        'kill_background_apps',
        'run_sql',
        'exec_shell',
        'clear_all_data',
        'open_url',
        'grant_permission',
      ]) {
        expect(AssistantToolRegistry.isAllowlisted(forbidden), isFalse);
        final v = AssistantToolRegistry.validateCall(forbidden, {});
        expect(v.isValid, isFalse);
      }

      // Reject unconfirmed consequential calls right inside execute().
      final blockedPref = await AssistantToolRegistry.execute(
        gateway: gw,
        toolName: 'read_or_update_preference',
        args: {'operation': 'update', 'key': 'theme_mode', 'value': 'dark'},
        userConfirmed: false,
      );
      expect(blockedPref.ok, isFalse);
      expect(blockedPref.errorCode, 'CONFIRMATION_REQUIRED');
      expect(gw.prefs[AssistantPreferenceKey.themeMode], 'system');

      final blockedSettings = await AssistantToolRegistry.execute(
        gateway: gw,
        toolName: 'open_android_settings',
        args: {'target': 'BATTERY_SAVER'},
        userConfirmed: false,
      );
      expect(blockedSettings.ok, isFalse);
      expect(gw.settingsCalls, 0);

      // Invalid JSON & hallucinated forecast keys fail closed.
      const budget = AssistantBudgetConfig();
      expect(
        AssistantModelPlan.tryParseJson('{bad json', budget: budget),
        isNull,
      );
      expect(
        AssistantModelPlan.tryParseJson(
          '{"tool_calls":[{"tool":"run_sql","arguments":{}}]}',
          budget: budget,
        ),
        isNull,
      );
      expect(
        AssistantModelPlan.tryParseJson(
          '{"low_end_soc": 42, "reply": "fake"}',
          budget: budget,
        ),
        isNull,
      );

      // Orchestrator halts on Settings handoff & preference change until confirmed.
      final orch = AssistantOrchestrator(gateway: gw);
      final sHand = await orch.handleUserMessage(
        rawInput: 'Open Android Battery Saver settings',
        session: const AssistantSessionState(ephemeralNoSave: false),
        context: _ctx(snapshot: gw.snapshot),
      );
      expect(
        sHand.messages.last.status,
        AssistantTurnStatus.awaitingConfirmation,
      );
      expect(gw.settingsCalls, 0);

      final sHandDone = await orch.confirmPendingAction(
        session: sHand,
        context: _ctx(snapshot: gw.snapshot),
      );
      expect(gw.settingsCalls, 1);
      expect(gw.lastOpenedSettings, SettingsTarget.batterySaver);
      expect(sHandDone.messages.last.text, contains('not changed by Stay On'));
      // Check redacted audit log contains NO raw user chat string.
      expect(sHandDone.auditLog.last.redactedSummary, 'target=BATTERY_SAVER');

      // Ephemeral mode suppresses persistent auditLog growth & uses honest default themeMode.
      final sEphem = await orch.handleUserMessage(
        rawInput: 'Switch to dark mode',
        session: const AssistantSessionState(ephemeralNoSave: true),
        context: _ctx(snapshot: gw.snapshot),
      );
      expect(
        sEphem.messages.last.status,
        AssistantTurnStatus.awaitingConfirmation,
      );
      expect(sEphem.auditLog, isEmpty);

      // Reject leaves state untouched.
      final sRej = orch.rejectPendingAction(session: sEphem);
      expect(gw.prefs[AssistantPreferenceKey.themeMode], 'system');
      expect(sRej.pendingConfirmation, isNull);

      // Asking about chat history or ephemeral behavior returns truthful info without dead prefs.
      final sChatInfo = await orch.handleUserMessage(
        rawInput: 'Do not save chat history',
        session: const AssistantSessionState(ephemeralNoSave: true),
        context: _ctx(snapshot: gw.snapshot),
      );
      expect(sChatInfo.messages.last.text, contains('always ephemeral'));

      // Slow model provider times out and falls back to DeterministicRuleAssistantModel cleanly.
      final timeoutOrch = AssistantOrchestrator(
        gateway: gw,
        modelProvider: _BrokenTimeoutModelProvider(
          delay: const Duration(milliseconds: 250),
        ),
        budget: const AssistantBudgetConfig(
          modelTimeout: Duration(milliseconds: 40),
          maxRetries: 0,
        ),
      );
      final sFallback = await timeoutOrch.handleUserMessage(
        rawInput: 'What is my current battery level?',
        session: const AssistantSessionState(),
        context: _ctx(snapshot: gw.snapshot),
      );
      expect(sFallback.messages.last.usedFallback, isTrue);
      expect(sFallback.messages.last.status, AssistantTurnStatus.answered);
      expect(sFallback.messages.last.text, contains('Battery: 60%'));

      // Stop background apps question explains Android capability boundary honestly.
      final sStop = await orch.handleUserMessage(
        rawInput: 'Stop unwanted apps running in the background',
        session: const AssistantSessionState(),
        context: _ctx(snapshot: gw.snapshot),
      );
      expect(sStop.messages.last.text, contains('killBackgroundProcesses'));
    },
  );

  test(
    'Stage 05 — Riverpod AssistantController + BatteryTwinToolGateway integration across all 10 tools',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      final host = _FullHostDouble(_makeSnap(soc: 70));

      final container = ProviderContainer(
        overrides: [
          telemetryPortProvider.overrideWithValue(host),
          safeActionPortProvider.overrideWithValue(host),
          lifecyclePortProvider.overrideWithValue(host),
          evidenceExportPortProvider.overrideWithValue(host),
          notificationPortProvider.overrideWithValue(host),
          stayOnDatabaseProvider.overrideWith((_) async => null),
          preferencesStoreProvider.overrideWithValue(
            SharedPrefsStayOnStore(SharedPreferences.getInstance),
          ),
        ],
      );
      addTearDown(() {
        host.dispose();
        container.dispose();
      });

      // Ensure telemetry, settings, and alerts initialize before messaging.
      final batteryCtrl = container.read(
        batteryCenterControllerProvider.notifier,
      );
      container.read(settingsControllerProvider.notifier);
      final ctrl = container.read(assistantControllerProvider.notifier);
      final gw = container.read(assistantToolGatewayProvider);

      await batteryCtrl.initialize();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      await ctrl.sendMessage(
        'Watch YouTube for 2 hours on Wi-Fi and keep at least 15%',
      );
      final afterDraft = container.read(assistantControllerProvider);
      expect(afterDraft.messages.last.draftAttachment, isNotNull);
      expect(afterDraft.messages.last.forecastAttachment, isNull);
      await ctrl.runForecastForEditedPlan(
        afterDraft.messages.last.draftAttachment!.plan,
      );
      final afterFc = container.read(assistantControllerProvider);
      expect(afterFc.messages.last.forecastAttachment, isNotNull);
      expect(container.read(missionTwinControllerProvider).isSavedRun, isFalse);

      // Explicitly invoke other typed tools via gateway cleanly.
      final trend = await gw.getRecentBatteryTrend();
      expect(trend.ok, isTrue);

      final sim = await gw.comparePlanScenario(changeCode: 'cap_brightness');
      expect(sim.ok, isTrue);
      expect(sim.provenanceTags, contains(ProvenanceKind.simulated));

      final recs = await gw.getSafeRecommendations();
      expect(recs.ok, isTrue);

      final hist = await gw.readHistorySummary();
      expect(hist.ok, isTrue);

      // Confirm dark theme update through real SettingsController.
      await ctrl.sendMessage('Switch to dark mode');
      expect(
        container.read(assistantControllerProvider).pendingConfirmation,
        isNotNull,
      );
      await ctrl.confirmPendingAction();
      expect(container.read(settingsControllerProvider).themeMode.name, 'dark');

      // Confirm OS Settings handoff through real SafeActionPort.
      await ctrl.sendMessage('Open app battery usage settings');
      await ctrl.confirmPendingAction();
      expect(host.openedTargets, [SettingsTarget.batteryOptimization]);

      // Verify router instantiation & conversation clear.
      container.read(appRouterProvider);
      await gw.navigateTo(route: AssistantAllowedRoute.improve);
      ctrl.clearConversation();
      expect(container.read(assistantControllerProvider).messages, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    },
  );

  test(
    'Conversational copilot — present battery streaming, mobile use, 6h stretch goal, compound durations, and longevity query',
    () async {
      // 1. "Can I stream for two hours with the battery that I have presently?"
      final streamPresent = AssistantActivityParser.parse(
        'Can I stream for two hours with the battery that I have presently?',
      );
      expect(streamPresent.intentKind, ParsedIntentKind.activityPlanForecast);
      expect(streamPresent.items, hasLength(1));
      expect(
        streamPresent.items.first.archetype,
        ActivityArchetype.streamingVideo,
      );
      expect(streamPresent.items.first.durationMin, 120);

      // 2. "Can I use my mobile for another two hours?"
      final mobileUse = AssistantActivityParser.parse(
        'Can I use my mobile for another two hours?',
      );
      expect(mobileUse.intentKind, ParsedIntentKind.activityPlanForecast);
      expect(mobileUse.items, hasLength(1));
      expect(mobileUse.items.first.archetype, ActivityArchetype.socialFeed);
      expect(mobileUse.items.first.durationMin, 120);

      // 3. Compound duration across "and": "YouTube for 1 hour and 30 minutes on Wi-Fi"
      final compoundDur = AssistantActivityParser.parse(
        'YouTube for 1 hour and 30 minutes on Wi-Fi',
      );
      expect(compoundDur.intentKind, ParsedIntentKind.activityPlanForecast);
      expect(compoundDur.items, hasLength(1));
      expect(compoundDur.items.first.durationMin, 90);

      // 4. "Is there a way I can use my present battery for six hours?"
      final stretchParsed = AssistantActivityParser.parse(
        'Is there a way I can use my present battery for six hours?',
      );
      expect(stretchParsed.intentKind, ParsedIntentKind.batteryStretchGoal);
      expect(stretchParsed.horizonMin, 360);

      // 5. Stretch horizon > 24h stays blocked cleanly by 24h limit.
      final stretchTooLong = AssistantActivityParser.parse(
        'How can I stretch my battery for 48 hours?',
      );
      expect(stretchTooLong.intentKind, ParsedIntentKind.batteryStretchGoal);
      expect(stretchTooLong.impossibleDurationReason, isNotNull);

      // 6. Orchestrator runs end-to-end tool-grounded stretch & longevity answers.
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      final host = _FullHostDouble(_makeSnap(soc: 65));
      final container = ProviderContainer(
        overrides: [
          telemetryPortProvider.overrideWithValue(host),
          safeActionPortProvider.overrideWithValue(host),
          lifecyclePortProvider.overrideWithValue(host),
          evidenceExportPortProvider.overrideWithValue(host),
          notificationPortProvider.overrideWithValue(host),
          stayOnDatabaseProvider.overrideWith((_) async => null),
          preferencesStoreProvider.overrideWithValue(
            SharedPrefsStayOnStore(SharedPreferences.getInstance),
          ),
        ],
      );
      addTearDown(() {
        host.dispose();
        container.dispose();
      });

      final batteryCtrl = container.read(
        batteryCenterControllerProvider.notifier,
      );
      await batteryCtrl.initialize();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final ctrl = container.read(assistantControllerProvider.notifier);

      // End-to-end 6h stretch goal executes ForecastEngine + WhatIfSimulator + PolicyEngine.
      await ctrl.sendMessage(
        'Is there a way I can use my present battery for six hours?',
      );
      final afterStretch = container.read(assistantControllerProvider);
      expect(afterStretch.messages.last.forecastAttachment, isNotNull);
      expect(afterStretch.messages.last.text, contains('Measured now: 65%'));
      expect(afterStretch.messages.last.text, contains('Verdict:'));
      expect(
        afterStretch.messages.last.forecastAttachment!.plan.horizonMin,
        360,
      );

      // End-to-end longevity query returns live status + 1-tap chips, and tapping chip builds forecast draft.
      await ctrl.sendMessage('How long will my battery last?');
      final afterLon = container.read(assistantControllerProvider);
      expect(afterLon.messages.last.text, contains('65%'));
      expect(afterLon.messages.last.pendingClarification, isNotNull);
      final chip = afterLon.messages.last.pendingClarification!.options.first;
      await ctrl.selectClarificationChip(chip);
      final afterChip = container.read(assistantControllerProvider);
      expect(afterChip.messages.last.draftAttachment, isNotNull);
      expect(afterChip.messages.last.draftAttachment!.plan.horizonMin, 120);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    },
  );
}
