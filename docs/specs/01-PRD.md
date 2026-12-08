# Product Requirements Document (PRD): Stay On: A BatteryTwin (`SNH-AD-03`)

**Document ID:** `BT-PRD-01`  
**App Name & Tagline:** **Stay On** (*A BatteryTwin*) — Launcher: `Stay On`  
**Event & Track:** SpectoV National Hackathon 2026 (`SNH'26`) — Track 3: App Development (`SNH-AD-03`: *BatteryTwin: Predictive Battery Intelligence*)  
**Submission Deadline (Public Rules):** December 6, 2026 (exact portal cutoff hour/minute: **TBD—verify** in authenticated SNH'26 portal/emails)  
**Date Authored:** December 5, 2026  
**Status:** Draft for **Gate A** Participant Review (do not start system architecture or implementation until Gate A is approved)

---

## 1. Authoritative Challenge Boundary vs. Product Decisions

This PRD separates **verified organizer requirements** (checked December 5, 2026 on [Challenge](https://snh.hiringspectov.com/tracks/app-dev/#snh-ad-03), [Rules](https://snh.hiringspectov.com/rules/), [Submission Form](https://snh.hiringspectov.com/submission/), and [Presentation Format](https://snh.hiringspectov.com/submission/format/)) from **research findings**, **engineering inferences**, and **product decisions**:

- **Organizer Requirements:** Build an original, individual mobile application prototype (not a website) that answers whether the phone can complete a user's intended sequence of activities before the next charging opportunity—considering application behavior, CPU/GPU utilization, network conditions, sensor usage, display activity, user routine, charging opportunities, and upcoming tasks. The prototype must demonstrate six outcomes: (1) energy-consumption monitoring, (2) workload prediction, (3) battery forecasting, (4) future-task simulation, (5) adaptive resource management, and (6) comparison against conventional battery management. Submissions require source code repo, public Google Drive PPT following the 5-section + App Dev checklist format, disclosure of AI/third-party tools/datasets, and a **maximum 5-minute demo video**.
- **Product & Engineering Decisions (This Document):** Everything in Sections 2–13 defining personas, P0/P1/P2 feature priorities, capability-based device adaptation, truth-labeling rules, qualitative risk bands, and the two-tier Battery Saver boundary is a **product proposal** subject to Gate A approval.

---

## 2. One-Sentence Product Promise & Principles

### One-Sentence Product Promise
> **Stay On** (*A BatteryTwin*) is a local-first mobile battery digital twin that pairs live OS battery telemetry with your planned upcoming activities and next charging deadline to forecast a transparent remaining-charge range, compare it against conventional drain extrapolation, and recommend safe, user-controlled adjustments before your battery runs short.

### Core Product Principles
1. **Mission First, Basics as Foundation:** The flagship **Mission Battery Twin** loop (`planned workload → forecast vs. charge deadline & reserve → uncertainty & baseline comparison → safe what-if adaptation`) is the centerpiece; everyday battery status and guidance support that loop rather than turning the app into a generic dashboard or battery cleaner.
2. **Epistemic Honesty (Six Provenance Labels):** Every displayed number or state must visibly carry one of six provenance labels: `Measured (OS API)`, `Observed Proxy`, `User-Entered`, `Model Estimate`, `Simulated`, or `Unavailable`.
3. **Calibrated Uncertainty Over False Precision:** Never display an unvalidated single-minute TTE, a fabricated completion percentage, or a manufactured State of Health (SOH). Show Low / Base / High remaining-SOC ranges, qualitative risk bands (`Comfortable`, `Tight Margin`, `At Risk`, `Unlikely`), data freshness, and why uncertainty is wide or narrow.
4. **User Sovereignty & OS-Compliant Control:** Never silently alter whole-device power modes, kill third-party apps, or bypass OS restrictions. Distinguish **System Battery Saver** (read-only state + Settings handoff), **Stay On Saver Plan** (direct control over BatteryTwin's own polling/work/UI), and **User-Approved Mission Tradeoffs** (simulated/guided).
5. **Capability-Based Adaptation & Privacy-by-Design:** Detect available `BatteryManager`/`PowerManager` properties at setup; degrade gracefully to coarse battery percentage (`%`) when current or charge counters are missing; store all history locally in SQLite with zero cloud accounts, IMEI, serial numbers, or advertising IDs.

---

## 3. Problem Definition, Target Users & Differentiation

### 3.1 Why Current Battery Tools Fail
Conventional mobile battery interfaces answer the wrong question for time-critical plans:
- **Percentage Gauges (`SOC`):** Tell you where you are (`42%`), not whether `42%` covers 90 minutes of outdoor navigation and video capture.
- **Generic Remaining-Time Estimates (`TTE`):** Extrapolate recent or smoothed past drain forward. When a user switches from pocket standby to high-brightness GPS + camera + weak 5G, recent-rate extrapolation gives false confidence until SOC collapses late in the trip.
- **Battery Health Screens:** Report long-term chemical aging or nominal status (`Good`), which does not guide short-term workload decisions.
- **Third-Party "Battery Cleaners":** Claim per-app exact Watt-hours or promise battery savings by killing background processes—claims that modern Android and iOS sandboxing block, and which research (*eDoctor*, Ma et al., 2013) shows frequently misidentify culprits because high foreground usage is not equivalent to abnormal drain.

### 3.2 Target Users & Personas

| Persona | Profile | Core Need | How BatteryTwin Helps |
|---|---|---|---|
| **P1 — Field Commuter / Traveler ("Aarav")** | College student or commuter relying on transit maps, photos/video, and rideshare booking before reaching an evening charger. | Know *before* leaving whether navigation + capture will survive until the next charger with a safe call/payment reserve. | Enters upcoming trip tasks, reserve (`15%`), and next charge time; sees risk band early and tests quality tradeoffs (e.g., lower video tier or offline maps). |
| **P2 — Everyday Mobile User ("Meera")** | Non-technical Android user experiencing inconsistent afternoon drain across weak indoor signal and varying screen brightness. | Understand *why* battery drained faster today without alarming jargon or fake "booster" prompts. | Opens supporting Basics view for live SOC/temp/System Battery Saver status and plain-English evidence cues (*"signals associated with higher drain"*). |
| **P3 — Technical Hackathon Judge / Evaluator ("Evaluator")** | Mobile systems engineer assessing `SNH-AD-03` on technical rigor (25%), innovation (20%), impact (20%), UX (15%), feasibility (10%), and demo (10%). | Verify real device telemetry, honest OS boundaries, baseline comparison, and reproducible evaluation without fabricated claims. | Inspects explicit provenance badges, live vs. deterministic replay toggle, Baseline vs. Twin comparison, and recorded evaluation trace. |

---

## 4. Product Architecture of Value: Flagship Twin vs. Everyday Basics

### 4.1 Supporting Everyday Battery Basics (Foundation Layer)
Available immediately on launch without blocking on setup or optional permissions:
- **Live Charge & Plug State** (`Measured (OS API)`): Current SOC (`%`), charging/discharging/full status, power source (AC/USB/Wireless/Unplugged), and sample timestamp/freshness.
- **Evidence-Supported Remaining-Time Range** (`Model Estimate`, *conditional*): Displayed *only* when recent unplugged samples are fresh and sufficient to form a baseline rate; presented as a range (`Low–High` window) with sample freshness and confidence label, or `"Insufficient unplugged data — start a mission forecast or unplug to calibrate"` while charging/cold-starting.
- **Battery Health & Capacity** (`Measured (OS API)` or `Unavailable`): Exposed *only* if a supported public OS property returns valid data (e.g., Android `ACTION_BATTERY_CHANGED` `EXTRA_HEALTH` categorical status or OS-supported capacity property where valid). Never synthesize a numeric SOH percentage from noisy counters; otherwise show `Unavailable` and provide a guided link/instruction to inspect the device's built-in Settings battery health screen.
- **Drain-Driver Explanation with Attribution Limits** (`Observed Proxy` / `Model Estimate`): Summarizes observable device context (screen brightness/on-time proxy, thermal state, network transport type, recent drain slope shift) using cautious phrasing such as *"Signals associated with higher recent drain: elevated battery temperature and continuous screen-on state"*—never claiming *"App X consumed Y Wh"* from whole-device telemetry.
- **System Battery Saver State & Safe Action** (`Measured (OS API)` + `Settings Handoff`): Displays whether OS Battery Saver / iOS Low Power Mode is currently `On` or `Off`, explains what it affects, offers a one-tap handoff to Android Battery Saver Settings (`Settings.ACTION_BATTERY_SAVER_SETTINGS` where supported), and separately lets the user toggle **Stay On Saver Plan** (BatteryTwin's own polling/work/animation reduction).
- **Practical User-Controlled Recommendations:** Each recommendation card explicitly specifies: (a) **Expected benefit direction** (e.g., *Modest / Substantial reduction in modeled display draw*—no unvalidated `%` claims), (b) **Confidence** (`Low` / `Medium` / `High`), (c) **Quality/usability tradeoff**, and (d) **Action mechanism** (`Direct In-App Control`, `System Settings Handoff`, or `Simulated Only`).

### 4.2 Primary Flagship: Mission Battery Twin (End-to-End Loop)
The primary flow protects one coherent decision loop:
1. **Plan Activities:** User selects or builds a sequence of upcoming activity segments (e.g., Navigation, Camera/Video capture, Video Streaming, Messaging/Browsing, Audio/Call, Standby), setting duration, task priority (`Critical` / `Normal` / `Deferrable`), and optional context assumptions (display brightness tier, Wi-Fi vs. 4G/5G + signal quality, ambient/thermal condition). Includes quick presets including the challenge scenario (*Navigation + Camera + Video for 90 minutes*).
2. **Set Next-Charge Deadline & Reserve:** User specifies when they next expect to charge (`next_charge_time`) and a minimum safety reserve (`reserve_soc`, e.g., `10%–20%`) needed after the mission.
3. **Forecast & Inspect Uncertainty:** Twin engine reads the device's current live capability snapshot, applies any locally calibrated device scaling factor, and projects a **Low / Base / High remaining-SOC range** at the charging deadline, alongside a qualitative **Feasibility Risk Band** (`Comfortable`, `Tight Margin`, `At Risk`, `Unlikely`) and plain-English uncertainty drivers (cold start, coarse `%` step hardware, weak-signal variance, thermal stress).
4. **Compare Against Conventional Baseline:** Plots and summarizes the **Mission Twin range** directly beside a **Conventional Recent-Rate Baseline** (linear extrapolation from recent unplugged drain rate + reactive low-battery threshold), highlighting *why* the two diverge when upcoming tasks differ from recent idle/light usage.
5. **Run What-If Changes:** User toggles counterfactual adjustments (e.g., lower video capture tier, cap brightness band, switch from weak cellular to pre-cached/offline mode, defer optional background work) and immediately sees simulated shifts in the remaining-SOC range, qualitative feasibility band, and task-quality tradeoffs.
6. **Choose Safe Action:** User approves:
   - **Stay On Saver Plan** (`Direct In-App Control`: lowers Stay On's own polling cadence, defers Stay On's own `JobScheduler`/`WorkManager` maintenance/sync, reduces Stay On UI animations/refresh, and lowers Stay On's own location priority if enabled); and/or
   - **System Settings Handoff** (`User-Approved Device Action`: opens supported Android Settings screens for Battery Saver, Display/Brightness, or Location with a confirmation checklist).
7. **Post-Mission Calibration & Observation Comparison:** When valid unplugged telemetry spans later intervals (and data are fresh and uncorrupted by charging), BatteryTwin compares observed whole-device $\Delta\text{SOC}$ against its prior estimate, updates the device's local calibration state, and logs the evidence trace (`Observed vs. Predicted`) transparently.

```mermaid
flowchart LR
    A["1. Open App\n(Measured OS Snapshot +\nCapability Detection)"] --> B["2. Basics Foundation\nSOC, Charge State, Temp,\nOS Battery Saver Readout"]
    B --> C["3. Plan Mission\n(User-Entered Tasks, Durations,\nContext, Reserve, Next Charge)"]
    C --> D["4. Dual Forecast Engine\nConventional Baseline vs.\nMission Twin Low/Base/High Range"]
    D --> E{"5. Feasibility &\nUncertainty Inspection\n(Model Estimate)"}
    E -->|"Comfortable"| F["Confirm Plan &\nOptional Low-Overhead Check"]
    E -->|"Tight Margin / At Risk /\nUnlikely"| G["6. What-If Sandbox\n(Simulated Scenarios &\nQuality Tradeoffs)"]
    G --> H["7. User-Approved Action"]
    H --> H1["Direct: Stay On Saver Plan\n(Own Polling / JobScheduler-WorkManager / UI)"]
    H --> H2["Handoff: OS Settings Intent\n(User Toggles System Saver/Display)"]
    H --> H3["Plan Change: User Adjusts\nOwn Mission Quality/Offline Prep"]
    F --> I["8. Later Observation Window\n(Freshness Check -> Compare Observed\nvs. Predicted -> Local Calibration)"]
    H1 --> I
    H2 --> I
    H3 --> I

    classDef measured fill:#E3F5EC,stroke:#1E6F50,color:#111111
    classDef user fill:#FFF4DE,stroke:#9A6700,color:#111111
    classDef model fill:#EDE9FE,stroke:#5B21B6,color:#111111
    classDef sim fill:#FCE7F3,stroke:#9D174D,color:#111111
    classDef action fill:#E0F2FE,stroke:#0369A1,color:#111111

    class A,B,I measured
    class C user
    class D,E model
    class G sim
    class H,H1,H2,H3 action
```

**Diagram Explanation & Provenance Legend:**  
The user journey starts from a real, capability-aware `Measured (OS API)` device snapshot (green), keeps everyday battery basics visible as context, and flows immediately into `User-Entered` mission planning (amber). The engine produces dual `Model Estimate` projections comparing a conventional recent-rate baseline against the Mission Twin range (violet). If margin is tight, the user explores `Simulated` counterfactuals (pink) and selects only OS-permitted `User-Approved Actions` (blue): direct control over BatteryTwin itself, a handoff to native Settings, or adjusting their planned task quality. Later unplugged intervals feed back into local calibration only when freshness and discharge-validity checks pass. *No step implies silent system Battery Saver toggling, background continuous polling guarantees, or per-app Watt-hour attribution.*

---

## 5. Official Six-Outcome Traceability Matrix

| Organizer Expected Outcome | Visible Prototype Feature | Core User Benefit | Truth / Evidence Type | Measurable Acceptance Criterion |
|---|---|---|---|---|
| **1. Energy-consumption monitoring** | **Capability-Aware Live Telemetry Card & Sample Log:** Displays live SOC, charging state, voltage, temperature, thermal status, current/charge counter (where supported), Battery Saver state, and sample freshness timestamp. | Immediate situational awareness of device energy & thermal state without deceptive numbers on unsupported hardware. | `Measured (OS API)` for exposed properties; `Unavailable` where OEM omits; `Model Estimate` for smoothed drain rate when valid. | At launch on an Android test handset, capability probe populates supported `BatteryManager` & `PowerManager` fields within `<= 1 s` and labels every unsupported property `"Unavailable"` instead of `0` or placeholder values. |
| **2. Workload prediction** | **Mission & Context Workload Builder:** Converts planned tasks (with duration, priority, signal, brightness, compute/camera tier) + optional local time-of-day routine priors into segmented subsystem demand profiles. | Captures *upcoming* workload shifts (display, GPS, camera, weak cellular) that backward-looking OS gauges miss. | `User-Entered` mission schedule & context; `Model Estimate` for subsystem power profile; `Observed Proxy` only if optional local history is opted in. | Given any 1–6 segment mission (including the 90-min Navigation + Camera + Video preset), the engine outputs a deterministic per-segment subsystem breakdown (Display, Compute, Radio/Tail, Location, Camera) in `< 100 ms` offline. |
| **3. Battery forecasting** | **Calibrated Twin Forecast Engine:** Integrates segmented demand with device calibration factor $\alpha_{\text{dev}}$, thermal/low-SOC adjustments, and parameter uncertainty to produce Low/Base/High remaining-SOC range & qualitative risk band. | Answers *"Will I reach my next charge above reserve?"* with honest uncertainty rather than false single-point precision. | `Measured (OS API)` starting SOC & calibration deltas; `Model Estimate` forecast band & risk classification. | Forecast displays distinct `Low`, `Base`, and `High` ending SOC estimates, a qualitative risk band, uncertainty width explanation, and widens bands automatically when `N_cal == 0` or sample data are stale. |
| **4. Future-task simulation** | **Interactive What-If Sandbox & Deterministic Scenario Replay:** Lets users vary task parameters (resolution/quality, brightness tier, signal strength, offline prep) or replay 3 deterministic workload scenarios instantaneously. | Lets users test *"What happens if Signal drops to weak 5G or I switch to 1080p?"* without draining a physical battery for 90 minutes. | `Simulated` scenarios and counterfactual trajectories (visibly badged `"Simulated"`). | Toggling any context/adaptation parameter updates the simulated curve, Low/Base/High ending SOC, and tradeoff summary in `< 200 ms`, while visibly preserving `"Simulated"` provenance badges. |
| **5. Adaptive resource management** | **Two-Tier Safe Policy Planner:** Ranked recommendations with tradeoff cards; one-tap **Stay On Saver Plan** (direct control over Stay On's own polling/`JobScheduler`/`WorkManager`/UI/location) + native **OS Settings Handoffs** + **Undo**. | Protects critical tasks and safety reserve without violating OS sandboxes, breaking accessibility, or secretly changing phone settings. | `Measured (OS API)` for Stay On's own scheduler/polling/location-priority state changes; `Simulated` / `User-Approved` for system/task changes. | Activating Stay On Saver measurably changes Stay On's internal polling interval and `JobScheduler`/`WorkManager` constraints in local logs with zero `SecurityException` or silent system mutations; Settings handoff opens the OS Battery Saver screen cleanly or shows a graceful fallback message if unresolved. |
| **6. Comparison against conventional battery management** | **Dual-Curve Comparison & Validation Trace:** Plots Conventional Recent-Rate Baseline (`SOC / recent_rate` + reactive reserve alert) beside Mission Twin forecast on the same timeline, plus an Evidence Trace tab comparing real timed runs. | Demonstrates concretely when and why reactive/linear TTE misleads users during workload transitions. | `Model Estimate` (both baselines on future mission); `Measured (OS API)` on real timed validation runs. | On workload-transition missions and held-out timed device validation runs, UI renders both curves simultaneously with clear divergence explanation and logs observed vs. predicted $\Delta\text{SOC}$ errors separately from simulated replays. |

---

## 6. Feature Prioritization (P0 / P1 / P2) & Explicit Exclusions

### 6.1 Prioritized Scope Table

| Priority | Feature / Capability | Rationale & Tie to Core Loop | Fallback / Constraint |
|---|---|---|---|
| **P0** | **Capability-Aware Live Battery & Thermal Monitor** | Foundation for Outcome #1; detects `BatteryManager` (`CAPACITY`, `CHARGE_COUNTER`, `CURRENT_NOW`, `ENERGY_COUNTER`, `EXTRA_VOLTAGE`, `EXTRA_TEMPERATURE`), `PowerManager.getCurrentThermalStatus()`, `isPowerSaveMode`, and sample freshness. | Any unsupported property shows `"Unavailable"`; core loop runs on `%` + timestamps alone. |
| **P0** | **Mission Planner + Official 90-Min Preset + 2 Additional Presets** | Core flagship entry point (Outcome #2): tasks, durations, priority, brightness/signal/location/camera context, reserve `%`, next-charge time. | Zero special permissions required; all inputs user-entered or preset-driven. |
| **P0** | **Conventional Baseline vs. Mission Twin Forecast Engine** | Core differentiation (Outcomes #3 & #6): Low/Base/High remaining-SOC range, qualitative risk band, driver breakdown, uncertainty reason, and dual-curve baseline comparison. | Cold-start (`N_cal = 0`) uses wide uncertainty bands and explicit `"Uncalibrated prior"` notice. |
| **P0** | **What-If Counterfactual Simulator & Deterministic Replay** | Enables Outcome #4 & fast `<5-min` demo without draining a phone for 90 min; clearly badged `"Simulated"`. | Replay traces are strictly separated from live measured phone logs. |
| **P0** | **Two-Tier Safe Adaptation & Stay On Saver Plan** | Satisfies Outcome #5 honestly: real direct throttling of Stay On's own polling/`JobScheduler`/`WorkManager`/UI + ranked recommendation cards with tradeoffs + OS Settings handoffs + Undo. | Never attempts silent OS Battery Saver toggle or third-party app killing. |
| **P0** | **Local SQLite Calibration & Evidence Trace Log** | Stores unplugged snapshots, updates local device scaling $\alpha_{\text{dev}}$ when clean windows qualify, and exports/displays observed vs. predicted evaluation runs; includes `"Clear All Data"` control. | Strictly on-device SQLite; pauses/marks stale if OS defers background execution. |
| **P1** | **Foreground-Optional Active Mission Check-In** | User-initiated check-in during an active mission (with user-visible notification only if opted in) to compare mid-mission SOC against planned trajectory and adjust remaining forecast. | Only runs when user explicitly starts a mission check-in; never an unprompted permanent service. |
| **P1** | **Opt-In `UsageStatsManager` Coarse Routine Context** | If user manually grants `PACKAGE_USAGE_STATS`, populates typical screen-on vs. screen-off routine priors locally to pre-fill mission templates faster. | **100% optional.** Full manual & preset mission entry works identically if user declines. |
| **P1** | **Coarse Manufacturer/Model Compatibility Profile** | Adjusts initial prior range slightly by coarse device class (e.g., screen size/capacity metadata) while explicitly noting OEM variance. | Never uses IMEI, serial number, or advertising ID. |
| **P2** | **Long-Term Survival / Censored-Session ML Personalization** | Multi-week on-device tree/ridge adaptation trained across dozens of personal discharge sessions (handling charging-censored sessions via C-index). | Deferred: 1-day hackathon cannot collect weeks of personal traces cleanly. |
| **P1 / Shipped (Stages 02–09)** | **Settings, Opt-In Alerts, Safe Optimize, `Ask Stay On` Assistant & LORO Learning** | Deterministic `bt-hybrid-v1.0` remains the authoritative forecast engine; shipped Stages 02–09 add `/settings` (System/Light/Dark + Reduced Motion persisted), contextual `POST_NOTIFICATIONS` alerts across 3 channels with hysteresis/cooldown, Safe Optimize Center (own-app controls + Undo + Android 14+ boundary disclosure), the on-demand tool-grounded `Ask Stay On` assistant + offline local-model fallback port (`NOT_INSTALLED` unbundled gate), and multi-app `displayLabel` plans with LORO personalization gating (`minConfirmedRunsForValidationCompare = 4`) + SQLite Schema `v3` (`learned_routines`). | Storage stays 100% local SQLite; core forecasting, planning, simulation, and assistant deterministic fallback work offline with zero accounts. |
| **P2** | **Cross-Platform iOS Companion** | Provide mission planning & `ProcessInfo.isLowPowerModeEnabled` / `thermalState` monitoring on iOS. | Deferred: iOS `5%` battery quantization and `<=1/min` updates limit live calibration fidelity. |

### 6.2 Explicit Scope Exclusions (Will Not Be Built or Claimed)
- **No per-app Watt-hour claims for third-party apps:** Ordinary third-party apps cannot access `BATTERY_STATS` or hardware power rails at runtime; foreground duration and network bytes are proxies, not Watt-hours.
- **No automatic killing, freezing, or throttling of other apps:** Excluded on technical, permission, and Play Store policy grounds.
- **No silent OS Battery Saver toggling or restricted workarounds:** No `WRITE_SECURE_SETTINGS`, root, ADB-in-app, `AccessibilityService` automation, device-owner hacks, or voice-assistant intent spoofing.
- **No guaranteed continuous background monitoring:** No permanent partial wake lock or unrequested background polling loops.
- **No cloud accounts, silent telemetry harvesting, or unvalidated numeric savings claims:** Zero mandatory backend login; zero fabricated percentage savings or unvalidated probabilities; any optional user-configured AI chat runtime runs strictly on demand.

---

## 7. User Stories (Covering Edge Cases & Permission Boundaries)

1. **US-01 (First Run & Cold Start — No Calibration):**  
   *As a first-time user opening BatteryTwin right before a 90-minute trip,* I want to enter my planned navigation and video recording immediately—even with `N_cal = 0` calibration samples—and see a forecast with a clearly explained **wide uncertainty band** (`"Uncalibrated device prior"`), rather than being blocked until days of history accumulate.
2. **US-02 (Unsupported Fuel-Gauge Hardware):**  
   *As a user on an Android phone whose hardware omits `BATTERY_PROPERTY_ENERGY_COUNTER` or returns `0` for `CURRENT_NOW`,* I want BatteryTwin to clearly label those fields `"Unavailable on this device"`, fall back seamlessly to `CAPACITY` (`%`) and `CHARGE_COUNTER` (if present), and still run the full Mission Twin forecast.
3. **US-03 (Low-Reserve Mission Alert & Counterfactual Tradeoff):**  
   *As a commuter planning 45 minutes of navigation and 30 minutes of video capture with a `15%` safety reserve,* when BatteryTwin flags my mission as `Tight Margin` or `At Risk` while the conventional baseline still looks comfortable, I want to toggle what-if adjustments (such as lower video tier or offline maps) and see qualitative feasibility improve alongside explicit quality tradeoffs.
4. **US-04 (System Battery Saver Already Enabled):**  
   *As a user who already turned on Android System Battery Saver,* I want BatteryTwin to detect `isPowerSaveMode == true`, display `System Battery Saver: ON` without prompting me to turn it on again, adjust its own polling conservatively (`Stay On Saver`), and explain how OS Battery Saver may affect background sync and mission assumptions.
5. **US-05 (User Declines Optional Permissions):**  
   *As a privacy-conscious user who declines optional Usage Access (`PACKAGE_USAGE_STATS`) and location permissions,* I want BatteryTwin's live battery basics, Mission Planner, baseline comparison, and What-If Simulator to remain **100% functional** using my manually entered tasks and public `BatteryManager` telemetry, without nagging dialogs.
6. **US-06 (Stale Background Data / Deferred WorkManager):**  
   *As a user returning to BatteryTwin after Android Doze mode or OEM battery optimization deferred background checks for 4 hours,* I want to see the exact **sample freshness timestamp** (`"Last observed 4h ago — stale"`) and have BatteryTwin widen confidence bounds / pause automatic calibration updates on that gap rather than treating stale data as continuous observation.
7. **US-07 (Controlled Evaluator / Judge Verification):**  
   *As a hackathon evaluator reviewing BatteryTwin in under 5 minutes,* I want a visible distinction between **Live Phone Telemetry**, **Deterministic Replay Scenarios** (badged `Simulated`), and **Timed On-Device Validation Runs** (`Observed vs. Predicted`) so I can verify what is actually measured vs. modeled.

---

## 8. Functional & Nonfunctional Requirements

### 8.1 Functional Requirements

| ID | Requirement | Priority |
|---|---|---|
| **FR-01** | At startup and on resume, probe public OS battery/thermal/power-saver APIs, record device capability flags (which properties return valid non-zero values), and render `Measured (OS API)` values with explicit `Unavailable` fallbacks. | **P0** |
| **FR-02** | Maintain an on-device SQLite log of valid battery snapshots (timestamp, SOC, charging state, voltage, temp, thermal status, capability flags) strictly separated by charging vs. discharging state. | **P0** |
| **FR-03** | Compute a transparent **Conventional Recent-Rate Baseline** (`Stage 0`) from fresh unplugged observations (with a clearly labeled fallback when charging or insufficient samples exist). | **P0** |
| **FR-04** | Provide a **Mission Builder** supporting task types (`Navigation`, `Camera/Video`, `Streaming`, `Social/Browsing`, `Voice/Audio`, `Standby`), durations, priorities, brightness tier, network/signal tier, next-charge deadline, and reserve SOC (`%`). Include the official 90-min preset + 2 replay presets. | **P0** |
| **FR-05** | Run the **Mission Twin Forecast Engine** producing `Low / Base / High` ending SOC range, qualitative feasibility risk band, component-group contribution breakdown, and plain-English uncertainty factors. | **P0** |
| **FR-06** | Provide an interactive **What-If Simulator** allowing instant counterfactual toggling and side-by-side comparison of `Unchanged Plan` vs. `Adapted Plan` vs. `Conventional Baseline`, all labeled `Simulated`. | **P0** |
| **FR-07** | Implement **Two-Tier Safe Adaptation**: (a) direct **Stay On Saver Plan** controlling Stay On's own polling interval, `JobScheduler`/`WorkManager` deferral constraints, UI refresh/animations, and own location priority; (b) **User-Approved Settings Handoff** via verified Android Settings intents (`ACTION_BATTERY_SAVER_SETTINGS`, display/location settings) with availability checks and fallback guidance. | **P0** |
| **FR-08** | Perform conservative **On-Device Residual Calibration** ($\alpha_{\text{dev}}$) only over clean, fresh, unplugged windows after explicit user confirmation (`Matched plan`) — keeping observed SOC visible for `Partly matched`, `Different activity`, or `I don't know` without calibrating — displaying sample count $N_{\text{cal}}$ and a manual reset/clear-data option. | **P0** |
| **FR-09** | Display an **Evidence Trace** view logging past forecasts against later observed $\Delta\text{SOC}$ (for timed test runs or completed missions) separately from deterministic scenario replays. | **P0** |
| **FR-10** | Support optional opt-in **Active Mission Check-In** (P1) and optional opt-in **`UsageStatsManager` routine priors** (P1) with complete fallback on denial. | **P1** |

### 8.2 Nonfunctional Requirements

| Category | Requirement | Verification / Standard |
|---|---|---|
| **Model Honesty** | Every metric, chart series, and recommendation carries one of the 6 provenance labels; no fabricated SOH %, no unvalidated completion probabilities, no third-party per-app Wh claims. | UI & copy audit against core architectural specifications §3. |
| **Low Self-Overhead** | BatteryTwin must not waste the battery it plans around: pause high-frequency polling when backgrounded; never hold permanent `PARTIAL_WAKE_LOCK`; `WorkManager` intervals $\ge 15\text{ min}$ with battery-not-low constraints where appropriate. | Verify zero persistent wakelocks in code/manifest and compare 30-min idle baseline with vs. without app open. |
| **Privacy & Data Minimization** | 100% local SQLite storage by default; no cloud accounts, no IMEI/serial/Ad-ID, no background GPS history; single-tap **"Clear All Local Data"** deletes all stored samples and resets $\alpha_{\text{dev}}$. | Inspect manifest permissions (core path requires zero dangerous permissions) and test data wipe. |
| **Performance** | Launch-to-basics `< 1.5 s`; mission forecast and what-if recalculation `< 200 ms` off the UI thread. | Measure via Android Studio profiler / timed instrumentation on target device. |
| **Offline Operation** | 100% of monitoring, forecasting, simulation, calibration, and replay runs offline with no network dependency. | Verify full flow in Airplane Mode. |
| **Accessibility** | Status indicators combine color + text labels + icons (`Comfortable` / `Tight Margin` / `At Risk`); touch targets $\ge 48\text{ dp}$; readable contrast on cream/dark-ink surfaces; reduced-motion option respected. | Manual accessibility checklist + `uiux-reference` alignment. |
| **Reliability & Compatibility** | Capability-based fallbacks handle missing `BatteryManager` properties, OEM background restrictions, stale timestamps, and Android version differences gracefully without crashes. | Test on real physical Android handset + simulated missing-property / stale-gap unit tests. |

---

## 9. Product Metrics & Demo Acceptance Criteria

Keep **hackathon prototype evidence** (provable before December 6, 2026) strictly separate from **future post-hackathon targets**:

### 9.1 Hackathon Prototype Acceptance Criteria (Verifiable Now)
1. **End-to-End Mission Loop Completeness:** User can open app $\rightarrow$ inspect live OS battery/thermal/Saver state $\rightarrow$ load or edit the 90-min Navigation + Camera + Video mission $\rightarrow$ view Baseline vs. Twin Low/Base/High forecast $\rightarrow$ test a what-if adaptation $\rightarrow$ apply Stay On Saver / inspect Settings handoff $\rightarrow$ review Evidence Trace, entirely offline with zero crashes.
2. **Truth-Label & Boundary Compliance:** 100% of UI cards distinguish `Measured (OS API)`, `User-Entered`, `Model Estimate`, `Simulated`, and `Unavailable`; zero silent system Battery Saver mutations; zero third-party per-app Wh claims.
3. **Reproducible Timed Evaluation Logged:** Complete a small, repeatable set of timed unplugged phone tests (e.g., 15–20 min steady vs. transition workloads) comparing **Conventional Recent-Rate Baseline** vs. **BatteryTwin** on held-out windows, reporting observed $\Delta\text{SOC}$ MAE/RMSE, risk-band agreement, and interval hit rate **honestly as measured on that specific handset**.
4. **Submission Readiness:** Working GitHub repo, 5-section + App Dev checklist PPT, third-party/AI disclosure list, and **$\le 5$-minute** demo video covering all 6 official outcomes.

### 9.2 Future Post-Hackathon Success Targets (Not Claimed Today)
- Multi-device field evaluation across $\ge 10$ distinct OEM models/SoCs measuring windowed $\Delta\text{SOC}$ MAE improvement and censored-session **Concordance Index (C-idx)** over multi-week real-world traces.
- User comprehension and decision usefulness study (whether interval bands and tradeoff cards reduce premature charging anxiety or missed reserve targets without intrusive notifications).

---

## 10. Evidence-to-Product Traceability (Cited Research Papers)

Only papers that directly shape a BatteryTwin product requirement, priority, or boundary are cited below. All access levels match and [papers/README.md](../../referred-research-papers/README.md) (checked 2026-12-05).

| Paper (Access Level & Source) | Study Method & Device / Data Context | Verified Key Finding | Key Limitation / What It Does **Not** Prove | Exact Product Decision Changed |
|---|---|---|---|---|
| **Li, Liu & Mei (2018)** — *Full Text (Local PDF)* ([arXiv:1801.04069](https://arxiv.org/abs/1801.04069)) | ML regression & survival evaluation (Linear, RF, GBRT, XGBoost; RMSE, Kendall's $\tau$, **C-idx**) on **51 users, 21 months**, Samsung Galaxy S5 (`Sherlock`, 35,590 sessions $\ge 30\%$, $L=20\%$). | Instantaneous query-time features barely beat baseline (RMSE `140.4 → 133.6 min`), whereas recent session drain (`F12`) cuts RMSE to `112.6 min` and full features cut error by `33.7 min` (`C-idx 0.9547`). Explicitly notes future user activities drive TTE yet are hard to infer from past state alone; ~61% of sessions are censored by recharging before $L$. | Single 2015–16 device model & region; offline training; **does not prove** XGBoost works from 1-day single-user data. | **Justifies (1) Mission Twin's core premise** (ask the user's *planned* future tasks rather than relying only on current snapshot), **(2) keeping a recent-rate baseline (`F12`-style) as Outcome #6 comparison**, and **(3) evaluating censored windows via $\Delta\text{SOC}$ rather than waiting for 0%**. |
| **Long et al. (2026)** — *Full Text (Local PDF)* ([PLOS One DOI](https://doi.org/10.1371/journal.pone.0355305)) | Continuous-time 2nd-order Thevenin ECM + Arrhenius resistance + lumped thermal ODE + 4-subsystem load; pure computational simulation on open PinePhone (2800 mAh LCD). | Shows nonlinear low-SOC (`<20%`) voltage collapse and thermal-resistance coupling across 6 scenarios (`28.42 h` deep sleep vs `1.08 h` heavy); CPU utilization sensitivity `-2.31` (#1); combined workload/display/network strategies extend heavy TTE (`1.08 → 2.65 h` / Fig 7 `1.22 → 2.62 h`). | Single open Linux phone, uniform cell temperature, pure simulation (no physical cycling). **Does not prove** PinePhone Watts apply to modern Android OLEDs. | **Justifies (1) explicit user safety reserve (`10%–20%`)** and nonlinear low-SOC/thermal risk widening, and **(2) rejecting full 2nd-order ECM PDEs in P0** while borrowing modular subsystem decomposition. |
| **Wu et al. (2026)** — *Full Text (Retrieved XML `PMC13469243`)* ([Sensors DOI](https://doi.org/10.3390/s26154707)) | Current-balance ODE + RK4 solver + 4-cluster K-means + sensitivity/entropy weights + 10k-trial Monte Carlo over **49M+ GreenHub Android records**; compared vs. LSTM/GRU/PowerBooter. | Reports **4.2% MAE / 6.8% RMSE** on SOC; removing subsystem coupling degrades MAE to `5.9%`; CPU/GPS/screen dominate active scenarios. | Explicitly states GreenHub lacks measurements for $U_p, R_p, C_p$, so RC polarization is omitted; population-level parameters without per-device calibration. **Does not prove** population priors fit a user's specific phone without calibration. | **Justifies (1) lightweight $O(T)$ additive + coupling workload model** over black-box LSTM/GRU, **(2) Monte Carlo / quantile range output**, and **(3) on-device residual calibration $\alpha_{\text{dev}}$**. |
| **Gupta et al. (2024)** — *Full Text (Retrieved 3-p PDF)* ([ACM MobiCom'24](https://wayslab.github.io/files/3Ws.pdf)) | Direct **ODPM** power-rail traces via Perfetto on **Google Pixel 7a** + indirect battery counter baselining on **Samsung S23+** across 5G/4G/Wi-Fi and 5 workloads. | Cellular/Wi-Fi connectivity and display are co-dominant modern drains; **5G standby ~2× 4G standby**; indirect `BatteryManager` subtraction tracks standby/downlink well but **misses 5G uplink PA bursts**. | 2 devices, short 1-min windows; ODPM requires Pixel 6+ & Perfetto/ADB. **Does not prove** an ordinary Play Store app can read component rails at runtime. | **Justifies (1) making Network Type + Signal Quality first-class mission inputs**, **(2) modeling Camera/Video + Display separately**, and **(3) widening uncertainty during uplink-heavy cellular tasks**. |
| **Yoon et al. (2012) (*AppScope*) & Pathak et al. (2012) (*Eprof*)** — *Full Text (Retrieved PDFs)* ([AppScope](https://www.usenix.org/system/files/conference/atc12/atc12-final171.pdf) · [Eprof](https://www.cs.columbia.edu/~lierranli/coms6998-7Spring2014/papers/eprof_eurosys2012.pdf)) | *AppScope:* Linux kernel module (`kprobes`/Binder IPC) + DevScope on Nexus One vs. Monsoon. *Eprof:* Framework/app call-stack tracing + syscall FSM + last-trigger tail accounting on Android 2.x/WM6.5. | *AppScope* needed kernel hooks and still had `14.7%` error on *Angry Birds* due to unmodeled GPU. *Eprof* proved **asynchronous tail states** (3G/Wi-Fi/GPS/wakelocks) persist after routines return and found ad/I/O bundles drove large fractions of legacy app energy. | Both require kernel modules or OS framework/binary instrumentation on 2010–12 OSes. **Does not justify** claiming per-app energy metering in an unprivileged Play Store app. | **Justifies (1) explicitly excluding per-app Watt-hour attribution**, **(2) adding radio-tail & background-sync overhead to network task profiles**, and **(3) batching BatteryTwin's own work**. |
| **Ma et al. (2013) (*eDoctor*) & Oliner et al. (2013) (*Carat*)** — *Full Text (Local PDFs)* ([eDoctor PDF](../../referred-research-papers/liu-2013-edoctor-abnormal-battery-drain.pdf) · [Carat PDF](../../referred-research-papers/oliner-2013-carat-energy-diagnosis.pdf)) | *eDoctor:* 213 forum issues + 31-user Android study (50 ABD cases) using CPU-normalized Resource Usage Vectors (`RUV`). *Carat:* 560k+ downloads (409k diagnosed iOS/Android) using conditional rate distributions + *a priori* slice for 5% iOS steps. | *eDoctor:* **Only 32% (16/50)** of abnormal-drain culprits ranked #1 in Android Battery Usage (42% ranked $\ge 4$). *Carat:* Single-device telemetry cannot distinguish app-intrinsic hogs from device bugs; confidence-bounded advice (`95.2%` within 95% CIs) improves trust. | *eDoctor* relied on older `BatteryStats`/ROM event hooks; *Carat* required a massive cloud cohort. **Does not prove** a solo offline app can diagnose third-party app bugs deterministically. | **Justifies (1) cautious Basics phrasing** (*"signals associated with higher drain"*), **(2) rejecting top-app-blame UI**, and **(3) always pairing guidance with confidence & tradeoffs**. |
| **Li et al. (2020)** — *Full Text (Retrieved PDF)* ([ISSTA'20](https://yepangliu.github.io/files/ISSTA2020.pdf)) | Empirical study of 171 issues across 27 open-source Android apps + automated context testing of 89 F-Droid apps across Normal, Network Fail, and Flight Mode. | **25.0%** of historical issues and **37.3% (31/83)** of detected energy issues manifested **only under Network Fail or Flight Mode**, doubling energy cost on average. | Developer offline test harness; not a consumer runtime monitor. | **Justifies making Signal Quality (`Good / Moderate / Poor-Retrying`) an explicit Mission Twin context toggle** and widening uncertainty under weak connectivity. |

---

## 11. Assumptions, Risks & Open Decisions

### Key Assumptions
1. **Available Target Handset:** The participant has at least one physical Android smartphone (and USB/Wi-Fi ADB connection) for live telemetry testing and timed 15–20 min validation runs before submission.
2. **Solo 1-Day Build Capacity:** Locking P0 to the 5-screen core loop (with deterministic replay + real `BatteryManager`/`WorkManager` adapter) fits within the remaining build window prior to December 6, 2026.

### Product & Technical Risks
- **Risk 1 — OEM Telemetry Gaps:** Some phones return `0` or stale values for `CURRENT_NOW` or `ENERGY_COUNTER`. *Mitigation:* Capability-probe at launch, build the entire forecast engine to operate on `CAPACITY` (`%`) + `CHARGE_COUNTER` (if valid) + timestamps, and label missing properties `Unavailable`.
- **Risk 2 — Judge Skepticism About Per-App Attribution or System Control:** Judges may assume a battery app either controls system settings or reads per-app Watts—and penalize either fake claims or unclear limits. *Mitigation:* Surface the 6 provenance labels and the Two-Tier Action Boundary cleanly in the UI and PPT.
- **Risk 3 — Slow Physical Battery Drain During `<5-Min` Demo:** Physical SOC barely moves in 3 minutes. *Mitigation:* Pair live hardware sensor responsiveness (live current/temp/thermal readout + Stay On Saver WorkManager change) with 3 instant deterministic scenario replays (`Simulated`) and pre-recorded timed phone validation logs (`Measured`).
- **Risk 4 — Cross-Platform Bridge Delays:** Writing and debugging native Android channels inside Flutter or React Native can consume scarce solo hours if the toolchain isn't pre-verified. *Mitigation:* Resolve toolchain & stack decision explicitly at Gate A.

---

## 12. Gate A Decisions Requested from the Participant

Per core architectural specifications §11, **architecture (`02`) and implementation are paused until you confirm Gate A**:

1. **Product Definition & Core vs. Differentiating Scope (Approve / Adjust):**
   - Confirm **Mission Battery Twin** (`upcoming tasks + next charge + reserve → Low/Base/High range + qualitative risk band + baseline comparison + what-if tradeoffs`) as the primary P0 product, with everyday basics (live SOC, conditional remaining-time range, public health status or `Unavailable`, cautious drain cues, System Battery Saver status) strictly as the supporting foundation.
   - Confirm keeping `UsageStatsManager` (`PACKAGE_USAGE_STATS`) and active mission foreground check-in as **P1 optional**, and excluding third-party per-app Wh attribution, cloud accounts, and on-device LLMs (**P2 / Excluded**).
2. **Target Platform & Stack Candidate (Choose One):**
   - **Option A — Android-First Native Kotlin + Jetpack Compose:** Zero bridge overhead, direct `BatteryManager` / `PowerManager` / `WorkManager` / `FusedLocation` / Room SQLite access; requires Kotlin/Compose familiarity.
   - **Option B — Android-First Flutter + Small Kotlin `MethodChannel` Bridge:** Leverages the local Flutter CLI and matches Flutter-oriented chart styling from the visual reference, while delegating Android-only battery/thermal/Settings intents to a minimal Kotlin channel; requires verifying `flutter build` + `adb` on your target phone first.
   - *(Note: iOS is excluded from P0 because `UIDevice.batteryLevel` 5% quantization and `<=1/min` updates cannot support the live telemetry and calibration loop.)*
3. **Battery Saver & Device-Control Boundary (Approve):**
   - Confirm that System Battery Saver will strictly be **read-only + Settings handoff** (`ACTION_BATTERY_SAVER_SETTINGS` where available), while **Stay On Saver** strictly controls BatteryTwin's own polling, `WorkManager` deferral, UI animation/refresh, and own location priority—with zero root/ADB-in-app/hidden-API workarounds.
4. **Uncertainty Presentation Rule (Approve):**
   - Confirm displaying **Low / Base / High remaining-SOC range + qualitative risk bands** (`Comfortable`, `Tight Margin`, `At Risk`, `Unlikely`) rather than unvalidated numeric completion probabilities (`%`), unless calibrated on sufficient empirical runs.
5. **Open Portal Check (Action Needed):**
   - Please check the authenticated `SNH'26` dashboard/emails for the **exact December 6, 2026 cutoff time** and confirm which Android device model/Android version you will use for development and timed testing.
