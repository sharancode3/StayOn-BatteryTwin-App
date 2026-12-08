import 'package:equatable/equatable.dart';

import '../models/calibration_profile.dart';
import '../models/device_capability_profile.dart';
import '../models/forecast_run.dart';
import '../models/mission_plan.dart';
import '../models/recommendation_decision.dart';

/// Anonymized export package prepared only upon explicit user request (`WF-12`).
class SanitizedEvidenceExport extends Equatable {
  const SanitizedEvidenceExport({
    required this.exportedAtEpochMs,
    required this.capabilityProfile,
    required this.calibrationProfile,
    required this.missions,
    required this.forecastRuns,
    required this.decisions,
  });

  final int exportedAtEpochMs;
  final DeviceCapabilityProfile? capabilityProfile;
  final CalibrationProfile? calibrationProfile;
  final List<MissionPlan> missions;
  final List<ForecastRun> forecastRuns;
  final List<RecommendationDecision> decisions;

  @override
  List<Object?> get props => [
    exportedAtEpochMs,
    capabilityProfile,
    calibrationProfile,
    missions,
    forecastRuns,
    decisions,
  ];
}

/// Lifecycle, retention, sanitized export, and atomic erasure controls.
abstract interface class LocalDataAdminRepository {
  static const int thirtyDaysMs = 30 * 24 * 60 * 60 * 1000;

  Future<int> runRetentionPrune({required int nowEpochMs});

  Future<void> clearAllLocalData({
    required String coarseDeviceKey,
    required int nowEpochMs,
  });

  Future<SanitizedEvidenceExport> prepareSanitizedExport({
    required int exportedAtEpochMs,
    bool includeSimulated = true,
  });
}
