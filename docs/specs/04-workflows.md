# User & System Workflows Specification: Stay On: A BatteryTwin (`SNH-AD-03`)

**Document ID:** `BT-WF-04`  
**App Name & Tagline:** **Stay On** (*A BatteryTwin*) — Launcher: `Stay On`  
**Event & Track:** SpectoV National Hackathon 2026 (`SNH'26`) — Track 3: App Development (`SNH-AD-03`: *BatteryTwin: Predictive Battery Intelligence*)  
**Upstream Baselines:**, [01-PRD.md](./01-PRD.md) (`BT-PRD-01`), [02-system-architecture.md](./02-system-architecture.md) (`BT-ARCH-02`), [03-TRD.md](./03-TRD.md) (`BT-TRD-03`)  
**Platform Capabilities Reference:** Grounded in [07-platform-capabilities.md](./07-platform-capabilities.md) and live Android/Apple documentation checked **December 5, 2026**.  
**Status:** Draft Workflow Specification (No source code written.)

---

## 1. Workflow Principles & Global Guardrails

1. **Zero Blocking Onboarding Permissions:** Core battery basics, mission planning, baseline comparison, What-If simulation, and **Stay On Saver Plan** start immediately without Usage Access, location, notification, or cloud account gates.
2. **Consistent Provenance & Honesty Badges:** Every visible UI value displays one of the six `ProvenanceKind` labels (`Measured (OS API)`, `Observed Proxy`, `User-Entered`, `Model Estimate`, `Simulated`, `Unavailable`) plus freshness status (`Fresh <= 5m`, `Aging 5–30m`, `Stale > 30m or interrupted`).
3. **Permitted-Only OS Transitions:** No workflow or diagram contains an automatic jump from BatteryTwin to toggling System Battery Saver, forcing other apps offline, or waking reliably on a sub-15-minute background timer.

---

## 2. Four Required Workflow Diagrams

> **Diagram Provenance & Color Legend:**  
> - **Mint Green (`#E3F5EC`):** `Measured (OS API)` states & direct own-app actions (`Stay On Saver`)  
> - **Amber (`#FFF4DE`):** `User-Entered` actions & manual System Settings handoffs  
> - **Violet (`#EDE9FE`):** `Model Estimate` calculations (`Stage 0` baseline, `Stage 1/2` forecast, calibration)  
> - **Pink (`#FCE7F3`):** `Simulated` scenarios / What-If counterfactuals (strictly blocked from calibration writes)  
> - **Slate (`#F1F5F9`):** Exceptions, denied permissions, `Unavailable` hardware, charging interrupts, cancellation & stale gaps

### 2.1 Main End-to-End User Journey

```mermaid
flowchart TD
    Launch["WF-01: First Launch\nLocal Privacy Notice (No Permission Gate!)"] --> Probe["Probe Capabilities & Read Snapshot\n(BatteryManager + PowerManager + Connectivity)"]

    Probe -->|"Charging / <2 unplugged pts"| ColdTTE["WF-02/03: Show SOC + Charging State;\nRemaining-Time = Unavailable / Cold Start"]
    Probe -->|"OEM omits CURRENT/ENERGY"| UnsupHW["WF-02: Mark missing gauges 'Unavailable';\nContinue on CAPACITY % + timestamps"]
    Probe -->|"Fresh Unplugged Samples"| BasicsOK["WF-02/03/04: Everyday Basics Card\nSOC, Saver badge, TTE Range, Evidence Cues"]

    ColdTTE --> MissionEntry
    UnsupHW --> MissionEntry
    BasicsOK --> MissionEntry

    MissionEntry["WF-05: Flagship Mission Planner\nPreset (90m Nav+Cam+Vid) or Custom Tasks,\nNext Charge Time, Reserve %, Signal/Bright Context"] -->|User cancels edit| BasicsOK
    MissionEntry -->|"Missing Calibration (N_cal = 0)"| UncalNote["WF-06: Widen Low/High Uncertainty Band\n('Uncalibrated Device Prior')"]
    MissionEntry -->|"Stale >30m Baseline"| StaleNote["WF-06: Widen Prior + Flag Conventional\nBaseline Stale / Low Confidence"]
    MissionEntry -->|"Live or Calibrated"| ForecastOK["WF-06: Dual Trajectory Chart\nConventional Baseline vs Twin Low/Base/High +\nQualitative Risk Band & Driver Shares"]

    UncalNote --> ForecastOK
    StaleNote --> ForecastOK

    ForecastOK -->|Comfortable| SaveOrDone["Commit Plan or Return to Basics"]
    ForecastOK -->|"Tight Margin / At Risk / Unlikely"| WhatIf["WF-07: What-If Sandbox (Simulated)\nTest 4K->1080p, Brightness Cap, Offline Maps"]

    WhatIf -->|User cancels What-If| ForecastOK
    WhatIf --> ActionChoice{"Choose Safe Action"}

    ActionChoice -->|"WF-09: Stay On Saver (Direct)"| SelfSave["Apply Own-App Policy Immediately\n(60s poll, pause motion, defer own sync)"]
    ActionChoice -->|"WF-08: System Battery Saver (Handoff)"| OSIntent{"resolveActivity OK?"}
    OSIntent -->|Yes| ManualSettings["Open OS Battery Saver Screen\n(User manually toggles -> onResume re-reads)"]
    OSIntent -->|No / OEM Blocked| ManualGuide["Show OEM Fallback Guide Text"]
    ActionChoice -->|"WF-10: Opt-In P1 Check-In / Usage"| OptPerm{"Permission Granted?"}
    OptPerm -->|Denied| OptFallback["100% Manual Plan Continues (Zero Nag)"]
    OptPerm -->|Granted| OptActive["Enable Optional Routine Prior / Alert"]

    SelfSave --> ResumeLoop["WF-11: Background / Resume Audit\n(Stale/Charging Gaps Quarantine Calibration)"]
    ManualSettings --> ResumeLoop
    ManualGuide --> ResumeLoop
    OptFallback --> ResumeLoop
    OptActive --> ResumeLoop
    SaveOrDone --> ResumeLoop

    classDef measured fill:#E3F5EC,stroke:#1E6F50,color:#111111
    classDef user fill:#FFF4DE,stroke:#9A6700,color:#111111
    classDef model fill:#EDE9FE,stroke:#5B21B6,color:#111111
    classDef sim fill:#FCE7F3,stroke:#9D174D,color:#111111
    classDef exc fill:#F1F5F9,stroke:#475569,color:#111111

    class Launch,Probe,BasicsOK,SelfSave measured
    class MissionEntry,ManualSettings,OptActive user
    class ForecastOK,UncalNote,StaleNote,SaveOrDone model
    class WhatIf sim
    class ColdTTE,UnsupHW,OSIntent,ManualGuide,OptPerm,OptFallback,ResumeLoop,ActionChoice exc
```

