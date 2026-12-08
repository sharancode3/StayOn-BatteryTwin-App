import 'package:equatable/equatable.dart';

import 'provenance.dart';
import 'provenanced_value.dart';

/// Immutable battery telemetry reading supporting both live Android probes and
/// deterministic replay without losing provenance (`03-TRD.md` §4.2).
class TelemetrySnapshot extends Equatable {
  TelemetrySnapshot({
    required this.snapshotId,
    required this.sourceType,
    required this.capturedAtEpochMs,
    required this.elapsedRealtimeMs,
    required this.provenanceDefault,
    required this.freshnessState,
    required this.socPct,
    required this.chargeState,
    required this.plugSource,
    required this.voltageMv,
    required this.temperatureC,
    required this.chargeCounterUah,
    required this.currentNowUa,
    required this.currentAvgUa,
    required this.energyCounterNwh,
    required this.thermalSeverity,
    required this.batteryHealthCat,
    required this.cycleCount,
    required this.isOsPowerSaveMode,
    required this.networkTransport,
    required this.isCalibrationEligible,
    this.normalizationNotes,
  }) {
    if (snapshotId.trim().isEmpty) {
      throw ArgumentError.value(
        snapshotId,
        'snapshotId',
        'snapshotId cannot be empty',
      );
    }
    if (capturedAtEpochMs < 0 || elapsedRealtimeMs < 0) {
      throw ArgumentError(
        'Timestamps must be non-negative (capturedAtEpochMs=$capturedAtEpochMs, elapsedRealtimeMs=$elapsedRealtimeMs)',
      );
    }
    if (sourceType == TelemetrySource.replayScenario) {
      if (provenanceDefault != ProvenanceKind.simulated) {
        throw ArgumentError(
          'REPLAY_SCENARIO snapshot must use ProvenanceKind.simulated',
        );
      }
      if (isCalibrationEligible) {
        throw ArgumentError(
          'REPLAY_SCENARIO snapshot cannot be marked calibration-eligible',
        );
      }
      _assertNotMeasured(socPct, 'socPct');
      _assertNotMeasured(voltageMv, 'voltageMv');
      _assertNotMeasured(temperatureC, 'temperatureC');
      _assertNotMeasured(chargeCounterUah, 'chargeCounterUah');
      _assertNotMeasured(currentNowUa, 'currentNowUa');
      _assertNotMeasured(currentAvgUa, 'currentAvgUa');
      _assertNotMeasured(energyCounterNwh, 'energyCounterNwh');
    } else if (provenanceDefault != ProvenanceKind.measuredOsApi) {
      throw ArgumentError(
        'LIVE_DEVICE snapshot must use ProvenanceKind.measuredOsApi provenanceDefault',
      );
    }

    _assertUnit(socPct, DomainUnits.percent, 'socPct');
    _assertUnit(voltageMv, DomainUnits.millivolts, 'voltageMv');
    _assertUnit(temperatureC, DomainUnits.celsius, 'temperatureC');
    _assertUnit(
      chargeCounterUah,
      DomainUnits.microampHours,
      'chargeCounterUah',
    );
    _assertUnit(currentNowUa, DomainUnits.microamps, 'currentNowUa');
    _assertUnit(currentAvgUa, DomainUnits.microamps, 'currentAvgUa');
    _assertUnit(
      energyCounterNwh,
      DomainUnits.nanowattHours,
      'energyCounterNwh',
    );
    _assertUnit(cycleCount, DomainUnits.cycles, 'cycleCount');

    final socVal = socPct.value;
    if (socVal != null && (socVal < 0 || socVal > 100)) {
      throw ArgumentError.value(socVal, 'socPct', 'SOC must be in 0..100');
    }
    final voltVal = voltageMv.value;
    if (voltVal != null && (voltVal < 2000 || voltVal > 6000)) {
      throw ArgumentError.value(
        voltVal,
        'voltageMv',
        'voltageMv must be in 2000..6000 mV',
      );
    }
    final tempVal = temperatureC.value;
    if (tempVal != null && (tempVal < -20.0 || tempVal > 80.0)) {
      throw ArgumentError.value(
        tempVal,
        'temperatureC',
        'temperatureC must be in -20.0..80.0 C',
      );
    }
    final ccVal = chargeCounterUah.value;
    if (ccVal != null && ccVal <= 0) {
      throw ArgumentError.value(
        ccVal,
        'chargeCounterUah',
        'chargeCounterUah must be > 0 when available',
      );
    }
    final ecVal = energyCounterNwh.value;
    if (ecVal != null && ecVal <= 0) {
      throw ArgumentError.value(
        ecVal,
        'energyCounterNwh',
        'energyCounterNwh must be > 0 when available',
      );
    }
    final cycVal = cycleCount.value;
    if (cycVal != null && cycVal < 0) {
      throw ArgumentError.value(
        cycVal,
        'cycleCount',
        'cycleCount must be >= 0 when available',
      );
    }
  }

