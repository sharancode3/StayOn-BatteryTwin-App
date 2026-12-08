import '../../domain/forecast/forecast_models.dart';
import '../../domain/models/calibration_profile.dart';
import '../../domain/models/device_capability_profile.dart';
import '../../domain/models/provenance.dart';
import '../../domain/models/provenanced_value.dart';
import '../../domain/models/telemetry_snapshot.dart';

/// Centralized formatting utilities enforcing unit clarity, tabular spacing,
/// explicit `Unavailable on this device` phrasing, and TalkBack strings (`06-ui-ux-spec.md`).
abstract final class BatteryFormatters {
  static String formatSocDisplay(ProvenancedValue<int>? soc) {
    if (soc == null || !soc.isAvailable) return '-- %';
    return '${soc.value}%';
  }

  static String formatSocSemantics(ProvenancedValue<int>? soc) {
    if (soc == null || !soc.isAvailable) {
      return 'Battery level unavailable';
    }
    return '${soc.value} percent, ${soc.provenance.label}';
  }

  static String formatVoltageDisplay(ProvenancedValue<int>? mv) {
    if (mv == null || !mv.isAvailable) return 'Unavailable';
    return '${_formatCommaInt(mv.value!)} mV';
  }

  static String formatVoltageSemantics(ProvenancedValue<int>? mv) {
    if (mv == null || !mv.isAvailable) {
      return 'Voltage unavailable on this device';
    }
    return '${mv.value} millivolts, ${mv.provenance.label}';
  }

  static String formatTempDisplay(ProvenancedValue<double>? c) {
    if (c == null || !c.isAvailable) return 'Unavailable';
    return '${c.value!.toStringAsFixed(1)} °C';
  }

  static String formatTempSemantics(ProvenancedValue<double>? c) {
    if (c == null || !c.isAvailable) {
      return 'Battery temperature unavailable on this device';
    }
    return '${c.value!.toStringAsFixed(1)} degrees Celsius, ${c.provenance.label}';
  }

  static String formatCurrentMaDisplay(ProvenancedValue<int>? ua) {
    if (ua == null || !ua.isAvailable) return 'Unavailable';
    final ma = (ua.value! / 1000.0).round();
    if (ma == 0) return 'Unavailable';
    return '${ma > 0 ? '+' : ''}$ma mA';
  }

  static String formatChargeCounterMahDisplay(ProvenancedValue<int>? uah) {
    if (uah == null || !uah.isAvailable) return 'Unavailable';
    final mah = (uah.value! / 1000.0).round();
    return '${_formatCommaInt(mah)} mAh';
  }

  static String formatEnergyWhDisplay(ProvenancedValue<int>? nwh) {
    if (nwh == null || !nwh.isAvailable) return 'Unavailable';
    final wh = nwh.value! / 1e9;
    return '${wh.toStringAsFixed(2)} Wh';
  }

  static String formatPowerMwDisplay(ProvenancedValue<double>? mw) {
    if (mw == null || !mw.isAvailable) return 'Unavailable';
    return '${mw.value!.round()} mW';
  }

  static String formatMinutesShort(int minutes) {
    if (minutes < 60) return '$minutes min';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    if (m == 0) return '${h}h';
    return '${h}h ${m}m';
  }

  static String formatTteRange(BaselineProjection? baseline) {
    if (baseline == null ||
        !baseline.isAvailable ||
        baseline.tteLowHours == null ||
        baseline.tteHighHours == null) {
      return 'Unavailable';
    }
    final lowMin = (baseline.tteLowHours! * 60.0).round().clamp(0, 9999);
    final highMin = (baseline.tteHighHours! * 60.0).round().clamp(0, 9999);
    return '~${formatMinutesShort(lowMin)} – ${formatMinutesShort(highMin)}';
  }

