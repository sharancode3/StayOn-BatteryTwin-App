# Backend Decision, Privacy & Security Specification: Stay On: A BatteryTwin (`SNH-AD-03`)

**Document ID:** `BT-PRIV-09`  
**App Name & Tagline:** **Stay On** (*A BatteryTwin*) — Launcher: `Stay On`  
**Event & Track:** SpectoV National Hackathon 2026 (`SNH'26`) — Track 3: App Development (`SNH-AD-03`: *BatteryTwin: Predictive Battery Intelligence*)  
**Upstream Baselines:**, [01-PRD.md](./01-PRD.md) (`BT-PRD-01`), [02-system-architecture.md](./02-system-architecture.md) (`BT-ARCH-02`), [03-TRD.md](./03-TRD.md) (`BT-TRD-03`), [04-workflows.md](./04-workflows.md) (`BT-WF-04`), [05-data-model.md](./05-data-model.md) (`BT-DATA-05`)  
**Date Authored:** December 5, 2026 *(No cloud resources provisioned; no backend code written.)*

---

## 1. Intentional Backend Architecture Decision Record (`ADR-PRIV-01: No Backend`)

### 1.1 Evaluation of Cloud & Backend Components

| Proposed Infrastructure | PRD / Offline Fit | Data Sensitivity & Privacy Impact | Latency & Cost | Solo 1-Day Build Risk | Decision |
|---|---|---|---|---|---|
| **Remote Backend API / Sync DB** | Conflicts with offline Airplane-Mode NFR; calibration (`alpha_dev`) is device-specific (`Zhang 2010`: up to `62%` inter-phone variance). | **High risk:** Moving activity plans & drain logs off-device introduces server breach and routine-inference exposure. | Network RTT (`50–500 ms`) + cloud hosting cost vs `< 5 ms` local SQLite. | High ops/deployment overhead for zero forecast gain. | **REJECTED — Intentionally No Backend.** |
| **User Accounts & Authentication** | Zero multi-user sharing or cloud sync in core PRD. | Eliminates emails, passwords, tokens, and PII linkage completely. | Zero auth flow friction at first launch. | Unneeded credential UI & backend surface. | **REJECTED — No Accounts / Auth.** |
| **Third-Party Analytics / Crashlytics** | Diagnostics use bounded local non-PII ring buffer. | Eliminates third-party SDK telemetry leakage (`Ad-ID`, session patterns). | Zero background SDK wakeup battery tax. | Removes external SDK gradle/privacy clutter. | **REJECTED — No Remote Analytics.** |
| **AI / Battery Assistant Runtime (Shipped Stages 05–07)** | Core energy math (`bt-hybrid-v1.0`) remains strictly offline and deterministic; `Ask Stay On` operates via allowlisted typed tools (`AssistantToolRegistry`) over live telemetry/planner/settings state, enforces confirmation before writes/Settings handoffs, uses an ephemeral in-memory session cleared when closed, and keeps `PortBackedLocalAssistantModel` strictly offline with **zero bundled weights or network/tunnel endpoints** (falling back to `DeterministicRuleAssistantModel`). | Keeps raw SQLite telemetry & calibration strictly local; zero background prompts, cloud LLM APIs, or unsolicited export. | Core planner, forecast, assistant fallback & improve screens remain `< 5 ms` offline with zero network dependency. | Clear opt-in toggle, guardrail & offline fallback. | **100% OFFLINE LOCAL CORE + ALLOWLISTED TOOL ASSISTANT.** |

