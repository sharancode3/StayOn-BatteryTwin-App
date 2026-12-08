import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/assistant/assistant_models.dart';
import '../../alerts/presentation/alerts_controller.dart';
import '../../evidence/presentation/evidence_summary_provider.dart';
import '../../mission/presentation/mission_twin_controller.dart';
import '../../settings/presentation/settings_controller.dart';
import '../../telemetry/presentation/battery_center_controller.dart';
import '../../telemetry/presentation/battery_center_state.dart';

/// Current logical screen route supplied to [assistantContextProvider].
final assistantCurrentRouteProvider = StateProvider<String>((ref) => '/');

/// Explicit privacy opt-out for screen context (allows asking without screen context).
final assistantIncludeScreenContextProvider = StateProvider<bool>(
  (ref) => true,
);

/// Supplies strictly minimal context to [AssistantOrchestrator]:
/// current screen (optional), fresh battery snapshot, selected plan/forecast
/// summary, user preferences, and requested history aggregate metrics.
///
/// Never serializes raw telemetry tables, device serials, or chat logs into a prompt.
final assistantContextProvider = Provider<AssistantContextSummary>((ref) {
  final includeScreen = ref.watch(assistantIncludeScreenContextProvider);
  final route = includeScreen ? ref.watch(assistantCurrentRouteProvider) : '/';
  final battery = ref.watch(batteryCenterControllerProvider);
  final mission = ref.watch(missionTwinControllerProvider);
  final settings = ref.watch(settingsControllerProvider);
  final alerts = ref.watch(alertsControllerProvider);
  final evidenceAsync = ref.watch(evidenceSummaryProvider);

  final s = alerts.settings;
  final enabledAlerts =
      (s.lowBatteryEnabled ? 1 : 0) +
      (s.forecastRiskEnabled ? 1 : 0) +
      (s.temperatureEnabled ? 1 : 0) +
      (s.staleDataEnabled ? 1 : 0);

  return AssistantContextSummary(
    currentRoute: includeScreen ? route : 'context-omitted',
    snapshot: battery.snapshot,
    capabilities: battery.capabilities,
    calibration: battery.calibration,
    trailingSamples: battery.trailingSamples,
    activePlan: mission.activeDraft,
    latestForecast: includeScreen ? mission.latestForecast : null,
    isStayOnSaverOn: battery.isStayOnSaverOn,
    themeModeName: AppSettingsState.encodeThemeMode(settings.themeMode),
    reducedMotion: settings.reducedMotion,
    backgroundCheckInOptIn: settings.backgroundCheckInOptIn,
    assistantLocalModelOptIn: settings.assistantLocalModelOptIn,
    alertsEnabledCount: enabledAlerts,
    historyMetrics: evidenceAsync.valueOrNull?.metrics,
    replayScenarioTitle: battery.mode == TelemetryMode.replayScenario
        ? battery.activeReplayScenario.title
        : null,
  );
});
