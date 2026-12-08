import '../models/provenance.dart';
import '../models/telemetry_snapshot.dart';
import '../validators/telemetry_interval_validator.dart';
import 'alert_models.dart';

/// Pure finite-state + hysteresis evaluator for Stay On Stage 03 alerts.
///
/// Guarantees:
/// - Triggers only on a transition into threshold breach (never every sample).
/// - Requires fresh, live device telemetry (`REPLAY_SCENARIO` never triggers OS alerts).
/// - Resets/clears only after a documented hysteresis margin is crossed or explicit Acknowledge.
/// - Respects user cooldown, snooze, and quiet hours while allowing newly critical thresholds through.
/// - Distinguishes sensor-unavailable, stale telemetry, missing/simulated plan, and permission/channel blocks explicitly.
abstract final class AlertRulesService {
  static const int maxFreshObservationAgeMs =
      TelemetryIntervalValidator.agingMaxAgeMs; // 30 minutes

  static int notificationIdForRule(AlertRuleType rule) {
    return switch (rule) {
      AlertRuleType.lowBattery => 4101,
      AlertRuleType.forecastBelowReserve => 4102,
      AlertRuleType.batteryTemperature => 4103,
      AlertRuleType.staleData => 4104,
    };
  }

  static bool isWithinQuietHours({
    required AlertSettings settings,
    required int nowEpochMs,
    int? explicitHour,
  }) {
    if (!settings.quietHoursEnabled) return false;
    final int hour =
        explicitHour ?? DateTime.fromMillisecondsSinceEpoch(nowEpochMs).hour;
    final int start = settings.quietStartHour;
    final int end = settings.quietEndHour;
    if (start == end) return false;
    if (start < end) {
      return hour >= start && hour < end;
    }
    return hour >= start || hour < end;
  }

