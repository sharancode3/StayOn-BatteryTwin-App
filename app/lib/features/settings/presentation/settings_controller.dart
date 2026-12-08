import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/ports/safe_action_port.dart';
import '../../shell/application/app_services_provider.dart';
import '../../shell/presentation/shell_state_providers.dart';
import '../../telemetry/presentation/battery_center_controller.dart';

/// Persisted application preferences for Stay On (`Stage 02` Settings).
class AppSettingsState extends Equatable {
  const AppSettingsState({
    this.themeMode = ThemeMode.light,
    this.reducedMotion = false,
    this.backgroundCheckInOptIn = false,
    this.assistantLocalModelOptIn = false,
    this.isLoaded = false,
    this.statusMessage,
  });

  final ThemeMode themeMode;
  final bool reducedMotion;
  final bool backgroundCheckInOptIn;
  final bool assistantLocalModelOptIn;
  final bool isLoaded;
  final String? statusMessage;

  static ThemeMode parseThemeMode(String raw) {
    return switch (raw) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => ThemeMode.light,
    };
  }

  static String encodeThemeMode(ThemeMode mode) {
    return switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
  }

  AppSettingsState copyWith({
    ThemeMode? themeMode,
    bool? reducedMotion,
    bool? backgroundCheckInOptIn,
    bool? assistantLocalModelOptIn,
    bool? isLoaded,
    String? statusMessage,
    bool clearStatusMessage = false,
  }) {
    return AppSettingsState(
      themeMode: themeMode ?? this.themeMode,
      reducedMotion: reducedMotion ?? this.reducedMotion,
      backgroundCheckInOptIn:
          backgroundCheckInOptIn ?? this.backgroundCheckInOptIn,
      assistantLocalModelOptIn:
          assistantLocalModelOptIn ?? this.assistantLocalModelOptIn,
      isLoaded: isLoaded ?? this.isLoaded,
      statusMessage: clearStatusMessage
          ? null
          : (statusMessage ?? this.statusMessage),
    );
  }

  @override
  List<Object?> get props => [
    themeMode,
    reducedMotion,
    backgroundCheckInOptIn,
    assistantLocalModelOptIn,
    isLoaded,
    statusMessage,
  ];
}

/// Optional synchronously preloaded startup settings injected from `main()`
/// so the very first frame uses the exact saved ThemeMode without flashing.
final initialAppSettingsProvider = Provider<AppSettingsState?>((ref) => null);

final settingsControllerProvider =
    StateNotifierProvider<SettingsController, AppSettingsState>((ref) {
      return SettingsController(ref);
    });

class SettingsController extends StateNotifier<AppSettingsState> {
  SettingsController(this._ref)
    : super(_ref.read(initialAppSettingsProvider) ?? const AppSettingsState()) {
    final seed = _ref.read(initialAppSettingsProvider);
    if (seed != null && seed.reducedMotion) {
      Future.microtask(
        () => _ref.read(reducedMotionPreferenceProvider.notifier).state = true,
      );
    }
    if (seed == null || !seed.isLoaded) {
      unawaited(load());
    }
  }

  final Ref _ref;

  Future<void> load() async {
    try {
      final prefs = _ref.read(preferencesStoreProvider);
      final rawTheme = await prefs.getThemeModeName();
      final savedReducedMotion = await prefs.getReducedMotion();
      final savedSaver = await prefs.getSelfSaverEnabled();
      final savedBgOptIn = await prefs.getBackgroundCheckInOptIn();
      final savedLocalModel = await prefs.getAssistantLocalModelOptIn();

      final bool effectiveReduced = savedReducedMotion || savedSaver;
      _ref.read(reducedMotionPreferenceProvider.notifier).state =
          effectiveReduced;

      state = state.copyWith(
        themeMode: AppSettingsState.parseThemeMode(rawTheme),
        reducedMotion: effectiveReduced,
        backgroundCheckInOptIn: savedBgOptIn,
        assistantLocalModelOptIn: savedLocalModel,
        isLoaded: true,
      );
    } catch (_) {
      state = state.copyWith(isLoaded: true);
    }
  }

  Future<void> setThemeMode(ThemeMode next) async {
    state = state.copyWith(themeMode: next, clearStatusMessage: true);
    try {
      await _ref
          .read(preferencesStoreProvider)
          .setThemeModeName(AppSettingsState.encodeThemeMode(next));
    } catch (_) {}
  }

  Future<void> setReducedMotion(bool enabled) async {
    _ref.read(reducedMotionPreferenceProvider.notifier).state = enabled;
    state = state.copyWith(reducedMotion: enabled, clearStatusMessage: true);
    try {
      await _ref.read(preferencesStoreProvider).setReducedMotion(enabled);
    } catch (_) {}
  }

  Future<void> setBackgroundCheckInOptIn(bool enabled) async {
    state = state.copyWith(
      backgroundCheckInOptIn: enabled,
      clearStatusMessage: true,
    );
    try {
      await _ref
          .read(preferencesStoreProvider)
          .setBackgroundCheckInOptIn(enabled);
    } catch (_) {}

    final port = _ref.read(safeActionPortProvider);
    if (port is LifecyclePort) {
      final lifecycle = port as LifecyclePort;
      final isSaverOn = _ref
          .read(batteryCenterControllerProvider)
          .isStayOnSaverOn;
      try {
        if (enabled) {
          final res = await lifecycle.schedulePeriodicCheckIn(
            requiresCharging: isSaverOn,
          );
          state = state.copyWith(
            statusMessage:
                res.message ??
                'Opportunistic 15m+ check-in scheduled (Android may delay work under Doze).',
          );
        } else {
          final res = await lifecycle.cancelPeriodicCheckIn();
          state = state.copyWith(
            statusMessage:
                res.message ??
                'Background check-in turned off; telemetry reads only while Stay On is open.',
          );
        }
        await _ref
            .read(batteryCenterControllerProvider.notifier)
            .refreshNow(reprobeCapabilities: false);
      } catch (_) {}
    } else {
      state = state.copyWith(
        statusMessage: enabled
            ? 'Background check-in preference saved; Android scheduler unavailable on this host.'
            : 'Background check-in turned off.',
      );
    }
  }

  Future<void> setAssistantLocalModelOptIn(bool enabled) async {
    state = state.copyWith(
      assistantLocalModelOptIn: enabled,
      statusMessage: enabled
          ? 'Optional local language model enabled when an offline runtime is available; deterministic fallback remains ready.'
          : 'Using offline deterministic explanations only.',
    );
    try {
      await _ref
          .read(preferencesStoreProvider)
          .setAssistantLocalModelOptIn(enabled);
    } catch (_) {}
  }

  void setStatusMessage(String message) {
    state = state.copyWith(statusMessage: message);
  }

  Future<void> resetAfterDataWipe() async {
    _ref.read(reducedMotionPreferenceProvider.notifier).state = false;
    state = const AppSettingsState(themeMode: ThemeMode.light, isLoaded: true);
  }
}
