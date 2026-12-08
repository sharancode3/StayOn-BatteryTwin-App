import 'dart:math' as math;

import '../models/mission_plan.dart';
import '../models/provenance.dart';
import '../models/telemetry_snapshot.dart';
import 'model_constants.dart';

/// Optional signal-quality modifier aligned to `03-TRD.md` §8 (`1.0 / 1.35 / 2.0`).
enum SignalQuality {
  good(BtHybridConstants.signalGoodMult),
  moderate(BtHybridConstants.signalModerateMult),
  weakRetrying(BtHybridConstants.signalWeakMult);

  const SignalQuality(this.multiplier);
  final double multiplier;
}

/// Decomposed per-segment subsystem power priors (`mW`) before `alphaDev` and
/// low-SOC scaling.
class SegmentSubsystemPower {
  const SegmentSubsystemPower({
    required this.baseMw,
    required this.displayMw,
    required this.cpuMw,
    required this.networkMw,
    required this.locationMw,
    required this.cameraMw,
    required this.thermalMultiplier,
  });

  final double baseMw;
  final double displayMw;
  final double cpuMw;
  final double networkMw;
  final double locationMw;
  final double cameraMw;
  final double thermalMultiplier;

  double get unscaledSubsystemSumMw =>
      baseMw + displayMw + cpuMw + networkMw + locationMw + cameraMw;

  double nominalPowerMw(double alphaDev) =>
      alphaDev * unscaledSubsystemSumMw * thermalMultiplier;
}

/// Approved cold-start workload subsystem mW catalog (`03-TRD.md` §8).
/// All figures represent cold-start literature-grounded priors, never hardware
/// ground truth.
abstract final class WorkloadCatalog {
  static double basePowerMw(NetworkSignalTier netTier) {
    return switch (netTier) {
      NetworkSignalTier.wifiGood || NetworkSignalTier.offline => 80.0,
      NetworkSignalTier.fourGGood ||
      NetworkSignalTier.fiveGGood ||
      NetworkSignalTier.cellularWeak => 160.0,
    };
  }

  static double displayPowerMw(
    MissionTaskType taskType,
    BrightnessTier brightness,
  ) {
    if (taskType == MissionTaskType.standby) return 0.0;
    return switch (brightness) {
      BrightnessTier.low => 350.0,
      BrightnessTier.medium => 650.0,
      BrightnessTier.high => 1150.0,
    };
  }

  static double cpuPowerMw(MissionTaskType taskType) {
    return switch (taskType) {
      MissionTaskType.standby => 30.0,
      MissionTaskType.voiceAudio => 180.0,
      MissionTaskType.socialBrowsing => 380.0,
      MissionTaskType.streaming => 520.0,
      MissionTaskType.navigation => 550.0,
      MissionTaskType.cameraVideo => 900.0,
    };
  }

  static double networkPowerMw(
    MissionTaskType taskType,
    NetworkSignalTier netTier, {
    SignalQuality? signalOverride,
  }) {
    final double netBase = switch (netTier) {
      NetworkSignalTier.offline => 0.0,
      NetworkSignalTier.wifiGood => 280.0,
      NetworkSignalTier.fourGGood => 520.0,
      NetworkSignalTier.fiveGGood || NetworkSignalTier.cellularWeak => 780.0,
    };
    if (netBase == 0.0) return 0.0;

    final double taskScale = switch (taskType) {
      MissionTaskType.voiceAudio || MissionTaskType.standby => 0.30,
      MissionTaskType.navigation ||
      MissionTaskType.cameraVideo ||
      MissionTaskType.streaming ||
      MissionTaskType.socialBrowsing => 1.00,
    };

    final double gammaSig =
        signalOverride?.multiplier ??
        switch (netTier) {
          NetworkSignalTier.cellularWeak => BtHybridConstants.signalWeakMult,
          NetworkSignalTier.wifiGood ||
          NetworkSignalTier.fourGGood ||
          NetworkSignalTier.fiveGGood ||
          NetworkSignalTier.offline => BtHybridConstants.signalGoodMult,
        };

    return netBase * taskScale * gammaSig;
  }

