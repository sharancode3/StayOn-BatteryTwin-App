import '../models/provenance.dart';
import '../models/telemetry_snapshot.dart';

/// Persistence port for normalized live and replay battery snapshots.
abstract interface class BatterySampleRepository {
  /// Inserts [snapshot] if approved sample spacing (`>= 10s` or state/SOC
  /// transition) is satisfied. Returns `true` if persisted, `false` if skipped.
  Future<bool> insertSample(TelemetrySnapshot snapshot);

  /// Returns the latest sample optionally filtered by [sourceType].
  Future<TelemetrySnapshot?> getLatestSample({TelemetrySource? sourceType});

  /// Returns the latest continuous, unplugged, non-stale `LIVE_DEVICE` window
  /// within `[sinceEpochMs, untilEpochMs]`, cutting off at any charging,
  /// reboot, wall-clock jump, or stale break.
  Future<List<TelemetrySnapshot>> getTrailingLiveUnpluggedWindow({
    required int sinceEpochMs,
    required int untilEpochMs,
  });

  /// Returns recent calibration-eligible `LIVE_DEVICE` candidate samples
  /// ordered chronologically (`REPLAY_SCENARIO` rows are structurally excluded).
  Future<List<TelemetrySnapshot>> getCalibrationEligibleSamples({
    required int sinceEpochMs,
    int limit = 100,
  });

  /// Returns stored snapshots explicitly partitioned by [sourceType].
  Future<List<TelemetrySnapshot>> getSamplesBySource(
    TelemetrySource sourceType, {
    int limit = 200,
  });

  /// Deletes samples older than [cutoffEpochMs] unless referenced by an
  /// active `TIMED_VALIDATION` forecast run. Returns deleted row count.
  Future<int> pruneExpiredSamples({required int cutoffEpochMs});
}
