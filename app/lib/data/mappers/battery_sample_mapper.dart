import '../../domain/models/provenance.dart';
import '../../domain/models/provenanced_value.dart';
import '../../domain/models/telemetry_snapshot.dart';

abstract final class BatterySampleMapper {
  static Map<String, Object?> toRow(TelemetrySnapshot s) {
    return {
      'sample_id': s.snapshotId,
      'captured_at_epoch_ms': s.capturedAtEpochMs,
      'elapsed_realtime_ms': s.elapsedRealtimeMs,
      'source_type': s.sourceType.dbValue,
      'provenance_default': s.provenanceDefault.dbValue,
      'freshness_state': s.freshnessState.dbValue,
      'soc_pct': s.socPct.value,
      'charge_state': (s.chargeState.value ?? ChargeState.unknown).dbValue,
      'plug_source': (s.plugSource.value ?? PlugSource.unknown).dbValue,
      'voltage_mv': s.voltageMv.value,
      'temperature_c': s.temperatureC.value,
      'charge_counter_uah': s.chargeCounterUah.value,
      'current_now_ua': s.currentNowUa.value,
      'energy_counter_nwh': s.energyCounterNwh.value,
      'thermal_severity':
          (s.thermalSeverity.value ?? ThermalSeverity.unavailable).dbValue,
      'battery_health_cat':
          (s.batteryHealthCat.value ?? HealthCategory.unknown).dbValue,
      'cycle_count': s.cycleCount.value,
      'is_os_power_save': (s.isOsPowerSaveMode.value ?? false) ? 1 : 0,
      'network_transport':
          (s.networkTransport.value ?? NetTransport.unavailable).dbValue,
      'is_calibration_eligible': s.isCalibrationEligible ? 1 : 0,
    };
  }

  static TelemetrySnapshot fromRow(Map<String, Object?> row) {
    final sourceType = TelemetrySource.fromDb(row['source_type'] as String);
    final provenanceDefault = ProvenanceKind.fromDb(
      row['provenance_default'] as String,
    );
    final freshness = FreshnessState.fromDb(row['freshness_state'] as String);
    final ts = row['captured_at_epoch_ms'] as int;
    final conf = sourceType == TelemetrySource.replayScenario
        ? ConfidenceBand.medium
        : ConfidenceBand.high;

    ProvenancedValue<T> wrap<T extends Object>(
      T? val,
      String unit,
      String unavailableReason,
    ) {
      if (val == null) {
        return ProvenancedValue<T>.unavailable(
          unit: unit,
          sampledAtEpochMs: ts,
          reason: unavailableReason,
          freshness: freshness,
        );
      }
      return ProvenancedValue<T>(
        value: val,
        unit: unit,
        provenance: provenanceDefault,
        confidence: conf,
        sampledAtEpochMs: ts,
        freshness: freshness,
      );
    }

    final thermal = ThermalSeverity.fromDb(row['thermal_severity'] as String);
    final health = HealthCategory.fromDb(row['battery_health_cat'] as String);
    final transport = NetTransport.fromDb(row['network_transport'] as String);

    return TelemetrySnapshot(
      snapshotId: row['sample_id'] as String,
      sourceType: sourceType,
      capturedAtEpochMs: ts,
      elapsedRealtimeMs: row['elapsed_realtime_ms'] as int,
      provenanceDefault: provenanceDefault,
      freshnessState: freshness,
      socPct: wrap<int>(
        row['soc_pct'] as int?,
        DomainUnits.percent,
        'SOC unavailable in stored sample',
      ),
      chargeState: ProvenancedValue<ChargeState>(
        value: ChargeState.fromDb(row['charge_state'] as String),
        unit: DomainUnits.enumValue,
        provenance: provenanceDefault,
        confidence: conf,
        sampledAtEpochMs: ts,
        freshness: freshness,
      ),
      plugSource: ProvenancedValue<PlugSource>(
        value: PlugSource.fromDb(row['plug_source'] as String),
        unit: DomainUnits.enumValue,
        provenance: provenanceDefault,
        confidence: conf,
        sampledAtEpochMs: ts,
        freshness: freshness,
      ),
      voltageMv: wrap<int>(
        row['voltage_mv'] as int?,
        DomainUnits.millivolts,
        'Voltage unavailable in stored sample',
      ),
      temperatureC: wrap<double>(
        (row['temperature_c'] as num?)?.toDouble(),
        DomainUnits.celsius,
        'Temperature unavailable in stored sample',
      ),
      chargeCounterUah: wrap<int>(
        row['charge_counter_uah'] as int?,
        DomainUnits.microampHours,
        'CHARGE_COUNTER unavailable in stored sample',
      ),
      currentNowUa: wrap<int>(
        row['current_now_ua'] as int?,
        DomainUnits.microamps,
        'CURRENT_NOW unavailable in stored sample',
      ),
      currentAvgUa: ProvenancedValue<int>.unavailable(
        unit: DomainUnits.microamps,
        sampledAtEpochMs: ts,
        reason: 'CURRENT_AVERAGE is transient and not stored in archive',
        freshness: freshness,
      ),
      energyCounterNwh: wrap<int>(
        row['energy_counter_nwh'] as int?,
        DomainUnits.nanowattHours,
        'ENERGY_COUNTER unavailable in stored sample',
      ),
      thermalSeverity: thermal == ThermalSeverity.unavailable
          ? ProvenancedValue<ThermalSeverity>.unavailable(
              unit: DomainUnits.enumValue,
              sampledAtEpochMs: ts,
              reason: 'Thermal severity unavailable at capture',
              freshness: freshness,
            )
          : ProvenancedValue<ThermalSeverity>(
              value: thermal,
              unit: DomainUnits.enumValue,
              provenance: provenanceDefault,
              confidence: conf,
              sampledAtEpochMs: ts,
              freshness: freshness,
            ),
      batteryHealthCat: health == HealthCategory.unknown
          ? ProvenancedValue<HealthCategory>.unavailable(
              unit: DomainUnits.enumValue,
              sampledAtEpochMs: ts,
              reason: 'Health category unknown at capture',
              freshness: freshness,
            )
          : ProvenancedValue<HealthCategory>(
              value: health,
              unit: DomainUnits.enumValue,
              provenance: provenanceDefault,
              confidence: conf,
              sampledAtEpochMs: ts,
              freshness: freshness,
            ),
      cycleCount: wrap<int>(
        row['cycle_count'] as int?,
        DomainUnits.cycles,
        'Cycle count unavailable in stored sample',
      ),
      isOsPowerSaveMode: ProvenancedValue<bool>(
        value: (row['is_os_power_save'] as int) == 1,
        unit: DomainUnits.boolean,
        provenance: provenanceDefault,
        confidence: conf,
        sampledAtEpochMs: ts,
        freshness: freshness,
      ),
      networkTransport: transport == NetTransport.unavailable
          ? ProvenancedValue<NetTransport>.unavailable(
              unit: DomainUnits.enumValue,
              sampledAtEpochMs: ts,
              reason: 'Network transport unavailable at capture',
              freshness: freshness,
            )
          : ProvenancedValue<NetTransport>(
              value: transport,
              unit: DomainUnits.enumValue,
              provenance: provenanceDefault,
              confidence: conf,
              sampledAtEpochMs: ts,
              freshness: freshness,
            ),
      isCalibrationEligible: (row['is_calibration_eligible'] as int) == 1,
    );
  }
}
