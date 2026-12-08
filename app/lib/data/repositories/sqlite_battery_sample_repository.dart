import '../../domain/models/provenance.dart';
import '../../domain/models/telemetry_snapshot.dart';
import '../../domain/repositories/battery_sample_repository.dart';
import '../../domain/validators/telemetry_interval_validator.dart';
import '../db/stay_on_sql_executor.dart';
import '../mappers/battery_sample_mapper.dart';

class SqliteBatterySampleRepository implements BatterySampleRepository {
  const SqliteBatterySampleRepository(this._db);

  static const int minSamplingIntervalMs = 10 * 1000;

  final StayOnSqlDatabase _db;

  @override
  Future<bool> insertSample(TelemetrySnapshot snapshot) async {
    final latest = await getLatestSample(sourceType: snapshot.sourceType);
    if (latest != null) {
      final dtMs = (snapshot.capturedAtEpochMs - latest.capturedAtEpochMs)
          .abs();
      final unchangedState =
          snapshot.socPct.value == latest.socPct.value &&
          snapshot.chargeState.value == latest.chargeState.value &&
          snapshot.plugSource.value == latest.plugSource.value;
      if (dtMs < minSamplingIntervalMs && unchangedState) {
        return false;
      }
    }

    final row = BatterySampleMapper.toRow(snapshot);
    await _db.rawInsert(
      '''
INSERT OR REPLACE INTO battery_samples (
  sample_id,
  captured_at_epoch_ms,
  elapsed_realtime_ms,
  source_type,
  provenance_default,
  freshness_state,
  soc_pct,
  charge_state,
  plug_source,
  voltage_mv,
  temperature_c,
  charge_counter_uah,
  current_now_ua,
  energy_counter_nwh,
  thermal_severity,
  battery_health_cat,
  cycle_count,
  is_os_power_save,
  network_transport,
  is_calibration_eligible
) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
''',
      [
        row['sample_id'],
        row['captured_at_epoch_ms'],
        row['elapsed_realtime_ms'],
        row['source_type'],
        row['provenance_default'],
        row['freshness_state'],
        row['soc_pct'],
        row['charge_state'],
        row['plug_source'],
        row['voltage_mv'],
        row['temperature_c'],
        row['charge_counter_uah'],
        row['current_now_ua'],
        row['energy_counter_nwh'],
        row['thermal_severity'],
        row['battery_health_cat'],
        row['cycle_count'],
        row['is_os_power_save'],
        row['network_transport'],
        row['is_calibration_eligible'],
      ],
    );
    return true;
  }

  @override
  Future<TelemetrySnapshot?> getLatestSample({
    TelemetrySource? sourceType,
  }) async {
    final List<Map<String, Object?>> rows;
    if (sourceType == null) {
      rows = await _db.rawQuery(
        'SELECT * FROM battery_samples ORDER BY captured_at_epoch_ms DESC LIMIT 1;',
      );
    } else {
      rows = await _db.rawQuery(
        'SELECT * FROM battery_samples WHERE source_type = ? ORDER BY captured_at_epoch_ms DESC LIMIT 1;',
        [sourceType.dbValue],
      );
    }
    if (rows.isEmpty) return null;
    return BatterySampleMapper.fromRow(rows.first);
  }

  @override
  Future<List<TelemetrySnapshot>> getTrailingLiveUnpluggedWindow({
    required int sinceEpochMs,
    required int untilEpochMs,
  }) async {
    final rows = await _db.rawQuery(
      '''
SELECT * FROM battery_samples
WHERE source_type = 'LIVE_DEVICE'
  AND captured_at_epoch_ms BETWEEN ? AND ?
ORDER BY captured_at_epoch_ms DESC;
''',
      [sinceEpochMs, untilEpochMs],
    );

    if (rows.isEmpty) return const [];

    final descending = rows.map(BatterySampleMapper.fromRow).toList();
    final latest = descending.first;
    if (latest.isChargingOrPlugged ||
        latest.freshnessState == FreshnessState.stale ||
        !latest.socPct.isAvailable) {
      return const [];
    }

    final List<TelemetrySnapshot> contiguousReversed = [latest];
    for (int i = 1; i < descending.length; i++) {
      final earlier = descending[i];
      final later = contiguousReversed.last;
      final check = TelemetryIntervalValidator.validatePair(earlier, later);
      if (!check.isFreshForBaseline) {
        break;
      }
      contiguousReversed.add(earlier);
    }

    return contiguousReversed.reversed.toList();
  }

  @override
  Future<List<TelemetrySnapshot>> getCalibrationEligibleSamples({
    required int sinceEpochMs,
    int limit = 100,
  }) async {
    final rows = await _db.rawQuery(
      '''
SELECT * FROM battery_samples
WHERE source_type = 'LIVE_DEVICE'
  AND is_calibration_eligible = 1
  AND plug_source = 'unplugged'
  AND captured_at_epoch_ms >= ?
ORDER BY captured_at_epoch_ms ASC
LIMIT ?;
''',
      [sinceEpochMs, limit],
    );
    return rows.map(BatterySampleMapper.fromRow).toList();
  }

  @override
  Future<List<TelemetrySnapshot>> getSamplesBySource(
    TelemetrySource sourceType, {
    int limit = 200,
  }) async {
    final rows = await _db.rawQuery(
      '''
SELECT * FROM battery_samples
WHERE source_type = ?
ORDER BY captured_at_epoch_ms DESC
LIMIT ?;
''',
      [sourceType.dbValue, limit],
    );
    return rows.map(BatterySampleMapper.fromRow).toList();
  }

  @override
  Future<int> pruneExpiredSamples({required int cutoffEpochMs}) async {
    return _db.rawDelete(
      '''
DELETE FROM battery_samples
WHERE captured_at_epoch_ms < ?
  AND sample_id NOT IN (
    SELECT start_sample_id FROM forecast_runs
    WHERE start_sample_id IS NOT NULL
      AND run_kind = 'TIMED_VALIDATION'
  )
  AND sample_id NOT IN (
    SELECT last_clean_sample_id FROM calibration_profiles
    WHERE last_clean_sample_id IS NOT NULL
  );
''',
      [cutoffEpochMs],
    );
  }
}