*Explanation:* Users reach Everyday Basics and the Flagship Mission Twin without permission walls. Unsupported hardware, charging state, `N_cal = 0`, stale baselines, denied optional permissions, unsupported Settings intents, and cancellations all branch into functional, honest fallbacks.

---

### 2.2 Mission Forecast Sequence (UI -> Telemetry Adapter -> Model -> Local Store)

```mermaid
sequenceDiagram
    autonumber
    actor User
    participant UI as Mission & Forecast UI
    participant Port as TelemetryPort (Live or Replay)
    participant Kotlin as Android Kotlin Adapter
    participant Store as Local SQLite Store
    participant Model as Stage 0/1/2 Forecast & Policy

    User->>UI: Tap "Forecast Mission" (Preset or Edited Segments + Next Charge + Reserve %)
    alt Live Phone Mode
        UI->>Port: fetchCurrentSnapshot(LIVE_DEVICE)
        Port->>Kotlin: getSnapshot()
        Kotlin-->>Port: Snapshot (SOC, PlugState, Temp, Thermal, PowerSave, Null Sentinels->Unavailable)
    else Replay Mode (Simulated)
        UI->>Port: fetchCurrentSnapshot(REPLAY_SCENARIO)
        Port-->>UI: Simulated Snapshot (isCalibrationEligible = false)
    end

    UI->>Store: loadCalibrationState() + loadTrailingUnpluggedSnapshots(30m)
    Store-->>UI: CalibrationState (N_cal, alpha_dev) + trailingSnapshots

    alt Phone Currently Charging OR No Fresh Unplugged Samples
        Model-->>Model: Stage 0 Baseline = Unavailable/Insufficient; use neutral note
    else >=2 Fresh Unplugged Samples
        Model-->>Model: Compute Stage 0 EWMA Linear Rate r_recent
    end

    alt Calibration N_cal == 0 OR Baseline Stale (>30m gap)
        Model-->>Model: Stage 2 widens epistemic sigma_prior & flags Uncalibrated/Stale
    else Calibrated & Fresh
        Model-->>Model: Apply alpha_dev & narrower calibrated bounds
    end

    Model->>Model: Run Stage 1 Subsystem Sum + Thermal/Low-SOC + Rank Safe Policies (<5 ms)
    Model-->>UI: MissionForecastResult (Low/Base/High, RiskBand, BaselineCurve, Policies)
    UI-->>User: Render Dual Chart + Uncertainty Explanation + Provenance Pills

    opt User Saves Mission (skips if User cancels/edits away)
        User->>UI: Tap "Save Mission Plan"
        alt Source == LIVE_DEVICE
            UI->>Store: insertMissionPlan(plan, baselineRef, isSimulated=false)
        else Source == REPLAY_SCENARIO
            UI->>Store: saveInReplayHistoryOnly(isSimulated=true; NEVER alters calibration)
        end
        Store-->>UI: Persisted confirmation
    end
```

*Explanation:* Sequence separates live hardware reads from simulated replays, isolates charging/stale/cold-start conditions inside the domain model before rendering charts, and ensures user cancellation leaves local calibration untouched.

---

### 2.3 Battery Saver Recommendation & User-Return Flow

```mermaid
flowchart TD
    Obs["Telemetry Read: PowerManager.isPowerSaveMode"] --> StateBranch{"OS Battery Saver State?"}

    StateBranch -->|"ON (true)"| StateOn["UI Badge: 'System Battery Saver: ON (Measured)'\nDo NOT prompt to enable again;\nSuggest enabling Stay On Saver if OFF"]
    StateBranch -->|"OFF (false)"| StateOff["UI Badge: 'System Battery Saver: OFF (Measured)'\nOffer Two Distinct Options Below"]
    StateBranch -->|"Unknown / API Error"| StateUnk["UI Badge: 'System Battery Saver: Unavailable'"]

    StateOff --> Choice{"User Action"}
    Choice -->|"Option 1: Stay On Saver (Direct)"| SelfExec["Directly changes OWN app only:\n• Foreground poll 10s -> 60s\n• Pause chart animations\n• Own background work requires charging"]
    Choice -->|"Option 2: Review System Battery Saver"| IntentProbe{"PackageManager.resolveActivity(\nACTION_BATTERY_SAVER_SETTINGS)?"}

    IntentProbe -->|"Supported"| LaunchOS["Start Android Battery Saver Settings\n(App CANNOT silently flip OS switch)"]
    IntentProbe -->|"Unsupported on OEM ROM"| FallbackTxt["Show Manual Path:\nSettings -> Battery -> Battery Saver"]

    LaunchOS --> UserAct{"User Choice Inside OS Settings"}
    UserAct -->|"User turns System Saver ON"| ReturnRecheck["User returns -> Lifecycle onResume()"]
    UserAct -->|"User cancels / leaves OFF"| ReturnRecheck

    ReturnRecheck --> ReQuery["Re-query PowerManager.isPowerSaveMode\n(No assumed change!)"]
    ReQuery -->|"Now ON"| StateOn
    ReQuery -->|"Still OFF"| RemainOff["Show 'System Battery Saver remains OFF'\n+ offer Stay On Saver instead"]

    classDef measured fill:#E3F5EC,stroke:#1E6F50,color:#111111
    classDef user fill:#FFF4DE,stroke:#9A6700,color:#111111
    classDef exc fill:#F1F5F9,stroke:#475569,color:#111111

    class Obs,SelfExec,ReQuery measured
    class StateOn,LaunchOS,UserAct user
    class StateBranch,StateOff,StateUnk,Choice,IntentProbe,FallbackTxt,ReturnRecheck,RemainOff exc
```

