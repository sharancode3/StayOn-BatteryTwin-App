import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/evidence/diagnostic_ring_buffer.dart';
import '../../../domain/evidence/evidence_evaluator.dart';
import '../../../domain/evidence/evidence_export_serializer.dart';
import '../../../domain/evidence/routine_pattern_learner.dart';
import '../../../domain/models/calibration_profile.dart';
import '../../../domain/models/device_capability_profile.dart';
import '../../../domain/models/forecast_run.dart';
import '../../../domain/models/mission_plan.dart';
import '../../../domain/models/provenance.dart';
import '../../../domain/ports/evidence_export_port.dart';
import '../../../platform/android_telemetry_adapter.dart';
import '../../alerts/presentation/alerts_controller.dart';
import '../../mission/presentation/mission_twin_controller.dart';
import '../../settings/presentation/settings_controller.dart';
import '../../shell/application/app_services_provider.dart';
import '../../shell/presentation/shell_state_providers.dart';
import '../../telemetry/presentation/battery_center_controller.dart';
import '../../what_if/presentation/what_if_controller.dart';

class EvidenceSummaryData extends Equatable {
  const EvidenceSummaryData({
    required this.calibration,
    required this.capabilities,
    required this.measuredRuns,
    this.legacyPassiveRuns = const [],
    required this.simulatedRuns,
    this.missionsById = const {},
    required this.metrics,
    required this.liveSampleCount,
    required this.replaySampleCount,
    required this.diagnostics,
    required this.dbAvailable,
    this.learnedRoutines = const [],
  });

  final CalibrationProfile? calibration;
  final DeviceCapabilityProfile? capabilities;
  final List<ForecastRun> measuredRuns;
  final List<ForecastRun> legacyPassiveRuns;
  final List<ForecastRun> simulatedRuns;
  final Map<String, MissionPlan> missionsById;
  final MeasuredEvidenceMetrics metrics;
  final int liveSampleCount;
  final int replaySampleCount;
  final List<DiagnosticEntry> diagnostics;
  final bool dbAvailable;
  final List<LearnedRoutinePattern> learnedRoutines;

  @override
  List<Object?> get props => [
    calibration,
    capabilities,
    measuredRuns,
    legacyPassiveRuns,
    simulatedRuns,
    missionsById,
    metrics,
    liveSampleCount,
    replaySampleCount,
    diagnostics,
    dbAvailable,
    learnedRoutines,
  ];
}

final evidenceSummaryProvider = FutureProvider<EvidenceSummaryData>((
  ref,
) async {
  final adminRepo = await ref.watch(localDataAdminRepoProvider.future);
  final liveCal = ref.watch(
    batteryCenterControllerProvider.select((s) => s.calibration),
  );
  final liveCaps = ref.watch(
    batteryCenterControllerProvider.select((s) => s.capabilities),
  );
  final diagEntries = ref
      .watch(diagnosticRingBufferProvider)
      .recentDescending(limit: 20);

  if (adminRepo == null) {
    final metrics = EvidenceEvaluator.compute(
      measuredRuns: const [],
      simulatedRuns: const [],
      calibration: liveCal,
      capabilities: liveCaps,
    );
    final trailingCount = ref
        .read(batteryCenterControllerProvider)
        .trailingSamples
        .length;
    return EvidenceSummaryData(
      calibration: liveCal,
      capabilities: liveCaps,
      measuredRuns: const [],
      legacyPassiveRuns: const [],
      simulatedRuns: const [],
      missionsById: const {},
      metrics: metrics,
      liveSampleCount: trailingCount,
      replaySampleCount: 0,
      diagnostics: diagEntries,
      dbAvailable: false,
    );
  }

  final calRepo = await ref.watch(calibrationRepoProvider.future);
  final capRepo = await ref.watch(deviceCapabilityRepoProvider.future);
  final missionRepo = await ref.watch(missionRepoProvider.future);
  final forecastRepo = await ref.watch(forecastRepoProvider.future);
  final sampleRepo = await ref.watch(batterySampleRepoProvider.future);
  final routineRepo = await ref.watch(learnedRoutineRepoProvider.future);

  final cal = await calRepo?.getProfile() ?? liveCal;
  final cap = await capRepo?.getProfile() ?? liveCaps;
  final allNonSimulated =
      await forecastRepo?.listForecastHistory(isSimulated: false, limit: 50) ??
      const [];
  final simulated =
      await forecastRepo?.listForecastHistory(isSimulated: true, limit: 50) ??
      const [];

  final Map<String, MissionPlan> missionsById = {};
  if (missionRepo != null) {
    final active = await missionRepo.listActiveMissions();
    for (final m in active) {
      missionsById[m.missionId] = m;
    }
    for (final r in [...allNonSimulated, ...simulated]) {
      if (!missionsById.containsKey(r.missionId)) {
        final missing = await missionRepo.getMission(r.missionId);
        if (missing != null) {
          missionsById[missing.missionId] = missing;
        }
      }
    }
  }

  final List<ForecastRun> confirmedMeasured = [];
  final List<ForecastRun> legacyPassive = [];
  for (final r in allNonSimulated) {
    if (EvidenceEvaluator.isLegacySyntheticPassiveRun(
      run: r,
      mission: missionsById[r.missionId],
    )) {
      legacyPassive.add(r);
    } else {
      confirmedMeasured.add(r);
    }
  }

  final liveSamples =
      await sampleRepo?.getSamplesBySource(
        TelemetrySource.liveDevice,
        limit: 200,
      ) ??
      const [];
  final replaySamples =
      await sampleRepo?.getSamplesBySource(
        TelemetrySource.replayScenario,
        limit: 200,
      ) ??
      const [];

  final metrics = EvidenceEvaluator.compute(
    measuredRuns: allNonSimulated,
    simulatedRuns: simulated,
    calibration: cal,
    capabilities: cap,
    missionsById: missionsById,
  );
  final persistedRoutines =
      await routineRepo?.listPatterns(includeDeleted: true) ?? const [];
  final learnedRoutines = RoutinePatternLearner.detectPatterns(
    measuredRuns: confirmedMeasured,
    missionsById: missionsById,
    persistedOverrides: persistedRoutines,
  );

  return EvidenceSummaryData(
    calibration: cal,
    capabilities: cap,
    measuredRuns: confirmedMeasured,
    legacyPassiveRuns: legacyPassive,
    simulatedRuns: simulated,
    missionsById: Map.unmodifiable(missionsById),
    metrics: metrics,
    liveSampleCount: liveSamples.length,
    replaySampleCount: replaySamples.length,
    diagnostics: diagEntries,
    dbAvailable: true,
    learnedRoutines: learnedRoutines,
  );
});