  static String formatRelativeAge(int? capturedAtEpochMs, int nowEpochMs) {
    if (capturedAtEpochMs == null || capturedAtEpochMs <= 0) {
      return 'No sample timestamp';
    }
    final diffSec = ((nowEpochMs - capturedAtEpochMs) / 1000).floor();
    if (diffSec < 15) return 'Updated just now';
    if (diffSec < 60) return 'Updated ${diffSec}s ago';
    final diffMin = diffSec ~/ 60;
    if (diffMin < 60) return 'Updated ${diffMin}m ago';
    final diffHours = diffMin ~/ 60;
    final remMin = diffMin % 60;
    return remMin == 0
        ? 'Updated ${diffHours}h ago'
        : 'Updated ${diffHours}h ${remMin}m ago';
  }

  static String formatSystemSaverState(ProvenancedValue<bool>? saver) {
    if (saver == null || !saver.isAvailable || saver.value == null) {
      return 'Unavailable';
    }
    return saver.value! ? 'On' : 'Off';
  }

  static String summarizeCapabilitiesPlain(
    DeviceCapabilityProfile? caps,
    TelemetrySnapshot? snap,
  ) {
    if (caps == null) {
      return 'Still probing which battery signals this device supports.';
    }
    final hasBasic = snap?.socPct.isAvailable == true;
    final hasChargeCounter =
        caps.supportsChargeCounter ||
        snap?.chargeCounterUah.isAvailable == true;
    final hasCurrent =
        caps.supportsCurrentNow || snap?.currentNowUa.isAvailable == true;

    if (!hasBasic) {
      return 'Battery readings unavailable here — you can still plan or try a sample scenario.';
    }
    if (hasChargeCounter && hasCurrent) {
      return 'Battery percentage, charge counter, and live current reading available.';
    }
    if (hasChargeCounter) {
      return 'Basic battery data and charge counter available; detailed current reading unavailable.';
    }
    return 'Basic battery data available; detailed current reading unavailable.';
  }

  static String formatCalibrationSummary(CalibrationProfile? cal) {
    if (cal == null || cal.sampleCountN == 0) {
      return 'Uncalibrated prior (N_cal = 0)';
    }
    return 'Calibrated (${cal.sampleCountN} windows • alpha_dev = ${cal.alphaDev.toStringAsFixed(2)})';
  }

  /// Derives cautious observable cues without naming third-party apps or
  /// fabricating per-app Watt-hour figures (`Ma et al. 2013` / `AppScope`).
  static List<String> summarizeDrainCues({
    required TelemetrySnapshot? snapshot,
    required BaselineProjection? baseline,
  }) {
    if (snapshot == null) return const [];
    if (snapshot.isChargingOrPlugged) {
      return const [
        'Device is currently plugged in; unplugged drain signals resume on unplug.',
      ];
    }

    final List<String> cues = <String>[];
    final temp = snapshot.temperatureC.value;
    final thermal = snapshot.thermalSeverity.value;
    if (thermal == ThermalSeverity.moderate ||
        thermal == ThermalSeverity.severe ||
        thermal == ThermalSeverity.critical) {
      cues.add(
        'Elevated OS thermal status (${thermal!.label}) can increase leakage & throttling load.',
      );
    } else if (temp != null && temp >= 36.0) {
      cues.add(
        'Warm battery pack (${temp.toStringAsFixed(1)} °C) associated with heavier active draw.',
      );
    }

    final net = snapshot.networkTransport.value;
    if (net == NetTransport.cellular) {
      cues.add(
        'Active cellular radio transport — weak signal or uploads raise tail draw.',
      );
    } else if (net == NetTransport.wifi) {
      cues.add('Wi-Fi transport active.');
    }

    final rate = baseline?.ratePctPerHr;
    if (rate != null && rate >= 15.0) {
      cues.add(
        'Elevated recent unplugged slope (${rate.toStringAsFixed(1)}%/h observed rate).',
      );
    } else if (baseline == null || !baseline.isAvailable) {
      cues.add(
        'Recent unplugged slope unavailable yet; open Plan for an active projection.',
      );
    }

    if (cues.isEmpty) {
      cues.add(
        'No elevated pack temperature or rapid unplugged drain spike observed.',
      );
    }
    return cues;
  }

  static String _formatCommaInt(int value) {
    final s = value.abs().toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) {
        buf.write(',');
      }
      buf.write(s[i]);
    }
    return value < 0 ? '-${buf.toString()}' : buf.toString();
  }
}
