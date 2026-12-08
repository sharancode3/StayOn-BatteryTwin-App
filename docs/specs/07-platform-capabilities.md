# Platform Capabilities, Battery Saver & Background Limits: Stay On: A BatteryTwin (`SNH-AD-03`)

**Document ID:** `BT-PLAT-07`  
**App Name & Tagline:** **Stay On** (*A BatteryTwin*) — Launcher: `Stay On`  
**Event & Track:** SpectoV National Hackathon 2026 (`SNH'26`) — Track 3: App Development (`SNH-AD-03`: *BatteryTwin: Predictive Battery Intelligence*)  
**Upstream Baselines:**, [01-PRD.md](./01-PRD.md) (`BT-PRD-01`), [02-system-architecture.md](./02-system-architecture.md) (`BT-ARCH-02`), [03-TRD.md](./03-TRD.md) (`BT-TRD-03`)  
**Official Docs Verified:** December 5, 2026 (Android API levels 26–36 / Android 8–16 & Apple iOS UIKit/Foundation/MetricKit/BackgroundTasks)  
**Status:** Authoritative Platform Feasibility Reference

---

## 1. Supported / Conditional / Not-Supported Capability Matrix

| Capability / Operation | Status (Normal Consumer App) | Exact Public API & Version | Hardware / OEM / OS Caveats & Fallback |
|---|---|---|---|
| **Whole-device battery `%` & plug/charge state** | **Supported** | Android [`BatteryManager`](https://developer.android.com/reference/android/os/BatteryManager) (`BATTERY_PROPERTY_CAPACITY` API 21+, `BATTERY_PROPERTY_STATUS` API 26+) & sticky `Intent.ACTION_BATTERY_CHANGED` | Integer `1%` steps on `CAPACITY`. Always available on real Android phones. |
| **Voltage (`mV`), temperature (`0.1 °C`), categorical health** | **Supported** | `ACTION_BATTERY_CHANGED` extras: `EXTRA_VOLTAGE`, `EXTRA_TEMPERATURE`, `EXTRA_HEALTH` | Temperature reflects pack thermistor, not SoC hotspot. `EXTRA_HEALTH` returns categorical enums (`GOOD`, `OVERHEAT`, etc.)—never numeric State-of-Health (`%`). |
| **Charge counter (`µAh`) & current (`µA`)** | **Conditional** | `BatteryManager.getIntProperty(BATTERY_PROPERTY_CHARGE_COUNTER / CURRENT_NOW / CURRENT_AVERAGE)` | OEM fuel-gauge dependent; may return `0` or `Int.MIN_VALUE`; `CURRENT_NOW` sign convention inverted on some OEMs. Fallback: sanitize sentinels to `Unavailable` and use `CAPACITY %` + timestamps. |
| **Energy counter (`nWh`) & cycle count** | **Conditional (Often Unavailable)** | `BATTERY_PROPERTY_ENERGY_COUNTER` (API 21+); `EXTRA_CYCLE_COUNT` (API 34+ / Android 14+) | Frequently returns `0` / `Long.MIN_VALUE` on phones lacking power-metric chips (Groza et al., 2024); `EXTRA_CYCLE_COUNT` OEM-dependent. Fallback: `Unavailable`. |
| **Thermal throttling status** | **Conditional (API 29+)** | [`PowerManager.getCurrentThermalStatus()`](https://developer.android.com/reference/android/os/PowerManager) + listener (API 29+) | Unavailable on Android 8–9 (`API 26–28`). Fallback: pack `EXTRA_TEMPERATURE` threshold (`> 38 °C`) proxy cue. |
| **System Battery Saver observation** | **Supported (Read-Only)** | `PowerManager.isPowerSaveMode` + `ACTION_POWER_SAVE_MODE_CHANGED` broadcast | Reliably readable with zero permissions. |
| **Network transport class (`Wi-Fi` vs `Cellular`)** | **Supported** | [`ConnectivityManager`](https://developer.android.com/reference/android/net/ConnectivityManager) `getActiveNetwork()` + `NetworkCapabilities` (`ACCESS_NETWORK_STATE`) | Transport only; fine cell signal/Wi-Fi SSID/RSSI require location/phone permissions (`User-Entered` signal tier replaces them). |
| **User-guided System Battery Saver Settings handoff** | **Conditional (OEM UI)** | [`Settings.ACTION_BATTERY_SAVER_SETTINGS`](https://developer.android.com/reference/android/provider/Settings#ACTION_BATTERY_SAVER_SETTINGS) (API 22+) | Must verify `PackageManager.resolveActivity()` first; some heavily skinned OEM ROMs alter/omit screen. Fallback: textual Settings path. |
| **App foreground history (`UsageStatsManager`) / UID bytes (`NetworkStatsManager`)** | **Conditional (Special App Access — Excluded from P0)** | [`UsageStatsManager`](https://developer.android.com/reference/android/app/usage/UsageStatsManager), [`NetworkStatsManager`](https://developer.android.com/reference/android/app/usage/NetworkStatsManager) (`PACKAGE_USAGE_STATS`) | Manual Special Access Settings toggle + strict **Google Play Store restricted-permission review**. Gives durations/bytes, *never* Watt-hours. Excluded from P0. |
| **Silent System Battery Saver toggle, `WRITE_SECURE_SETTINGS`, `BATTERY_STATS`, force-stop other apps** | **Not Supported** | Privileged / signature / ADB / root only | Blocked for third-party Play Store apps. Never spoof voice intents or use `AccessibilityService`. |
| **Per-app real-time Watt-hours / ODPM rails** | **Not Supported** | `dumpsys batterystats`, Perfetto ODPM (Pixel 6+), Monsoon | ADB / root / Pixel-debug only; unavailable at consumer app runtime. |

---

## 2. Explicit System Battery Saver & Device-Control Analysis

All nine mandatory questions below are answered directly against verified official Android and Apple documentation (`2026-12-05`):

1. **Can an ordinary Android app read whether System Battery Saver is on?**  
   **Yes.** Via `PowerManager.isPowerSaveMode` (boolean, zero permissions) and `PowerManager.ACTION_POWER_SAVE_MODE_CHANGED` broadcasts ([PowerManager docs](https://developer.android.com/reference/android/os/PowerManager)).
2. **Can an ordinary Android app directly and silently enable or disable System Battery Saver through a public API?**  
   **No.** There is no public Android API allowing ordinary third-party apps to turn whole-device System Battery Saver `ON` or `OFF` silently. BatteryTwin must never imply or claim it can toggle System Battery Saver on the user's behalf.
3. **What does `Settings.ACTION_BATTERY_SAVER_SETTINGS` do, and what must the user do there?**  
   Calling `startActivity(Intent(Settings.ACTION_BATTERY_SAVER_SETTINGS))` opens the Android OS Battery Saver settings screen ([Settings docs](https://developer.android.com/reference/android/provider/Settings#ACTION_BATTERY_SAVER_SETTINGS)). The **user** must inspect and manually toggle System Battery Saver (or Extreme Battery Saver / schedules) inside OS Settings and press Back to return; BatteryTwin then re-reads `isPowerSaveMode` in `onResume()` without assuming the user turned it on.
4. **Does `WRITE_SETTINGS` (`Settings.System.canWrite()`) grant authority to toggle Battery Saver, or only particular settings?**  
   **Only particular system settings—never Battery Saver.** [`Settings.System.canWrite(Context)`](https://developer.android.com/reference/android/provider/Settings.System#canWrite(android.content.Context)) governs user-authorized changes to specific `Settings.System` keys (such as screen timeout or non-auto brightness where OEM permits). System Battery Saver lives in `Settings.Global` (`low_power`), which requires `WRITE_SECURE_SETTINGS` (signature/privileged/ADB-only), **not** `WRITE_SETTINGS`.
5. **What is `Settings.ACTION_VOICE_CONTROL_BATTERY_SAVER_MODE`, and why is it not an ordinary-app toggle?**  
   [`ACTION_VOICE_CONTROL_BATTERY_SAVER_MODE`](https://developer.android.com/reference/android/provider/Settings#ACTION_VOICE_CONTROL_BATTERY_SAVER_MODE) is reserved strictly for active voice-interaction assistant sessions: Android requires launching it via `VoiceInteractionSession.startVoiceActivity()`, and the receiving Settings activity enforces `isVoiceInteraction() == true`. An ordinary app button calling `startActivity()` cannot use this action as a Battery Saver shortcut.
6. **Are device-owner, system/signature, root, `AccessibilityService`, hidden APIs, or ADB workarounds acceptable?**  
   **No—all are explicitly excluded.** Root shells, embedded ADB commands, hidden reflection APIs (`BATTERY_STATS`), `WRITE_SECURE_SETTINGS`, `DevicePolicyManager` device-owner tricks, and `AccessibilityService` automated screen-tapping violate user trust, Play Store policies, and §4.
7. **Which useful settings can be opened via supported intents, which require extra access, and which vary across OEMs?**
   - *Supported public navigation intents (no special permission to open):* `ACTION_BATTERY_SAVER_SETTINGS`, `ACTION_DISPLAY_SETTINGS`, `ACTION_LOCATION_SOURCE_SETTINGS`, `ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS` (opens OS list; no Play-restricted direct dialog), and `ACTION_APPLICATION_DETAILS_SETTINGS`. Always guard every launch with `PackageManager.resolveActivity() != null` because OEM skins (MIUI/HyperOS, ColorOS, OneUI) sometimes rename/remove specific Settings routes; fall back to clear text instructions (`"Open Settings -> Battery -> Battery Saver"`).
   - *Requires extra user-granted Special Access / strict Play policy:* `ACTION_USAGE_ACCESS_SETTINGS` (`PACKAGE_USAGE_STATS`) and `ACTION_MANAGE_WRITE_SETTINGS` (`WRITE_SETTINGS`). Excluded from P0 core.
   - *No reliable cross-device public route:* Silent 5G-to-4G modem downgrade, forcing background sync restrictions on other third-party apps, or deep OEM "Autostart / Sleeping Apps" vendor submenus.
8. **What can BatteryTwin automatically change inside its own process without system privilege (`Stay On Saver Plan`)?**  
   BatteryTwin controls **only itself**:
   - Reduce BatteryTwin's own foreground UI polling cadence (`10 s -> 60 s`).
   - Switch BatteryTwin's own UI to reduced-motion / pause non-essential animations.
   - Add `requiresCharging = true` constraints to BatteryTwin's own opportunistic `JobScheduler`/`WorkManager` check-ins.
   - Downgrade BatteryTwin's own optional location priority (`BALANCED` / `PASSIVE` or off) if ever opted in (P1).
   *(Never describe `Stay On Saver Plan` as changing whole-device power mode.)*
9. **What is the iOS equivalent, and what can only be observed?**  
   On Apple iOS, [`ProcessInfo.processInfo.isLowPowerModeEnabled`](https://developer.apple.com/documentation/foundation/processinfo/islowpowermodeenabled) and `NSProcessInfoPowerStateDidChange` are **strictly read-only**: iOS provides **no public API and no direct Settings URL scheme** guaranteeing a toggle to Low Power Mode (Apple explicitly instructs apps to respond to Low Power Mode by reducing their own work, animations, and background tasks). Additionally, [`UIDevice.current.batteryLevel`](https://developer.apple.com/documentation/uikit/uidevice/batteryleveldidchangenotification) reports `~5%` quantized steps (`-1.0` if monitoring disabled), updates at most `<= 1/min`, omits voltage/current/`mAh`, and `MetricKit` (`MXMetricManager`) gives delayed `24h` aggregates for **your own app only**—confirming why BatteryTwin targets Android first in P0.

---

## 3. Background Behavior Analysis & Capability Table

Per official [`WorkManager`](https://developer.android.com/develop/background-work/background-tasks/persistent/getting-started/define-work), [`JobScheduler`](https://developer.android.com/reference/android/app/job/JobScheduler), [Android Foreground Service Restrictions](https://developer.android.com/develop/background-work/services/foreground-services/restrictions-bg-start), [Location Power Guidance](https://developer.android.com/develop/sensors-and-location/location/battery/scenarios), and Apple [`Choosing Background Strategies`](https://developer.apple.com/documentation/backgroundtasks/choosing-background-strategies-for-your-app):

| Runtime State | Cadence & Timing Guarantee | Service / Notification Need | Permission | Own-Battery Cost | Failure / OEM Caveat & Fallback |
|---|---|---|---|---|---|
| **Foreground (App Visible)** | `10 s` poll (`60 s` if Stay On Saver ON) + live `ACTION_BATTERY_CHANGED` & thermal/power-save intent pushes (`EventChannel`). | None (Activity lifecycle bound; cancels immediately on `onPause`). | `ACCESS_NETWORK_STATE` (normal) | Negligible (`< 0.5%` incremental over 30m idle target). | `CURRENT_NOW` / `ENERGY_COUNTER` may be `Unavailable`; falls back cleanly to `CAPACITY %` + timestamps. |
| **Process-Alive Background (Default P0)** | **Zero continuous polling.** Optional opportunistic `JobScheduler`/`WorkManager` periodic job (`>= 15 min` minimum enforced by OS). | None (`JobScheduler` / `WorkManager` handles execution window without persistent notification). | None (or optional `RECEIVE_BOOT_COMPLETED`). | Minimal (0 wakelocks held between OS maintenance windows). | Doze & App Standby Buckets (`Rare`/`Restricted`) defer execution indefinitely; on resume, gap `> 30 min` is marked `Stale` & skipped from `alpha_dev`. |
| **Optional P1 Active Mission Check-In** *(Disabled in P0)* | User-initiated foreground service started **only from visible UI** (blocked from background on Android 12+ API 31+). | Persistent user-visible status notification; requires declared `foregroundServiceType` on Android 14+ (API 34+) + Play justification (`specialUse`/`location`). | `POST_NOTIFICATIONS` (API 33+), `FOREGROUND_SERVICE_*` | Moderate if misconfigured; hence gated strictly to explicit opt-in & auto-stops at deadline. | If notification/FGS declined or unavailable, app runs zero FGS and audits post-mission delta on resume. |
| **Process-Killed / Swiped Away** | `0 Hz` active polling; OEMs (Xiaomi/Oppo/Vivo/Samsung) often freeze or cancel `WorkManager`/`JobScheduler` after force-stop until next user open. | None. | None. | `0%`. | Next app launch detects gap (`now - lastSampleTs`), stamps **`Stale`**, widens confidence bounds, and skips `alpha_dev`. |
| **Device Reboot** | Active receivers cleared; `JobScheduler`/`WorkManager` restores only if `PERSISTED` + `RECEIVE_BOOT_COMPLETED` and OS permits post-boot run. | None. | Optional `RECEIVE_BOOT_COMPLETED`. | `0%`. | `elapsedRealtimeMs` drop signals reboot break; calibration window automatically resets (`REBOOT_BREAK`) to avoid clock-jump artifacts. |
| **System Battery Saver / Doze Active** | OS batches network, throttles jobs, defers alarms/wakelocks to sparse maintenance windows. | N/A. | Read via `isPowerSaveMode`. | `0%` extra when Stay On Saver obeys `requiresCharging`. | Do not fight Doze or prompt user for `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`! Accept wider uncertainty & stale stamp on return. |
| **iOS Suspended** *(P2 Comparison)* | Zero guaranteed timer; `BGAppRefreshTask` / `BGProcessingTask` (`BGTaskScheduler`) scheduled opportunistically by iOS (`~30 s` budget when granted, zero timing SLA). | None (`BGTaskScheduler` IDs in `Info.plist`). | Background Modes capability. | Negligible (system-gated). | `UIDevice.batteryLevel` `5%` quantization + non-deterministic wakeups prevent short-window calibration; iOS remains P2. |

**Lowest-Overhead Credible Recommendation:** Keep **P0 purely foreground-reactive + opportunistic `>= 15 min` `JobScheduler`/`WorkManager` (zero persistent FGS, zero permanent `PARTIAL_WAKE_LOCK`, zero `IGNORE_BATTERY_OPTIMIZATIONS` exemption)**, paired with explicit `FRESH` (`<= 5m`) / `AGING` (`5–30m`) / `STALE` (`> 30m` or interrupted) badges so missing background gaps never falsify confidence.

---

## 4. Permission, User Journey & Store-Policy Risk Matrix

| Signal / Feature | Required Permission | Trigger & User Journey | P0 Default? | Play / OS Policy Risk | Denial Fallback |
|---|---|---|---|---|---|
| Battery %, Volt, Temp, Thermal, PowerSave, Health Cat | **None** | Auto-probed silently on launch. | **Yes** | None. | Missing hardware metrics labeled `Unavailable`. |
| Network Transport (`Wi-Fi`/`Cellular`) | `ACCESS_NETWORK_STATE` | Install-time normal permission. | **Yes** | None. | User selects planned network in Mission Builder. |
| Stay On Saver Plan (self-control) | **None** | User taps toggle inside Basics/What-If. | **Yes** | None (governs BatteryTwin process only). | Instant undo toggle. |
| System Battery Saver / Display Settings Handoff | **None** (`resolveActivity` Intent) | User taps `"Open OS Settings"`, toggles manually, returns. | **Yes** | None. | Text guide if OEM strips Intent. |
| Routine History (`UsageStatsManager` / `NetworkStatsManager`) | `PACKAGE_USAGE_STATS` (Special Access) | Manual Settings toggle; **not in P0**. | **No (P1 Opt-In)** | **High Play Review Risk:** Requires qualifying core category declaration. | 100% manual & preset mission entry. |
| Alert Notifications (`battery_alerts`, `plan_risk_alerts`, `temperature_alerts`) | `POST_NOTIFICATIONS` (API 33+) | Contextual rationale + Android prompt only when user enables an alert in Settings (**Stage 03 shipped**). | **Yes (Off by default)** | Low (Android 13+ standard user opt-in; never requested on cold start). | All alerts continue evaluating in-app when denied or channel muted; stale readings suppressed. |
| Optional On-Device LLM (`dev.batterytwin/local_model`) | **None** | Checked via `SUPPORTED_ABIS` (`arm64-v8a`), `ActivityManager.MemoryInfo` (`>= 3072 MB`), and local `filesDir/models`; **no weights/runtime bundled** (Stage 07 gate). | **No (Opt-in)** | None (zero remote model download or Play Dynamic Delivery bloat). | Instant deterministic offline rule + `ForecastEngine` orchestrator (`DeterministicRuleAssistantModel`). |
| Fine Location / Background Location | `ACCESS_COARSE/FINE/BACKGROUND_LOCATION` | **Excluded from P0.** App uses user-planned GPS task profile instead. | **No** | Very High Play background-location policy barrier. | Offline mission planner needs zero GPS permission! |

---

## 5. Android vs. iOS Comparison Summary

| Dimension | Android (API 26–35 Target) | Apple iOS (`UIKit` / `Foundation` / `BackgroundTasks`) | Impact on BatteryTwin Roadmap |
|---|---|---|---|
| **Battery % Precision** | `1%` (`CAPACITY`) + often `µAh` (`CHARGE_COUNTER`). | `~5%` steps (`UIDevice.batteryLevel`), `<= 1/min` rate cap. | Android supports 15–30 min validation & `alpha_dev`; iOS cannot. |
| **Voltage, Temp, Current** | Publicly readable (OEM fuel-gauge dependent). | **Unavailable** to third-party public APIs. | Drives **Android-first P0**, iOS deferred to **P2**. |
| **Thermal & Power Save State** | Public read (`getCurrentThermalStatus` API 29+, `isPowerSaveMode`). | Public read (`ProcessInfo.thermalState`, `isLowPowerModeEnabled`). | Both OSes allow safe **read + own-app adaptation** only. |
| **OS Power-Save Handoff** | `Settings.ACTION_BATTERY_SAVER_SETTINGS` works on standard ROMs. | No public official URL guaranteed to Low Power Mode Settings. | Android provides cleaner Tier-2 user handoff. |

---

## 6. Research-to-Capability Privilege Audit (All 10 Prompt-07 Papers)

Every paper inspected (`2026-12-05`; access levels match):

| Paper & Access Level | Platform / Evaluation Setting | Privileges or Special Infrastructure Used | Transfers to Ordinary Current Mobile App? | Concrete Capability Decision |
|---|---|---|---|---|
| **AppScope (Yoon et al., 2012)** (*Full Text, Online PDF*) | Nexus One (Android 2.3), Monsoon meter, 4 apps (`14.7%` GPU error). | **Linux kernel module (`kprobes` / Binder IPC)** tracing system calls. | **No:** Third-party Play apps cannot load kernel probes or intercept Binder IPC. | Do not claim kernel-level per-app power accounting. |
| **Eprof (Pathak et al., 2012)** (*Full Text, Online PDF*) | HTC Passion/Magic (Android 2.x) & WM6.5 (`21` apps). | **OS framework & app binary syscall instrumentation** for tail accounting. | **No:** Framework call-stack hooks blocked on standard consumer handsets. | Model radio tails inside workload profiles; reject app-level runtime syscall hooks. |
| **No-Sleep (Pathak et al., 2012)** (*Full Text, Online PDF*) | `86` Android apps & framework; static APK analyzer. | Developer offline static APK analysis inspecting wakelock pairs. | **Method yes (dev QA); runtime control no:** Cannot patch/kill other apps' wakelock leaks. | Enforce 0-wakelock discipline strictly inside BatteryTwin's own APK. |
| **HUSH (Chen et al., 2015)** (*Full Text, Online PDF*) | `2,000` Galaxy S3/S4 users (`eStar`) + 2-phone **modified ROM** (`15.7%` screen-off cut). | **Modified Android framework (`BatteryStatsImpl` / `BroadcastQueue`)** suppressing other apps. | **No:** Standard apps cannot suppress other apps' broadcasts or background wakes. | Apply deferral concepts only to BatteryTwin's own background jobs + user plan tips. |
| **E-MANAFA (Rua & Saraiva, 2023)** (*Repo & Metadata Only*) | Android 9+, external Linux/macOS host Python CLI. | **Rooted Android + ADB + `power_profile.xml` + `batterystats` + `Perfetto`**. | **No (Developer diagnostic tool only).** | Keep `dumpsys batterystats` strictly external over ADB during validation tests. |
| **V-edge (Xu et al., 2013)** (*Full Text, Online PDF*) | Nexus S (Android 4.0) + Monsoon + `412` micro-benchmarks. | **Kernel scheduler/network hooks** + `1.2 h` active calibration stress loops. | **No:** Kernel hooks & intrusive battery-draining test loops violate consumer UX/APIs. | Sanitize passive `EXTRA_VOLTAGE` only; calibrate passively on real discharge windows. |
| **5GSaver (Ding et al., 2024)** (*Abstract / Summary Only*) | Commercial 5G phones, `15`-app traffic traces (`9.5%` radio save claimed in abstract). | **Modem/carrier 5G RRC Inactive coordination** + packet prediction. | **No:** Ordinary apps cannot command cellular modem RRC state transitions. | Treat Weak 5G / tail cost as mission input + recommend offline/Wi-Fi prep. |
| **Jigsaw (Lu et al., 2010)** (*Full Text, Online PDF*) | Nokia N95 & iPhone; adaptive accelerometer/mic/GPS duty cycle. | Continuous legacy background sensor access without modern Doze limits. | **Partial (Own-app only):** Self-throttling cadence transfers; continuous background loops do not. | Throttle BatteryTwin's own foreground cadence (`10s -> 60s`) under Saver. |
| **ALD (Kim et al., 2016)** (*Abstract / Summary Only*) | Simulation across 5 location apps (`49.5%` modeled GPS cut). | Dynamic switching between GPS vs Cell localization across apps. | **Partial (Own-app only):** App can set its *own* `FusedLocation` priority, *not* Maps' GPS. | Only change BatteryTwin's own optional location priority (`BALANCED`); simulate user tradeoffs. |
| **Li et al. (2020)** (*Full Text, Online PDF*) | Static+GUI offline test harness across `89` F-Droid Android apps (`37.3%` network/flight bugs). | Automated developer UI fuzzing across injected network fault states. | **Insight transfers directly:** Confirms weak/failing connectivity doubles energy cost. | Make **Weak/Retrying Signal** an interactive Mission Twin context toggle & risk driver. |

---

## 7. Implementation-Safe Recommendations & Official Sources

1. **Maintain a Strict Two-Tier Boundary Everywhere:** Present **System Battery Saver** cleanly (`Read-Only + Settings Handoff`) and **Stay On Saver Plan** cleanly (`Direct Own-App Throttling`), never blurring the two.
2. **Exclude Special-Access & Play-Restricted Permissions in P0:** Ship P0 requiring only install-time `ACCESS_NETWORK_STATE`, deferring optional `PACKAGE_USAGE_STATS` and `POST_NOTIFICATIONS` to P1 with zero degradation if declined.
3. **Authoritative Official Documentation Accessed December 5, 2026:**
   - Android `BatteryManager`: https://developer.android.com/reference/android/os/BatteryManager
   - Android `PowerManager`: https://developer.android.com/reference/android/os/PowerManager
   - Android `Settings` (`ACTION_BATTERY_SAVER_SETTINGS`, `ACTION_VOICE_CONTROL_BATTERY_SAVER_MODE`, `ACTION_DISPLAY_SETTINGS`, `ACTION_LOCATION_SOURCE_SETTINGS`, `System.canWrite`): https://developer.android.com/reference/android/provider/Settings
   - Android `WorkManager`: https://developer.android.com/develop/background-work/background-tasks/persistent/getting-started/define-work
   - Android `JobScheduler`: https://developer.android.com/reference/android/app/job/JobScheduler
   - Android Foreground Service Start Restrictions & Types: https://developer.android.com/develop/background-work/services/foreground-services/restrictions-bg-start
   - Android Location Battery Scenarios: https://developer.android.com/develop/sensors-and-location/location/battery/scenarios
   - Android `UsageStatsManager` & `NetworkStatsManager`: https://developer.android.com/reference/android/app/usage/UsageStatsManager · https://developer.android.com/reference/android/app/usage/NetworkStatsManager
   - Apple `UIDevice.batteryLevelDidChangeNotification`: https://developer.apple.com/documentation/uikit/uidevice/batteryleveldidchangenotification
   - Apple `ProcessInfo.isLowPowerModeEnabled`: https://developer.apple.com/documentation/foundation/processinfo/islowpowermodeenabled
   - Apple `MetricKit` & `BGTaskScheduler`: https://developer.apple.com/documentation/metrickit · https://developer.apple.com/documentation/backgroundtasks/choosing-background-strategies-for-your-app