class EvidenceActionState extends Equatable {
  const EvidenceActionState({
    this.isBusy = false,
    this.statusMessage,
    this.lastExportedFileName,
  });

  final bool isBusy;
  final String? statusMessage;
  final String? lastExportedFileName;

  EvidenceActionState copyWith({
    bool? isBusy,
    String? statusMessage,
    String? lastExportedFileName,
  }) {
    return EvidenceActionState(
      isBusy: isBusy ?? this.isBusy,
      statusMessage: statusMessage ?? this.statusMessage,
      lastExportedFileName: lastExportedFileName ?? this.lastExportedFileName,
    );
  }

  @override
  List<Object?> get props => [isBusy, statusMessage, lastExportedFileName];
}

final evidenceActionControllerProvider =
    StateNotifierProvider<EvidenceActionController, EvidenceActionState>((ref) {
      return EvidenceActionController(ref);
    });

class EvidenceActionController extends StateNotifier<EvidenceActionState> {
  EvidenceActionController(this._ref) : super(const EvidenceActionState());

  final Ref _ref;

  Future<ExportExecutionResult> exportSanitizedEvidence({
    required bool asCsv,
    required ExportMode mode,
  }) async {
    state = state.copyWith(
      isBusy: true,
      statusMessage: 'Preparing local sanitized export...',
    );

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    try {
      final adminRepo = await _ref.read(localDataAdminRepoProvider.future);
      if (adminRepo == null) {
        const res = ExportExecutionResult(
          status: ExportStatus.failed,
          message: 'Local SQLite storage unavailable for export.',
        );
        state = state.copyWith(isBusy: false, statusMessage: res.message);
        return res;
      }

      final bundle = await adminRepo.prepareSanitizedExport(
        exportedAtEpochMs: nowMs,
        includeSimulated: true,
      );
      final String content = asCsv
          ? EvidenceExportSerializer.toSanitizedCsv(bundle)
          : EvidenceExportSerializer.toSanitizedJson(bundle);

      if (EvidenceExportSerializer.containsForbiddenFields(content)) {
        const res = ExportExecutionResult(
          status: ExportStatus.failed,
          message: 'Blocked export: sensitive field check failed.',
        );
        state = state.copyWith(isBusy: false, statusMessage: res.message);
        return res;
      }

      final fileName = asCsv
          ? 'stayon_evidence_$nowMs.csv'
          : 'stayon_evidence_$nowMs.json';
      final mimeType = asCsv ? 'text/csv' : 'application/json';

      final exportPort = _ref.read(evidenceExportPortProvider);
      final result = await exportPort.exportSanitizedFile(
        fileName: fileName,
        mimeType: mimeType,
        content: content,
        mode: mode,
      );

      _ref
          .read(diagnosticRingBufferProvider)
          .record(
            timestampMs: nowMs,
            category: DiagnosticCategory.exportAction,
            code: result.status.code,
            summary: '${mode.channelValue} $fileName -> ${result.message}',
          );
      _ref.invalidate(evidenceSummaryProvider);

      state = state.copyWith(
        isBusy: false,
        statusMessage: result.message,
        lastExportedFileName: result.fileName,
      );
      return result;
    } catch (_) {
      const res = ExportExecutionResult(
        status: ExportStatus.failed,
        message: 'Export canceled or failed — local records unchanged.',
      );
      state = state.copyWith(isBusy: false, statusMessage: res.message);
      return res;
    }
  }

