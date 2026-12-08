# UI/UX Specification: Stay On: A BatteryTwin (`SNH-AD-03`)

**Document ID:** `BT-UIUX-06`  
**App Name & Tagline:** **Stay On** (*A BatteryTwin*) — Launcher: `Stay On`  
**Event & Track:** SpectoV National Hackathon 2026 (`SNH'26`) — Track 3: App Development (`SNH-AD-03`: *BatteryTwin: Predictive Battery Intelligence*)  
**Upstream Baselines:**, [01-PRD.md](./01-PRD.md) (`BT-PRD-01`), [02-system-architecture.md](./02-system-architecture.md) (`BT-ARCH-02`), [03-TRD.md](./03-TRD.md) (`BT-TRD-03`), [04-workflows.md](./04-workflows.md) (`BT-WF-04`), [05-data-model.md](./05-data-model.md) (`BT-DATA-05`)  
**Visual Reference Inputs:** & *(Note: the separate base design system referenced inside the GiGly file was not provided; no unseen rules are invented.)*  
**Date Updated:** December 8, 2026 (Stage 02 Final Integration & Declutter Pass)  
**Status:** Implemented & Verified (`app/` Flutter implementation across Light/Dark themes & `320dp @ 1.6x` text scale)

---

## 1. Design Principles & Research-Grounded Information Honesty

### 1.1 Core UI Design Principles
1. **Mission Forecast Hero, Basics as Calm Foundation:** Screen hierarchy prioritizes the **Mission Battery Twin** question (*"Will my planned activities finish above reserve before my next charge?"*) while keeping everyday battery facts readable and subordinated.
2. **Epistemic Transparency on Every Value:** Every displayed number, status pill, or chart series visibly carries one of six labels: `Measured (OS API)`, `Observed Proxy`, `User-Entered`, `Model Estimate`, `Simulated`, or `Unavailable`.
3. **Warm Utility Over Settings Clutter or Fake Boosters:** Warm cream cards, dark outlines, bold tabular numerals, and flat scannable charts make the app feel approachable and trustworthy—never a flashing "RAM/Battery Cleaner" or decorative AI gimmick.
4. **Triple-Encoded Status (`Color + Icon + Text`):** Forecast risk, battery saver state, and freshness are never conveyed by color alone.
5. **Single Signature Isometric Motif:** A clean isometric battery + task-segment "energy path" SVG/illustration anchors *only* the Mission empty/hero state; all telemetry cards, sliders, and trajectory charts stay strictly flat for precision reading.

### 1.2 Research-to-UI Honesty Guardrails

No paper's lab accuracy or savings percentage is converted into a promotional UI badge. Each paper shapes only copy, hierarchy, and misunderstanding prevention:

