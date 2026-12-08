import '../models/device_capability_profile.dart';
import '../models/provenance.dart';
import '../models/provenanced_value.dart';
import '../models/telemetry_snapshot.dart';

/// OS-agnostic telemetry port implemented identically by the native Android
/// adapter (`LIVE_DEVICE`) and deterministic replay (`REPLAY_SCENARIO`).
abstract interface class TelemetryPort {
  Future<DeviceCapabilityProfile> probeCapabilities();

  Future<TelemetrySnapshot> getSnapshot({
    DeviceCapabilityProfile? capabilities,
  });

  Stream<TelemetrySnapshot> observeChanges();
}

/// Derives instantaneous discharge power (`mW`) strictly when voltage, current,
/// hardware support, plug state, and polarity convention are consistent (`03-TRD.md` §3.2).
abstract final class PowerDerivation {
  static const int minPlausibleCurrentUa = 10000; // 10 mA

  static ProvenancedValue<double> deriveValidatedInstantPowerMw({
    required TelemetrySnapshot snapshot,
    required DeviceCapabilityProfile capabilities,
  }) {
    final int ts = snapshot.capturedAtEpochMs;
    if (snapshot.sourceType != TelemetrySource.liveDevice) {
      return ProvenancedValue<double>.unavailable(
        unit: DomainUnits.milliwatts,
        sampledAtEpochMs: ts,
        reason: 'Instant power derived from live OS counters only',
        freshness: snapshot.freshnessState,
      );
    }
    if (!capabilities.supportsCurrentNow ||
        !snapshot.currentNowUa.isAvailable) {
      return ProvenancedValue<double>.unavailable(
        unit: DomainUnits.milliwatts,
        sampledAtEpochMs: ts,
        reason: 'CURRENT_NOW unsupported or sentinel on this handset',
        freshness: snapshot.freshnessState,
      );
    }
    if (!snapshot.voltageMv.isAvailable) {
      return ProvenancedValue<double>.unavailable(
        unit: DomainUnits.milliwatts,
        sampledAtEpochMs: ts,
        reason: 'Battery voltage unavailable',
        freshness: snapshot.freshnessState,
      );
    }
    if (capabilities.currentSignConvention == CurrentSignConvention.unknown) {
      return ProvenancedValue<double>.unavailable(
        unit: DomainUnits.milliwatts,
        sampledAtEpochMs: ts,
        reason:
            'Current sign polarity not yet verified against unplugged state',
        freshness: snapshot.freshnessState,
      );
    }

    final int currentUa = snapshot.currentNowUa.value!;
    final int voltageMv = snapshot.voltageMv.value!;
    if (currentUa.abs() <= minPlausibleCurrentUa) {
      return ProvenancedValue<double>.unavailable(
        unit: DomainUnits.milliwatts,
        sampledAtEpochMs: ts,
        reason: 'Current magnitude <= 10 mA noise floor',
        freshness: snapshot.freshnessState,
      );
    }

    if (snapshot.plugSource.value == PlugSource.unplugged) {
      final bool expectedNegative =
          capabilities.currentSignConvention ==
          CurrentSignConvention.negativeIsDischarge;
      final bool matchesSign = expectedNegative ? currentUa < 0 : currentUa > 0;
      if (!matchesSign) {
        return ProvenancedValue<double>.unavailable(
          unit: DomainUnits.milliwatts,
          sampledAtEpochMs: ts,
          reason: 'CURRENT_NOW sign contradicted unplugged discharge state',
          freshness: snapshot.freshnessState,
        );
      }
    }

    final double mw = (currentUa.abs() * voltageMv) / 1000000.0;
    return ProvenancedValue<double>.measured(
      value: mw,
      unit: DomainUnits.milliwatts,
      sampledAtEpochMs: ts,
      freshness: snapshot.freshnessState,
      confidence: ConfidenceBand.medium,
    );
  }
}
