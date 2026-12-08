import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/alerts/alert_models.dart';
import '../../domain/models/provenance.dart';

/// Approved simple preference store backed by `shared_preferences` (`03-TRD.md` §2).
/// Stores only app flags — never raw time series, PII, or app inventories.
abstract interface class StayOnPreferencesStore {
  Future<bool> getSelfSaverEnabled();
  Future<void> setSelfSaverEnabled(bool enabled);

  Future<TelemetrySource> getActiveTelemetrySource();
  Future<void> setActiveTelemetrySource(TelemetrySource source);

  Future<bool> getReducedMotion();
  Future<void> setReducedMotion(bool enabled);

  Future<String> getThemeModeName();
  Future<void> setThemeModeName(String modeName);

  Future<bool> getBackgroundCheckInOptIn();
  Future<void> setBackgroundCheckInOptIn(bool enabled);

  Future<bool> getAssistantLocalModelOptIn();
  Future<void> setAssistantLocalModelOptIn(bool enabled);

  Future<bool> getOnboardingAcknowledged();
  Future<void> setOnboardingAcknowledged(bool acknowledged);

  Future<int?> getLastObservationEpochMs();
  Future<void> setLastObservationEpochMs(int epochMs);

  Future<AlertSettings> getAlertSettings();
  Future<void> setAlertSettings(AlertSettings settings);

  Future<Map<AlertRuleType, AlertRuleStateEntry>> getAlertRuntimeState();
  Future<void> setAlertRuntimeState(
    Map<AlertRuleType, AlertRuleStateEntry> stateMap,
  );

  Future<void> clearAll();
}

class SharedPrefsStayOnStore implements StayOnPreferencesStore {
  SharedPrefsStayOnStore(this._prefsLoader);

  final Future<SharedPreferences> Function() _prefsLoader;

  static const String _keySelfSaver = 'self_saver_enabled';
  static const String _keySource = 'active_telemetry_source';
  static const String _keyReducedMotion = 'reduced_motion_pref';
  static const String _keyThemeMode = 'theme_mode_pref';
  static const String _keyBackgroundCheckInOptIn = 'bg_checkin_opt_in_pref';
  static const String _keyAssistantLocalModelOptIn =
      'assistant_local_model_opt_in_pref';
  static const String _keyOnboarding = 'onboarding_acknowledged';
  static const String _keyLastObservationMs = 'last_observation_epoch_ms';
  static const String _keyAlertSettingsJson = 'alert_settings_json';
  static const String _keyAlertRuntimeStateJson = 'alert_runtime_state_json';

  Future<bool> _safeGetBool(String key, {required bool fallback}) async {
    try {
      final prefs = await _prefsLoader();
      final raw = prefs.get(key);
      if (raw is bool) return raw;
      return fallback;
    } catch (_) {
      return fallback;
    }
  }

  @override
  Future<bool> getSelfSaverEnabled() =>
      _safeGetBool(_keySelfSaver, fallback: false);

  @override
  Future<void> setSelfSaverEnabled(bool enabled) async {
    final prefs = await _prefsLoader();
    await prefs.setBool(_keySelfSaver, enabled);
  }

  @override
  Future<TelemetrySource> getActiveTelemetrySource() async {
    try {
      final prefs = await _prefsLoader();
      final raw = prefs.get(_keySource);
      if (raw is! String) return TelemetrySource.liveDevice;
      return TelemetrySource.fromDb(raw);
    } catch (_) {
      return TelemetrySource.liveDevice;
    }
  }

  @override
  Future<void> setActiveTelemetrySource(TelemetrySource source) async {
    final prefs = await _prefsLoader();
    await prefs.setString(_keySource, source.dbValue);
  }

  @override
  Future<bool> getReducedMotion() =>
      _safeGetBool(_keyReducedMotion, fallback: false);

  @override
  Future<void> setReducedMotion(bool enabled) async {
    final prefs = await _prefsLoader();
    await prefs.setBool(_keyReducedMotion, enabled);
  }