  Future<void> runRetentionPrune() async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final adminRepo = await _ref.read(localDataAdminRepoProvider.future);
    if (adminRepo == null) return;
    final pruned = await adminRepo.runRetentionPrune(nowEpochMs: nowMs);
    _ref
        .read(diagnosticRingBufferProvider)
        .record(
          timestampMs: nowMs,
          category: DiagnosticCategory.retentionPrune,
          code: 'PRUNE_MANUAL',
          summary:
              'Manual retention check pruned $pruned expired sample(s) (>30d).',
        );
    _ref.invalidate(evidenceSummaryProvider);
    state = state.copyWith(
      statusMessage:
          '30-day retention check complete ($pruned expired sample(s) pruned).',
    );
  }

  Future<void> clearAllLocalData() async {
    state = state.copyWith(
      isBusy: true,
      statusMessage: 'Erasing local records...',
    );
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final adminRepo = await _ref.read(localDataAdminRepoProvider.future);
    final caps = _ref.read(batteryCenterControllerProvider).capabilities;

    if (adminRepo != null) {
      await adminRepo.clearAllLocalData(
        coarseDeviceKey: caps?.coarseDeviceKey ?? 'UNPROBED_DEVICE',
        nowEpochMs: nowMs,
      );
    } else {
      try {
        await _ref.read(preferencesStoreProvider).clearAll();
      } catch (_) {}
    }

    _ref.read(reducedMotionPreferenceProvider.notifier).state = false;
    await _ref.read(settingsControllerProvider.notifier).resetAfterDataWipe();
    await _ref.read(alertsControllerProvider.notifier).resetAfterDataWipe();
    try {
      final lifecyclePort = _ref.read(lifecyclePortProvider);
      if (lifecyclePort is AndroidTelemetryAdapter) {
        await lifecyclePort.cancelPeriodicCheckIn(clearMeta: true);
      } else {
        await lifecyclePort.cancelPeriodicCheckIn();
      }
    } catch (_) {}
    await _ref
        .read(batteryCenterControllerProvider.notifier)
        .refreshAfterDataClear();
    _ref.invalidate(missionTwinControllerProvider);
    _ref.invalidate(whatIfControllerProvider);
    _ref.read(missionWorkspaceStepProvider.notifier).state =
        MissionWorkspaceStep.planner;
    _ref.invalidate(evidenceSummaryProvider);
    try {
      await _ref.read(evidenceSummaryProvider.future);
    } catch (_) {}

    state = const EvidenceActionState(
      isBusy: false,
      statusMessage:
          'All local history cleared • Calibration reset to defaults (N_cal = 0, alpha_dev = 1.00).',
    );
  }

  Future<bool> confirmRunActivityAdherence({
    required String runId,
    required ActivityAdherence adherence,
  }) async {
    state = state.copyWith(
      isBusy: true,
      statusMessage: 'Recording activity confirmation...',
    );
    final bool ok = await _ref
        .read(batteryCenterControllerProvider.notifier)
        .confirmRunActivityAdherence(runId: runId, adherence: adherence);
    _ref.invalidate(evidenceSummaryProvider);
    state = state.copyWith(
      isBusy: false,
      statusMessage: ok
          ? (adherence.entersCalibration
                ? 'Confirmed "${adherence.label}" — run eligible for local phone tuning.'
                : 'Recorded "${adherence.label}" — observed battery outcome saved; excluded from model tuning.')
          : 'Could not update confirmation for this run.',
    );
    return ok;
  }

  Future<void> updateLearnedRoutine(LearnedRoutinePattern updated) async {
    final repo = await _ref.read(learnedRoutineRepoProvider.future);
    if (repo == null) return;
    await repo.upsertPattern(
      updated.copyWith(
        isUserEdited: true,
        updatedAtEpochMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    _ref.invalidate(evidenceSummaryProvider);
    state = state.copyWith(
      statusMessage: 'Updated local routine "${updated.label}".',
    );
  }

  Future<void> deleteLearnedRoutine(String patternId) async {
    final repo = await _ref.read(learnedRoutineRepoProvider.future);
    if (repo == null) return;
    await repo.markDeleted(
      patternId,
      updatedAtEpochMs: DateTime.now().millisecondsSinceEpoch,
    );
    _ref.invalidate(evidenceSummaryProvider);
    state = state.copyWith(
      statusMessage: 'Removed learned routine pattern from this phone.',
    );
  }
}
