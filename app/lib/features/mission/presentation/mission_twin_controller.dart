import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/evidence/personalized_calibration_engine.dart';
import '../../../domain/evidence/routine_pattern_learner.dart';
import '../../../domain/forecast/forecast_engine.dart';
import '../../../domain/forecast/forecast_models.dart';
import '../../../domain/models/calibration_profile.dart';
import '../../../domain/models/device_capability_profile.dart';
import '../../../domain/models/mission_plan.dart';
import '../../../domain/models/provenance.dart';
import '../../../domain/replay/deterministic_replay_provider.dart';
import '../../evidence/presentation/evidence_summary_provider.dart';
import '../../shell/application/app_services_provider.dart';
import '../../telemetry/presentation/battery_center_controller.dart';
import '../../telemetry/presentation/battery_center_state.dart';

class MissionWorkspaceState extends Equatable {
  const MissionWorkspaceState({
    required this.activeDraft,
    required this.lastSavedPlan,
    this.isDirty = false,
    this.validationError,
    this.latestForecast,
    this.forecastedPlan,
    this.isSaving = false,
    this.isSavedRun = false,
    this.transientNotice,
  });

  final MissionPlan activeDraft;
  final MissionPlan lastSavedPlan;
  final bool isDirty;
  final String? validationError;
  final MissionForecastResult? latestForecast;
  final MissionPlan? forecastedPlan;
  final bool isSaving;
  final bool isSavedRun;
  final String? transientNotice;

  bool get hasCurrentForecast =>
      latestForecast != null && forecastedPlan == activeDraft;

  MissionWorkspaceState copyWith({
    MissionPlan? activeDraft,
    MissionPlan? lastSavedPlan,
    bool? isDirty,
    String? validationError,
    bool clearValidationError = false,
    MissionForecastResult? latestForecast,
    MissionPlan? forecastedPlan,
    bool clearForecast = false,
    bool? isSaving,
    bool? isSavedRun,
    String? transientNotice,
    bool clearNotice = false,
  }) {
    return MissionWorkspaceState(
      activeDraft: activeDraft ?? this.activeDraft,
      lastSavedPlan: lastSavedPlan ?? this.lastSavedPlan,
      isDirty: isDirty ?? this.isDirty,
      validationError: clearValidationError
          ? null
          : (validationError ?? this.validationError),
      latestForecast: clearForecast
          ? null
          : (latestForecast ?? this.latestForecast),
      forecastedPlan: clearForecast
          ? null
          : (forecastedPlan ?? this.forecastedPlan),
      isSaving: isSaving ?? this.isSaving,
      isSavedRun: isSavedRun ?? this.isSavedRun,
      transientNotice: clearNotice
          ? null
          : (transientNotice ?? this.transientNotice),
    );
  }

  @override
  List<Object?> get props => [
    activeDraft,
    lastSavedPlan,
    isDirty,
    validationError,
    latestForecast,
    forecastedPlan,
    isSaving,
    isSavedRun,
    transientNotice,
  ];
}

final missionTwinControllerProvider =
    StateNotifierProvider<MissionTwinController, MissionWorkspaceState>((ref) {
      final controller = MissionTwinController(ref);
      ref.listen<BatteryCenterUiState>(batteryCenterControllerProvider, (
        prev,
        next,
      ) {
        if (prev == null) return;
        final sourceChanged =
            prev.mode != next.mode ||
            (next.mode == TelemetryMode.replayScenario &&
                prev.activeReplayScenario != next.activeReplayScenario);
        if (sourceChanged) {
          controller.invalidateForecastForSourceChange();
        }
      });
      return controller;
    });

/// Presentation controller owning S2 (Mission Planner) & S3 (Twin Forecast & Compare).
///
/// Forecasts remain transient in memory unless explicitly saved by the user via
/// [saveMissionAndForecast].
class MissionTwinController extends StateNotifier<MissionWorkspaceState> {
  MissionTwinController(this._ref) : super(_initialState());

  final Ref _ref;
  List<MissionSegment>? _undoDeletedSegmentsSnapshot;
  int _nextCustomIdCounter = 1;

