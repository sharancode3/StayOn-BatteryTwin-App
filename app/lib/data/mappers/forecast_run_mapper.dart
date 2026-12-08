import 'dart:convert';

import '../../domain/models/forecast_run.dart';
import '../../domain/models/provenance.dart';

abstract final class ForecastRunMapper {
  static String encodeDrivers(List<UncertaintyDriverEntry> drivers) {
    return jsonEncode([
      for (final d in drivers)
        {'code': d.code, 'label': d.label, 'impactLevel': d.impactLevel},
    ]);
  }

  static List<UncertaintyDriverEntry> decodeDrivers(String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! List) {
      throw const FormatException(
        'uncertainty_drivers_json must be a JSON list',
      );
    }
    return decoded.map((item) {
      if (item is! Map) {
        throw const FormatException('Each driver entry must be an object');
      }
      return UncertaintyDriverEntry(
        code: item['code'] as String,
        label: item['label'] as String,
        impactLevel: item['impactLevel'] as String,
      );
    }).toList();
  }

  static Map<String, Object?> toRow(ForecastRun run) {
    return {
      'run_id': run.runId,
      'mission_id': run.missionId,
      'model_version': run.modelVersion,
      'run_kind': run.runKind.dbValue,
      'is_simulated': run.isSimulated ? 1 : 0,
      'provenance': run.provenance.dbValue,
      'start_sample_id': run.startSampleId,
      'start_soc_pct': run.startSocPct,
      'baseline_end_soc_pct': run.baselineEndSocPct,
      'baseline_rate_pct_per_hr': run.baselineRatePctPerHr,
      'baseline_status': run.baselineStatus,
      'twin_low_end_soc': run.twinLowEndSoc,
      'twin_base_end_soc': run.twinBaseEndSoc,
      'twin_high_end_soc': run.twinHighEndSoc,
      'risk_band': run.riskBand.dbValue,
      'confidence_band': run.confidenceBand.dbValue,
      'confidence_rationale': run.confidenceRationale,
      'uncertainty_drivers_json': encodeDrivers(run.uncertaintyDrivers),
      'observed_end_soc_pct': run.observedEndSocPct,
      'observed_end_epoch_ms': run.observedEndEpochMs,
      'observed_delta_soc_pct': run.observedDeltaSocPct,
      'validation_status': run.validationStatus.dbValue,
      'end_sample_id': run.endSampleId,
      'activity_adherence': run.activityAdherence.dbValue,
      'adherence_confirmed_at_ms': run.adherenceConfirmedAtMs,
      'created_at_epoch_ms': run.createdAtEpochMs,
    };
  }

  static ForecastRun fromRow(Map<String, Object?> row) {
    return ForecastRun(
      runId: row['run_id'] as String,
      missionId: row['mission_id'] as String,
      modelVersion: row['model_version'] as String,
      runKind: ForecastRunKind.fromDb(row['run_kind'] as String),
      isSimulated: (row['is_simulated'] as int) == 1,
      provenance: ProvenanceKind.fromDb(row['provenance'] as String),
      startSampleId: row['start_sample_id'] as String?,
      startSocPct: row['start_soc_pct'] as int,
      baselineEndSocPct: (row['baseline_end_soc_pct'] as num?)?.toDouble(),
      baselineRatePctPerHr: (row['baseline_rate_pct_per_hr'] as num?)
          ?.toDouble(),
      baselineStatus: row['baseline_status'] as String,
      twinLowEndSoc: (row['twin_low_end_soc'] as num).toDouble(),
      twinBaseEndSoc: (row['twin_base_end_soc'] as num).toDouble(),
      twinHighEndSoc: (row['twin_high_end_soc'] as num).toDouble(),
      riskBand: RiskBand.fromDb(row['risk_band'] as String),
      confidenceBand: ConfidenceBand.fromDb(row['confidence_band'] as String),
      confidenceRationale: row['confidence_rationale'] as String,
      uncertaintyDrivers: decodeDrivers(
        row['uncertainty_drivers_json'] as String,
      ),
      observedEndSocPct: row['observed_end_soc_pct'] as int?,
      observedEndEpochMs: row['observed_end_epoch_ms'] as int?,
      observedDeltaSocPct: (row['observed_delta_soc_pct'] as num?)?.toDouble(),
      validationStatus: ValidationStatus.fromDb(
        row['validation_status'] as String,
      ),
      endSampleId: row['end_sample_id'] as String?,
      activityAdherence: ActivityAdherence.fromDb(
        row['activity_adherence'] as String?,
      ),
      adherenceConfirmedAtMs: row['adherence_confirmed_at_ms'] as int?,
      createdAtEpochMs: row['created_at_epoch_ms'] as int,
    );
  }
}
