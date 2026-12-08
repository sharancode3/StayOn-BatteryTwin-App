import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'data/preferences/stay_on_preferences.dart';
import 'features/settings/presentation/settings_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final initialSettings = await _preloadStartupSettings();
  runApp(
    ProviderScope(
      overrides: [
        initialAppSettingsProvider.overrideWithValue(initialSettings),
      ],
      child: const StayOnApp(),
    ),
  );
}

Future<AppSettingsState> _preloadStartupSettings() async {
  try {
    final store = SharedPrefsStayOnStore(SharedPreferences.getInstance);
    final rawTheme = await store.getThemeModeName();
    final savedReducedMotion = await store.getReducedMotion();
    final savedSaver = await store.getSelfSaverEnabled();
    final savedBgOptIn = await store.getBackgroundCheckInOptIn();
    final savedLocalModel = await store.getAssistantLocalModelOptIn();
    return AppSettingsState(
      themeMode: AppSettingsState.parseThemeMode(rawTheme),
      reducedMotion: savedReducedMotion || savedSaver,
      backgroundCheckInOptIn: savedBgOptIn,
      assistantLocalModelOptIn: savedLocalModel,
      isLoaded: true,
    );
  } catch (_) {
    return const AppSettingsState(themeMode: ThemeMode.light, isLoaded: true);
  }
}
