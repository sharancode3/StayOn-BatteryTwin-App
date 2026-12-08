/// Locked numeric parameters for `bt-hybrid-v1.0` pinned directly to
/// `03-TRD.md` §8, `05-data-model.md` §5.1, and `08-research-model-evaluation.md` §4.2.
abstract final class BtHybridConstants {
  static const String modelVersion = 'bt-hybrid-v1.0';
  static const int defaultSeed = 20261205;

  // Stage 0 — Conventional BaselinePredictor (`03-TRD.md` §8)
  static const double baselineEwmaLambda = 0.30;
  static const double baselineMinRatePctPerHr = 0.5;
  static const double baselineMaxRatePctPerHr = 45.0;
  static const int baselineMinCounterSpanMs = 3 * 60 * 1000;
  static const int baselineMinPctOnlySpanMs = 10 * 60 * 1000;
  static const double baselinePctOnlyMinDeltaPct = 1.0;
  static const double baselineFreshCounterSpread = 0.20;
  static const double baselineAgingOrPctSpread = 0.35;

  // Stage 1 — Effective Energy Normalization (`03-TRD.md` §8)
  static const double defaultEffectiveEnergyMwh = 18000.0;
  static const double minEffectiveEnergyMwh = 5000.0;
  static const double maxEffectiveEnergyMwh = 40000.0;
  static const double energyEwmaLambda = 0.25;
  static const double fallbackNominalVoltageV = 3.85;
  static const int energyRefinementMinSocPct = 40;

  // Stage 1 — Thermal & Low-SOC Multipliers (`03-TRD.md` §8)
  static const double thermalNominalMult = 1.00;
  static const double thermalModerateMult = 1.08;
  static const double thermalSevereMult = 1.18;
  static const double lowSocThresholdPct = 20.0;
  static const double lowSocHeavyLoadMw = 3000.0;
  static const double lowSocMaxPenaltyDelta = 0.30;
  static const double lowSocMaxMult = 1.30;

  // Stage 1 — Network Signal Multipliers (`03-TRD.md` §8)
  static const double signalGoodMult = 1.00;
  static const double signalModerateMult = 1.35;
  static const double signalWeakMult = 2.00;

  // Stage 2 — Calibration Gates & EWMA (`03-TRD.md` §8, `05-data-model.md` §5.1)
  static const double calibLambda = 0.20;
  static const double minAlphaDev = 0.50;
  static const double maxAlphaDev = 2.00;
  static const int calibMinSpanWithCounterMs = 5 * 60 * 1000;
  static const int calibMinSpanPctOnlyMs = 15 * 60 * 1000;
  static const int calibMaxSpanMs = 120 * 60 * 1000;
  static const int calibMinChargeDeltaUah = 50000; // 50 mAh
  static const int calibMinPctOnlyDeltaSoc = 2; // >= 2% approved resolution

  // Stage 2 — Stratified LHS Uncertainty (`03-TRD.md` §8, `08-research-model-evaluation.md` §4.2)
  static const int lhsSampleCount = 250;
  static const double sigmaPriorColdStart = 0.28;
  static const double shrinkageN0 = 5.0;
  static const double sigmaCtxWifiOrOffline = 0.08;
  static const double sigmaCtxGoodCellular = 0.14;
  static const double sigmaCtxWeakCellular = 0.18;
  static const double missingChargeCounterSpreadMult = 1.15;
  static const double staleHistorySpreadMult = 1.50;
  static const double lhsMinMultiplier = 0.55;
  static const double lhsMaxMultiplier = 1.65;
  static const double comfortMarginPct = 5.0;
}
