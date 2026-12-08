import 'dart:async';

import 'package:flutter/widgets.dart';

import '../data/preferences/stay_on_preferences.dart';
import '../domain/models/device_capability_profile.dart';
import '../domain/models/telemetry_snapshot.dart';
import '../domain/ports/safe_action_port.dart';
import '../domain/ports/telemetry_port.dart';
import '../domain/validators/telemetry_interval_validator.dart';

typedef SnapshotCallback =
    FutureOr<void> Function(
      TelemetrySnapshot snapshot,
      DeviceCapabilityProfile capabilities,
      IntervalValidationResult? intervalFromPrevious,
    );

/// Foreground-reactive lifecycle controller honoring `03-TRD.md` §7:
/// - `10s` polling in Normal mode, `60s` in Stay On Saver mode
/// - Caches static capability profiles for [capabilityRefreshWindow] unless forced
/// - Registers `EventChannel` only while active in foreground and cancels on pause
/// - Deduplicates simultaneous timer/broadcast timestamps and preserves cold-start
///   interval checks against the latest persisted sample (`WF-08`/`WF-11`).
class LifecycleTelemetryCoordinator with WidgetsBindingObserver {
  LifecycleTelemetryCoordinator({
    required this.telemetryPort,
    required this.safeActionPort,
    required this.preferences,
    this.onSnapshotObserved,
    this.onResumedHook,
    DeviceCapabilityProfile? initialCapabilities,
    TelemetrySnapshot? initialLastSnapshot,
    this.capabilityRefreshWindow = const Duration(hours: 24),
    int Function()? clockNowMs,
  }) : _cachedCapabilities = initialCapabilities,
       _lastProbeClockMs = initialCapabilities?.probedAtEpochMs,
       _lastSnapshot = initialLastSnapshot,
       _clockNowMs =
           clockNowMs ?? (() => DateTime.now().millisecondsSinceEpoch);

  final TelemetryPort telemetryPort;
  final SafeActionPort safeActionPort;
  final StayOnPreferencesStore preferences;
  final SnapshotCallback? onSnapshotObserved;
  final FutureOr<void> Function()? onResumedHook;
  final Duration capabilityRefreshWindow;
  final int Function() _clockNowMs;

  Timer? _pollTimer;
  StreamSubscription<TelemetrySnapshot>? _eventSub;
  bool _isStarted = false;
  bool _isPaused = false;
  SelfPollingMode _pollingMode = SelfPollingMode.normal;
  DeviceCapabilityProfile? _cachedCapabilities;
  int? _lastProbeClockMs;
  TelemetrySnapshot? _lastSnapshot;
  TelemetrySnapshot? _lastSessionSample;
  IntervalValidationResult? _lastIntervalCheck;
  int? _lastObservedClockMs;
  Future<void> _serialChain = Future<void>.value();

  bool get isPollingActive => _pollTimer != null && _pollTimer!.isActive;
  bool get hasActiveEventStream => _eventSub != null;
  SelfPollingMode get pollingMode => _pollingMode;
  DeviceCapabilityProfile? get latestCapabilities => _cachedCapabilities;
  TelemetrySnapshot? get latestSnapshot => _lastSnapshot;
  IntervalValidationResult? get lastIntervalCheck => _lastIntervalCheck;
  int? get lastObservedClockMs => _lastObservedClockMs;

  Future<void> startForeground({bool attachObserver = true}) async {
    if (attachObserver) {
      WidgetsBinding.instance.addObserver(this);
    }
    _isStarted = true;
    _isPaused = false;

    final selfSaver = await preferences.getSelfSaverEnabled();
    _pollingMode = selfSaver ? SelfPollingMode.saver : SelfPollingMode.normal;
    await safeActionPort.setSelfPollingMode(_pollingMode);

    await _refreshOnce(forceCapabilityProbe: false);
    _startTimersAndStream();
  }

  Future<void> stop({bool detachObserver = true}) async {
    _isStarted = false;
    _cancelTimersAndStream();
    if (detachObserver) {
      WidgetsBinding.instance.removeObserver(this);
    }
  }

  /// Immediate app-only self-control (`WF-09`): updates Stay On's foreground
  /// polling interval (`10s` <-> `60s`) and preference. Updates background
  /// JobScheduler constraints only when a periodic check-in job is actually scheduled.
  Future<ActionExecutionResult> setStayOnSaverEnabled(bool enabled) async {
    final nextMode = enabled ? SelfPollingMode.saver : SelfPollingMode.normal;
    _pollingMode = nextMode;
    await preferences.setSelfSaverEnabled(enabled);

    final pollRes = await safeActionPort.setSelfPollingMode(nextMode);
    if (safeActionPort is LifecyclePort) {
      try {
        final meta = await (safeActionPort as LifecyclePort)
            .getLastBackgroundRunMeta();
        if (meta.isScheduled) {
          await safeActionPort.updateSelfWorkConstraints(
            requiresCharging: enabled,
          );
        }
      } catch (_) {}
    }

    if (_isStarted && !_isPaused) {
      _restartPollTimer();
    }
    return pollRes;
  }

