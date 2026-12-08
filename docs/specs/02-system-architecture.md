# System Architecture Document: Stay On: A BatteryTwin (`SNH-AD-03`)

**Document ID:** `BT-ARCH-02`  
**App Name & Tagline:** **Stay On** (*A BatteryTwin*) — Launcher: `Stay On`  
**Event & Track:** SpectoV National Hackathon 2026 (`SNH'26`) — Track 3: App Development (`SNH-AD-03`: *BatteryTwin: Predictive Battery Intelligence*)  
**Upstream Baseline:** [01-PRD.md](./01-PRD.md) (`BT-PRD-01`)  
**Date Authored:** December 5, 2026 (Platform APIs & local toolchain checked December 5, 2026)  
**Status:** Draft for **Gate B** Approval (no TRD, data schema, UI spec, or app code begins until Gate A/B decisions are confirmed)

---

## 1. Architectural Goals, Boundary Rules & Source Separation

This document defines how **Stay On** (*A BatteryTwin*) turns constrained public smartphone APIs and user-entered mission plans into an honest, offline-capable battery digital twin. Throughout this document:

- **Organizer Requirements** (verified 2026-12-05 on [Challenge](https://snh.hiringspectov.com/tracks/app-dev/#snh-ad-03), [Rules](https://snh.hiringspectov.com/rules/), [Submission Form](https://snh.hiringspectov.com/submission/)): Individual mobile application prototype delivering monitoring, workload prediction, battery forecasting, future-task simulation, adaptive resource management, and comparison with conventional battery management.
- **Verified Platform Constraints** (official Android & Apple docs checked 2026-12-05): Public third-party app boundaries governing `BatteryManager`, `PowerManager`, `Settings`, `WorkManager`, `UsageStatsManager`, and `FusedLocationProviderClient`.
- **Research Insights & Non-Transfers**: Empirical findings from the reviewed literature, explicitly quarantined wherever a paper used kernel hooks, root, ADB/Perfetto hardware rails, or carrier coordination unavailable to a standard consumer app.
- **Architectural Decisions (Proposed)**: Clean Ports-and-Adapters runtime design awaiting **Gate B** participant sign-off.

### Core Architectural Invariants
1. **Pure Domain Core:** All forecasting, baseline extrapolation, calibration math, uncertainty estimation, and policy ranking live in hardware-agnostic pure code (zero Android/UI imports), testable locally in milliseconds.
2. **Symmetric Telemetry Contract:** Live Android hardware telemetry (`AndroidTelemetryAdapter`) and deterministic scenario replay (`ReplayTelemetryAdapter`) implement the exact same `TelemetryPort` interface while carrying strictly non-interchangeable `ProvenanceKind` metadata so simulated traces never contaminate real calibration.
3. **Zero Silent Privilege Escalation:** No `WRITE_SECURE_SETTINGS`, no root/ADB shell execution inside the app, no `AccessibilityService` automation, no silent Battery Saver toggling, no third-party per-app Watt-hour claims, and no backend cloud servers.

---

## 2. Architecture Alternatives Analysis & Stack Selection

### 2.1 Evaluation of Seven Architectural Dimensions

| Dimension | Evaluated Alternatives | Complexity | Fit to PRD (`BT-PRD-01`) | Platform Access & Failure Modes | Build Risk & Recommendation |
|---|---|---|---|---|---|
| **1. Mobile App Structure** | **A. Clean / Ports-and-Adapters + Feature MVVM/Notifiers** (`UI -> Notifiers -> Pure Domain -> Ports -> Android/SQLite Adapters`)<br>**B. Two-tier MVC / Widget-direct** (UI calls `BatteryManager` & SQLite directly)<br>**C. Full multi-package micro-modules** | **A:** Low-Moderate<br>**B:** Low initially<br>**C:** High | **A** enforces strict provenance wrapping, replay swapping, and offline unit tests.<br>**B** mixes `Measured` and `Simulated` paths.<br>**C** over-engineers for a 1-day build. | **A** isolates OEM nulls/zeros inside `AndroidTelemetryAdapter` before reaching forecast math. **B** spreads OEM null checks across widgets. | **Select A** (pragmatic 4-layer Clean + Feature Notifiers in one app package; no extra Gradle sub-modules). |
| **2. Analytical Pipeline** | **A. Deterministic Synchronous Request-Response Pipeline** (`RawSnapshot -> Validate/Provenance -> Features -> Stage-0 Baseline & Stage-1/2 Forecast -> Uncertainty/Risk -> Policy Ranker -> Save`)<br>**B. Reactive Rx/Stream Daemon** continuously recomputing forecasts<br>**C. Remote/Cloud Inference Pipeline** | **A:** Low<br>**B:** High<br>**C:** High (violates offline NFR) | **A** executes on demand (`< 5 ms` forecast, `< 200 ms` what-if) with zero background CPU drain.<br>**B** wastes battery.<br>**C** adds server dependency & privacy exposure. | **A** handles stale/missing properties explicitly at step 2 (`Validate/Provenance`). **B** risks stale stream loops across Doze. | **Select A** (pure synchronous domain pipeline triggered by user edit, UI refresh, or qualifying observation delta). |
| **3. Data Architecture** | **A. Local-First SQLite** (normalized snapshot, calibration, mission, and evidence tables + 30-day retention cap + JSON/CSV trace export + `"Clear All Data"`)<br>**B. Key-Value (`SharedPreferences`) JSON blobs**<br>**C. Cloud-Synced Room + Backend** | **A:** Low-Moderate<br>**B:** Low<br>**C:** High | **A** supports clean window queries for $\alpha_{\text{dev}}$, `Observed vs. Predicted` Evidence Trace, and full privacy control.<br>**B** corrupts on partial writes.<br>**C** rejected by PRD §6.2. | **A** cleanly isolates `is_simulated = 0/1` rows and enforces discharge-continuity checks across charging/reboot gaps. | **Select A** (local SQLite via `sqflite` in Flutter or Room in Kotlin; zero cloud DB). |
| **4. Runtime & Lifecycle** | **A. Foreground Poll (`5–15 s`) + Pause-on-Background + Opportunistic `WorkManager` (`>= 15 min`) + Strict Freshness Checks + Optional `P1` Active Check-In**<br>**B. Permanent Foreground Service + `PARTIAL_WAKE_LOCK`**<br>**C. `AlarmManager` Exact Wakeups** | **A:** Moderate<br>**B:** High (OEM kills / policy red flag)<br>**C:** High (Android 12–14 `SCHEDULE_EXACT_ALARM` restricted) | **A** satisfies Low Self-Overhead NFR and `00-shared-context` §5 honesty.<br>**B** causes BatteryTwin itself to drain battery.<br>**C** unnecessary and battery-hostile. | **A** explicitly expects OEM/Doze `WorkManager` deferral (Android min periodic = `15 min`) and widens confidence / pauses $\alpha_{\text{dev}}$ updates on gaps. | **Select A** (honest opportunistic lifecycle; zero permanent wakelocks). |
| **5. Model Architecture** | **A. 3-Stage Hybrid Physics-Informed & Calibrated Model** (Stage 0 EWMA baseline + Stage 1 Task-Segmented Subsystem Model + Stage 2 EWMA $\alpha_{\text{dev}}$ + quantile uncertainty)<br>**B. 2nd-Order RC / Electrochemical SPM PDEs**<br>**C. Cold-Start On-Device LSTM / GBDT / Local LLM** | **A:** Low-Moderate<br>**B:** Very High<br>**C:** High | **A** gives explainable component drivers, cold-start bounds, `< 5 ms` what-if response, and low-data calibration.<br>**B** needs unexposed cell OCV/RC curves.<br>**C** overfits 1-day data / wastes RAM. | **A** operates even when `CURRENT_NOW`/`ENERGY_COUNTER` are `Unavailable` (using `%` + `CHARGE_COUNTER`). | **Select A** (3-Stage Hybrid; defer multi-week tree/survival ML to P2). |
| **6. Deployment Architecture** | **A. Single Offline Android Prototype APK + Local SQLite + Bundled Replay JSON Assets**<br>**B. Cross-platform Android+iOS simultaneous release**<br>**C. Mobile Client + Companion FastAPI Server** | **A:** Low<br>**B:** High<br>**C:** High | **A** matches 1-day solo build and SNH-AD-03 mobile requirement.<br>**B** iOS `5%` quantization breaks live calibration.<br>**C** violates local-only privacy & offline NFR. | **A** requires zero dangerous permissions (`ACCESS_NETWORK_STATE` + optional P1 `PACKAGE_USAGE_STATS`/`ACCESS_COARSE_LOCATION`). | **Select A** (single offline Android APK; explicit No-Server boundary). |
| **7. Platform / UI Bridge Boundary** | **A. Flutter UI/Domain + Thin Kotlin `MethodChannel`/`EventChannel` Adapter** (`telemetry` + `safe_actions` + `work_scheduler`)<br>**B. 100% Native Kotlin + Jetpack Compose**<br>**C. React Native + Kotlin Native Module** | **A:** Low-Moderate<br>**B:** Low (single language)<br>**C:** High (Metro/bridge overhead) | **A** leverages Flutter visual chart system & local pub cache.<br>**B** avoids two-language boundary.<br>**C** unneeded JS runtime overhead. | Both **A** and **B** have identical Android API access because **A** does *not* rely on `battery_plus`; custom Kotlin adapter calls `BatteryManager`/`PowerManager`/`WorkManager` directly. | **Primary: A (Flutter + Thin Kotlin Adapter)**; **Fallback: B (Native Kotlin + Compose)** — see Section 2.2. |

### 2.2 Verified Toolchain & Stack Recommendation (Flutter + Thin Kotlin Adapter vs. Native Kotlin/Compose)

Inspection of the development workstation on **December 5, 2026** establishes concrete facts rather than assumptions:

- **Installed & Verified Local Tools:**
  - **Flutter CLI:** `3.44.6` (stable, `C:\flutter_sdk\bin\flutter.bat`) with **Dart `3.12.2`** and DevTools `2.57.0`.
  - **Java & Android Toolchain:** Microsoft **OpenJDK `21.0.12.1`**, Android Debug Bridge (**`adb.exe`** at `C:\Android\adb.exe`), Android SDK platforms **`android-30` through `android-36`**, Build-Tools **`34.0.0`–`36.1.0`**, and Gradle distributions **`8.9`–`9.6.0`** already cached locally.
  - **Local Flutter Pub Cache (`%LOCALAPPDATA%\Pub\Cache`):** Pre-cached packages include `flutter_riverpod` (`2.6.1`, `3.3.2`), `fl_chart` (`0.68.0`, `1.2.0`), `sqflite` (`2.4.3`), `path_provider` (`2.1.6`), `shared_preferences` (`2.5.5`), and `permission_handler` (`12.0.3`–`13.0.0`). Notably, `battery_plus` and `workmanager` are **not** pre-cached.
  - **Observed Environment Risks:**
    1. `adb devices -l` currently shows **0 physical Android phones** connected (must connect and verify physical device before timed validation runs).
    2. `flutter doctor` reported TLS certificate inspection / handshake failures when reaching `https://pub.dev/`, `https://maven.google.com/`, and `https://github.com/` from this machine's network (`SEC_E_UNTRUSTED_ROOT` / certificate handshake error).

**Architectural Recommendation:**  
- **Recommended Stack (Option B — Primary): Android-First Flutter + Thin Custom Kotlin Platform Adapter.**
  - *Why:* (1) Flutter `3.44.6`, `flutter_riverpod`, `fl_chart`, `sqflite`, and `path_provider` are already installed and cached locally; (2) keeping the pure domain forecast engine in Dart allows sub-second `dart test` verification on Windows without booting an emulator; (3) `fl_chart` + custom Flutter canvas align cleanly with the geometric card and dual-fan trajectory chart direction in; and (4) writing a small (~250–350 LOC) **custom Kotlin `MethodChannel` + `EventChannel` adapter** directly against Android `BatteryManager`, `PowerManager`, `ConnectivityManager`, `Settings`, and Android `JobScheduler`/`WorkManager` eliminates third-party Flutter battery/workmanager plugin gaps (`battery_plus` lacks `CHARGE_COUNTER`, `CURRENT_NOW`, `ENERGY_COUNTER`, thermal status, voltage, and temperature).
- **Explicit Single-Language Alternative (Option A — Fallback): Native Kotlin + Jetpack Compose.**
  - *When to switch at Gate B:* If offline Gradle/Maven resolution or proxy TLS issues delay a Flutter Android APK smoke build (`flutter build apk --offline`), or if the participant strongly prefers Kotlin/Compose, all domain ports, models, and contracts in Sections 4–5 translate 1-to-1 into a single-language Kotlin + Compose + Room + WorkManager app with zero channel serialization code.
- **Rejected:** React Native (unnecessary JS runtime/Metro bridge risk; nothing pre-cached) and iOS-primary (iOS `UIDevice.batteryLevel` `5%` step quantization and `<= 1/min` updates prevent live calibration fidelity).

---

## 3. Research Grounding & Privilege Quarantine

No research system's privileged OS, kernel, carrier, or cloud architecture is copied into BatteryTwin. The table below documents each cited paper's platform, privileges, access level, and exact architectural boundary (all inspected 2026-12-05).

| Paper & Access Level | Study System / Platform | Input Signals & Method | Dependency on Privileged Access | Transfer Limitation & Exact BatteryTwin Architecture Decision |
|---|---|---|---|---|
| **Li, Liu & Mei (2018)** — *Full Text (Local PDF)* ([arXiv:1801.04069](https://arxiv.org/abs/1801.04069)) | `Sherlock` dataset: 51 users, 21 months, Samsung Galaxy S5 (`5s–1m` sampling, 35,590 sessions). | 553-field telemetry; Linear/RF/GBRT/XGBoost regression & survival **C-idx** on `21,765` recharge-censored sessions; shows recent session drain `F12` cuts RMSE (`140.4 -> 112.6 min`), full features `106.7 min` (`C-idx 0.9547`). | Research collector (`Sherlock` background agent on single 2015 device model) + 21 months multi-user offline training. | Cannot assume dense background logging or multi-month cross-user training on day 1. **Decision:** Keep `F12`-style recent-rate EWMA as **Baseline Stage 0**; make explicit future mission plan primary; quarantine multi-week survival ML to **P2**. |
| **Long et al. (2026)** — *Full Text (Local PDF)* ([PLOS One](https://doi.org/10.1371/journal.pone.0355305)) | PinePhone (`2800 mAh`, `3.7 V`, LCD); open datasheets + synthetic workloads. | 2nd-order Thevenin ECM + Arrhenius $R_{\text{int}}(T)$ + lumped thermal ODE + 4-subsystem model; Forward Euler ($\Delta t = 1\text{ s}$). | Pure desktop numerical simulation; relies on internal cell ECM & thermal parameters OEMs do not publish. | PinePhone power numbers and cell RC tables do not transfer to modern OLED Android phones. **Decision:** Reject 2nd-order ECM PDEs in runtime engine; adopt modular subsystem decomposition + nonlinear low-SOC (`<20%`) and high-temp/thermal-status penalties. |
| **Wu et al. (2026)** — *Full Text (`PMC13469243` XML)* ([Sensors](https://doi.org/10.3390/s26154707)) | GreenHub Android traces (`49M+` records, 44 fields). | 6-factor current-balance ODE + RK4 + K-means (4 clusters) + entropy/sensitivity weights + 10k-trial Monte Carlo (`4.2%` SOC MAE / `6.8%` RMSE; drops to `5.9%` MAE without coupling). | Population-scale offline GreenHub dataset; admits RC polarization ($U_p, R_p, C_p$) unidentifiable from Android APIs. | Population cluster parameters are uncalibrated for a specific user's phone & battery age. **Decision:** Use lightweight $O(T)$ coupled additive ODE + quantile/Monte Carlo uncertainty + local **EWMA residual scaler ($\alpha_{\text{dev}}$)**. |
| **Zhang et al. (2010)** (*PowerBooter / PowerTutor*) — *Full Text (Local PDF)* ([PDF](../../referred-research-papers/zhang-2010-powerbooter-powertutor.pdf)) | HTC Dream / Magic (Android 1.6) vs. 5 kHz Monsoon meter. | `PowerBooter` automated 6.5h voltage-SOD calibration + `PowerTutor` 6-component linear regression (`0.8%`–`4.1%` 10s error; inter-phone error up to `62.01%`). | Required controlled overnight synthetic workload sweeps & legacy unshielded CPU/LCD discharge-voltage curves. | Inter-phone divergence proves fixed mW constants fail across hardware; 6.5h active self-calibration drains user battery. **Decision:** Component priors serve only as cold-start priors scaled online by passive clean unplugged windows ($\alpha_{\text{dev}}$). |
| **Yoon et al. (2012)** (*AppScope*) & **Pathak et al. (2012)** (*Eprof*) — *Full Text (Retrieved PDFs)* ([AppScope](https://www.usenix.org/system/files/conference/atc12/atc12-final171.pdf) · [Eprof](https://www.cs.columbia.edu/~lierranli/coms6998-7Spring2014/papers/eprof_eurosys2012.pdf)) | Nexus One / HTC Passion (Android 2.x) + Monsoon meter. | *AppScope:* Kernel `kprobes`/Binder IPC tracing (`14.7%` error on GPU-heavy game). *Eprof:* Framework/app call-stack + syscall FSM + last-trigger tail accounting. | **Requires Linux kernel modules / OS framework instrumentation**, completely blocked for Play/consumer Android apps. | Confirms **true per-app Wh attribution is architecturally impossible without system/kernel privileges**. **Decision:** Whole-device `TelemetryPort` only; include asynchronous radio-tail overhead inside network task profiles. |
| **Xu et al. (2013)** (*V-edge*) — *Full Text (Retrieved PDF)* ([NSDI'13 PDF](https://www.cs.wm.edu/~qxlixx/paper/nsdi13.pdf)) | Nexus S (Android 4.0) + 412 training micro-benchmarks + Monsoon. | Uses instantaneous $\Delta V = \Delta I \cdot R_{\text{int}}$ voltage drops to self-calibrate without current sensors (`3.7%`–`3.8%` vs meter model; `1.2 h` vs `>100 h`). | Required kernel scheduling/network hooks + 412 intrusive workload micro-runs to trigger clean voltage steps. | Intrusive micro-benchmark sweeps cannot run silently on a user's phone, and noisy Android voltage sampling varies across PMICs. **Decision:** Treat `CHARGE_COUNTER` / `CURRENT_NOW` / `CAPACITY` as capability-probed inputs; never inject calibration stress runs silently. |
| **Matalonga et al. (2019)** (*GreenHub Farmer*) & **Pereira et al. (2021)** (*GreenHub Dataset*) — *Full Text (Local PDFs)* ([Farmer](../../referred-research-papers/greenhub-farmer-2019-android-energy-mining.pdf) · [Dataset](../../referred-research-papers/pereira-2021-greenhub-dataset.pdf)) | `BatteryHub` crowdsourced app: **36k–87k+ devices**, `5,665`–`11.8k+` models, `23.6M` samples across Android versions. | Local snapshot schema (`Samples`, `Battery Details`, `Network Details`, `Settings`) + `PPM` (`%/min`); exposes massive device heterogeneity and observational toggle bias (GPS/BT toggle medians appear flat without activity context). | Crowdsourced backend server (`Farmer` Laravel/MariaDB); correlational logs without ground-truth power rails. | Prohibits trusting OS toggle flags alone (*"Location On"*) or assuming cross-OEM uniformity; cloud upload unnecessary for 1 user. **Decision:** Normalized local SQLite schema + Capability Profile + workload-active context rather than raw toggle states. |
| **Lu et al. (2010)** (*Jigsaw*) — *Full Text (Retrieved PDF)* ([SenSys'10 PDF](https://sensys.acm.org/2010/Papers/p71-Lu.pdf)) | Nokia N95 & Apple iPhone; accelerometer, mic, GPS. | Admission control + on-demand processing + budget-aware adaptive GPS duty cycling (prevents 22%–36% continuous sensor CPU drain). | Legacy Symbian/iOS sensor loops without modern Android `WorkManager` / Doze background throttling. | Direct continuous background sensor gating does not apply across Android Doze. **Decision:** Apply Jigsaw's self-throttling principle strictly to **BatteryTwin's own** foreground cadence (`5s -> 60s`) and optional P1 location priority. |
| **Chen et al. (2015)** (*HUSH*) — *Full Text (Retrieved PDF)* ([MobiCom'15 PDF](https://www.sigmobile.org/mobicom/2015/papers/p40-chenA.pdf)) | Galaxy S3/S4 (`eStar` logs + 2-phone modified ROM). | Background-to-Foreground Correlation (BFC) + exponential backoff suppression inside `BatteryStatsImpl`/`BroadcastQueue` (`15.7%` screen-off savings). | **Requires modified Android OS framework / custom ROM** to suppress third-party apps' broadcasts and wakelocks. | Standard Android apps have **zero authority** to suppress other apps' background wakes. **Decision:** Reject HUSH-style cross-app suppression; apply deferral/batching exclusively to **BatteryTwin's own `WorkManager` jobs** + guide user via Settings handoff. |
| **Ding et al. (2024)** (*5GSaver*) — ***Abstract / Search Summary Only*** ([IEEE TMC DOI](https://doi.org/10.1109/TMC.2024.3377696)) | Commercial 5G smartphones, traces from 15 apps (exact details behind paywall). | Abstract/summary reports Random Forest end-of-communication detection + Deep Forest packet prediction to enter 5G RRC Inactive (`9.5%` lower radio energy). | **Requires modem/carrier/OS RRC state coordination** unavailable to standard Android/iOS APIs. | **Zero direct transfer** of 5G RRC control to an unprivileged app; paywalled full text precludes parameter reuse. **Decision:** Model Weak 5G / tail amplification as Mission input & recommend user offline/Wi-Fi prep (`Tier 2`); batch BatteryTwin's own network work (`none` by default). |

---

## 4. Platform Capability, Truth Provenance & Security Boundary

### 4.1 Verified Current Android & iOS Platform Boundaries (Checked December 5, 2026)

Per current official [Android `BatteryManager`](https://developer.android.com/reference/android/os/BatteryManager), [`PowerManager`](https://developer.android.com/reference/android/os/PowerManager), [`Settings`](https://developer.android.com/reference/android/provider/Settings), [`WorkManager`](https://developer.android.com/develop/background-work/background-tasks/persistent/getting-started/define-work), [Foreground Service Restrictions](https://developer.android.com/develop/background-work/services/foreground-services/restrictions-bg-start), and [`UsageStatsManager`](https://developer.android.com/reference/android/app/usage/UsageStatsManager) documentation:

- **Publicly Readable Without Special Permissions:**
  - `BatteryManager.BATTERY_PROPERTY_CAPACITY` (`%`), `CHARGE_COUNTER` ($\mu\text{Ah}$), `CURRENT_NOW` ($\mu\text{A}$), `CURRENT_AVERAGE` ($\mu\text{A}$), `ENERGY_COUNTER` ($\text{nWh}$), `STATUS` — *each may return `0` or `Long/Int.MIN_VALUE` when OEM fuel-gauge hardware does not expose it*.
  - Sticky `Intent.ACTION_BATTERY_CHANGED`: `EXTRA_LEVEL`, `EXTRA_SCALE`, `EXTRA_STATUS`, `EXTRA_PLUGGED`, `EXTRA_VOLTAGE` ($\text{mV}$), `EXTRA_TEMPERATURE` ($0.1\,^\circ\text{C}$), `EXTRA_HEALTH` (categorical constant only, e.g., `BATTERY_HEALTH_GOOD`), and on Android 14+ `EXTRA_CYCLE_COUNT` (if OEM exposes it). **No numeric chemical State-of-Health (%) API is guaranteed publicly across consumer devices.**
  - `PowerManager`: `isPowerSaveMode`, `ACTION_POWER_SAVE_MODE_CHANGED` broadcast, and `getCurrentThermalStatus()` (`THERMAL_STATUS_NONE`–`SHUTDOWN`, API 29+).
  - `ConnectivityManager.getActiveNetwork()` + `NetworkCapabilities` (`TRANSPORT_WIFI`, `TRANSPORT_CELLULAR`) using normal install-time `ACCESS_NETWORK_STATE`.
- **Prohibited / Restricted Boundaries:**
  - **System Battery Saver:** Readable via `isPowerSaveMode`; **cannot** be silently toggled by ordinary apps. `Settings.ACTION_BATTERY_SAVER_SETTINGS` opens OS Settings for manual user toggle. `Settings.ACTION_VOICE_CONTROL_BATTERY_SAVER_MODE` is reserved for voice-interaction services, not general UI buttons. `Settings.System.canWrite()` (`WRITE_SETTINGS`) applies only to a small whitelist of system settings (e.g., screen brightness/timeout where OEM allows), **not** global Battery Saver or third-party app killing.
  - **Background Execution:** `WorkManager` `PeriodicWorkRequest` enforces a **hard 15-minute minimum (`MIN_PERIODIC_INTERVAL_MILLIS`)** and is **deferrable** by Doze / App Standby / Battery Saver. Starting Foreground Services from the background on Android 12+ (API 31+) is blocked with narrow exceptions.
  - **Usage Access (`PACKAGE_USAGE_STATS`):** Special App Access requiring manual Settings toggle and strict Google Play policy review; gives foreground/event durations, **not Watt-hours**. Kept strictly **optional P1** with 100% manual fallback.
  - **iOS (`UIDevice.batteryLevel`, `ProcessInfo.isLowPowerModeEnabled`, `BGTaskScheduler`):** `batteryLevel` is `~5%` quantized and throttled to `<= 1/min`; voltage, current, and $\mu\text{Ah}$ are unavailable; background refresh timing is OS-discretionary. Hence Android-first P0.

### 4.2 Domain Provenance & Capability Model Contract

Every metric, state flag, forecast series, and recommendation flowing between adapters, domain engine, SQLite, and UI **must** wrap or tag its origin via one of six domain categories:

| Domain Enum (`ProvenanceKind`) | User-Visible Badge | Meaning & Allowed Sources |
|---|---|---|
| `measuredOsApi` | `Measured (OS API)` | Direct, non-interpolated public `BatteryManager` / `PowerManager` / `ACTION_BATTERY_CHANGED` / `ConnectivityManager` reading verified as supported on the current handset. |
| `observedProxy` | `Observed Proxy` | Indirect device resource signals (`UsageStatsManager` opt-in foreground duration, screen-on duration, thermal trend) — *never* labeled as exact Watt-hours. |
| `userEntered` | `User-Entered` | Planned mission tasks, durations, priorities, brightness/signal/camera context, next-charge deadline, reserve `%`, and manual tradeoff commitments. |
| `modelEstimate` | `Model Estimate` *(inferred)* | Stage-0 conventional baseline rate/curve, Stage-1 subsystem power projection, calibrated $\alpha_{\text{dev}}$, Low/Base/High remaining-SOC range, qualitative risk band, and cautious Basics drain-driver cues. |
| `simulated` | `Simulated` | Deterministic scenario replays (`ReplayTelemetryAdapter`) and What-If counterfactual trajectories. Strictly quarantined from live calibration DB writes. |
| `unavailable` | `Unavailable` | Probed OS property that returned unsupported (`0`, `MIN_VALUE`, `null`, or missing intent extra) on this phone, or conditional TTE suppressed due to insufficient/stale unplugged data. |

**Device Capability Probe (`DeviceCapabilityProfile`):**  
Constructed once at app launch (and cached per session) by `AndroidTelemetryAdapter.probeCapabilities()`:
- `supportsChargeCounter: Boolean` (`CHARGE_COUNTER > 0`)
- `supportsCurrentNow: Boolean` (nonzero plausible $\mu\text{A}$ across read)
- `supportsCurrentAverage: Boolean`
- `supportsEnergyCounter: Boolean` (`ENERGY_COUNTER > 0`)
- `supportsThermalStatus: Boolean` (API $\ge 29$)
- `supportsCycleCount: Boolean` (API $\ge 34$ and valid extra)
- `supportsBatterySaverSettingsIntent: Boolean` (`PackageManager.resolveActivity`)
- `currentSignConvention: CurrentSignConvention` (`NEGATIVE_IS_DISCHARGE`, `POSITIVE_IS_DISCHARGE`, or `UNKNOWN` — verified at runtime against `ACTION_BATTERY_CHANGED` `EXTRA_PLUGGED == 0`!)
- `coarseDeviceClass: String` (`Build.MANUFACTURER` + `Build.MODEL` + `Build.VERSION.SDK_INT` — **never** IMEI, hardware serial, or Ad-ID).

### 4.3 Security & Privacy Boundary Between Flutter/Dart and Native Android

```
[Flutter / Dart Layer]  <== Typed MethodChannel / EventChannel ==>  [Android / Kotlin Native Adapter]
   • Pure Domain Math                                                  • Reads BatteryManager / PowerManager /
   • UI & State Notifiers                                                ConnectivityManager ONLY on-demand
   • Local SQLite (sqflite)                                            • Never persists raw system logs natively
   • Replay Scenarios (pure Dart)                                      • Never receives/caches IMEI, Serial, Ad-ID
                                                                       • Rejects unknown channel methods/args cleanly
                                                                       • Wraps Settings Intents in try/resolveActivity
```

- **Strict Minimal Channels (Only 3 Channels):**
  1. `dev.batterytwin/telemetry` (`MethodChannel`: `probeCapabilities`, `getSnapshot`, `getOptionalUsagePriors` + `EventChannel`: foreground battery/power-save change push only while UI active).
  2. `dev.batterytwin/actions` (`MethodChannel`: `canResolveSettingsIntent`, `openSettingsScreen(target)`, `setSelfPollingMode`, `updateSelfWorkConstraints`, `setOwnLocationPriority`).
  3. `dev.batterytwin/lifecycle` (`MethodChannel`: `schedulePeriodicCheckIn(constraints)`, `cancelPeriodicCheckIn`, `getLastBackgroundRunMeta`).
- **Input Validation & Fail-Safe Serialization:** All Kotlin channel handlers validate arguments via strict whitelisted enums (`BATTERY_SAVER`, `DISPLAY`, `LOCATION`, `USAGE_ACCESS`, `BATTERY_OPTIMIZATION`), sanitize `Int.MIN_VALUE` / `Long.MIN_VALUE` / `0` sentinels into explicit `null` + `unavailable` flags before crossing the channel, and return structured error envelopes rather than throwing uncaught platform exceptions.

---

## 5. Component Responsibilities & Contracts

| Component (Layer) | Responsibility | Primary Inputs | Primary Outputs & Invariants |
|---|---|---|---|
| **Screens & Presentation State** (`UI / Presentation`) | Renders the 5 PRD views (Dashboard/Basics foundation, Mission Planner, Forecast & Baseline Compare, What-If & Safe Actions, Evidence Trace & Privacy) using warm cream / dark ink / accessible text+icon status cues; displays provenance pill on every metric. | Domain `DashboardState`, `MissionForecastResult`, `WhatIfDiffResult`, `EvidenceLog`, `DeviceCapabilityProfile` | User intents (`selectPreset`, `editSegment`, `toggleWhatIf`, `enableBatteryTwinSaver`, `openSystemSettings`, `clearAllLocalData`). **Never** computes battery physics inside widgets. |
| **Mission Planner & Task Profile Catalog** (`Domain`) | Maintains built-in activity templates (`Navigation`, `Camera/Video`, `Streaming`, `Social/Browsing`, `Voice/Audio`, `Standby`), official **90-Min Nav+Camera+Video** preset, and context multipliers (brightness, Wi-Fi/4G/5G + signal tier, thermal tier). | `MissionPlan` (`segments[]`, `nextChargeAt`, `reserveSocPct`), optional `RoutinePrior` (`Observed Proxy` only if P1 opted in) | Validated `List<WorkloadSegment>` with decomposed subsystem power priors (mW) and uncertainty parameters; rejects overlapping/negative durations. |
| **TelemetryPort & AndroidTelemetryAdapter** (`Domain Port` / `Kotlin Adapter`) | Defines OS-agnostic interface for probing capabilities, reading live snapshots, and streaming active-UI changes. Android adapter reads `BatteryManager`, `PowerManager`, `ACTION_BATTERY_CHANGED`, `ConnectivityManager`, and optional P1 `UsageStatsManager`. | OS system services (`BATTERY_SERVICE`, `POWER_SERVICE`, `CONNECTIVITY_SERVICE`) | `TelemetrySnapshot` where every numeric field is a `ProvenancedValue<T>` (`measuredOsApi` or `unavailable`), tagged with `capturedAtEpochMs`, `freshnessState`, and `sourceType = LIVE_DEVICE`. |
| **ReplayTelemetryAdapter** (`Data / Domain Test`) | Implements the **exact same `TelemetryPort` contract** from bundled deterministic scenario JSON traces (`Idle-to-Nav-Camera-90m`, `Weak-5G-Commute`, `Missing-FuelGauge-Fallback`). | Bundled scenario asset ID + virtual playback clock | `TelemetrySnapshot` identical in shape to live hardware, **hardcoded with `provenance = simulated` and `isCalibrationEligible = false`**. |
| **BaselinePredictor (`Stage 0`)** (`Domain`) | Implements conventional linear recent-rate drain baseline (`SOC_0 - r_recent * t` and `TTE_base`) over recent valid, fresh unplugged snapshots (excluding charging/stale gaps). | Recent `List<TelemetrySnapshot>` (unplugged, non-simulated, fresh) | `BaselineProjection` (ending SOC at `next_charge_time`, linear curve points, `r_recent`, freshness/validity status; flags `Unavailable` / `Low Confidence` while plugged or `< 2` fresh unplugged points). |
| **ForecastEngine + UncertaintyEstimator (`Stage 1 & 2`)** (`Domain`) | Integrates segmented subsystem workload scaled by `alpha_dev`, low-SOC (`<20%`) and thermal penalties; runs fast deterministic quantile / perturbation propagation (`<= 5 ms`) to yield `Low / Base / High` ending SOC and qualitative risk band. | `TelemetrySnapshot`, `DeviceCapabilityProfile`, `List<WorkloadSegment>`, `CalibrationState`, `reserveSocPct` | `MissionForecastResult`: `lowEndSoc`, `baseEndSoc`, `highEndSoc`, `riskBand` (`Comfortable`, `Tight Margin`, `At Risk`, `Unlikely`), per-subsystem attribution shares, `uncertaintyDrivers[]`, `freshnessWarning`. |
| **CalibrationStore & Calibrator** (`Domain / Data`) | Evaluates candidate unplugged discharge windows ($\Delta t \ge 5\text{ min}$ and clean continuity: zero intermediate charging, zero reboot/OS gap, `isSimulated == false`, non-stale) and updates local EWMA scaling factor $\alpha_{\text{dev}}$ clamped to `[0.5, 2.0]`. | Adjacent qualifying `TelemetrySnapshot` pairs + prior Stage-1 modeled drain for that interval | Updated `CalibrationState` (`alphaDev`, `sampleCountN`, `residualStdDev`, `lastUpdatedAt`) + `EvidenceRecord` (`observedDeltaSoc` vs `predictedDeltaSoc`). |
| **Policy & Recommendation Engine** (`Domain`) | Evaluates ranked safe counterfactual adjustments (deferrable tasks, 4K->1080p, brightness band, offline maps/Wi-Fi prep, plus BatteryTwin self-saver), ensuring critical tasks are protected last. | `MissionPlan`, `MissionForecastResult`, `TelemetrySnapshot` (`isPowerSaveMode`, network, capability flags) | `List<PolicyRecommendation>`, each explicitly specifying `actionTier` (`DIRECT_SELF_CONTROL`, `SETTINGS_HANDOFF`, `SIMULATED_USER_PLAN`), `benefitDirection`, `confidence`, `tradeoffText`, `simulatedWhatIfDiff`. |
| **Repositories & Local SQLite DB** (`Data`) | Local-only persistence for snapshots, device capability snapshot, calibration state, saved missions, applied policy commitments, and timed validation `EvidenceTrace` runs. | Domain entities (`TelemetrySnapshot`, `MissionPlan`, `CalibrationState`, `EvidenceRecord`) | Typed async queries, 30-day rolling snapshot pruning, deterministic JSON/CSV trace export (user-triggered), and atomic `clearAllLocalData()`. |
| **BatterySaverObserver & SafeActionPort** (`Kotlin Adapter` / `Domain Port`) | Observes `PowerManager.isPowerSaveMode` & `ACTION_POWER_SAVE_MODE_CHANGED`; executes **Stay On Saver Plan** (own polling interval, `WorkManager` constraints, UI motion/refresh, own P1 location priority) and validates/launches native Android `Settings` handoff intents. | `SafeActionCommand` (`SET_SELF_SAVER`, `OPEN_SETTINGS(target)`, `REVERT_SELF_SAVER`) | `ActionExecutionResult` (`EXECUTED_IN_APP`, `SETTINGS_OPENED`, `INTENT_UNSUPPORTED_FALLBACK`, `REJECTED_INVALID_ARG`) + updated `PowerSaverState`. |
| **Background & Lifecycle Coordinator** (`UI / Kotlin Adapter`) | Pauses foreground UI polling immediately on `AppLifecycleState.paused/detached`; schedules optional opportunistic `WorkManager` `PeriodicWorkRequest` (`>= 15 min`, `requiresBatteryNotLow` / `Stay On Saver` constraints); detects deferred gaps on resume and stamps `FreshnessState` (`FRESH`, `AGING`, `STALE`). | App lifecycle events, `BatteryTwinSaverConfig`, `WorkManager` worker callbacks | Throttled foreground timer, opportunistic local snapshot capture (when OS wakes it), explicit `FreshnessMetadata` on resume. |

---

## 6. Six Architecture Diagrams

> **Diagram Notation & Provenance Legend:**  
> Across all six diagrams, colors match the provenance and control boundaries:  
> - **Mint Green (`#E3F5EC`):** `Measured (OS API)` hardware readings & real in-app self-controls (`WorkManager`, own polling)  
> - **Amber (`#FFF4DE`):** `User-Entered` mission plans, priorities, reserves & manual Settings handoffs  
> - **Violet (`#EDE9FE`):** `Model Estimate` pure-domain Baseline/Twin math & local calibration  
> - **Pink (`#FCE7F3`):** `Simulated` replay streams & What-If counterfactuals (isolated from calibration)  
> - **Slate (`#F1F5F9`):** Local persistence & explicit external OS/No-Server boundaries  
> Every boundary edge involving a **permission**, **OEM capability limit**, **deferrable background schedule**, or **simulation** is explicitly annotated.

### 6.1 Diagram 1 — System Context and Container Diagram

```mermaid
flowchart TB
    User["User / Hackathon Evaluator\n(Plans mission, inspects telemetry,\napproves OS Settings manually)"]

    subgraph Device["Physical Android Handset (Zero Root, Zero Cloud Account)"]
        subgraph App["BatteryTwin Mobile App Container (Offline APK)"]
            UI["Presentation Container\n(Flutter UI + Riverpod Notifiers +\nfl_chart Visualization)"]
            Domain["Pure Domain Container\n(Forecast, Baseline, Calibration,\nPolicy, Replay Engine - Pure Dart)"]
            Bridge["Android Native Adapter Container\n(Kotlin MethodChannel / EventChannel +\nBackground WorkManager Worker)"]
            LocalDB[("Local SQLite Container\nsqflite: Snapshots, Missions,\nCalibration, Evidence Trace")]
        end

        OS_Battery["Android OS Battery & Power APIs\nBatteryManager / PowerManager /\nACTION_BATTERY_CHANGED"]
        OS_Net["ConnectivityManager\nNetworkCapabilities (Wi-Fi/Cell)"]
        OS_Usage["UsageStatsManager (P1 Optional)\nPACKAGE_USAGE_STATS"]
        OS_Work["Android WorkManager / JobScheduler\nMin 15m Periodic; Doze-Deferrable"]
        OS_Settings["Android System Settings App\nBattery Saver / Display / Location UI"]
    end

    NoServer["NO CLOUD BACKEND / NO REMOTE TELEMETRY\n100% On-Device Storage & Inference"]

    User -->|"User-Entered plans,\nWhat-If toggles, Undo"| UI
    UI <-->|"Forecasts, provenance badges,\nrecommendations"| Domain
    Domain <-->|"Typed DTOs (live snapshot OR\nSimulated replay flagged isolated)"| Bridge
    Domain <-->|"SQLite CRUD & Evidence export\n(Local only; Clear All Data)"| LocalDB

    Bridge -->|"No dangerous permission;\nOEM properties may be Unavailable"| OS_Battery
    Bridge -->|"ACCESS_NETWORK_STATE (normal);\nno signal dBm without fine perms"| OS_Net
    Bridge -.->|"Optional P1 Special App Access;\nmanual Settings grant + full fallback"| OS_Usage
    Bridge -->|"Opportunistic >=15m; OS may defer\nin Doze/Battery Saver (no guarantees)"| OS_Work
    Bridge -->|"Settings Intent Handoff\n(No silent System Saver toggle)"| OS_Settings
    User -.->|"User manually toggles\nOS Settings if desired"| OS_Settings
    App --x|"Zero network sync /\nzero account login"| NoServer

    classDef measured fill:#E3F5EC,stroke:#1E6F50,color:#111111
    classDef user fill:#FFF4DE,stroke:#9A6700,color:#111111
    classDef model fill:#EDE9FE,stroke:#5B21B6,color:#111111
    classDef slate fill:#F1F5F9,stroke:#475569,color:#111111

    class OS_Battery,OS_Net,Bridge measured
    class User,UI,OS_Settings user
    class Domain model
    class LocalDB,OS_Usage,OS_Work,NoServer slate
```

*Explanation:* BatteryTwin runs strictly inside a single offline Android APK container divided into UI, Pure Domain, Native Android Adapter, and Local SQLite. OS API boundaries explicitly note where properties can be `Unavailable`, where `WorkManager` is deferrable (`>= 15 min`), where `UsageStatsManager` is optional P1 only, and where System Settings require manual user action.

---

### 6.2 Diagram 2 — Component Diagram: Flutter/Dart vs. Android/Kotlin Boundary

```mermaid
flowchart LR
    subgraph FlutterSide["Flutter / Dart Layer (Platform-Agnostic & Unit-Testable)"]
        Screens["5 UI Screens\nLive Basics | Mission Planner | Forecast Compare |\nWhat-If & Policy | Evidence & Privacy"]
        Notifiers["Riverpod Notifiers\nDashboard | Mission | WhatIf | Evidence"]
        Catalog["MissionCatalog\n90m Nav+Cam+Vid + Task Profiles"]
        Engine["ForecastEngine & UncertaintyEstimator\nStage 0 Baseline + Stage 1/2 Twin"]
        Policy["PolicyEngine\nRanked Tradeoffs + Self-Policy + Handoff Specs"]
        Calib["Calibrator & WindowValidator\nClean unplugged delta -> alpha_dev"]
        Replay["ReplayTelemetryAdapter\n3 Deterministic JSON Scenarios (Simulated)"]
        Repos["Repositories\nsqflite + Export + Clear All Data"]
        Ports["Abstract Ports\nTelemetryPort | SafeActionPort | LifecyclePort"]
    end

    subgraph Channel["3 Narrow Platform Channels (Strict Validation + Null/Unavailable Normalization)"]
        CH1["Channel 1: dev.batterytwin/telemetry\nMethodChannel + active-UI EventChannel"]
        CH2["Channel 2: dev.batterytwin/actions\nMethodChannel (self-throttle & Settings Intents)"]
        CH3["Channel 3: dev.batterytwin/lifecycle\nMethodChannel (WorkManager >=15m constraints)"]
    end

    subgraph KotlinSide["Android / Kotlin Adapter Layer (Thin Hardware & OS Wrapper)"]
        KProbe["CapabilityProber\nChecks nonzero CHARGE/CURRENT/ENERGY/THERMAL"]
        KBat["AndroidBatteryReader\nBatteryManager + Sticky ACTION_BATTERY_CHANGED"]
        KPwr["PowerSaverAndThermalObserver\nisPowerSaveMode + ThermalStatusListener (API 29+)"]
        KNet["NetworkTransportReader\nConnectivityManager (No dangerous perm)"]
        KUsage["OptionalUsagePriorReader (P1)\nUsageStatsManager if user granted"]
        KAct["SafeActionExecutor\nresolveActivity + startActivity(Settings.*)\n+ BatteryTwin polling/location tiering"]
        KWork["SnapshotCheckInWorker\nWorkManager >=15m; pauses in deep Doze"]
    end

    Screens --> Notifiers
    Notifiers --> Catalog
    Notifiers --> Engine
    Notifiers --> Policy
    Notifiers --> Repos
    Notifiers --> Ports
    Engine --> Calib
    Calib --> Repos

    Ports -.->|"Mode = Replay\n(Provenance: Simulated)"| Replay
    Ports -->|"Mode = Live Phone\n(Provenance: Measured / Unavailable)"| CH1
    Policy -->|"Tier 1 Self or Tier 2 Handoff"| CH2
    Notifiers -->|"Foreground / Pause Lifecycle"| CH3

    CH1 <--> KProbe
    CH1 <--> KBat
    CH1 <--> KPwr
    CH1 <--> KNet
    CH1 <-.->|"Checked permission;\nreturns Denied if declined"| KUsage
    CH2 <--> KAct
    CH3 <--> KWork

    classDef measured fill:#E3F5EC,stroke:#1E6F50,color:#111111
    classDef user fill:#FFF4DE,stroke:#9A6700,color:#111111
    classDef model fill:#EDE9FE,stroke:#5B21B6,color:#111111
    classDef sim fill:#FCE7F3,stroke:#9D174D,color:#111111
    classDef slate fill:#F1F5F9,stroke:#475569,color:#111111

    class Screens,Notifiers,Catalog user
    class Engine,Policy,Calib,Ports model
    class Replay sim
    class Repos,CH1,CH2,CH3,KUsage slate
    class KProbe,KBat,KPwr,KNet,KAct,KWork measured
```

*Explanation:* Pure Dart owns UI, state management, task profiles, forecasting, calibration, policy ranking, SQLite persistence, and deterministic simulation. Kotlin stays thin and stateless, translating OS hardware APIs into `ProvenancedValue` maps, verifying Settings Intent availability, and managing deferrable `WorkManager` jobs across the three narrow channels.

---

### 6.3 Diagram 3 — Telemetry-to-Forecast Data-Flow Pipeline

```mermaid
flowchart LR
    S1["1. Raw Input Capture\nLive Kotlin Adapter OR\nReplay JSON Stream"] --> S2["2. Validation & Provenance Gate\nCheck capability flags, sign convention,\nfreshness timestamp, SIMULATED vs LIVE flag"]

    S2 -->|"OEM omitted or 0/MIN_VALUE"| U["Mark Field: Unavailable\nFallback to CAPACITY % +\nCHARGE_COUNTER (if valid)"]
    S2 -->|"Valid LIVE sample"| S3a["3a. Clean-Window Filter\nUnplugged continuous? dt >= 5m?\nNo charging/reboot/stale gap?"]
    S2 -->|"SIMULATED stream"| S3b["3b. Calibration Bypass\nBlocked from alpha_dev DB writes\n(Simulated provenance preserved)"]

    S3a -->|"Qualifies"| Cal["Update Local Calibration\nalpha_dev EWMA + Residual Error\nStore Evidence Observation"]
    S3a -->|"Gap / Charging / Cold Start"| Fresh["Stamp Freshness & Widen Prior\n(Mark Stale or Uncalibrated N_cal)"]

    U --> F["4. Feature Assembly\nSOC_0, recent rate r_recent,\nplanned tasks, context (net/bright/cam),\nthermal penalty, low-SOC flag"]
    Cal --> F
    Fresh --> F
    S3b --> F

    F --> B["5a. Stage 0 Baseline\nRecent unplugged EWMA linear\nextrapolation (Fallback if charging)"]
    F --> T["5b. Stage 1/2 Mission Twin\nSubsystem ODE + alpha_dev +\nthermal/low-SOC multipliers"]

    T --> Unc["6. Uncertainty & Risk Classifier\nLow / Base / High ending SOC;\nQualitative Risk Band +\nPlain-English Uncertainty Drivers"]
    B --> Rec["7. Policy & Tradeoff Ranker\nCompare Baseline vs Twin;\nRank Tier-1 Self Controls &\nTier-2 Simulated/Settings Guidance"]
    Unc --> Rec
    Rec --> Out["8. UI Render & Local Save\nDisplay all 6 provenance badges;\nSave Mission & Evidence only on user/clean event"]

    classDef measured fill:#E3F5EC,stroke:#1E6F50,color:#111111
    classDef model fill:#EDE9FE,stroke:#5B21B6,color:#111111
    classDef sim fill:#FCE7F3,stroke:#9D174D,color:#111111
    classDef slate fill:#F1F5F9,stroke:#475569,color:#111111

    class S1,S2,S3a,Cal measured
    class U,Fresh,S3b sim
    class F,B,T,Unc,Rec model
    class Out slate
```

*Explanation:* Every snapshot enters a mandatory validation and provenance gate before touching model math. Unsupported hardware fields downgrade cleanly to `Unavailable` using `%` + timestamps, stale or interrupted intervals pause calibration and widen uncertainty, and simulated traces are strictly blocked from altering real `alpha_dev`.

---

### 6.4 Diagram 4 — Sequence Diagram: Mission Creation to Forecast to What-If to Saved Result

```mermaid
sequenceDiagram
    autonumber
    actor User
    participant UI as Flutter UI / Notifier
    participant Port as TelemetryPort (Live or Replay)
    participant Kotlin as Kotlin Adapter (if Live)
    participant Engine as ForecastEngine + PolicyEngine
    participant DB as Local SQLite Repository

    User->>UI: Open Mission Planner & select/edit 90-min Nav+Cam+Video + 15% reserve
    UI->>Port: getCurrentSnapshot(mode)
    alt Live Device Mode (Measured / Unavailable)
        Port->>Kotlin: MethodChannel.getSnapshot()
        Kotlin-->>Port: Snapshot (SOC, V, T, Thermal, PowerSave, CapabilityFlags)
    else Deterministic Replay Mode (Simulated)
        Port-->>Port: Load Replay JSON Frame (provenance=Simulated)
    end
    Port-->>UI: Provenanced TelemetrySnapshot

    UI->>DB: loadCalibrationState() & loadRecentUnpluggedSamples()
    DB-->>UI: CalibrationState (N_cal, alpha_dev) + fresh recent unplugged slice

    UI->>Engine: forecastMission(snapshot, plan, recentSamples, calibration)
    Note over Engine: Runs pure Stage-0 Baseline + Stage-1/2 Twin + Uncertainty (<5ms offline)
    Engine-->>UI: MissionForecastResult (Baseline curve, Twin Low/Base/High, RiskBand, Ranked Policies)
    UI-->>User: Render Dual Chart, Driver Breakdown & Uncertainty Explanation

    User->>UI: Toggle What-If counterfactual (e.g., 4K->1080p + Offline Maps + Cap Brightness)
    UI->>Engine: simulateWhatIf(plan, toggledAdjustments)
    Note over Engine: Tagged strictly as Simulated (never writes to calibration)
    Engine-->>UI: WhatIfDiffResult (Updated Low/Base/High curve, New RiskBand, Tradeoff Summary)
    UI-->>User: Display side-by-side Unchanged vs Simulated Adapted vs Baseline

    User->>UI: Tap "Apply Stay On Saver & Save Mission Plan"
    UI->>Kotlin: SafeAction: setSelfPollingMode(SAVER) & updateWorkConstraints(CHARGING)
    Note over Kotlin: Own-app only! Never silently toggles OS Battery Saver
    Kotlin-->>UI: ActionExecutionResult (EXECUTED_IN_APP)
    opt User taps "Open System Battery Saver Settings"
        UI->>Kotlin: openSettingsScreen(BATTERY_SAVER)
        Note over Kotlin: Uses resolveActivity check; falls back to text guide if OEM blocks
        Kotlin-->>User: Launches OS Settings UI (user manually toggles)
    end
    UI->>DB: saveMissionAndCommitment(plan, forecastSnapshot, appliedPolicy)
    DB-->>UI: Saved MissionId (100% local SQLite)
```

*Explanation:* The sequence enforces separation between live/simulated telemetry, fast synchronous pure-domain forecasting and What-If simulation, own-app Tier-1 enforcement, optional OS Settings handoff, and local SQLite persistence of the committed plan for later Evidence Trace comparison.

---

### 6.5 Diagram 5 — Lifecycle & State Diagram: Foreground, Background, Resume, Stale Data & OS Battery Saver

```mermaid
stateDiagram-v2
    [*] --> ForegroundActive : App launched / resumed

    state ForegroundActive {
        [*] --> PollingNormal : Stay On Saver OFF (5-15s UI poll + EventChannel)
        PollingNormal --> PollingSelfSaver : User enables Stay On Saver OR OS Saver ON (60s poll + reduced UI motion)
        PollingSelfSaver --> PollingNormal : User disables Stay On Saver
    }

    ForegroundActive --> BackgroundPaused : onPause / onStop -> Cancel active poll timer & EventChannel (zero wakelock!)
    ForegroundActive --> OptionalCheckIn : P1 Opt-In Only: User starts Active Mission Check-In (visible notification; FGS rules apply)
    OptionalCheckIn --> ForegroundActive : User stops check-in or mission completes

    BackgroundPaused --> WorkManagerOpportunistic : OS schedules PeriodicWorkRequest (>=15 min min interval)
    WorkManagerOpportunistic --> BackgroundPaused : Captures 1 snapshot if OS permits -> DB

    note right of WorkManagerOpportunistic
        Android Doze / App Standby / OEM kills
        may defer WorkManager indefinitely.
        No continuous sampling guaranteed.
    end note

    BackgroundPaused --> ProcessKilled : OS reclaims process or device reboots

    ForegroundActive --> OSSaverChanged : BroadcastReceiver ACTION_POWER_SAVE_MODE_CHANGED
    OSSaverChanged --> ForegroundActive : Update "System Battery Saver: ON/OFF" badge & suggest conservative mode (no override!)

    BackgroundPaused --> ResumeAudit : User reopens app
    ProcessKilled --> ResumeAudit : User cold-starts app

    state ResumeAudit {
        [*] --> CheckGapAndCharge : Compare now vs last_sample_ts + plugged state
        CheckGapAndCharge --> FreshWindow : Gap < threshold AND continuously unplugged -> Update alpha_dev & Evidence Trace
        CheckGapAndCharge --> StaleOrInvalidGap : Gap >= stale threshold OR charging/reboot occurred -> Stamp "Stale", pause alpha_dev, widen forecast CI
    }

    FreshWindow --> ForegroundActive
    StaleOrInvalidGap --> ForegroundActive
```

*Explanation:* BatteryTwin never runs permanent polling loops or persistent partial wake locks in the background. Active UI listeners unregister immediately on pause, opportunistic `WorkManager` respects Android's 15-minute minimum and OS Doze deferrals, OS Battery Saver changes update UI recommendations passively, and resume checks quarantine stale or charging-interrupted windows before touching calibration.

---

### 6.6 Diagram 6 — Deployment Diagram: Local-Only Runtime & Explicit "No Server" Boundary

```mermaid
flowchart TB
    subgraph AndroidPhone["User / Demo Android Handset (API 26+ Min / API 35-36 Target)"]
        subgraph APK["BatteryTwin Signed Debug/Release APK (~25-40 MB target)"]
            FlutterEngine["Flutter Runtime + Dart AOT/JIT\n(UI, Domain Math, Replay Assets)"]
            KotlinPlugin["Kotlin In-Process Adapter\n(BatteryManager, PowerManager,\nWorkManager, Settings Intents)"]
        end

        subgraph Sandbox["App Private Internal Storage (/data/data/dev.batterytwin/)"]
            SQLite[("SQLite DB (batterytwin.db)\n7 Canonical Tables:\n• device_capabilities | battery_samples\n• calibration_profiles | missions | mission_segments\n• forecast_runs | recommendation_decisions")]
            Prefs["SharedPreferences / DataStore\n(Stay On Saver toggle, consent flags)"]
        end

        UserExport["User-Triggered Share/Save\n(Optional Evidence Trace JSON/CSV)"]
        OEM["OS Services & OEM Fuel Gauge HAL\n(Hardware-dependent properties; Airplane Mode safe)"]
    end

    subgraph DevHost["Developer Workstation (Used ONLY at Build / Offline Validation Time)"]
        IDE["Flutter 3.44.6 / JDK 21 / Gradle / Android SDK 30-36"]
        ADB["Wi-Fi or USB ADB (Dev Evaluation Only)\ndumpsys batterystats & Power Profiler\n(NEVER bundled or invoked by app)"]
    end

    subgraph Forbidden["External / Cloud Services Boundary (Core Engine Remotely Independent)"]
        Cloud["Zero Account / Analytics / Sync Servers\nOptional On-Demand Tool-Calling AI Endpoint ONLY if User-Configured (Stage 02+)\nZero Ad-ID / IMEI / Background GPS Harvesters"]
    end

    FlutterEngine <-->|"In-process FFI/MethodChannel"| KotlinPlugin
    FlutterEngine <-->|"App-sandboxed R/W;\n1-tap Clear All Data"| Sandbox
    KotlinPlugin <-->|"Public SDK APIs only;\n0 dangerous runtime permissions in core"| OEM
    SQLite -.->|"Explicit manual export only"| UserExport
    IDE -->|"Builds & installs APK"| APK
    ADB -.->|"External timed test verification only\n(USB unplugged during drain runs)"| AndroidPhone
    APK --x|"NO internet sync required;\n100% functional in Airplane Mode"| Cloud

    classDef measured fill:#E3F5EC,stroke:#1E6F50,color:#111111
    classDef model fill:#EDE9FE,stroke:#5B21B6,color:#111111
    classDef user fill:#FFF4DE,stroke:#9A6700,color:#111111
    classDef slate fill:#F1F5F9,stroke:#475569,color:#111111

    class KotlinPlugin,OEM measured
    class FlutterEngine model
    class UserExport user
    class SQLite,Prefs,DevHost,IDE,ADB,Cloud slate
```

*Explanation:* The deployed system is a standalone offline Android APK storing all telemetry, calibration parameters, missions, and evidence logs inside app-private internal storage. Airplane Mode operation works 100%, ADB `batterystats` is strictly an external developer evaluation tool (never shipped inside the app), and there is zero cloud backend or analytics surface.

---

## 7. Architecture Decision Records (ADRs) & Rejected Alternatives

| Decision ID | Chosen Architecture | Alternatives Rejected | Why Rejected |
|---|---|---|---|
| **ADR-01** | **Android-First Flutter + Thin Custom Kotlin Adapter** (`3` narrow channels) — *with Native Kotlin+Compose as fallback* | **A.** `battery_plus` + `workmanager` pub plugins only<br>**B.** React Native<br>**C.** iOS parity in P0 | `battery_plus` omits `CHARGE_COUNTER`, `CURRENT_NOW`, `ENERGY_COUNTER`, voltage, temperature, and thermal status; `workmanager` pub plugin is not in the local cache and adds plugin breakage risk; React Native adds unneeded bridge overhead; iOS `5%` battery steps prevent live calibration. |
| **ADR-02** | **Ports-and-Adapters with Symmetric Live & Replay `TelemetryPort`** | Hardcoding `if (isDemo)` branches inside ForecastEngine or Notifiers | Branching inside the engine risks accidentally contaminating calibration DB rows with simulated data and breaks clean separation in evaluation traces. |
| **ADR-03** | **Three-Stage Hybrid Physics-Informed + Calibrated Model** (EWMA Baseline + Subsystem ODE + EWMA $\alpha_{\text{dev}}$ + quantile bounds) | **A.** Cold-start LSTM/XGBoost<br>**B.** Full 2nd-order Thevenin / SPM PDEs<br>**C.** LLM replacing physics math | Cold-start user lacks weeks of labeled discharge curves (Li et al., 2018); Android hides cell OCV/RC curves (Wu et al., 2026); LLMs cannot predict physics drain alone. Approved `Stage 02+` AI Assistant operates strictly as an on-demand tool-calling layer *over* `bt-hybrid-v1.0` & telemetry tools (`ai-settings-implementation-prompts/00-shared-agent-context.md`). |
| **ADR-04** | **Two-Tier Safe Adaptation Boundary** (direct control strictly over BatteryTwin's own work; Settings Intent handoff for OS modes) | `WRITE_SECURE_SETTINGS`, root/ADB-in-app, `AccessibilityService` clicking, or claiming to kill/throttle other apps | Violates Android security boundaries, Play policies, and core architectural specifications §4 honesty rules. |
| **ADR-05** | **Local-Only SQLite + `Clear All Local Data` + No Dangerous Core Permissions** | Requiring `PACKAGE_USAGE_STATS` or cloud account at onboarding | `PACKAGE_USAGE_STATS` triggers Play Store restricted-permission review and user friction; offline local SQLite runs in Airplane Mode and maximizes privacy trust. |

---

## 8. Assumptions, Technical Risks & Open Questions

### Key Architectural Assumptions
1. At least one physical Android handset (`API 26+`, ideally Android 13–15) will be connected via USB/Wi-Fi ADB before implementation verification and timed drain evaluation.
2. Offline / proxy TLS certificates for `pub.dev` and `maven.google.com` on the development machine will either be resolved (`NODE_EXTRA_CA_CERTS` / Windows cert store / proxy bypass) or verified with `--offline` cached builds before committing to the Flutter+Kotlin build path.

### Architectural Risks & Mitigations
- **Risk A — Network TLS Handshake Failure Breaks Gradle/Pub Dependency Resolution (`flutter doctor` warning observed 2026-12-05):** *Mitigation:* Run an immediate empty-project `flutter build apk --debug` smoke check right after Gate B approval; if Maven Central/Google Maven TLS resolution blocks Gradle even with cached artifacts, evaluate fixing certificate trust or switching immediately to Option A (Native Kotlin + Compose using already-cached local SDK/Gradle distributions).
- **Risk B — Target Handset Returns `0` for `CURRENT_NOW` or `ENERGY_COUNTER`:** *Mitigation:* `CapabilityProber` runs first-class at boot and degrades cleanly to `CAPACITY` (`%`) + `CHARGE_COUNTER` (if supported) + timestamps, widening `UncertaintyEstimator` intervals automatically.
- **Risk C — OEM Background Killing (`WorkManager` Starvation):** *Mitigation:* Never assume `WorkManager` ran every 15 minutes; treat background collection as strictly best-effort and surface exact `FreshnessMetadata` on resume.

---

## 9. Gate B Architecture Approval Points

Per core architectural specifications §11, please review and approve **Gate A + Gate B** before proceeding to `03-TRD`, `04-workflows`, `05-data-model`, and [06-ui-ux-spec.md](./06-ui-ux-spec.md):

1. **Primary Architecture Pattern:** Approve the 4-layer Clean / Ports-and-Adapters runtime architecture (`Flutter UI/Notifiers -> Pure Dart Domain -> TelemetryPort / SafeActionPort / LifecyclePort -> Thin Kotlin Adapter + SQLite`) with symmetric `Live` vs. `Simulated` isolation.
2. **Primary Stack Choice (Confirm Option B vs. Fallback Option A):**
   - **Recommend Option B:** **Flutter (`3.44.6`, cached `flutter_riverpod` + `fl_chart` + `sqflite`) + Thin Custom Kotlin Adapter** (pending a 5-minute `flutter build apk --debug` TLS/offline smoke check once Gate B passes), **OR**
   - **Fallback Option A:** **Native Kotlin + Jetpack Compose** if you prefer single-language Android development or if network certificate issues block Flutter's Gradle dependencies.
3. **Zero-Server & Zero-Dangerous-Permission Core Boundary:** Confirm local-only SQLite storage, optional P1-only `PACKAGE_USAGE_STATS` / coarse location with 100% manual fallback, and zero backend/telemetry servers.
4. **Telemetry & Background Honesty Contracts:** Confirm all six `ProvenanceKind` labels, `Unavailable` capability fallbacks, `WorkManager >= 15 min` opportunistic bounds, and strict exclusion of silent OS Battery Saver toggling or cross-app killing.
5. **Outstanding Device / Portal Facts (Still `TBD—verify`):** Please confirm your target physical Android phone model/OS version and the exact December 6, 2026 portal cutoff timestamp from your `SNH'26` emails/dashboard.
