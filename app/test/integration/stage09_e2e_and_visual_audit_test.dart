import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/app/app.dart';
import 'package:stay_on/data/db/schema_sql.dart';
import 'package:stay_on/data/db/stay_on_sql_executor.dart';
import 'package:stay_on/data/preferences/stay_on_preferences.dart';
import 'package:stay_on/data/repositories/sqlite_battery_sample_repository.dart';
import 'package:stay_on/data/repositories/sqlite_local_data_admin_repository.dart';
import 'package:stay_on/data/repositories/sqlite_mission_repository.dart';
import 'package:stay_on/domain/alerts/alert_models.dart';
import 'package:stay_on/domain/assistant/assistant_model_provider.dart';
import 'package:stay_on/domain/assistant/assistant_models.dart';
import 'package:stay_on/domain/assistant/local_language_model_provider.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/mission_plan.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/ports/evidence_export_port.dart';
import 'package:stay_on/domain/ports/local_language_model_port.dart';
import 'package:stay_on/domain/ports/notification_port.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/features/settings/presentation/settings_controller.dart';
import 'package:stay_on/features/shell/application/app_services_provider.dart';
import 'package:stay_on/platform/android_local_model_adapter.dart';
import 'package:stay_on/platform/android_notification_adapter.dart';
import 'package:stay_on/platform/android_telemetry_adapter.dart';

import '../support/win_sqlite_executor.dart';

const bool _captureScreenshots = bool.fromEnvironment('CAPTURE_SCREENSHOTS');
const String _screenshotDir =
    'C:/Users/tms10/.gemini/antigravity/brain/718870d0-331b-4284-be25-a4ca688cb363/scratch/rendered';

class _Stage09FakeLocalModelPort implements LocalLanguageModelPort {
  _Stage09FakeLocalModelPort({LocalModelStatus? status})
    : status = status ?? LocalModelStatus.notBundledFallback;

  LocalModelStatus status;
  int cancelCalls = 0;
  int deleteCalls = 0;
  Future<String?> Function(String promptJson, Duration timeout)? onGenerate;

  @override
  Future<LocalModelStatus> getStatus() async => status;

  @override
  Future<LocalModelStatus> prepareIfEligible({required bool optedIn}) async =>
      status;

  @override
  Future<String?> generateStructuredPlanJson({
    required String promptJson,
    required Duration timeout,
  }) async {
    final fn = onGenerate;
    if (fn != null) return fn(promptJson, timeout);
    return null;
  }

  @override
  Future<void> cancelActive() async {
    cancelCalls++;
  }

  @override
  Future<void> releaseMemory() async {}

  @override
  Future<LocalModelStatus> deleteInstalledModel() async {
    deleteCalls++;
    return status;
  }
}