*Explanation:* No edge automatically switches System Battery Saver. BatteryTwin offers direct self-throttling alongside an availability-checked OS Settings handoff and always re-reads `isPowerSaveMode` upon user return rather than assuming they toggled it.

---

### 2.4 App Lifecycle, Data Freshness & Interrupted Mission State Machine

```mermaid
stateDiagram-v2
    [*] --> ForegroundActive : Launch / Resume

    state ForegroundActive {
        [*] --> CheckFreshness
        CheckFreshness --> LiveNormal : Fresh (<=5m) & Self-Saver OFF (10s poll)
        CheckFreshness --> LiveSelfSaver : Self-Saver ON or OS Saver ON (60s poll)
        LiveNormal --> ActiveMissionCheck : Optional P1 User Opts In
        ActiveMissionCheck --> LiveNormal : Stopped or Completed
    }

    ForegroundActive --> BackgroundIdle : onPause / User Switches Apps (Cancel 10s/60s timer & receiver immediately)
    BackgroundIdle --> SchedulerWake : Optional >=15m JobScheduler / WorkManager
    SchedulerWake --> BackgroundIdle : Deferred indefinitely by Doze / OEM OR captures 1 snapshot

    BackgroundIdle --> ProcessStopped : OS Kills Process or Device Reboots

    BackgroundIdle --> OnResumeAudit : User Returns to App
    ProcessStopped --> OnResumeAudit : User Reopens App

    state OnResumeAudit {
        [*] --> InspectInterval
        InspectInterval --> InterruptedByCharge : Plugged/Charging detected between T1..T2
        InspectInterval --> StaleGap : Gap > 30m (OS scheduler delayed) OR Reboot occurred
        InspectInterval --> MissingGauge : Capacity-only & delta < 1% or dt < 15m
        InspectInterval --> CleanDischarge : Live + Continuously Unplugged + Fresh Gap + Qualifying Delta

        InterruptedByCharge --> MarkMissionReset : Skip calibration update; log 'Charged mid-window'; update Basics SOC
        StaleGap --> MarkStale : Stamp 'Stale'; skip alpha_dev update; widen forecast band
        MissingGauge --> HoldPrior : Wait for measurable delta before alpha_dev update
        CleanDischarge --> UpdateCalibration : Compute observed vs predicted dSOC; EWMA update alpha_dev; log Evidence
    }

    MarkMissionReset --> ForegroundActive
    MarkStale --> ForegroundActive
    HoldPrior --> ForegroundActive
    UpdateCalibration --> ForegroundActive
```

*Explanation:* Background execution is explicitly non-guaranteed (`JobScheduler`/`WorkManager` `>= 15m`, Doze-deferrable). Charging mid-mission, OS scheduler delays (`>30m`), reboots, and tiny unresolved `%` steps all bypass calibration updates cleanly instead of corrupting `alpha_dev`.

---

## 3. Detailed Specification of All 12 Core Workflows

### WF-01: First Launch & Privacy Onboarding (No Permission Gate)
- **Actor & Trigger:** New User taps app icon (cold start, empty SQLite DB).
- **Preconditions:** Zero stored snapshots (`N_cal = 0`); no dangerous runtime permissions granted.
- **Input Signals & Permissions:** `BatteryManager` + `PowerManager` + `ConnectivityManager` (`ACCESS_NETWORK_STATE` install-time only; **0 runtime prompts**).
- **App & System Actions:** Initialize SQLite (`batterytwin.db`), run `CapabilityProber`, capture initial `TelemetrySnapshot`, persist coarse device capability record (zero IMEI/serial/Ad-ID), display concise 1-card local privacy summary (*"All telemetry stays on your phone; works offline; missing hardware metrics are marked Unavailable"*), and route directly to the Basics + Mission Twin home shell.
- **Stored Records:** `calibration_profiles` initialized (`alpha_dev = 1.0`, `N_cal = 0`); 1st row in `battery_samples` (if `LIVE_DEVICE`).
- **Visible State:** Live SOC (`Measured (OS API)`), Capability summary chip (e.g., `"Fuel gauge: ChargeCounter Active"` or `"SOC %-only mode"`), `"Uncalibrated device prior"` banner, CTA to load `"90-min Nav + Camera + Video"` mission.
- **Failure / Recovery:** If `CapabilityProber` hits a vendor null/`MIN_VALUE`, map fields to `Unavailable` without blocking launch. If SQLite open fails, fall back cleanly to in-memory session state with non-blocking toast error.
- **Accessibility:** Screen-reader focus starts on heading; `>= 48 dp` `"Continue / Get Started"` button; color + text status pills.
- **Analytics / Logging:** Local non-PII diagnostic ring logs capability flags (`supportsChargeCounter=true/false`) only; zero external analytics.

