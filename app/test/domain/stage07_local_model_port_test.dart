import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/app/app.dart';
import 'package:stay_on/data/preferences/stay_on_preferences.dart';
import 'package:stay_on/domain/alerts/alert_models.dart';
import 'package:stay_on/domain/assistant/assistant_models.dart';
import 'package:stay_on/domain/assistant/assistant_orchestrator.dart';
import 'package:stay_on/domain/assistant/assistant_tool_registry.dart';
import 'package:stay_on/domain/assistant/local_language_model_provider.dart';
import 'package:stay_on/domain/models/calibration_profile.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/mission_plan.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/ports/evidence_export_port.dart';
import 'package:stay_on/domain/ports/local_language_model_port.dart';
import 'package:stay_on/domain/ports/notification_port.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/features/assistant/presentation/ask_stay_on_button.dart';
import 'package:stay_on/features/shell/application/app_services_provider.dart';
import 'package:stay_on/platform/android_local_model_adapter.dart';

TelemetrySnapshot _snap({
  int soc = 68,
  bool osSaver = false,
  ThermalSeverity thermal = ThermalSeverity.none,
}) {
  return TelemetrySnapshot.fromRawPlatform(
    snapshotId: 's07_$soc',
    sourceType: TelemetrySource.liveDevice,
    capturedAtEpochMs: DateTime.now().millisecondsSinceEpoch,
    elapsedRealtimeMs: 120000,
    freshnessState: FreshnessState.fresh,
    rawCapacityPct: soc,
    chargeState: ChargeState.discharging,
    plugSource: PlugSource.unplugged,
    rawVoltageMv: 3860,
    isOsPowerSaveMode: osSaver,
    thermalSeverity: thermal,
    networkTransport: NetTransport.wifi,
  );
}