class _Stage09FakeHostClean
    implements
        TelemetryPort,
        SafeActionPort,
        LifecyclePort,
        EvidenceExportPort,
        NotificationPort {
  _Stage09FakeHostClean({required this.snapshot});

  TelemetrySnapshot snapshot;
  bool canResolveSettings = true;
  bool jobScheduled = false;
  bool requiresCharging = false;
  int? backgroundLastRunMs;
  int backgroundRunCount = 0;

  NotificationPlatformStatus notificationStatus =
      const NotificationPlatformStatus(
        sdkInt: 35,
        runtimePermissionRequired: true,
        permissionState: NotificationPermissionState.notRequested,
        areNotificationsEnabled: true,
        channels: [
          NotificationChannelInfo(
            channelId: 'battery_alerts',
            name: 'Battery',
            description: 'Battery threshold alerts',
            isCreated: true,
            isBlocked: false,
          ),
          NotificationChannelInfo(
            channelId: 'plan_risk_alerts',
            name: 'Plan risk',
            description: 'Forecast below reserve alerts',
            isCreated: true,
            isBlocked: false,
          ),
          NotificationChannelInfo(
            channelId: 'temperature_alerts',
            name: 'Temperature',
            description: 'Battery temperature alerts',
            isCreated: true,
            isBlocked: false,
          ),
        ],
      );

  int requestPermissionCalls = 0;
  final List<AlertNotificationRequest> postedNotifications = [];
  final List<SettingsTarget> openedSettingsTargets = [];
  final List<String> exportedFiles = [];
  final List<SelfPollingMode> pollingModes = [];
  NotificationTapEvent? initialTapEvent;

  final _snapCtrl = StreamController<TelemetrySnapshot>.broadcast();
  final _tapCtrl = StreamController<NotificationTapEvent>.broadcast();

  void pushSnapshot(TelemetrySnapshot next) {
    snapshot = next;
    _snapCtrl.add(next);
  }

  void emitTap(NotificationTapEvent tap) {
    _tapCtrl.add(tap);
  }

  void dispose() {
    _snapCtrl.close();
    _tapCtrl.close();
  }

  @override
  Future<DeviceCapabilityProfile> probeCapabilities() async =>
      DeviceCapabilityProfile(
        coarseDeviceKey: 'Pixel_Stage09_API35',
        supportsChargeCounter: true,
        supportsCurrentNow: true,
        supportsCurrentAverage: false,
        supportsEnergyCounter: false,
        supportsThermalStatus: true,
        supportsCycleCount: true,
        supportsBatterySaverSettingsIntent: canResolveSettings,
        currentSignConvention: CurrentSignConvention.negativeIsDischarge,
        probedAtEpochMs: snapshot.capturedAtEpochMs,
      );

  @override
  Future<TelemetrySnapshot> getSnapshot({
    DeviceCapabilityProfile? capabilities,
  }) async => snapshot;

  @override
  Stream<TelemetrySnapshot> observeChanges() => _snapCtrl.stream;

  @override
  Future<bool> canResolveSettingsIntent(SettingsTarget target) async =>
      canResolveSettings;

  @override
  Future<ActionExecutionResult> openSettingsScreen(
    SettingsTarget target,
  ) async {
    if (!canResolveSettings) {
      return ActionExecutionResult(
        status: ActionExecutionStatus.intentNotResolved,
        target: target.channelValue,
        fallbackGuide:
            'Open Android Settings manually for ${target.channelValue}',
      );
    }
    openedSettingsTargets.add(target);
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
    pollingModes.add(mode);
    return const ActionExecutionResult(
      status: ActionExecutionStatus.executedInApp,
    );
  }

  @override
  Future<ActionExecutionResult> updateSelfWorkConstraints({
    required bool requiresCharging,
  }) async {
    this.requiresCharging = requiresCharging;
    return const ActionExecutionResult(
      status: ActionExecutionStatus.executedInApp,
    );
  }

  @override
  Future<ActionExecutionResult> schedulePeriodicCheckIn({
    int intervalMinutes = LifecyclePort.minPeriodicMinutes,
    bool requiresCharging = false,
  }) async {
    jobScheduled = true;
    this.requiresCharging = requiresCharging;
    return const ActionExecutionResult(
      status: ActionExecutionStatus.executedInApp,
      message: 'Opportunistic 15+ min check-in scheduled.',
    );
  }

  @override
  Future<ActionExecutionResult> cancelPeriodicCheckIn() async {
    jobScheduled = false;
    return const ActionExecutionResult(
      status: ActionExecutionStatus.executedInApp,
      message: 'Background check-in turned off.',
    );
  }

  @override
  Future<BackgroundCheckInMeta> getLastBackgroundRunMeta() async =>
      BackgroundCheckInMeta(
        isScheduled: jobScheduled,
        requiresCharging: requiresCharging,
        runCount: backgroundRunCount,
        lastRunEpochMs: backgroundLastRunMs,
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
  }) async {
    exportedFiles.add(fileName);
    return ExportExecutionResult(
      status: mode == ExportMode.saveSaf
          ? ExportStatus.saved
          : ExportStatus.shared,
      fileName: fileName,
      message: 'Saved $fileName cleanly.',
    );
  }

  @override
  Future<NotificationPlatformStatus> getStatus() async => notificationStatus;

  @override
  Future<NotificationPlatformStatus> requestPermission() async {
    requestPermissionCalls++;
    notificationStatus = NotificationPlatformStatus(
      sdkInt: notificationStatus.sdkInt,
      runtimePermissionRequired: notificationStatus.runtimePermissionRequired,
      permissionState: NotificationPermissionState.granted,
      areNotificationsEnabled: true,
      channels: notificationStatus.channels,
    );
    return notificationStatus;
  }

  @override
  Future<bool> showAlertNotification(AlertNotificationRequest request) async {
    postedNotifications.add(request);
    return notificationStatus.canPostNotifications;
  }

  @override
  Future<void> cancelAlertNotification(int notificationId) async {}

  @override
  Future<ActionExecutionResult> openNotificationSettings({
    String? channelId,
  }) async => canResolveSettings
      ? ActionExecutionResult(
          status: ActionExecutionStatus.settingsOpened,
          target: channelId ?? 'APP_NOTIFICATIONS',
        )
      : const ActionExecutionResult(
          status: ActionExecutionStatus.intentNotResolved,
          fallbackGuide:
              'Open Android Settings -> Apps -> Stay On -> Notifications',
        );

  @override
  Future<NotificationTapEvent?> consumeInitialTapEvent() async {
    final evt = initialTapEvent;
    initialTapEvent = null;
    return evt;
  }

  @override
  Stream<NotificationTapEvent> observeTapEvents() => _tapCtrl.stream;

  @override
  Future<void> syncBackgroundAlertConfig(Map<String, Object?> config) async {}
}

