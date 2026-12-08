# Stay On — A BatteryTwin (`dev.stayon.stay_on`)

**Stay On** (*A BatteryTwin*) is an Android-first, local-first predictive battery assistant built for **SNH'26 (`SNH-AD-03`: BatteryTwin: Predictive Battery Intelligence)**. It combines live Android OS battery telemetry (`BatteryManager`, `PowerManager`, `ConnectivityManager`) with a deterministic workload energy model (`bt-hybrid-v1.0`), a Settings & Opt-in Alerts hub, a Safe Optimize Center, and the local tool-grounded **`Ask Stay On`** assistant to answer one practical question before you head out:

> **Can your phone finish your upcoming activities before the next charge while keeping your safety reserve?**

> **Epistemic, Privacy & Control Boundaries**
> - **100% On-Device & Offline:** All battery samples, saved plans, forecasts, recommendations, learned routine summaries, and device calibration remain inside local SQLite (`batterytwin.db`, Schema `v3`, 8 tables) with backups disabled (`allowBackup="false"`). Zero accounts, zero cloud telemetry servers, zero analytics SDKs, and zero IMEI/serial/Ad-ID/GPS location collection.
> - **Explicit Provenance Labels:** Values carry canonical provenance (`Measured (OS API)`, `Observed Proxy`, `User-Entered`, `Model Estimate`, `Simulated`, or `Unavailable`). Missing sensors render `Unavailable`, never `0` placeholders. Named apps (e.g., `"YouTube"`, `"Google Maps"`) remain editable generic category profiles, never fake per-app Watt-hours.
> - **Honest OS Control Separation:** **Stay On Saver** and the **Safe Optimize Center** change only Stay On's own foreground refresh (`10s -> 60s`), reduced motion, optional `JobScheduler` charging constraints, and deterministic assistant compute mode. Android System Battery Saver, Display, Wi-Fi, and App Battery Usage open standard Android Settings intents via `resolveActivity` guards rather than mutating OS settings silently or claiming to kill other apps.

---

## 1. Prerequisites & Toolchain

- **Flutter SDK:** `3.44.6` (stable channel)
- **Dart SDK:** `3.12.2`
- **Java JDK:** OpenJDK `21` (`JAVA_HOME` configured)
- **Android SDK:** `compileSdk 36`, `targetSdk 35`, `minSdk 26` (Android 8.0+), Android Build-Tools `34.0.0–36.1.0`
- **Permissions Declared ([`AndroidManifest.xml`](android/app/src/main/AndroidManifest.xml)):**
  - `android.permission.ACCESS_NETWORK_STATE` (install-time normal permission; distinguishes Wi-Fi vs Cellular transport without SSID or GPS).
  - `android.permission.POST_NOTIFICATIONS` (optional Android 13+ runtime permission; requested **only** when the user explicitly turns on battery alerts in Settings, never on first launch).
  - Zero `WRITE_SETTINGS`, `PACKAGE_USAGE_STATS`, `QUERY_ALL_PACKAGES`, `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`, background location, or wake locks.
- **Dependencies ([`pubspec.yaml`](pubspec.yaml)):**
  - Runtime: `flutter_riverpod: ^2.6.1`, `go_router: ^14.8.1`, `fl_chart: ^1.2.0`, `sqflite: ^2.4.3`, `path_provider: ^2.1.6`, `shared_preferences: ^2.5.5`, `equatable: ^2.1.0`.
  - No LiteRT-LM / neural-network AAR or weights are bundled in the APK (`AndroidLocalModelAdapter` reports `NOT_INSTALLED` / `UNSUPPORTED` and falls back deterministically offline).
- **Windows `flutter test` Proxy Note:** If host proxy environment variables interfere with Dart VM loopback sockets, set `NO_PROXY=127.0.0.1,localhost`.

---

## 2. Primary Destinations, Settings & `Ask Stay On` Assistant