### WF-02: Everyday Battery Overview, Refresh, Stale Timestamp, Unavailable Telemetry & Charging State
- **Actor & Trigger:** User opens Basics Overview tab, pulls to refresh, or returns after background delay.
- **Preconditions:** App resumed (`onResume`).
- **Input Signals & Permissions:** `BATTERY_PROPERTY_CAPACITY`, `CHARGE_COUNTER`, `CURRENT_NOW`, `EXTRA_VOLTAGE`, `EXTRA_TEMPERATURE`, `EXTRA_HEALTH`, `EXTRA_CYCLE_COUNT` (API 34+), `getCurrentThermalStatus()` (API 29+), `isPowerSaveMode`; `None` dangerous perms.
- **App & System Actions:** Poll fresh `TelemetrySnapshot`, compute `age = now - previousSampleTs` and `FreshnessState`, suppress raw sentinel `0`/`MIN_VALUE`, update UI cards.
- **Stored Records:** Append `battery_samples` row (`is_calibration_eligible` evaluated) if `dt >= 10 s` or state/SOC changed.
- **Visible State:**
  - Normal: SOC `%`, Voltage `mV`, Temp `°C`, Thermal badge (`None`–`Severe`), `System Battery Saver: ON/OFF`, timestamp (`"Updated just now"`), all tagged `Measured (OS API)`.
  - Charging: `"Charging (AC/USB/Wireless) — Unplugged drain baseline paused"` badge.
  - Unavailable field: Explicitly prints `"Unavailable"` (never `0 mW`).
  - Stale after gap: Amber banner `"Last sample 2h 15m ago — stale"` with manual Refresh button.
- **Failure / Recovery:** If `CURRENT_NOW` flips sign erratically during transition, hide derived instant Watts (`Unavailable`) while keeping SOC/voltage visible.
- **Accessibility:** Semantic labels read unit names (`"Battery 42 percent, Measured OS API"`), numeric tabular alignment, non-color icons (`charging bolt`, `stale clock`).
- **Analytics / Logging:** Log sentinel counts cleanly in memory ring buffer; zero raw device IDs.

### WF-03: Remaining-Time Estimate (Recent Observations + Cold-Start Fallback + Confidence)
- **Actor & Trigger:** System evaluates Basics Foundation TTE card whenever Basics or Forecast loads.
- **Preconditions:** Trailing `battery_samples` read from local SQLite.
- **Input Signals & Permissions:** Trailing 10–30 min `LIVE_DEVICE` unplugged snapshots (`socPct`, optional `chargeCounterUah`, `capturedAtEpochMs`); `None` extra permissions.
- **App & System Actions:** Check continuity (same boot session, continuously unplugged, `age <= 30 min`, spanning `>= 3 min` with valid `CHARGE_COUNTER` or `>= 10 min` + `>= 1%–2%` drop on `%`-only hardware). If valid, run `BaselinePredictor` (`Stage 0`) to compute EWMA rate $r_{\text{recent}}$ and **Low–High remaining-time range** until `reserveSocPct` (or `0%`).
- **Stored Records:** None (computed synchronously in memory).
- **Visible State:**
  - Evidence sufficient: `"~3h 40m – 4h 30m est. (Model Estimate · Fresh 2m ago · Medium Confidence)"`.
  - Cold start / charging / stale / tiny sample: Explicitly suppresses point estimate (`"Remaining-time range: Unavailable — phone is charging or needs >=10 min of fresh unplugged data. Plan a Mission below for an active forecast."`).
- **Failure / Recovery:** Extreme rate noise (`r_recent < 0.5%/h` or `> 45%/h`) triggers wider range + `"Low Confidence — volatile short window"`.
- **Accessibility:** Single concise accessibility string reading both range and confidence reason.
- **Analytics / Logging:** Never logs inferred TTE off-device.