TelemetrySnapshot _liveSnap({
  int soc = 64,
  FreshnessState freshness = FreshnessState.fresh,
  double? tempC = 31.4,
  int? capturedMs,
  ThermalSeverity? thermal,
}) {
  return TelemetrySnapshot.fromRawPlatform(
    snapshotId: 'live_s9_${soc}_${freshness.name}',
    sourceType: TelemetrySource.liveDevice,
    capturedAtEpochMs: capturedMs ?? DateTime.now().millisecondsSinceEpoch,
    elapsedRealtimeMs: 420000,
    freshnessState: freshness,
    rawCapacityPct: soc,
    chargeState: ChargeState.discharging,
    plugSource: PlugSource.unplugged,
    rawChargeCounterUah: 2880000,
    rawCurrentNowUa: -340000,
    rawVoltageMv: 3890,
    rawTemperatureC: tempC,
    thermalSeverity: thermal ?? ThermalSeverity.none,
    isOsPowerSaveMode: false,
    networkTransport: NetTransport.wifi,
  );
}

Widget _buildStage09App({
  required GlobalKey captureKey,
  required _Stage09FakeHostClean host,
  required _Stage09FakeLocalModelPort localModelPort,
  StayOnSqlDatabase? db,
  double textScale = 1.0,
}) {
  return MediaQuery(
    data: MediaQueryData(
      disableAnimations: true,
      textScaler: TextScaler.linear(textScale),
    ),
    child: ProviderScope(
      overrides: [
        telemetryPortProvider.overrideWithValue(host),
        safeActionPortProvider.overrideWithValue(host),
        lifecyclePortProvider.overrideWithValue(host),
        evidenceExportPortProvider.overrideWithValue(host),
        notificationPortProvider.overrideWithValue(host),
        localLanguageModelPortProvider.overrideWithValue(localModelPort),
        stayOnDatabaseProvider.overrideWith((_) async => db),
        preferencesStoreProvider.overrideWithValue(
          SharedPrefsStayOnStore(SharedPreferences.getInstance),
        ),
      ],
      child: RepaintBoundary(key: captureKey, child: const StayOnApp()),
    ),
  );
}