  static const int int32MinValue = -2147483648;
  static const int int64MinValue = -9223372036854775808;

  static void _assertNotMeasured(ProvenancedValue<Object> v, String name) {
    if (v.provenance == ProvenanceKind.measuredOsApi) {
      throw ArgumentError(
        'Replay field $name cannot carry measuredOsApi provenance',
      );
    }
  }

  static void _assertUnit(
    ProvenancedValue<Object> v,
    String expectedUnit,
    String name,
  ) {
    if (v.unit != expectedUnit) {
      throw ArgumentError(
        'Field $name expects unit "$expectedUnit", got "${v.unit}"',
      );
    }
  }

  /// Normalizes raw Android/platform primitives and sentinels (`0`, `MIN_VALUE`,
  /// impossible bounds, API gaps) into a pure [TelemetrySnapshot].
  factory TelemetrySnapshot.fromRawPlatform({
    required String snapshotId,
    required TelemetrySource sourceType,
    required int capturedAtEpochMs,
    required int elapsedRealtimeMs,
    required FreshnessState freshnessState,
    int? rawCapacityPct,
    int? extraLevel,
    int? extraScale,
    required ChargeState chargeState,
    required PlugSource plugSource,
    int? rawVoltageMv,
    double? rawTemperatureC,
    int? rawChargeCounterUah,
    int? rawCurrentNowUa,
    int? rawCurrentAvgUa,
    int? rawEnergyCounterNwh,
    ThermalSeverity? thermalSeverity,
    String? thermalUnavailableReason,
    HealthCategory? batteryHealthCat,
    int? rawCycleCount,
    String? cycleUnavailableReason,
    bool? isOsPowerSaveMode,
    required NetTransport networkTransport,
    String? networkUnavailableReason,
    bool isEmulator = false,
    bool forceCalibrationIneligible = false,
  }) {
    final bool isReplay = sourceType == TelemetrySource.replayScenario;
    final ProvenanceKind activeProvenance = isReplay
        ? ProvenanceKind.simulated
        : ProvenanceKind.measuredOsApi;
    final ConfidenceBand activeConfidence = isReplay
        ? ConfidenceBand.medium
        : ConfidenceBand.high;

    // 1. SOC %: valid zero (0..100) preserved; fallback EXTRA_LEVEL/EXTRA_SCALE.
    final List<String> notes = <String>[];
    int? resolvedSoc;
    if (rawCapacityPct != null &&
        rawCapacityPct >= 0 &&
        rawCapacityPct <= 100) {
      resolvedSoc = rawCapacityPct;
    } else if (extraLevel != null &&
        extraScale != null &&
        extraScale > 0 &&
        extraLevel >= 0) {
      final computed = ((extraLevel * 100) / extraScale).round();
      if (computed >= 0 && computed <= 100) {
        resolvedSoc = computed;
        notes.add('SOC derived from EXTRA_LEVEL/EXTRA_SCALE fallback');
      }
    }
    final socPct = resolvedSoc != null
        ? ProvenancedValue<int>(
            value: resolvedSoc,
            unit: DomainUnits.percent,
            provenance: activeProvenance,
            confidence: activeConfidence,
            sampledAtEpochMs: capturedAtEpochMs,
            freshness: freshnessState,
          )
        : ProvenancedValue<int>.unavailable(
            unit: DomainUnits.percent,
            sampledAtEpochMs: capturedAtEpochMs,
            reason: 'Missing or out-of-range battery capacity',
            freshness: freshnessState,
          );

    // 2. Voltage: 2000..5500 mV accepted; <= 0 or ambiguous <2000 rejected.
    final voltageMv =
        (rawVoltageMv != null && rawVoltageMv >= 2000 && rawVoltageMv <= 5500)
        ? ProvenancedValue<int>(
            value: rawVoltageMv,
            unit: DomainUnits.millivolts,
            provenance: activeProvenance,
            confidence: activeConfidence,
            sampledAtEpochMs: capturedAtEpochMs,
            freshness: freshnessState,
          )
        : ProvenancedValue<int>.unavailable(
            unit: DomainUnits.millivolts,
            sampledAtEpochMs: capturedAtEpochMs,
            reason: 'Voltage missing or outside valid 2000..5500 mV range',
            freshness: freshnessState,
          );

    // 3. Temperature: -20..80 C; 0.0 on AVD emulator treated as sentinel.
    final bool validTemp =
        rawTemperatureC != null &&
        rawTemperatureC.isFinite &&
        rawTemperatureC >= -20.0 &&
        rawTemperatureC <= 80.0 &&
        !(isEmulator && rawTemperatureC == 0.0);
    final temperatureC = validTemp
        ? ProvenancedValue<double>(
            value: rawTemperatureC,
            unit: DomainUnits.celsius,
            provenance: activeProvenance,
            confidence: activeConfidence,
            sampledAtEpochMs: capturedAtEpochMs,
            freshness: freshnessState,
          )
        : ProvenancedValue<double>.unavailable(
            unit: DomainUnits.celsius,
            sampledAtEpochMs: capturedAtEpochMs,
            reason: isEmulator && rawTemperatureC == 0.0
                ? 'Emulator nominal 0.0 C temperature suppressed'
                : 'Temperature missing or outside -20..80 C range',
            freshness: freshnessState,
          );

    // 4. Charge counter: <= 0 or Int.MIN_VALUE -> Unavailable.
    final bool validChargeCounter =
        rawChargeCounterUah != null &&
        rawChargeCounterUah > 0 &&
        rawChargeCounterUah != int32MinValue;
    final chargeCounterUah = validChargeCounter
        ? ProvenancedValue<int>(
            value: rawChargeCounterUah,
            unit: DomainUnits.microampHours,
            provenance: activeProvenance,
            confidence: activeConfidence,
            sampledAtEpochMs: capturedAtEpochMs,
            freshness: freshnessState,
          )
        : ProvenancedValue<int>.unavailable(
            unit: DomainUnits.microampHours,
            sampledAtEpochMs: capturedAtEpochMs,
            reason: 'CHARGE_COUNTER unsupported or sentinel <= 0 / MIN_VALUE',
            freshness: freshnessState,
          );

    // 5. Current now / average: 0, MIN_VALUE, or sub-1mA (< 1000 uA) -> Unavailable
    // so UI never displays contradictory "0 mA" beside an unavailable note.
    final bool validCurrentNow =
        rawCurrentNowUa != null &&
        rawCurrentNowUa != 0 &&
        rawCurrentNowUa != int32MinValue &&
        rawCurrentNowUa.abs() >= 1000;
    final currentNowUa = validCurrentNow
        ? ProvenancedValue<int>(
            value: rawCurrentNowUa,
            unit: DomainUnits.microamps,
            provenance: activeProvenance,
            confidence: activeConfidence,
            sampledAtEpochMs: capturedAtEpochMs,
            freshness: freshnessState,
          )
        : ProvenancedValue<int>.unavailable(
            unit: DomainUnits.microamps,
            sampledAtEpochMs: capturedAtEpochMs,
            reason:
                rawCurrentNowUa != null &&
                    rawCurrentNowUa != 0 &&
                    rawCurrentNowUa != int32MinValue &&
                    rawCurrentNowUa.abs() < 1000
                ? 'CURRENT_NOW too small to report reliably (< 1 mA)'
                : 'CURRENT_NOW unsupported or sentinel 0 / MIN_VALUE',
            freshness: freshnessState,
          );

    final bool validCurrentAvg =
        rawCurrentAvgUa != null &&
        rawCurrentAvgUa != 0 &&
        rawCurrentAvgUa != int32MinValue &&
        rawCurrentAvgUa.abs() >= 1000;
    final currentAvgUa = validCurrentAvg
        ? ProvenancedValue<int>(
            value: rawCurrentAvgUa,
            unit: DomainUnits.microamps,
            provenance: activeProvenance,
            confidence: activeConfidence,
            sampledAtEpochMs: capturedAtEpochMs,
            freshness: freshnessState,
          )
        : ProvenancedValue<int>.unavailable(
            unit: DomainUnits.microamps,
            sampledAtEpochMs: capturedAtEpochMs,
            reason:
                rawCurrentAvgUa != null &&
                    rawCurrentAvgUa != 0 &&
                    rawCurrentAvgUa != int32MinValue &&
                    rawCurrentAvgUa.abs() < 1000
                ? 'CURRENT_AVERAGE too small to report reliably (< 1 mA)'
                : 'CURRENT_AVERAGE unsupported or sentinel 0 / MIN_VALUE',
            freshness: freshnessState,
          );

    // 6. Energy counter: <= 0 or MIN_VALUE -> Unavailable.
    final bool validEnergy =
        rawEnergyCounterNwh != null &&
        rawEnergyCounterNwh > 0 &&
        rawEnergyCounterNwh != int64MinValue &&
        rawEnergyCounterNwh != int32MinValue;
    final energyCounterNwh = validEnergy
        ? ProvenancedValue<int>(
            value: rawEnergyCounterNwh,
            unit: DomainUnits.nanowattHours,
            provenance: activeProvenance,
            confidence: activeConfidence,
            sampledAtEpochMs: capturedAtEpochMs,
            freshness: freshnessState,
          )
        : ProvenancedValue<int>.unavailable(
            unit: DomainUnits.nanowattHours,
            sampledAtEpochMs: capturedAtEpochMs,
            reason: 'ENERGY_COUNTER unsupported or sentinel <= 0 / MIN_VALUE',
            freshness: freshnessState,
          );

    // 7. Thermal severity.
    final resolvedThermal = thermalSeverity ?? ThermalSeverity.unavailable;
    final thermalValue = resolvedThermal == ThermalSeverity.unavailable
        ? ProvenancedValue<ThermalSeverity>.unavailable(
            unit: DomainUnits.enumValue,
            sampledAtEpochMs: capturedAtEpochMs,
            reason:
                thermalUnavailableReason ??
                'Thermal status requires Android 10+ (API 29)',
            freshness: freshnessState,
          )
        : ProvenancedValue<ThermalSeverity>(
            value: resolvedThermal,
            unit: DomainUnits.enumValue,
            provenance: activeProvenance,
            confidence: activeConfidence,
            sampledAtEpochMs: capturedAtEpochMs,
            freshness: freshnessState,
          );

    // 8. Battery health category (never numeric SOH %).
    final resolvedHealth = batteryHealthCat ?? HealthCategory.unknown;
    final healthValue = resolvedHealth == HealthCategory.unknown
        ? ProvenancedValue<HealthCategory>.unavailable(
            unit: DomainUnits.enumValue,
            sampledAtEpochMs: capturedAtEpochMs,
            reason: 'Health category unavailable',
            freshness: freshnessState,
          )
        : ProvenancedValue<HealthCategory>(
            value: resolvedHealth,
            unit: DomainUnits.enumValue,
            provenance: activeProvenance,
            confidence: activeConfidence,
            sampledAtEpochMs: capturedAtEpochMs,
            freshness: freshnessState,
          );

    // 9. Cycle count (Android 14+; 0 preserved if explicitly supported).
    final cycleValue = (rawCycleCount != null && rawCycleCount >= 0)
        ? ProvenancedValue<int>(
            value: rawCycleCount,
            unit: DomainUnits.cycles,
            provenance: activeProvenance,
            confidence: activeConfidence,
            sampledAtEpochMs: capturedAtEpochMs,
            freshness: freshnessState,
          )
        : ProvenancedValue<int>.unavailable(
            unit: DomainUnits.cycles,
            sampledAtEpochMs: capturedAtEpochMs,
            reason:
                cycleUnavailableReason ??
                'Cycle count requires Android 14+ or OEM exposure',
            freshness: freshnessState,
          );

    // 10. Network transport.
    final netValue = networkTransport == NetTransport.unavailable
        ? ProvenancedValue<NetTransport>.unavailable(
            unit: DomainUnits.enumValue,
            sampledAtEpochMs: capturedAtEpochMs,
            reason: networkUnavailableReason ?? 'Network transport unavailable',
            freshness: freshnessState,
          )
        : ProvenancedValue<NetTransport>(
            value: networkTransport,
            unit: DomainUnits.enumValue,
            provenance: activeProvenance,
            confidence: activeConfidence,
            sampledAtEpochMs: capturedAtEpochMs,
            freshness: freshnessState,
          );

    // Single-sample eligibility baseline (continuity across interval checked by
    // TelemetryIntervalValidator before updating calibration).
    final bool sampleEligible =
        !forceCalibrationIneligible &&
        !isReplay &&
        freshnessState != FreshnessState.stale &&
        plugSource == PlugSource.unplugged &&
        chargeState != ChargeState.charging &&
        chargeState != ChargeState.full &&
        socPct.isAvailable;

    return TelemetrySnapshot(
      snapshotId: snapshotId,
      sourceType: sourceType,
      capturedAtEpochMs: capturedAtEpochMs,
      elapsedRealtimeMs: elapsedRealtimeMs,
      provenanceDefault: activeProvenance,
      freshnessState: freshnessState,
      socPct: socPct,
      chargeState: ProvenancedValue<ChargeState>(
        value: chargeState,
        unit: DomainUnits.enumValue,
        provenance: activeProvenance,
        confidence: activeConfidence,
        sampledAtEpochMs: capturedAtEpochMs,
        freshness: freshnessState,
      ),
      plugSource: ProvenancedValue<PlugSource>(
        value: plugSource,
        unit: DomainUnits.enumValue,
        provenance: activeProvenance,
        confidence: activeConfidence,
        sampledAtEpochMs: capturedAtEpochMs,
        freshness: freshnessState,
      ),
      voltageMv: voltageMv,
      temperatureC: temperatureC,
      chargeCounterUah: chargeCounterUah,
      currentNowUa: currentNowUa,
      currentAvgUa: currentAvgUa,
      energyCounterNwh: energyCounterNwh,
      thermalSeverity: thermalValue,
      batteryHealthCat: healthValue,
      cycleCount: cycleValue,
      isOsPowerSaveMode: isOsPowerSaveMode == null
          ? ProvenancedValue<bool>.unavailable(
              unit: DomainUnits.boolean,
              sampledAtEpochMs: capturedAtEpochMs,
              reason: 'System Battery Saver state unavailable on this device',
              freshness: freshnessState,
            )
          : ProvenancedValue<bool>(
              value: isOsPowerSaveMode,
              unit: DomainUnits.boolean,
              provenance: activeProvenance,
              confidence: activeConfidence,
              sampledAtEpochMs: capturedAtEpochMs,
              freshness: freshnessState,
            ),
      networkTransport: netValue,
      isCalibrationEligible: sampleEligible,
      normalizationNotes: notes.isEmpty ? null : notes.join('; '),
    );
  }

