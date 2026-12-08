import 'stay_on_sql_executor.dart';

/// Canonical SQLite DDL, constraints, indices, and forward migrations matching
/// `05-data-model.md` §4.2 & §5.2 (`batterytwin.db`).
abstract final class StayOnSchemaSql {
  static const int currentVersion = 3;
  static const String databaseFileName = 'batterytwin.db';

  static const List<String> canonicalTables = [
    'device_capabilities',
    'battery_samples',
    'calibration_profiles',
    'missions',
    'mission_segments',
    'forecast_runs',
    'recommendation_decisions',
    'learned_routines',
  ];

  static const List<String> createStatements = [
    '''
CREATE TABLE IF NOT EXISTS device_capabilities (
  capability_id INTEGER PRIMARY KEY,
  coarse_device_key TEXT NOT NULL,
  supports_charge_counter INTEGER NOT NULL CHECK(supports_charge_counter IN (0,1)),
  supports_current_now INTEGER NOT NULL CHECK(supports_current_now IN (0,1)),
  supports_current_avg INTEGER NOT NULL CHECK(supports_current_avg IN (0,1)),
  supports_energy_counter INTEGER NOT NULL CHECK(supports_energy_counter IN (0,1)),
  supports_thermal_status INTEGER NOT NULL CHECK(supports_thermal_status IN (0,1)),
  supports_cycle_count INTEGER NOT NULL CHECK(supports_cycle_count IN (0,1)),
  current_sign_convention TEXT NOT NULL CHECK(current_sign_convention IN ('NEGATIVE_IS_DISCHARGE','POSITIVE_IS_DISCHARGE','UNKNOWN')),
  probed_at_epoch_ms INTEGER NOT NULL
);
''',
    '''
CREATE TABLE IF NOT EXISTS battery_samples (
  sample_id TEXT PRIMARY KEY,
  captured_at_epoch_ms INTEGER NOT NULL,
  elapsed_realtime_ms INTEGER NOT NULL,
  source_type TEXT NOT NULL CHECK(source_type IN ('LIVE_DEVICE','REPLAY_SCENARIO')),
  provenance_default TEXT NOT NULL CHECK(provenance_default IN ('measuredOsApi','simulated')),
  freshness_state TEXT NOT NULL CHECK(freshness_state IN ('fresh','aging','stale')),
  soc_pct INTEGER CHECK(soc_pct IS NULL OR (soc_pct BETWEEN 0 AND 100)),
  charge_state TEXT NOT NULL CHECK(charge_state IN ('charging','discharging','full','notCharging','unknown')),
  plug_source TEXT NOT NULL CHECK(plug_source IN ('unplugged','ac','usb','wireless','unknown')),
  voltage_mv INTEGER CHECK(voltage_mv IS NULL OR (voltage_mv BETWEEN 2000 AND 6000)),
  temperature_c REAL CHECK(temperature_c IS NULL OR (temperature_c BETWEEN -20.0 AND 80.0)),
  charge_counter_uah INTEGER CHECK(charge_counter_uah IS NULL OR charge_counter_uah > 0),
  current_now_ua INTEGER,
  energy_counter_nwh INTEGER CHECK(energy_counter_nwh IS NULL OR energy_counter_nwh > 0),
  thermal_severity TEXT NOT NULL CHECK(thermal_severity IN ('none','light','moderate','severe','critical','unavailable')),
  battery_health_cat TEXT NOT NULL CHECK(battery_health_cat IN ('good','overheat','dead','overVoltage','cold','unknown')),
  cycle_count INTEGER CHECK(cycle_count IS NULL OR cycle_count >= 0),
  is_os_power_save INTEGER NOT NULL CHECK(is_os_power_save IN (0,1)),
  network_transport TEXT NOT NULL CHECK(network_transport IN ('wifi','cellular','none','other','unavailable')),
  is_calibration_eligible INTEGER NOT NULL CHECK(is_calibration_eligible IN (0,1)),
  CHECK((source_type = 'REPLAY_SCENARIO' AND is_calibration_eligible = 0) OR source_type = 'LIVE_DEVICE'),
  CHECK((source_type = 'REPLAY_SCENARIO' AND provenance_default = 'simulated') OR (source_type = 'LIVE_DEVICE' AND provenance_default = 'measuredOsApi'))
);
''',
    '''
CREATE INDEX IF NOT EXISTS idx_samples_time
  ON battery_samples(source_type, captured_at_epoch_ms DESC);
''',
    '''
CREATE INDEX IF NOT EXISTS idx_samples_calib
  ON battery_samples(is_calibration_eligible, plug_source, captured_at_epoch_ms DESC);
''',
    '''
CREATE TABLE IF NOT EXISTS calibration_profiles (
  profile_id INTEGER PRIMARY KEY,
  coarse_device_key TEXT NOT NULL,
  model_version TEXT NOT NULL,
  alpha_dev REAL NOT NULL DEFAULT 1.0 CHECK(alpha_dev BETWEEN 0.5 AND 2.0),
  sample_count_n INTEGER NOT NULL DEFAULT 0 CHECK(sample_count_n >= 0),
  residual_ema_pct REAL NOT NULL DEFAULT 0.0,
  residual_std_pct REAL NOT NULL DEFAULT 0.0,
  effective_energy_mwh REAL NOT NULL DEFAULT 18000.0 CHECK(effective_energy_mwh BETWEEN 5000.0 AND 40000.0),
  last_clean_sample_id TEXT REFERENCES battery_samples(sample_id) ON DELETE SET NULL,
  last_updated_epoch_ms INTEGER NOT NULL,
  last_skip_reason TEXT
);
''',
    '''
CREATE TABLE IF NOT EXISTS missions (
  mission_id TEXT PRIMARY KEY,
  title TEXT NOT NULL,
  is_preset INTEGER NOT NULL CHECK(is_preset IN (0,1)),
  preset_code TEXT,
  horizon_min INTEGER NOT NULL CHECK(horizon_min BETWEEN 5 AND 1440),
  next_charge_epoch_ms INTEGER,
  reserve_soc_pct INTEGER NOT NULL DEFAULT 15 CHECK(reserve_soc_pct BETWEEN 5 AND 50),
  created_at_epoch_ms INTEGER NOT NULL,
  updated_at_epoch_ms INTEGER NOT NULL,
  is_deleted INTEGER NOT NULL DEFAULT 0 CHECK(is_deleted IN (0,1))
);
''',
    '''
CREATE TABLE IF NOT EXISTS mission_segments (
  segment_id TEXT PRIMARY KEY,
  mission_id TEXT NOT NULL REFERENCES missions(mission_id) ON DELETE CASCADE,
  seq_order INTEGER NOT NULL CHECK(seq_order >= 0),
  task_type TEXT NOT NULL CHECK(task_type IN ('navigation','camera_video','streaming','social_browsing','voice_audio','standby')),
  duration_min INTEGER NOT NULL CHECK(duration_min BETWEEN 1 AND 1440),
  priority TEXT NOT NULL CHECK(priority IN ('critical','normal','deferrable')),
  brightness_tier TEXT NOT NULL CHECK(brightness_tier IN ('low','medium','high')),
  network_signal_tier TEXT NOT NULL CHECK(network_signal_tier IN ('wifi_good','4g_good','5g_good','cellular_weak','offline')),
  camera_tier TEXT NOT NULL CHECK(camera_tier IN ('none','photo_preview','video_1080p','video_4k')),
  thermal_assumption TEXT NOT NULL CHECK(thermal_assumption IN ('cool_normal','warm_outdoor','hot_throttling')),
  display_label TEXT
);
''',
    '''
CREATE INDEX IF NOT EXISTS idx_segments_mission
  ON mission_segments(mission_id, seq_order ASC);
''',
    '''
CREATE TABLE IF NOT EXISTS forecast_runs (
  run_id TEXT PRIMARY KEY,
  mission_id TEXT NOT NULL REFERENCES missions(mission_id) ON DELETE CASCADE,
  model_version TEXT NOT NULL,
  run_kind TEXT NOT NULL CHECK(run_kind IN ('LIVE_FORECAST','TIMED_VALIDATION','DETERMINISTIC_REPLAY')),
  is_simulated INTEGER NOT NULL CHECK(is_simulated IN (0,1)),
  provenance TEXT NOT NULL CHECK(provenance IN ('modelEstimate','simulated')),
  start_sample_id TEXT REFERENCES battery_samples(sample_id) ON DELETE SET NULL,
  start_soc_pct INTEGER NOT NULL CHECK(start_soc_pct BETWEEN 0 AND 100),
  baseline_end_soc_pct REAL,
  baseline_rate_pct_per_hr REAL,
  baseline_status TEXT NOT NULL,
  twin_low_end_soc REAL NOT NULL,
  twin_base_end_soc REAL NOT NULL,
  twin_high_end_soc REAL NOT NULL,
  risk_band TEXT NOT NULL CHECK(risk_band IN ('comfortable','tightMargin','atRisk','unlikely')),
  confidence_band TEXT NOT NULL CHECK(confidence_band IN ('high','medium','low','uncalibrated')),
  confidence_rationale TEXT NOT NULL,
  uncertainty_drivers_json TEXT NOT NULL,
  observed_end_soc_pct INTEGER CHECK(observed_end_soc_pct IS NULL OR (observed_end_soc_pct BETWEEN 0 AND 100)),
  observed_end_epoch_ms INTEGER,
  observed_delta_soc_pct REAL,
  validation_status TEXT NOT NULL CHECK(validation_status IN ('PENDING','COMPLETED_CLEAN','SKIPPED_CHARGED','SKIPPED_STALE','SIMULATED_ONLY')),
  end_sample_id TEXT REFERENCES battery_samples(sample_id) ON DELETE SET NULL,
  activity_adherence TEXT NOT NULL DEFAULT 'UNCONFIRMED' CHECK(activity_adherence IN ('UNCONFIRMED','MATCHED_PLAN','PARTLY_MATCHED','DIFFERENT_ACTIVITY','UNKNOWN')),
  adherence_confirmed_at_ms INTEGER,
  created_at_epoch_ms INTEGER NOT NULL,
  CHECK((is_simulated = 1 AND validation_status = 'SIMULATED_ONLY' AND provenance = 'simulated') OR (is_simulated = 0 AND validation_status != 'SIMULATED_ONLY' AND provenance = 'modelEstimate'))
);
''',
    '''
CREATE INDEX IF NOT EXISTS idx_runs_eval
  ON forecast_runs(is_simulated, validation_status, created_at_epoch_ms DESC);
''',
    '''
CREATE TABLE IF NOT EXISTS recommendation_decisions (
  decision_id TEXT PRIMARY KEY,
  forecast_run_id TEXT NOT NULL REFERENCES forecast_runs(run_id) ON DELETE CASCADE,
  action_code TEXT NOT NULL,
  action_tier TEXT NOT NULL CHECK(action_tier IN ('DIRECT_SELF_CONTROL','SETTINGS_HANDOFF','SIMULATED_USER_PLAN')),
  provenance TEXT NOT NULL CHECK(provenance IN ('measuredOsApi','simulated','userEntered')),
  tradeoff_summary TEXT NOT NULL,
  benefit_direction TEXT NOT NULL,
  delta_base_soc_simulated REAL,
  simulated_risk_band TEXT CHECK(simulated_risk_band IS NULL OR simulated_risk_band IN ('comfortable','tightMargin','atRisk','unlikely')),
  decision_status TEXT NOT NULL CHECK(decision_status IN ('PROPOSED','APPLIED_IN_APP','HANDOFF_OPENED','USER_CONFIRMED_PLAN','DISMISSED','UNDONE')),
  user_confirmed_at_ms INTEGER,
  reverted_at_ms INTEGER
);
''',
    '''
CREATE INDEX IF NOT EXISTS idx_decisions_run
  ON recommendation_decisions(forecast_run_id);
''',
    '''
CREATE TABLE IF NOT EXISTS learned_routines (
  pattern_id TEXT PRIMARY KEY,
  label TEXT NOT NULL,
  time_bucket TEXT NOT NULL,
  dominant_task_type TEXT NOT NULL CHECK(dominant_task_type IN ('navigation','camera_video','streaming','social_browsing','voice_audio','standby')),
  typical_horizon_min INTEGER NOT NULL CHECK(typical_horizon_min BETWEEN 5 AND 1440),
  typical_reserve_pct INTEGER NOT NULL CHECK(typical_reserve_pct BETWEEN 5 AND 50),
  supporting_run_count INTEGER NOT NULL CHECK(supporting_run_count >= 0),
  confidence_label TEXT NOT NULL,
  is_user_edited INTEGER NOT NULL DEFAULT 0 CHECK(is_user_edited IN (0,1)),
  is_deleted INTEGER NOT NULL DEFAULT 0 CHECK(is_deleted IN (0,1)),
  updated_at_epoch_ms INTEGER NOT NULL
);
''',
  ];