1. **`Today` (`/`)**: Explains Stay On clearly, runs an automatic non-blocking read-only **Battery & Device Check**, displays current `%` and charging state, keeps **Device details** and **Sample scenario (Demo)** collapsed by default, shows a compact `Simulated` strip with **Return to live phone** when demo replay is active, and links cleanly to Settings and `Ask Stay On`.
2. **`Plan` (`/plan` -> `/plan/forecast`)**: Builds single or ordered multi-activity segments (preserving user display labels like `"YouTube"` or `"Maps / Navigation"` separately from editable generic task categories), captures network/screen/video/thermal assumptions, sets **Time until next charge** (`5m–24h`) and **Safety reserve** (`5–50%`), runs one integrated `ForecastEngine` pass including explicit standby padding, and renders the reserve verdict, Low/Base/High ending range, chart with task-boundary markers, and plain-language drivers.
3. **`Improve` (`/improve`)**: Separates **What-If plan tradeoffs** (`Simulated`), **Stay On App Controls / Undo** (`This app only`: refresh rate, reduced motion, background check-in pause, reduced-compute assistant), **Safe Optimize Boundaries** (honest Android 14+ non-killing explanation), and **Android Settings** handoffs (`Open Android Settings` with confirmation + text fallbacks matching the exact OS target).
4. **`History` (`/history`)**: Separates confirmed/live **Recent Plans** from **Simulated** demos, enforces post-horizon activity confirmation (`Matched plan`, `Partly matched`, `Different activity`, `I don't know`) before calibration, audits `alpha_dev` vs context-shrunk candidates via zero-leakage Leave-One-Run-Out (`LORO`) validation (`minConfirmedRunsForValidationCompare = 4`), manages editable/deletable local **Learned Routines**, and provides technical audit details + SAF JSON/CSV export and atomic **Clear All Local Data**.
5. **`Settings` (`/settings`)**: Reachable from the gear button on every primary screen (`Today`, `Plan`, `Improve`, `History`) with fresh-install **Light** default and explicit Light / System / Dark persistence (preloaded cleanly at launch to avoid first-frame dark flashes), Reduced Motion, Battery monitoring & opportunistic `15+ min` Doze-deferrable check-in status, Opt-in **Battery Alerts** (`battery_alerts`, `plan_risk_alerts`, `temperature_alerts` channels, hysteresis/cooldown/quiet hours, test alert), honest local-model status (`Offline assistant · language model not installed`) & ephemeral-only chat notice, privacy export/wipe, and Schema `v3` metadata.
6. **`Ask Stay On` Assistant Sheet**: Opens from any screen via the header button or notification tap banner, runs strictly deterministic offline intent/tool orchestration (no bundled LLM and zero `INTERNET` permission), keeps conversation ephemeral in memory while open and discards on close, understands natural everyday phrasings (present-battery streaming, general mobile use, compound durations like `1h 30m`, longevity questions, and battery-stretch goals such as `6 hours` combining live `ForecastEngine` + `WhatIfSimulator` + `PolicyEngine`), asks compact clarification cards with `Use typical assumptions`, builds an **editable unsaved draft** (`Run forecast` runs explicitly on tap), calls out simulated replay data with a `Use live phone` chip, and requires explicit user confirmation before saving plans, toggling settings/background monitoring, exporting/clearing navigation, or opening Android Settings.

---

## 3. Build, Verify & Install Commands

Run inside `app/`:

```bash
cd app
flutter pub get
```

### Format, Analyze & Automated Tests
```powershell
# PowerShell (Windows)
$env:NO_PROXY="127.0.0.1,localhost"; $env:no_proxy="127.0.0.1,localhost"
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
```

```bash
# macOS / Linux
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
```

### Build APKs & Compute SHA-256 Checksum
```bash
# Debug APK
flutter build apk --debug
# Output: app/build/app/outputs/flutter-apk/app-debug.apk

# Release APK (R8 shrunk + resource shrinking + MaterialIcons 99.3% tree-shaken; debug-key signed prototype build in build.gradle.kts)
flutter build apk --release
# Rename output for distribution:
Move-Item build\app\outputs\flutter-apk\app-release.apk "build\app\outputs\flutter-apk\stay on battery-twin.apk" -Force
# Output: app/build/app/outputs/flutter-apk/stay on battery-twin.apk
# Verified Size: 57,666,214 bytes (55.0 MB / 54.99 MiB)
# Verified SHA-256: A76C819B639F6DB4BA2C48E2BB4008E6FD79E4F028B3BE80BA39D249C87C14CE
```

