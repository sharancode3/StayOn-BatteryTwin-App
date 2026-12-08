# Technical Requirements Document (TRD): Stay On: A BatteryTwin (`SNH-AD-03`)

**Document ID:** `BT-TRD-03`  
**App Name & Tagline:** **Stay On** (*A BatteryTwin*) — Launcher: `Stay On`  
**Event & Track:** SpectoV National Hackathon 2026 (`SNH'26`) — Track 3: App Development (`SNH-AD-03`: *BatteryTwin: Predictive Battery Intelligence*)  
**Upstream Baselines:**, [01-PRD.md](./01-PRD.md) (`BT-PRD-01`), [02-system-architecture.md](./02-system-architecture.md) (`BT-ARCH-02`)  
**Platform Capabilities Reference:** Grounded directly in [07-platform-capabilities.md](./07-platform-capabilities.md) §6, and live official Android/Apple developer documentation verified **December 5, 2026**.  
**Status:** Draft Technical Contract (Source code creation explicitly prohibited until documentation audit completes.)

---

## 1. Stack Selection & Verified Local Toolchain Audit

### 1.1 Flutter + Thin Kotlin Adapter vs. Native Kotlin / Jetpack Compose

| Evaluation Axis | Option B (Recommended): **Flutter Android-First + Thin Kotlin `MethodChannel`/`EventChannel` Adapter** | Option A (Fallback): **Native Kotlin + Jetpack Compose** |
|---|---|---|
| **Local Toolchain Verified (2026-12-05)** | **Verified installed:** Flutter `3.44.6` (stable), Dart `3.12.2`, DevTools `2.57.0`, OpenJDK `21.0.12.1`, `adb.exe`, Android SDKs `android-30`–`android-36`, Build-Tools `34.0.0`–`36.1.0`, NDK `26.1.10909125` / `28.2.13676358`. **Pre-cached in `%LOCALAPPDATA%\Pub\Cache`:** `flutter_riverpod` (`2.6.1`, `3.3.2`), `fl_chart` (`0.68.0`, `1.2.0`), `sqflite` (`2.4.3`), `path_provider` (`2.1.6`), `shared_preferences` (`2.5.5`), `go_router` (`14.8.1`, `17.3.0`), `intl` (`0.20.3`), `equatable` (`2.1.0`), `flutter_lints` (`6.0.0`). **Not cached:** `battery_plus`, `workmanager`. | **Verified installed:** OpenJDK `21.0.12.1`, Android SDK `android-30`–`android-36`, Build-Tools `34.0.0`–`36.1.0`, Gradle `8.9`–`9.6.0` distributions, partial `androidx.*` artifacts (`activity`, `core`, `lifecycle`, `datastore`). Compose BOM & `androidx.room` were **not** verified in `.gradle` cache. |
| **Build Verification Status** | **Not yet compiled.** Because source code creation is prohibited in the planning phase, no APK smoke build has been run. **Critical warning:** `flutter doctor` reported TLS certificate handshake errors reaching `pub.dev`, `maven.google.com`, and `github.com` (`SEC_E_UNTRUSTED_ROOT`). **Do not assume the Gradle/APK build succeeds** until an initial smoke build runs in offline mode or after fixing proxy/root certs. | **Not yet compiled.** Same Gradle/Maven TLS network risk applies when fetching Compose / Room dependencies. |
| **Telemetry & OS API Fidelity** | **Full native Android fidelity** *because* BatteryTwin bypasses `battery_plus` and implements a custom ~300-LOC Kotlin adapter calling `BatteryManager`, `PowerManager`, `ConnectivityManager`, and `Settings` directly. | **Full native Android fidelity** directly in Kotlin with zero channel serialization. |
| **Domain Testability** | Pure Dart math (`lib/domain/`) executes via `dart test` on Windows in `< 1 s` without Android emulator overhead. | Pure Kotlin unit tests (`./gradlew testDebugUnitTest`) execute on JVM in a few seconds once Gradle builds. |
| **UI & Visual Spec Alignment** | Matches Flutter custom canvas / `fl_chart` styling noted in with fast hot-reload iteration. | Achievable via Compose `Canvas`, higher boilerplate for custom fan-band charts if unfamiliar. |
| **Decision Condition** | **Use Option B** *provided* the Hour-0 `flutter build apk --debug` smoke check resolves Gradle offline/TLS cleanly on the target device. | **Switch to Option A immediately** at Hour-0 if Flutter's Gradle plugin resolution fails offline/proxy checks or if the participant develops faster in Kotlin/Compose. |

---

## 2. Selected Technology Stack & Alternatives

| Subsystem | Selected Component (Primary) | Version / Source Status (2026-12-05) | Purpose | Rejected / Fallback Alternatives |
|---|---|---|---|---|
| **UI Toolkit & Design System** | **Flutter Material 3 (`useMaterial3: true`) + Custom Theme Tokens** | Bundled with Flutter `3.44.6` | Warm cream canvas, dark ink outlines/typography, violet primary, semantic mint/amber/coral pills, 1 isometric hero asset (). | Raw `Cupertino` widgets (iOS look mismatches Android target); Jetpack Compose (Option A fallback). |
| **State Management** | **`flutter_riverpod`** | `2.6.1` (cached; `3.3.2` also cached; prefer `2.6.1` unless `3.x` migration needed) | Compile-safe `StateNotifier` / `AsyncNotifier` providers cleanly isolating `TelemetryPort` (Live vs. Replay) from UI widgets. | `provider` (`6.1.5+1` cached — viable simpler fallback); `BLoC` (unnecessary boilerplate; not cached). |
| **Navigation** | **`go_router`** (or 4-tab `NavigationBar` + modal sheets) | `14.8.1` / `17.3.0` (cached) | Declarative shell navigation across the core Mission Twin views plus Settings/Evidence deep routes. | Raw `Navigator 1.0` named routes (viable fallback with zero extra package). |
| **Native Telemetry Adapter & Interop** | **Custom Kotlin `BatteryTwinPlatformPlugin`** (`MethodChannel` + `EventChannel`) | Android SDK API 26–36 (`minSdk 26`, `targetSdk 35`) | Direct access to `BatteryManager`, `PowerManager`, `ConnectivityManager`, `Settings` Intents, and own-app cadence/location hooks. | `battery_plus` (rejected: exposes only `%` and charging state, hiding current, charge/energy counters, voltage, temp, thermal status). |
| **Local SQL Storage** | **`sqflite` + `path_provider`** | `sqflite: 2.4.3`, `path_provider: 2.1.6` (both cached) | Normalized 7-table schema (`device_capabilities`, `battery_samples`, `calibration_profiles`, `missions`, `mission_segments`, `forecast_runs`, `recommendation_decisions`); supports SQL window queries and atomic wipe. | `shared_preferences` alone (unsafe for time-series windows); `drift` (needs codegen/build_runner not cached). |
| **Preferences / Flags** | **`shared_preferences`** | `2.5.5` (cached) | Persists `Stay On Saver` toggle, active telemetry source (`Live`/`Replay`), onboarding acknowledgment, and optional P1 consent flags. | `EncryptedSharedPreferences` (extra `security-crypto` Gradle dependency unneeded since zero PII/secrets are stored). |
| **Charting** | **`fl_chart`** (+ minimal custom `CustomPainter` fan fill if needed) | `0.68.0` / `1.2.0` (cached) | Dual trajectory chart (Conventional Baseline vs. Twin `Low/Base/High` range + dashed Reserve line) and subsystem attribution bars. | `charts_flutter` (discontinued); Syncfusion (commercial license risk). |
| **Date/Time & Serialization** | **`intl` + `dart:convert` + `equatable`** | `intl: 0.20.2`/`0.20.3`, `equatable: 2.1.0` (cached) | Wall-clock deadline formatting (`next_charge_time`), immutable domain models, deterministic JSON replay parsing, CSV/JSON Evidence export. | `freezed` / `json_serializable` codegen (avoids `build_runner` friction in 1-day sprint). |
| **Background Scheduling** *(Opportunistic Only)* | **Native Android `JobScheduler` (`>= 15 min`)** primary in offline setup, or **`androidx.work:work-runtime-ktx`** if Maven resolves | `JobScheduler` built into Android SDK API 21+ (`0` extra deps); `androidx.work` **not** in local `.gradle` cache | Strictly opportunistic (`>= 15 min`, Doze-deferrable) unplugged snapshot check-ins; pauses/marks stale when deferred. | Flutter `workmanager` pub plugin (not cached; adds isolate startup overhead); permanent Foreground Service (rejected: violates Low Self-Overhead NFR). |
| **Testing & Linting** | **`flutter_test` + `dart test` + `sqflite_common_ffi` (`sqflite_common` cached) + `flutter_lints`** | `flutter_lints: 6.0.0`, `sqflite_common: 2.5.11` (cached) | Fast offline verification of forecast math, sentinel sanitization, calibration gating, and SQLite repository invariants. | Pure instrumentation-only testing (slow without physical handset). |

