import 'dart:convert';

import '../models/forecast_run.dart';
import '../models/mission_plan.dart';
import '../models/recommendation_decision.dart';
import '../repositories/local_data_admin_repository.dart';
import 'evidence_evaluator.dart';

/// Pure-Dart JSON and CSV serializer for user-approved evidence exports (`WF-12`
/// & `09-backend-privacy-security.md`).
///
/// Strictly partitions `measuredRuns` vs `simulatedRuns`, tags every entity with
/// provenance & units, uses only coarse device metadata, and omits all forbidden
/// hardware/personal identifiers.
abstract final class EvidenceExportSerializer {
  static const List<String> forbiddenFieldTokens = [
    'imei',
    'android_id',
    'ad_id',
    'advertising_id',
    'serial_number',
    'bssid',
    'ssid',
    'latitude',
    'longitude',
    'installed_packages',
    'package_name',
    'password',
    'access_token',
    'secret_key',
  ];

  static String toSanitizedJson(SanitizedEvidenceExport bundle) {
    final measured = bundle.forecastRuns.where((r) => !r.isSimulated).toList();
    final simulated = bundle.forecastRuns.where((r) => r.isSimulated).toList();
    final missionsById = {for (final m in bundle.missions) m.missionId: m};
    final legacyExcludedCount = measured
        .where(
          (r) => EvidenceEvaluator.isLegacySyntheticPassiveRun(
            run: r,
            mission: missionsById[r.missionId],
          ),
        )
        .length;

    final payload = <String, Object?>{
      'schema_version': 1,
      'app': 'Stay On: A BatteryTwin',
      'exported_at_epoch_ms': bundle.exportedAtEpochMs,
      'exported_at_iso': DateTime.fromMillisecondsSinceEpoch(
        bundle.exportedAtEpochMs,
        isUtc: true,
      ).toIso8601String(),
      'privacy_scope':
          'Local anonymized telemetry summary with personal hardware identifiers, network names, coordinates, and app lists omitted.',
      'units': const {
        'soc_pct': '%',
        'delta_soc_pct': '%-points',
        'effective_energy_mwh': 'mWh',
        'alpha_dev': 'dimensionless scalar [0.5, 2.0]',
        'horizon_min': 'minutes',
      },
      'device_capabilities': bundle.capabilityProfile == null
          ? null
          : {
              'coarse_device_key': bundle.capabilityProfile!.coarseDeviceKey,
              'supports_charge_counter':
                  bundle.capabilityProfile!.supportsChargeCounter,
              'supports_current_now':
                  bundle.capabilityProfile!.supportsCurrentNow,
              'supports_energy_counter':
                  bundle.capabilityProfile!.supportsEnergyCounter,
              'supports_thermal_status':
                  bundle.capabilityProfile!.supportsThermalStatus,
              'supports_cycle_count':
                  bundle.capabilityProfile!.supportsCycleCount,
              'current_sign_convention':
                  bundle.capabilityProfile!.currentSignConvention.dbValue,
            },
      'calibration_profile': bundle.calibrationProfile == null
          ? null
          : {
              'coarse_device_key': bundle.calibrationProfile!.coarseDeviceKey,
              'model_version': bundle.calibrationProfile!.modelVersion,
              'alpha_dev': bundle.calibrationProfile!.alphaDev,
              'sample_count_n': bundle.calibrationProfile!.sampleCountN,
              'residual_ema_pct': bundle.calibrationProfile!.residualEmaPct,
              'residual_std_pct': bundle.calibrationProfile!.residualStdPct,
              'effective_energy_mwh':
                  bundle.calibrationProfile!.effectiveEnergyMwh,
              'last_skip_reason': bundle.calibrationProfile!.lastSkipReason,
            },
      'partitions': {
        'measured_run_count': measured.length,
        'simulated_run_count': simulated.length,
        'excluded_legacy_passive_count': legacyExcludedCount,
      },
      'measured_runs': measured
          .map((r) => _serializeRun(r, missionsById[r.missionId]))
          .toList(),
      'simulated_runs': simulated
          .map((r) => _serializeRun(r, missionsById[r.missionId]))
          .toList(),
      'missions': bundle.missions.map(_serializeMission).toList(),
      'recommendation_decisions': bundle.decisions
          .map(_serializeDecision)
          .toList(),
    };

    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  static String toSanitizedCsv(SanitizedEvidenceExport bundle) {
    final buf = StringBuffer();
    buf.writeln(
      'partition_group,run_id,mission_id,run_kind,is_simulated,is_legacy_unverified,'
      'provenance,model_version,validation_status,activity_adherence,coarse_device_key,start_soc_pct,'
      'twin_low_end_soc_pct,twin_base_end_soc_pct,twin_high_end_soc_pct,'
      'baseline_end_soc_pct,observed_end_soc_pct,observed_delta_soc_pct,'
      'risk_band,confidence_band,created_at_iso',
    );

    final String coarseKey =
        bundle.capabilityProfile?.coarseDeviceKey ??
        bundle.calibrationProfile?.coarseDeviceKey ??
        'UNKNOWN_DEVICE';
    final missionsById = {for (final m in bundle.missions) m.missionId: m};

    for (final run in bundle.forecastRuns) {
      final isLegacy = EvidenceEvaluator.isLegacySyntheticPassiveRun(
        run: run,
        mission: missionsById[run.missionId],
      );
      final group = run.isSimulated
          ? 'SIMULATED_REPLAY'
          : (isLegacy ? 'LEGACY_PASSIVE_UNVERIFIED' : 'MEASURED_PHONE');
      final createdIso = DateTime.fromMillisecondsSinceEpoch(
        run.createdAtEpochMs,
        isUtc: true,
      ).toIso8601String();
      buf.writeln(
        [
          _csv(group),
          _csv(run.runId),
          _csv(run.missionId),
          _csv(run.runKind.dbValue),
          run.isSimulated ? '1' : '0',
          isLegacy ? '1' : '0',
          _csv(run.provenance.dbValue),
          _csv(run.modelVersion),
          _csv(run.validationStatus.dbValue),
          _csv(run.activityAdherence.dbValue),
          _csv(coarseKey),
          run.startSocPct.toString(),
          run.twinLowEndSoc.toStringAsFixed(2),
          run.twinBaseEndSoc.toStringAsFixed(2),
          run.twinHighEndSoc.toStringAsFixed(2),
          run.baselineEndSocPct?.toStringAsFixed(2) ?? '',
          run.observedEndSocPct?.toString() ?? '',
          run.observedDeltaSocPct?.toStringAsFixed(2) ?? '',
          _csv(run.riskBand.dbValue),
          _csv(run.confidenceBand.dbValue),
          _csv(createdIso),
        ].join(','),
      );
    }
    return buf.toString();
  }

  static bool containsForbiddenFields(String serializedText) {
    final lower = serializedText.toLowerCase();
    for (final token in forbiddenFieldTokens) {
      if (lower.contains(token)) return true;
    }
    return false;
  }

  static Map<String, Object?> _serializeRun(
    ForecastRun r,
    MissionPlan? mission,
  ) {
    final bool isLegacy = EvidenceEvaluator.isLegacySyntheticPassiveRun(
      run: r,
      mission: mission,
    );
    return {
      'partition_group': r.isSimulated
          ? 'SIMULATED_REPLAY'
          : (isLegacy ? 'LEGACY_PASSIVE_UNVERIFIED' : 'MEASURED_PHONE'),
      'run_id': r.runId,
      'mission_id': r.missionId,
      'run_kind': r.runKind.dbValue,
      'is_simulated': r.isSimulated,
      'is_legacy_unverified': isLegacy,
      'provenance': r.provenance.dbValue,
      'model_version': r.modelVersion,
      'validation_status': r.validationStatus.dbValue,
      'activity_adherence': r.activityAdherence.dbValue,
      'adherence_confirmed_at_ms': r.adherenceConfirmedAtMs,
      'end_sample_id': r.endSampleId,
      'start_soc_pct': r.startSocPct,
      'baseline_end_soc_pct': r.baselineEndSocPct,
      'baseline_rate_pct_per_hr': r.baselineRatePctPerHr,
      'twin_low_end_soc_pct': r.twinLowEndSoc,
      'twin_base_end_soc_pct': r.twinBaseEndSoc,
      'twin_high_end_soc_pct': r.twinHighEndSoc,
      'observed_end_soc_pct': r.observedEndSocPct,
      'observed_end_epoch_ms': r.observedEndEpochMs,
      'observed_delta_soc_pct': r.observedDeltaSocPct,
      'risk_band': r.riskBand.dbValue,
      'confidence_band': r.confidenceBand.dbValue,
      'created_at_epoch_ms': r.createdAtEpochMs,
    };
  }

  static Map<String, Object?> _serializeMission(MissionPlan m) => {
    'mission_id': m.missionId,
    'title': m.title,
    'is_preset': m.isPreset,
    'horizon_min': m.horizonMin,
    'reserve_soc_pct': m.reserveSocPct,
    'segments': [
      for (final s in m.segments)
        {
          'seq_order': s.seqOrder,
          'task_type': s.taskType.dbValue,
          'duration_min': s.durationMin,
          'priority': s.priority.dbValue,
          'brightness_tier': s.brightnessTier.dbValue,
          'network_signal_tier': s.networkSignalTier.dbValue,
          'camera_tier': s.cameraTier.dbValue,
          'thermal_assumption': s.thermalAssumption.dbValue,
        },
    ],
  };

  static Map<String, Object?> _serializeDecision(RecommendationDecision d) => {
    'decision_id': d.decisionId,
    'forecast_run_id': d.forecastRunId,
    'action_code': d.actionCode,
    'action_tier': d.actionTier.dbValue,
    'provenance': d.provenance.dbValue,
    'tradeoff_summary': d.tradeoffSummary,
    'benefit_direction': d.benefitDirection,
    'delta_base_soc_simulated_pct': d.deltaBaseSocSimulated,
    'simulated_risk_band': d.simulatedRiskBand?.dbValue,
    'decision_status': d.decisionStatus.dbValue,
    'user_confirmed_at_ms': d.userConfirmedAtMs,
    'reverted_at_ms': d.revertedAtMs,
  };

  static String _csv(String val) {
    if (val.contains(',') || val.contains('"') || val.contains('\n')) {
      return '"${val.replaceAll('"', '""')}"';
    }
    return val;
  }
}