  @override
  Future<String> getThemeModeName() async {
    try {
      final prefs = await _prefsLoader();
      final raw = prefs.get(_keyThemeMode);
      if (raw == 'light' || raw == 'dark' || raw == 'system') {
        return raw! as String;
      }
      return 'light';
    } catch (_) {
      return 'light';
    }
  }

  @override
  Future<void> setThemeModeName(String modeName) async {
    final normalized = (modeName == 'dark' || modeName == 'system')
        ? modeName
        : 'light';
    final prefs = await _prefsLoader();
    await prefs.setString(_keyThemeMode, normalized);
  }

  @override
  Future<bool> getBackgroundCheckInOptIn() =>
      _safeGetBool(_keyBackgroundCheckInOptIn, fallback: false);

  @override
  Future<void> setBackgroundCheckInOptIn(bool enabled) async {
    final prefs = await _prefsLoader();
    await prefs.setBool(_keyBackgroundCheckInOptIn, enabled);
  }

  @override
  Future<bool> getAssistantLocalModelOptIn() =>
      _safeGetBool(_keyAssistantLocalModelOptIn, fallback: false);

  @override
  Future<void> setAssistantLocalModelOptIn(bool enabled) async {
    final prefs = await _prefsLoader();
    await prefs.setBool(_keyAssistantLocalModelOptIn, enabled);
  }

  @override
  Future<bool> getOnboardingAcknowledged() =>
      _safeGetBool(_keyOnboarding, fallback: false);

  @override
  Future<void> setOnboardingAcknowledged(bool acknowledged) async {
    final prefs = await _prefsLoader();
    await prefs.setBool(_keyOnboarding, acknowledged);
  }

  @override
  Future<int?> getLastObservationEpochMs() async {
    try {
      final prefs = await _prefsLoader();
      final raw = prefs.get(_keyLastObservationMs);
      if (raw is int) return raw;
      if (raw is num) return raw.toInt();
      return null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> setLastObservationEpochMs(int epochMs) async {
    final prefs = await _prefsLoader();
    await prefs.setInt(_keyLastObservationMs, epochMs);
  }

  @override
  Future<AlertSettings> getAlertSettings() async {
    try {
      final prefs = await _prefsLoader();
      final raw = prefs.get(_keyAlertSettingsJson);
      if (raw is! String || raw.isEmpty) return const AlertSettings();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const AlertSettings();
      return AlertSettings.fromJsonMap(decoded.cast<String, Object?>());
    } catch (_) {
      return const AlertSettings();
    }
  }

  @override
  Future<void> setAlertSettings(AlertSettings settings) async {
    final prefs = await _prefsLoader();
    await prefs.setString(
      _keyAlertSettingsJson,
      jsonEncode(settings.toJsonMap()),
    );
  }

  @override
  Future<Map<AlertRuleType, AlertRuleStateEntry>> getAlertRuntimeState() async {
    try {
      final prefs = await _prefsLoader();
      final raw = prefs.get(_keyAlertRuntimeStateJson);
      if (raw is! String || raw.isEmpty) return const {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      final out = <AlertRuleType, AlertRuleStateEntry>{};
      for (final entry in decoded.entries) {
        final rule = AlertRuleType.fromId(entry.key.toString());
        if (rule != null && entry.value is Map) {
          out[rule] = AlertRuleStateEntry.fromJsonMap(
            (entry.value as Map).cast<String, Object?>(),
          );
        }
      }
      return out;
    } catch (_) {
      return const {};
    }
  }

  @override
  Future<void> setAlertRuntimeState(
    Map<AlertRuleType, AlertRuleStateEntry> stateMap,
  ) async {
    final prefs = await _prefsLoader();
    final encoded = <String, Object?>{
      for (final e in stateMap.entries) e.key.id: e.value.toJsonMap(),
    };
    await prefs.setString(_keyAlertRuntimeStateJson, jsonEncode(encoded));
  }

  @override
  Future<void> clearAll() async {
    final prefs = await _prefsLoader();
    await prefs.clear();
  }
}
