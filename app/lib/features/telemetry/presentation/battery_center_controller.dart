import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/sqlite_forecast_repository.dart';
import '../../../domain/evidence/calibration_lifecycle_service.dart';
import '../../../domain/evidence/diagnostic_ring_buffer.dart';
import '../../../domain/forecast/baseline_predictor.dart';
import '../../../domain/forecast/calibrator.dart';
import '../../../domain/forecast/forecast_models.dart';
import '../../../domain/models/calibration_profile.dart';
import '../../../domain/models/device_capability_profile.dart';
import '../../../domain/models/provenance.dart';
import '../../../domain/models/recommendation_decision.dart';
import '../../../domain/models/telemetry_snapshot.dart';
import '../../../domain/ports/safe_action_port.dart';
import '../../../domain/replay/deterministic_replay_provider.dart';
import '../../../domain/validators/telemetry_interval_validator.dart';
import '../../../platform/lifecycle_telemetry_coordinator.dart';
import '../../shell/application/app_services_provider.dart';
import '../../shell/presentation/shell_state_providers.dart';
import 'battery_center_state.dart';

final batteryCenterControllerProvider =
    StateNotifierProvider<BatteryCenterController, BatteryCenterUiState>((ref) {
      final controller = BatteryCenterController(ref);
      ref.onDispose(controller.disposeController);
      return controller;
    });