  final String snapshotId;
  final TelemetrySource sourceType;
  final int capturedAtEpochMs;
  final int elapsedRealtimeMs;
  final ProvenanceKind provenanceDefault;
  final FreshnessState freshnessState;
  final ProvenancedValue<int> socPct;
  final ProvenancedValue<ChargeState> chargeState;
  final ProvenancedValue<PlugSource> plugSource;
  final ProvenancedValue<int> voltageMv;
  final ProvenancedValue<double> temperatureC;
  final ProvenancedValue<int> chargeCounterUah;
  final ProvenancedValue<int> currentNowUa;
  final ProvenancedValue<int> currentAvgUa;
  final ProvenancedValue<int> energyCounterNwh;
  final ProvenancedValue<ThermalSeverity> thermalSeverity;
  final ProvenancedValue<HealthCategory> batteryHealthCat;
  final ProvenancedValue<int> cycleCount;
  final ProvenancedValue<bool> isOsPowerSaveMode;
  final ProvenancedValue<NetTransport> networkTransport;
  final bool isCalibrationEligible;
  final String? normalizationNotes;

  bool get isChargingOrPlugged {
    final c = chargeState.value;
    final p = plugSource.value;
    return c == ChargeState.charging ||
        c == ChargeState.full ||
        (p != null && p != PlugSource.unplugged);
  }

  @override
  List<Object?> get props => [
    snapshotId,
    sourceType,
    capturedAtEpochMs,
    elapsedRealtimeMs,
    provenanceDefault,
    freshnessState,
    socPct,
    chargeState,
    plugSource,
    voltageMv,
    temperatureC,
    chargeCounterUah,
    currentNowUa,
    currentAvgUa,
    energyCounterNwh,
    thermalSeverity,
    batteryHealthCat,
    cycleCount,
    isOsPowerSaveMode,
    networkTransport,
    isCalibrationEligible,
    normalizationNotes,
  ];
}
