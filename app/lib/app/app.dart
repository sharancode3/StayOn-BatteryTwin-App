import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/stay_on_theme.dart';
import '../features/alerts/presentation/alerts_controller.dart';
import '../features/settings/presentation/settings_controller.dart';
import '../features/shell/presentation/shell_state_providers.dart';
import 'router.dart';

/// Root Material 3 application widget for Stay On: A BatteryTwin.
class StayOnApp extends ConsumerWidget {
  const StayOnApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final settings = ref.watch(settingsControllerProvider);
    ref.watch(alertsControllerProvider);
    final userReducedMotion =
        ref.watch(reducedMotionPreferenceProvider) || settings.reducedMotion;

    return MaterialApp.router(
      title: 'Stay On: A BatteryTwin',
      debugShowCheckedModeBanner: false,
      theme: StayOnTheme.light(),
      darkTheme: StayOnTheme.dark(),
      themeMode: settings.themeMode,
      routerConfig: router,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: isDark
              ? SystemUiOverlayStyle.light
              : SystemUiOverlayStyle.dark,
          child: MediaQuery(
            data: media.copyWith(
              disableAnimations: media.disableAnimations || userReducedMotion,
            ),
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
    );
  }
}
