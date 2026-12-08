import '../models/forecast_run.dart';
import '../models/provenance.dart';

/// Persistence port for live forecasts, timed validations, and replay runs.
abstract interface class ForecastRepository {
  Future<void> saveForecastRun(ForecastRun run);
  Future<ForecastRun?> getForecastRun(String runId);
  Future<List<ForecastRun>> listForecastHistory({
    bool? isSimulated,
    int limit = 50,
  });

  /// Returns strictly non-simulated completed validation runs (`is_simulated = 0`).
  Future<List<ForecastRun>> listMeasuredEvaluations({int limit = 50});

  /// Records observed arrival outcome for non-simulated runs only.
  Future<void> recordObservedValidation({
    required String runId,
    required int observedEndSocPct,
    required int observedEndEpochMs,
    required double observedDeltaSocPct,
    required ValidationStatus validationStatus,
    String? endSampleId,
  });

  Future<void> recordActivityAdherence({
    required String runId,
    required ActivityAdherence adherence,
    required int confirmedAtEpochMs,
  });
}