### WF-04: "Why Is My Battery Draining?" Evidence Explanation (Uncertain App Attribution)
- **Actor & Trigger:** User taps `"Why is drain high?"` / inspects Basics Drain Drivers card.
- **Preconditions:** Recent `TelemetrySnapshot` delta or elevated drain slope exists.
- **Input Signals & Permissions:** Whole-device thermal status, battery temperature (`> 36°C`), active `NetworkTransport` (`Cellular` vs `Wi-Fi`), current/discharge slope vs `alpha_dev`, and *only if P1 opted in* coarse screen-on proxy (`UsageStatsManager`); zero mandatory perms.
- **App & System Actions:** Inspect observable physical correlates rather than claiming third-party app Watt-hours (respecting *eDoctor*/*Carat* limits). Rank observed cues and emit cautious copy.
- **Stored Records:** Read-only query over last 30–60 min snapshots.
- **Visible State:** Renders an evidence card titled **"Signals Associated With Higher Recent Drain"** (`Model Estimate` / `Observed Proxy`) listing concrete signals (e.g., `"Elevated temperature (38.2°C) + active cellular radio + high discharge rate"`), plus explicit info chip: *"Android limits third-party per-app Watt-hour metering; use System Settings -> Battery Usage for OS per-app estimates."*
- **Failure / Recovery:** On cold start (`<2` samples) or charging, shows `"Not enough recent unplugged activity to summarize drain signals"` instead of guessing culprits.
- **Accessibility:** Bullet list with plain-English cause chips (`High Temp`, `Cellular Active`, `Heavy Load`) + disclosure tooltip >= 48 dp.
- **Analytics / Logging:** Never reads or logs installed package names in core path.

### WF-05: Create / Edit / Delete Mission (Tasks, Durations, Next Charge, Reserve, Context)
- **Actor & Trigger:** User opens Mission Planner tab, selects a preset (`90-min Nav + Camera + Video`, `Weak 5G Commute`, `Evening Streaming/Gaming`), or creates/edits/deletes a custom mission.
- **Preconditions:** None (works offline, even while charging or `N_cal = 0`).
- **Input Signals & Permissions:** User inputs (`User-Entered`): task type (`Navigation`, `Camera/Video`, `Streaming`, `Social/Browsing`, `Audio/Call`, `Standby`), duration (`5–720 min`), priority (`Critical`/`Normal`/`Deferrable`), brightness tier (`Low`/`Medium`/`High`), network/signal assumption (`Wi-Fi Good`, `4G Good`, `5G Good`, `Cellular Weak/Retrying`, `Offline`), camera tier (`Photo`/`1080p`/`4K`), `next_charge_time` (or horizon minutes), `reserve_soc` (`5%–30%`, default `15%`), ambient thermal assumption. `None` permissions.
- **App & System Actions:** Validate total task duration (`<= horizon`; auto-pad remainder as `Standby` up to `next_charge_time` with confirmation badge, or allow extending horizon), map segments via `MissionCatalog`, save or delete in SQLite (`missions` + `mission_segments`).
- **Stored Records:** `missions` + `mission_segments` rows (`is_preset` flag).
- **Visible State:** Ordered timeline cards with task icons, priority badge, mode chips, total duration vs `next_charge_time` bar, and reserve marker. Deleting a custom mission requires a lightweight undo snackbar (`5 s` Undo).
- **Failure / Recovery:** If `next_charge_time <= now` or `duration == 0`, inline validation error prevents running forecast until corrected; `"Reset to Official 90-Min Preset"` recovers immediately. Cancellation discards unsaved edits back to prior saved draft.
- **Accessibility:** Stepper buttons (`+15 min / -15 min`, `48 dp`) alongside sliders so motor/screen-reader users don't struggle with fine slider drags.
- **Analytics / Logging:** Mission segments saved strictly locally; zero cloud sync.

### WF-06: Mission Forecast & Comparison With Conventional Baseline
- **Actor & Trigger:** User completes Mission Planner (`"Run Twin Forecast"`) or changes any mission parameter.
- **Preconditions:** Valid `MissionPlan` + latest `TelemetrySnapshot` (Live or Replay).
- **Input Signals & Permissions:** Latest `TelemetrySnapshot`, `DeviceCapabilityProfile`, `CalibrationState`, trailing unplugged snapshots; `None` permissions.
- **App & System Actions:** Run `BaselinePredictor` (`Stage 0`) + `ForecastEngine` (`Stage 1/2`) off UI frame (`< 5 ms` Dart sync/isolate), generating `Low / Base / High` trajectory points, `Baseline` linear trajectory, `RiskBand`, subsystem driver shares (`Display`, `Radio+Tail`, `Camera/Video`, `Compute`, `GPS`, `Thermal/Low-SOC`), and uncertainty explanations.
- **Stored Records:** Forecast summary cached in UI state; persisted only when user commits/saves plan or triggers timed evaluation run.
- **Visible State:**
  - **Decision Header:** Text + Icon + Color badge (`Comfortable` / `Tight Margin` / `At Risk` / `Unlikely`) + `Low% – Base% – High%` ending SOC vs `Reserve%`.
  - **Dual Comparison Chart:** Solid/dashed `Conventional Baseline (Model Estimate)` line vs Violet `BatteryTwin Base` line + shaded `Low–High` uncertainty fan + dashed horizontal `Reserve` line.
  - **Divergence Callout:** Plain-English reason why Baseline and Twin disagree (e.g., *"Phone was idle recently (slow baseline drain), but upcoming 4K Video + Weak 5G increases load substantially"*).
  - **Uncertainty Reason Box:** Lists `N_cal = 0`, stale samples, `%`-only hardware, or weak cellular variance if active.
- **Failure / Recovery:** If currently charging, forecasts forward starting from `Current SOC` assuming user unplugs at mission start (`"Starting from current 38% assuming you unplug now"`). If `TelemetrySnapshot` failed completely, prompts switching to `Replay` mode cleanly.
- **Accessibility:** Spoken summary of `Baseline ending SOC` vs `Twin Low–High range` and `RiskBand` (`data-table fallback toggle` beneath chart for screen readers).
- **Analytics / Logging:** Local timing counter only (`forecastMs`); zero remote telemetry.

### WF-07: What-If Scenario & Ranked Recommendation Selection (Simulated Labels & Tradeoffs)
- **Actor & Trigger:** User visits What-If / Adapt tab or taps `"Explore Safe Tradeoffs"` when mission is `Tight Margin` / `At Risk` / `Unlikely`.
- **Preconditions:** Active `MissionForecastResult`.
- **Input Signals & Permissions:** Active `MissionPlan`, user counterfactual toggles (`1080p vs 4K`, `Brightness 55% vs 85%`, `Offline Maps / Wi-Fi Upload Deferral`, `Defer Normal/Deferrable Tasks`, `Enable Stay On Saver`), `Simulated` provenance tag; `None` permissions.
- **App & System Actions:** `PolicyEngine` ranks least-disruptive changes protecting `Critical` tasks last. Re-runs `ForecastEngine` instantaneously (`< 200 ms`) comparing `Original Twin` vs `Simulated Adapted Twin` vs `Baseline`, tagging all counterfactual outputs `ProvenanceKind.simulated`.
- **Stored Records:** Counterfactual preview stays transient in memory unless user taps `"Adopt Tradeoff Plan"`, saving `recommendation_decisions` row (`action_tier = 'SIMULATED_USER_PLAN'`) linked to `forecast_runs` (`is_simulated = 1`) cleanly separated from measured calibration.
- **Visible State:**
  - Every card shows **`Simulated`** badge, **Benefit Direction** (`"Substantial / Modest reduction in modeled draw"`, qualitative shift e.g. `At Risk -> Tight Margin`, plus modeled `Base` shift labeled `"Simulated"`—never unvalidated `"Save X%"` or `"84% success probability"` claims), **Confidence** (`Low`/`Medium`/`High`), **Quality Tradeoff** (*"Lower video sharpness; navigation GPS untouched"*), and **Control Type** (`Direct In-App`, `Settings Handoff`, or `Plan Change Only`).
  - One-tap **Reset / Undo** restores original scenario immediately.
- **Failure / Recovery:** If all tasks are `Critical` and no reduction is possible, explicitly displays `"No low-impact task cuts remain — consider charging briefly before departure or lowering safety reserve"` rather than inventing savings.
- **Accessibility:** Standard `SwitchListTile` / toggle chips (`>= 48 dp`) with explicit `"Simulated outcome"` announcement.
- **Analytics / Logging:** Never writes simulated counterfactuals into `calibration_profiles` or real `battery_samples`.

### WF-08: System Battery Saver Observer & Supported OS Settings Handoff
- **Actor & Trigger:** User checks System Battery Saver card or taps `"Open System Battery Saver Settings"`.
- **Preconditions:** Android API 26+.
- **Input Signals & Permissions:** `PowerManager.isPowerSaveMode` + `ACTION_POWER_SAVE_MODE_CHANGED` broadcast + `PackageManager.resolveActivity(Settings.ACTION_BATTERY_SAVER_SETTINGS)`; `None` permissions.
- **App & System Actions:**
  1. Read real `isPowerSaveMode`. If `true`, do not prompt to enable it; align recommended UI cues cleanly.
  2. If `false` and user taps `"Open System Battery Saver Settings"`, Kotlin verifies `resolveActivity`. If non-null, launches Android Settings UI (`startActivity`).
  3. On return (`onResume`), BatteryTwin **re-queries `isPowerSaveMode`** without assuming the user toggled it.
- **Stored Records:** None required (latest state reflected in snapshot/UI).
- **Visible State:** Card explicitly clarifies: *"System Battery Saver is controlled by Android OS. BatteryTwin cannot toggle it automatically."* Shows real `ON` / `OFF` / `Unavailable` state after return (`"System Battery Saver is now ON"` or `"Remains OFF — Stay On Saver is still available below"`).
- **Failure / Recovery:** If OEM ROM stripped `ACTION_BATTERY_SAVER_SETTINGS` (`resolveActivity == null`), displays `"Unable to open directly on this device — open Settings -> Battery -> Battery Saver manually"`. If user presses Back inside OS Settings without toggling, `onResume` reports accurate `OFF` state with zero nagging.
- **Accessibility:** Clear label distinguishing `"Android System Battery Saver (opens OS Settings)"` from `"Stay On Saver Plan (inside this app)"`.
- **Analytics / Logging:** Local diagnostics log only whether Intent resolved (`resolved=true/false`).

### WF-09: BatteryTwin's Own Saver Policy (`Stay On Saver Plan`)
- **Actor & Trigger:** User toggles `"Enable Stay On Saver"` inside Policy / Basics view (or confirms prompt after turning on OS Battery Saver).
- **Preconditions:** None.
- **Input Signals & Permissions:** Current `BatteryTwinSaverConfig`, active foreground polling timer, `JobScheduler`/`WorkManager` status; `None` permissions.
- **App & System Actions:** Immediately updates `shared_preferences` (`self_saver_enabled = true`) and invokes Kotlin channel `setSelfPollingMode(SAVER)` + `updateSelfWorkConstraints(requiresCharging = true)`:
  1. Slows BatteryTwin's own foreground UI polling interval from `10 s` to `60 s`.
  2. Sets reduced-motion flag pausing chart/pulse animations.
  3. Defers BatteryTwin's own opportunistic background check-ins (`JobScheduler`/`WorkManager`) until `requiresCharging = true`.
  4. If optional P1 own-app location were ever active, downgrades BatteryTwin's own priority to Balanced/Off.
- **Stored Records:** `shared_preferences` (`self_saver_enabled`); local policy event note (`executedAt`, `tier = DIRECT_SELF_CONTROL`) for Evidence transparency & **Undo**.
- **Visible State:** Active Mint Green badge `"Stay On Saver: ON (Affects BatteryTwin app only)"` listing the exact active app-internal changes (`Poll: 60s · Animations: Reduced · Background check-in: Charging-only`), plus one-tap **Turn Off / Undo**.
- **Failure / Recovery:** Never fails on OS permissions since it strictly governs BatteryTwin itself; rollback is instantaneous.
- **Accessibility:** Toggle switch >= 48 dp with explicit description of scope (`"Controls only BatteryTwin's own polling and animations"`).
- **Analytics / Logging:** Logs transition (`NORMAL -> SAVER`) locally only.

### WF-10: Optional Access Denied or Unavailable (If Any P1 Permission Enabled Later)
- **Actor & Trigger:** User opens optional Privacy / Routine Setup drawer and either denies or has OEM-blocked optional `PACKAGE_USAGE_STATS` (Usage Access, P1) or `POST_NOTIFICATIONS` (Android 13+ active check-in alert, P1).
- **Preconditions:** P0 core never reaches this flow automatically; strictly user-initiated from Settings/Privacy card.
- **Input Signals & Permissions:** Permission check result (`DENIED`, `PERMANENTLY_DENIED`, `UNAVAILABLE_ON_OEM`).
- **App & System Actions:** If user declines OS prompt or returns from `ACTION_USAGE_ACCESS_SETTINGS` without toggling access, immediately record non-blocking fallback state and hide P1 routine pre-fill / notification alert without re-prompting automatically.
- **Stored Records:** `shared_preferences` (`optional_usage_declined = true`, `optional_notif_declined = true`) so app never nags again.
- **Visible State:** Subtle muted status `"Optional Usage Access: Off — Manual & preset mission planner active"` or `"Notifications Off — Check progress inside the app"`.
- **Failure / Recovery:** Zero impact on P0 features (`Live Basics`, `Mission Planner`, `Baseline vs Twin`, `What-If`, `Stay On Saver`, `Evidence Trace`).
- **Accessibility:** Clear status text; secondary optional `"Open Settings"` button if user ever changes mind.
- **Analytics / Logging:** Never inspects installed app packages when denied; logs boolean status only.

### WF-11: App Pause / Termination / Restart, OS Scheduler Delay, Stale Observations & Resume
- **Actor & Trigger:** User backgrounds app (`onPause`), switches apps, OS kills process/reboots, or `JobScheduler`/`WorkManager` wakes opportunistically (or is delayed hours by Doze) -> User resumes app.
- **Preconditions:** Prior snapshot exists in `battery_samples` (timestamp $T_1$, SOC, `plugSource`).
- **Input Signals & Permissions:** Current `TelemetrySnapshot` ($T_2$), monotonic `elapsedRealtimeMs`, last snapshot from SQLite; `ACCESS_NETWORK_STATE` + optional `RECEIVE_BOOT_COMPLETED`.
- **App & System Actions:**
  - *On Pause:* Immediately stop Dart poll timer & unregister Android `BroadcastReceiver` via `EventChannel.onCancel()` (`0` wakelocks held).
  - *While Backgrounded:* `JobScheduler`/`WorkManager` (`>= 15 min`) may or may not fire depending on Doze / App Standby Buckets.
  - *On Resume ($T_2$):* Audit interval $[T_1, T_2]$:
    1. If **plugged/charging occurred** at $T_1$, $T_2$, or during interval -> **Skip calibration**; stamp `"Charging session reset"`.
    2. If **$T_2 - T_1 > 30\text{ min}$ (`STALE`)** or **`elapsedRealtimeMs` jumped backwards (reboot)** or **$T_2 - T_1 > 120\text{ min}$** -> Stamp **`STALE`**, skip `alpha_dev` update, widen forecast uncertainty band.
    3. If **continuously unplugged, `LIVE_DEVICE`, $5\text{–}15\text{ min} \le \Delta t \le 120\text{ min}$, and an explicit user-saved plan horizon has elapsed cleanly** -> Record `observed_end_soc_pct`, `observed_delta_soc_pct`, `end_sample_id`, and `validation_status = COMPLETED_CLEAN` with `activity_adherence = UNCONFIRMED`. Do **not** auto-calibrate `alpha_dev` on passive/unconfirmed windows! Calibration (`alpha_dev`, `N_cal`) runs **only** after the user explicitly confirms `Matched plan` (`Partly matched`, `Different activity`, and `I don't know` remain visible in History without calibrating).
- **Stored Records:** Updated `forecast_runs` (`observed_*`, `end_sample_id`, `activity_adherence`); `calibration_profiles` updates only after explicit `Matched plan` confirmation when floor checks pass; skip reason logged locally otherwise.
- **Visible State:** Top freshness chip updates accurately (`"Resumed after 3h 10m background gap — calibration paused on stale window"` or `"Updated device factor alpha_dev from recent 18m unplugged run"`).
- **Failure / Recovery:** Interrupted active missions never crash; user can restart or update mission horizon from current live SOC seamlessly.
- **Accessibility:** Live region announces critical freshness warnings once on resume (not repetitively).
- **Analytics / Logging:** Logs skip reason (`GAP_STALE`, `CHARGING_BREAK`, `BELOW_QUANTIZATION_FLOOR`) locally without PII.

### WF-12: Clear Local Data, Optional User-Approved Export & Privacy Controls
- **Actor & Trigger:** User opens Privacy & Evidence Trace tab and taps `"Export Evidence Trace"` or `"Clear All Local Data"`.
- **Preconditions:** Local SQLite DB contains stored snapshots, missions, or evaluation evidence.
- **Input Signals & Permissions:** User confirmation tap; Android Storage Access Framework / `ACTION_SEND` share intent (`None` storage permissions on API 29+!).
- **App & System Actions:**
  - *Export (only on explicit user tap):* Serialize sanitized summary (`EvidenceRecord`s + `DeviceCapabilityProfile` coarse class + `ProvenanceKind` labels; zero IMEI/serial/Ad-ID/SSID/location) to JSON or CSV and invoke Android Share Sheet / SAF file save.
  - *Clear All Local Data:* Prompt single confirmation dialog (`"Erase all stored battery history, saved missions, and reset device calibration α_dev?"`); on confirm, run atomic SQLite `DELETE` across `recommendation_decisions`, `forecast_runs`, `mission_segments`, `missions`, `battery_samples`, reset `calibration_profiles` (`alpha_dev = 1.0`, `N_cal = 0`), clear `shared_preferences`, and capture a fresh current snapshot cleanly.
- **Stored Records:** Tables truncated; preferences reset.
- **Visible State:** Explicit `"All local history cleared · Calibration reset to N_cal = 0 (Uncalibrated prior)"` snackbar & refreshed dashboard badges.
- **Failure / Recovery:** If Share/SAF export fails or user cancels OS Share Sheet, local DB remains intact and `"Export canceled — local records unchanged"` appears.
- **Accessibility:** Destructive `"Clear All Local Data"` uses high-contrast coral outline, `>= 48 dp` target, and confirmation dialog preventing accidental tap.
- **Analytics / Logging:** Clear-data also wipes the local diagnostic ring buffer cleanly.

---

## 4. Research-to-Workflow Traceability Table

All eight Prompt-04 papers below were inspected at full-text level (`2026-12-05`; see):

| Paper & Access Level | Platform / Data & Method | Verified Key Finding | Limitation / Privileged Boundary | Workflow or Explanatory State Justified |
|---|---|---|---|---|
| **Ma et al. (2013) — *eDoctor*** (*Full Text, Local PDF*) | 213 forum issues + 31-user Android study (`26` devices, `6,274 h`, `50` ABD cases); execution phases via CPU-normalized `RUV` + app update/install correlation. | **Only 32% (16/50)** of abnormal drain culprits ranked `#1` in Android's top battery list (`42%` ranked $\ge 4$); execution-phase context (`94%` diagnosis vs `72%` RTV). | Relied on `BatteryStats` hooks & custom ROM config writes (`SharedPreferences` injection). | **WF-04:** Forbids blaming the `#1` foreground app; motivates cautious *"signals associated with higher drain"* wording instead of deterministic app blame. |
| **Oliner et al. (2013) — *Carat*** (*Full Text, Local PDF*) | `560k+` installs (`409k` diagnosed iOS/Android); conditional drain-rate distributions + *a priori* slice for 5% iOS steps + MCAD trees (`95.2%` within 95% CIs). | Single-phone telemetry cannot separate intrinsic hogs from bugs cleanly; reporting **confidence bounds** drives user trust. | Needed massive cloud community cohort; cannot disambiguate co-occurring apps locally. | **WF-03, WF-04, WF-06, WF-07:** Justifies explicit **confidence labels (`Low`/`Medium`/`High`)**, wide intervals on sparse/coarse `%` data, and tradeoff cards rather than deterministic promises. |
| **Li et al. (2020)** (*Full Text, Online PDF*) | 171 energy bugs across 27 apps + GUI tests of 89 open-source Android apps across Normal, Network Fail, and Flight Mode. | **25.0%** of real bugs and **37.3% (31/83)** of detected issues triggered **only under Network Fail / Flight Mode**, doubling energy cost. | Offline developer test harness; not a live consumer monitor. | **WF-05, WF-06, WF-07:** Justifies **Weak/Retrying Signal Quality** as a first-class Mission context input and offline/Wi-Fi prep recommendations in What-If. |
| **Pathak et al. (2012) — *Eprof*** (*Full Text, Online PDF*) | Android 2.x (`HTC Passion/Magic`) & WM6.5 (`21` apps); syscall FSM + call-stack + last-trigger accounting. | **Asynchronous tail states** (network/GPS/wakelocks) continue draining power long after app code stops; ad/I/O bundles drove `65%–75%` in free apps. | Requires OS framework & app instrumentation unavailable to standard apps. | **WF-04, WF-05:** Justifies including network tail cost inside task profiles and explaining post-activity cellular tail drain without claiming per-app Wh. |
| **Rosen et al. (2015)** (*Full Text, Online PDF*) | 20 users, 342 apps, 22 months (`125 GB` LTE/Wi-Fi traces on Galaxy S3); packet-to-process + LTE RRC tail model. | **84%** of total network energy occurred in background; **>80% of apps** sent >80% of bg data in 1st minute after backgrounding. | Pre-Android Doze era traces + packet capture unavailable to unprivileged apps. | **WF-04, WF-09:** Explains background sync/radio-tail risk conceptually and justifies deferring BatteryTwin's *own* background work until charging (`Stay On Saver`). |
| **Pathak et al. (2012) — *No-Sleep*** (*Full Text, Online PDF*) | 86 Android apps + framework; static reaching-definitions dataflow checking wakelock acquire/release pairs. | Found 30 new wakelock leak bugs (`12/12` known) causing `5%–25%/hr` legacy idle drain when background releases were missed. | Static developer APK analyzer; cannot fix third-party apps at runtime. | **WF-11:** Enforces strict self-discipline in BatteryTwin's lifecycle (`0` persistent wakelocks; immediate listener/timer teardown in `onPause`). |
| **Lu et al. (2010) — *Jigsaw*** (*Full Text, Online PDF*) | Nokia N95 & Apple iPhone; accelerometer, mic, GPS; budget-aware adaptive GPS duty cycling. | Continuous sensing drains rapidly (e.g., 22%–36% CPU); budget-based throttling preserves mission runtime. | Legacy device sensing loops without Doze/background restrictions. | **WF-09:** Translates budget throttling safely to **BatteryTwin's own** polling cadence (`10s -> 60s`) and optional P1 location tiering. |
| **Chen et al. (2015) — *HUSH*** (*Full Text, Online PDF*) | `2,000` Galaxy S3/S4 users (`eStar`, `55,759` days) + 2-phone modified ROM; BFC suppression in `BatteryStatsImpl`/`BroadcastQueue`. | `28.9%` screen-off drain from background apps; framework suppression saved `15.7%` screen-off energy (`1.3x` staleness). | **Requires modified Android ROM/framework**; unprivileged apps cannot suppress third-party broadcasts. | **WF-07, WF-08, WF-09:** Explicitly **rejects** cross-app suppression; translates "staleness vs battery tradeoff" strictly to user-approved deferral and BatteryTwin's own work. |

---

## 5. Workflow Sign-Off Alignment Note

All 12 workflows (`WF-01`–`WF-12`) trace cleanly to PRD requirements `FR-01`–`FR-10`, architecture contracts in `02-system-architecture.md`, Android API rules verified in `03-TRD.md` (`2026-12-05`), [05-data-model.md](./05-data-model.md), and [06-ui-ux-spec.md](./06-ui-ux-spec.md).
