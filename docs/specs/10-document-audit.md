# Cross-Document Review & Approval Pack (Gate D): Stay On: A BatteryTwin (`SNH-AD-03`)

**Document ID:** `BT-AUDIT-10`  
**App Name & Tagline:** **Stay On** (*A BatteryTwin*) — Launcher: `Stay On`  
**Event & Track:** SpectoV National Hackathon 2026 (`SNH'26`) — Track 3: App Development (`SNH-AD-03`: *BatteryTwin: Predictive Battery Intelligence*)  
**Audited Suite:** `docs/specs/01-PRD.md` through `09-backend-privacy-security.md` (`9` planning documents)  
**Official Pages & Platform Docs Re-Checked:** December 5, 2026  
**Audit Policy:** Underlying documents `01`–`09` were **not** silently modified; proposed cross-document fixes are logged in Section 3 for participant approval.

---

## 1. Executive Verdict: **CLEARED FOR STAGE 01 (Subject to Physical Handset Connection Before Stage 09)**

All **nine planning documents (`01`–`09`)**, cross-document reconciliations (`AUD-01`–`AUD-04`), and `bt-hybrid-v1.0` parameters are approved and synchronized on `2026-12-05`. Target repository **`c:\SHARAN PROJECTS\SNH Hiring\app`** (`git init`) is initialized on **Option B (Flutter `3.44.6` / Dart `3.12.2` + Thin Kotlin Adapter)**, and the empty APK smoke build (`flutter build apk --debug`) **PASSED** (`89.2s`, `146,211,748` bytes). Per participant Stage 00 approval (`A4`), Stages 01–08 proceed on offline Dart/Flutter checks and Android emulator until the physical Android phone is attached via `ADB` for hardware telemetry verification and Stage 09 evaluation. Official portal `HH:MM` cutoff on December 6, 2026 remains `TBD—verify` by the participant.

---

## 2. Sixteen-Point Checklist Audit Across Documents `01`–`09`