  Future<TelemetrySnapshot?> refreshNow({bool reprobeCapabilities = true}) =>
      _refreshOnce(forceCapabilityProbe: reprobeCapabilities);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_isStarted) return;
    switch (state) {
      case AppLifecycleState.resumed:
        if (_isPaused) {
          _isPaused = false;
          unawaited(_onResumed());
        }
        break;
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _isPaused = true;
        _cancelTimersAndStream();
        break;
    }
  }

  Future<void> _onResumed() async {
    if (onResumedHook != null) {
      await onResumedHook!();
    }
    await _refreshOnce(forceCapabilityProbe: false);
    if (_isStarted && !_isPaused) {
      _startTimersAndStream();
    }
  }

  void _startTimersAndStream() {
    _cancelTimersAndStream();
    _eventSub = telemetryPort.observeChanges().listen((snapshot) {
      unawaited(_enqueueProcess(snapshot));
    });
    _restartPollTimer();
  }

  void _restartPollTimer() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(
      Duration(seconds: _pollingMode.intervalSeconds),
      (_) {
        if (_isStarted && !_isPaused) {
          unawaited(_refreshOnce(forceCapabilityProbe: false));
        }
      },
    );
  }

  void _cancelTimersAndStream() {
    _pollTimer?.cancel();
    _pollTimer = null;
    unawaited(_eventSub?.cancel());
    _eventSub = null;
  }

  bool _shouldProbeCapabilities({required bool force}) {
    if (force || _cachedCapabilities == null) return true;
    final cached = _cachedCapabilities!;
    if (cached.coarseDeviceKey == 'UNPROBED_DEVICE' ||
        cached.probedAtEpochMs <= 0) {
      return true;
    }
    final int lastProbeMs = _lastProbeClockMs ?? cached.probedAtEpochMs;
    final int ageMs = _clockNowMs() - lastProbeMs;
    return ageMs > capabilityRefreshWindow.inMilliseconds;
  }

  Future<TelemetrySnapshot?> _refreshOnce({
    required bool forceCapabilityProbe,
  }) async {
    if (_shouldProbeCapabilities(force: forceCapabilityProbe)) {
      _cachedCapabilities = await telemetryPort.probeCapabilities();
      _lastProbeClockMs = _clockNowMs();
    }
    final caps = _cachedCapabilities!;
    final snap = await telemetryPort.getSnapshot(capabilities: caps);
    await _enqueueProcess(snap, alreadyProbedCaps: caps);
    return snap;
  }

  Future<void> _enqueueProcess(
    TelemetrySnapshot incoming, {
    DeviceCapabilityProfile? alreadyProbedCaps,
  }) {
    final next = _serialChain.then(
      (_) => _processIncomingSnapshot(
        incoming,
        alreadyProbedCaps: alreadyProbedCaps,
      ),
    );
    _serialChain = next.catchError((_) {});
    return next;
  }

  Future<void> _processIncomingSnapshot(
    TelemetrySnapshot incoming, {
    DeviceCapabilityProfile? alreadyProbedCaps,
  }) async {
    DeviceCapabilityProfile? caps = alreadyProbedCaps ?? _cachedCapabilities;
    if (caps == null) {
      caps = await telemetryPort.probeCapabilities();
      _cachedCapabilities = caps;
      _lastProbeClockMs = _clockNowMs();
    }

    // Deduplicate simultaneous broadcast/timer events carrying an identical
    // wall-clock timestamp and monotonic elapsed uptime.
    final prevSession = _lastSessionSample;
    if (prevSession != null &&
        incoming.capturedAtEpochMs == prevSession.capturedAtEpochMs &&
        incoming.elapsedRealtimeMs == prevSession.elapsedRealtimeMs) {
      return;
    }

    final prev = _lastSnapshot;
    IntervalValidationResult? intervalCheck;
    if (prev != null) {
      intervalCheck = TelemetryIntervalValidator.validatePair(prev, incoming);
    }

    _lastSnapshot = incoming;
    _lastSessionSample = incoming;
    _lastIntervalCheck = intervalCheck;
    _lastObservedClockMs = _clockNowMs();
    await onSnapshotObserved?.call(incoming, caps, intervalCheck);
  }
}