```powershell
Get-FileHash "build\app\outputs\flutter-apk\stay on battery-twin.apk" -Algorithm SHA256
```

### Verification Summary
- `dart format --output=none --set-exit-if-changed lib test`: **145 files formatted (0 changed)**
- `flutter analyze`: **No issues found**
- `flutter test -r compact`: **121 / 121 passed** (`1minTickSqlReads=12`, `0` idle writes/rebuilds)

### Install & Verified Demo Path on Phone / Emulator
```bash
adb devices -l
adb install -r "build/app/outputs/flutter-apk/stay on battery-twin.apk"
adb shell am start -n dev.stayon.stay_on/.MainActivity
```

1. **Today**: Inspect live battery state (`Measured (OS API)`).
2. **`Ask Stay On`**: Tap `Can I stream for 2 hours and keep 15%?` -> choose clarification chip -> inspect editable draft (`Video streaming` generic disclosure), Low/Base/High ending forecast & assumptions; then test a multi-task sequence (`YouTube for 1 hour and Google Maps for 30 minutes on 4G, next charge in 2 hours, keep 15%`).
3. **Improve**: Test a `Simulated` adjustment (without violating critical navigation), apply & undo **Stay On App Controls**, and ask `"Stop unwanted apps in the background"` to verify the Android 14+ boundary + OS Settings guidance.
4. **Settings & Alerts**: Verify fresh-install Light default, switch Light/Dark/System themes and Reduced Motion, toggle opt-in Low Battery Alert (`POST_NOTIFICATIONS` requested contextually), send a test alert or inspect hysteresis/cooldown rules, and test SAF JSON/CSV export + **Clear All Local Data**.
5. **History**: Confirm post-horizon outcomes (`Matched plan`), inspect LORO personalization audit status, edit/delete any learned routine, and verify `Simulated` demo isolation.

---

## 4. Physical Device Setup for Unplugged Evaluation

Never run unplugged drain measurements over wired USB (USB charging invalidates discharge intervals):

1. Enable **Developer options** and **Wireless debugging** (or switch USB ADB via `adb tcpip 5555`).
2. Connect via `adb connect <phone-ip>:5555` and **unplug the USB cable completely**.
3. Disable Adaptive Brightness (`30% / 60% / 85%` fixed tiers) before running timed `15–20 min` plans saved to **History** and confirmed via `Matched plan`.

---

## 5. Known Limitations & On-Device LLM Status

- **Physical Handset Validation Pending:** Physical hardware calibration was not run on an attached device during host build verification (`adb devices -l` empty); physical `CHARGE_COUNTER` / `CURRENT_NOW` behavior, multi-run real-battery `MAE`/`RMSE`, thermal throttling, and real OEM `JobScheduler` deferral should be verified on a target Android phone.
- **Optional Local LLM Runtime:** By design, no `.litertlm` model weights or LiteRT-LM runtime AAR are bundled inside the APK (`runtimeVersion = "None bundled (deterministic fallback)"`), keeping binary size compact and behavior deterministic. `PortBackedLocalAssistantModel` enforces low-battery/thermal guardrails, timeout cancellation, and seamless fallback to `DeterministicRuleAssistantModel` until an arm64 LiteRT-LM runtime/artifact is optionally provisioned.
- **Confirmed-Plan Calibration & LORO Gate:** `alpha_dev` updates strictly from adherence-confirmed (`MATCHED_PLAN`), `COMPLETED_CLEAN`, unplugged intervals; context-bucket shrinkage and LORO validation metrics remain gated until `>= 4` confirmed non-overlapping runs accumulate.
- **Release Signing:** `app/android/app/build.gradle.kts` uses Gradle debug keys (`signingConfigs.getByName("debug")`) for prototype verification; configure a dedicated release keystore before Play Store distribution.