| Research Paper | User Misunderstanding Prevented | Exact UI Label / Presentation Rule | Evidence Limitation |
|---|---|---|---|
| **Oliner et al. (2013) — *Carat*** (*Full Text, Local PDF*) | Believing a point remaining-time estimate (`"4h 12m left"`) is deterministic truth even on sparse or coarse `%` data. | Display **Low–High remaining ranges**, explicit **Confidence badges (`High`/`Medium`/`Low`/`Uncalibrated`)**, and clear `"Why confidence is wide"` text; suppress remaining-time estimates when unplugged evidence is insufficient. | Requires massive cloud cohort to disambiguate app hogs from device bugs; single offline phone cannot infer per-app culprits. |
| **Ma et al. (2013) — *eDoctor*** (*Full Text, Local PDF*) | Assuming the app at the top of a foreground list caused abnormal battery drain (`eDoctor`: only `32%` of culprits ranked #1). | Title Basics drain cues **"Signals Associated With Higher Recent Drain"** (temperature, thermal status, active cellular, slope) with an explicit note pointing to Android System Settings Battery Usage for OS views. | Relied on legacy `BatteryStats` hooks; ordinary unprivileged apps cannot run ROM-level phase diagnosis. |
| **Li, Liu & Mei (2018)** (*Full Text, Local PDF*) + | Trusting backward-looking TTE across an upcoming workload jump (`idle -> 4K + Nav`), or trusting uncalibrated `N_cal = 0` forecasts as exact. | Plot **Conventional Baseline** side-by-side against **Twin Range** with plain-English divergence text; show `"Uncalibrated Device Prior (N_cal = 0)"` banner on first run and **Measured vs. Predicted $\Delta\text{SOC}$** trace separately from replays. | Single 2015–16 device offline study; does not yield universal TTE accuracy without per-device calibration. |
| **AppScope (2012) & Eprof (2012)** (*Full Text, Online PDFs*) | Interpreting foreground duration (`UsageStatsManager`) or network bytes as exact per-app Watt-hours (`"Maps = 1.4 Wh"`). | Never render third-party app Watt-hour bars or percentages; label optional P1 routine inputs strictly `Observed Proxy (time only, not energy)` and explain post-activity radio tails conceptually. | Required kernel modules / framework instrumentation blocked to Play Store apps. |

---

## 2. Visual Tokens, Contrast Rationale, Typography & Motion Rules

### 2.1 Visual Color Tokens & Contrast Rationale

| Token Role | Hex / Spec | Origin | Pairing & WCAG AA/AAA Contrast Rationale |
|---|---|---|---|
| **Canvas (`bgCanvas`)** | `#FFFDF5` *(Warm Cream)* | Retained from GiGly ref | High-legibility warm neutral reduces glare while keeping dark text crisp. |
| **Card Surface (`bgCard`)** | `#FFFFFF` *(Pure White)* | Retained from GiGly ref | Separates sticker cards cleanly from `#FFFDF5` canvas with `2 dp` `#1E293B` border. |
| **Primary Ink & Borders (`inkPrimary`)** | `#1E293B` *(Deep Slate Ink)* | Retained from GiGly ref | Contrast vs `#FFFDF5` > `14:1` (AAA) and vs `#FFFFFF` > `14:1` (AAA). All numbers/body text use `#1E293B`. |
| **Muted Label Ink (`inkMuted`)** | `#475569` *(Slate 600)* | Derived for BatteryTwin AA safety | Guarantees `> 7.0:1` contrast on `#FFFDF5`/`#FFFFFF` for timestamps, provenance tags, and axis labels (no low-opacity grey text on numbers). |
| **Neutral Outline / Divider (`borderSubtle`)** | `#CBD5E1` / Shadow `#E2E8F0` | Retained from GiGly ref | Calm structure for inputs, dashed baseline separators, and non-urgent hard shadows. |
| **Primary Accent (`primaryViolet`)** | `#6D28D9` *(Deep Accessible Violet)* | Adapted (`uiux-ref` named violet without hex; `#6D28D9` chosen for AA+) | Contrast `> 6.8:1` with `#FFFFFF` button text and `> 6.6:1` on `#FFFDF5` for Twin chart line & CTAs. Soft tint `#EDE9FE` pairs with `#1E293B` (`> 11:1`). |
| **Safe / Measured Mint (`accentMint`)** | `#34D399` *(Mint)* / `#E3F5EC` *(Soft Mint Tint)* | Retained from GiGly ref | **Important Contrast Adjustment:** Always pair `#34D399` and `#E3F5EC` with **dark `#1E293B` text/icons** (`> 8.5:1` contrast), *not* white text (white on `#34D399` fails AA). |
| **Tight Margin / User Amber (`accentAmber`)** | `#FBBF24` *(Amber)* / `#FFF4DE` *(Soft Amber Tint)* | Retained from GiGly ref | Always pair `#FBBF24` and `#FFF4DE` with **dark `#1E293B` text** (`> 9.5:1`), used for `Tight Margin`, `Stale`, and `User-Entered` tags. |
| **At Risk / Simulated Rose (`accentCoralPink`)** | `#F472B6` *(Warm Pink)* / `#FCE7F3` *(Soft Tint)* / Border `#9D174D` | Retained non-punitive tone from GiGly ref | Pair `#F472B6` / `#FCE7F3` with **`#1E293B` text** (`> 6.2:1` on `#F472B6`, `> 11:1` on `#FCE7F3`) so alerts feel supportive, never punitive red. |

### 2.2 Typography, Spacing, Radii, Shadows, Icons & Charts
- **Typography (`Outfit` Headings + `Plus Jakarta Sans` Body/Labels; system sans fallback offline):**
  - Display / SOC Hero Numeral: `Outfit Bold`, `32 sp`, `tabularFigures()`
  - Screen Title: `Outfit ExtraBold`, `24–26 sp`, `#1E293B`
  - Card Title: `Outfit Bold`, `17 sp`; Body / Explanation: `Plus Jakarta Sans Medium`, `14–15 sp`
  - Uppercase Micro-Labels / Provenance Pills: `Plus Jakarta Sans Bold`, `11–12 sp`, letter-spacing `0.4`
- **Spacing, Radii & Elevation:** `8 dp` spatial grid (`16 dp` outer screen padding, `12 dp` card gaps); `16 dp` card corner radius; `999 dp` pill buttons & provenance tags; **`2 dp` solid `#1E293B` border** on primary cards/buttons; crisp **`4 dp`–`6 dp` hard offset shadow** (`#E2E8F0` normal, `#F472B6` only on `At Risk` hero alert); **flat `1 dp` `#CBD5E1` cards** for dense Evidence rows so shadows stay special.
- **Iconography:** `2 dp`–`2.5 dp` crisp stroke line icons inside small tinted circles (never filled gradients); every status pill pairs text + distinct shape (`check_circle` = `Comfortable`, `warning_amber` = `Tight Margin`, `error_outline` = `At Risk`, `block` = `Unlikely`, `schedule` = `Stale`).
- **Chart Rules (`fl_chart` + Custom Fan):** Strictly **flat** (zero 3D, zero glossy fills, zero filler grow animation on load):
  - *Series 1 (`Conventional Baseline` — `Model Estimate`):* Dashed dark-slate (`#475569`) line (`[6, 4]` dash).
  - *Series 2 (`BatteryTwin Base` — `Model Estimate` or `Simulated`):* Solid `#6D28D9` `3 dp` line + translucent `#6D28D9` (`18%` alpha) **Low–High Uncertainty Fan**.
  - *Series 3 (`Safety Reserve`):* Dotted `#9D174D` horizontal line (`"15% Reserve"`) with right-edge text label.
  - *Sub-Chart Fallback:* Every chart provides an expandable `"View Numeric Breakdown Table"` toggle for screen-reader and precision users.
- **Motion & Reduced-Motion Budget:**
  - *Signature Moment Only:* The `Mission Feasibility Pill` (`Comfortable` / `Tight Margin` / `At Risk` / `Unlikely`) uses a gentle overshoot pop (`0.9 -> 1.04 -> 1.0`, `320 ms`) **only** when a mission forecast first renders.
  - *Calm Rest of App:* Charts render instantaneously with zero bar/line draw lag; navigation tabs use `180 ms` cross-fade; secondary button tap gives subtle press offset (`+2 dp`).
  - *Reduced Motion:* Triggered automatically when **OS `MediaQuery.disableAnimationsOf(context)` is true OR Stay On Saver is ON**: replaces all pop/scale/slide transitions with instant (`0 ms`) or subtle opacity swaps cleanly.

---

## 3. Navigation Architecture & Screen Role Contract (Shipped Layout)

Four primary bottom-bar destinations (`Today`, `Plan`, `Improve`, `History`), secondary header `Settings` route (`/settings`), and a quiet header pill `Ask Stay On` (opening the modal assistant sheet cleanly from every primary screen without adding a 5th bottom tab or floating FAB):

```mermaid
flowchart LR
    Nav["Bottom NavigationBar (4 Primary Destinations: Today, Plan, Improve, History)"]
    Nav --> S1["1. Today\n(Live battery %, charge state, concise 3-row check, collapsed details & demo)"]
    Nav --> S2["2. Plan\n(Templates/custom switch, horizon & reserve steppers, 1-line activity cards)"]
    Nav --> S4["3. Improve\n(Original vs Simulated side-by-side, #1 top option + See more, app controls, OS checklist)"]
    Nav --> S5["4. History\n(Learning status, plain accuracy summary, recent plans, routines when present, collapsed Technical details)"]

    S1 -->|"Primary CTA: 'Plan next activity'"| S2
    S2 -->|"CTA: 'See battery forecast'"| S3["Plan Result (Step 2 of 2)\n(Ending % range, Plan forecast vs Recent-rate guess, chart/table)"]
    S3 -->|"CTA: 'Compare improvements'"| S4
    S1 & S2 & S3 & S4 & S5 -->|"Header button: 'Ask Stay On'"| AI["Ask Stay On Sheet\n(Tool-backed assistant & structured cards)"]
    S1 & S2 & S3 & S4 & S5 -->|"Header gear"| Set["Settings (/settings)\n(Theme Light default/System/Dark, Motion, Cadence, Alerts, Assistant Model)"]
```

### 3.1 Single-Home Screen Roles & Stage 02 Declutter Rules

Each fact has one primary home to eliminate duplicate switches, stacked provenance tags, and walls of explanatory prose on phone screens:

| Screen / Route | Primary First-Viewport Content | Collapsed / Moved Off-Fold / Secondary Dialogs |
|---|---|---|
| **`Today` (`/`)** | App title `Stay On`, `Ask Stay On` pill, `Settings` gear, live battery `%`, charging state, concise 1-sentence insight, primary CTA `Plan next activity`, slim `Demo trace active` + `Return to live phone` bar only when replay active, concise 3-row `Battery & Device Check`. | Raw electrical sensors (`mV`, current, capacity), model version string, `Sample scenario (Demo)` replay triggers, and OS Battery Saver explanation live behind collapsed `Device details` / `Sample scenario (Demo)` accordions. |
| **`Plan` (`/plan`)** | `Step 1 of 2 · Plan`, quick template chips + `Custom plan`, `Time until next charge` stepper + quick chips (`45m`/`60m`/`120m`/`240m`), `Safety reserve target` stepper, `Activity Sequence` 1-line metadata summaries, `See battery forecast`. | Redundant continuous sliders removed (steppers + chips only); per-activity brightness, signal, camera, and thermal dropdowns live inside the `_EditSegmentSheet` modal. |
| **`Plan Result` (`/plan/forecast`)** | `Step 2 of 2 · Result`, single provenance pill + verdict badge, big ending `%` range, side-by-side `Plan forecast` vs `Recent-rate guess` cards, `Compare improvements`, trajectory chart/table toggle. | Duplicate top header provenance tag and verbose baseline explainer paragraphs trimmed; subsystem/reason bullets kept concise. |
| **`Improve` (`/improve`)** | Short 1-line subtitle, compact `Original plan` vs `Simulated preview` side-by-side tiles, `#1` highest-ranked recommendation visible first with `See more options (N)` disclosure, `Stay On App Controls` (`Apply Stay On optimizations` bundle + link `Individual switches in Settings`), curated prep checklist + destination-confirmed OS Settings buttons. | Secondary recommendations (`#2+`) behind `See more options`; skipped reasons inside `Why some options were skipped`; individual Stay On Saver / Reduced Motion / Assistant switches reside solely in `Settings` (no duplicate switches on `Improve`). |
| **`History` (`/history`)** | `Phone Learning` status card, plain-language `How accurate past plans were` card (`_UserAccuracySummaryCard`), `Recent Plans` partition tabs (`Measured` / `Simulated`) with clickable detail sheets, `Learned Routines` **only when available** (`learnedRoutines.isNotEmpty`). | Calibration scalars (`alpha_dev`, `N_cal`), `Personalization Validation (LORO)`, diagnostic audit ring buffer, excluded runs breakdown, numeric table view toggle, JSON/CSV SAF exports, `Clear All Local Data`, and `Settings` button live behind collapsed `Technical details & data` (`ExpansionTile`). |
| **`Settings` (`/settings`)** | Single home for preferences & controls across clean numbered sections: Appearance (`Light` default / `System` / `Dark`, `Reduced motion`), Monitoring (`Stay On Saver`, `Background check-in`), Alerts (low `%` / forecast / heat toggles), Assistant & privacy (`Offline deterministic` / local model status, privacy info), Optimize (`Open Improve & Safe Actions`), About (`Clear All Local Data`, model metadata). | Detailed monitoring cadence bounds (`60s` / `15m+` best-effort) and Android declared-permissions breakdown moved into `Icons.info_outline` modal dialogs rather than multi-paragraph inline banners. |

---

## 4. Screen-by-Screen Specifications & Annotated Text Wireframes

### Screen 1 (`S1`): Everyday Battery Center / Home
- **Purpose & User Question:** Ground the user in real device state (*"What is my phone doing right now, is Battery Saver on, what signals explain recent drain, and can I launch my Mission Twin immediately?"*).
- **Hierarchy:** (1) Top Mode & Freshness Strip -> (2) Live SOC & Charging Hero Card -> (3) Mission Launch CTA Card (flagship hook!) -> (4) Everyday Basics Telemetry Grid + System Saver vs Stay On Saver Card -> (5) Cautious Drain Signals Card.
- **Annotated Text Wireframe:**
```text
+-----------------------------------------------------------------------+
| [Badge: LIVE DEVICE]  [Switch: Replay Mode]    Freshness: Fresh (10s) |
+-----------------------------------------------------------------------+
|  STAY ON · A BatteryTwin                              [System Saver: OFF]|
|  +-----------------------------------------------------------------+  |
|  |  38%   [Measured (OS API)]          Discharging · Unplugged     |  |
|  |  Est. Remaining: ~3h 40m - 4h 30m   [Model Est. · Medium Conf.] |  |
|  |  Health Status: Good [Measured]     (Check OS Settings for %)   |  |
|  +-----------------------------------------------------------------+  |
|                                                                       |
|  +-----------------------------------------------------------------+  |
|  | [Isometric Battery -> Task Path Illustration]                   |  |
|  | PLAN NEXT MISSION: Can your 38% finish before next charge?      |  |
|  | [> Quick Forecast: 90m Nav + Camera + Video  ] (Primary Violet) |  |
|  +-----------------------------------------------------------------+  |
|                                                                       |
|  LIVE TELEMETRY                     |  BATTERY SAVER BOUNDARY         |
|  Voltage: 3,780 mV [Measured]       |  System Saver: OFF [Measured]   |
|  Temp:    33.5 C   [Measured]       |  [Open OS Saver Settings]       |
|  Thermal: Light    [Measured]       |  -----------------------------  |
|  Current: -315 mA  [Measured]       |  Stay On Saver (App Only):      |
|  Energy:  Unavailable [OEM omitted] |  [Toggle: OFF -> 60s/Reduced]   |
|                                                                       |
|  SIGNALS ASSOCIATED WITH RECENT DRAIN [Model Estimate / Proxy]        |
|  • Elevated pack temp (33.5 C) + Active Cellular transport            |
|  Note: Third-party apps cannot measure exact per-app Watt-hours.      |
+-----------------------------------------------------------------------+
```
- **Primary / Secondary Actions:** Primary = `"Forecast 90m Preset / Plan Mission"` (routes to `S2`/`S3`); Secondary = `"Enable Stay On Saver"` (direct self-throttle) or `"Open OS Saver Settings"` (handoff).
- **Critical States:**
  - *First Run / No History:* Shows inline dismissible privacy summary card (`"Local SQLite only · No permission gates"`); Remaining-time displays `"Unavailable — needs >=10m unplugged data (or try Mission Twin now)"`.
  - *Missing Current/Energy Sensor:* Displays exact text `"Unavailable"` with subtle tooltip explaining OEM fuel-gauge omission (`0`/`MIN_VALUE` never shown).
  - *Charging:* Pill turns Mint (`"Charging (AC) · Baseline paused"`); Remaining-time estimate hides cleanly (`"Paused while plugged in"`).
  - *Stale Background (`>30m` gap):* Amber banner `"Last sample 3h 10m ago — stale"` with `"Refresh Now"` button.
  - *OS Battery Saver ON / Return From Settings:* Shows `"System Battery Saver: ON (Measured)"` without nagging to re-enable; automatically re-reads `isPowerSaveMode` on `onResume`.
- **Animation & Accessibility:** No bounce on telemetry numerals; `tabularFigures()` prevents jitter on 10s polls; all buttons `>= 48 dp`; TalkBack reads `"38 percent, Measured OS API, Discharging"`.

---

### Screen 2 (`S2`): Mission Planner & Task-Segment Editor
- **Purpose & User Question:** Let the user specify upcoming activity segments, context, next-charge deadline, and reserve (*"What am I about to ask my phone to do before I reach a charger?"*).
- **Hierarchy:** (1) Step Switcher (`Edit Plan | Forecast & Compare`) + Presets Strip -> (2) Charge Horizon & Safety Reserve Bar -> (3) Ordered Task Segments List -> (4) `"Run Twin Forecast"` Sticky Candy CTA.
- **Annotated Text Wireframe:**
```text
+-----------------------------------------------------------------------+
|  [ Edit Plan (Active) ]  [ Forecast & Compare ]      [Preset Picker]  |
+-----------------------------------------------------------------------+
|  [Isometric Hero Header (only when custom list empty) / Compact Pill] |
|  NEXT CHARGE & RESERVE  [User-Entered]                                |
|  Next charger in:  [-]  90 min  [+]     Safety reserve: [-] 15% [+]   |
|  ===================================================================  |
|  PLANNED ACTIVITY SEQUENCE (Total: 90 / 90 min assigned)              |
|  +-----------------------------------------------------------------+  |
|  | 1. Navigation          45 min     [Priority: Critical]          |  |
|  |    Brightness: High · Signal: Weak 5G · Location: High GPS      |  |
|  +-----------------------------------------------------------------+  |
|  | 2. Camera + 4K Video   30 min     [Priority: Normal]            |  |
|  |    Mode: 4K30 · Brightness: High · Thermal: Warm Outdoor        |  |
|  +-----------------------------------------------------------------+  |
|  | 3. Messaging / Standby 15 min     [Priority: Deferrable]        |  |
|  |    Signal: Weak 5G                                              |  |
|  +-----------------------------------------------------------------+  |
|  [ + Add Activity Block ]                                             |
|  [ > Run Stay On Forecast ] (Full-width Primary Violet Button)        |
+-----------------------------------------------------------------------+
```
- **Primary / Secondary Actions:** Primary = `"Run BatteryTwin Forecast"`; Secondary = `"+ Add Activity Block"`, `"Load Preset"`, `"Delete Segment"` (with 5s Undo snackbar).
- **Critical States:** *Empty* displays the signature isometric energy-path illustration + `"Start with 90-min preset or add first task"`; *Duration > Horizon* offers one-tap `"Extend charge deadline to match"` or inline validation warning; *Optional P1 Usage Denied* keeps full manual/preset UI with zero nagging.
- **Accessibility:** `+ / -` `48 dp` steppers alongside sliders for durations and reserve `%`.

---

### Screen 3 (`S3`): Twin Forecast & Conventional Baseline Comparison
- **Purpose & User Question:** Deliver the flagship verdict (*"Can my 38% battery finish this mission above my 15% reserve, why does BatteryTwin disagree with conventional drain extrapolation, and how uncertain is it?"*).
- **Hierarchy:** (1) Signature `Mission Feasibility Pill` + Ending Range -> (2) Dual Trajectory Chart (`Baseline` vs `Twin Low/Base/High` + `Reserve`) -> (3) Baseline Divergence Explanation -> (4) Driver Breakdown & Uncertainty Factors -> (5) Action CTA (`"Explore What-If Tradeoffs"`).
- **Annotated Text Wireframe:**
```text
+-----------------------------------------------------------------------+
|  [ Edit Plan ]  [ Forecast & Compare (Active) ]    [Badge: LIVE/SIM]  |
+-----------------------------------------------------------------------+
|  +-----------------------------------------------------------------+  |
|  |  (!) AT RISK   [Model Estimate · Uncalibrated Prior (N_cal = 0)]|  |
|  |  Projected Ending Charge:  3% (Low) · 8% (Base) · 13% (High)    |  |
|  |  Safety Reserve Target:   15% [User-Entered]                    |  |
|  +-----------------------------------------------------------------+  |
|                                                                       |
|  TWIN VS. CONVENTIONAL BASELINE CHART (Flat, Clean, No 3D)           |
|  100%|                                                                |
|   38%|*--- _ _ Conventional Baseline: 28% [Model Est.]               |
|      |    \  `--.. Plan Forecast (Violet): 8%  (Shaded Low 3%..High 13%) |
|   15%|............................................ 15% Reserve Line  |
|    0%+----------------------------------------------------------->    |
|       0m          45m (Nav)      75m (4K Cam)    90m (Next Charge)    |
|  [Toggle: Show Numeric Timeline Table]                                |
|                                                                       |
|  WHY BASELINE & TWIN DISAGREE [Model Estimate]                        |
|  • Baseline extrapolates recent idle drain (6.5%/h -> looks safe).    |
|  • Upcoming 4K Video + Weak 5G increases load above recent idle rate.  |
|  • Uncertainty wide: Cold start (N_cal=0) + Cellular uplink variance. |
|                                                                       |
|  MODELED SUBSYSTEM DRIVERS [Model Estimate - Prior Weights]           |
|  Camera/ISP [========]  Display [======]  Radio+Tail [====]  GPS [=]  |
|                                                                       |
|  [ > Explore Safe What-If Tradeoffs ] (Primary Violet Candy CTA)      |
+-----------------------------------------------------------------------+
```
- **Critical States:**
  - *Cold Start (`N_cal = 0`):* Explicitly flags `"Wide band — uncalibrated device prior (N_cal = 0)"`.
  - *Charging at Forecast Time:* Sub-banner reads `"Phone is currently charging — forecast assumes unplugging now from 38%"`; Baseline line switches to `"Conventional Baseline: Unavailable while charging"`.
  - *Missing Current Sensor / Stale Baseline:* Baseline line labeled `"Baseline Stale (>30m)"` or `"1%-step baseline"`, uncertainty driver explicitly cites `%`-only quantization.
  - *Deterministic Replay Mode:* Top border switches to subtle pink/slate pill `[SIMULATED REPLAY TRACE — Not Measured Phone Drain]`.
- **Animation:** Single signature overshoot pop (`320 ms`, disabled under reduced-motion) on the `AT RISK / COMFORTABLE` Feasibility Pill **only**; `fl_chart` renders instantaneously without bar/curve animations.

---

### Screen 4 (`S4`): What-If Sandbox & Action Handoff
- **Purpose & User Question:** Let the user test safe counterfactual adjustments and distinguish what BatteryTwin changes itself vs. what requires user Settings or plan edits (*"How can I shift this mission back above reserve, and what is the quality tradeoff?"*).
- **Hierarchy:** (1) Side-by-Side Counterfactual Header (`Unchanged` vs `Simulated Adapted` vs `Baseline`) -> (2) Interactive What-If Switches -> (3) Ranked Policy Cards (Benefit Direction, Confidence, Tradeoff, Action Tier) -> (4) Apply / Undo / Settings Handoff Footer.
- **Annotated Text Wireframe:**
```text
+-----------------------------------------------------------------------+
|  WHAT-IF & SAFE POLICY           [All Counterfactuals: SIMULATED]     |
+-----------------------------------------------------------------------+
|  Unchanged: 8% Base (At Risk)  -->  Adapted [Simulated]: 19% (Tight/  |
|                                     Comfortable depending on scenario)|
|  ===================================================================  |
|  [Toggle ON] Switch Video 4K -> 1080p30         [Tier: User Plan]     |
|    Benefit: Substantial draw reduction · Conf: Med · Tradeoff: Sharper|
|    detail reduced; Navigation GPS untouched.                          |
|  [Toggle ON] Cap Screen Brightness <= 60%       [Tier: Settings Handoff]|
|    Benefit: Modest display reduction · Conf: Med · [Open Display Set.]|
|  [Toggle ON] Enable Stay On Saver               [Tier: Direct In-App] |
|    Changes ONLY Stay On (60s poll, pause motion, defer own work).      |
|    [Apply Stay On Saver Now]                                          |
|  [Toggle OFF] Review System Battery Saver       [Tier: OS Settings]   |
|    Note: Android prevents silent toggle. [Open OS Saver Settings]     |
|                                                                       |
|  [ Save Tradeoff Plan ]                       [ Reset / Undo All ]    |
+-----------------------------------------------------------------------+
```
- **Prohibited Copy Guardrail:** Cards **never** display fabricated `"+9% SOC saved"` or `"84% completion probability"` banners; they display **Benefit Direction** (`Substantial` / `Modest` / `Minor`), updated **`Simulated` Low/Base/High ending range + qualitative RiskBand**, **Confidence**, and **Quality Tradeoff**.
- **Critical States:** *Intent Unsupported on OEM ROM* displays inline fallback path (`"Open Settings -> Battery -> Battery Saver"`); *User returns from Settings* re-reads live `isPowerSaveMode` cleanly without assuming success.

---

### Screen 5 (`S5`): Evidence Trace, Calibration & Privacy Settings
- **Purpose & User Question:** Provide transparency over local calibration, real timed phone checks vs. simulated replays, optional access toggles, export, and wipe (*"Is BatteryTwin actually learning accurately on my phone, and can I delete my data?"*).
- **Hierarchy:** (1) Calibration Status Card (`alpha_dev`, `N_cal`, last update/skip reason) -> (2) Evidence Trace List (`Timed Measured Runs` strictly tabbed/badged separately from `Simulated Replays`) -> (3) Privacy & Permissions Card -> (4) Export & `"Clear All Local Data"` Controls.
- **Annotated Text Wireframe:**
```text
+-----------------------------------------------------------------------+
|  EVIDENCE & PRIVACY                                [Local SQLite Only]|
+-----------------------------------------------------------------------+
|  DEVICE CALIBRATION  [Model Estimate]                                 |
|  alpha_dev: 1.00 (Default Prior)   Clean Windows (N_cal): 0           |
|  Capability: ChargeCounter Active · EnergyCounter Unavailable         |
|  Last Audit: "Charging break skipped calibration (4m ago)"            |
|  ===================================================================  |
|  EVIDENCE TRACE         [Tab: Measured Phone Runs]  [Tab: Replays]    |
|  (Empty State: No completed unplugged 15m+ runs yet. Leave BatteryTwin|
|   unplugged across a session or run a timed validation test.)         |
|  ===================================================================  |
|  PRIVACY & OPTIONAL PERMISSIONS                                       |
|  • Core telemetry works with ZERO dangerous permissions & Airplane Mode|
|  • Optional Routine Usage Access (P1): OFF [100% Manual Fallback]     |
|  [ Export Evidence Trace (JSON/CSV) ]  [ Clear All Local Data (Coral) ]|
+-----------------------------------------------------------------------+
```
- **Critical States:** *Empty* explains clearly how clean unplugged windows accrue `N_cal`; *Clear All Local Data* shows confirmation modal and resets `alpha_dev = 1.0`, `N_cal = 0`; *Export canceled* leaves DB unchanged cleanly.

---

## 5. Forecast Confidence & Battery Saver State Matrix

| State Dimension | Variant | Visual Badge & Text Copy | Provenance Badge | Interactive Action Permitted |
|---|---|---|---|---|
| **Forecast Confidence** | **`Uncalibrated` (`N_cal = 0`)** | `"Uncalibrated Device Prior — wide range"` (Amber tint) | `Model Estimate` | Run forecast + encourage clean unplugged observation |
| **Forecast Confidence** | **`Low` (Stale / `%`-only / Weak 5G)** | `"Low Confidence — stale or coarse % step"` (Amber tint) | `Model Estimate` | Show reason bullets + allow manual Refresh |
| **Forecast Confidence** | **`Medium` / `High` (`N_cal >= 3`, Fresh)** | `"Calibrated (N_cal samples) · Fresh"` (Mint tint) | `Model Estimate` | Narrower fan curve shown cleanly |
| **Risk Verdict** | **`Comfortable`** | Icon `check_circle` + `"Comfortable — clears reserve"` (Mint `#E3F5EC`) | `Model Estimate` / `Simulated` | Confirm / Save plan |
| **Risk Verdict** | **`Tight Margin`** | Icon `warning_amber` + `"Tight Margin — near reserve"` (Amber `#FFF4DE`) | `Model Estimate` / `Simulated` | Highlight What-If button |
| **Risk Verdict** | **`At Risk` / `Unlikely`** | Icon `error_outline` / `block` + `"At Risk"` / `"Unlikely"` (Soft Pink `#FCE7F3`, `#9D174D` border) | `Model Estimate` / `Simulated` | Prioritize What-If tradeoffs |
| **System Battery Saver** | **`ON` (`isPowerSaveMode == true`)** | `"System Battery Saver: ON"` (Mint `#E3F5EC`, no enable prompt) | `Measured (OS API)` | Suggest Stay On Saver if OFF |
| **System Battery Saver** | **`OFF` (`isPowerSaveMode == false`)** | `"System Battery Saver: OFF"` (Slate `#F1F5F9`) | `Measured (OS API)` | `"Open OS Battery Saver Settings"` handoff |
| **System Battery Saver** | **`Unknown / Unsupported`** | `"System Battery Saver: Unavailable"` (Slate `#F1F5F9`) | `Unavailable` | Show manual Settings instructions |
| **User Return From Settings** | **Toggled ON vs Left OFF** | Re-queried live state (`"Now ON"` or `"Remains OFF"`) | `Measured (OS API)` | Offer Stay On Saver directly if still OFF |
| **Stay On Saver** | **`ON` (Own-app only)** | `"Stay On Saver: ON (This app only)"` (Mint `#E3F5EC`) | `Measured (OS API)` | One-tap `"Turn Off / Undo"` |

---

## 6. Accessibility & Color-Blindness Checklist

- [x] **No Color-Only Encoding:** Every Risk badge, Saver toggle, Provenance pill, and Freshness warning pairs color with **explicit text + distinct icon**, and chart lines pair **dash pattern vs solid stroke**.
- [x] **Deuteranopia / Protanopia / Tritanopia Safe:** Primary Deep Violet (`#6D28D9`) vs. Dark Slate (`#1E293B`) vs. Light Tint Backgrounds (`#E3F5EC` / `#FFF4DE` / `#FCE7F3`) remain luminance-separated across all three major color-vision deficiencies.
- [x] **Contrast Compliance:** Body text and numbers use `#1E293B` on `#FFFFFF`/`#FFFDF5` (`> 14:1` AAA) and `#1E293B` on `#34D399`/`#FBBF24`/`#F472B6` pills (`>= 6.2:1` AA+).
- [x] **Touch Targets:** All buttons, chips, segment steppers (`+/-`), and switches enforce minimum `48 × 48 dp` hit area.
- [x] **Screen Reader & Chart Accessibility:** Every `fl_chart` includes a semantic overview description plus an inline `"Show Data Table"` toggle; numeric telemetry uses `tabularFigures()` and reads full unit names (`"millivolts"`, `"degrees Celsius"`, `"percent"`).
- [x] **Reduced Motion:** Honors OS `disableAnimationsOf` AND Stay On Saver toggle by disabling pop/slide motion cleanly.

---

## 7. Source-Reference Audit: Retained, Changed & Rejected Choices (From GiGly Ref)

| Source Element (`uiux-reference-gigly-source.md`) | Decision | Exact BatteryTwin Treatment |
|---|---|---|
| Warm cream `#FFFDF5`, crisp white `#FFFFFF` cards, dark slate `#1E293B` ink & `2 dp` borders | **Retained** | Core visual identity for calm, non-settings-clutter mobile legibility. |
| `Outfit` + `Plus Jakarta Sans` type pairing, `16 dp` radii, pill buttons, hard offset shadows | **Retained** | Applied to telemetry cards, Mission timeline cards, and sticky forecast CTAs (with tabular numerals added). |
| Clean flat `fl_chart` styling (zero 3D, zero bar-grow filler motion) | **Retained** | Applied to Baseline vs. Twin fan trajectory chart and subsystem driver bars. |
| Motion restraint rule (1 signature bounce + `prefers-reduced-motion` fallback) | **Retained** | Applied *only* to the Mission Feasibility Verdict pill; turned off under OS reduced-motion or Stay On Saver. |
| White text on Mint (`#34D399`) / Amber / Pink badges | **Changed** | Switched to dark slate `#1E293B` ink on Mint/Amber/Pink fills to guarantee WCAG contrast compliance. |
| Unspecified `accent` violet hex (`"base design system missing"`) | **Changed (Transparently Specified)** | Defined `#6D28D9` specifically for BatteryTwin to pass `> 6.6:1` contrast rather than guessing missing base tokens. |
| GiGly Fairness Badge, `-2 deg` tilted cards, confetti patterns, gig/OCR/chat copy | **Rejected** | Excluded completely; replaced with horizontal orthogonal cards, Provenance pills, and a single hero isometric battery+path motif. |