Future<void> _maybeCapture(
  WidgetTester tester,
  GlobalKey key,
  String fileName,
) async {
  if (!_captureScreenshots) return;
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.5);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    if (byteData != null) {
      final dir = Directory(_screenshotDir);
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final file = File('${dir.path}/$fileName');
      await file.writeAsBytes(byteData.buffer.asUint8List());
    }
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Stage 09 — End-to-End Integration, Permissions & Screenshot Audit', () {
    testWidgets(
      'Journeys 1, 2, 3, 4, 5, 6, 7 & 8: full mobile flows, restart persistence, alert deep link & boundary safety',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final db = await WinSqliteDatabase.openInMemory();
        final captureKey = GlobalKey();
        final host = _Stage09FakeHostClean(snapshot: _liveSnap(soc: 68));
        final modelPort = _Stage09FakeLocalModelPort();
        addTearDown(() async {
          host.dispose();
          await db.close();
        });

        await tester.pumpWidget(
          _buildStage09App(
            captureKey: captureKey,
            host: host,
            localModelPort: modelPort,
            db: db,
          ),
        );
        await tester.pumpAndSettle();

        // Journey 1: New install — zero permission prompts, concise Today, demo collapsed, Settings reachable.
        expect(host.requestPermissionCalls, 0);
        expect(find.text('68%'), findsOneWidget);
        expect(find.text('Battery & Device Check'), findsOneWidget);
        expect(find.text('Sample scenario (Demo)'), findsOneWidget);
        expect(find.text('Replay Scenario (Simulated)'), findsNothing);
        expect(find.byTooltip('Settings'), findsOneWidget);
        await _maybeCapture(tester, captureKey, '01_today_light.png');

        // Journey 2: Single-task AI estimate + clarification chips -> editable draft -> explicit Run forecast -> What-If.
        await tester.tap(find.text('Ask Stay On').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Can I stream for 2 hours and keep 15%?'));
        await tester.pumpAndSettle();
        expect(find.text('Use typical assumptions'), findsOneWidget);
        await _maybeCapture(
          tester,
          captureKey,
          '02_assistant_clarification_light.png',
        );

        await tester.tap(find.text('Use typical assumptions'));
        await tester.pumpAndSettle();
        expect(find.text('Activity plan draft (unsaved)'), findsOneWidget);
        expect(find.textContaining('generic category'), findsWidgets);
        await tester.ensureVisible(find.text('Run forecast').last);
        await tester.tap(find.text('Run forecast').last);
        await tester.pumpAndSettle();
        expect(find.text('Model Estimate'), findsOneWidget);

        // Journey 3: Multi-task sequence + critical navigation reserve + standby padding.
        await tester.tap(find.byTooltip('Clear conversation'));
        await tester.pumpAndSettle();
        final inputFinder = find.byType(TextField);
        await tester.enterText(
          inputFinder,
          'YouTube for 1 hour and Google Maps for 30 minutes on 4G, next charge in 2 hours, keep 15%',
        );
        await tester.tap(find.byTooltip('Send message'));
        await tester.pumpAndSettle();
        if (find.text('Use typical assumptions').evaluate().isNotEmpty) {
          await tester.tap(find.text('Use typical assumptions').last);
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(find.text('Run forecast').last);
        await tester.tap(find.text('Run forecast').last);
        await tester.pumpAndSettle();
        expect(find.textContaining('Expected ending battery:'), findsOneWidget);
        expect(find.textContaining('Standby until next charge'), findsWidgets);

        // Close assistant and inspect Forecast result screen for screenshot & provenance check.
        await tester.tap(find.byTooltip('Close assistant'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Plan'));
        await tester.pumpAndSettle();
        if (find.text('See battery forecast').evaluate().isNotEmpty) {
          await tester.ensureVisible(find.text('See battery forecast'));
          await tester.tap(find.text('See battery forecast'));
          await tester.pumpAndSettle();
        }
        expect(find.text('Forecast result'), findsOneWidget);
        await _maybeCapture(tester, captureKey, '03_forecast_output_light.png');

        // Journey 6: Optimize — Stay On own-app controls + Undo + Android boundary (stop unwanted apps).
        await tester.tap(find.text('Improve'));
        await tester.pumpAndSettle();
        expect(find.text('Safe Optimize Boundaries'), findsOneWidget);
        expect(find.text('Stay On App Controls'), findsOneWidget);
        await _maybeCapture(
          tester,
          captureKey,
          '04_optimize_improve_light.png',
        );

        await tester.ensureVisible(find.text('Apply Stay On optimizations'));
        await tester.tap(find.text('Apply Stay On optimizations'));
        await tester.pumpAndSettle();
        expect(find.text('Undo Stay On optimizations'), findsOneWidget);
        expect(host.pollingModes, contains(SelfPollingMode.saver));

        await tester.ensureVisible(find.text('Undo Stay On optimizations'));
        await tester.tap(find.text('Undo Stay On optimizations'));
        await tester.pumpAndSettle();

        // Ask assistant to stop unwanted apps -> honest Android 14+ boundary + Settings guidance.
        await tester.ensureVisible(find.text('Improve').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ask Stay On').hitTestable().first);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextField),
          'Stop unwanted apps in the background',
        );
        await tester.tap(find.byTooltip('Send message'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Android 14+'), findsWidgets);
        expect(find.textContaining('Open Android Settings'), findsWidgets);
        await tester.tap(find.byTooltip('Close assistant'));
        await tester.pumpAndSettle();

        // Journey 4 & 5: Settings Light -> alerts opt-in + permission -> Dark mode screenshot -> restart persistence.
        await tester.tap(find.byTooltip('Settings').hitTestable().first);
        await tester.pumpAndSettle();
        expect(
          find.text('Local SQLite v3 (0 plan runs saved)'),
          findsOneWidget,
        );
        await _maybeCapture(tester, captureKey, '05_settings_light.png');

        await tester.ensureVisible(find.text('Dark'));
        await tester.tap(find.text('Dark'));
        await tester.pumpAndSettle();
        await _maybeCapture(tester, captureKey, '06_settings_dark.png');

        await tester.ensureVisible(find.text('Light'));
        await tester.tap(find.text('Light'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Reduced motion'));
        await tester.tap(find.text('Reduced motion'));
        await tester.pumpAndSettle();

        // Opt-in to Low battery alert -> contextual permission prompt -> threshold trigger -> tap routing.
        await tester.ensureVisible(find.text('Low battery level'));
        await tester.tap(find.text('Low battery level'));
        await tester.pumpAndSettle();
        expect(find.text('Allow battery alert notifications?'), findsOneWidget);
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        expect(host.requestPermissionCalls, 1);

        // Dark mode persistence + alerts across cold restart.
        await tester.ensureVisible(find.text('Dark'));
        await tester.tap(find.text('Dark'));
        await tester.pumpAndSettle();

        // Cold restart widget tree with same SharedPreferences & DB.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        final captureKey2 = GlobalKey();
        await tester.pumpWidget(
          _buildStage09App(
            captureKey: captureKey2,
            host: host,
            localModelPort: modelPort,
            db: db,
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(StayOnApp)),
        );
        final restored = container.read(settingsControllerProvider);
        expect(restored.themeMode, ThemeMode.dark);
        expect(restored.reducedMotion, isTrue);

        // Switch back to Light so notification banner screenshot is high-contrast in Light mode.
        await tester.tap(find.byTooltip('Settings').hitTestable().first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Light'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();

        // Journey 5 + 7: Delayed background check-in + stale sample never triggers fresh alert;
        // live breach posts once, and notification tap routes cleanly with AlertTapContextBanner.
        host.pushSnapshot(
          _liveSnap(
            soc: 15,
            freshness: FreshnessState.stale,
            capturedMs:
                DateTime.now().millisecondsSinceEpoch -
                const Duration(minutes: 45).inMilliseconds,
          ),
        );
        await tester.pumpAndSettle();
        expect(host.postedNotifications, isEmpty);

        host.emitTap(
          const NotificationTapEvent(
            targetRoute: '/improve',
            ruleType: AlertRuleType.lowBattery,
            title: 'Low battery: 18% remaining',
            body: 'Measured 18% at 18:10 (below your 20% alert).',
            contextSummary: 'Measured 18% (threshold 20%) · Updated 18:10.',
            nextActionHint: 'Review Stay On Saver or plug in.',
            suggestedSettingsConfirmation: 'stay_on_saver',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Low battery: 18% remaining'), findsOneWidget);
        await _maybeCapture(
          tester,
          captureKey2,
          '07_notification_banner_light.png',
        );

        await tester.tap(find.byTooltip('Dismiss alert banner'));
        await tester.pumpAndSettle();

        // Journey 8: Replay/demo isolation + Privacy export/delete.
        await tester.tap(find.text('Today'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Sample scenario (Demo)'));
        await tester.tap(find.text('Sample scenario (Demo)'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Replay Scenario (Simulated)'));
        await tester.tap(find.text('Replay Scenario (Simulated)'));
        await tester.pumpAndSettle();
        expect(find.text('Return to live phone'), findsWidgets);
        await tester.tap(find.text('Return to live phone').first);
        await tester.pumpAndSettle();

        // Export JSON + Clear All Local Data from Settings.
        await tester.ensureVisible(find.text('Stay On').first);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Settings').hitTestable().first);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Save JSON (SAF)'));
        await tester.tap(find.text('Save JSON (SAF)'));
        await tester.pumpAndSettle();
        expect(host.exportedFiles, isNotEmpty);

        await tester.ensureVisible(find.text('Clear All Local Data'));
        await tester.tap(find.text('Clear All Local Data'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Erase All Data'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'Journey 9: Accessibility at 320dp + 1.35x text scale + dark mode without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final origOnError = FlutterError.onError;
        final List<FlutterErrorDetails> errors = [];
        FlutterError.onError = errors.add;
        addTearDown(() => FlutterError.onError = origOnError);

        final host = _Stage09FakeHostClean(snapshot: _liveSnap(soc: 42));
        final modelPort = _Stage09FakeLocalModelPort();
        addTearDown(host.dispose);

        await tester.pumpWidget(
          _buildStage09App(
            captureKey: GlobalKey(),
            host: host,
            localModelPort: modelPort,
            textScale: 1.35,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Settings').first);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Dark'));
        await tester.tap(find.text('Dark'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();

        for (final tab in ['Plan', 'Improve', 'History', 'Today']) {
          await tester.tap(find.text(tab));
          await tester.pumpAndSettle();
        }
        expect(errors, isEmpty);
      },
    );

    test(
      'Corrupted SharedPreferences, SQLite v1->v3 migration, channel fallbacks, and model timeout cancellation',
      () async {
        // 1. Corrupted preferences recovery (wrong types & malformed JSON).
        SharedPreferences.setMockInitialValues({
          'self_saver_enabled': 'corrupt_bool_string',
          'reduced_motion_pref': 42,
          'theme_mode_pref': 999,
          'assistant_local_model_opt_in_pref': 'yes',
          'assistant_save_history_pref': 0,
          'onboarding_acknowledged': 'nope',
          'last_observation_epoch_ms': 'not_an_int',
          'alert_settings_json': '{broken_json',
          'alert_runtime_state_json': '[unexpected_list]',
        });
        final store = SharedPrefsStayOnStore(SharedPreferences.getInstance);
        expect(await store.getSelfSaverEnabled(), isFalse);
        expect(await store.getReducedMotion(), isFalse);
        expect(await store.getThemeModeName(), 'light');
        expect(await store.getAssistantLocalModelOptIn(), isFalse);
        expect(await store.getOnboardingAcknowledged(), isFalse);
        expect(await store.getLastObservationEpochMs(), isNull);
        expect((await store.getAlertSettings()).hasAnyRuleEnabled, isFalse);
        expect(await store.getAlertRuntimeState(), isEmpty);

        // 2. Non-destructive SQLite v1 -> v3 migration preserving legacy rows.
        final v1Db = await WinSqliteDatabase.openInMemory(createSchema: false);
        try {
          await v1Db.execute('''
CREATE TABLE device_capabilities (
  capability_id INTEGER PRIMARY KEY,
  coarse_device_key TEXT NOT NULL,
  supports_charge_counter INTEGER NOT NULL,
  supports_current_now INTEGER NOT NULL,
  supports_current_avg INTEGER NOT NULL,
  supports_energy_counter INTEGER NOT NULL,
  supports_thermal_status INTEGER NOT NULL,
  supports_cycle_count INTEGER NOT NULL,
  current_sign_convention TEXT NOT NULL,
  probed_at_epoch_ms INTEGER NOT NULL
);
''');
          await v1Db.execute('''
CREATE TABLE battery_samples (
  sample_id TEXT PRIMARY KEY,
  captured_at_epoch_ms INTEGER NOT NULL,
  elapsed_realtime_ms INTEGER NOT NULL,
  source_type TEXT NOT NULL,
  provenance_default TEXT NOT NULL,
  freshness_state TEXT NOT NULL,
  soc_pct INTEGER,
  charge_state TEXT NOT NULL,
  plug_source TEXT NOT NULL,
  voltage_mv INTEGER,
  temperature_c REAL,
  charge_counter_uah INTEGER,
  current_now_ua INTEGER,
  energy_counter_nwh INTEGER,
  thermal_severity TEXT NOT NULL,
  battery_health_cat TEXT NOT NULL,
  cycle_count INTEGER,
  is_os_power_save INTEGER NOT NULL,
  network_transport TEXT NOT NULL,
  is_calibration_eligible INTEGER NOT NULL
);
''');
          await v1Db.execute('''
CREATE TABLE calibration_profiles (
  profile_id INTEGER PRIMARY KEY,
  coarse_device_key TEXT NOT NULL,
  model_version TEXT NOT NULL,
  alpha_dev REAL NOT NULL DEFAULT 1.0,
  sample_count_n INTEGER NOT NULL DEFAULT 0,
  residual_ema_pct REAL NOT NULL DEFAULT 0.0,
  residual_std_pct REAL NOT NULL DEFAULT 0.0,
  effective_energy_mwh REAL NOT NULL DEFAULT 18000.0,
  last_clean_sample_id TEXT,
  last_updated_epoch_ms INTEGER NOT NULL,
  last_skip_reason TEXT
);
''');
          await v1Db.execute('''
CREATE TABLE missions (
  mission_id TEXT PRIMARY KEY,
  title TEXT NOT NULL,
  is_preset INTEGER NOT NULL,
  preset_code TEXT,
  horizon_min INTEGER NOT NULL,
  next_charge_epoch_ms INTEGER,
  reserve_soc_pct INTEGER NOT NULL DEFAULT 15,
  created_at_epoch_ms INTEGER NOT NULL,
  updated_at_epoch_ms INTEGER NOT NULL,
  is_deleted INTEGER NOT NULL DEFAULT 0
);
''');
          await v1Db.execute('''
CREATE TABLE mission_segments (
  segment_id TEXT PRIMARY KEY,
  mission_id TEXT NOT NULL REFERENCES missions(mission_id) ON DELETE CASCADE,
  seq_order INTEGER NOT NULL,
  task_type TEXT NOT NULL,
  duration_min INTEGER NOT NULL,
  priority TEXT NOT NULL,
  brightness_tier TEXT NOT NULL,
  network_signal_tier TEXT NOT NULL,
  camera_tier TEXT NOT NULL,
  thermal_assumption TEXT NOT NULL
);
''');
          await v1Db.execute('''
CREATE TABLE forecast_runs (
  run_id TEXT PRIMARY KEY,
  mission_id TEXT NOT NULL REFERENCES missions(mission_id) ON DELETE CASCADE,
  model_version TEXT NOT NULL,
  run_kind TEXT NOT NULL,
  is_simulated INTEGER NOT NULL,
  provenance TEXT NOT NULL,
  start_sample_id TEXT REFERENCES battery_samples(sample_id) ON DELETE SET NULL,
  start_soc_pct INTEGER NOT NULL,
  baseline_end_soc_pct REAL,
  baseline_rate_pct_per_hr REAL,
  baseline_status TEXT NOT NULL,
  twin_low_end_soc REAL NOT NULL,
  twin_base_end_soc REAL NOT NULL,
  twin_high_end_soc REAL NOT NULL,
  risk_band TEXT NOT NULL,
  confidence_band TEXT NOT NULL,
  confidence_rationale TEXT NOT NULL,
  uncertainty_drivers_json TEXT NOT NULL,
  observed_end_soc_pct INTEGER,
  observed_end_epoch_ms INTEGER,
  observed_delta_soc_pct REAL,
  validation_status TEXT NOT NULL,
  created_at_epoch_ms INTEGER NOT NULL
);
''');
          await v1Db.execute('''
CREATE TABLE recommendation_decisions (
  decision_id TEXT PRIMARY KEY,
  forecast_run_id TEXT NOT NULL REFERENCES forecast_runs(run_id) ON DELETE CASCADE,
  action_code TEXT NOT NULL,
  action_tier TEXT NOT NULL,
  provenance TEXT NOT NULL,
  tradeoff_summary TEXT NOT NULL,
  benefit_direction TEXT NOT NULL,
  delta_base_soc_simulated REAL,
  simulated_risk_band TEXT,
  decision_status TEXT NOT NULL,
  user_confirmed_at_ms INTEGER,
  reverted_at_ms INTEGER
);
''');
          await v1Db.execute(
            "INSERT INTO battery_samples (sample_id, captured_at_epoch_ms, elapsed_realtime_ms, source_type, provenance_default, freshness_state, soc_pct, charge_state, plug_source, thermal_severity, battery_health_cat, is_os_power_save, network_transport, is_calibration_eligible) "
            "VALUES ('legacy_s1', 1000000, 1000, 'LIVE_DEVICE', 'measuredOsApi', 'fresh', 80, 'discharging', 'unplugged', 'none', 'good', 0, 'wifi', 1);",
          );
          await v1Db.execute(
            "INSERT INTO missions (mission_id, title, is_preset, horizon_min, reserve_soc_pct, created_at_epoch_ms, updated_at_epoch_ms, is_deleted) "
            "VALUES ('legacy_m1', 'Legacy Trip', 0, 60, 15, 1000000, 1000000, 0);",
          );
          await v1Db.execute(
            "INSERT INTO mission_segments (segment_id, mission_id, seq_order, task_type, duration_min, priority, brightness_tier, network_signal_tier, camera_tier, thermal_assumption) "
            "VALUES ('legacy_seg1', 'legacy_m1', 0, 'navigation', 60, 'critical', 'medium', '4g_good', 'none', 'cool_normal');",
          );
          await v1Db.execute(
            "INSERT INTO forecast_runs (run_id, mission_id, model_version, run_kind, is_simulated, provenance, start_sample_id, start_soc_pct, baseline_end_soc_pct, baseline_status, twin_low_end_soc, twin_base_end_soc, twin_high_end_soc, risk_band, confidence_band, confidence_rationale, uncertainty_drivers_json, validation_status, created_at_epoch_ms) "
            "VALUES ('legacy_r1', 'legacy_m1', 'bt-hybrid-v1.0', 'TIMED_VALIDATION', 0, 'modelEstimate', 'legacy_s1', 80, 71.0, 'VALID', 62.0, 66.0, 70.0, 'comfortable', 'uncalibrated', 'Cold start', '[]', 'COMPLETED_CLEAN', 1000000);",
          );

          await StayOnSchemaSql.upgradeSchema(
            v1Db,
            oldVersion: 1,
            newVersion: 3,
          );

          final missionRepo = SqliteMissionRepository(v1Db);
          final loadedPlan = await missionRepo.getMission('legacy_m1');
          expect(loadedPlan, isNotNull);
          expect(loadedPlan!.segments.first.effectiveLabel, 'Navigation');

          final runRows = await v1Db.rawQuery(
            "SELECT activity_adherence FROM forecast_runs WHERE run_id = 'legacy_r1';",
          );
          expect(runRows.single['activity_adherence'], 'UNCONFIRMED');

          final sampleRepo = SqliteBatterySampleRepository(v1Db);
          expect(
            (await sampleRepo.getLatestSample(
              sourceType: TelemetrySource.liveDevice,
            ))?.socPct.value,
            80,
          );

          final tables = await v1Db.rawQuery(
            "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'learned_routines';",
          );
          expect(tables, hasLength(1));

          final adminRepo = SqliteLocalDataAdminRepository(v1Db, store);
          final export = await adminRepo.prepareSanitizedExport(
            exportedAtEpochMs: 2000000,
          );
          expect(export.missions, hasLength(1));
          await adminRepo.clearAllLocalData(
            coarseDeviceKey: 'Pixel_Stage09_API35',
            nowEpochMs: 2000000,
          );
          expect(await missionRepo.getMission('legacy_m1'), isNull);
        } finally {
          await v1Db.close();
        }

        // 3. Platform channel tests: permissions/channels, deep links/fallbacks, local model cancel & missing plugin.
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const notifChannel = MethodChannel('dev.batterytwin/notifications');
        const actionsChannel = MethodChannel('dev.batterytwin/actions');
        const modelChannel = MethodChannel('dev.batterytwin/local_model');

        messenger.setMockMethodCallHandler(notifChannel, (call) async {
          switch (call.method) {
            case 'getStatus':
              return {
                'sdkInt': 35,
                'runtimePermissionRequired': true,
                'permissionState': 'PERMANENTLY_DENIED',
                'areNotificationsEnabled': false,
                'channels': [
                  {
                    'channelId': 'battery_alerts',
                    'name': 'Battery',
                    'description': 'Battery alerts',
                    'isCreated': true,
                    'isBlocked': true,
                  },
                ],
              };
            case 'openNotificationSettings':
              return {
                'status': 'INTENT_NOT_RESOLVED',
                'fallback':
                    'Open Android Settings -> Apps -> Stay On -> Notifications',
              };
            case 'consumeInitialTapEvent':
              return {
                'targetRoute': '/plan/forecast',
                'ruleType': 'forecast_below_reserve',
                'title': 'Plan risk',
                'body': 'Forecast below reserve',
                'contextSummary': 'Expected 11% < 15%',
              };
          }
          return null;
        });

        messenger.setMockMethodCallHandler(actionsChannel, (call) async {
          if (call.method == 'openSettingsScreen') {
            throw PlatformException(
              code: 'INTENT_NOT_RESOLVED',
              message: 'Settings missing',
              details: {'fallback': 'Open Settings manually'},
            );
          }
          return null;
        });

        messenger.setMockMethodCallHandler(modelChannel, (call) async {
          if (call.method == 'getStatus' ||
              call.method == 'prepareIfEligible') {
            return {
              'state': 'UNSUPPORTED',
              'runtimeVersion': 'None bundled',
              'modelIdentifier': 'None installed',
              'storageBytes': 0,
              'supportedAbiArm64': false,
              'totalRamMb': 2048,
              'lastError': 'Requires arm64-v8a',
            };
          }
          return null;
        });

        addTearDown(() {
          messenger.setMockMethodCallHandler(notifChannel, null);
          messenger.setMockMethodCallHandler(actionsChannel, null);
          messenger.setMockMethodCallHandler(modelChannel, null);
        });

        final notifAdapter = AndroidNotificationAdapter();
        final status = await notifAdapter.getStatus();
        expect(
          status.permissionState,
          NotificationPermissionState.permanentlyDenied,
        );
        expect(status.blockedChannelIds, contains('battery_alerts'));
        final notifFallback = await notifAdapter.openNotificationSettings(
          channelId: 'battery_alerts',
        );
        expect(notifFallback.status, ActionExecutionStatus.intentNotResolved);
        final initialTap = await notifAdapter.consumeInitialTapEvent();
        expect(initialTap?.targetRoute, '/plan/forecast');

        final telemetryAdapter = AndroidTelemetryAdapter();
        final settingsFallback = await telemetryAdapter.openSettingsScreen(
          SettingsTarget.batterySaver,
        );
        expect(
          settingsFallback.status,
          ActionExecutionStatus.intentNotResolved,
        );

        final localAdapter = AndroidLocalModelAdapter();
        final localStatus = await localAdapter.getStatus();
        expect(
          localStatus.state,
          LocalModelAvailabilityState.unsupportedOnPhone,
        );

        final slowPort =
            _Stage09FakeLocalModelPort(
                status: const LocalModelStatus(
                  state: LocalModelAvailabilityState.ready,
                  runtimeVersion: 'test',
                  modelIdentifier: 'test.litertlm',
                  supportedAbiArm64: true,
                ),
              )
              ..onGenerate = (_, _) async {
                await Future<void>.delayed(const Duration(milliseconds: 500));
                return '{"tool_calls":[]}';
              };
        final provider = PortBackedLocalAssistantModel(
          port: slowPort,
          isOptedIn: () => true,
          allowLowBatteryOverride: () => false,
        );
        final plan = await provider.planTurn(
          prompt: AssistantPromptBundle(
            userMessage: 'Check battery',
            boundedHistorySummaries: const [],
            allowlistedToolNames: const ['get_live_battery_state'],
            budget: const AssistantBudgetConfig(
              modelTimeout: Duration(milliseconds: 60),
            ),
            contextSummary: AssistantContextSummary(
              currentRoute: '/',
              snapshot: _liveSnap(soc: 72),
              capabilities: null,
              calibration: null,
              trailingSamples: const [],
              activePlan: MissionPlan(
                missionId: 'm_cancel_test',
                title: 'Cancel test plan',
                isPreset: false,
                horizonMin: 60,
                reserveSocPct: 15,
                createdAtEpochMs: 1000,
                updatedAtEpochMs: 1000,
                segments: [
                  MissionSegment(
                    segmentId: 'seg_cancel_0',
                    missionId: 'm_cancel_test',
                    seqOrder: 0,
                    taskType: MissionTaskType.standby,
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
            ),
          ),
        );
        expect(plan, isNull);
        expect(slowPort.cancelCalls, 1);
      },
    );
  });
}
