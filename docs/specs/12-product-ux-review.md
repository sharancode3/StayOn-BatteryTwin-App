# BatteryTwin Product and UX Review

**Review date:** 2026-12-05  
**Scope:** Official SNH-AD-03 brief, participant screenshots, current Flutter/Kotlin implementation, existing product documents, and the BatteryTwin paper library. This is a review and implementation plan; the app itself was not changed in this review.

## Executive decision

Keep the playful geometric art direction and the Flutter/Kotlin implementation. Redesign the product flow around one plain question:

> **Will my phone finish the things I need to do before I can charge again, and what is the smallest change that helps?**

The current project has a substantial forecast and simulation foundation, but the first screen presents device diagnostics before explaining the benefit. The forecast uses internal terms before it answers the user's decision. Several navigation controls also compete with each other. The participant screenshots confirm that this is a product-comprehension problem, not a need to discard the visual identity.

The next work should simplify the experience and correct misleading evidence before adding more sensors or AI. The implementation prompts in define the ordered work.

## What SNH'26 asks for

The [official BatteryTwin challenge](https://snh.hiringspectov.com/tracks/app-dev/#snh-ad-03) asks for a mobile Battery Digital Twin that predicts energy needs for a user's future workload. It names application behavior, CPU/GPU utilization, network conditions, sensor use, display activity, user routine, charging opportunities, and upcoming tasks as relevant factors. Its central prediction is whether the device can complete the intended workload before the next charging opportunity.

The working prototype is expected to demonstrate:

1. Energy consumption monitoring
2. Workload prediction
3. Battery forecasting
4. Future-task simulation
5. Adaptive resource management
6. Comparison with conventional battery management

These are the organizer's outcomes. Features such as battery health diagnosis, app-by-app blame, generative chat, and continuous background tracking are not named as required outputs.

## What the current app does

The current app already has live Android battery readings, a forecast baseline, mission scenarios, What-If simulation, local storage, calibration, privacy controls, and a replay mode. Its primary stack is Flutter with Riverpod and GoRouter, local SQLite, and a Kotlin Android adapter. Preserve this work and improve it in place.

The current mission model mostly predicts a **user-entered activity plan** from whole-device battery readings and model priors. It does not continuously observe other apps' exact energy consumption, CPU/GPU use, all sensor activity, user routines, or charging opportunities. The manifest currently requests network-state access only. Do not describe user-entered task profiles as measured app behavior.

## Findings from participant screenshots and source review

| Priority | Finding | Evidence and required correction |
|---|---|---|
| P0 | The app's purpose is not stated in the first viewport. | The Battery screen leads with the brand, live/replay controls, telemetry labels, and forecast buttons. Add one short sentence explaining the mission-level benefit, then make the current battery state and one useful next action the visual focus. See [Basics screen](../../app/lib/features/basics/presentation/basics_screen.dart) and the attached Battery screenshot. |
| P0 | Too much engineering detail is presented as ordinary user content. | Repeated “Measured (OS API)” pills, raw sensor fields, “bt-hybrid-v1.0”, “N_cal”, “alpha_dev”, and sampling-threshold explanations compete with the decision. Keep a concise status in the primary view; move provenance, algorithm version, raw diagnostics, and calibration scalars into an optional “How this works” or “Device details” area. Keep accessibility descriptions and honest provenance available. |
| P0 | The forecast result is hard to interpret. | The screenshot shows “At risk” and “0% · 0% · 18%” against a 15% reserve, followed by an unavailable conventional baseline and “Uncalibrated prior (N_cal = 0)”. Lead with a sentence such as “This plan may finish below your 15% reserve.” State whether that conclusion is measured, modeled, or simulated, explain the most important reason, and show an improvement action. Do not show an unvalidated completion probability. |
| P0 | Mission navigation can feel like a loop. | The bottom tab calls GoRouter branch navigation with the current branch's initial route on reselect. The Plan branch contains both /mission and /mission/forecast, while a second step switcher also changes those routes. Tapping the already-selected Mission tab while viewing Forecast can send the user back to Plan. Make Plan a clearly labeled workflow, preserve its current step when the tab is reselected, and provide an explicit “Edit plan” action. See [shell navigation](../../app/lib/core/widgets/shell_scaffold.dart), [routes](../../app/lib/app/router.dart), and [mission step switcher](../../app/lib/features/mission/presentation/mission_step_switcher.dart). |
| P0 | The current display can show a contradictory current reading. | The screenshot displays “0 mA” while its detail says “Unavailable on this device.” The formatter rounds microamps to whole milliamps, so a small non-zero reading can become a displayed zero; the tile's detail can use a different availability path. Display “Unavailable” consistently when the reading is invalid or too small to report meaningfully. Never combine a zero-looking value with an unavailable explanation. See [battery formatter](../../app/lib/core/formatters/battery_formatters.dart) and [telemetry tile](../../app/lib/features/basics/presentation/basics_screen.dart). |
| P0 | Passive observations are incorrectly labeled as timed mission validation. | An accepted passive unplugged interval creates a “Measured Unplugged Window” mission, assumes social browsing/low brightness/good network, and records a completed timed validation. That does not establish what the user was doing. Keep passive telemetry, calibration observations, and user-confirmed mission validation as separate record types. Never create measured accuracy evidence from an assumed workload. See [controller path](../../app/lib/features/telemetry/presentation/battery_center_controller.dart) and [calibration service](../../app/lib/domain/evidence/calibration_lifecycle_service.dart). |
| P1 | First launch has privacy copy, not a useful BatteryTwin check. | The app already performs a capability probe and reads a snapshot, but the first-run card only asks the user to acknowledge a privacy notice. Turn the existing safe read into a plain-language Battery & Device Check. No new permission should be needed. See [initialization](../../app/lib/platform/lifecycle_telemetry_coordinator.dart) and [first-run card](../../app/lib/features/basics/presentation/basics_screen.dart). |
| P1 | The background control text promises more than the code does. | “Charging-only check-in” appears in the UI, but the Saver path changes the app's polling mode and updates constraints without scheduling the periodic job. The JobService stores only its latest check-in metadata, not a sequence of samples for the forecast. Either build a real, bounded best-effort history flow or remove the active-check-in claim. Never promise continuous background monitoring. See [coordinator](../../app/lib/platform/lifecycle_telemetry_coordinator.dart), [Android plugin](../../app/android/app/src/main/kotlin/dev/stayon/stay_on/BatteryTwinPlatformPlugin.kt), and [check-in service](../../app/android/app/src/main/kotlin/dev/stayon/stay_on/SnapshotCheckInJobService.kt). |
| P1 | Capability work is repeated unnecessarily. | Every foreground poll runs a capability probe and then reads a snapshot; the timer repeats this every 10 seconds. Cache capability data and probe on first launch, a meaningful platform change, an aged profile, or an explicit check. Poll live values separately. See [refresh loop](../../app/lib/platform/lifecycle_telemetry_coordinator.dart). |
| P1 | Missing PowerManager data can appear as Battery Saver OFF. | The Kotlin reader falls back to false when PowerManager is absent. Represent this as unavailable, not as a measured OFF value. See [TelemetryReader](../../app/android/app/src/main/kotlin/dev/stayon/stay_on/TelemetryReader.kt). |

## Target navigation and user journey

Keep four stable primary destinations, but give them names that match the user's goals:

| Destination | Purpose |
|---|---|
| **Today** | Current charge, brief Battery & Device Check, one useful insight, and the “Plan next activity” action. |
| **Plan** | Choose upcoming activities and the next charge horizon; run the BatteryTwin forecast and compare it with the conventional recent-rate baseline. |
| **Improve** | Test low-impact tradeoffs, compare their estimated effect, and apply only actions the app is allowed to perform after clear user intent. |
| **History** | Review previous plans and observed outcomes. Put calibration detail, export, data deletion, and privacy under clearly labeled secondary areas here. |

Target flow:

**Open Today → understand current battery state → plan activities → receive a plain-language feasibility result → compare an improvement → explicitly apply or keep the original plan → review the result later in History.**

The Forecast screen remains part of the Plan workflow, not a competing fifth destination. Switching tabs must not silently discard a draft or reset the current Plan step. A route with no plan must explain how to create one.

## Battery & Device Check design

Run a read-only check on first launch and after a sufficiently long observation gap. Reuse the current platform adapter and saved history. Show only:

- Current charge and whether the phone is charging
- Temperature/thermal status when supported
- OS Battery Saver state when available
- Which useful battery signals this phone provides
- Last observation time and whether enough valid local history exists for personalization
- One grounded next step, or a calm “still learning this phone” state

Do not call this a battery-health diagnosis. A one-time Android battery-health category is not an accurate State-of-Health percentage. Do not claim exact per-app energy or blame another app. If the user returns after a gap, mark the *history gap* separately from the new reading's freshness and do not calibrate across the gap.

## Research findings to apply

The library records **26 papers reviewed: 7 verified PDFs stored locally and 19 additional papers reviewed online**. Use the study methods and limitations; do not copy their device-specific coefficients or headline savings as claims about this device.

| Research line | Product decision |
|---|---|
| Li et al. (2018) and GreenHub (2019/2021) | Recent and historical use can improve runtime forecasts, but learning credible user patterns takes longer traces and is device-dependent. Use a transparent cold-start prior, then local calibration with explicit data-quality rules. Do not claim a personal ML model after a few readings. |
| PowerTutor/PowerBooter (2010), Gupta et al. (2024), Long et al. (2026), and Hu et al. (2026) | Component and thermal effects matter, but phone, modem, display, and battery characteristics vary. Use these works to choose features and uncertainty drivers; do not transfer old or one-device power coefficients as measured facts. Do not implement cell chemistry models without cell-specific parameters and validation data. |
| Carat and eDoctor (2013), AppScope and Eprof (2012), and energy-diagnosis work | Energy diagnosis can require large cohorts, app instrumentation, kernel hooks, or system privileges. Keep BatteryTwin focused on whole-device planned-workload feasibility. Treat app time/traffic as behavioral proxies, not watt-hours. |
| Rosen et al. (2015), HUSH (2015), Jigsaw (2010), 5GSaver (2024), and Li et al. (2020) | Radio tail, retries, weak connectivity, sensing cadence, and background work are legitimate scenario factors. Use user-selected network/task assumptions when the signal is not observable. Transfer adaptive-sampling ideas only to BatteryTwin's own work; do not claim control over other apps or modem state. |

Recommended model direction: retain a transparent recent-rate baseline, task-segmented workload estimate, conservative device priors, and low/base/high uncertainty range. Personalize with a bounded residual update only on eligible, correctly described observations. Keep replay data out of calibration and accuracy metrics. Evaluate against real device runs with held-out windows; expose MAE/RMSE and interval coverage only after a meaningful measured sample count.

Do not replace the deterministic energy engine with an LLM. A generative AI Battery Assistant added in the approved `Stage 02+` roadmap (`research/battery-twin/ai-settings-implementation-prompts/00-shared-agent-context.md`) operates strictly on demand via typed tool calls grounded in live telemetry, planner, simulator, settings, and safe optimization state, while `bt-hybrid-v1.0` and explicit `ActivityAdherence`-gated residual calibration compute all energy numbers. The user-facing reason for a forecast comes from the model's structured factors, not invented by a free-form model.

## Competitive landscape and product differentiation

The review checked current Play Store listings and Android help pages on 2026-12-05. AccuBattery already promotes charge/discharge monitoring, remaining-use estimates, charge speed, battery capacity/health estimates, and app-associated usage. Its listing says app usage combines charge-controller readings with foreground-app information and notes that Android's vendor power profiles can be inaccurate. Battery Guru already presents capacity/health estimates, live charging current and temperature, screen-on/off history, app-associated usage when Usage Access is granted, drain alerts, reports, and historical sessions; its listing also calls out that background restrictions can interrupt collection. Android's own Pixel help shows app battery usage and user controls for selected apps.

This means BatteryTwin should not try to win by adding more raw tiles, another health percentage, or an “AI” label. Its defensible product difference is **predictive mission planning**: the user names a sequence of upcoming activities and a charging deadline; BatteryTwin compares that plan with a recent-rate baseline, makes uncertainty visible, and tests the smallest task-quality tradeoff that may help. Competitor features can change, so the implementation agent must not claim that no other product has mission planning without checking current listings.

Source links: [AccuBattery Play listing](https://play.google.com/store/apps/details?id=com.digibites.accubattery), [Battery Guru Play listing](https://play.google.com/store/apps/details?id=com.paget96.batteryguru), and [Google Pixel battery usage guide](https://support.google.com/pixelphone/answer/6090612).

## Android capability boundaries

Android supports reading Battery Saver state and opening its Settings screen. The Settings action is a handoff; the user changes the system setting there. The voice-control Battery Saver action is reserved for an active voice-interaction session, not a normal application button. [Android Settings API](https://developer.android.com/reference/android/provider/Settings) · [PowerManager API](https://developer.android.com/reference/android/os/PowerManager)

If the product later offers global display brightness control, it must be an optional, clearly explained special-access flow, with preview, explicit consent, capability checks, restoration, and an off-by-default fallback. Android documents that modifying system settings requires the user to grant the app this capability. [Settings.System API](https://developer.android.com/reference/android/provider/Settings.System)

Background work is opportunistic. Android documents a 15-minute minimum interval for periodic WorkManager work and that JobScheduler may defer jobs according to device state and system scheduling. Use background work for best-effort check-ins only; do not promise exact sampling or run a permanent polling service to make the demo look continuous. [WorkManager periodic interval](https://developer.android.com/develop/background-work/background-tasks/persistent/getting-started/define-work) · [JobScheduler](https://developer.android.com/reference/android/app/job/JobScheduler)

## Visual direction

Preserve the warm cream canvas, dark ink, bold outlined cards, playful geometric/isometric artwork, and clear tactile buttons. Reduce the number of cards and the amount of repeated copy. Use a restrained brand palette: warm neutral surfaces, dark ink, one violet primary accent, and semantic status tints only when they communicate measured risk/safety. Do not color every card differently. Use the current illustration as a signature moment rather than repeating decorative art in every section.

## Execution order

1. Navigation, state preservation, and shared visual hierarchy.
2. Today screen, first-run/resume check, and telemetry-value honesty.
3. Plan-to-forecast decision loop.
4. Improve actions and safe adaptation.
5. Telemetry, calibration, background behavior, and evidence correctness.
6. History/privacy simplification.
7. Accessibility, end-to-end review, physical-device verification, and demo polish.

Use the agent-ready prompts in. The current app has no Git commits, so the implementing agent must inspect and preserve the working tree rather than assuming a clean baseline or creating a commit without authorization.