  static MissionWorkspaceState _initialState() {
    final int createdMs = DateTime.now().millisecondsSinceEpoch;
    const starterMissionId = 'm_starter_everyday';
    final defaultPlan = MissionPlan(
      missionId: starterMissionId,
      title: 'Everyday plan (editable)',
      isPreset: false,
      presetCode: 'STARTER_NEUTRAL',
      horizonMin: 60,
      reserveSocPct: 15,
      createdAtEpochMs: createdMs,
      updatedAtEpochMs: createdMs,
      segments: [
        MissionSegment(
          segmentId: 'seg_starter_1',
          missionId: starterMissionId,
          seqOrder: 0,
          taskType: MissionTaskType.socialBrowsing,
          durationMin: 20,
          priority: SegmentPriority.normal,
          brightnessTier: BrightnessTier.medium,
          networkSignalTier: NetworkSignalTier.wifiGood,
          cameraTier: CameraTier.none,
          thermalAssumption: ThermalAssumption.coolNormal,
        ),
        MissionSegment(
          segmentId: 'seg_starter_2',
          missionId: starterMissionId,
          seqOrder: 1,
          taskType: MissionTaskType.standby,
          durationMin: 40,
          priority: SegmentPriority.deferrable,
          brightnessTier: BrightnessTier.low,
          networkSignalTier: NetworkSignalTier.wifiGood,
          cameraTier: CameraTier.none,
          thermalAssumption: ThermalAssumption.coolNormal,
        ),
      ],
    );
    return MissionWorkspaceState(
      activeDraft: defaultPlan,
      lastSavedPlan: defaultPlan,
    );
  }

  static List<ReplayScenarioFixture> get presetFixtures => [
    for (final id in ReplayScenarioProviderList.presets)
      DeterministicReplayProvider.loadFixture(id),
  ];

  void selectPreset(ReplayScenarioId presetId) {
    final fixture = DeterministicReplayProvider.loadFixture(presetId);
    final draft = _clonePlan(fixture.missionPlan);
    state = state.copyWith(
      activeDraft: draft,
      lastSavedPlan: draft,
      isDirty: false,
      clearValidationError: true,
      clearForecast: true,
      isSavedRun: false,
      transientNotice: 'Loaded preset: ${presetId.title}',
    );
  }

  void startCustomPlan() {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final missionId = 'custom_$nowMs';
    final customPlan = MissionPlan(
      missionId: missionId,
      title: 'Custom plan',
      isPreset: false,
      horizonMin: 90,
      nextChargeEpochMs: nowMs + 90 * 60000,
      reserveSocPct: 15,
      createdAtEpochMs: nowMs,
      updatedAtEpochMs: nowMs,
      segments: [
        MissionSegment(
          segmentId: 'seg_custom_${nowMs}_${_nextCustomIdCounter++}',
          missionId: missionId,
          seqOrder: 0,
          taskType: MissionTaskType.socialBrowsing,
          durationMin: 30,
          priority: SegmentPriority.normal,
          brightnessTier: BrightnessTier.medium,
          networkSignalTier: NetworkSignalTier.wifiGood,
          cameraTier: CameraTier.none,
          thermalAssumption: ThermalAssumption.coolNormal,
        ),
      ],
    );
    state = state.copyWith(
      activeDraft: customPlan,
      lastSavedPlan: customPlan,
      isDirty: false,
      clearValidationError: true,
      clearForecast: true,
      isSavedRun: false,
      transientNotice: 'Started custom plan — adjust activities below.',
    );
  }

  void invalidateForecastForSourceChange() {
    if (state.latestForecast == null && state.forecastedPlan == null) return;
    state = state.copyWith(
      clearForecast: true,
      isSavedRun: false,
      transientNotice: 'Battery data source changed — run forecast to refresh.',
    );
  }

  void setHorizonMin(int nextHorizonMin) {
    final clamped = nextHorizonMin.clamp(5, 1440);
    final totalSegs = state.activeDraft.totalSegmentDurationMin;
    if (totalSegs > clamped) {
      state = state.copyWith(
        validationError:
            'Assigned activities ($totalSegs min) exceed horizon ($clamped min). Shorten a segment or extend horizon.',
        clearNotice: true,
      );
      return;
    }
    final updated = _rebuildPlan(horizonMin: clamped);
    state = state.copyWith(
      activeDraft: updated,
      isDirty: true,
      isSavedRun: false,
      clearForecast: true,
      clearValidationError: true,
      clearNotice: true,
    );
  }

  void setReserveSocPct(int nextReservePct) {
    final clamped = nextReservePct.clamp(5, 50);
    final updated = _rebuildPlan(reserveSocPct: clamped);
    state = state.copyWith(
      activeDraft: updated,
      isDirty: true,
      isSavedRun: false,
      clearForecast: true,
      clearValidationError: true,
      clearNotice: true,
    );
  }

