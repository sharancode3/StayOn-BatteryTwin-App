# Data Model & Local Database Specification: Stay On: A BatteryTwin (`SNH-AD-03`)

**Document ID:** `BT-DATA-05`  
**App Name & Tagline:** **Stay On** (*A BatteryTwin*) — Launcher: `Stay On`  
**Event & Track:** SpectoV National Hackathon 2026 (`SNH'26`) — Track 3: App Development (`SNH-AD-03`: *BatteryTwin: Predictive Battery Intelligence*)  
**Upstream Baselines:**, [01-PRD.md](./01-PRD.md) (`BT-PRD-01`), [02-system-architecture.md](./02-system-architecture.md) (`BT-ARCH-02`), [03-TRD.md](./03-TRD.md) (`BT-TRD-03`), [04-workflows.md](./04-workflows.md) (`BT-WF-04`)  
**Date Authored:** December 5, 2026  
**Status:** Draft Data Model Specification (No SQL migration scripts or database implementation files created.)

---

## 1. Local-Only Justification, Privacy Exclusions & Optional Data Governance

### 1.1 Why the Schema Remains Strictly Local-Only
BatteryTwin uses a single on-device SQLite database (`batterytwin.db`) with **zero backend server, zero user accounts, and zero cloud sync** because:
1. **Device-Specific Calibration (`alpha_dev`):** Cross-device battery coefficients fail up to `62%` across hardware models (Zhang et al., 2010), so residual calibration must match *this* physical handset and its current cell age locally.
2. **Offline Availability (`BT-PRD-01` NFR):** 100% of telemetry, mission planning, forecasting, What-If simulation, and evidence logging operates in Airplane Mode.
3. **Privacy-by-Design (core architectural specifications §2 & §8):** Avoiding a remote backend eliminates account credentials, cross-user correlation risk, and cloud transmission of personal activity schedules.

