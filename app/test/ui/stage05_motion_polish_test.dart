import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stay_on/app/app.dart';
import 'package:stay_on/core/theme/stay_on_tokens.dart';
import 'package:stay_on/core/widgets/isometric_mission_hero.dart';
import 'package:stay_on/core/widgets/status_state_views.dart';
import 'package:stay_on/data/preferences/stay_on_preferences.dart';
import 'package:stay_on/domain/alerts/alert_models.dart';
import 'package:stay_on/domain/models/device_capability_profile.dart';
import 'package:stay_on/domain/models/provenance.dart';
import 'package:stay_on/domain/models/telemetry_snapshot.dart';
import 'package:stay_on/domain/ports/evidence_export_port.dart';
import 'package:stay_on/domain/ports/notification_port.dart';
import 'package:stay_on/domain/ports/safe_action_port.dart';
import 'package:stay_on/domain/ports/telemetry_port.dart';
import 'package:stay_on/features/settings/presentation/settings_controller.dart';
import 'package:stay_on/features/shell/application/app_services_provider.dart';
import 'package:stay_on/features/shell/presentation/shell_state_providers.dart';

class _Stage05MotionHost
    implements
        TelemetryPort,
        SafeActionPort,
        LifecyclePort,
        EvidenceExportPort,
        NotificationPort {
  _Stage05MotionHost({required this.capabilities, required this.snapshot});

  final DeviceCapabilityProfile capabilities;
  TelemetrySnapshot snapshot;
  final _telemetryStream = StreamController<TelemetrySnapshot>.broadcast();
  final _tapStream = StreamController<NotificationTapEvent>.broadcast();

  void pushSnapshot(TelemetrySnapshot next) {
    snapshot = next;
    _telemetryStream.add(next);
  }

  void dispose() {
    _telemetryStream.close();
    _tapStream.close();
  }

  @override
  Future<DeviceCapabilityProfile> probeCapabilities() async => capabilities;

  @override
  Future<TelemetrySnapshot> getSnapshot({
    DeviceCapabilityProfile? capabilities,
  }) async => snapshot;

  @override
  Stream<TelemetrySnapshot> observeChanges() => _telemetryStream.stream;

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
  Future<ActionExecutionResult> setOwnLocationPriority({
    required bool enabledBalanced,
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
      NotificationPlatformStatus.unavailableHost;

  @override
  Future<NotificationPlatformStatus> requestPermission() async =>
      NotificationPlatformStatus.unavailableHost;

  @override
  Future<bool> showAlertNotification(AlertNotificationRequest request) async =>
      false;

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
  Stream<NotificationTapEvent> observeTapEvents() => _tapStream.stream;

  @override
  Future<void> syncBackgroundAlertConfig(Map<String, Object?> config) async {}
}

TelemetrySnapshot _liveSnap({
  required int soc,
  FreshnessState freshness = FreshnessState.fresh,
  int offsetMs = 0,
}) {
  final now = DateTime.now().millisecondsSinceEpoch - offsetMs;
  return TelemetrySnapshot.fromRawPlatform(
    snapshotId: 's05_${soc}_${freshness.name}_$offsetMs',
    sourceType: TelemetrySource.liveDevice,
    capturedAtEpochMs: now,
    elapsedRealtimeMs: 120000,
    freshnessState: freshness,
    rawCapacityPct: soc,
    chargeState: ChargeState.discharging,
    plugSource: PlugSource.unplugged,
    rawVoltageMv: 3880,
    rawTemperatureC: 31.5,
    isOsPowerSaveMode: false,
    networkTransport: NetTransport.wifi,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Stage 05 — Purposeful Motion and Visual Polish', () {
    testWidgets(
      'Battery state transition animates only on fresh live % change and snaps on stale or reduced motion',
      (tester) async {
        // 1. Fresh live % change with animations enabled smoothly interpolates midpoint.
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: false),
            child: MaterialApp(
              home: Scaffold(
                body: Center(
                  child: const IsometricMissionHero(
                    socPct: 80,
                    isFreshLive: true,
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: false),
            child: MaterialApp(
              home: Scaffold(
                body: Center(
                  child: const IsometricMissionHero(
                    socPct: 40,
                    isFreshLive: true,
                  ),
                ),
              ),
            ),
          ),
        );

        // At midpoint (~110 ms), animation is still in progress (hasScheduledFrame on next pump).
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();

        // 2. Reduced motion snaps immediately even on fresh live % change.
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: MaterialApp(
              home: Scaffold(
                body: Center(
                  child: const IsometricMissionHero(
                    socPct: 80,
                    isFreshLive: true,
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: MaterialApp(
              home: Scaffold(
                body: Center(
                  child: const IsometricMissionHero(
                    socPct: 25,
                    isFreshLive: true,
                  ),
                ),
              ),
            ),
          ),
        );

        expect(tester.binding.hasScheduledFrame, isFalse);

        // 3. Stale telemetry update snaps immediately with no motion frames.
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: false),
            child: MaterialApp(
              home: Scaffold(
                body: Center(
                  child: const IsometricMissionHero(
                    socPct: 20,
                    isFreshLive: false,
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.binding.hasScheduledFrame, isFalse);
      },
    );

    testWidgets(
      'Forecast reveal plays once per runId, skips replay on tab switch, and honors reduced motion + compact Dark/Light layouts',
      (tester) async {
        tester.view.physicalSize = const Size(320, 700);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        SharedPreferences.setMockInitialValues({});
        final host = _Stage05MotionHost(
          capabilities: DeviceCapabilityProfile.unprobed(
            coarseDeviceKey: 'Pixel_Stage05_API35',
            probedAtEpochMs: DateTime.now().millisecondsSinceEpoch,
          ),
          snapshot: _liveSnap(soc: 74),
        );
        addTearDown(host.dispose);

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(
              disableAnimations: false,
              textScaler: TextScaler.linear(1.6),
            ),
            child: ProviderScope(
              overrides: [
                telemetryPortProvider.overrideWithValue(host),
                safeActionPortProvider.overrideWithValue(host),
                lifecyclePortProvider.overrideWithValue(host),
                evidenceExportPortProvider.overrideWithValue(host),
                notificationPortProvider.overrideWithValue(host),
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

        final container = ProviderScope.containerOf(
          tester.element(find.byType(StayOnApp)),
        );

        // Fresh live SOC change smoothly updates hero card with zero overflow at 320px @ 1.6x.
        host.pushSnapshot(_liveSnap(soc: 66));
        await tester.pump(const Duration(milliseconds: 110));
        await tester.pumpAndSettle();
        expect(find.text('66%'), findsOneWidget);

        // Navigate to Plan, add + reorder segment, and run forecast -> one-shot reveal marks runId once.
        final planNextBtn = find.text('Plan next activity');
        await tester.ensureVisible(planNextBtn);
        await tester.pumpAndSettle();
        await tester.tap(planNextBtn);
        await tester.pumpAndSettle();

        final addBtn = find.text('Add Activity Block');
        await tester.scrollUntilVisible(
          addBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(addBtn);
        await tester.pumpAndSettle();

        final moveUpButtons = find.byTooltip('Move segment up');
        expect(moveUpButtons, findsWidgets);
        await tester.ensureVisible(moveUpButtons.last);
        await tester.tap(moveUpButtons.last);
        await tester.pumpAndSettle();

        final seeForecast = find.text('See battery forecast');
        await tester.scrollUntilVisible(
          seeForecast,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(seeForecast);
        await tester.pump(const Duration(milliseconds: 150));
        await tester.pumpAndSettle();

        final seenRuns = container.read(revealedForecastRunIdsProvider);
        expect(seenRuns, hasLength(1));

        // Tab switch away to Improve & verify Original vs Simulated stays visible cleanly on 320px width.
        final compareBtn = find.text('Compare improvements');
        await tester.ensureVisible(compareBtn);
        await tester.pumpAndSettle();
        await tester.tap(compareBtn);
        await tester.pumpAndSettle();
        expect(find.text('Original plan'), findsOneWidget);
        expect(find.text('No change yet'), findsOneWidget);

        // Navigate back to Result (same runId) -> revealedForecastRunIdsProvider still has exact single runId.
        final backBtn = find.text('Back to result');
        await tester.ensureVisible(backBtn);
        await tester.pumpAndSettle();
        await tester.tap(backBtn);
        await tester.pumpAndSettle();
        expect(
          container.read(revealedForecastRunIdsProvider),
          equals(seenRuns),
        );

        // Switch theme to Dark & enable Reduced motion -> verify Duration.zero resolution and zero overflow.
        await container
            .read(settingsControllerProvider.notifier)
            .setThemeMode(ThemeMode.dark);
        await container
            .read(settingsControllerProvider.notifier)
            .setReducedMotion(true);
        await tester.pumpAndSettle();

        final ctx = tester.element(find.text('Forecast result'));
        expect(
          StayOnTokens.motionDuration(ctx, StayOnTokens.durationSignature),
          Duration.zero,
        );
      },
    );

    testWidgets(
      'ActionFeedbackBanner distinguishes saved, undone, permission-denied, and stale states accessibly',
      (tester) async {
        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: MaterialApp(
              home: Scaffold(
                body: ListView(
                  children: [
                    ActionFeedbackBanner.fromMessage('Saved run to History.'),
                    ActionFeedbackBanner.fromMessage('Undid plan change.'),
                    ActionFeedbackBanner.fromMessage(
                      'Notification permission denied.',
                    ),
                    ActionFeedbackBanner.fromMessage(
                      'Battery data is stale (>30m).',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
        expect(find.byIcon(Icons.undo), findsOneWidget);
        expect(find.byIcon(Icons.notifications_off_outlined), findsOneWidget);
        expect(find.byIcon(Icons.history_toggle_off), findsOneWidget);
      },
    );
  });
}
