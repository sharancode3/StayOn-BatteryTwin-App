<div align="center">

<img src="docs/assets/stay_on_icon.png" alt="Stay On — A BatteryTwin Icon" width="112" />

# Stay On — A BatteryTwin

**Offline-First Predictive Battery Intelligence & Activity Planner for Android**

[![GitHub Release APK](https://img.shields.io/badge/Download_APK-stay.on.battery--twin.apk_(55.0_MB)-097954?style=for-the-badge)](https://github.com/sharancode3/StayOn-BatteryTwin-App/releases/download/v1.0.0/stay.on.battery-twin.apk)
[![Platform](https://img.shields.io/badge/Android-API_26--36_%7C_Flutter_3.44.6-1E293B?style=for-the-badge)](app/README.md)
[![Offline Privacy](https://img.shields.io/badge/Privacy-Zero_INTERNET_Permission-6D28D9?style=for-the-badge)](docs/specs/09-backend-privacy-security.md)
[![Automated Tests](https://img.shields.io/badge/Tests-121%2F121_Passing-1E6F50?style=for-the-badge)](app/test)

[Demo Video (4m 18s)](https://youtu.be/86SZl8YHWbw) · [Download APK (v1.0.0)](https://github.com/sharancode3/StayOn-BatteryTwin-App/releases/download/v1.0.0/stay.on.battery-twin.apk) · [GitHub Releases](https://github.com/sharancode3/StayOn-BatteryTwin-App/releases/tag/v1.0.0) · [Presentation Deck (PDF)](docs/presentation/Stay_On_SNH26_Presentation.pdf) · [Architecture Specs](docs/specs/02-system-architecture.md) · [Referred Research Papers](referred-research-papers/README.md) · [App Developer Guide](app/README.md)

</div>

---

> **Will your phone finish your upcoming activities before your next charge without dropping below your safety reserve?**

Standard Android battery estimates extrapolate past idle consumption linearly (`~"5 hours left"`), which breaks down the moment a user starts turn-by-turn Maps navigation, streams video, or hits weak cellular coverage.

**Stay On** (`dev.stayon.stay_on`) replaces backward-looking averages with a deterministic on-device battery digital twin (`bt-hybrid-v1.0`). Users can model upcoming multi-app schedules, preview Low/Base/High ending uncertainty ranges against a chosen reserve floor, explore safe What-If adjustments that preserve critical tasks first, and ask everyday battery questions through the offline `Ask Stay On` assistant—all with **zero cloud servers, zero accounts, and zero `INTERNET` permission**.

---

## Release Package & Verification

| Item | Details |
| --- | --- |
| **APK Release Download** | [Direct Download (`stay.on.battery-twin.apk`)](https://github.com/sharancode3/StayOn-BatteryTwin-App/releases/download/v1.0.0/stay.on.battery-twin.apk) · [GitHub Release (`v1.0.0`)](https://github.com/sharancode3/StayOn-BatteryTwin-App/releases/tag/v1.0.0) |
| **Build Configuration** | Release build with R8 minification (`isMinifyEnabled = true`), resource shrinking (`isShrinkResources = true`), and `99.3%` MaterialIcons tree-shaking |
| **Android Package & SDK** | `dev.stayon.stay_on` · `minSdk 26` (Android 8.0) · `targetSdk 35` · `compileSdk 36` |
| **Binary Size** | `57,666,214 bytes` (`55.0 MB` / `54.99 MiB`) |
| **SHA-256 Checksum** | `A76C819B639F6DB4BA2C48E2BB4008E6FD79E4F028B3BE80BA39D249C87C14CE` |
| **Author & Track** | **SHARAN S** · SNH'26 App Development (`SNH-AD-03`) |
| **Presentation Deck** | [PowerPoint (.pptx)](docs/presentation/Stay_On_SNH26_Presentation.pptx) · [PDF (.pdf)](docs/presentation/Stay_On_SNH26_Presentation.pdf) |
| **Demo Video** | [YouTube Walkthrough (`4m 18s`)](https://youtu.be/86SZl8YHWbw) |

---

## Interface Walkthrough

<p align="center">
  <img src="docs/assets/stay_on_app_showcase.png" alt="Stay On Mobile UI Light Theme Showcase" width="780" />
</p>

<p align="center">
  <em>Light-mode default interface across three primary flows: Today (live OS check with collapsed diagnostics), Plan Forecast Result (range forecast vs linear trailing guess), and Ask Stay On (interactive assistant with compact clarification choices).</em>
</p>

---

## Application Features & Workflows

Stay On separates quick daily glanceability from deeper planning, counterfactual analysis, calibration, and system preferences across six interconnected surfaces:

<p align="center">
  <img src="docs/assets/stay_on_features_map.png" alt="Stay On Application Feature Surfaces and Workflows" width="980" />
</p>

| Surface | Route / Entry | Capabilities |
| --- | --- | --- |
| **Today** | `/` | Performs a zero-permission read-only OS battery check (`SOC`, plug state, battery temperature, OS Battery Saver status, Wi-Fi vs Cellular transport without SSID or GPS). Raw hardware fields (`voltage`, `charge counter`) and `Sample scenario (Demo)` traces remain collapsed below the fold and are isolated from real user calibration. |
| **Plan & Forecast Result** | `/plan` -> `/plan/forecast` | Builds single or multi-activity timelines (`Streaming`, `Navigation`, `Video Call`, `Camera`, `Social/Browsing`, `Audio`, `Standby`) with explicit standby padding until next charge (`5m–24h`) and a reserve floor (`5%–50%`). Displays Low/Base/High ending ranges, task-boundary curves, and a side-by-side comparison against trailing-rate guesses. |
| **Ask Stay On** | Global Header Sheet | Deterministic offline assistant backed by 10 allowlisted typed tools. Understands conversational questions (*"Can I stream for two hours with the battery that I have presently?"*, *"Can I use my mobile for another two hours?"*, *"Is there a way I can use my present battery for six hours?"*, *"How long will my battery last?"*), asks compact clarification chips, creates editable unsaved drafts, and confirms any save or Android Settings action before executing. |
| **Improve** | `/improve` | Distinguishes **What-If plan tradeoffs** (`Simulated`, protecting `Critical` tasks like Maps/Calls first), **Stay On App Controls** (reduces Stay On polling `10s -> 60s` and pauses animations with 1-tap `Undo`), Android 14+ non-killing OS boundaries, and verified `resolveActivity` Settings shortcuts. |
| **History** | `/history` | Keeps real runs separate from `Simulated` traces, enforces a post-horizon confirmation step (`Matched plan`, `Partly matched`, `Different activity`), validates context personalization using Leave-One-Run-Out (**LORO**, `N >= 4` matched runs required), manages editable **Learned Routines**, and supports Storage Access Framework (`SAF`) JSON/CSV export and atomic data wipe. |
| **Settings & Alerts** | `/settings` | Light theme default with persistent Light / Dark / System selection, Reduced Motion control, optional `>=15 min` Doze-deferrable `JobScheduler` check-ins (zero wake locks), and opt-in Android 13+ notification channels (`battery_alerts`, `plan_risk_alerts`, `temperature_alerts`) with hysteresis, cooldown, and quiet hours. |

---

## System Architecture & Dataflow

The codebase uses a strict **Ports and Adapters** layout separating Flutter presentation, Riverpod state management, pure-Dart modeling/assistant logic, local SQLite persistence, and a focused 7-channel Kotlin bridge:

<p align="center">
  <img src="docs/assets/stay_on_architecture_diagram.png" alt="Stay On Offline-First Ports and Adapters Architecture" width="980" />
</p>

### Inter-Module Data Synchronization

- **Hardware Telemetry (`BatteryCenterController` <-> `TelemetryReader.kt`):** Reads `BatteryManager`, `PowerManager` (Battery Saver + API 29+ Thermal Status), and `ConnectivityManager` (`ACCESS_NETWORK_STATE`). Unsupported or OEM sentinel reads (`0`, `-1`, missing counters) are marked `Unavailable` instead of silently zero-filled.
- **Unified Planning Pipeline (`MissionTwinController` <-> `WhatIfController` <-> `BatteryTwinToolGateway`):** Forecasts triggered from `Plan` or `Ask Stay On` write to the shared workspace state (`activeDraft`, `forecastedPlan`, `latestForecast`), keeping `Improve` immediately synchronized with the active forecast.
- **Local Storage (`batterytwin.db`, Schema `v3`):** Persists telemetry samples (auto-pruned after 30 days), plans, ordered segments, forecast runs, confirmation verdicts, calibration scalars, and routines strictly inside the app sandbox with `android:allowBackup="false"`.

---

## On-Device Assistant & Tool Safety Pipeline

`Ask Stay On` executes deterministically on the phone without shipping large bundled neural weights or sending user behavior off-device (`AndroidLocalModelAdapter` cleanly verifies thermal/battery guardrails and falls back to `DeterministicRuleAssistantModel`):

<p align="center">
  <img src="docs/assets/stay_on_ai_pipeline_diagram.png" alt="Stay On On-Device Assistant and Tool Safety Pipeline" width="980" />
</p>

### Design Safeguards Built Into the Assistant

1. **Honest Workload Mapping:** App names (`"YouTube"`, `"Google Maps"`) remain user display labels mapped to generic activity archetypes (`Streaming video`, `Navigation`), avoiding fabricated per-app Watt-hour claims.
2. **Android 14+ Honesty:** Requests to force-stop or clean third-party background apps explain OS platform boundaries (`killBackgroundProcesses` affects only the caller) and offer standard Android App Battery Usage Settings links.
3. **Preview Before Write:** Saving plans locally, toggling monitoring preferences, or opening system Settings requires an explicit user tap on a confirmation card.
4. **Ephemeral Session Privacy:** Chat history stays in volatile memory only while the sheet is open and clears on close.

---

## How We Built Stay On — Modeling, Provenance & Optimization

### Subsystem Physics & Monte Carlo Uncertainty (`bt-hybrid-v1.0`)

Instead of extrapolating idle drain, `ForecastEngine` steps through each user-planned activity segment and subsequent standby gap using workload priors derived from the peer-reviewed studies cataloged in [referred-research-papers/](referred-research-papers/README.md):

- **Multi-Subsystem Integration:** Combines screen brightness tier, cellular/Wi-Fi radio state, compute/camera tier, thermal derating (`Warm` / `Hot throttling`), and low-SOC voltage-sag behavior across the full forecast horizon.
- **Monte Carlo Uncertainty Bounds (`K = 250` LHS):** Computes deterministic `Low / Base / High` intervals via Latin Hypercube Sampling (`K = 250`), widening variance on uncalibrated phones or weak-signal/warm scenarios.

<p align="center">
  <img src="docs/assets/stay_on_baseline_chart.png" alt="Stay On Plan Forecast vs Trailing-Rate Guess Chart" width="780" />
</p>

### Explicit Data Provenance & LORO Calibration

Every numeric output exposes a clear provenance tag (`Measured (OS API)`, `Observed Proxy`, `User-Entered`, `Model Estimate`, `Simulated`, or `Unavailable`). On-device personalization enforces a **`Matched plan` confirmation gate** plus **Leave-One-Run-Out (`LORO`)** cross-validation across `N >= 4` confirmed real-world runs—adopting context calibration only when out-of-sample MAE outperforms simpler scalar calibration.

### Measured Performance & APK Size Optimizations

| Optimization Area | Implementation | Measured Result |
| --- | --- | --- |
| **1-Minute Telemetry Fanout** | Eliminated redundant `FutureProvider` SQL reads and idle calibration writes during unchanged ticks | `12` SQLite reads/min (down from `72`, **`-83.3%`**), `0` idle DB writes, `0` idle What-If/History UI rebuilds |
| **Foreground / Background Polling** | `10s` live poll (`60s` under Stay On Saver) pauses automatically when backgrounded | Zero background wake locks; zero idle polling |
| **APK Shrinking & Tree-Shaking** | Enabled R8 (`isMinifyEnabled = true`), `isShrinkResources = true`, and Flutter `--tree-shake-icons` | MaterialIcons reduced by **`99.3%`** (`1,645,184 -> 10,876 bytes`); final release APK `55.0 MB` |
| **Reduced-Motion & Accessibility** | One-shot forecast curve reveal, delta-only SOC ring animation, `Reduced Motion` parity, `48dp` targets verified at `1.6x` text scale | Clean responsiveness on compact `320dp` viewports |

---

## Technology Stack

| Layer | Technologies |
| --- | --- |
| **UI & Visualization** | Flutter `3.44.6` · Dart `3.12.2` · Material 3 (Light default, Dark/System) · `fl_chart ^1.2.0` |
| **State & Routing** | `flutter_riverpod ^2.6.1` · `go_router ^14.8.1` · `equatable ^2.1.0` |
| **Domain & Modeling** | Pure-Dart `bt-hybrid-v1.0` ODE + LHS (`K = 250`) · Policy/What-If Engine · Deterministic 10-Tool Assistant |
| **Local Persistence** | `sqflite ^2.4.3` (`batterytwin.db`, Schema `v3`, 8 tables) · `shared_preferences ^2.5.5` · `path_provider ^2.1.6` |
| **Android Native Bridge** | Kotlin (`BatteryManager`, `PowerManager` Thermal API `29+`, `ConnectivityManager`, `JobScheduler >=15m`, API `33+` Notifications, Storage Access Framework) |
| **Build & Tooling** | OpenJDK `21` · Gradle / R8 (`proguard-rules.pro`) · Android SDK (`compileSdk 36`, `targetSdk 35`, `minSdk 26`) |

---

## Repository Structure

```text
StayOn-BatteryTwin-App/
├── README.md                          # Project overview, architecture diagrams, benchmarks & build guide
├── .gitignore                         # Ignores build caches, IDE files, and local-only scratch directories
├── app/                               # Production Flutter + Kotlin Android application & automated test suite
│   ├── lib/
│   │   ├── app/                       # Root MaterialApp shell, light/dark themes, GoRouter routes
│   │   ├── core/                      # Reusable tactile cards, accessibility frames, formatters, badges
│   │   ├── data/                      # SQLite v3 repositories, migrations, and SharedPreferences store
│   │   ├── domain/                    # Pure-Dart models, forecast engine, What-If/policy, LORO, tool assistant
│   │   ├── features/                  # Today, Plan/Forecast, Ask Stay On, Improve, History, Settings, Alerts
│   │   └── platform/                  # Typed MethodChannel/EventChannel adapters into Android Kotlin
│   ├── android/                       # BatteryTwinPlatformPlugin, TelemetryReader, JobService, launcher icons
│   ├── test/                          # 121 unit, domain, benchmark, SQLite, contract & widget integration tests
│   └── README.md                      # Detailed build commands, demo flow & unplugged phone evaluation steps
├── docs/                              # Engineering documentation, diagrams, and submission slides
│   ├── specs/                         # Technical specs 01-PRD through 12-product-ux-review
│   ├── assets/                        # Architecture, pipeline, feature showcase, chart & launcher icon PNGs
│   └── presentation/                  # SNH'26 deck (Stay_On_SNH26_Presentation.pptx & .pdf)
└── referred-research-papers/          # Peer-reviewed smartphone energy & electrothermal PDFs + citations
```

---

## Local Build & Test Verification

Run inside [`app/`](app/):

```powershell
flutter pub get

# Required on Windows when local proxy variables intercept Dart VM loopback sockets
$env:NO_PROXY="127.0.0.1,localhost"; $env:no_proxy="127.0.0.1,localhost"

dart format --output=none --set-exit-if-changed lib test   # 145 files formatted (0 changed)
flutter analyze                                           # No issues found
flutter test -r compact                                   # 121 passed, 0 failed

flutter build apk --debug
flutter build apk --release
```

### Verification Scope

- All `121` automated tests (unit, domain physics, SQLite schema, accessibility, performance benchmarks, and UI integration) pass with zero analyzer issues, and the R8 release APK builds cleanly from current source.
- Physical handset measurements (`CHARGE_COUNTER` / `CURRENT_NOW` sign calibration, multi-day unplugged real-world MAE/RMSE, and optional arm64 `.litertlm` runtime metrics) require testing on an attached physical Android device; see [Physical Device Setup](app/README.md#4-physical-device-setup-for-unplugged-evaluation).