  void updateSegment(
    int index, {
    MissionTaskType? taskType,
    int? durationMin,
    SegmentPriority? priority,
    BrightnessTier? brightnessTier,
    NetworkSignalTier? networkSignalTier,
    CameraTier? cameraTier,
    ThermalAssumption? thermalAssumption,
  }) {
    final currentSegs = List<MissionSegment>.from(state.activeDraft.segments);
    if (index < 0 || index >= currentSegs.length) return;
    currentSegs[index] = currentSegs[index].copyWith(
      taskType: taskType,
      durationMin: durationMin?.clamp(1, 1440),
      priority: priority,
      brightnessTier: brightnessTier,
      networkSignalTier: networkSignalTier,
      cameraTier: cameraTier,
      thermalAssumption: thermalAssumption,
    );
    _applyUpdatedSegments(currentSegs);
  }

  void addSegment({
    MissionTaskType taskType = MissionTaskType.socialBrowsing,
    int durationMin = 15,
    SegmentPriority priority = SegmentPriority.normal,
    BrightnessTier brightnessTier = BrightnessTier.medium,
    NetworkSignalTier networkSignalTier = NetworkSignalTier.wifiGood,
    CameraTier cameraTier = CameraTier.none,
    ThermalAssumption thermalAssumption = ThermalAssumption.coolNormal,
  }) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final currentSegs = List<MissionSegment>.from(state.activeDraft.segments);
    final newSeg = MissionSegment(
      segmentId: 'seg_custom_${nowMs}_${_nextCustomIdCounter++}',
      missionId: state.activeDraft.missionId,
      seqOrder: currentSegs.length,
      taskType: taskType,
      durationMin: durationMin.clamp(1, 1440),
      priority: priority,
      brightnessTier: brightnessTier,
      networkSignalTier: networkSignalTier,
      cameraTier: cameraTier,
      thermalAssumption: thermalAssumption,
    );
    final updatedSegs = [...currentSegs, newSeg];
    final totalDur = updatedSegs.fold<int>(0, (s, seg) => s + seg.durationMin);
    final nextHorizon = totalDur > state.activeDraft.horizonMin
        ? totalDur.clamp(5, 1440)
        : state.activeDraft.horizonMin;
    _applyUpdatedSegments(updatedSegs, overrideHorizonMin: nextHorizon);
  }

  bool removeSegment(int index) {
    final currentSegs = List<MissionSegment>.from(state.activeDraft.segments);
    if (currentSegs.length <= 1 || index < 0 || index >= currentSegs.length) {
      state = state.copyWith(
        validationError: 'Mission must keep at least one activity segment.',
      );
      return false;
    }
    _undoDeletedSegmentsSnapshot = currentSegs;
    final copy = List<MissionSegment>.from(currentSegs)..removeAt(index);
    _applyUpdatedSegments(
      copy,
      notice: 'Removed segment — tap Undo to restore.',
    );
    return true;
  }

  void undoLastSegmentDelete() {
    final prev = _undoDeletedSegmentsSnapshot;
    if (prev == null) return;
    _undoDeletedSegmentsSnapshot = null;
    _applyUpdatedSegments(prev, notice: 'Restored deleted segment.');
  }

  void moveSegmentUp(int index) {
    if (index <= 0 || index >= state.activeDraft.segments.length) return;
    final copy = List<MissionSegment>.from(state.activeDraft.segments);
    final item = copy.removeAt(index);
    copy.insert(index - 1, item);
    _applyUpdatedSegments(copy);
  }

  void moveSegmentDown(int index) {
    if (index < 0 || index >= state.activeDraft.segments.length - 1) return;
    final copy = List<MissionSegment>.from(state.activeDraft.segments);
    final item = copy.removeAt(index);
    copy.insert(index + 1, item);
    _applyUpdatedSegments(copy);
  }

  void cancelEdits() {
    state = state.copyWith(
      activeDraft: state.lastSavedPlan,
      isDirty: false,
      clearForecast: true,
      clearValidationError: true,
      transientNotice: 'Reverted unsaved mission edits.',
    );
  }

  /// Executes `bt-hybrid-v1.0` synchronously via pure domain `ForecastEngine`
  /// without mutating local calibration or persisting transient edits.
  MissionForecastResult? runForecast() {
    final batteryState = _ref.read(batteryCenterControllerProvider);
    final snap = batteryState.snapshot;
    if (snap == null || !snap.socPct.isAvailable) {
      state = state.copyWith(
        validationError:
            'No starting battery reading yet. Switch to Replay Scenario on Today or refresh live telemetry.',
      );
      return null;
    }

    final caps =
        batteryState.capabilities ?? DeviceCapabilityProfile.unprobed();
    final cal = batteryState.calibration ?? CalibrationProfile.initial();
    final bool isReplay = batteryState.mode == TelemetryMode.replayScenario;

    final int nowMs = DateTime.now().millisecondsSinceEpoch;
    final double? replayBaseRate = isReplay
        ? DeterministicReplayProvider.loadFixture(
            batteryState.activeReplayScenario,
          ).simulatedBaselineRatePctPerHr
        : null;

    final evidenceAudit = _ref
        .read(evidenceSummaryProvider)
        .valueOrNull
        ?.metrics
        .personalizationAudit;
    final contextOverrides =
        evidenceAudit != null && evidenceAudit.useContextCalibration
        ? PersonalizedCalibrationEvaluator.segmentAlphaOverridesForPlan(
            plan: state.activeDraft,
            scalarProfile: cal,
            audit: evidenceAudit,
          )
        : null;

    final result = ForecastEngine.run(
      runId: 'run_${state.activeDraft.missionId}_$nowMs',
      currentSnapshot: snap,
      capabilities: caps,
      missionPlan: state.activeDraft,
      calibration: cal,
      trailingSamples: batteryState.trailingSamples,
      seed: isReplay
          ? DeterministicReplayProvider.loadFixture(
              batteryState.activeReplayScenario,
            ).seed
          : null,
      simulatedBaselineRateOverridePctPerHr: replayBaseRate,
      segmentAlphaOverrides: contextOverrides,
    );

    state = state.copyWith(
      latestForecast: result,
      forecastedPlan: state.activeDraft,
      clearValidationError: true,
      isSavedRun: false,
      clearNotice: true,
    );
    return result;
  }

  Future<bool> saveMissionAndForecast() async {
    final forecast = state.latestForecast ?? runForecast();
    if (forecast == null) return false;

    state = state.copyWith(isSaving: true, clearNotice: true);
    try {
      final paddedPlan = state.activeDraft.withStandbyPadding();
      final missionRepo = await _ref.read(missionRepoProvider.future);
      final forecastRepo = await _ref.read(forecastRepoProvider.future);

      if (missionRepo == null || forecastRepo == null) {
        state = state.copyWith(
          isSaving: false,
          transientNotice:
              'Local SQLite database unavailable in this host environment.',
        );
        return false;
      }

      await missionRepo.saveMission(paddedPlan);
      final persistedRun = forecast.toForecastRun(
        createdAtEpochMs: DateTime.now().millisecondsSinceEpoch,
      );
      await forecastRepo.saveForecastRun(persistedRun);
      if (!forecast.isSimulated) {
        _ref
            .read(batteryCenterControllerProvider.notifier)
            .markPendingValidationsDirty();
      }
      _ref.invalidate(evidenceSummaryProvider);

      state = state.copyWith(
        isSaving: false,
        isDirty: false,
        isSavedRun: true,
        lastSavedPlan: paddedPlan,
        transientNotice: forecast.isSimulated
            ? 'Saved replay run separately from measured phone logs.'
            : 'Saved mission & forecast locally to SQLite.',
      );
      return true;
    } catch (_) {
      state = state.copyWith(
        isSaving: false,
        transientNotice: 'Could not save forecast locally.',
      );
      return false;
    }
  }

  void applyLearnedRoutine(LearnedRoutinePattern routine) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final id = 'm_routine_${nowMs}_${_nextCustomIdCounter++}';
    final activeMin = (routine.typicalHorizonMin * 0.6).round().clamp(
      15,
      routine.typicalHorizonMin,
    );
    final draft = MissionPlan(
      missionId: id,
      title: '${routine.label} (from routine)',
      isPreset: false,
      horizonMin: routine.typicalHorizonMin,
      nextChargeEpochMs: nowMs + routine.typicalHorizonMin * 60000,
      reserveSocPct: routine.typicalReservePct,
      createdAtEpochMs: nowMs,
      updatedAtEpochMs: nowMs,
      segments: [
        MissionSegment(
          segmentId: 'seg_rt_${nowMs}_0',
          missionId: id,
          seqOrder: 0,
          taskType: routine.dominantTaskType,
          durationMin: activeMin,
          priority: routine.dominantTaskType == MissionTaskType.navigation
              ? SegmentPriority.critical
              : SegmentPriority.normal,
          brightnessTier: BrightnessTier.medium,
          networkSignalTier: NetworkSignalTier.wifiGood,
          cameraTier: routine.dominantTaskType == MissionTaskType.cameraVideo
              ? CameraTier.video1080p
              : CameraTier.none,
          thermalAssumption: ThermalAssumption.coolNormal,
        ),
      ],
    );
    state = state.copyWith(
      activeDraft: draft,
      isDirty: true,
      clearForecast: true,
      isSavedRun: false,
      clearValidationError: true,
      transientNotice:
          'Loaded routine "${routine.label}" into Plan draft (review & run forecast before saving).',
    );
  }

  void adoptPlanFromWhatIf({
    required MissionPlan adoptedPlan,
    required MissionForecastResult? updatedForecast,
  }) {
    state = state.copyWith(
      activeDraft: adoptedPlan,
      lastSavedPlan: adoptedPlan,
      latestForecast: updatedForecast,
      forecastedPlan: adoptedPlan,
      isDirty: false,
      isSavedRun: true,
      clearValidationError: true,
      transientNotice: 'Adopted What-If plan edits.',
    );
  }

  void restorePreAdoptionPlan({
    required MissionPlan priorPlan,
    required MissionForecastResult? priorForecast,
  }) {
    state = state.copyWith(
      activeDraft: priorPlan,
      lastSavedPlan: priorPlan,
      latestForecast: priorForecast,
      forecastedPlan: priorPlan,
      isDirty: false,
      isSavedRun: false,
      clearValidationError: true,
      transientNotice: 'Undid What-If plan adoption; restored prior mission.',
    );
  }

  /// Loads an unsaved plan draft produced by the typed Assistant tool layer
  /// into memory without writing to SQLite.
  void applyExternalUnsavedDraft(
    MissionPlan draft, {
    MissionForecastResult? forecast,
  }) {
    state = state.copyWith(
      activeDraft: draft,
      latestForecast: forecast,
      forecastedPlan: forecast != null ? draft : null,
      clearForecast: forecast == null,
      isDirty: true,
      isSavedRun: false,
      clearValidationError: true,
      transientNotice: 'Loaded unsaved assistant draft "${draft.title}".',
    );
  }

  void _applyUpdatedSegments(
    List<MissionSegment> rawSegs, {
    int? overrideHorizonMin,
    String? notice,
  }) {
    final reindexed = <MissionSegment>[
      for (int i = 0; i < rawSegs.length; i++) rawSegs[i].copyWith(seqOrder: i),
    ];
    final nextHorizon = overrideHorizonMin ?? state.activeDraft.horizonMin;
    final totalDur = reindexed.fold<int>(0, (s, seg) => s + seg.durationMin);
    if (totalDur > nextHorizon) {
      state = state.copyWith(
        validationError:
            'Total segment time ($totalDur min) exceeds $nextHorizon min horizon.',
      );
      return;
    }
    final updated = _rebuildPlan(horizonMin: nextHorizon, segments: reindexed);
    state = state.copyWith(
      activeDraft: updated,
      isDirty: true,
      isSavedRun: false,
      clearForecast: true,
      clearValidationError: true,
      transientNotice: notice,
      clearNotice: notice == null,
    );
  }

  MissionPlan _rebuildPlan({
    int? horizonMin,
    int? reserveSocPct,
    List<MissionSegment>? segments,
  }) {
    final cur = state.activeDraft;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    return MissionPlan(
      missionId: cur.missionId,
      title: cur.title,
      isPreset: cur.isPreset,
      presetCode: cur.presetCode,
      horizonMin: horizonMin ?? cur.horizonMin,
      nextChargeEpochMs: cur.nextChargeEpochMs,
      reserveSocPct: reserveSocPct ?? cur.reserveSocPct,
      createdAtEpochMs: cur.createdAtEpochMs,
      updatedAtEpochMs: nowMs >= cur.createdAtEpochMs
          ? nowMs
          : cur.createdAtEpochMs,
      isDeleted: cur.isDeleted,
      segments: segments ?? cur.segments,
    );
  }

  MissionPlan _clonePlan(MissionPlan p) {
    return MissionPlan(
      missionId: p.missionId,
      title: p.title,
      isPreset: p.isPreset,
      presetCode: p.presetCode,
      horizonMin: p.horizonMin,
      nextChargeEpochMs: p.nextChargeEpochMs,
      reserveSocPct: p.reserveSocPct,
      createdAtEpochMs: p.createdAtEpochMs,
      updatedAtEpochMs: p.updatedAtEpochMs,
      isDeleted: p.isDeleted,
      segments: List<MissionSegment>.from(p.segments),
    );
  }
}

abstract final class ReplayScenarioProviderList {
  static const List<ReplayScenarioId> presets = [
    ReplayScenarioId.navCamera4k90m,
    ReplayScenarioId.commuteWeak5gTransition,
    ReplayScenarioId.coldStartMissingFuelGauge,
  ];
}
