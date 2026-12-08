# Release, Demo & SNH'26 Disclosure Pack: Stay On — A BatteryTwin (`SNH-AD-03`)

**Document ID:** `BT-REL-11`  
**App Name / ID:** **Stay On** (*A BatteryTwin*) · `dev.stayon.stay_on` · `version 1.0.0+1`  
**Target Event:** SpectoV National Hackathon 2026 (`SNH'26`) — Track 3: App Development (`SNH-AD-03`)  
**Verified Event Deadline (checked Dec 5, 2026):** **December 6, 2026** *(Participant must verify the exact submission cutoff directly inside the authenticated `snh.hiringspectov.com` portal.)*

---

## 1. Honest Verification Status & Build Artifacts Notice

- **Completed & Verified on Stage 09 Head:**
  - Formatter & static analysis: `dart format --output=none --set-exit-if-changed lib test` (`139 files`, `0 changed`), `flutter analyze` (**`No issues found!`**).
  - Full automated suite (`flutter test`): **`106` passing** unit, SQLite FFI migration (`v1 -> v3`), platform MethodChannel fallback, alert hysteresis/cooldown/deep-link, AI tool-orchestrator, local-model cancellation/fallback, multi-app LORO audit, accessibility (`320dp`, `1.35x–1.6x` text scale, Dark/Light themes), and end-to-end integration tests.
  - Android builds & SHA-256 checksums:
    - Debug APK: `app/build/app/outputs/flutter-apk/app-debug.apk` · SHA-256 `51EBC7EDD9BCF7BC22786C634EECAE1BAB8316621C46E235169815489716C139`
    - Release APK (`54.0 MB`, R8 enabled, debug-key signed prototype): `app/build/app/outputs/flutter-apk/app-release.apk` · SHA-256 `2FEF4A681E29DCA068A219BE3B90E688E44F6AA479419F1F3EBAA5E12304846D`
  - Visual phone-viewport (`412x915`) rendered screenshot inspection across Today, Assistant Clarification, Multi-Task Forecast Result, Improve / Safe Optimize, Settings (Light & Dark), and Notification Tap Context Banner (`SectionHeader` & `MissionStepSwitcher` header cramping fixed and re-verified).