/// Presentation controller uniting hardware telemetry, lifecycle coordination,
/// local persistence, and deterministic replay for `S1` (`BasicsScreen`).
class BatteryCenterController extends StateNotifier<BatteryCenterUiState>
    with WidgetsBindingObserver {
  BatteryCenterController(this._ref, {bool autoStart = true})
    : super(const BatteryCenterUiState()) {
    try {
      WidgetsBinding.instance.addObserver(this);
    } catch (_) {
      // Safe fallback if initialized before binding.
    }
    if (autoStart) {
      unawaited(initialize());
    }
  }

  final Ref _ref;
  LifecycleTelemetryCoordinator? _coordinator;
  bool _awaitingSettingsReturn = false;
  SettingsTarget? _pendingSettingsTarget;
  bool _hasRunStartupPrune = false;
  int? _persistedPreviousObsMs;
  bool _startupGapChecked = false;
  int? _activeHistoryGapMs;
  CalibrationProfile? _cachedCalibration;
  bool _mightHavePendingValidations = true;
  int _lastSeenForecastSaveRevision = -1;

  /// Marks pending saved-run validations as needing evaluation on the next
  /// live snapshot tick (called when saving a live run or importing background check-ins).
  void markPendingValidationsDirty() {
    _mightHavePendingValidations = true;
  }

  Future<void> initialize() async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      await _runRetentionPruneOnce();
      final prefs = _ref.read(preferencesStoreProvider);
      bool savedSaver = false;
      bool savedReducedMotion = false;
      bool savedOnboarding = false;
      int? lastObsMs;
      TelemetrySource savedSource = TelemetrySource.liveDevice;
      try {
        savedSaver = await prefs.getSelfSaverEnabled();
        savedReducedMotion = await prefs.getReducedMotion();
        savedOnboarding = await prefs.getOnboardingAcknowledged();
        lastObsMs = await prefs.getLastObservationEpochMs();
        savedSource = await prefs.getActiveTelemetrySource();
      } catch (_) {
        // Ignore preference read errors in constrained test sandboxes.
      }

      _persistedPreviousObsMs = lastObsMs;
      _startupGapChecked = false;
      _activeHistoryGapMs = null;

      if (savedSaver || savedReducedMotion) {
        _ref.read(reducedMotionPreferenceProvider.notifier).state = true;
      }

      if (savedSource == TelemetrySource.replayScenario) {
        await setTelemetryMode(
          TelemetryMode.replayScenario,
          persistPref: false,
        );
        state = state.copyWith(
          isStayOnSaverOn: savedSaver,
          onboardingDismissed: savedOnboarding,
          isFirstRunCheck: lastObsMs == null,
          previousObservationEpochMs: lastObsMs,
        );
        return;
      }

      state = state.copyWith(
        isStayOnSaverOn: savedSaver,
        onboardingDismissed: savedOnboarding,
        isFirstRunCheck: lastObsMs == null,
        previousObservationEpochMs: lastObsMs,
      );
      await _startLiveCoordinator();
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Unable to initialize telemetry adapter safely.',
      );
    }
  }

  Future<void> _startLiveCoordinator() async {
    final prevCoord = _coordinator;
    if (prevCoord != null) {
      await prevCoord.stop();
      _coordinator = null;
    }

    DeviceCapabilityProfile? cachedCaps;
    TelemetrySnapshot? latestSample;
    try {
      final capRepo = await _ref.read(deviceCapabilityRepoProvider.future);
      cachedCaps = await capRepo?.getProfile();
      await _importPendingBackgroundCheckIns();
      final sampleRepo = await _ref.read(batterySampleRepoProvider.future);
      latestSample = await sampleRepo?.getLatestSample(
        sourceType: TelemetrySource.liveDevice,
      );
      if (_persistedPreviousObsMs == null && latestSample != null) {
        _persistedPreviousObsMs = latestSample.capturedAtEpochMs;
      }
    } catch (_) {
      // Safe fallback when SQLite is unavailable.
    }

    final coord = LifecycleTelemetryCoordinator(
      telemetryPort: _ref.read(telemetryPortProvider),
      safeActionPort: _ref.read(safeActionPortProvider),
      preferences: _ref.read(preferencesStoreProvider),
      initialCapabilities: cachedCaps,
      initialLastSnapshot: latestSample,
      onResumedHook: _importPendingBackgroundCheckIns,
      onSnapshotObserved: _handleLiveSnapshot,
    );
    _coordinator = coord;

    try {
      await coord.startForeground(attachObserver: true);
    } on MissingPluginException {
      state = state.copyWith(
        isLoading: false,
        capabilities: DeviceCapabilityProfile.unprobed(
          coarseDeviceKey: 'UNAVAILABLE_HOST',
          probedAtEpochMs: DateTime.now().millisecondsSinceEpoch,
        ),
        errorMessage:
            'Android telemetry plugin unavailable on this host. Switch to Replay Scenario to inspect simulated behavior.',
      );
    } catch (_) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Live telemetry probe unavailable on this host.',
      );
    }
  }

  Future<void> _importPendingBackgroundCheckIns() async {
    final safePort = _ref.read(safeActionPortProvider);
    if (safePort is! LifecyclePort) return;
    final lifecycle = safePort as LifecyclePort;
    try {
      final meta = await lifecycle.getLastBackgroundRunMeta();
      final pending = await lifecycle.drainPendingBackgroundCheckIns();
      if (pending.isNotEmpty) {
        int importedCount = 0;
        final sampleRepo = await _ref.read(batterySampleRepoProvider.future);
        if (sampleRepo != null) {
          for (final snap in pending) {
            final inserted = await sampleRepo.insertSample(snap);
            if (inserted) importedCount++;
          }
        }
        // Any imported opportunistic background sample breaks continuous
        // user-monitored session continuity.
        _mightHavePendingValidations = true;
        final latestImportedMs = pending.last.capturedAtEpochMs;
        if (_persistedPreviousObsMs == null ||
            latestImportedMs > _persistedPreviousObsMs!) {
          _persistedPreviousObsMs = latestImportedMs;
          await _ref
              .read(preferencesStoreProvider)
              .setLastObservationEpochMs(latestImportedMs);
        }
        if (importedCount > 0) {
          _ref
              .read(diagnosticRingBufferProvider)
              .record(
                timestampMs: DateTime.now().millisecondsSinceEpoch,
                category: DiagnosticCategory.retentionPrune,
                code: 'BG_CHECKIN_IMPORTED',
                summary:
                    'Imported $importedCount opportunistic background snapshot(s) marked calibration-ineligible.',
              );
        }
      }
      state = state.copyWith(backgroundMeta: meta);
    } catch (_) {
      // Ignore background import failures gracefully without blocking resume.
    }
  }

  Future<void> _handleLiveSnapshot(
    TelemetrySnapshot snapshot,
    DeviceCapabilityProfile capabilities,
    IntervalValidationResult? intervalCheck,
  ) async {
    if (state.mode != TelemetryMode.liveDevice) return;

    final int nowMs = DateTime.now().millisecondsSinceEpoch;
    final bool wasFirstRun = _persistedPreviousObsMs == null;

    if (!_startupGapChecked) {
      _startupGapChecked = true;
      if (_persistedPreviousObsMs != null) {
        final persistedGap =
            snapshot.capturedAtEpochMs - _persistedPreviousObsMs!;
        if (persistedGap > TelemetryIntervalValidator.agingMaxAgeMs) {
          _activeHistoryGapMs = persistedGap;
        }
      }
      if (intervalCheck?.rejectReason == IntervalRejectReason.staleGap &&
          intervalCheck!.wallDeltaMs > 0) {
        _activeHistoryGapMs = intervalCheck.wallDeltaMs;
      }
    } else if (intervalCheck?.rejectReason == IntervalRejectReason.staleGap &&
        intervalCheck!.wallDeltaMs > 0) {
      _activeHistoryGapMs = intervalCheck.wallDeltaMs;
    }

    final bool shouldWritePref =
        _persistedPreviousObsMs == null ||
        (snapshot.capturedAtEpochMs - _persistedPreviousObsMs!).abs() >= 10000;
    if (shouldWritePref) {
      try {
        await _ref
            .read(preferencesStoreProvider)
            .setLastObservationEpochMs(snapshot.capturedAtEpochMs);
      } catch (_) {}
    }
    _persistedPreviousObsMs = snapshot.capturedAtEpochMs;

    List<TelemetrySnapshot> trailing = state.trailingSamples.isNotEmpty
        ? state.trailingSamples
        : [snapshot];
    CalibrationProfile cal =
        _cachedCalibration ??
        state.calibration ??
        CalibrationProfile.initial(
          coarseDeviceKey: capabilities.coarseDeviceKey,
          updatedAtEpochMs: nowMs,
        );

    try {
      if (state.capabilities != capabilities) {
        final capRepo = await _ref.read(deviceCapabilityRepoProvider.future);
        await capRepo?.saveProfile(capabilities);
      }

      final sampleRepo = await _ref.read(batterySampleRepoProvider.future);
      if (sampleRepo != null) {
        final inserted = await sampleRepo.insertSample(snapshot);
        if (inserted || state.trailingSamples.isEmpty) {
          final window = await sampleRepo.getTrailingLiveUnpluggedWindow(
            sinceEpochMs: nowMs - TelemetryIntervalValidator.agingMaxAgeMs,
            untilEpochMs: nowMs,
          );
          if (window.isNotEmpty) {
            trailing = window;
          }
        }
      }

      final calRepo = await _ref.read(calibrationRepoProvider.future);
      if (_cachedCalibration == null && calRepo != null) {
        final persistedCal = await calRepo.getProfile();
        if (persistedCal != null) {
          cal = persistedCal;
          _cachedCalibration = persistedCal;
        } else {
          await calRepo.saveProfile(cal);
          _cachedCalibration = cal;
        }
      }

      final forecastRepo = await _ref.read(forecastRepoProvider.future);
      final int? saveRev = forecastRepo is SqliteForecastRepository
          ? forecastRepo.pendingSaveRevision
          : null;
      final bool repoSavedPendingSinceLastCheck =
          saveRev != null && saveRev != _lastSeenForecastSaveRevision;

      // Passive live snapshots NEVER generate synthetic workloads or automatic
      // TIMED_VALIDATION runs. Only saved user-planned runs with pre-selected
      // workloads are evaluated when clean unplugged horizons complete.
      if (_mightHavePendingValidations || repoSavedPendingSinceLastCheck) {
        if (saveRev != null) {
          _lastSeenForecastSaveRevision = saveRev;
        }
        final updatedCal = await _evaluatePendingSavedForecastValidations(
          incoming: snapshot,
          capabilities: capabilities,
          currentCal: cal,
          nowMs: nowMs,
        );
        if (calRepo != null &&
            (_cachedCalibration == null || updatedCal != _cachedCalibration)) {
          await calRepo.saveProfile(updatedCal);
        }
        cal = updatedCal;
        _cachedCalibration = updatedCal;
      }
    } catch (_) {
      // Keep running seamlessly even if SQLite persistence is unavailable.
    }

    final BaselineProjection baseline = BaselinePredictor.predict(
      currentSnapshot: snapshot,
      trailingSamples: trailing,
      capabilities: capabilities,
      calibration: cal,
      horizonMin: 60,
      reserveSocPct: 15,
    );

    String? settingsNote = state.settingsFeedbackMessage;
    final bool? observedSaver = snapshot.isOsPowerSaveMode.value;
    if (_awaitingSettingsReturn) {
      final target = _pendingSettingsTarget ?? SettingsTarget.batterySaver;
      _awaitingSettingsReturn = false;
      _pendingSettingsTarget = null;
      settingsNote = _formatReturnFeedback(target, observedSaver);
    }

    state = state.copyWith(
      isLoading: false,
      clearError: true,
      mode: TelemetryMode.liveDevice,
      capabilities: capabilities,
      snapshot: snapshot,
      trailingSamples: trailing,
      baseline: baseline,
      calibration: cal,
      settingsFeedbackMessage: settingsNote,
      settingsIntentUnavailable: false,
      liveOsPowerSaveObserved: observedSaver,
      lastUpdatedNowEpochMs: nowMs,
      isFirstRunCheck: wasFirstRun && cal.sampleCountN == 0,
      historyGapMs: _activeHistoryGapMs,
      clearHistoryGap: _activeHistoryGapMs == null,
    );
  }

  String _formatReturnFeedback(SettingsTarget target, bool? isSaverOn) {
    if (target == SettingsTarget.batterySaver) {
      if (isSaverOn == true) {
        return 'System Battery Saver is ON (Measured after return)';
      }
      if (isSaverOn == false) {
        return 'System Battery Saver remains OFF — Stay On Saver is still available below';
      }
      return 'System Battery Saver: Unavailable on this device after return';
    }
    return 'Returned from ${target.channelValue} Android Settings (OS controls apply outside Stay On).';
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _awaitingSettingsReturn) {
      unawaited(_recheckOsStateAfterSettingsReturn());
    }
  }

  Future<void> _recheckOsStateAfterSettingsReturn() async {
    if (!_awaitingSettingsReturn) return;
    final target = _pendingSettingsTarget ?? SettingsTarget.batterySaver;
    if (state.mode == TelemetryMode.liveDevice && _coordinator != null) {
      final snap = await _coordinator!.refreshNow(reprobeCapabilities: false);
      if (_awaitingSettingsReturn && snap != null) {
        final bool? observed = snap.isOsPowerSaveMode.value;
        _awaitingSettingsReturn = false;
        _pendingSettingsTarget = null;
        state = state.copyWith(
          settingsFeedbackMessage: _formatReturnFeedback(target, observed),
          settingsIntentUnavailable: false,
          liveOsPowerSaveObserved: observed,
        );
      }
      return;
    }
    // Query real OS PowerManager on resume without overwriting replay simulation data.
    try {
      final port = _ref.read(telemetryPortProvider);
      final caps = state.capabilities ?? await port.probeCapabilities();
      final liveSnap = await port.getSnapshot(capabilities: caps);
      final bool? observed = liveSnap.isOsPowerSaveMode.value;
      _awaitingSettingsReturn = false;
      _pendingSettingsTarget = null;
      state = state.copyWith(
        settingsFeedbackMessage: _formatReturnFeedback(target, observed),
        settingsIntentUnavailable: false,
        liveOsPowerSaveObserved: observed,
      );
    } catch (_) {
      _awaitingSettingsReturn = false;
      _pendingSettingsTarget = null;
    }
  }

  Future<void> refreshNow({bool reprobeCapabilities = true}) async {
    _mightHavePendingValidations = true;
    if (state.mode == TelemetryMode.replayScenario) {
      loadReplayScenario(state.activeReplayScenario);
      return;
    }
    state = state.copyWith(isLoading: true, clearError: true);
    if (_coordinator == null) {
      await _startLiveCoordinator();
      return;
    }
    try {
      await _coordinator!.refreshNow(reprobeCapabilities: reprobeCapabilities);
    } on MissingPluginException {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Android telemetry plugin unavailable on this host.',
      );
    } catch (_) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Unable to refresh Android telemetry.',
      );
    }
  }

  Future<void> setTelemetryMode(
    TelemetryMode nextMode, {
    bool persistPref = true,
  }) async {
    if (persistPref) {
      try {
        await _ref
            .read(preferencesStoreProvider)
            .setActiveTelemetrySource(
              nextMode == TelemetryMode.replayScenario
                  ? TelemetrySource.replayScenario
                  : TelemetrySource.liveDevice,
            );
      } catch (_) {}
    }

    if (nextMode == TelemetryMode.replayScenario) {
      await _coordinator?.stop();
      _coordinator = null;
      loadReplayScenario(state.activeReplayScenario);
      return;
    }

    state = state.copyWith(
      mode: TelemetryMode.liveDevice,
      isLoading: true,
      clearError: true,
      clearSettingsFeedback: true,
    );
    await _startLiveCoordinator();
  }

  void loadReplayScenario(ReplayScenarioId scenarioId) {
    final fixture = DeterministicReplayProvider.loadFixture(scenarioId);
    final result = DeterministicReplayProvider.runScenario(scenarioId);
    state = state.copyWith(
      isLoading: false,
      clearError: true,
      mode: TelemetryMode.replayScenario,
      activeReplayScenario: scenarioId,
      capabilities: fixture.capabilities,
      snapshot: fixture.startSnapshot,
      trailingSamples: const [],
      baseline: result.baselineProjection,
      calibration: fixture.calibration,
      clearSettingsFeedback: true,
      lastUpdatedNowEpochMs: fixture.startSnapshot.capturedAtEpochMs,
    );
  }

  Future<void> setStayOnSaverEnabled(
    bool enabled, {
    String? linkedForecastRunId,
  }) async {
    final prevSec = state.isStayOnSaverOn ? 60 : 10;
    final nextSec = enabled ? 60 : 10;
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    _ref.read(reducedMotionPreferenceProvider.notifier).state = enabled;
    state = state.copyWith(
      isStayOnSaverOn: enabled,
      lastSaverTransition: SelfSaverTransitionLog(
        enabled: enabled,
        previousPollingSec: prevSec,
        currentPollingSec: nextSec,
        requiresChargingBackground: enabled,
        reducedMotionApplied: enabled,
        recordedAtEpochMs: nowMs,
        statusLabel: enabled
            ? 'Stay On Saver ON (Foreground refresh: 60s · Reduced animations in Stay On)'
            : 'Stay On Saver OFF (Restored 10s foreground refresh · Standard animations)',
      ),
    );
    try {
      await _ref.read(preferencesStoreProvider).setSelfSaverEnabled(enabled);
      await _ref.read(preferencesStoreProvider).setReducedMotion(enabled);
    } catch (_) {}

    if (_coordinator != null) {
      await _coordinator!.setStayOnSaverEnabled(enabled);
    } else {
      try {
        await _ref
            .read(safeActionPortProvider)
            .setSelfPollingMode(
              enabled ? SelfPollingMode.saver : SelfPollingMode.normal,
            );
      } catch (_) {}
    }

    if (linkedForecastRunId != null && linkedForecastRunId.trim().isNotEmpty) {
      try {
        final recRepo = await _ref.read(recommendationRepoProvider.future);
        if (recRepo != null) {
          await recRepo.saveDecision(
            RecommendationDecision(
              decisionId: 'dec_self_${nowMs}_${enabled ? 1 : 0}',
              forecastRunId: linkedForecastRunId,
              actionCode: enabled ? 'STAY_ON_SAVER_ON' : 'STAY_ON_SAVER_OFF',
              actionTier: ActionTier.directSelfControl,
              provenance: ProvenanceKind.measuredOsApi,
              tradeoffSummary:
                  'Affects Stay On only: foreground refresh ${prevSec}s -> ${nextSec}s, reduced animations=$enabled (charging constraint saved for optional background check-in).',
              benefitDirection:
                  'App-only self-control (zero phone-wide savings claimed)',
              decisionStatus: enabled
                  ? DecisionStatus.appliedInApp
                  : DecisionStatus.undone,
              userConfirmedAtMs: enabled ? nowMs : null,
              revertedAtMs: enabled ? null : nowMs,
            ),
          );
        }
      } catch (_) {
        // Ignore if forecast run row has not been persisted yet.
      }
    }
  }

  Future<void> undoStayOnSaverToggle({String? linkedForecastRunId}) async {
    final bool revertTo = !state.isStayOnSaverOn;
    await setStayOnSaverEnabled(
      revertTo,
      linkedForecastRunId: linkedForecastRunId,
    );
  }

  Future<ActionExecutionResult> openSystemSettings(
    SettingsTarget target, {
    String? linkedForecastRunId,
  }) async {
    try {
      _awaitingSettingsReturn = true;
      _pendingSettingsTarget = target;
      final res = await _ref
          .read(safeActionPortProvider)
          .openSettingsScreen(target);
      if (res.status == ActionExecutionStatus.intentNotResolved) {
        _awaitingSettingsReturn = false;
        _pendingSettingsTarget = null;
        state = state.copyWith(
          settingsFeedbackMessage:
              'Manual step needed: ${res.fallbackGuide ?? target.manualFallbackGuide}',
          settingsIntentUnavailable: true,
        );
      } else {
        state = state.copyWith(
          settingsFeedbackMessage:
              'Opened Android Settings (${target.channelValue}). Toggle manually if desired — Stay On will re-check OS state when you return.',
          settingsIntentUnavailable: false,
        );
        if (linkedForecastRunId != null &&
            linkedForecastRunId.trim().isNotEmpty) {
          try {
            final recRepo = await _ref.read(recommendationRepoProvider.future);
            if (recRepo != null) {
              final nowMs = DateTime.now().millisecondsSinceEpoch;
              await recRepo.saveDecision(
                RecommendationDecision(
                  decisionId: 'dec_handoff_${target.channelValue}_$nowMs',
                  forecastRunId: linkedForecastRunId,
                  actionCode: 'HANDOFF_${target.channelValue}',
                  actionTier: ActionTier.settingsHandoff,
                  provenance: ProvenanceKind.measuredOsApi,
                  tradeoffSummary:
                      'Opened ${target.channelValue} screen in Android Settings; user decides manually.',
                  benefitDirection:
                      'Depends on manual user setting in Android OS',
                  decisionStatus: DecisionStatus.handoffOpened,
                  userConfirmedAtMs: nowMs,
                ),
              );
            }
          } catch (_) {}
        }
      }
      return res;
    } on MissingPluginException {
      _awaitingSettingsReturn = false;
      _pendingSettingsTarget = null;
      final fallback = ActionExecutionResult(
        status: ActionExecutionStatus.intentNotResolved,
        target: target.channelValue,
        fallbackGuide: target.manualFallbackGuide,
      );
      state = state.copyWith(
        settingsFeedbackMessage:
            'Unable to open directly on this host — ${target.manualFallbackGuide}',
        settingsIntentUnavailable: true,
      );
      return fallback;
    }
  }

  Future<void> dismissOnboarding() async {
    state = state.copyWith(onboardingDismissed: true);
    try {
      await _ref.read(preferencesStoreProvider).setOnboardingAcknowledged(true);
    } catch (_) {}
  }

  Future<void> _runRetentionPruneOnce() async {
    if (_hasRunStartupPrune) return;
    _hasRunStartupPrune = true;
    try {
      final adminRepo = await _ref.read(localDataAdminRepoProvider.future);
      if (adminRepo == null) return;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final deleted = await adminRepo.runRetentionPrune(nowEpochMs: nowMs);
      _ref
          .read(diagnosticRingBufferProvider)
          .record(
            timestampMs: nowMs,
            category: DiagnosticCategory.retentionPrune,
            code: 'PRUNE_30D',
            summary:
                'Pruned $deleted expired raw sample(s) older than 30 days.',
          );
    } catch (_) {}
  }

  Future<CalibrationProfile> _evaluatePendingSavedForecastValidations({
    required TelemetrySnapshot incoming,
    required DeviceCapabilityProfile capabilities,
    required CalibrationProfile currentCal,
    required int nowMs,
  }) async {
    CalibrationProfile nextCal = currentCal;
    try {
      final forecastRepo = await _ref.read(forecastRepoProvider.future);
      final missionRepo = await _ref.read(missionRepoProvider.future);
      final sampleRepo = await _ref.read(batterySampleRepoProvider.future);
      if (forecastRepo == null || missionRepo == null || sampleRepo == null) {
        return nextCal;
      }

      final liveRuns = await forecastRepo.listForecastHistory(
        isSimulated: false,
        limit: 20,
      );
      final pendingRuns = liveRuns
          .where(
            (r) =>
                !r.isSimulated &&
                r.validationStatus == ValidationStatus.pending,
          )
          .toList();
      if (pendingRuns.isEmpty) {
        _mightHavePendingValidations = false;
        return nextCal;
      }

      final liveSamples =
          await sampleRepo.getSamplesBySource(
              TelemetrySource.liveDevice,
              limit: 200,
            )
            ..sort(
              (a, b) => a.capturedAtEpochMs.compareTo(b.capturedAtEpochMs),
            );

      final diag = _ref.read(diagnosticRingBufferProvider);

      for (final run in pendingRuns) {
        final plan = await missionRepo.getMission(run.missionId);
        if (plan == null || plan.title == 'Measured Unplugged Window') {
          continue;
        }

        final windowSamples = liveSamples
            .where(
              (s) =>
                  s.capturedAtEpochMs >= run.createdAtEpochMs &&
                  s.capturedAtEpochMs <= incoming.capturedAtEpochMs,
            )
            .toList();
        if (windowSamples.isEmpty) continue;

        final bool anyCharging =
            incoming.isChargingOrPlugged ||
            windowSamples.any((s) => s.isChargingOrPlugged);
        if (anyCharging) {
          await forecastRepo.recordObservedValidation(
            runId: run.runId,
            observedEndSocPct: incoming.socPct.value ?? run.startSocPct,
            observedEndEpochMs: incoming.capturedAtEpochMs,
            observedDeltaSocPct: 0.0,
            validationStatus: ValidationStatus.skippedCharged,
          );
          continue;
        }

        bool hasBreak = false;
        for (int i = 1; i < windowSamples.length; i++) {
          final check = TelemetryIntervalValidator.validatePair(
            windowSamples[i - 1],
            windowSamples[i],
          );
          if (check.rejectReason != null) {
            hasBreak = true;
            break;
          }
        }

        final int horizonMs = plan.horizonMin * 60000;
        final int maxExpiryMs =
            horizonMs + TelemetryIntervalValidator.agingMaxAgeMs;
        final int elapsedMs = incoming.capturedAtEpochMs - run.createdAtEpochMs;

        if (hasBreak || elapsedMs > maxExpiryMs) {
          await forecastRepo.recordObservedValidation(
            runId: run.runId,
            observedEndSocPct: incoming.socPct.value ?? run.startSocPct,
            observedEndEpochMs: incoming.capturedAtEpochMs,
            observedDeltaSocPct: 0.0,
            validationStatus: ValidationStatus.skippedStale,
          );
          continue;
        }

        if (elapsedMs >= horizonMs && incoming.socPct.isAvailable) {
          final int obsEnd = incoming.socPct.value!;
          final double obsDelta = (run.startSocPct - obsEnd)
              .clamp(0, 100)
              .toDouble();
          await forecastRepo.recordObservedValidation(
            runId: run.runId,
            observedEndSocPct: obsEnd,
            observedEndEpochMs: incoming.capturedAtEpochMs,
            observedDeltaSocPct: obsDelta,
            validationStatus: ValidationStatus.completedClean,
            endSampleId: incoming.snapshotId,
          );
          // Do NOT update device calibration automatically here: observed SOC
          // is saved with ActivityAdherence.unconfirmed so the user can confirm
          // whether real phone usage matched the planned activities first.
          diag.record(
            timestampMs: nowMs,
            category: DiagnosticCategory.calibrationSkipped,
            code: 'AWAITING_ADHERENCE_CONFIRMATION',
            summary:
                'Observed outcome saved ($obsEnd% after ${(elapsedMs / 60000).round()}m); awaiting activity match confirmation before updating model tuning.',
          );
        }
      }
    } catch (_) {}
    return nextCal;
  }

  /// Records post-horizon user confirmation of whether real usage matched the
  /// planned workload (`Matched plan`, `Partly matched`, `Different activity`,
  /// or `I don't know`). Only `Matched plan` runs enter workload calibration.
  Future<bool> confirmRunActivityAdherence({
    required String runId,
    required ActivityAdherence adherence,
  }) async {
    if (adherence == ActivityAdherence.unconfirmed) return false;
    try {
      final forecastRepo = await _ref.read(forecastRepoProvider.future);
      final missionRepo = await _ref.read(missionRepoProvider.future);
      final sampleRepo = await _ref.read(batterySampleRepoProvider.future);
      final calRepo = await _ref.read(calibrationRepoProvider.future);
      if (forecastRepo == null ||
          missionRepo == null ||
          sampleRepo == null ||
          calRepo == null) {
        return false;
      }

      final run = await forecastRepo.getForecastRun(runId);
      if (run == null ||
          run.isSimulated ||
          run.validationStatus != ValidationStatus.completedClean ||
          run.observedEndSocPct == null ||
          run.observedEndEpochMs == null) {
        return false;
      }
      if (run.activityAdherence != ActivityAdherence.unconfirmed) {
        return false;
      }

      final int nowMs = DateTime.now().millisecondsSinceEpoch;
      await forecastRepo.recordActivityAdherence(
        runId: runId,
        adherence: adherence,
        confirmedAtEpochMs: nowMs,
      );

      final diag = _ref.read(diagnosticRingBufferProvider);
      if (!adherence.entersCalibration) {
        diag.record(
          timestampMs: nowMs,
          category: DiagnosticCategory.calibrationSkipped,
          code: 'ADHERENCE_${adherence.dbValue}',
          summary:
              'Saved observed outcome kept visible (${adherence.label}); excluded from workload calibration.',
        );
        return true;
      }

      final plan = await missionRepo.getMission(run.missionId);
      final caps = state.capabilities;
      if (plan == null || caps == null) {
        diag.record(
          timestampMs: nowMs,
          category: DiagnosticCategory.calibrationSkipped,
          code: CalibrationSkipReason.unknownWorkload.code,
          summary:
              'Confirmed adherence recorded, but plan or device capability profile was unavailable for calibration.',
        );
        return true;
      }

      final liveSamples =
          await sampleRepo.getSamplesBySource(
              TelemetrySource.liveDevice,
              limit: 250,
            )
            ..sort(
              (a, b) => a.capturedAtEpochMs.compareTo(b.capturedAtEpochMs),
            );
      final windowSamples = liveSamples
          .where(
            (s) =>
                s.capturedAtEpochMs >= run.createdAtEpochMs &&
                s.capturedAtEpochMs <= run.observedEndEpochMs!,
          )
          .toList();
      if (windowSamples.length < 2) {
        diag.record(
          timestampMs: nowMs,
          category: DiagnosticCategory.calibrationSkipped,
          code: CalibrationSkipReason.missingSoc.code,
          summary:
              'Confirmed adherence recorded, but saved start/end snapshots were no longer present for calibration.',
        );
        return true;
      }

      final startAnchor = windowSamples.firstWhere(
        (s) => s.snapshotId == run.startSampleId,
        orElse: () => windowSamples.first,
      );
      final endAnchor = windowSamples.lastWhere(
        (s) => s.snapshotId == run.endSampleId,
        orElse: () => windowSamples.last,
      );
      final currentCal =
          (await calRepo.getProfile()) ??
          state.calibration ??
          CalibrationProfile.initial(
            coarseDeviceKey: caps.coarseDeviceKey,
            updatedAtEpochMs: nowMs,
          );

      final calOutcome = CalibrationLifecycleService.evaluateWindow(
        anchor: startAnchor,
        intermediateChronological: windowSamples,
        incoming: endAnchor,
        currentProfile: currentCal,
        capabilities: caps,
        activeOrRecentPlan: plan,
        confirmedAdherence: adherence,
      );

      if (calOutcome.profileChanged) {
        await calRepo.saveProfile(calOutcome.updatedProfile);
        _cachedCalibration = calOutcome.updatedProfile;
        state = state.copyWith(calibration: calOutcome.updatedProfile);
      }
      if (calOutcome.accepted) {
        diag.record(
          timestampMs: nowMs,
          category: DiagnosticCategory.calibrationAccepted,
          code: 'CALIBRATION_UPDATED',
          summary:
              calOutcome.reasonSummary ??
              'Confirmed matched run calibrated local model.',
        );
      } else if (calOutcome.skipReason != null) {
        diag.record(
          timestampMs: nowMs,
          category: DiagnosticCategory.calibrationSkipped,
          code: calOutcome.skipReason!.code,
          summary: calOutcome.reasonSummary ?? calOutcome.skipReason!.code,
        );
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> refreshAfterDataClear() async {
    _hasRunStartupPrune = false;
    _persistedPreviousObsMs = null;
    _startupGapChecked = false;
    _activeHistoryGapMs = null;
    _cachedCalibration = null;
    _mightHavePendingValidations = true;
    _ref.read(diagnosticRingBufferProvider).clear();
    state = state.copyWith(
      mode: TelemetryMode.liveDevice,
      isStayOnSaverOn: false,
      onboardingDismissed: false,
      trailingSamples: const [],
      clearSaverTransition: true,
      clearSettingsFeedback: true,
      settingsIntentUnavailable: false,
      isFirstRunCheck: true,
      clearHistoryGap: true,
    );
    await _startLiveCoordinator();
  }

  Future<void> disposeController() async {
    try {
      WidgetsBinding.instance.removeObserver(this);
    } catch (_) {}
    await _coordinator?.stop();
    _coordinator = null;
  }
}