  static double locationPowerMw(MissionTaskType taskType) {
    return taskType == MissionTaskType.navigation ? 350.0 : 0.0;
  }

  static double cameraPowerMw(CameraTier cameraTier) {
    return switch (cameraTier) {
      CameraTier.none => 0.0,
      CameraTier.photoPreview => 950.0,
      CameraTier.video1080p => 1800.0,
      CameraTier.video4k => 2850.0,
    };
  }

  /// Approved piecewise thermal multiplier (`03-TRD.md` §8):
  /// - `1.00` (`NONE`/`LIGHT` & `10 <= T <= 38 C`)
  /// - `1.08` (`MODERATE` or `38 < T <= 42 C` or `0 <= T < 10 C`)
  /// - `1.18` (`SEVERE`+ or `T > 42 C` or `T < 0 C`)
  static double thermalMultiplier({
    required ThermalAssumption segmentAssumption,
    required TelemetrySnapshot snapshot,
  }) {
    final double fromAssumption = switch (segmentAssumption) {
      ThermalAssumption.coolNormal => BtHybridConstants.thermalNominalMult,
      ThermalAssumption.warmOutdoor => BtHybridConstants.thermalModerateMult,
      ThermalAssumption.hotThrottling => BtHybridConstants.thermalSevereMult,
    };

    double fromSeverity = BtHybridConstants.thermalNominalMult;
    final sev = snapshot.thermalSeverity.value;
    if (sev != null) {
      fromSeverity = switch (sev) {
        ThermalSeverity.none ||
        ThermalSeverity.light ||
        ThermalSeverity.unavailable => BtHybridConstants.thermalNominalMult,
        ThermalSeverity.moderate => BtHybridConstants.thermalModerateMult,
        ThermalSeverity.severe ||
        ThermalSeverity.critical => BtHybridConstants.thermalSevereMult,
      };
    }

    double fromTemp = BtHybridConstants.thermalNominalMult;
    final tempC = snapshot.temperatureC.value;
    if (tempC != null) {
      if (tempC > 42.0 || tempC < 0.0) {
        fromTemp = BtHybridConstants.thermalSevereMult;
      } else if (tempC > 38.0 || tempC < 10.0) {
        fromTemp = BtHybridConstants.thermalModerateMult;
      }
    }

    return math.max(fromAssumption, math.max(fromSeverity, fromTemp));
  }

  /// Approved low-SOC nonlinearity (`03-TRD.md` §8): applies only when
  /// `SOC_t < 20%` and heavy load `P > 3000 mW`, clamped to `[1.0, 1.30]`.
  static double lowSocMultiplier({
    required double currentSocPct,
    required double nominalPowerMw,
  }) {
    if (currentSocPct >= BtHybridConstants.lowSocThresholdPct ||
        nominalPowerMw <= BtHybridConstants.lowSocHeavyLoadMw) {
      return 1.0;
    }
    final raw =
        1.0 +
        BtHybridConstants.lowSocMaxPenaltyDelta *
            ((BtHybridConstants.lowSocThresholdPct - currentSocPct) /
                BtHybridConstants.lowSocThresholdPct);
    return raw.clamp(1.0, BtHybridConstants.lowSocMaxMult);
  }

  static SegmentSubsystemPower segmentPower({
    required MissionSegment segment,
    required TelemetrySnapshot snapshot,
    SignalQuality? signalOverride,
  }) {
    return SegmentSubsystemPower(
      baseMw: basePowerMw(segment.networkSignalTier),
      displayMw: displayPowerMw(segment.taskType, segment.brightnessTier),
      cpuMw: cpuPowerMw(segment.taskType),
      networkMw: networkPowerMw(
        segment.taskType,
        segment.networkSignalTier,
        signalOverride: signalOverride,
      ),
      locationMw: locationPowerMw(segment.taskType),
      cameraMw: cameraPowerMw(segment.cameraTier),
      thermalMultiplier: thermalMultiplier(
        segmentAssumption: segment.thermalAssumption,
        snapshot: snapshot,
      ),
    );
  }
}