- **Not Completed / Hardware-Blocked (Requires Participant's Physical Android Handset):**
  - `adb devices -l` reported `0` attached phones during Stage 09 verification. Consequently, timed unplugged physical-device discharge calibration (`N_cal >= 1`), real-phone `CHARGE_COUNTER`/`CURRENT_NOW`/thermal throttling behavior, non-overlapping LORO validation (`MAE`, `RMSE`, `[Low, High]` interval coverage), and real-phone `JobScheduler` Doze deferral / notification delivery remain unmeasured.
  - Because `0` physical discharge runs exist, **History** honestly reports `"No measured accuracy results yet"` / `"Not enough confirmed runs yet"` and **Settings** reports `0 confirmed window(s)` without fabricated error percentages.
- **Local Language Model Status (Stage 07 Feasibility Gate):**
  - No `.litertlm` weights or LiteRT-LM Android AAR runtime are bundled in the APK (`runtimeVersion = "None bundled (deterministic fallback)"`, reporting `NOT_INSTALLED` or `UNSUPPORTED` on non-arm64 / `< 3072 MB` RAM hardware).
  - Real on-device LLM cold-load latency, memory footprint, and battery cost are **Unavailable**; the offline deterministic orchestrator (`DeterministicRuleAssistantModel` + `ForecastEngine` + `WhatIfSimulator`) powers 100% of `Ask Stay On` tool-calling turns.

---

## 2. Reproducible `< 5-Minute` Stage 09 Demo Script (`04:30` Target Runtime)

> **Presenter Rule:** Explicitly separate **`Measured (OS API)`** telemetry, **`User-Entered`** inputs/labels, **`Model Estimate`** (`bt-hybrid-v1.0` forecasts), **`Simulated`** demos/What-If comparisons, and **`Unavailable`** signals or unbundled LLM runtime metrics. Never claim force-stopping other apps, exact per-app Watt-hours, continuous background tracking, or calibrated probabilities.

| Time | Screen / Action | Spoken Narrative & Honest Truth Labeling | What Jury Should Notice |
|---|---|---|---|
| **00:00 – 00:40** | **Install / `Today` (Live Read-Only Snapshot)** | *"On first open, Stay On asks zero intrusive runtime permissions. It reads only live Android `BatteryManager` & `PowerManager` state cleanly (`Measured (OS API)`), marks missing hardware counters `Unavailable`, and keeps Sample scenario collapsed."* | Clean first screen, automatic **Battery & Device Check**, Settings gear & `Ask Stay On` visible. |
| **00:40 – 01:40** | **`Ask Stay On` (Single-Task Estimate)** | Ask `"I have 70% battery. Can I watch YouTube for two more hours and stay above 15%?"` (or tap starter chip). Point out disclosure that **`YouTube`** maps to an editable generic `Streaming video` category (never exact YouTube Watt-hours). Pick `Use typical assumptions`. Inspect the unsaved **Draft** card (tasks, horizon, reserve, assumptions, live freshness), then tap **`Run forecast`** explicitly to invoke `ForecastEngine` for Low–Base–High ending range, `Plan forecast` vs `Recent-rate baseline`, and one `Simulation only` What-If. | Tool-grounded AI over real `ForecastEngine` (`< 5 ms`) only on explicit tap, chip clarification, editable defaults. |
| **01:40 – 02:40** | **`Ask Stay On` -> `Plan` (Multi-Task + Standby Padding + Reserve Risk)** | Clear chat and enter `"YouTube for 1 hour and Google Maps for 30 minutes on 4G, next charge in 2 hours, keep 15%"`. Inspect ordered segments (`YouTube`, `Google Maps`), explicit `30m` standby padding until next charge, and tap **Plan** to inspect the forecast chart (start SOC, task boundaries, reserve line) + baseline comparison. | Integrated continuous forecast (not per-app addition), critical task reservation, chart/table accessibility. |
| **02:40 – 03:35** | **`Improve` (`Simulated` What-If & Safe Action Boundary)** | Open **Improve**: toggle one low-disruption `Simulated` What-If tradeoff preserving critical navigation. Then expand **Safe Optimize Boundaries**, test **Apply Stay On optimizations** (60s refresh, reduced motion, background check-in paused, deterministic assistant) + **Undo**, and ask Assistant `"Stop unwanted apps in the background"`. Contrast honest Android 14+ boundary + confirmed OS Settings handoffs. | Honest non-killing boundary (`This app only` vs `Open Android Settings` vs `Simulated`), zero fake "cleaned apps" claims. |
| **03:35 – 04:05** | **`Settings` (Theme, Alerts & Permission Discipline)** | Tap gear icon -> switch Light/Dark theme & Reduced Motion (persists across restart). Toggle **Low battery level** alert -> show contextual Android 13+ notification explanation before OS prompt (`POST_NOTIFICATIONS`), 3 dedicated notification channels, hysteresis/cooldown, and stale-data alert suppression. | Zero startup permission nag, theme persistence, clean privacy export/wipe & Schema `v3` controls. |
| **04:05 – 04:30** | **`History` (Confirmation & Honest Learning Loop)** | Open **History**: show separated `Your Plans` vs `Simulated` runs, explain the mandatory **`Matched plan`** post-horizon confirmation gate before `alpha_dev` updates, show `Not enough confirmed runs yet` (`LORO` requires `>= 4` clean confirmed runs), Local Learned Routines (Edit/Delete), and **Clear All Local Data**. *(Optionally preview **Replay Scenario (Simulated)** on Today with compact pink exit banner.)* | Scientific honesty, non-leaking out-of-sample LORO gate, and complete replay isolation. |

---

## 3. Verification Matrix & Shipped Technical Inventory

- **App Title / Package / Version:** `Stay On — A BatteryTwin` · `dev.stayon.stay_on` · `version 1.0.0+1`
- **Mobile Stack:** Flutter `3.44.6` / Dart `3.12.2` + Kotlin Android plugin (`minSdk 26`, `targetSdk 35`, `compileSdk 36`)
- **State & Routing (`pubspec.yaml`):** `flutter_riverpod: ^2.6.1`, `go_router: ^14.8.1` (`StatefulShellRoute.indexedStack` across `/`, `/plan`, `/plan/forecast`, `/improve`, `/history`, plus top-level `/settings` route), `fl_chart: ^1.2.0`, `sqflite: ^2.4.3`, `path_provider: ^2.1.6`, `shared_preferences: ^2.5.5`, `equatable: ^2.1.0`
- **Database Schema (`PRAGMA user_version = 3`):** 8 local SQLite tables (`device_capabilities`, `battery_samples`, `calibration_profiles`, `missions`, `mission_segments` with `display_label`, `forecast_runs` with `end_sample_id`/`activity_adherence`, `recommendation_decisions`, and `learned_routines`), `android:allowBackup="false"`, `fullBackupContent="false"`, `data_extraction_rules`.
- **Android Manifest Permissions (`AndroidManifest.xml`):**
  - `ACCESS_NETWORK_STATE` (install-time normal permission for Wi-Fi vs Cellular classification).
  - `POST_NOTIFICATIONS` (optional Android 13+ runtime permission requested strictly on alert opt-in).
  - `<queries>`: `PROCESS_TEXT`, `CREATE_DOCUMENT`, `SEND`, `BATTERY_SAVER_SETTINGS`, `DISPLAY_SETTINGS`, `LOCATION_SOURCE_SETTINGS`, `WIFI_SETTINGS`, `IGNORE_BATTERY_OPTIMIZATION_SETTINGS`, `USAGE_ACCESS_SETTINGS`, `APP_NOTIFICATION_SETTINGS`, `CHANNEL_NOTIFICATION_SETTINGS`.
- **Platform Channels Implemented:** `dev.batterytwin/telemetry`, `telemetry_events`, `actions`, `lifecycle`, `notifications`, `notification_taps`, `local_model`.
- **Excluded Controls / SDKs:** Zero bundled neural-network weights (`NOT_INSTALLED` / `UNSUPPORTED`), zero remote LLM/cloud servers/accounts/analytics/Crashlytics SDKs, zero `WRITE_SETTINGS`, `PACKAGE_USAGE_STATS`, `QUERY_ALL_PACKAGES`, `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`, background location, or permanent wake locks.

### Research Attribution Boundaries (`08-research-model-evaluation.md`)
- Model architecture and evaluation guardrails synthesize peer-reviewed findings from **Li et al. (2018)** (workload transitions + right-censored `ΔSOC` evaluation), **Gupta et al. (2024)** & **Groza et al. (2024)** (`CHARGE_COUNTER` vs unavailable `ENERGY_COUNTER` & cellular uplink tails), **Ma et al. (2013, *eDoctor*)** & **Oliner et al. (2013, *Carat*)** (single-device cohort limits and avoiding false per-app attribution), and **Long et al. (2026)** / **Wu et al. (2026)** (additive subsystem priors and `<20%` nonlinear / thermal factors). Literature metrics belong to their cited papers and are never reported as Stay On's physical-device measurements.

---

## 4. Physical-Device Run Diary (`To Complete on Participant Phone`)

| Run # | Role (`Calibration` / `Holdout` / `Overhead`) | Phone Model Class / API (No Serial/IMEI) | Conditions (Unplugged USB, Wi-Fi ADB, Fixed Brightness %, Net, Temp °C) | Duration (min) | Start -> End SOC (`ΔSOC %` / `ΔmAh`) | Twin `[Low, Base, High]` & RiskBand | Baseline `ΔSOC %` | Valid? / Exclusion Note |
|---|---|---|---|---|---|---|---|---|
| 1 | Calibration 1 (Steady Light) | `TBD` | Unplugged, Wi-Fi ADB | `15–20m` | `TBD` | `TBD` | `TBD` | `Not run` |
| 2 | Calibration 2 (Navigation) | `TBD` | Unplugged, 60% brightness | `15–20m` | `TBD` | `TBD` | `TBD` | `Not run` |
| 3 | Holdout 1 (Camera 1080p vs 4K) | `TBD` | Unplugged, Log temp rise | `15m` | `TBD` | `TBD` | `TBD` | `Not run` |
| 4 | Holdout 2 (`Light -> Heavy` Transition) | `TBD` | `10m` light -> `15m` Nav+Video | `25m` | `TBD` | `TBD` | `TBD` | `Not run` |
| 5 | Self-Overhead A/B (`30m` fg idle / `60m` bg) | `TBD` | Wi-Fi ADB `dumpsys batterystats` | `30–60m` | `TBD` | `—` | `—` | `Not run` |