  static String formatTimeLabel(int epochMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  static String freshnessSuffix(
    TelemetrySnapshot snap, {
    required bool isBackgroundCheckIn,
  }) {
    final timeStr = formatTimeLabel(snap.capturedAtEpochMs);
    if (isBackgroundCheckIn) {
      return 'Updated $timeStr (Periodic OS check-in — Android delays work)';
    }
    final freshLabel = switch (snap.freshnessState) {
      FreshnessState.fresh => 'Fresh',
      FreshnessState.aging => 'Aging',
      FreshnessState.stale => 'Stale',
    };
    return 'Updated $timeStr ($freshLabel live reading)';
  }

  static AlertRuleStateEntry acknowledgeRule(
    AlertRuleStateEntry current, {
    required int nowEpochMs,
  }) {
    return current.copyWith(
      isTriggered: false,
      acknowledgedCurrent: true,
      lastClearedEpochMs: nowEpochMs,
    );
  }

  static AlertRuleStateEntry snoozeRule(
    AlertRuleStateEntry current, {
    required int nowEpochMs,
    required Duration duration,
  }) {
    return current.copyWith(
      isTriggered: false,
      acknowledgedCurrent: true,
      snoozedUntilEpochMs: nowEpochMs + duration.inMilliseconds,
      lastClearedEpochMs: nowEpochMs,
    );
  }

  static AlertEvaluationOutput evaluate({
    required AlertSettings settings,
    required Map<AlertRuleType, AlertRuleStateEntry> currentStates,
    required AlertEvaluationContext context,
  }) {
    final nextStates = <AlertRuleType, AlertRuleStateEntry>{
      for (final rule in AlertRuleType.values)
        rule: currentStates[rule] ?? const AlertRuleStateEntry(),
    };
    final notifications = <AlertNotificationRequest>[];
    final details = <AlertRuleType, AlertEvaluationDetail>{};

    final bool quietActive = isWithinQuietHours(
      settings: settings,
      nowEpochMs: context.nowEpochMs,
      explicitHour: context.localHour,
    );

    for (final rule in AlertRuleType.values) {
      final entry = nextStates[rule]!;
      final outcome = _evaluateSingleRule(
        rule: rule,
        settings: settings,
        prev: entry,
        context: context,
        quietActive: quietActive,
      );
      nextStates[rule] = outcome.nextEntry;
      details[rule] = outcome.detail;
      if (outcome.notification != null) {
        notifications.add(outcome.notification!);
      }
    }

    return AlertEvaluationOutput(
      nextStates: nextStates,
      notificationsToSend: notifications,
      details: details,
    );
  }

  static _SingleRuleOutcome _evaluateSingleRule({
    required AlertRuleType rule,
    required AlertSettings settings,
    required AlertRuleStateEntry prev,
    required AlertEvaluationContext context,
    required bool quietActive,
  }) {
    if (!settings.isRuleEnabled(rule)) {
      return _SingleRuleOutcome(
        nextEntry: const AlertRuleStateEntry(),
        detail: AlertEvaluationDetail(
          ruleType: rule,
          status: AlertRuleStatus.disabled,
          summary: 'Off — opt-in when needed.',
        ),
      );
    }

    final snap = context.snapshot;
    if (snap == null) {
      return _SingleRuleOutcome(
        nextEntry: prev,
        detail: AlertEvaluationDetail(
          ruleType: rule,
          status: AlertRuleStatus.staleTelemetry,
          summary: 'Waiting for a device battery observation.',
        ),
      );
    }

    if (snap.sourceType != TelemetrySource.liveDevice) {
      return _SingleRuleOutcome(
        nextEntry: prev,
        detail: AlertEvaluationDetail(
          ruleType: rule,
          status: AlertRuleStatus.missingOrSimulatedPlan,
          summary:
              'Demo trace active — notifications only monitor real phone telemetry.',
          lastCheckedEpochMs: snap.capturedAtEpochMs,
        ),
      );
    }

    final int ageMs = context.nowEpochMs - snap.capturedAtEpochMs;
    final bool isStaleObs =
        snap.freshnessState == FreshnessState.stale ||
        ageMs > maxFreshObservationAgeMs;

    if (rule == AlertRuleType.staleData) {
      return _evaluateStaleRule(
        settings: settings,
        prev: prev,
        context: context,
        snap: snap,
        isStaleObs: isStaleObs,
        ageMs: ageMs,
        quietActive: quietActive,
      );
    }

    if (isStaleObs) {
      final int ageMin = (ageMs / 60000).round().clamp(0, 99999);
      return _SingleRuleOutcome(
        nextEntry: prev,
        detail: AlertEvaluationDetail(
          ruleType: rule,
          status: AlertRuleStatus.staleTelemetry,
          summary:
              'Latest observation is stale (${ageMin}m old). Open Stay On to refresh before relying on alerts.',
          lastCheckedEpochMs: snap.capturedAtEpochMs,
        ),
      );
    }

    switch (rule) {
      case AlertRuleType.lowBattery:
        return _evaluateLowBatteryRule(
          settings: settings,
          prev: prev,
          context: context,
          snap: snap,
          quietActive: quietActive,
        );
      case AlertRuleType.batteryTemperature:
        return _evaluateTemperatureRule(
          settings: settings,
          prev: prev,
          context: context,
          snap: snap,
          quietActive: quietActive,
        );
      case AlertRuleType.forecastBelowReserve:
        return _evaluateForecastRule(
          settings: settings,
          prev: prev,
          context: context,
          snap: snap,
          quietActive: quietActive,
        );
      case AlertRuleType.staleData:
        throw StateError('Handled above');
    }
  }

  static _SingleRuleOutcome _evaluateLowBatteryRule({
    required AlertSettings settings,
    required AlertRuleStateEntry prev,
    required AlertEvaluationContext context,
    required TelemetrySnapshot snap,
    required bool quietActive,
  }) {
    final int? soc = snap.socPct.value;
    if (soc == null || !snap.socPct.isAvailable) {
      return _SingleRuleOutcome(
        nextEntry: prev,
        detail: AlertEvaluationDetail(
          ruleType: AlertRuleType.lowBattery,
          status: AlertRuleStatus.sensorUnavailable,
          summary:
              'Battery percentage unavailable from Android BatteryManager right now — not assumed safe.',
          lastCheckedEpochMs: snap.capturedAtEpochMs,
        ),
      );
    }

    final int threshold = settings.lowBatteryThresholdPct;
    final int clearTarget = (threshold + AlertSettings.lowBatteryHysteresisPct)
        .clamp(0, 99);
    final bool isCharging = snap.chargeState.value == ChargeState.charging;
    final String dedupKey = 'low:$threshold';

    if (isCharging || soc >= clearTarget) {
      return _SingleRuleOutcome(
        nextEntry: prev.copyWith(
          isTriggered: false,
          acknowledgedCurrent: false,
          criticalFiredForEpisode: false,
          lastClearedEpochMs: prev.isTriggered
              ? context.nowEpochMs
              : prev.lastClearedEpochMs,
          clearDedupKey: true,
        ),
        detail: AlertEvaluationDetail(
          ruleType: AlertRuleType.lowBattery,
          status: AlertRuleStatus.readyMonitoring,
          summary: isCharging
              ? 'Charging at $soc% — alert cleared.'
              : 'Monitoring ($soc%, alert at ≤$threshold%, resets ≥$clearTarget%).',
          measuredValueLabel: '$soc%',
          lastCheckedEpochMs: snap.capturedAtEpochMs,
        ),
      );
    }

    final bool inBreach = soc <= threshold;
    final bool isCritical =
        soc <= AlertSettings.criticalBatteryFloorPct ||
        soc <= threshold - AlertSettings.criticalBatteryExtraDropPct;

    if (!inBreach) {
      if (prev.isTriggered && prev.lastDedupKey == dedupKey) {
        return _SingleRuleOutcome(
          nextEntry: prev,
          detail: AlertEvaluationDetail(
            ruleType: AlertRuleType.lowBattery,
            status: AlertRuleStatus.triggered,
            summary:
                'Holding alert ($soc% is within ${AlertSettings.lowBatteryHysteresisPct}% clear margin above $threshold% to avoid repeat alerts).',
            measuredValueLabel: '$soc%',
            lastCheckedEpochMs: snap.capturedAtEpochMs,
          ),
        );
      }
      return _SingleRuleOutcome(
        nextEntry: prev.copyWith(acknowledgedCurrent: false),
        detail: AlertEvaluationDetail(
          ruleType: AlertRuleType.lowBattery,
          status: AlertRuleStatus.readyMonitoring,
          summary: 'Monitoring ($soc%, alert at ≤$threshold%).',
          measuredValueLabel: '$soc%',
          lastCheckedEpochMs: snap.capturedAtEpochMs,
        ),
      );
    }

    final freshSuffix = freshnessSuffix(
      snap,
      isBackgroundCheckIn: context.isBackgroundCheckIn,
    );
    final String criticalPrefix = isCritical
        ? 'Critical battery'
        : 'Low battery';
    final request = AlertNotificationRequest(
      notificationId: notificationIdForRule(AlertRuleType.lowBattery),
      channelId: AlertRuleType.lowBattery.channelId,
      ruleType: AlertRuleType.lowBattery,
      title: '$criticalPrefix: $soc% remaining',
      body:
          'Measured battery $soc% is at or below your $threshold% alert. $freshSuffix. Open Improve to review Stay On Saver or Android Battery Saver.',
      dedupKey: dedupKey,
      targetRoute: '/improve',
      contextSummary:
          'Battery dropped to $soc% (threshold $threshold%). $freshSuffix.',
      nextActionHint: 'Open Improve to review Stay On Saver or plug in.',
      capturedAtEpochMs: snap.capturedAtEpochMs,
      isCriticalEscalation: isCritical,
      suggestedSettingsConfirmation: 'stay_on_saver',
    );

    return _applyDeliveryGates(
      rule: AlertRuleType.lowBattery,
      settings: settings,
      prev: prev,
      context: context,
      quietActive: quietActive,
      dedupKey: dedupKey,
      isCritical: isCritical,
      measuredLabel: '$soc%',
      checkedAtMs: snap.capturedAtEpochMs,
      candidateNotification: request,
    );
  }

  static _SingleRuleOutcome _evaluateTemperatureRule({
    required AlertSettings settings,
    required AlertRuleStateEntry prev,
    required AlertEvaluationContext context,
    required TelemetrySnapshot snap,
    required bool quietActive,
  }) {
    final double? tempC = snap.temperatureC.value;
    if (!snap.temperatureC.isAvailable || tempC == null) {
      return _SingleRuleOutcome(
        nextEntry: prev.copyWith(isTriggered: false),
        detail: AlertEvaluationDetail(
          ruleType: AlertRuleType.batteryTemperature,
          status: AlertRuleStatus.sensorUnavailable,
          summary:
              'Battery temperature sensor unavailable from Android BatteryManager on this reading — not assumed safe.',
          lastCheckedEpochMs: snap.capturedAtEpochMs,
        ),
      );
    }

    final double threshold = settings.temperatureThresholdC;
    final double clearTarget = double.parse(
      (threshold - AlertSettings.temperatureHysteresisC).toStringAsFixed(1),
    );
    final String dedupKey = 'temp:${threshold.toStringAsFixed(1)}';
    final String tempStr = '${tempC.toStringAsFixed(1)} °C';

    if (tempC <= clearTarget) {
      return _SingleRuleOutcome(
        nextEntry: prev.copyWith(
          isTriggered: false,
          acknowledgedCurrent: false,
          criticalFiredForEpisode: false,
          lastClearedEpochMs: prev.isTriggered
              ? context.nowEpochMs
              : prev.lastClearedEpochMs,
          clearDedupKey: true,
        ),
        detail: AlertEvaluationDetail(
          ruleType: AlertRuleType.batteryTemperature,
          status: AlertRuleStatus.readyMonitoring,
          summary:
              'Android battery API reads $tempStr (alert at ≥${threshold.toStringAsFixed(1)} °C, resets ≤${clearTarget.toStringAsFixed(1)} °C).',
          measuredValueLabel: tempStr,
          lastCheckedEpochMs: snap.capturedAtEpochMs,
        ),
      );
    }

    final bool inBreach = tempC >= threshold;
    final bool isCritical =
        tempC >= threshold + AlertSettings.criticalTemperatureExtraC ||
        snap.thermalSeverity.value == ThermalSeverity.critical;

    if (!inBreach) {
      if (prev.isTriggered && prev.lastDedupKey == dedupKey) {
        return _SingleRuleOutcome(
          nextEntry: prev,
          detail: AlertEvaluationDetail(
            ruleType: AlertRuleType.batteryTemperature,
            status: AlertRuleStatus.triggered,
            summary:
                'Holding alert ($tempStr is within ${AlertSettings.temperatureHysteresisC.toStringAsFixed(1)} °C reset margin below ${threshold.toStringAsFixed(1)} °C).',
            measuredValueLabel: tempStr,
            lastCheckedEpochMs: snap.capturedAtEpochMs,
          ),
        );
      }
      return _SingleRuleOutcome(
        nextEntry: prev.copyWith(acknowledgedCurrent: false),
        detail: AlertEvaluationDetail(
          ruleType: AlertRuleType.batteryTemperature,
          status: AlertRuleStatus.readyMonitoring,
          summary:
              'Android battery API reads $tempStr (alert at ≥${threshold.toStringAsFixed(1)} °C).',
          measuredValueLabel: tempStr,
          lastCheckedEpochMs: snap.capturedAtEpochMs,
        ),
      );
    }

    final freshSuffix = freshnessSuffix(
      snap,
      isBackgroundCheckIn: context.isBackgroundCheckIn,
    );
    final request = AlertNotificationRequest(
      notificationId: notificationIdForRule(AlertRuleType.batteryTemperature),
      channelId: AlertRuleType.batteryTemperature.channelId,
      ruleType: AlertRuleType.batteryTemperature,
      title: isCritical
          ? 'Critical battery warmth: $tempStr'
          : 'Battery warmth alert: $tempStr',
      body:
          'Android battery API reported $tempStr (at or above your ${threshold.toStringAsFixed(1)} °C limit; pack sensor, not CPU). $freshSuffix. Pause heavy tasks or review Improve.',
      dedupKey: dedupKey,
      targetRoute: '/improve',
      contextSummary:
          'Android BatteryManager reported $tempStr vs ${threshold.toStringAsFixed(1)} °C threshold. $freshSuffix.',
      nextActionHint: 'Open Improve or pause charging/4K capture.',
      capturedAtEpochMs: snap.capturedAtEpochMs,
      isCriticalEscalation: isCritical,
    );

    return _applyDeliveryGates(
      rule: AlertRuleType.batteryTemperature,
      settings: settings,
      prev: prev,
      context: context,
      quietActive: quietActive,
      dedupKey: dedupKey,
      isCritical: isCritical,
      measuredLabel: tempStr,
      checkedAtMs: snap.capturedAtEpochMs,
      candidateNotification: request,
    );
  }

  static _SingleRuleOutcome _evaluateForecastRule({
    required AlertSettings settings,
    required AlertRuleStateEntry prev,
    required AlertEvaluationContext context,
    required TelemetrySnapshot snap,
    required bool quietActive,
  }) {
    final plan = context.activePlan;
    final forecast = context.activeForecast;
    if (plan == null || forecast == null) {
      return _SingleRuleOutcome(
        nextEntry: prev.copyWith(isTriggered: false, clearDedupKey: true),
        detail: AlertEvaluationDetail(
          ruleType: AlertRuleType.forecastBelowReserve,
          status: AlertRuleStatus.missingOrSimulatedPlan,
          summary:
              'Run a live forecast on Plan first to monitor whether your reserve holds.',
          lastCheckedEpochMs: snap.capturedAtEpochMs,
        ),
      );
    }

    if (forecast.isSimulated) {
      return _SingleRuleOutcome(
        nextEntry: prev.copyWith(isTriggered: false, clearDedupKey: true),
        detail: AlertEvaluationDetail(
          ruleType: AlertRuleType.forecastBelowReserve,
          status: AlertRuleStatus.missingOrSimulatedPlan,
          summary:
              'Active forecast is a Simulated demo trace — OS alerts stay off for demos.',
          lastCheckedEpochMs: snap.capturedAtEpochMs,
        ),
      );
    }

    final int reserve = plan.reserveSocPct;
    final int low = forecast.lowEndSoc.round();
    final int base = forecast.baseEndSoc.round();
    final int high = forecast.highEndSoc.round();
    final String dedupKey = 'plan:${plan.missionId}:$reserve';
    final String rangeStr = '$low%–$high% (middle $base%) · Model estimate';

    final bool clearlyAbove =
        forecast.baseEndSoc >=
        reserve + AlertSettings.forecastReserveClearMarginPct;
    if (clearlyAbove) {
      return _SingleRuleOutcome(
        nextEntry: prev.copyWith(
          isTriggered: false,
          acknowledgedCurrent: false,
          criticalFiredForEpisode: false,
          lastClearedEpochMs: prev.isTriggered
              ? context.nowEpochMs
              : prev.lastClearedEpochMs,
          clearDedupKey: true,
        ),
        detail: AlertEvaluationDetail(
          ruleType: AlertRuleType.forecastBelowReserve,
          status: AlertRuleStatus.readyMonitoring,
          summary: '"${plan.title}" finishes around $base% (goal $reserve%).',
          measuredValueLabel: rangeStr,
          lastCheckedEpochMs: snap.capturedAtEpochMs,
        ),
      );
    }

    final bool inBreach = forecast.baseEndSoc < reserve;
    final bool isCritical =
        forecast.highEndSoc < reserve ||
        forecast.baseEndSoc <= AlertSettings.criticalBatteryFloorPct;

    if (!inBreach) {
      if (prev.isTriggered && prev.lastDedupKey == dedupKey) {
        return _SingleRuleOutcome(
          nextEntry: prev,
          detail: AlertEvaluationDetail(
            ruleType: AlertRuleType.forecastBelowReserve,
            status: AlertRuleStatus.triggered,
            summary:
                'Holding alert for "${plan.title}" until estimate clears $reserve% by +${AlertSettings.forecastReserveClearMarginPct.round()}%.',
            measuredValueLabel: rangeStr,
            lastCheckedEpochMs: snap.capturedAtEpochMs,
          ),
        );
      }
      return _SingleRuleOutcome(
        nextEntry: prev.copyWith(acknowledgedCurrent: false),
        detail: AlertEvaluationDetail(
          ruleType: AlertRuleType.forecastBelowReserve,
          status: AlertRuleStatus.readyMonitoring,
          summary:
              'Tight margin for "${plan.title}" ($rangeStr vs $reserve% reserve).',
          measuredValueLabel: rangeStr,
          lastCheckedEpochMs: snap.capturedAtEpochMs,
        ),
      );
    }

    final freshSuffix = freshnessSuffix(
      snap,
      isBackgroundCheckIn: context.isBackgroundCheckIn,
    );
    final request = AlertNotificationRequest(
      notificationId: notificationIdForRule(AlertRuleType.forecastBelowReserve),
      channelId: AlertRuleType.forecastBelowReserve.channelId,
      ruleType: AlertRuleType.forecastBelowReserve,
      title: '"${plan.title}" may dip below your $reserve% reserve',
      body:
          'Model estimate: $low%–$high% ending range (middle $base% vs $reserve% reserve goal). $freshSuffix. Open Improve to test smaller changes.',
      dedupKey: dedupKey,
      targetRoute: '/improve',
      contextSummary:
          '"${plan.title}" Model estimate $low%–$high% (base $base%) below $reserve% reserve. $freshSuffix.',
      nextActionHint: 'Open Improve or review forecast assumptions.',
      capturedAtEpochMs: snap.capturedAtEpochMs,
      isCriticalEscalation: isCritical,
      suggestedSettingsConfirmation: 'stay_on_saver',
    );

    return _applyDeliveryGates(
      rule: AlertRuleType.forecastBelowReserve,
      settings: settings,
      prev: prev,
      context: context,
      quietActive: quietActive,
      dedupKey: dedupKey,
      isCritical: isCritical,
      measuredLabel: rangeStr,
      checkedAtMs: snap.capturedAtEpochMs,
      candidateNotification: request,
    );
  }

  static _SingleRuleOutcome _evaluateStaleRule({
    required AlertSettings settings,
    required AlertRuleStateEntry prev,
    required AlertEvaluationContext context,
    required TelemetrySnapshot snap,
    required bool isStaleObs,
    required int ageMs,
    required bool quietActive,
  }) {
    if (!isStaleObs) {
      return _SingleRuleOutcome(
        nextEntry: prev.copyWith(
          isTriggered: false,
          acknowledgedCurrent: false,
          criticalFiredForEpisode: false,
          lastClearedEpochMs: prev.isTriggered
              ? context.nowEpochMs
              : prev.lastClearedEpochMs,
          clearDedupKey: true,
        ),
        detail: AlertEvaluationDetail(
          ruleType: AlertRuleType.staleData,
          status: AlertRuleStatus.readyMonitoring,
          summary:
              'Latest observation is current (${formatTimeLabel(snap.capturedAtEpochMs)}).',
          measuredValueLabel: formatTimeLabel(snap.capturedAtEpochMs),
          lastCheckedEpochMs: snap.capturedAtEpochMs,
        ),
      );
    }

    final int ageMin = (ageMs / 60000).round().clamp(31, 99999);
    const String dedupKey = 'stale:gt30m';
    final request = AlertNotificationRequest(
      notificationId: notificationIdForRule(AlertRuleType.staleData),
      channelId: AlertRuleType.staleData.channelId,
      ruleType: AlertRuleType.staleData,
      title: 'Battery data needs a refresh (${ageMin}m old)',
      body:
          'Last battery check was ${formatTimeLabel(snap.capturedAtEpochMs)} ($ageMin min ago; >30m threshold). Open Stay On to refresh before relying on a forecast.',
      dedupKey: dedupKey,
      targetRoute: '/',
      contextSummary:
          'Telemetry is $ageMin minutes old (stale > 30m). Refresh live battery reading before forecasting.',
      nextActionHint: 'Open Today and tap Refresh.',
      capturedAtEpochMs: snap.capturedAtEpochMs,
    );

    return _applyDeliveryGates(
      rule: AlertRuleType.staleData,
      settings: settings,
      prev: prev,
      context: context,
      quietActive: quietActive,
      dedupKey: dedupKey,
      isCritical: false,
      measuredLabel: '${ageMin}m old',
      checkedAtMs: snap.capturedAtEpochMs,
      candidateNotification: request,
    );
  }

  static _SingleRuleOutcome _applyDeliveryGates({
    required AlertRuleType rule,
    required AlertSettings settings,
    required AlertRuleStateEntry prev,
    required AlertEvaluationContext context,
    required bool quietActive,
    required String dedupKey,
    required bool isCritical,
    required String measuredLabel,
    required int checkedAtMs,
    required AlertNotificationRequest candidateNotification,
  }) {
    final bool sameEpisode = prev.lastDedupKey == dedupKey && prev.isTriggered;
    final bool sameAck =
        prev.lastDedupKey == dedupKey && prev.acknowledgedCurrent;

    // Newly critical escalation overrides prior same-episode latch / ack /
    // cooldown / quiet hours once, so critical levels aren't hidden indefinitely.
    final bool criticalEscalation = isCritical && !prev.criticalFiredForEpisode;

    if (sameEpisode && !criticalEscalation) {
      return _SingleRuleOutcome(
        nextEntry: prev,
        detail: AlertEvaluationDetail(
          ruleType: rule,
          status: AlertRuleStatus.triggered,
          summary:
              'Alert active ($measuredLabel) — deduplicated until hysteresis clear or Acknowledge.',
          measuredValueLabel: measuredLabel,
          lastCheckedEpochMs: checkedAtMs,
          isCritical: isCritical,
        ),
      );
    }

    if (sameAck && !criticalEscalation) {
      return _SingleRuleOutcome(
        nextEntry: prev,
        detail: AlertEvaluationDetail(
          ruleType: rule,
          status: AlertRuleStatus.acknowledged,
          summary:
              'Acknowledged ($measuredLabel) — stays quiet until crossing resets.',
          measuredValueLabel: measuredLabel,
          lastCheckedEpochMs: checkedAtMs,
          isCritical: isCritical,
        ),
      );
    }

    final int? snoozeUntil = prev.snoozedUntilEpochMs;
    if (snoozeUntil != null &&
        context.nowEpochMs < snoozeUntil &&
        !criticalEscalation) {
      return _SingleRuleOutcome(
        nextEntry: prev,
        detail: AlertEvaluationDetail(
          ruleType: rule,
          status: AlertRuleStatus.snoozed,
          summary:
              'Snoozed until ${formatTimeLabel(snoozeUntil)} (current: $measuredLabel).',
          measuredValueLabel: measuredLabel,
          lastCheckedEpochMs: checkedAtMs,
          isCritical: isCritical,
        ),
      );
    }

    final int cooldownMs = settings.cooldownMinutes * 60 * 1000;
    final int? lastFired = prev.lastTriggeredEpochMs;
    if (lastFired != null &&
        context.nowEpochMs - lastFired < cooldownMs &&
        !criticalEscalation) {
      return _SingleRuleOutcome(
        nextEntry: prev.copyWith(isTriggered: true, lastDedupKey: dedupKey),
        detail: AlertEvaluationDetail(
          ruleType: rule,
          status: AlertRuleStatus.cooledDown,
          summary:
              'In ${settings.cooldownMinutes}m cooldown after last alert ($measuredLabel).',
          measuredValueLabel: measuredLabel,
          lastCheckedEpochMs: checkedAtMs,
          isCritical: isCritical,
        ),
      );
    }

    if (quietActive && !criticalEscalation) {
      return _SingleRuleOutcome(
        nextEntry: prev.copyWith(isTriggered: true, lastDedupKey: dedupKey),
        detail: AlertEvaluationDetail(
          ruleType: rule,
          status: AlertRuleStatus.quietHoursSuppressed,
          summary:
              'Quiet hours (${settings.quietStartHour}:00–${settings.quietEndHour}:00) held non-critical alert ($measuredLabel).',
          measuredValueLabel: measuredLabel,
          lastCheckedEpochMs: checkedAtMs,
          isCritical: isCritical,
        ),
      );
    }

    if (!context.permissionGranted || !context.appNotificationsEnabled) {
      return _SingleRuleOutcome(
        nextEntry: prev.copyWith(
          isTriggered: true,
          criticalFiredForEpisode: isCritical || prev.criticalFiredForEpisode,
          lastDedupKey: dedupKey,
          clearSnooze: true,
        ),
        detail: AlertEvaluationDetail(
          ruleType: rule,
          status: AlertRuleStatus.permissionBlocked,
          summary:
              'Threshold reached ($measuredLabel), but OS notification permission is off. In-app status still active.',
          measuredValueLabel: measuredLabel,
          lastCheckedEpochMs: checkedAtMs,
          isCritical: isCritical,
        ),
      );
    }

    if (context.blockedChannelIds.contains(rule.channelId)) {
      return _SingleRuleOutcome(
        nextEntry: prev.copyWith(
          isTriggered: true,
          criticalFiredForEpisode: isCritical || prev.criticalFiredForEpisode,
          lastDedupKey: dedupKey,
          clearSnooze: true,
        ),
        detail: AlertEvaluationDetail(
          ruleType: rule,
          status: AlertRuleStatus.channelBlocked,
          summary:
              'Threshold reached ($measuredLabel), but this notification channel is muted in Android Settings.',
          measuredValueLabel: measuredLabel,
          lastCheckedEpochMs: checkedAtMs,
          isCritical: isCritical,
        ),
      );
    }

    return _SingleRuleOutcome(
      nextEntry: prev.copyWith(
        isTriggered: true,
        acknowledgedCurrent: false,
        criticalFiredForEpisode: isCritical || prev.criticalFiredForEpisode,
        lastTriggeredEpochMs: context.nowEpochMs,
        lastDedupKey: dedupKey,
        clearSnooze: true,
      ),
      detail: AlertEvaluationDetail(
        ruleType: rule,
        status: AlertRuleStatus.triggered,
        summary: candidateNotification.title,
        measuredValueLabel: measuredLabel,
        lastCheckedEpochMs: checkedAtMs,
        isCritical: isCritical,
      ),
      notification: candidateNotification,
    );
  }
}

class _SingleRuleOutcome {
  const _SingleRuleOutcome({
    required this.nextEntry,
    required this.detail,
    this.notification,
  });

  final AlertRuleStateEntry nextEntry;
  final AlertEvaluationDetail detail;
  final AlertNotificationRequest? notification;
}
