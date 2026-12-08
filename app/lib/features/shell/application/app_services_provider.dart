import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../data/db/stay_on_database.dart';
import '../../../data/db/stay_on_sql_executor.dart';
import '../../../data/preferences/stay_on_preferences.dart';
import '../../../data/repositories/sqlite_battery_sample_repository.dart';
import '../../../data/repositories/sqlite_calibration_repository.dart';
import '../../../data/repositories/sqlite_device_capability_repository.dart';
import '../../../data/repositories/sqlite_forecast_repository.dart';
import '../../../data/repositories/sqlite_learned_routine_repository.dart';
import '../../../data/repositories/sqlite_local_data_admin_repository.dart';
import '../../../data/repositories/sqlite_mission_repository.dart';
import '../../../data/repositories/sqlite_recommendation_repository.dart';
import '../../../domain/evidence/diagnostic_ring_buffer.dart';
import '../../../domain/ports/evidence_export_port.dart';
import '../../../domain/ports/local_language_model_port.dart';
import '../../../domain/ports/notification_port.dart';
import '../../../domain/ports/safe_action_port.dart';
import '../../../domain/ports/telemetry_port.dart';
import '../../../domain/repositories/battery_sample_repository.dart';
import '../../../domain/repositories/calibration_repository.dart';
import '../../../domain/repositories/device_capability_repository.dart';
import '../../../domain/repositories/forecast_repository.dart';
import '../../../domain/repositories/learned_routine_repository.dart';
import '../../../domain/repositories/local_data_admin_repository.dart';
import '../../../domain/repositories/mission_repository.dart';
import '../../../domain/repositories/recommendation_repository.dart';
import '../../../platform/android_local_model_adapter.dart';
import '../../../platform/android_notification_adapter.dart';
import '../../../platform/android_telemetry_adapter.dart';

final androidAdapterProvider = Provider<AndroidTelemetryAdapter>((ref) {
  return AndroidTelemetryAdapter();
});

final telemetryPortProvider = Provider<TelemetryPort>((ref) {
  return ref.watch(androidAdapterProvider);
});

final safeActionPortProvider = Provider<SafeActionPort>((ref) {
  return ref.watch(androidAdapterProvider);
});

final lifecyclePortProvider = Provider<LifecyclePort>((ref) {
  return ref.watch(androidAdapterProvider);
});

final evidenceExportPortProvider = Provider<EvidenceExportPort>((ref) {
  return ref.watch(androidAdapterProvider);
});

final notificationPortProvider = Provider<NotificationPort>((ref) {
  return AndroidNotificationAdapter();
});

final localLanguageModelPortProvider = Provider<LocalLanguageModelPort>((ref) {
  return AndroidLocalModelAdapter();
});

final diagnosticRingBufferProvider = Provider<DiagnosticRingBuffer>((ref) {
  return DiagnosticRingBuffer();
});

final preferencesStoreProvider = Provider<StayOnPreferencesStore>((ref) {
  return SharedPrefsStayOnStore(SharedPreferences.getInstance);
});

/// Optional database provider returning `null` if local storage cannot open
/// in the current runtime environment so the UI still degrades gracefully.
final stayOnDatabaseProvider = FutureProvider<StayOnSqlDatabase?>((ref) async {
  try {
    final db = await StayOnDatabase.open();
    ref.onDispose(() {
      db.close();
    });
    return db;
  } catch (_) {
    return null;
  }
});

final deviceCapabilityRepoProvider =
    FutureProvider<DeviceCapabilityRepository?>((ref) async {
      final db = await ref.watch(stayOnDatabaseProvider.future);
      if (db == null) return null;
      return SqliteDeviceCapabilityRepository(db);
    });

final batterySampleRepoProvider = FutureProvider<BatterySampleRepository?>((
  ref,
) async {
  final db = await ref.watch(stayOnDatabaseProvider.future);
  if (db == null) return null;
  return SqliteBatterySampleRepository(db);
});

final calibrationRepoProvider = FutureProvider<CalibrationRepository?>((
  ref,
) async {
  final db = await ref.watch(stayOnDatabaseProvider.future);
  if (db == null) return null;
  return SqliteCalibrationRepository(db);
});

final missionRepoProvider = FutureProvider<MissionRepository?>((ref) async {
  final db = await ref.watch(stayOnDatabaseProvider.future);
  if (db == null) return null;
  return SqliteMissionRepository(db);
});

final forecastRepoProvider = FutureProvider<ForecastRepository?>((ref) async {
  final db = await ref.watch(stayOnDatabaseProvider.future);
  if (db == null) return null;
  return SqliteForecastRepository(db);
});

final recommendationRepoProvider = FutureProvider<RecommendationRepository?>((
  ref,
) async {
  final db = await ref.watch(stayOnDatabaseProvider.future);
  if (db == null) return null;
  return SqliteRecommendationRepository(db);
});

final localDataAdminRepoProvider = FutureProvider<LocalDataAdminRepository?>((
  ref,
) async {
  final db = await ref.watch(stayOnDatabaseProvider.future);
  if (db == null) return null;
  final prefs = ref.watch(preferencesStoreProvider);
  return SqliteLocalDataAdminRepository(db, prefs);
});

final learnedRoutineRepoProvider = FutureProvider<LearnedRoutineRepository?>((
  ref,
) async {
  final db = await ref.watch(stayOnDatabaseProvider.future);
  if (db == null) return null;
  return SqliteLearnedRoutineRepository(db);
});