AssistantContextSummary _contextSummary(TelemetrySnapshot snap) {
  final now = DateTime.now().millisecondsSinceEpoch;
  return AssistantContextSummary(
    currentRoute: '/',
    snapshot: snap,
    capabilities: DeviceCapabilityProfile.unprobed(),
    calibration: CalibrationProfile.initial(),
    trailingSamples: const [],
    activePlan: MissionPlan(
      missionId: 'm_s07_base',
      title: 'Test plan',
      isPreset: false,
      horizonMin: 60,
      reserveSocPct: 15,
      createdAtEpochMs: now,
      updatedAtEpochMs: now,
      segments: [
        MissionSegment(
          segmentId: 'seg_s07_0',
          missionId: 'm_s07_base',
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
    ),
    latestForecast: null,
    isStayOnSaverOn: false,
    themeModeName: 'light',
    reducedMotion: false,
    backgroundCheckInOptIn: false,
    assistantLocalModelOptIn: true,
    alertsEnabledCount: 0,
  );
}

class _FakeLocalLanguageModelPort implements LocalLanguageModelPort {
  _FakeLocalLanguageModelPort({required this.status});

  LocalModelStatus status;
  int prepareCalls = 0;
  int generateCalls = 0;
  int cancelCalls = 0;
  int releaseCalls = 0;
  int deleteCalls = 0;
  Future<String?> Function(String promptJson, Duration timeout)? onGenerate;

  @override
  Future<LocalModelStatus> getStatus() async => status;

  @override
  Future<LocalModelStatus> prepareIfEligible({required bool optedIn}) async {
    prepareCalls++;
    return status;
  }

  @override
  Future<String?> generateStructuredPlanJson({
    required String promptJson,
    required Duration timeout,
  }) async {
    generateCalls++;
    final handler = onGenerate;
    if (handler != null) {
      return handler(promptJson, timeout);
    }
    return null;
  }

  @override
  Future<void> cancelActive() async {
    cancelCalls++;
  }

  @override
  Future<void> releaseMemory() async {
    releaseCalls++;
  }

  @override
  Future<LocalModelStatus> deleteInstalledModel() async {
    deleteCalls++;
    status = status.copyWith(
      state: LocalModelAvailabilityState.notInstalled,
      modelIdentifier: 'None installed',
      storageBytes: 0,
      clearLastError: true,
    );
    return status;
  }
}

class _NoopToolGateway implements AssistantToolGateway {
  int statusCalls = 0;

  @override
  Future<AssistantToolExecutionResult> getLiveBatteryState() async {
    statusCalls++;
    return const AssistantToolExecutionResult(
      toolName: 'get_live_battery_state',
      ok: true,
      summary: 'Battery is at 68% offline.',
      payload: {'soc_pct': 68},
    );
  }

  @override
  Future<AssistantToolExecutionResult> getRecentBatteryTrend() async =>
      const AssistantToolExecutionResult(
        toolName: 'get_recent_battery_trend',
        ok: true,
        summary: 'Recent battery trend checked.',
        payload: {},
      );

  @override
  Future<AssistantToolExecutionResult> draftActivityPlan({
    required String draftId,
    required String title,
    required List<Map<String, Object?>> segments,
    required int reserveSocPct,
    int? horizonMin,
    required bool saveToDatabase,
  }) async => const AssistantToolExecutionResult(
    toolName: 'draft_activity_plan',
    ok: true,
    summary: 'Drafted.',
    payload: {},
  );

  @override
  Future<AssistantToolExecutionResult> runBatteryForecast({
    MissionPlan? overridePlan,
  }) async => const AssistantToolExecutionResult(
    toolName: 'run_battery_forecast',
    ok: true,
    summary: 'Forecast ran.',
    payload: {},
  );

  @override
  Future<AssistantToolExecutionResult> comparePlanScenario({
    required String changeCode,
    MissionPlan? overridePlan,
  }) async => const AssistantToolExecutionResult(
    toolName: 'compare_plan_scenario',
    ok: true,
    summary: 'Scenario compared.',
    payload: {},
  );

  @override
  Future<AssistantToolExecutionResult> getSafeRecommendations({
    MissionPlan? overridePlan,
  }) async => const AssistantToolExecutionResult(
    toolName: 'get_safe_recommendations',
    ok: true,
    summary: 'Recommended Stay On Saver.',
    payload: {},
  );

  @override
  Future<AssistantToolExecutionResult> navigateTo({
    required AssistantAllowedRoute route,
  }) async => const AssistantToolExecutionResult(
    toolName: 'navigate_to',
    ok: true,
    summary: 'Navigated.',
    payload: {},
  );

  @override
  Future<AssistantToolExecutionResult> openAndroidSettings({
    required SettingsTarget target,
  }) async => AssistantToolExecutionResult(
    toolName: 'open_android_settings',
    ok: true,
    summary: 'Opened ${target.channelValue}',
    payload: {},
  );

  @override
  Future<AssistantToolExecutionResult> readHistorySummary() async =>
      const AssistantToolExecutionResult(
        toolName: 'read_history_summary',
        ok: true,
        summary: 'History summary ready.',
        payload: {},
      );

  @override
  Future<AssistantToolExecutionResult> readOrUpdatePreference({
    required AssistantPreferenceKey key,
    required bool isUpdate,
    Object? value,
  }) async => const AssistantToolExecutionResult(
    toolName: 'read_or_update_preference',
    ok: true,
    summary: 'Preference read.',
    payload: {},
  );
}

class _Stage07FakeHost
    implements
        TelemetryPort,
        SafeActionPort,
        LifecyclePort,
        EvidenceExportPort,
        NotificationPort {
  _Stage07FakeHost({required this.snapshot});

  TelemetrySnapshot snapshot;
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
  ) async =>
      const ActionExecutionResult(status: ActionExecutionStatus.settingsOpened);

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
    fileName: 'stayon_test.json',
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
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Stage 07 — Local model port & availability states', () {
    test(
      'Maps all 5 availability states and formats storage bytes cleanly',
      () {
        expect(LocalModelAvailabilityState.values.length, 5);
        for (final state in LocalModelAvailabilityState.values) {
          expect(LocalModelAvailabilityState.fromCode(state.code), state);
        }
        expect(
          LocalModelAvailabilityState.fromCode('UNKNOWN_VALUE'),
          LocalModelAvailabilityState.notInstalled,
        );
        expect(LocalModelStatus.notBundledFallback.formattedStorage, '0 MB');
        const loaded = LocalModelStatus(
          state: LocalModelAvailabilityState.ready,
          runtimeVersion: 'litertlm-android 0.9.0',
          modelIdentifier: 'gemma-3-1b-it-int4.litertlm',
          storageBytes: 600 * 1024 * 1024,
          supportedAbiArm64: true,
          totalRamMb: 8192,
        );
        expect(loaded.formattedStorage, '600.0 MB');
      },
    );

    test(
      'AndroidLocalModelAdapter decodes MethodChannel responses and MissingPluginException',
      () async {
        const channel = MethodChannel('dev.batterytwin/local_model_test');
        final log = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              log.add(call.method);
              return switch (call.method) {
                'getStatus' => <String, Object?>{
                  'state': 'UNSUPPORTED',
                  'runtimeVersion': 'None bundled (deterministic fallback)',
                  'modelIdentifier': 'None installed',
                  'storageBytes': 0,
                  'supportedAbiArm64': false,
                  'totalRamMb': 2048,
                  'lastError': 'Requires an arm64-v8a Android phone.',
                },
                'prepareIfEligible' => <String, Object?>{
                  'state': 'NOT_INSTALLED',
                  'storageBytes': 5242880,
                  'supportedAbiArm64': true,
                  'totalRamMb': 8192,
                  'lastError': 'No .litertlm artifact installed.',
                },
                'deleteInstalledModel' => <String, Object?>{
                  'state': 'NOT_INSTALLED',
                  'storageBytes': 0,
                  'supportedAbiArm64': true,
                  'totalRamMb': 8192,
                },
                'generateStructuredPlanJson' => null,
                'cancelActive' || 'releaseMemory' => null,
                _ => null,
              };
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        final adapter = AndroidLocalModelAdapter(channel: channel);
        final status = await adapter.getStatus();
        expect(status.state, LocalModelAvailabilityState.unsupportedOnPhone);
        expect(status.supportedAbiArm64, isFalse);
        expect(status.totalRamMb, 2048);

        final prepared = await adapter.prepareIfEligible(optedIn: true);
        expect(prepared.state, LocalModelAvailabilityState.notInstalled);
        expect(prepared.formattedStorage, '5.0 MB');

        final deleted = await adapter.deleteInstalledModel();
        expect(deleted.storageBytes, 0);

        expect(
          await adapter.generateStructuredPlanJson(
            promptJson: '{}',
            timeout: const Duration(milliseconds: 200),
          ),
          isNull,
        );
        await adapter.cancelActive();
        await adapter.releaseMemory();
        expect(log, [
          'getStatus',
          'prepareIfEligible',
          'deleteInstalledModel',
          'generateStructuredPlanJson',
          'cancelActive',
          'releaseMemory',
        ]);

        const missingChannel = MethodChannel(
          'dev.batterytwin/local_model_missing',
        );
        final missingAdapter = AndroidLocalModelAdapter(
          channel: missingChannel,
        );
        final missingStatus = await missingAdapter.getStatus();
        expect(missingStatus, LocalModelStatus.notBundledFallback);
      },
    );
  });

  group('Stage 07 — Guardrails, fallback safety, and cancellation', () {
    test(
      'Low battery <= 15%, OS Power Save, and moderate+ heat skip local LLM unless overridden',
      () {
        expect(
          LocalModelGuardrailEvaluator.evaluateSkipReason(
            snapshot: _snap(soc: 15),
            allowLowBatteryOverride: false,
          ),
          contains('15%'),
        );
        expect(
          LocalModelGuardrailEvaluator.evaluateSkipReason(
            snapshot: _snap(soc: 16),
            allowLowBatteryOverride: false,
          ),
          isNull,
        );
        expect(
          LocalModelGuardrailEvaluator.evaluateSkipReason(
            snapshot: _snap(soc: 80, osSaver: true),
            allowLowBatteryOverride: false,
          ),
          contains('Battery Saver'),
        );
        expect(
          LocalModelGuardrailEvaluator.evaluateSkipReason(
            snapshot: _snap(soc: 80, thermal: ThermalSeverity.moderate),
            allowLowBatteryOverride: false,
          ),
          contains('moderate thermal'),
        );
        expect(
          LocalModelGuardrailEvaluator.evaluateSkipReason(
            snapshot: _snap(
              soc: 10,
              osSaver: true,
              thermal: ThermalSeverity.severe,
            ),
            allowLowBatteryOverride: true,
          ),
          isNull,
        );
      },
    );

    test(
      'Opt-out never loads model; guardrail skip and bad JSON fall back deterministically without losing draft',
      () async {
        final port = _FakeLocalLanguageModelPort(
          status: const LocalModelStatus(
            state: LocalModelAvailabilityState.ready,
            runtimeVersion: 'litertlm-android test',
            modelIdentifier: 'gemma-test.litertlm',
            supportedAbiArm64: true,
            totalRamMb: 8192,
          ),
        );
        bool optedIn = false;
        bool overrideLowBat = false;
        final provider = PortBackedLocalAssistantModel(
          port: port,
          isOptedIn: () => optedIn,
          allowLowBatteryOverride: () => overrideLowBat,
        );

        final gateway = _NoopToolGateway();
        final orchestrator = AssistantOrchestrator(
          gateway: gateway,
          modelProvider: provider,
          budget: const AssistantBudgetConfig(
            modelTimeout: Duration(milliseconds: 120),
            maxRetries: 0,
          ),
        );

        // 1. Opt-out -> instant deterministic fallback, zero prepare/generate calls.
        final s1 = await orchestrator.handleUserMessage(
          rawInput: 'What is my battery status?',
          session: const AssistantSessionState(),
          context: _contextSummary(_snap(soc: 70)),
        );
        expect(port.prepareCalls, 0);
        expect(port.generateCalls, 0);
        expect(gateway.statusCalls, 1);
        expect(s1.messages.last.text, contains('68%'));

        // 2. Opt-in ON + low battery (12%) -> guardrail skips prepare/generate and uses deterministic fallback.
        optedIn = true;
        final s2 = await orchestrator.handleUserMessage(
          rawInput: 'What is my battery status?',
          session: const AssistantSessionState(),
          context: _contextSummary(_snap(soc: 12)),
        );
        expect(port.prepareCalls, 0);
        expect(port.generateCalls, 0);
        expect(gateway.statusCalls, 2);
        expect(s2.messages.last.usedFallback, isTrue);

        // 3. Opt-in ON + healthy battery + model outputs invalid/hallucinated tool JSON -> deterministic fallback keeps session intact.
        port.onGenerate = (_, _) async =>
            '{"tool_calls":[{"tool":"wipe_other_apps","arguments":{}}]}';
        const preservedDraft = AssistantPendingDraftState(
          draftId: 'draft_keep',
          title: 'Keep reserve draft',
          segments: [],
          reserveSocPct: 20,
          unresolvedClarifications: [],
        );
        final s3 = await orchestrator.handleUserMessage(
          rawInput: 'What is my battery status?',
          session: const AssistantSessionState(pendingDraft: preservedDraft),
          context: _contextSummary(_snap(soc: 75)),
        );
        expect(port.prepareCalls, 1);
        expect(port.generateCalls, 1);
        expect(gateway.statusCalls, 3);
        expect(s3.pendingDraft?.reserveSocPct, 20);
        expect(s3.messages.last.usedFallback, isTrue);

        // 4. Timeout triggers port.cancelActive() and falls back cleanly.
        port.onGenerate = (_, _) async {
          await Future<void>.delayed(const Duration(milliseconds: 800));
          return '{"tool_calls":[{"tool":"get_live_battery_state","arguments":{}}]}';
        };
        final s4 = await orchestrator.handleUserMessage(
          rawInput: 'What is my battery status?',
          session: const AssistantSessionState(),
          context: _contextSummary(_snap(soc: 75)),
        );
        expect(port.cancelCalls, greaterThanOrEqualTo(1));
        expect(gateway.statusCalls, 4);
        expect(s4.messages.last.usedFallback, isTrue);

        // 5. Model Ready + valid schema executes the allowlisted tool cleanly without fallback.
        port.onGenerate = (_, _) async =>
            '{"tool_calls":[{"tool":"get_live_battery_state","arguments":{}}]}';
        final s5 = await orchestrator.handleUserMessage(
          rawInput: 'Anything live right now?',
          session: const AssistantSessionState(),
          context: _contextSummary(_snap(soc: 75)),
        );
        expect(gateway.statusCalls, 5);
        expect(s5.messages.last.usedFallback, isFalse);
      },
    );
  });

  group('Stage 07 — Settings UI, delete model action, and unload on dismiss', () {
    testWidgets(
      'Settings surfaces honest missing-model status + deletes model files; closing assistant unloads/cancels model',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        SharedPreferences.setMockInitialValues({});
        final fakeHost = _Stage07FakeHost(snapshot: _snap(soc: 64));
        final fakePort = _FakeLocalLanguageModelPort(
          status: const LocalModelStatus(
            state: LocalModelAvailabilityState.notInstalled,
            runtimeVersion: 'None bundled (deterministic fallback)',
            modelIdentifier: 'None installed',
            storageBytes: 42 * 1024 * 1024,
            supportedAbiArm64: true,
            totalRamMb: 8192,
          ),
        );
        addTearDown(fakeHost.dispose);

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: ProviderScope(
              overrides: [
                telemetryPortProvider.overrideWithValue(fakeHost),
                safeActionPortProvider.overrideWithValue(fakeHost),
                lifecyclePortProvider.overrideWithValue(fakeHost),
                evidenceExportPortProvider.overrideWithValue(fakeHost),
                notificationPortProvider.overrideWithValue(fakeHost),
                localLanguageModelPortProvider.overrideWithValue(fakePort),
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

        // Navigate to Settings and inspect Section 4 honest status + model delete.
        await tester.tap(find.byTooltip('Settings').first);
        await tester.pumpAndSettle();

        final deleteFinder = find.text('Delete installed model files');
        await tester.scrollUntilVisible(
          deleteFinder,
          260,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining(
            'Offline assistant · language model not installed',
          ),
          findsOneWidget,
        );
        expect(find.text('Not installed'), findsOneWidget);
        expect(
          find.text('Use low-battery & thermal guardrail'),
          findsOneWidget,
        );

        await tester.tap(deleteFinder);
        await tester.pumpAndSettle();
        expect(fakePort.deleteCalls, 1);

        // Open Ask Stay On sheet and then dismiss it -> verify cancelActive + releaseMemory called.
        await tester.tap(find.byType(AskStayOnButton).first);
        await tester.pumpAndSettle();
        expect(
          find.text('Ask about your battery or upcoming activities'),
          findsOneWidget,
        );

        await tester.tap(find.byTooltip('Close assistant'));
        await tester.pumpAndSettle();
        expect(fakePort.cancelCalls, greaterThanOrEqualTo(1));
        expect(fakePort.releaseCalls, greaterThanOrEqualTo(1));
      },
    );

    test(
      'Build config has no unpinned latest Maven runtime or release localhost endpoints',
      () {
        final gradle = File('android/app/build.gradle.kts').readAsStringSync();
        expect(gradle.contains('litertlm'), isFalse);
        expect(gradle.contains('latest.release'), isFalse);
        final pluginKt = File(
          'android/app/src/main/kotlin/dev/stayon/stay_on/BatteryTwinPlatformPlugin.kt',
        ).readAsStringSync();
        expect(pluginKt.contains('localhost'), isFalse);
        expect(pluginKt.contains('127.0.0.1'), isFalse);
      },
    );
  });
}