---

## 3. Platform Targets, Capability Negotiation & Emulator vs. Device Rules

### 3.1 SDK Targets & Version Rationale

- **`minSdk = 26` (Android 8.0 Oreo):** Verified rationale per official Android docs (`2026-12-05`):
  - [Android `BatteryManager`](https://developer.android.com/reference/android/os/BatteryManager) introduced `BATTERY_PROPERTY_STATUS` in **API 26**, while `BATTERY_PROPERTY_CAPACITY`, `CHARGE_COUNTER`, `CURRENT_NOW`, `CURRENT_AVERAGE`, and `ENERGY_COUNTER` exist since API 21, and [`Settings.ACTION_BATTERY_SAVER_SETTINGS`](https://developer.android.com/reference/android/provider/Settings#ACTION_BATTERY_SAVER_SETTINGS) exists since **API 22**.
  - Notification channels (needed only if optional P1 check-in is used) became mandatory in API 26.
  - Runtime gating handles newer features gracefully: `PowerManager.getCurrentThermalStatus()` is gated on `Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q` (**API 29**), falling back to `EXTRA_TEMPERATURE` on API 26–28; `POST_NOTIFICATIONS` is gated on **API 33+**; and `BatteryManager.EXTRA_CYCLE_COUNT` is gated on **API 34+** (Android 14).
- **`compileSdk = 35` / `targetSdk = 35` (Android 15):** Matches Google Play's current `targetSdk >= 35` baseline and verified installed SDK `android-35` (`android-36` is also installed locally). Enforces Android 14/15 foreground-service type declarations, `6-hour` FGS limits where applicable, and background-start restrictions by design.

### 3.2 Capability Negotiation & Unsupported Metric Rules

Every physical phone exposes a different subset of hardware fuel-gauge registers (Groza et al., 2024; Pereira et al., 2021). At startup and on resume, `CapabilityProber` runs a read probe and sets `DeviceCapabilityProfile`:

- **Sentinel Sanitization Rule:** On Android, unsupported `BatteryManager` properties frequently return `0`, `Int.MIN_VALUE` (`-2147483648`), or `Long.MIN_VALUE` (`-9223372036854775808`). The Kotlin adapter **never** forwards raw `0` or `MIN_VALUE` sentinels as real physical measurements for `CHARGE_COUNTER`, `ENERGY_COUNTER`, `CURRENT_NOW`, `CURRENT_AVERAGE`, `EXTRA_VOLTAGE` ($\le 0$), or `EXTRA_CYCLE_COUNT` ($\le 0$). Instead, it emits `value = null` with `provenance = ProvenanceKind.unavailable`.
- **Current Sign Auto-Calibration:** While Android docs define negative `CURRENT_NOW` as discharging on standard HALs, vendor HALs sometimes invert signs (e.g., positive while discharging). When `ACTION_BATTERY_CHANGED` reports `EXTRA_PLUGGED == 0` (unplugged) and `|currentNow| > 10_000` $\mu\text{A}$ (`10 mA`), `CapabilityProber` observes the sign once to tag `currentSignConvention` (`NEGATIVE_IS_DISCHARGE`, `POSITIVE_IS_DISCHARGE`, or `UNKNOWN`). If `|currentNow|` fluctuates near `0` or contradicts plug state, the adapter suppresses derived instant Watts (`Unavailable`) rather than inverting signs blindly.
- **Zero-Fallback Guarantee:** The entire Mission Twin forecast engine must run cleanly when **only** `BATTERY_PROPERTY_CAPACITY` (`%`), `EXTRA_PLUGGED`, and monotonic/wall timestamps are available.

### 3.3 Emulator vs. Physical Device Differences

| Signal / Behavior | Android Emulator (`AVD`) | Physical Android Handset | Required Guardrail |
|---|---|---|---|
| **SOC & Drain Rate** | Static `100%` or manual slider steps; no realistic electrothermal drain curve. | Real chemical discharge; `1%` integer steps on `CAPACITY`; finer `uAh` steps if `CHARGE_COUNTER` exposed. | Demo/validation metrics recorded on an emulator **must** run under `ReplayTelemetryAdapter` (`Simulated`) or be labeled `"Emulator Synthetic"`; timed phone validation runs (`01-PRD.md` §9.1) require a physical device over Wi-Fi ADB (USB unplugged). |
| **`CURRENT_NOW` / `ENERGY_COUNTER`** | Often hardcoded constant or `0` / `MIN_VALUE`. | Hardware fuel-gauge dependent (frequently `0`/`MIN_VALUE` for `ENERGY_COUNTER`; higher support for `CHARGE_COUNTER`). | Verify physical device properties in Hour 1 via live capability card. |
| **Temperature & Thermal Status** | Fixed nominal (`0.0 °C` or `25.0 °C`, `THERMAL_STATUS_NONE`). | Real thermistor rise under camera/5G/GPS; throttles at `MODERATE`/`SEVERE`. | If `tempC <= -40 || tempC >= 85 || (isEmulator && tempC == 0.0)`, map to `Unavailable`. |

---

## 4. API & Data Contracts Across Layers

### 4.1 Universal Envelope Types (Dart Domain Contracts)

```text
enum ProvenanceKind {
  measuredOsApi,   // "Measured (OS API)"
  observedProxy,   // "Observed Proxy" (optional P1 usage/screen proxy, never Wh)
  userEntered,     // "User-Entered"
  modelEstimate,   // "Model Estimate" (Baseline, Twin forecast, alpha_dev, cues)
  simulated,       // "Simulated" (Replay scenarios & What-If counterfactuals)
  unavailable      // "Unavailable" (OEM omitted, sentinel 0/MIN_VALUE, stale/suppressed)
}

enum FreshnessState { fresh, aging, stale } // <=5m, 5..30m, >30m or reboot/plug-cycle break
enum ConfidenceBand { high, medium, low, uncalibrated }
enum RiskBand { comfortable, tightMargin, atRisk, unlikely }
```

**`ProvenancedValue<T>` Contract:**
- `value: T?` (`null` strictly when `provenance == unavailable`)
- `unit: String` (explicit: `"%"`, `"mV"`, `"C"`, `"uA"`, `"uAh"`, `"nWh"`, `"%/h"`, `"mW"`, `"ms"`, `"enum"`)
- `provenance: ProvenanceKind`
- `confidence: ConfidenceBand`
- `sampledAtEpochMs: int`
- `freshness: FreshnessState`
- `unavailableReason: String?` (e.g., `"OEM returned MIN_VALUE"`, `"Requires Android 10+ (API 29)"`, `"Charging / <2 unplugged samples"`)

### 4.2 Telemetry Snapshot DTO (`Native -> Domain -> Repository`)

| Field | Dart Type & Nullability | Unit / Enum Values | Provenance Allowed | Unsupported Sentinel Handling (Kotlin -> Dart) |
|---|---|---|---|---|
| `snapshotId` | `String` (UUIDv4) | UUID | System metadata | Generated in domain/adapter (no device ID). |
| `sourceType` | `TelemetrySource` | `LIVE_DEVICE` \| `REPLAY_SCENARIO` | System metadata | Hardcoded; `REPLAY_SCENARIO` forces `simulated` everywhere downstream. |
| `capturedAtEpochMs` | `int` (non-null) | UTC epoch `ms` | `measuredOsApi` / `simulated` | Paired with `elapsedRealtimeMs` monotonic clock to detect wall-clock jumps. |
| `socPct` | `ProvenancedValue<int>` | `%` (`0..100`) | `measuredOsApi` / `simulated` / `unavailable` | If `CAPACITY < 0 \|\| CAPACITY > 100`, compute from `EXTRA_LEVEL * 100 / EXTRA_SCALE`; else `unavailable`. |
| `chargeState` | `ProvenancedValue<ChargeState>` | `charging` \| `discharging` \| `full` \| `notCharging` \| `unknown` | `measuredOsApi` / `simulated` | Mapped from `ACTION_BATTERY_CHANGED` `EXTRA_STATUS` + `BATTERY_PROPERTY_STATUS` (API 26+). |
| `plugSource` | `ProvenancedValue<PlugSource>` | `unplugged` \| `ac` \| `usb` \| `wireless` \| `unknown` | `measuredOsApi` / `simulated` | From `EXTRA_PLUGGED` (`0` = `unplugged`). |
| `voltageMv` | `ProvenancedValue<int>` | `mV` | `measuredOsApi` / `simulated` / `unavailable` | `EXTRA_VOLTAGE <= 0` -> `null` (`unavailable`). Note: some legacy OEMs report volts (`<100`); normalize `<100` carefully or mark `unavailable` if ambiguous (`2000..5500 mV` valid). |
| `temperatureC` | `ProvenancedValue<double>` | `°C` | `measuredOsApi` / `simulated` / `unavailable` | `EXTRA_TEMPERATURE / 10.0`; outside `[-20, 80]` or missing -> `unavailable`. |
| `chargeCounterUah` | `ProvenancedValue<int>` | `uAh` | `measuredOsApi` / `simulated` / `unavailable` | `<= 0` or `Int.MIN_VALUE` -> `null` (`unavailable`). |
| `currentNowUa` | `ProvenancedValue<int>` | `uA` (signed) | `measuredOsApi` / `simulated` / `unavailable` | `0` across repeat reads or `Int.MIN_VALUE` -> `null` (`unavailable`). |
| `currentAvgUa` | `ProvenancedValue<int>` | `uA` (signed) | `measuredOsApi` / `simulated` / `unavailable` | `0` or `Int.MIN_VALUE` -> `null` (`unavailable`). |
| `energyCounterNwh` | `ProvenancedValue<int>` | `nWh` | `measuredOsApi` / `simulated` / `unavailable` | `<= 0` or `Long.MIN_VALUE` -> `null` (`unavailable`). |
| `thermalSeverity` | `ProvenancedValue<ThermalSeverity>` | `none`\|`light`\|`moderate`\|`severe`\|`critical`\|`unavailable` | `measuredOsApi` / `simulated` / `unavailable` | Requires API 29+; on API 26–28 -> `unavailable` (`"Thermal API requires Android 10+"`). |
| `batteryHealthCat` | `ProvenancedValue<HealthCategory>` | `good`\|`overheat`\|`dead`\|`overVoltage`\|`cold`\|`unknown` | `measuredOsApi` / `unavailable` | Never converts categorical health to a synthetic SOH `%`. |
| `cycleCount` | `ProvenancedValue<int>` | `cycles` | `measuredOsApi` / `unavailable` | Android 14+ (`EXTRA_CYCLE_COUNT`); `< 0` -> `unavailable`. |
| `isOsPowerSaveMode` | `ProvenancedValue<bool>` | `bool` | `measuredOsApi` / `simulated` | `PowerManager.isPowerSaveMode`. |
| `networkTransport` | `ProvenancedValue<NetTransport>` | `wifi` \| `cellular` \| `none` \| `other` | `measuredOsApi` / `simulated` / `unavailable` | Requires `ACCESS_NETWORK_STATE`; returns `unavailable` if capability probe fails. |

### 4.3 Native Bridge Error Envelope

All `MethodChannel` calls return either the typed Map payload or a structured `PlatformException(code, message, details)`:
- `UNSUPPORTED_API_VERSION`: Called an API unavailable on device SDK (triggers automatic domain fallback, non-fatal).
- `INTENT_NOT_RESOLVED`: `Settings.ACTION_*` has no matching Settings handler on this OEM ROM (UI renders manual navigation instructions).
- `PERMISSION_DENIED_OPTIONAL`: User declined optional P1 `PACKAGE_USAGE_STATS` or `POST_NOTIFICATIONS` (core loop continues unaffected).
- `INVALID_CHANNEL_ARGUMENT`: Caller supplied un-whitelisted target or out-of-range interval (`JobScheduler`/`WorkManager` `< 15 min` blocked natively).

---

## 5. Telemetry Acquisition Contracts & Diagrams

### 5.1 Required Telemetry Capability & Fallback Diagram

```mermaid
flowchart TD
    Probe["Launch / Resume: CapabilityProber.run()"] --> Q_SOC{"CAPACITY 0..100 or\nACTION_BATTERY_CHANGED valid?"}
    Q_SOC -->|Yes| SOC_OK["Measured (OS API): SOC %, Voltage, Temp, Health Category"]
    Q_SOC -->|No| SOC_FAIL["Unavailable: Missing battery intent"]

    SOC_OK --> Q_CHG{"CHARGE_COUNTER > 0\nand != MIN_VALUE?"}
    Q_CHG -->|Yes| CHG_OK["High-res delta mode enabled\n(uAh deltas track sub-1% drain)"]
    Q_CHG -->|No| CHG_FALLBACK["Unavailable: Use CAPACITY 1% steps\n+ widen min calibration window dt >= 15m"]

    SOC_OK --> Q_CUR{"CURRENT_NOW != 0\nand != MIN_VALUE?"}
    Q_CUR -->|Yes| CUR_OK["Sign-verified live mA / mW readout\n(Smoothed 3-sample median)"]
    Q_CUR -->|No| CUR_FALLBACK["Unavailable: Suppress instant W;\nshow window-averaged rate only when valid"]

    SOC_OK --> Q_ENG{"ENERGY_COUNTER > 0\nand != MIN_VALUE?"}
    Q_ENG -->|Yes| ENG_OK["Measured (OS API): nWh remaining"]
    Q_ENG -->|No| ENG_FALLBACK["Unavailable: OEM omits power chip\n(Expect null on most Android phones)"]

    SOC_OK --> Q_THM{"SDK >= 29 (Android 10+)\ngetCurrentThermalStatus()?"}
    Q_THM -->|Yes| THM_OK["Measured (OS API): THERMAL_STATUS_*"]
    Q_THM -->|No| THM_FALLBACK["Unavailable Thermal Status;\nUse EXTRA_TEMPERATURE (>38 C) proxy cue"]

    classDef ok fill:#E3F5EC,stroke:#1E6F50,color:#111111
    classDef fallback fill:#FFF4DE,stroke:#9A6700,color:#111111
    classDef err fill:#FCE7F3,stroke:#9D174D,color:#111111

    class SOC_OK,CHG_OK,CUR_OK,ENG_OK,THM_OK ok
    class CHG_FALLBACK,CUR_FALLBACK,ENG_FALLBACK,THM_FALLBACK fallback
    class SOC_FAIL err
```

*Explanation & Provenance Note:* Each hardware probe independently determines `Measured (OS API)` (green) vs. degraded `Unavailable` fallback (amber) without blocking the app.

### 5.2 Native Bridge Contract Sequence Diagram

```mermaid
sequenceDiagram
    autonumber
    participant UI as Flutter Riverpod Notifier
    participant Port as TelemetryPort / SafeActionPort
    participant Chan as MethodChannel / EventChannel
    participant K as Kotlin BatteryTwinPlugin
    participant OS as Android BatteryManager / PowerManager / Settings

    UI->>Port: initializeSession()
    Port->>Chan: invokeMethod("probeCapabilities")
    Chan->>K: handleProbeCapabilities()
    K->>OS: Query PROPERTY_CAPACITY, CHARGE_COUNTER, CURRENT_NOW, ENERGY_COUNTER, SDK_INT
    OS-->>K: Raw Int/Long values (may contain 0 or MIN_VALUE sentinels)
    K->>K: Sanitize sentinels -> null + capability booleans + verify current sign vs EXTRA_PLUGGED
    K-->>Chan: DeviceCapabilityProfile Map (zero PII/IMEI/Serial)
    Chan-->>Port: Typed DeviceCapabilityProfile

    Note over UI,OS: Foreground Live Updates (Active UI only; unregisters in onPause!)
    UI->>Port: listenLiveChanges()
    Port->>Chan: EventChannel.receiveBroadcastStream()
    Chan->>K: registerReceiver(ACTION_BATTERY_CHANGED, ACTION_POWER_SAVE_MODE_CHANGED)
    OS-->>K: Sticky & live OS Intent broadcasts
    K-->>Chan: Sanitized TelemetrySnapshot Map
    Chan-->>UI: Emit Provenanced TelemetrySnapshot

    Note over UI,OS: Tier-2 User-Approved OS Settings Handoff
    UI->>Port: requestOpenSettings("BATTERY_SAVER")
    Port->>Chan: invokeMethod("openSettingsScreen", {"target": "BATTERY_SAVER"})
    Chan->>K: Validate enum -> PackageManager.resolveActivity(ACTION_BATTERY_SAVER_SETTINGS)
    alt Activity resolves cleanly
        K->>OS: startActivity(Intent(ACTION_BATTERY_SAVER_SETTINGS))
        K-->>Chan: {"status": "SETTINGS_OPENED"}
    else OEM removed/blocks action
        K-->>Chan: {"status": "INTENT_NOT_RESOLVED", "fallback": "Open Settings -> Battery -> Battery Saver"}
    end
    Chan-->>UI: ActionExecutionResult
```

*Explanation:* All sentinel sanitization and Intent resolution checks stay inside Kotlin (`K`) so Dart never interprets raw `Int.MIN_VALUE` as negative microamps or crashes on OEM-modified Settings screens.

### 5.3 Deployment & Component Diagram (Local Runtime & Build Boundaries)

```mermaid
flowchart LR
    subgraph DartApp["Dart Isolate (Flutter 3.44.6 / Dart 3.12.2)"]
        UI["UI Screens + fl_chart + Theme"] --> State["flutter_riverpod Notifiers"]
        State --> Domain["Pure Domain Engine\n(Baseline, Twin ODE, Uncertainty,\nCalibration, Policy, Replay)"]
        State --> Repo["SQLite Repositories\n(sqflite 2.4.3 + path_provider 2.1.6)"]
        State --> Prefs["shared_preferences 2.5.5"]
    end

    subgraph NativeAndroid["Android Process (Kotlin / SDK 26..35)"]
        Plugin["BatteryTwinPlatformPlugin\n3 Validated Channels"]
        Sys["BatteryManager | PowerManager\nConnectivityManager | Settings Intents"]
        Sched["WorkManager (>=15m)\nor JobScheduler Fallback\n(Deferrable by Doze)"]
        Plugin --> Sys
        Plugin -.->|"Only if user enables opportunistic\nperiodic check-in"| Sched
    end

    Storage[("Internal App Sandbox Storage\nbatterytwin.db (30-day retention)")]
    NoNet["No Network Server / Zero Cloud Upload"]

    Domain -->|"TelemetryPort / SafeActionPort"| Plugin
    Repo --> Storage
    DartApp --x|"100% Offline Capable"| NoNet

    classDef dart fill:#EDE9FE,stroke:#5B21B6,color:#111111
    classDef native fill:#E3F5EC,stroke:#1E6F50,color:#111111
    classDef store fill:#F1F5F9,stroke:#475569,color:#111111

    class UI,State,Domain,Repo,Prefs dart
    class Plugin,Sys,Sched native
    class Storage,NoNet store
```

*Explanation:* Pure Dart executes UI, forecasting, SQLite, and deterministic simulation inside the Flutter isolate while the Kotlin plugin isolates hardware API calls, optional opportunistic `JobScheduler`/`WorkManager` (>=15 min), and safe Settings Intents.

---

## 6. Permissions Matrix & Permission Flow

### 6.1 Permission & Special-Access Matrix (Verified December 5, 2026)

| Permission / Access | Scope & Purpose | Flow / Prompt | Optional? | Denial Fallback | Privacy Impact & Store-Policy Notes | Platform Support |
|---|---|---|---|---|---|---|
| **`ACCESS_NETWORK_STATE`** | Check active transport (`Wi-Fi` vs. `Cellular` vs. `None`) via [`ConnectivityManager`](https://developer.android.com/reference/android/net/ConnectivityManager). | Install-time normal permission; zero runtime prompt. | No (normal) | If unavailable, user picks transport in Mission Builder. | Reads only transport type; zero SSID, IP, or browsing content. Zero Play review friction. | API 21+ |
| **`RECEIVE_BOOT_COMPLETED`** *(Only if background `JobScheduler` enabled)* | Re-schedule `>= 15 min` opportunistic check-in after reboot. | Install-time normal permission; zero prompt. | Optional | Re-registers next time user opens app; gap stamped `Stale`. | Zero personal data read. | API 21+ |
| **`PACKAGE_USAGE_STATS`** (**Excluded from P0; P1 Optional Only**) | Optional screen-on vs. screen-off routine priors via [`UsageStatsManager`](https://developer.android.com/reference/android/app/usage/UsageStatsManager). | User manually taps `"Optional Setup"` -> [`Settings.ACTION_USAGE_ACCESS_SETTINGS`](https://developer.android.com/reference/android/provider/Settings#ACTION_USAGE_ACCESS_SETTINGS). | **Yes (Off by default)** | **100% fallback:** manual & preset Mission Builder works identically. | **High Google Play scrutiny:** restricted to specific app categories; **do not** declare in P0 APK unless explicitly approved at Gate C. | API 21+ (Android 14–15 restrict un-scoped queries) |
| **`POST_NOTIFICATIONS`** (**Optional Opt-In Alerts — Shipped Stage 03**) | Posts threshold/plan-risk/temperature alerts across `battery_alerts`, `plan_risk_alerts`, and `temperature_alerts` channels, and delayed `15+ min` background check-in alerts if enabled. | Never requested on launch; requested only when user explicitly toggles an alert rule ON in Settings (`Continue`). | **Yes** | All in-app alert banners, rule states, and screens remain usable without notifications. | Standard Android 13+ (`API 33+`) notification permission gate ([Docs](https://developer.android.com/develop/ui/views/notifications/notification-permission)). | API 33+ |
| **`WRITE_SETTINGS` / `BATTERY_STATS` / `QUERY_ALL_PACKAGES` / `BIND_ACCESSIBILITY_SERVICE` / `WRITE_SECURE_SETTINGS`** | **Explicitly Excluded / Never Declared.** | Never requested. | Forbidden | Uses `ACTION_BATTERY_SAVER_SETTINGS` handoff + Tier-1 self-control + whole-device telemetry. | Prevents Play Store rejection, security violations, and deceptive Battery Saver/app-killing claims. | Blocked / Policy Restricted |

### 6.2 Permission & Settings Handoff Flow Diagram

```mermaid
flowchart LR
    Start["App Launch\nCore Battery & Mission Loop"] --> Core["Uses ONLY BatteryManager,\nPowerManager, ConnectivityManager\n(Zero runtime prompts!)"]
    Core --> Opt{"User taps Optional P1\nRoutine / Check-In or\nSystem Saver Handoff?"}

    Opt -->|"No (Default)"| Full["100% Core Functional:\nBasics + Mission Twin + Baseline +\nWhat-If + Stay On Saver"]
    Opt -->|"Tap System Battery Saver"| IntCheck{"resolveActivity(\nACTION_BATTERY_SAVER_SETTINGS)?"}
    IntCheck -->|Yes| LaunchSet["Open OS Battery Saver Screen;\nUser toggles manually;\nApp observes ACTION_POWER_SAVE_MODE_CHANGED"]
    IntCheck -->|No / OEM Blocked| Guide["Display OEM-agnostic guide:\nSettings -> Battery -> Battery Saver"]

    Opt -->|"Tap Optional P1 Check-In\n(API 33+)"| Notif{"POST_NOTIFICATIONS\ngranted?"}
    Notif -->|Granted| ActiveUI["Start user-visible check-in alert"]
    Notif -->|Denied| InAppOnly["Keep forecast in-app without\nnotifications (Zero nagging)"]

    classDef safe fill:#E3F5EC,stroke:#1E6F50,color:#111111
    classDef user fill:#FFF4DE,stroke:#9A6700,color:#111111
    classDef fallback fill:#F1F5F9,stroke:#475569,color:#111111

    class Start,Core,Full,ActiveUI safe
    class Opt,LaunchSet user
    class Guide,InAppOnly fallback
```

*Explanation:* BatteryTwin's entire mission-planning and forecasting path runs without any runtime permission dialogs; optional flows degrade silently without nagging.

---

## 7. Runtime Lifecycle, Polling Cadence, Overhead & Freshness Contracts

- **Foreground Normal Mode:** When app lifecycle is `resumed` and **Stay On Saver Plan** is `OFF` (and `isPowerSaveMode == false`), poll `getSnapshot()` every **`10 seconds`** while receiving OS intent pushes via `EventChannel` (`ACTION_BATTERY_CHANGED`, `ACTION_POWER_SAVE_MODE_CHANGED`, `THERMAL_STATUS` listener on API 29+).
- **Foreground Stay On Saver Mode:** Automatically suggested (or manually toggled by user) when `isPowerSaveMode == true` or user activates Stay On Saver: reduces poll cadence to **`60 seconds`**, disables non-essential chart animations (`reducedMotion = true`), and sets `WorkManager`/`JobScheduler` background constraints to `requiresCharging = true`.
- **Background Pause Rule:** On `WidgetsBindingObserver` `paused` / `inactive` / `detached`, Dart **immediately cancels** the `10s/60s` timer and cancels the `EventChannel` stream so Android `BroadcastReceiver` unregisters cleanly. **Zero `PARTIAL_WAKE_LOCK`s are ever acquired.**
- **Opportunistic Background Scheduling:** Only if user opts into periodic local calibration check-ins: enqueue unique periodic work with interval **`>= 15 minutes`** (enforced minimum of both [`WorkManager`](https://developer.android.com/develop/background-work/background-tasks/persistent/getting-started/define-work) and [`JobScheduler`](https://developer.android.com/reference/android/app/job/JobScheduler)), `requiresBatteryNotLow = true`, zero network required. Explicitly document in UI/code that Doze mode and App Standby Buckets may defer or skip jobs for hours.
- **Self-Overhead Budget:** Target **< 0.5%** (hard ceiling **< 1.5%**) additional battery drain over a 30-minute foreground-idle comparison and **< 0.1%** over 1 hour backgrounded (verified in Phase 4 on-device check via `dumpsys batterystats`).
- **Freshness & Stale-Data Rules:**
  - `age = nowEpochMs - lastValidSampleEpochMs`
  - `FRESH`: `age <= 5 min` and continuous `unplugged` state since previous sample.
  - `AGING`: `5 min < age <= 30 min` — Stage-0 baseline displays freshness badge (`"Updated 14m ago"`).
  - `STALE`: `age > 30 min`, OR charging/reboot/wall-clock jump occurred between samples — Stage-0 displays `"Stale / Insufficient recent unplugged data"`, Stage-2 uncertainty widens epistemic variance by `+50%`, and **calibration (`alpha_dev`) skips the interval completely**.

---

## 8. Model, Calibration, Replay & Honesty Contracts

- **Model Inputs:** Starting `TelemetrySnapshot` (`SOC_0`, `tempC`, `thermalSeverity`, `isPowerSaveMode`, `networkTransport`), `DeviceCapabilityProfile`, user `MissionPlan` (`segments[1..M]` with activity class, duration `min`, priority, screen brightness tier, network/signal tier, camera tier, `nextChargeAt`, `reserveSocPct`), local `CalibrationState` (`alphaDev`, `sampleCountN`, `residualStdDev`), and fresh unplugged `List<TelemetrySnapshot>` for Stage 0.
- **Stage 0 Conventional Baseline (`BaselinePredictor`):** Over the trailing `10–30 min` of fresh, continuously unplugged non-simulated samples (minimum `>= 2` samples spanning `>= 3 min` when `CHARGE_COUNTER` valid, or `>= 10 min` / `>= 1%` delta allowed strictly as a `Low Confidence` Stage-0 fallback on `%`-only hardware): compute chronological EWMA discharge rate $r_{\text{recent}}$ ($\text{\%}/\text{h}$) with smoothing factor **$\lambda_{\text{base}} = 0.30$** (`0.30 * latest + 0.70 * prior`), clamp sanity bounds `[0.5, 45.0] %/h`, and project linear $\text{SOC}_{\text{base}}(t) = \max(0, \text{SOC}_0 - r_{\text{recent}} \cdot t)$. For Basics `WF-03` remaining-time range, apply `±20%` rate spread when `FRESH` + `CHARGE_COUNTER` valid, or `±35%` when `AGING` / `%`-only. When charging or insufficient fresh unplugged samples exist, return `status = INSUFFICIENT_DATA` (`Unavailable` TTE).
- **Stage 1 Mission Subsystem Model (`WorkloadCatalog` + `ForecastEngine` — Cold-Start Priors Only):** Maps each segment $j$ to decomposed subsystem power priors (`mW`) normalized by effective pack energy $E_{\text{eff}}$ (default **`18,000 mWh`**). When `supportsChargeCounter == true`, `socPct >= 40`, and `chargeCounterUah > 0`, refine $E_{\text{eff}}$ via EWMA ($\lambda_E = 0.25$) over `raw_mWh = (chargeCounterUah / 1000.0) / (socPct / 100.0) * V_ref` (`V_ref = voltageMv / 1000.0` if valid else `3.85`), clamped **`[5,000.0, 40,000.0] mWh`**:
  - **Approved `WorkloadCatalog` Cold-Start Priors (`mW`, never device truth):** `P_base = 80` (`wifi`/`offline`/`none`) or `160` (`cellular`/`other`); `P_disp = 0` (`standby` screen off), `350` (`low`), `650` (`medium`), `1,150` (`high`); `P_cpu = 30` (`standby`), `180` (`voice_audio`), `380` (`social_browsing`), `520` (`streaming`), `550` (`navigation`), `900` (`camera_video`); `P_net_base = 0` (`offline`), active `280` (`wifi_good`), `520` (`4g_good`), `780` (`5g_good` / `cellular_weak`) for net-heavy tasks (scaled `×0.30` for light `voice_audio`/`standby`) multiplied by $\gamma_{\text{sig}}(\text{signalQuality}) \in \{1.0\text{ Good}, 1.35\text{ Moderate}, 2.0\text{ Weak/Retrying}\}$; `P_loc = 350` (`navigation`), `0` (all others); `P_cam = 0` (`none`), `950` (`photo_preview`), `1,800` (`video_1080p`), `2,850` (`video_4k`).
  - **Approved Piecewise Thermal & Low-SOC Multipliers:** $\phi_{\text{therm}} = 1.00$ (`NONE`/`LIGHT` & `10 <= T <= 38 °C`), `1.08` (`MODERATE` or `38 < T <= 42 °C` or `0 <= T < 10 °C`), `1.18` (`SEVERE`+ or `T > 42 °C` or `T < 0 °C`). $\phi_{\text{lowSOC}}(\text{SOC}_t < 20\%) = 1.00 + 0.30 \cdot ((20.0 - \text{SOC}_t) / 20.0)$ strictly when $P_j > 3000\text{ mW}$, clamped to **`[1.0, 1.30]`**, else `1.00`.
- **Stage 2 Calibration Gate (`Calibrator`):** Updates $\alpha_{\text{dev}}$ via EWMA ($\lambda = 0.2$, clamped to `[0.5, 2.0]`) **only** when all hold: (1) `sourceType == LIVE_DEVICE`, (2) `isCharging == false` continuously across $[t_1, t_2]$, (3) `t_2 - t_1 >= 5 min` (`CHARGE_COUNTER` valid) or `>= 15 min` (`%`-only), (4) `t_2 - t_1 <= 120 min` (rejects deep Doze overnight blackouts), and (5) **`observedDeltaSoc >= 2%`** on `%`-only hardware (or `>= 50 mAh` / `50,000 uAh` via `CHARGE_COUNTER`).
- **Uncertainty & Policy Contract:** Outputs **`lowEndSoc` (`10th pct`), `baseEndSoc` (`50th pct`), `highEndSoc` (`90th pct`)** via fixed-seed stratified **Latin Hypercube Sampling (`K = 250`)** drawing bounded clipped Normal multipliers (`[0.55, 1.65]`) with total spread $\sigma_{\text{total}} = \sqrt{0.28^2 / (1 + N_{\text{cal}} / 5) + \sigma_{\text{ctx}}^2}$ ($\sigma_{\text{ctx}} = 0.08$ `wifi/offline`, `0.14` `4g/5g_good`, `0.18` `cellular_weak`; scaled `×1.15` if missing `CHARGE_COUNTER` and `×1.50` if `STALE`), mapped to qualitative **`RiskBand`**:
  - `Comfortable`: `lowEndSoc >= reserveSocPct + 5%`
  - `Tight Margin`: `baseEndSoc >= reserveSocPct && lowEndSoc < reserveSocPct + 5%`
  - `At Risk`: `baseEndSoc < reserveSocPct && highEndSoc >= reserveSocPct`
  - `Unlikely`: `highEndSoc < reserveSocPct`
  - **Approved `PolicyEngine` Lexicographic Safety Ranking:** (1) reject changes weakening `critical` segments without user edit, (2) reject changes violating `reserve_soc_pct` unless user edits, (3) rank remaining valid options least-disruptive first (zero opaque numeric weights).
  - **Strict Prohibition:** Never claim unvalidated numeric completion probabilities (`"84% chance"`), never display third-party per-app Watt-hours, and never display unvalidated `"Save X%"` badges on What-If cards (show modeled ending-SOC delta labeled `"Simulated"` + qualitative benefit tier + tradeoff).
- **Deterministic Replay Provider:** Bundles 3 static JSON traces (`90-min Nav + Camera + 4K Video`, `Commute + Weak 5G Transition`, `Cold-Start Missing Fuel Gauge`), injecting virtual snapshots through `TelemetryPort` strictly stamped `ProvenanceKind.simulated`.

---

## 9. Research-to-TRD Telemetry & Access Audit

| Paper & Access Level | Actual Measurement Source & Hardware / OS | Documented Error / Access Limitation | Runs on Target Phone Without Root / ADB? | Exact TRD Technical Contract Adopted |
|---|---|---|---|---|
| **Gupta et al. (2024)** — *Full Text (`3 W's` PDF)* ([PDF](https://wayslab.github.io/files/3Ws.pdf)) | Direct Pixel 7a **ODPM power rails via Perfetto/ADB** + Samsung S23+ indirect `BatteryManager` counters; 5G/4G/Wi-Fi. | ODPM blocked on Play apps & non-Pixel 6+ chips; indirect battery counter subtraction **misses 5G uplink PA bursts**; 1-min windows on 2 phones. | Indirect `BatteryManager`: **Yes**. Direct ODPM rails: **No (ADB/Perfetto only)**. | Use `ConnectivityManager` transport (`Wi-Fi/Cellular`) + `User-Entered` signal tier; widen simulated uncertainty during Cellular Uplink tasks; **do not** depend on ODPM rails at runtime. |
| **Groza et al. (2024)** — *Full Text (`PMC11479295` XML)* ([DOI](https://doi.org/10.3390/s24196469)) | `BatteryManager` (`CHARGE_COUNTER`, `CAPACITY`) + Wi-Fi ADB on Nexus 6 (Android 7.0), 15-min scenarios. | `ENERGY_COUNTER` unsupported (`0`) on many phones; `CHARGE_COUNTER` variance can leave results statistically non-significant; USB power must be unplugged. | Reading `CHARGE_COUNTER` & `CAPACITY`: **Yes**. Automated ADB profiling: **No (Dev host only)**. | Prioritize `CHARGE_COUNTER` (`uAh`) as highest-res delta source when `> 0`; enforce `ENERGY_COUNTER -> Unavailable` fallback; require Wi-Fi ADB with USB unplugged for developer validation runs. |
| **GreenHub Farmer (2019) & Pereira et al. (2021)** — *Full Text (Local PDFs)* | `BatteryHub` public Android collector across `36k–87k+` devices, `44+` telemetry fields (`PPM = %/min`). | Correlational crowdsourced data; massive OEM spread (`5,665`–`11.8k+` models); passive OS toggles (GPS/BT) mislead without active load context. | Local snapshot fields (`CAPACITY`, temp, voltage, charging): **Yes**. Central cloud upload: **Rejected**. | Store minimal GreenHub-inspired local SQLite schema (`level`, `temp`, `voltage`, `plugged`, `net_type`) cleanly; model **active workload context** rather than raw GPS/BT booleans. |
| **PowerBooter / PowerTutor (2010)** — *Full Text (Local PDF)* | HTC Dream/Magic (Android 1.6) vs. `5 kHz` Monsoon meter; 6.5h overnight SOD curve + 6-component linear regression. | Inter-phone error up to **`62.01%`** (3G DCH) and **`-59.37%`** (Audio); 6.5h active sweep drains user phone; ignores OLED/multi-core/5G. | Fixed 2010 regression constants: **Fail cross-device**. 6.5h active drain sweep: **Unacceptable UX**. | Treat multi-subsystem power constants as cold-start priors only; calibrate scalar $\alpha_{\text{dev}}$ passively from clean user discharge intervals. |
| **V-edge (2013)** — *Full Text (Retrieved PDF)* ([PDF](https://www.cs.wm.edu/~qxlixx/paper/nsdi13.pdf)) | Nexus S (Android 4.0), Monsoon meter + 412 active workload loops measuring $\Delta V = \Delta I \cdot R_{\text{int}}$. | Required kernel scheduler/net hooks + 412 intrusive micro-benchmarks (`1.2 h` active calibration). | **No:** kernel hooks & active stress-sweeps unsuitable for consumer app. | Do not run silent synthetic voltage-step workloads; sanitize voltage `EXTRA_VOLTAGE` (`mV`) passively as thermal/cutoff context. |
| **AppScope (2012) & Eprof (2012)** — *Full Text (Retrieved PDFs)* | Kernel `kprobes`/Binder IPC (Nexus One, Android 2.3) & framework call-stack/syscall FSM (Android 2.x/WM6.5). | Even with kernel modules, *AppScope* had `14.7%` GPU game error; *Eprof* needed modified OS/binary tracing for radio tails. | **No:** kernel/framework tracing unavailable to unprivileged Android apps. | Encode `Eprof`-inspired asynchronous network tail factors inside `P_net` workload profiles; strictly forbid per-app Watt-hour claims. |
| **E-MANAFA (2023)** — *Tool Repo & Metadata Only* ([GitHub](https://github.com/greensoftwarelab/E-MANAFA)) | Rooted Android 9+ + external Linux/macOS Python CLI combining `power_profile.xml`, `batterystats`, `Perfetto`. | Explicitly requires **rooted phone + ADB + host scripts** (`power_profile.xml` OEM inaccuracies documented). | **No (Developer diagnostic tool only)**. | Useful solely as external developer validation inspiration; **never** call `power_profile.xml` or `dumpsys` from app runtime code. |

---

## 10. Nonfunctional Contracts, Retention, Privacy & Build Configuration

- **Structured Non-PII Logging:** Ring buffer (max `500` local diagnostic events in memory / optional debug table) logging error codes, probe capability booleans, and `alpha_dev` update skip reasons. **Never** logs SSID, GPS coordinates, installed package lists, IMEI, hardware serial, or Ad-ID.
- **Retention, Export & Deletion:** Rolling auto-prune drops raw `battery_samples` older than **`30 days`** (retaining compact `calibration_profiles` and summary `forecast_runs`). **"Export Evidence Trace"** writes sanitized JSON/CSV via Android Share Sheet / Storage Access Framework (zero `WRITE_EXTERNAL_STORAGE` needed on API 29+). **"Clear All Local Data"** runs an atomic SQLite transaction wiping all 8 canonical tables (`batterytwin.db`, `PRAGMA user_version = 3` adding `mission_segments.display_label` and `learned_routines`, re-probing `device_capabilities`), resets `alpha_dev = 1.0`, `N_cal = 0`, clears `shared_preferences` and native alert/job metadata.
- **Native Channels Implemented (`BatteryTwinPlatformPlugin`):** `dev.batterytwin/telemetry` + `telemetry_events`, `dev.batterytwin/actions` (`WHITELISTED_TARGETS` + `<queries>` covering `BATTERY_SAVER`, `DISPLAY`, `LOCATION`, `WIFI_NETWORK`, `USAGE_ACCESS`, `BATTERY_OPTIMIZATION`), `dev.batterytwin/lifecycle`, `dev.batterytwin/notifications` + `notification_taps` (deep-link routing to `/`, `/plan/forecast`, `/improve`, `/settings`), and `dev.batterytwin/local_model` (Stage 07 optional port reporting `NOT_INSTALLED` / `UNSUPPORTED` with instant deterministic fallback and zero bundled `.litertlm` weights).
- **Accessibility & UI Ergonomics:** Minimum touch target **`48 × 48 dp`**; WCAG AA contrast (`>= 4.5:1` on warm cream canvas and dark ink text); every risk badge combines **Color + Icon + Text Label**; respects `MediaQuery.disableAnimationsOf(context)` plus Stay On Saver reduced-motion toggle.
- **Performance Targets (Verifiable in Phase 3/4):** Cold start to live telemetry `< 1.5 s`; Stage-0 + Stage-1/2 forecast `< 5 ms` (pure Dart isolate/sync); What-If recalculation `< 200 ms` frame-to-frame; SQLite snapshot insert `< 15 ms`.
- **Debug vs. Release Build Flavors:** `debug` enables Riverpod observer logs and local benchmark timing counters; `release` sets `minifyEnabled true` / R8 shrinker with ProGuard `-keep` rules for `BatteryTwinPlatformPlugin` classes invoked from Flutter reflection, removes verbose debug logs, and enforces `android:allowBackup="false"` so local telemetry isn't synced unintentionally via Google Auto Backup.

---

## 11. Risk Register & Phased Implementation Order (Design Plan Only)

### 11.1 Technical Dependency & Risk Matrix

| Risk | Likelihood / Impact | Concrete Technical Mitigation | Verification Check (Deferred Until Coding Approved) |
|---|---|---|---|
| **Proxy / TLS Error Breaks Gradle or Pub Offline Build** | **High / High** | Pin to pre-cached Flutter packages (`flutter_riverpod`, `fl_chart`, `sqflite`, `path_provider`, `shared_preferences`, `intl`, `equatable`), avoid uncached `workmanager`/`battery_plus`, use built-in Android `JobScheduler` if Gradle blocks `androidx.work`. | Run `flutter build apk --debug` smoke check on an empty template first; fall back to Kotlin/Compose if blocked. |
| **Target Handset Omits `CURRENT_NOW` or `ENERGY_COUNTER`** | **Medium / Medium** | Capability-probe at launch, convert sentinel `0`/`MIN_VALUE` to `Unavailable`, run entire forecast & calibration path on `CAPACITY %` + timestamps. | Test with `MockCapabilityProfile(allFuelGaugeUnsupported)` unit tests + physical phone probe. |
| **Inconsistent `CURRENT_NOW` Sign Across OEMs** | **Medium / Medium** | Compare sign against `EXTRA_PLUGGED == 0` at probe time; suppress derived instant Watts if ambiguous. | Verify readout polarity on connected handset while unplugged vs. USB charging. |
| **OEM Aggressively Kills Background Jobs** | **High / Low** | Do not depend on continuous background sampling; treat `WorkManager`/`JobScheduler` as bonus; stamp `Stale` & widen intervals cleanly on gaps. | Simulate 4-hour gap in unit tests and verify calibration bypass + UI freshness notice. |

### 11.2 Phased Implementation Order & Design Acceptance Checks *(Not Yet Executed)*

| Phase | Scope | Design Acceptance Check *(Run Only After Gate C/D Approval)* |
|---|---|---|
| **Phase 0 — Toolchain & Hardware Smoke Probe** | Verify `flutter build apk --debug` (or Kotlin/Compose fallback) deploys to target physical Android phone over ADB; probe raw `BatteryManager`/`PowerManager` values. | Empty APK installs cleanly; printed capability map matches real phone fuel-gauge support; proxy TLS or offline build resolved. |
| **Phase 1 — Pure Domain Engine & SQLite Core** | Implement `ProvenancedValue`, `MissionCatalog`, `BaselinePredictor`, `ForecastEngine`, `UncertaintyEstimator`, `Calibrator`, `PolicyEngine`, `ReplayTelemetryAdapter`, and `sqflite` repositories. | All pure Dart unit tests pass (`< 5 ms` forecast, sentinel quarantine, calibration gating, zero simulated contamination in SQLite). |
| **Phase 2 — Kotlin Native Adapter & Safe Actions** | Implement the 3 platform channels (`telemetry`, `actions`, `lifecycle`), Settings Intent `resolveActivity` checks, Stay On Saver cadence throttling, and `JobScheduler`/`WorkManager`. | Live hardware telemetry + Battery Saver broadcast updates UI; unsupported Settings actions degrade gracefully; zero `PARTIAL_WAKE_LOCK` in code/manifest. |
| **Phase 3 — 5-Screen UI, Charts & Accessibility** | Implement cream/violet/ink UI cards, `fl_chart` Baseline vs. Twin fan chart, What-If sandbox, provenance pills, and `"Clear All Local Data"`. | Offline Airplane Mode walkthrough succeeds `< 200 ms` per What-If toggle; `>= 48 dp` targets & text+icon badges verified. |
| **Phase 4 — Timed Handset Validation & Evidence Trace** | Run 15–20 min unplugged transition & steady workloads over Wi-Fi ADB (USB unplugged), recording real `Observed vs. Predicted` errors in Evidence Trace. | Exported Evidence Trace reports honest measured MAE/interval hit rate on target phone cleanly separated from `Simulated` replays. |

---

## 12. Unresolved Toolchain & Device Questions (`TBD—verify`)

1. **Physical Test Handset Identity & Fuel-Gauge Probe:** Exact Android phone model, Android OS version (`8–16`), and whether `CHARGE_COUNTER`, `CURRENT_NOW`, `ENERGY_COUNTER`, and `EXTRA_CYCLE_COUNT` return valid nonzero readings on that hardware (**`ADB devices` currently empty**).
2. **Offline / Proxy Gradle & Pub Build Pass:** Confirm whether clearing the corporate/system TLS certificate error (`SEC_E_UNTRUSTED_ROOT` seen in `flutter doctor`) or `--offline` flags allow Flutter's Android Gradle build to assemble an APK without Maven failures, or whether to activate **Option A (Native Kotlin + Compose)**.
3. **Optional `WorkManager` Maven Availability:** Confirm whether `androidx.work:work-runtime-ktx` resolves during the Phase-0 Gradle build, or keep zero-dependency Android `JobScheduler` (`>= 15 min`).
4. **SNH'26 Portal Cutoff Timestamp:** Exact December 6, 2026 submission deadline hour/minute (`TBD—verify` in authenticated portal/emails).
5. **Gate C Preview:** Confirm whether optional **P1 `PACKAGE_USAGE_STATS`** stays omitted from the P0 AndroidManifest to avoid Google Play restricted-permission concerns.