*Concrete Condition That Would Require a Future Backend (`P2`, Explicitly Out of Scope Now):* Only a future crowdsourced peer-benchmarking feature (similar to *Carat*'s cross-device anomaly comparison) would justify a backend—and even then would require explicit opt-in consent, salted ephemeral cohort keys, and stripped mission text.

### 1.2 Explicitly Prohibited Fields (Never Collected or Persisted)
- **Hardware / Ad Identifiers:** IMEI, MEID, hardware `Build.SERIAL`, `ANDROID_ID` (`SSAID`), Google Advertising ID (`AD_ID`), MAC address.
- **Location & Network Identifiers:** Raw GPS coordinates/breadcrumbs, cell-tower IDs, Wi-Fi SSID/BSSID.
- **Personal App / Behavioral Inventories:** Third-party app lists (`QUERY_ALL_PACKAGES`), continuous `UsageStatsManager` app timelines, personal calendar/message text.

### 1.3 Optional P1 Data Governance (Disabled by Default in P0)
- **`PACKAGE_USAGE_STATS` Coarse Routine Prior (P1 Optional Only):** If later approved at Gate C and manually granted by the user, BatteryTwin reads only **derived aggregate hourly screen-on proportions** in memory without persisting any per-app list or package-name rows in SQLite. *Denial fallback:* 100% manual & preset mission entry. *Retention if enabled:* ephemeral `14-day` summary cached in `shared_preferences` and immediately wiped on permission revoke or `"Clear All Local Data"`.

---

## 2. Entity-Relationship (ER) Diagram

> **Legend & Boundary Notes:**  
> - Every persistent table resides in app-private internal storage (`/data/data/dev.batterytwin/databases/batterytwin.db`).  
> - `battery_samples.source_type` (`LIVE_DEVICE` vs. `REPLAY_SCENARIO`) and `forecast_runs.is_simulated` isolate deterministic simulation rows from live calibration (`calibration_profiles`).

```mermaid
erDiagram
    DEVICE_CAPABILITIES ||--o{ CALIBRATION_PROFILES : "scopes_coarse_key"
    BATTERY_SAMPLES ||--o{ CALIBRATION_PROFILES : "last_clean_anchor_when_live"
    BATTERY_SAMPLES ||--o{ FORECAST_RUNS : "measured_start_state_or_null"
    MISSIONS ||--|{ MISSION_SEGMENTS : "contains_ordered"
    MISSIONS ||--o{ FORECAST_RUNS : "evaluated_by"
    FORECAST_RUNS ||--o{ RECOMMENDATION_DECISIONS : "generates_variants"

    DEVICE_CAPABILITIES {
        integer capability_id PK
        text coarse_device_key "Manufacturer+Model+SDK (no IMEI)"
        integer supports_charge_counter
        integer supports_current_now
        integer supports_current_avg
        integer supports_energy_counter
        integer supports_thermal_status
        integer supports_cycle_count
        text current_sign_convention
        integer probed_at_epoch_ms
    }

    BATTERY_SAMPLES {
        text sample_id PK
        integer captured_at_epoch_ms
        integer elapsed_realtime_ms
        text source_type "LIVE_DEVICE | REPLAY_SCENARIO"
        text provenance_default "measuredOsApi | simulated"
        text freshness_state "fresh | aging | stale"
        integer soc_pct "0..100 or NULL"
        text charge_state
        text plug_source
        integer voltage_mv "NULL if Unavailable"
        real temperature_c "NULL if Unavailable"
        integer charge_counter_uah "NULL if Unavailable"
        integer current_now_ua "NULL if Unavailable"
        integer energy_counter_nwh "NULL if Unavailable"
        text thermal_severity
        text battery_health_cat
        integer cycle_count "NULL if Unavailable"
        integer is_os_power_save
        text network_transport
        integer is_calibration_eligible "0 for REPLAY/charging/stale"
    }

    CALIBRATION_PROFILES {
        integer profile_id PK
        text coarse_device_key FK
        text model_version
        real alpha_dev "Clamped 0.5..2.0"
        integer sample_count_n "N_cal >= 0"
        real residual_ema_pct
        real residual_std_pct
        real effective_energy_mwh
        text last_clean_sample_id FK "NULL if N_cal=0"
        integer last_updated_epoch_ms
        text last_skip_reason
    }

    MISSIONS {
        text mission_id PK
        text title
        integer is_preset
        text preset_code "NULL if custom"
        integer horizon_min
        integer next_charge_epoch_ms "NULL if relative horizon"
        integer reserve_soc_pct "5..50, default 15"
        integer created_at_epoch_ms
        integer updated_at_epoch_ms
        integer is_deleted
    }

    MISSION_SEGMENTS {
        text segment_id PK
        text mission_id FK
        integer seq_order
        text task_type
        integer duration_min
        text priority "critical | normal | deferrable"
        text brightness_tier
        text network_signal_tier
        text camera_tier
        text thermal_assumption
    }

    FORECAST_RUNS {
        text run_id PK
        text mission_id FK
        text model_version
        text run_kind "LIVE_FORECAST | TIMED_VALIDATION | DETERMINISTIC_REPLAY"
        integer is_simulated "0 or 1"
        text provenance "modelEstimate | simulated"
        text start_sample_id FK "NULL if replay/unlinked"
        integer start_soc_pct
        real baseline_end_soc_pct "NULL if Unavailable"
        real baseline_rate_pct_per_hr "NULL if Unavailable"
        text baseline_status
        real twin_low_end_soc
        real twin_base_end_soc
        real twin_high_end_soc
        text risk_band
        text confidence_band
        text confidence_rationale
        text uncertainty_drivers_json
        integer observed_end_soc_pct "NULL until real validation"
        integer observed_end_epoch_ms "NULL until real validation"
        real observed_delta_soc_pct "NULL until real validation"
        text validation_status
        text end_sample_id FK "NULL until observed validation"
        text activity_adherence "UNCONFIRMED | MATCHED_PLAN | PARTLY_MATCHED | DIFFERENT_ACTIVITY | UNKNOWN"
        integer adherence_confirmed_at_ms "NULL until user confirms"
        integer created_at_epoch_ms
    }

    RECOMMENDATION_DECISIONS {
        text decision_id PK
        text forecast_run_id FK
        text action_code
        text action_tier "DIRECT_SELF_CONTROL | SETTINGS_HANDOFF | SIMULATED_USER_PLAN"
        text provenance "measuredOsApi | simulated | userEntered"
        text tradeoff_summary
        text benefit_direction
        real delta_base_soc_simulated "NULL if no sim delta"
        text simulated_risk_band "NULL if no sim"
        text decision_status
        integer user_confirmed_at_ms "NULL if proposed"
        integer reverted_at_ms "NULL unless undone"
    }
```

*Explanation:* Seven compact SQLite tables keep device capabilities, raw samples, local calibration, mission definitions, forecast outputs, and user policy/what-if decisions strictly normalized and provenance-tagged. Foreign keys use `ON DELETE CASCADE` from `missions -> mission_segments` and `missions -> forecast_runs -> recommendation_decisions` for clean user edits and deletion.

---

## 3. Research-to-Field Necessity & Privacy Audit

Every proposed telemetry/session field is audited against **GreenHub Farmer (Matalonga et al., 2019)**, **Pereira et al. (2021)**, **Li et al. (2018)** (*Sherlock*), and **Carat (Oliner et al., 2013)**—all inspected at full-text PDF level (`2026-12-05`):

| Proposed Field / Group | Documented Feature Need | How Prior Study Collected / Derived It | Does Study Method Transfer to BatteryTwin? | Remaining Privacy & Data-Quality Tradeoff |
|---|---|---|---|---|
| **`captured_at_epoch_ms` + `elapsed_realtime_ms`** | Freshness (`WF-02`), Stage-0 rate window (`WF-03`), calibration gap detection (`WF-11`). | *GreenHub Farmer* stored UTC timestamps + upload deltas; *Sherlock* (Li 2018) sampled 553 fields every `5s–1m`. | **Partial:** Foreground timestamps transfer cleanly; 5s–1m continuous background sampling does **not** (Android Doze/`WorkManager >= 15m`). | Wall-clock time can drift on timezone/NTP changes; monotonic `elapsed_realtime_ms` catches reboots & clock jumps cleanly with zero PII. |
| **`soc_pct`, `charge_state`, `plug_source`, `voltage_mv`, `temperature_c`** | Core Basics (`FR-01`), charging break detection (`WF-11`), low-SOC/thermal multipliers (`FR-05`). | *GreenHub* `Samples` + `Battery Details` tables collected Android `BatteryManager` extras across `36k–87k+` devices. | **Yes (whole-device public APIs).** Cloud backend ingestion does **not** transfer (kept local-only). | `1%` `CAPACITY` quantization hides drain over short `<10m` windows; `BatteryDetails` thermistor measures pack temp, not SoC hotspot. |
| **`charge_counter_uah`, `current_now_ua`, `energy_counter_nwh`** | High-res calibration deltas (`WF-11`), live power readout (`WF-02`) when OEM hardware supports them. | *Groza et al. (2024)* used `CHARGE_COUNTER` over Wi-Fi ADB; *GreenHub* noted broad OEM property sparsity. | **Conditional:** Public APIs run without root, but OEMs frequently return `0` / `MIN_VALUE` for `ENERGY_COUNTER` & `CURRENT_NOW`. | Must store explicit `NULL` + `device_capabilities` flags rather than zero-filling missing hardware sensors. |
| **`network_transport` (`wifi/cellular/none`)** *(NO cell ID, NO SSID, NO byte dumps)* | Tail/radio context (`FR-01`, `WF-04`), comparison context. | *GreenHub* `Network Details` stored carrier/Wi-Fi/mobile type; *Sherlock* logged full cell-tower & packet stats. | **Transport class only.** Carrier/cell-ID/SSID/fine-location collection rejected as unnecessary PII risk. | Pereira et al. (2021) proved passive cellular vs Wi-Fi observational rates suffer selection bias; hence Mission Twin asks user's *planned* network & signal tier explicitly. |
| **`coarse_device_key`** (`Manufacturer+Model+SDK`, *zero IMEI/Ad-ID*) | Model-compatibility metadata (`P1`) & capability scoping (`00-shared-context` §2). | *GreenHub* used salted SHA hashes (`device_id`) + `brand/model/os_version` (`11.8k+` models) for cloud grouping. | **Local profile string only.** Salted cross-device cloud tracking not needed offline. | Coarse model string cannot distinguish battery replacement/cell wear -> mitigated by online `alpha_dev` learning. |
| **Explicitly Rejected Research Fields:** *Process rows (`749M+`), app-usage vectors (`RUV`), mobility cell-IDs, `15s` background logs* | Tested against PRD exclusion & privacy review (`referred-research-papers/README.md` §3, §7.3). | *GreenHub* collected `749M+` process rows; *Carat* collected running apps to build cohort trees; *Sherlock* logged app launches & GPS/cell history. | **Rejected:** Running-app enumeration is restricted on modern Android (`PACKAGE_USAGE_STATS` / package visibility) and single-phone logs cannot separate hogs from bugs (*Carat*). | Eliminates Play policy exposure & behavioral surveillance while keeping Mission Twin self-sufficient via user-entered task segments. |

---

## 4. Provenance Enums, Normalized Data Dictionary & Constraints

### 4.1 Canonical Sample & Entity Enums
- **`ProvenanceKind`:** `'measuredOsApi'`, `'observedProxy'`, `'userEntered'`, `'modelEstimate'`, `'simulated'`, `'unavailable'`
- **`TelemetrySource` (`source_type`):** `'LIVE_DEVICE'`, `'REPLAY_SCENARIO'`
- **`FreshnessState`:** `'fresh'` (`<= 5 min`), `'aging'` (`5–30 min`), `'stale'` (`> 30 min` / charging / reboot)
- **`ChargeState`:** `'charging'`, `'discharging'`, `'full'`, `'notCharging'`, `'unknown'`
- **`PlugSource`:** `'unplugged'`, `'ac'`, `'usb'`, `'wireless'`, `'unknown'`
- **`ThermalSeverity`:** `'none'`, `'light'`, `'moderate'`, `'severe'`, `'critical'`, `'unavailable'`
- **`RiskBand`:** `'comfortable'`, `'tightMargin'`, `'atRisk'`, `'unlikely'`
- **`ConfidenceBand`:** `'high'`, `'medium'`, `'low'`, `'uncalibrated'`

### 4.2 Table Specifications, Units, Constraints & Indices

#### Table 1: `device_capabilities`
- **Columns:** `capability_id INTEGER PRIMARY KEY` (singleton `1`), `coarse_device_key TEXT NOT NULL`, `supports_charge_counter INTEGER NOT NULL CHECK(supports_charge_counter IN (0,1))`, `supports_current_now INTEGER NOT NULL CHECK(...)`, `supports_current_avg INTEGER NOT NULL CHECK(...)`, `supports_energy_counter INTEGER NOT NULL CHECK(...)`, `supports_thermal_status INTEGER NOT NULL CHECK(...)`, `supports_cycle_count INTEGER NOT NULL CHECK(...)`, `current_sign_convention TEXT NOT NULL CHECK(current_sign_convention IN ('NEGATIVE_IS_DISCHARGE','POSITIVE_IS_DISCHARGE','UNKNOWN'))`, `probed_at_epoch_ms INTEGER NOT NULL`.

#### Table 2: `battery_samples` (`BatterySample`)
- **Columns & Units:** `sample_id TEXT PRIMARY KEY`, `captured_at_epoch_ms INTEGER NOT NULL`, `elapsed_realtime_ms INTEGER NOT NULL`, `source_type TEXT NOT NULL CHECK(source_type IN ('LIVE_DEVICE','REPLAY_SCENARIO'))`, `provenance_default TEXT NOT NULL CHECK(provenance_default IN ('measuredOsApi','simulated'))`, `freshness_state TEXT NOT NULL CHECK(freshness_state IN ('fresh','aging','stale'))`, `soc_pct INTEGER CHECK(soc_pct IS NULL OR (soc_pct BETWEEN 0 AND 100))` (`%`), `charge_state TEXT NOT NULL`, `plug_source TEXT NOT NULL`, `voltage_mv INTEGER CHECK(voltage_mv IS NULL OR (voltage_mv BETWEEN 2000 AND 6000))` (`mV`), `temperature_c REAL CHECK(temperature_c IS NULL OR (temperature_c BETWEEN -20.0 AND 80.0))` (`°C`), `charge_counter_uah INTEGER CHECK(charge_counter_uah IS NULL OR charge_counter_uah > 0)` (`µAh`), `current_now_ua INTEGER` (`µA`, `NULL` if unavailable), `energy_counter_nwh INTEGER CHECK(energy_counter_nwh IS NULL OR energy_counter_nwh > 0)` (`nWh`), `thermal_severity TEXT NOT NULL`, `battery_health_cat TEXT NOT NULL`, `cycle_count INTEGER CHECK(cycle_count IS NULL OR cycle_count >= 0)`, `is_os_power_save INTEGER NOT NULL CHECK(is_os_power_save IN (0,1))`, `network_transport TEXT NOT NULL CHECK(network_transport IN ('wifi','cellular','none','other','unavailable'))`, `is_calibration_eligible INTEGER NOT NULL CHECK(is_calibration_eligible IN (0,1))`.
- **Constraint Invariant:** `CHECK((source_type = 'REPLAY_SCENARIO' AND is_calibration_eligible = 0) OR source_type = 'LIVE_DEVICE')`.
- **Indices:** `idx_samples_time(source_type, captured_at_epoch_ms DESC)` (for Stage-0 trailing 30m baseline & 30-day retention prune), `idx_samples_calib(is_calibration_eligible, plug_source, captured_at_epoch_ms DESC)`.

#### Table 3: `calibration_profiles` (`CalibrationProfile`)
- **Columns & Units:** `profile_id INTEGER PRIMARY KEY` (singleton `1`), `coarse_device_key TEXT NOT NULL`, `model_version TEXT NOT NULL`, `alpha_dev REAL NOT NULL DEFAULT 1.0 CHECK(alpha_dev BETWEEN 0.5 AND 2.0)` (dimensionless scaler), `sample_count_n INTEGER NOT NULL DEFAULT 0 CHECK(sample_count_n >= 0)`, `residual_ema_pct REAL NOT NULL DEFAULT 0.0` (`%`), `residual_std_pct REAL NOT NULL DEFAULT 0.0` (`%`), `effective_energy_mwh REAL NOT NULL DEFAULT 18000.0 CHECK(effective_energy_mwh BETWEEN 5000.0 AND 40000.0)` (`mWh`), `last_clean_sample_id TEXT REFERENCES battery_samples(sample_id) ON DELETE SET NULL`, `last_updated_epoch_ms INTEGER NOT NULL`, `last_skip_reason TEXT` (`NULL` or reason code e.g. `'CHARGING_BREAK'`, `'GAP_STALE'`).

#### Table 4: `missions` (`Mission`) & Table 5: `mission_segments` (`MissionSegment`)
- **`missions`:** `mission_id TEXT PRIMARY KEY`, `title TEXT NOT NULL`, `is_preset INTEGER NOT NULL CHECK(is_preset IN (0,1))`, `preset_code TEXT`, `horizon_min INTEGER NOT NULL CHECK(horizon_min BETWEEN 5 AND 1440)` (`min`), `next_charge_epoch_ms INTEGER`, `reserve_soc_pct INTEGER NOT NULL DEFAULT 15 CHECK(reserve_soc_pct BETWEEN 5 AND 50)` (`%`), `created_at_epoch_ms INTEGER NOT NULL`, `updated_at_epoch_ms INTEGER NOT NULL`, `is_deleted INTEGER NOT NULL DEFAULT 0 CHECK(is_deleted IN (0,1))`.
- **`mission_segments`:** `segment_id TEXT PRIMARY KEY`, `mission_id TEXT NOT NULL REFERENCES missions(mission_id) ON DELETE CASCADE`, `seq_order INTEGER NOT NULL CHECK(seq_order >= 0)`, `task_type TEXT NOT NULL CHECK(task_type IN ('navigation','camera_video','streaming','social_browsing','voice_audio','standby'))`, `duration_min INTEGER NOT NULL CHECK(duration_min BETWEEN 1 AND 1440)` (`min`), `priority TEXT NOT NULL CHECK(priority IN ('critical','normal','deferrable'))`, `brightness_tier TEXT NOT NULL CHECK(brightness_tier IN ('low','medium','high'))`, `network_signal_tier TEXT NOT NULL CHECK(network_signal_tier IN ('wifi_good','4g_good','5g_good','cellular_weak','offline'))`, `camera_tier TEXT NOT NULL CHECK(camera_tier IN ('none','photo_preview','video_1080p','video_4k'))`, `thermal_assumption TEXT NOT NULL CHECK(thermal_assumption IN ('cool_normal','warm_outdoor','hot_throttling'))`.
- **Indices:** `idx_segments_mission(mission_id, seq_order ASC)`.

#### Table 6: `forecast_runs` (`ForecastRun`)
- **Columns & Units:** `run_id TEXT PRIMARY KEY`, `mission_id TEXT NOT NULL REFERENCES missions(mission_id) ON DELETE CASCADE`, `model_version TEXT NOT NULL`, `run_kind TEXT NOT NULL CHECK(run_kind IN ('LIVE_FORECAST','TIMED_VALIDATION','DETERMINISTIC_REPLAY'))`, `is_simulated INTEGER NOT NULL CHECK(is_simulated IN (0,1))`, `provenance TEXT NOT NULL CHECK(provenance IN ('modelEstimate','simulated'))`, `start_sample_id TEXT REFERENCES battery_samples(sample_id) ON DELETE SET NULL`, `start_soc_pct INTEGER NOT NULL CHECK(start_soc_pct BETWEEN 0 AND 100)` (`%`), `baseline_end_soc_pct REAL` (`%`, `NULL` if Stage-0 unavailable), `baseline_rate_pct_per_hr REAL` (`%/h`, `NULL` if unavailable), `baseline_status TEXT NOT NULL`, `twin_low_end_soc REAL NOT NULL` (`%`), `twin_base_end_soc REAL NOT NULL` (`%`), `twin_high_end_soc REAL NOT NULL` (`%`), `risk_band TEXT NOT NULL`, `confidence_band TEXT NOT NULL`, `confidence_rationale TEXT NOT NULL`, `uncertainty_drivers_json TEXT NOT NULL`, `observed_end_soc_pct INTEGER` (`%`), `observed_end_epoch_ms INTEGER`, `observed_delta_soc_pct REAL` (`%`), `validation_status TEXT NOT NULL CHECK(validation_status IN ('PENDING','COMPLETED_CLEAN','SKIPPED_CHARGED','SKIPPED_STALE','SIMULATED_ONLY'))`, `end_sample_id TEXT REFERENCES battery_samples(sample_id) ON DELETE SET NULL`, `activity_adherence TEXT NOT NULL DEFAULT 'UNCONFIRMED' CHECK(activity_adherence IN ('UNCONFIRMED','MATCHED_PLAN','PARTLY_MATCHED','DIFFERENT_ACTIVITY','UNKNOWN'))`, `adherence_confirmed_at_ms INTEGER`, `created_at_epoch_ms INTEGER NOT NULL`.
- **Constraint & Index:** `CHECK((is_simulated = 1 AND validation_status = 'SIMULATED_ONLY') OR is_simulated = 0)`; `idx_runs_eval(is_simulated, validation_status, created_at_epoch_ms DESC)`.

#### Table 7: `recommendation_decisions` (`RecommendationDecision / ScenarioVariant`)
- **Columns & Units:** `decision_id TEXT PRIMARY KEY`, `forecast_run_id TEXT NOT NULL REFERENCES forecast_runs(run_id) ON DELETE CASCADE`, `action_code TEXT NOT NULL`, `action_tier TEXT NOT NULL CHECK(action_tier IN ('DIRECT_SELF_CONTROL','SETTINGS_HANDOFF','SIMULATED_USER_PLAN'))`, `provenance TEXT NOT NULL CHECK(provenance IN ('measuredOsApi','simulated','userEntered'))`, `tradeoff_summary TEXT NOT NULL`, `benefit_direction TEXT NOT NULL`, `delta_base_soc_simulated REAL` (`%` modeled delta, `NULL` if direct-only), `simulated_risk_band TEXT`, `decision_status TEXT NOT NULL CHECK(decision_status IN ('PROPOSED','APPLIED_IN_APP','HANDOFF_OPENED','USER_CONFIRMED_PLAN','DISMISSED','UNDONE'))`, `user_confirmed_at_ms INTEGER`, `reverted_at_ms INTEGER`.
- **Index:** `idx_decisions_run(forecast_run_id)`.

---

## 5. Mandatory Data-Quality, Versioning, Backup & Deletion Policies

### 5.1 Non-Negotiable Data-Quality Guardrails
1. **Ignore Invalid / Charging Intervals for Discharge Calibration:** Any window $[t_1, t_2]$ where `plug_source != 'unplugged'`, `charge_state IN ('charging','full')`, or monotonic `elapsed_realtime_ms` reset (`reboot`) **must** set `is_calibration_eligible = 0` and record `last_skip_reason = 'CHARGING_BREAK' | 'REBOOT_BREAK'`. Never fit discharge models on plugged-in noise.
2. **Do Not Update Per-Device `alpha_dev` From Unlabeled Mixed Gaps, Simulated Traces, or Unconfirmed Plans:** Background Doze intervals exceeding `30 min` (`stale`) or `120 min` total blackness reflect unknown unlabeled user activity (`alpha_dev` update rejected with `GAP_STALE`). Replay traces (`REPLAY_SCENARIO`, `is_simulated = 1`) are structurally barred by DB CHECK constraint from touching `calibration_profiles`. Completed unplugged live plans record `observed_end_soc_pct` with `activity_adherence = 'UNCONFIRMED'` first; **only** runs explicitly confirmed as `'MATCHED_PLAN'` may update `calibration_profiles` (`alpha_dev`, `sample_count_n`), while `'PARTLY_MATCHED'`, `'DIFFERENT_ACTIVITY'`, and `'UNKNOWN'` keep their observed SOC visible in History without contaminating model calibration.
3. **Never Treat `1%` Integer SOC Quantization as High-Resolution Ground Truth:** Because `BATTERY_PROPERTY_CAPACITY` steps in `1%` integers (and `0.1%`–`1%` steps can jitter near charger transitions), single `1%` jumps over short windows carry up to `±100%` relative error. On `%`-only hardware (`supports_charge_counter = 0`), Stage-2 `alpha_dev` calibration requires $\Delta t \ge 15\text{ min}$ and **$\Delta \text{SOC} \ge 2\%$** (whereas `1%` over $\ge 10\text{ min}$ is permitted strictly as a `Low Confidence` Stage-0 baseline fallback); sub-1% calibration (`dt >= 5 min`, $\Delta Q \ge 50\text{ mAh}$) is enabled *only* when `supports_charge_counter = 1`.

### 5.2 Schema Versioning, Retention, Backup & Clear-All Policy
- **Versioning (`PRAGMA user_version = 2`):** Incremental integer `user_version` managed inside SQLite `onCreate` / `onUpgrade` transactions; schema v2 idempotently adds `end_sample_id`, `activity_adherence`, and `adherence_confirmed_at_ms` to `forecast_runs` without discarding existing v1 rows.
- **Retention & Auto-Prune:** App startup and background check-in prune `battery_samples` older than **`30 days`** (except rows still referenced by active `TIMED_VALIDATION` `forecast_runs`). Bounded DB footprint stays `< 5 MB`.
- **Backup Exclusion:** `AndroidManifest.xml` enforces `android:allowBackup="false"` and `android:fullBackupContent="false"` (plus Android 12+ `dataExtractionRules`) so local battery/mission records are **never** uploaded to Google Auto Backup.
- **User-Approved Export & Atomic Wipe (`WF-12`):** Export serializes only anonymized `forecast_runs` + `mission_segments` + `device_capabilities` to JSON/CSV on explicit user action. **"Clear All Local Data"** executes one SQLite `BEGIN IMMEDIATE` transaction wiping `recommendation_decisions`, `forecast_runs`, `mission_segments`, `missions`, `battery_samples`, resets `calibration_profiles` to `(alpha_dev = 1.0, sample_count_n = 0)`, clears `shared_preferences`, and writes 1 clean post-reset `LIVE_DEVICE` snapshot.

---

## 6. Illustrative Database Rows (Measured Live vs. Simulated Replay)

### 6.1 `battery_samples` Illustrative Comparison

| Column | Row A — **Live Physical Phone (Missing `ENERGY_COUNTER`)** | Row B — **Deterministic Replay Scenario (`90-min Nav+Cam+Vid`)** |
|---|---|---|
| `sample_id` | `"s_live_901a"` | `"s_sim_preset90_00"` |
| `captured_at_epoch_ms` / `elapsed_ms` | `1796472600000` / `8421900` | `1796472600000` / `0` |
| `source_type` / `provenance_default` | `'LIVE_DEVICE'` / `'measuredOsApi'` | `'REPLAY_SCENARIO'` / `'simulated'` |
| `freshness_state` / `is_calib_eligible` | `'fresh'` / `1` | `'fresh'` / **`0`** *(strictly barred from calibration)* |
| `soc_pct` / `charge_state` / `plug_source` | `38` / `'discharging'` / `'unplugged'` | `38` / `'discharging'` / `'unplugged'` |
| `voltage_mv` / `temperature_c` | `3780` / `33.5` | `3780` / `33.5` |
| `charge_counter_uah` / `current_now_ua` | `1824000` / `-315000` | `NULL` *(not simulated at uAh level)* / `NULL` |
| `energy_counter_nwh` | **`NULL`** *(OEM returned `0` -> `Unavailable`)* | **`NULL`** |
| `thermal_severity` / `is_os_power_save` | `'light'` / `0` | `'light'` / `0` |
| `network_transport` | `'cellular'` | `'cellular'` |

### 6.2 `forecast_runs` & `recommendation_decisions` Illustrative Comparison

| Field | Real Timed Validation Row (`LIVE_FORECAST` / `TIMED_VALIDATION`) | Deterministic Replay Scenario Row (`DETERMINISTIC_REPLAY`) |
|---|---|---|
| `run_id` / `mission_id` | `"r_val_204"` / `"m_commute_test"` | `"r_sim_090"` / `"m_preset_90m_nav_cam"` |
| `is_simulated` / `provenance` | **`0`** / `'modelEstimate'` | **`1`** / `'simulated'` |
| `start_soc_pct` / `baseline_end_soc_pct` | `64` / `59.8` (`baseline_rate = 8.4 %/h`, `'VALID'`) | `38` / `28.2` (`baseline_rate = 6.5 %/h`, `'VALID_REPLAY'`) |
| `twin_low / base / high_end_soc` | `51.0 / 54.5 / 58.0` | `3.0 / 8.0 / 13.0` |
| `risk_band` / `confidence_band` | `'comfortable'` / `'medium'` | `'atRisk'` / `'low'` |
| `observed_end_soc_pct` / `validation_status` | `55` / `'COMPLETED_CLEAN'` (measured after 30 min unplugged!) | **`NULL`** / **`'SIMULATED_ONLY'`** |
| Linked `recommendation_decisions` row | `action_code: 'SELF_SAVER_ON'`, `action_tier: 'DIRECT_SELF_CONTROL'`, `provenance: 'measuredOsApi'`, `decision_status: 'APPLIED_IN_APP'` | `action_code: 'DROP_VIDEO_4K_TO_1080P'`, `action_tier: 'SIMULATED_USER_PLAN'`, `provenance: 'simulated'`, `benefit_direction: 'Substantial reduction in modeled capture draw'`, `simulated_risk_band: 'tightMargin'`, `decision_status: 'PROPOSED'` |

---

## 7. Cross-Document Consistency Verification

Schema entities, nullability sentinels, provenance enums, 30-day retention, `allowBackup="false"`, and calibration quarantine rules align verbatim with [01-PRD.md](./01-PRD.md), [02-system-architecture.md](./02-system-architecture.md), [03-TRD.md](./03-TRD.md), [04-workflows.md](./04-workflows.md), and [06-ui-ux-spec.md](./06-ui-ux-spec.md).