| # | Audit Criterion | Status | Audited Evidence Across `01`–`09` |
|---|---|---|---|
| **1** | Focused on `SNH-AD-03` mobile BatteryTwin | **PASS** | `01`–`09` consistently specify an Android-first mobile prototype (`SNH-AD-03`), not a website or desktop tool. |
| **2** | All 6 official outcomes map to features & acceptance criteria | **PASS** | `01-PRD.md` §5 defines the exact 6-outcome matrix (`FR-01`–`FR-09`, `P0` core loop, offline/latency/honesty acceptance checks). |
| **3** | Everyday basics + flagship Mission Twin balanced | **PASS** | `01-PRD.md` §4 and `06-ui-ux-spec.md` §4 (`S1`–`S3`) keep Everyday Basics subordinate to the Mission Twin decision loop. |
| **4** | System Battery Saver, Stay On Saver & guided settings distinct | **PASS** | `01`, `02`, `03`, `04`, `06`, `07` enforce Two-Tier separation: System Saver (`read-only + ACTION_BATTERY_SAVER_SETTINGS` handoff), Stay On Saver (`own app only`), and User Plan Changes. |
| **5** | Zero unsupported silent Saver or cross-app control promises | **PASS** | `07-platform-capabilities.md` §2 explicitly proves `WRITE_SETTINGS` and `ACTION_VOICE_CONTROL_BATTERY_SAVER_MODE` cannot toggle Battery Saver; root/ADB/Accessibility excluded everywhere. |
| **6** | Background behavior states best-effort, pause, and stale impact | **PASS** | `02` §6.5, `03` §7, `04` §2.4/`WF-11`, and `07` §3 align on `10s/60s` foreground polling, `0` background timers/wakelocks, `>= 15m` Doze-deferrable scheduler, and `>30m` `Stale` confidence widening. |
| **7** | Every metric uses one of 6 provenance states | **PASS** | All docs enforce `Measured (OS API)`, `Observed Proxy`, `User-Entered`, `Model Estimate`, `Simulated`, or `Unavailable`. |
| **8** | Zero per-app Wh claims or fabricated savings/probabilities | **PASS** | `01`–`09` forbid third-party per-app Wh, unvalidated completion probabilities, and `%` savings banners (*exception noted in pre-PRD `referred-research-papers/README.md`, logged as Finding #3*). |
| **9** | Field -> Data Model, Permission -> Workflow/TRD, Screen -> PRD | **PASS (RECONCILED)** | Screens `S1–S5` match `FR-01`–`FR-09`, permissions match across `03`/`04`/`07`/`09`, and canonical 7-table schema (`AUD-01`) is synchronized across `02`/`03`/`04`/`05`. |
| **10** | Diagrams agree on stack, native bridge, SQLite & No-Backend | **PASS** | Mermaid diagrams across `02` (6 diagrams), `03` (4 diagrams), `04` (4 diagrams), `05` (ER), `06` (Nav), `08` (Model), and `09` (Trust boundary) consistently depict Flutter+Kotlin (or Kotlin fallback), local SQLite, and Zero Cloud Server. |
| **11** | Research claims cite relevant papers with method/access/limit | **PASS** | Every quantitative or methodological citation traces to verified access level, device/sample context, and limitations. |
| **12** | Every doc (`01`–`09`) has a focused research trace section | **PASS** | Verified present in `01` §10, `02` §3, `03` §9, `04` §4, `05` §3, `06` §1.2, `07` §6, `08` §2–3, and `09` §5. Zero title-only citation sections. |
| **13** | Source audit splits 26 core + 3 supplemental & preserves access status | **PASS** | `08-research-model-evaluation.md` §2 audits `#1–26` core + `#27–29` supplemental, separating `7` local PDFs, `13` full-text online works, and `9` non-decisive `E4` abstract/metadata/repo/summary items. |
| **14** | UI reference adapted (not copied); accessibility & readable charts specified | **PASS** | `06-ui-ux-spec.md` transfers warm cream `#FFFDF5` / dark ink `#1E293B` / deep violet `#6D28D9`, fixes bright-badge contrast (`#1E293B` text), limits isometric art to empty/hero anchor, rejects GiGly domain copy, and specifies `48 dp` / data-table / reduced-motion rules. |
| **15** | AI/third-party tools, models, libraries & datasets have disclosure plan | **PASS** | `09-backend-privacy-security.md` §7 + `03-TRD.md` §2 specify permissive licenses, zero bundled LLMs, and SNH'26 disclosure of libraries/papers/AI assistance. |
| **16** | Submission assets & demo align with official format & deadline | **PASS** | `01-PRD.md` §1, §9, and `09-backend-privacy-security.md` §1.2 align with live-verified `SNH'26` rules (`Dec 6, 2026`, `max 5-min` video, GitHub repo, 5-section Drive PPT + App Dev checklist). |

---

## 3. Pass / Fix Matrix (Proposed Corrections — Pending User Approval)

| Finding ID | Document(s) & Section / Line Refs | Contradiction / Gap Found | Severity | Recommended Correction | Owner |
|---|---|---|---|---|---|
| **AUD-01** | `02-system-architecture.md`, `03-TRD.md`, `04-workflows.md` vs. **`05-data-model.md`** | Provisional table names reconciled to canonical 7 tables (`device_capabilities`, `battery_samples`, `calibration_profiles`, `missions`, `mission_segments`, `forecast_runs`, `recommendation_decisions`). | **Medium** | **APPLIED & APPROVED** (2026-12-05 participant approval). | Docs Author |
| **AUD-02** | `02-system-architecture.md`, `04-workflows.md`, `05-data-model.md` vs. **`06-ui-ux-spec.md`** | Forward links updated to `[06-ui-ux-spec.md](./06-ui-ux-spec.md)`. | **Low** | **APPLIED & APPROVED** (2026-12-05). | Docs Author |
| **AUD-03** | `03-TRD.md`, `04-workflows.md` vs. **`07-platform-capabilities.md`** | Stale "scheduled later" notes updated to `[07-platform-capabilities.md](./07-platform-capabilities.md)`. | **Low** | **APPLIED & APPROVED** (2026-12-05). | Docs Author |
| **AUD-04** | `01-PRD.md` (`FR-07`) & `02` vs. **`03-TRD.md` (§2, §12)** | Aligned to `"JobScheduler / WorkManager (>= 15 min)"` (`JobScheduler` zero-dep offline default). | **Low** | **APPLIED & APPROVED** (2026-12-05). | Docs Author |
| **AUD-05** | [referred-research-papers/README.md](../../referred-research-papers/README.md) (§1.1, §2, §5.2, §8) vs. **`01`–`09`** | Historical pre-PRD findings draft contained illustrative `"18% / 84% probability"` and `"+9% SOC"` examples; `01`–`09` and `08` §1.2 reject unvalidated probabilities. *(Note: `research/` files are preserved unchanged per prompt instructions.)* | **Informational (Reconciled)** | Keep [referred-research-papers/README.md](../../referred-research-papers/README.md) preserved untouched; treat `01-PRD.md` + `08-research-model-evaluation.md` §1.2 as authoritative over earlier draft notes. | Participant |
| **AUD-06** | Toolchain & Handset Verification (`03-TRD.md` §1, §12) | Empty APK smoke build **PASSED** (`app-debug.apk`, `2026-12-05`); `adb devices -l` still shows `0` connected physical phones. | **Deferral Approved (Participant)** | Participant approved (`A4`) proceeding Stages 01–08 on offline tests/emulator first; connect physical handset before Stage 04 device probe & Stage 09 evaluation. | Participant |

---

## 4. Research Source-Audit Verification Summary

Checked every cited paper across `01`–`09` against [papers/README.md](../../referred-research-papers/README.md) and:
- **Core Forecasting (`Li 2018`, `Long 2026`, `Wu 2026`):** Full texts verified. `Li 2018` supports explicit future mission planning + `F12` Stage-0 comparison + censored $\Delta\text{SOC}$ eval; `Long 2026` supports `<20%` low-SOC/thermal curvature; `Wu 2026` supports lightweight coupled additive ODEs while its omitted RC ODEs (`Sec. 3.1`) bar pretending to solve full electrochemistry.
- **App Energy & Diagnosis (`AppScope 2012`, `Eprof 2012`, `eDoctor 2013`, `Carat 2013`, `Li 2020`):** Full texts verified. None permit third-party Play Store per-app Wh attribution; `eDoctor` (`32%` #1 rank) + `Carat` (`95%` CIs) justify cautious cues and uncertainty bands; `Li 2020` (`37.3%` Net-Fail/Flight bugs) justifies Signal Quality context.
- **Subsystems & Measurement (`PowerTutor/PowerBooter 2010`, `GreenHub Farmer 2019`, `Pereira 2021`, `Gupta 2024`, `Groza 2024`, `Chameleon 2011`, `V-edge 2013`):** Full texts verified. `Gupta 2024` grounds modern display+connectivity dominance and 5G uplink counter blindspots; `Groza 2024` backs `CHARGE_COUNTER` + `ENERGY_COUNTER` fallback (noting non-significance); `Pereira 2021` + `Zhang 2010` prove selection bias and cross-device variance (`62%`).
- **Adaptive / Background (`No-Sleep 2012`, `HUSH 2015`, `Jigsaw 2010`, `Rosen 2015`, plus non-decisive `E4` `5GSaver 2024`, `ALD 2016`, `Chon 2014`, `Nakai 2025`, `Hu 2026`, `E-MANAFA 2023`, and supplemental `#27–29`):** Zero runtime features depend on kernel/ROM/carrier privileges or `E4` abstract-only claims (`07` §6, `08` §2).

---

## 5. Final Approved-Decision Baseline & Unresolved Questions

### 5.1 Locked Plan Summary (Subject to Your Gate D Confirmation)
- **App Identity & Product:** **Stay On: A BatteryTwin** (`Stay On` launcher name; `A BatteryTwin` tagline); Mission-first offline Android mobile digital twin (`bt-hybrid-v1.0` Stage-0 EWMA Baseline + Stage-1 Subsystem Integrator + Stage-2 Passive Calibration & `Low/Base/High` + Qualitative `RiskBand`), backed by calm Everyday Basics (`S1`–`S5`).
- **Privacy & Controls:** Intentional **No Backend / No Accounts / No Remote Analytics / Zero Cloud AI**; local 7-table `batterytwin.db` (`30-day` retention, `allowBackup="false"`, `"Clear All Local Data"`); core APK requires **only `ACCESS_NETWORK_STATE`**; Two-Tier Saver boundary cleanly separating `Stay On Saver` (own app) from read-only `System Battery Saver` + `ACTION_BATTERY_SAVER_SETTINGS` handoff.
- **Visual Spec:** Warm cream `#FFFDF5`, crisp `#FFFFFF` cards, dark `#1E293B` ink & `2 dp` borders, deep violet `#6D28D9` primary, triple-coded badges, flat `fl_chart` comparisons, single isometric hero anchor, WCAG AA+ & reduced-motion support.

### 5.2 Remaining Human-Owned Pre-Release Checks
1. **Physical Test Device:** Connect physical Android handset via `ADB` before Stage 04 hardware verification and Stage 09 timed validation (`A4` participant deferral).
2. **Portal Cutoff Timestamp:** Verify the exact **December 6, 2026 `HH:MM` cutoff** inside your authenticated `SNH'26` dashboard/emails.