### 1.2 How Stay On (`A BatteryTwin`) Fulfills the SNH'26 App-Dev Submission Checklist Without a Backend
Per [Submission Format](https://snh.hiringspectov.com/submission/format/) (verified 2026-12-05), the required **App Development Track Checklist** is satisfied transparently:
- **App Title / Launcher Name:** `Stay On: A BatteryTwin` (Launcher icon label: `Stay On`; tagline: `A BatteryTwin`).
- **Platform:** Android-first mobile application (`minSdk 26`, `targetSdk 35`).
- **Framework:** Flutter (`3.44.6` / Dart `3.12.2`) + Thin Kotlin Native Adapter (or Kotlin/Compose fallback per Gate B).
- **Backend & APIs:** `None (Intentional local-first privacy architecture) — on-device Kotlin OS API Adapter (BatteryManager, PowerManager, ConnectivityManager, Settings Intents) + pure-Dart bt-hybrid-v1.0 engine`.
- **Database:** Local on-device SQLite (`batterytwin.db` via `sqflite`, 30-day rolling retention, atomic wipe).
- **Authentication:** `None — single-device local storage with zero user accounts or PII collection`.

---

## 2. Data-Flow & Trust-Boundary Diagram

```mermaid
flowchart LR
    subgraph OSZone["Trust Boundary 1: Android Hardware & OS APIs"]
        HW["BatteryManager / PowerManager\nConnectivityManager (No IMEI, No GPS)"]
    end

    subgraph AppSandbox["Trust Boundary 2: Offline APK Sandbox (/data/data/dev.batterytwin/)"]
        Kotlin["Kotlin Native Adapter\n• Strips sentinels -> Unavailable\n• Whitelists Settings Intents\n• Zero persistent logs"]
        Gate{"Source Gate:\nLIVE vs SIMULATED"}
        Model["Pure Dart Domain (bt-hybrid-v1.0)\n• Deterministic offline math (<5ms)\n• Zero cloud LLM calls"]
        DB[("batterytwin.db (SQLite)\nallowBackup=false\n30-day prune | 1-tap Clear All")]
        UI["Flutter UI\n• 6 Provenance Badges\n• Privacy & Evidence Controls"]
    end

    subgraph ExternalUser["Trust Boundary 3: Explicit User Handoffs"]
        Export["Android Share / SAF Export\n(Only on explicit tap; JSON/CSV)"]
        OSSet["Android Settings App\n(Manual user Battery Saver toggle)"]
    end

    subgraph BlockedCloud["Trust Boundary 4: Explicitly Blocked External Boundary"]
        Cloud["No Cloud Servers · No Accounts\nNo Remote Analytics SDKs · No Cloud AI\nNo Ad-ID / IMEI / Background GPS"]
    end

    HW -->|"Public OS reads only"| Kotlin
    Kotlin -->|"Sanitized DTOs"| Gate
    Gate -->|"LIVE_DEVICE"| Model
    Gate -->|"REPLAY_SCENARIO (Simulated)"| Model
    Model <-->|"Calibration blocked if Simulated"| DB
    Model --> UI
    UI -.->|"Explicit manual Export tap only"| Export
    UI -.->|"resolveActivity-checked Intent"| OSSet
    AppSandbox --x|"Zero network transmission\n(Works in Airplane Mode)"| BlockedCloud

    classDef os fill:#E3F5EC,stroke:#1E6F50,color:#111111
    classDef app fill:#EDE9FE,stroke:#6D28D9,color:#111111
    classDef ext fill:#FFF4DE,stroke:#9A6700,color:#111111
    classDef blk fill:#F1F5F9,stroke:#475569,color:#111111

    class HW,Kotlin os
    class Gate,Model,DB,UI app
    class Export,OSSet ext
    class Cloud blk
```

*Explanation:* Telemetry crosses from OS hardware into a strict validation/quarantine boundary inside Kotlin and Dart, persists exclusively inside the private app sandbox with backups disabled, leaves the device *only* upon explicit user Export taps, and maintains zero connections to cloud servers or analytics endpoints.

---

## 3. Lightweight Threat Model

| Threat Category | Attack / Failure Vector | Potential Impact | Concrete Mitigation in BatteryTwin |
|---|---|---|---|
| **1. Device Theft / Physical Access** | Unauthorized person opens unlocked phone or extracts storage. | Exposes past planned mission names/times (`missions`) and SOC history. | Zero cloud credentials, zero IMEI/GPS/app-inventory stored; `android:allowBackup="false"` prevents Google Drive extraction; 30-day retention cap; 1-tap `"Clear All Local Data"`. |
| **2. Local Data Exposure (Debug/Backup)** | Backup extraction (`adb backup`) or debug logs left active in release build. | Leakage of diagnostic buffers or SQLite snapshot timestamps. | Release manifest sets `allowBackup="false"`, `fullBackupContent="false"`, `debuggable="false"`, strips debug logs under R8, and disables cleartext HTTP traffic. |
| **3. Accidental Export** | User taps export/share without realizing what is included or sends Simulated data as measured. | Confusion between real phone traces and deterministic replays, or unintended sharing of custom mission titles. | Export requires deliberate manual tap + Share Sheet confirmation; exported JSON/CSV stamps `is_simulated` & `provenance` explicitly on every record and omits device hardware serials. |
| **4. Permission Overreach** | App requests unnecessary permissions (`USAGE_STATS`, `LOCATION`, `WRITE_SETTINGS`, `ACCESSIBILITY`). | Play Store policy rejection, user distrust, false assumptions of system control. | Core P0 APK declares **only `ACCESS_NETWORK_STATE`** (+ optional `RECEIVE_BOOT_COMPLETED` if periodic check-in used); `UsageStats`, `Location`, `Notifications`, `WRITE_SETTINGS`, and `Accessibility` excluded from P0. |
| **5. Third-Party SDK Collection** | Bundling telemetry, crash, ad, or charting SDKs that phone home. | Silent behavioral tracking in background. | Audit `pubspec.yaml` and `build.gradle`: zero analytics/ad/network SDKs (`flutter_riverpod`, `fl_chart`, `sqflite`, `path_provider`, `shared_preferences`, `intl`, `equatable` operate offline without telemetry beacons). |
| **6. Model Prompt / Data Leakage** | Sending battery schedules to remote LLMs or shipping unverified model weights. | External leakage of daily routines & wasted RAM/battery. | Zero cloud AI APIs; deterministic physics-informed engine (`bt-hybrid-v1.0`) executes strictly offline in Dart (`< 5 ms`). |
| **7. Misleading Battery Claims** | UI implies BatteryTwin toggles System Saver, reads per-app Wh, or predicts exact savings `%`. | Loss of technical credibility / hackathon rubric penalty (or disqualification for fabricated claims). | Mandatory 6 `ProvenanceKind` labels, explicit `"Unavailable"` sentinel handling, `"Stay On Saver affects this app only"` copy, and strict measured vs simulated trace separation. |

---

## 4. Privacy Principles, Data Lifecycle, Permissions & Copy Rules

### 4.1 Nine Core Privacy Principles
1. **Data Minimization:** Store only whole-device battery/thermal scalars (`soc_pct`, `voltage_mv`, `temperature_c`, `charge_counter_uah`, `current_now_ua`, `network_transport`), coarse `device_capabilities`, `alpha_dev`, and user-entered missions.
2. **Local-First Offline Operation:** 100% of features function with Wi-Fi and Cellular disabled (Airplane Mode).
3. **Opt-In Only Beyond Core:** No location, Usage Access, or notification prompts block first launch or core mission planning.
4. **No Raw Location History:** Never request `ACCESS_FINE_LOCATION` / `ACCESS_BACKGROUND_LOCATION` or store coordinates/cell IDs.
5. **No Installed-App Inventory by Default:** Never declare `QUERY_ALL_PACKAGES` or log running third-party apps.
6. **Zero Account / Identity Tracking:** Zero logins, IMEI, hardware serials, `ANDROID_ID`, or `AD_ID`.
7. **Bounded Retention:** Raw `battery_samples` older than `30 days` auto-prune on startup (`< 5 MB` DB ceiling).
8. **1-Tap Atomic Erasure (`"Clear All Local Data"`):** Truncates all SQLite tables, resets `alpha_dev = 1.0`, `N_cal = 0`, wipes `shared_preferences`, and clears memory ring buffer cleanly.
9. **Honest Onboarding & Settings Disclosure:** Concise in-app Privacy notice explains local storage, zero-cloud guarantee, and optional permissions clearly.

### 4.2 Data Lifecycle Summary
`Capture (Foreground / Optional >=15m Check-In)` -> `Sanitize & Provenance-Tag (Sentinels -> NULL; Replay isolated)` -> `Persist Locally (batterytwin.db, allowBackup=false)` -> `Use Synchronously (<5ms Forecast / Clean-Window alpha_dev)` -> `Auto-Prune (>30d Samples)` or `User-Triggered Export / Atomic Clear-All`.

### 4.3 Permission Rationale & Denial Fallback Table

| Permission | Declared in P0? | Exact Rationale | User Denial / Unavailable Fallback |
|---|---|---|---|
| **`ACCESS_NETWORK_STATE`** | **Yes (Install-time Normal)** | Distinguishes `Wi-Fi` vs `Cellular` vs `None` without fine location. | Defaults transport badge to `Unavailable`; user picks signal assumption in Mission Planner. |
| **`RECEIVE_BOOT_COMPLETED`** | **Optional** *(only if `JobScheduler` check-in persisted)* | Re-schedules `>= 15m` opportunistic check-in after reboot. | Re-registers on next app open; interval marked `Stale` (`REBOOT_BREAK`). |
| **`POST_NOTIFICATIONS`** | **Optional (Opt-In Alerts on API 33+)** | Contextual prompt only when user enables a battery, reserve-risk, or temperature alert in Settings (`never` on launch). | In-app alert banners, rule evaluations, and notifications-off status continue working seamlessly. |
| **`PACKAGE_USAGE_STATS`** | **No (Excluded)** | Excluded to prevent Play Store restricted-permission review & app-inventory exposure. | 100% manual, multi-app assistant, & preset mission entry. |
| **`ACCESS_*_LOCATION` / `WRITE_SETTINGS` / `IGNORE_BATTERY_OPTIMIZATIONS` / `QUERY_ALL_PACKAGES` / `BIND_ACCESSIBILITY_SERVICE`** | **No (Excluded)** | Unnecessary for Mission Twin; `WRITE_SETTINGS` cannot toggle System Battery Saver; Accessibility/exemptions/package inventories violate trust/Play guidelines. | Uses user-entered GPS task flags, confirmed `ACTION_BATTERY_SAVER_SETTINGS` / OS handoffs, and `Stay On Saver` self-throttling. |

### 4.4 Privacy Copy Guidelines (Do / Don't)
- **Do say:** *"Stay On (A BatteryTwin) keeps your battery samples and mission plans only on this phone (`batterytwin.db`). Nothing is sent to any server, and you can export or erase all history anytime."*
- **Don't say:** *"Stay On monitors all your apps 24/7 in the background"* or *"Cloud AI optimizes your phone automatically."*

---

## 5. Research Data-Minimization Audit

All papers below were audited for what personal/telemetry signals they actually collected vs. what BatteryTwin rejects (`2026-12-05`):

| Paper & Access Level | Collection Method & Signals Collected | Privacy Limitation / Consent Context | Concrete Data-Minimization Decision for BatteryTwin |
|---|---|---|---|
| **Matalonga et al. (2019) (*GreenHub Farmer*) & Pereira et al. (2021) (*GreenHub*)** — *Full Text (Local PDFs)* | `BatteryHub` uploaded snapshots over HTTP using a random UUID (`location`, `IMEI`, phone number omitted), **plus the full list of running applications** (`749M+` process rows) to a central MariaDB server (`36k–87k+` devices). | Central crowdsourced ingestion & running-app enumeration trigger Android 11+ package-visibility / Play Store limits and correlate device usage patterns. | **Adopts:** Zero IMEI/location/phone numbers. **Rejects:** Running-app enumeration and central HTTP upload server; keeps SQLite 100% local. |
| **Li, Liu & Mei (2018) (*Sherlock*)** — *Full Text (Local PDF)* | Background collector sampled **553 data fields** at `5s–1m` across `51` volunteers over `21` months; hashed SSIDs, cell-tower IDs, MACs, phone numbers in SMS/call logs, and used K-Means geolocation clusters. | Research-study consent (`51` volunteers); even hashed SMS/call/location traces create severe re-identification and surveillance risk for a consumer app. | **Rejects:** All communication metadata, SSIDs, MACs, geolocation clusters, and sub-minute background polling. Collects zero behavioral surveillance. |
| **Chon et al. (2014)** — ***Abstract / Summary Only (`E4`, Paywall)*** | Indexed summary reports `4-week` passive tracking of **cell-tower ID sequences** for Markov mobility prediction. | Full text paywalled; cannot inspect participant consent or de-identification safeguards; cell-tower sequences trace user movement continuously. | **Rejects:** Passive cell-tower mobility history. Explicit user-entered mission segments replace background location inference. |
| **Oliner et al. (2013) (*Carat*)** — *Full Text (Local PDF)* | Stock-device app collected battery level, plug state, **names of running processes**, memory pages, model/OS, and Carat client ID; uploaded via Thrift/TCP in foreground under EULA (`409k+` diagnosed). | Required centralized running-process sharing to perform cohort hog/bug splits; single-device logs cannot replicate Carat's cohort trees locally. | **Rejects:** Process lists & centralized Thrift upload. Uses whole-device local calibration ($\alpha_{\text{dev}}$) + confident UI ranges (`Carat` lesson) offline. |
| **Yoon et al. (2012) (*AppScope*) & Pathak et al. (2012) (*Eprof*)** — *Full Text (Online PDFs)* | Kernel `kprobes`/Binder syscall monitoring (*AppScope*) and OS framework/binary call-stack tracing (*Eprof*) in controlled developer lab/Monsoon tests. | Developer/research instrumentation tools, not consumer cloud telemetry architectures; require kernel/ROM privileges unavailable in Play Store apps. | **Confirms:** Consumer apps neither can nor should run system-wide syscall/process profilers; validates local whole-device boundary. |

---

## 6. Future Post-Hackathon Service Boundary *(Out of Scope for SNH'26)*

If a future (`P2`) opt-in anonymized cohort benchmark were ever built after the hackathon:
- **Explicit Consent:** Default **OFF**; separate opt-in screen explaining exact anonymized summary payload (`coarse_device_key`, binned `alpha_dev`, zero mission text/timestamps).
- **Protection & Retention:** TLS 1.3 pinned transport; encrypted-at-rest database with `90-day` rolling expiry and one-tap server-side deletion token; hosted in privacy-compliant region (e.g., India `ap-south-1` / EU).
- **Outage & Cost:** App degrades cleanly to 100% local mode whenever offline; budgeted behind rate-limited serverless endpoints with zero ad monetization.

---

## 7. AI / Model Provenance & SNH'26 Hackathon Disclosure Readiness

- **Model Packaging & Licensing:** Core energy intelligence is **`bt-hybrid-v1.0`**, a transparent physics-informed workload integrator + EWMA residual scalar + Stage 08 LORO personalization validator written in pure Dart (`0` bundled neural network weights; core forecasting and `Ask Stay On` deterministic tool-calling run strictly offline with zero cloud APIs or external LLM weights bundled; optional local `.litertlm` port reports `NOT_INSTALLED` / `UNSUPPORTED` safely). Open-source dependencies (`Flutter` BSD-3, `flutter_riverpod` MIT, `go_router` BSD-3, `fl_chart` MIT, `sqflite` MIT, `path_provider` BSD-3, `shared_preferences` BSD-3, `equatable` MIT) carry permissive licenses compatible with open hackathon submission.
- **Submission Disclosure Alignment:** Per [SNH'26 Rules](https://snh.hiringspectov.com/rules/) (verified 2026-12-05), the participant must disclose (1) all listed open-source libraries, (2) cited academic papers (`#1–29` in `08-research-model-evaluation.md`), and (3) any AI coding/planning assistant used, while ensuring every measurement, evaluation run, and UI claim is genuinely reproduced and understood by the author.