  static Future<void> createSchema(StayOnSqlExecutor db) async {
    for (final stmt in createStatements) {
      await db.execute(stmt);
    }
  }

  /// Non-destructive forward migration entrypoint.
  static Future<void> upgradeSchema(
    StayOnSqlExecutor db, {
    required int oldVersion,
    required int newVersion,
  }) async {
    if (newVersion < oldVersion) {
      throw StateError(
        'Refusing destructive schema downgrade from v$oldVersion to v$newVersion',
      );
    }
    if (oldVersion == newVersion) return;

    // Version 1 is the initial approved canonical schema. Any missing v1
    // structures during forward upgrade are created idempotently.
    if (oldVersion < 1 && newVersion >= 1) {
      await createSchema(db);
    }

    // Version 2 adds end_sample_id and post-horizon activity adherence gating
    // on forecast_runs non-destructively while keeping existing rows intact.
    if (oldVersion < 2 && newVersion >= 2) {
      final info = await db.rawQuery('PRAGMA table_info(forecast_runs);');
      final existingCols = {
        for (final row in info)
          if (row['name'] is String) row['name']! as String,
      };
      if (!existingCols.contains('end_sample_id')) {
        await db.execute(
          'ALTER TABLE forecast_runs ADD COLUMN end_sample_id TEXT REFERENCES battery_samples(sample_id) ON DELETE SET NULL;',
        );
      }
      if (!existingCols.contains('activity_adherence')) {
        await db.execute(
          "ALTER TABLE forecast_runs ADD COLUMN activity_adherence TEXT NOT NULL DEFAULT 'UNCONFIRMED' CHECK(activity_adherence IN ('UNCONFIRMED','MATCHED_PLAN','PARTLY_MATCHED','DIFFERENT_ACTIVITY','UNKNOWN'));",
        );
      }
      if (!existingCols.contains('adherence_confirmed_at_ms')) {
        await db.execute(
          'ALTER TABLE forecast_runs ADD COLUMN adherence_confirmed_at_ms INTEGER;',
        );
      }
    }

    // Version 3 preserves display_label separately from generic task_type and
    // stores user-editable/deletable local routine suggestions cleanly.
    if (oldVersion < 3 && newVersion >= 3) {
      final segInfo = await db.rawQuery('PRAGMA table_info(mission_segments);');
      final segCols = {
        for (final row in segInfo)
          if (row['name'] is String) row['name']! as String,
      };
      if (segInfo.isNotEmpty && !segCols.contains('display_label')) {
        await db.execute(
          'ALTER TABLE mission_segments ADD COLUMN display_label TEXT;',
        );
      }
      await db.execute('''
CREATE TABLE IF NOT EXISTS learned_routines (
  pattern_id TEXT PRIMARY KEY,
  label TEXT NOT NULL,
  time_bucket TEXT NOT NULL,
  dominant_task_type TEXT NOT NULL CHECK(dominant_task_type IN ('navigation','camera_video','streaming','social_browsing','voice_audio','standby')),
  typical_horizon_min INTEGER NOT NULL CHECK(typical_horizon_min BETWEEN 5 AND 1440),
  typical_reserve_pct INTEGER NOT NULL CHECK(typical_reserve_pct BETWEEN 5 AND 50),
  supporting_run_count INTEGER NOT NULL CHECK(supporting_run_count >= 0),
  confidence_label TEXT NOT NULL,
  is_user_edited INTEGER NOT NULL DEFAULT 0 CHECK(is_user_edited IN (0,1)),
  is_deleted INTEGER NOT NULL DEFAULT 0 CHECK(is_deleted IN (0,1)),
  updated_at_epoch_ms INTEGER NOT NULL
);
''');
    }
  }
}
