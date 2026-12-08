import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Identifies the active sub-step inside the `Plan` destination.
enum MissionWorkspaceStep { planner, forecast }

/// User-controlled reduced motion preference layered on top of OS accessibility.
final reducedMotionPreferenceProvider = StateProvider<bool>((ref) => false);

/// Tracks whether the user is viewing Step 1 (Plan) or Step 2 (Result)
/// under the `Plan` navigation destination.
final missionWorkspaceStepProvider = StateProvider<MissionWorkspaceStep>(
  (ref) => MissionWorkspaceStep.planner,
);

/// Toggles between the flat comparison canvas and the accessible numeric table
/// inside S3 (`AccessibleChartFrame`).
final forecastTableViewProvider = StateProvider<bool>((ref) => false);

/// Tracks `ForecastRun.runId` values whose one-shot entrance reveal has already
/// played so tab switching, table toggles, or unrelated rebuilds never replay it.
final revealedForecastRunIdsProvider = StateProvider<Set<String>>(
  (ref) => const <String>{},
);

/// Stage 01 UI-only draft mission configuration (no forecast math or persistence).
class MissionDraftUiState {
  const MissionDraftUiState({
    this.selectedPresetId = 'errand',
    this.durationMinutes = 90,
    this.reservePercent = 15,
    this.navMinutes = 25,
    this.cameraMinutes = 10,
  });

  final String selectedPresetId;
  final int durationMinutes;
  final int reservePercent;
  final int navMinutes;
  final int cameraMinutes;

  MissionDraftUiState copyWith({
    String? selectedPresetId,
    int? durationMinutes,
    int? reservePercent,
    int? navMinutes,
    int? cameraMinutes,
  }) {
    return MissionDraftUiState(
      selectedPresetId: selectedPresetId ?? this.selectedPresetId,
      durationMinutes: durationMinutes ?? this.durationMinutes,
      reservePercent: reservePercent ?? this.reservePercent,
      navMinutes: navMinutes ?? this.navMinutes,
      cameraMinutes: cameraMinutes ?? this.cameraMinutes,
    );
  }
}

final missionDraftUiProvider = StateProvider<MissionDraftUiState>(
  (ref) => const MissionDraftUiState(),
);
