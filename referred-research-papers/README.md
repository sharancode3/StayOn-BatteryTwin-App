# Referred Research Papers

Peer-reviewed academic literature and reference datasets consulted while designing Stay On (`bt-hybrid-v1.0`, subsystem energy modeling, thermal derating, and diagnostic calibration). Check each publisher's license before redistributing PDFs.

**Library count:** 26 papers reviewed in total: 7 verified local PDFs and 19 additional papers reviewed online. Of the 26, 25 concern smartphone power/runtime, mobile energy management, or app-level energy measurement; one is adjacent lithium-ion cell-level modeling. Openly downloadable PDFs are stored locally below; publisher-hosted papers without direct PDF redistribution rights are cited with canonical DOI and author links.

## Downloaded and verified PDFs

| Local PDF | Paper | Year | Relevance |
|---|---|---:|---|
| [long-2026-pinephone-electrothermal-tte.pdf](long-2026-pinephone-electrothermal-tte.pdf) | Long et al., “Predicting smartphone battery time-to-empty (TTE) on an open-source PinePhone platform: A modular electro-thermal continuous-time model” ([PLOS One](https://doi.org/10.1371/journal.pone.0355305)) | 2026 | Physics-based TTE, thermal effects, workload scenarios |
| [li-2018-smartphone-battery-life-prediction.pdf](li-2018-smartphone-battery-life-prediction.pdf) | Li, Liu & Mei, “Predicting Smartphone Battery Life based on Comprehensive and Real-time Usage Data” ([arXiv](https://arxiv.org/abs/1801.04069)) | 2018 | ML from current-session/history, censored TTE evaluation |
| [greenhub-farmer-2019-android-energy-mining.pdf](greenhub-farmer-2019-android-energy-mining.pdf) | Matalonga et al., “GreenHub Farmer: Real-world data for Android Energy Mining” | 2019 | Real-world Android telemetry collection and dataset pipeline |
| [pereira-2021-greenhub-dataset.pdf](pereira-2021-greenhub-dataset.pdf) | Pereira et al., “GreenHub: a large-scale collaborative dataset to battery consumption analysis of Android devices” ([DOI](https://doi.org/10.1007/s10664-020-09925-5)) | 2021 | Cross-device field data and observational battery analysis |
| [zhang-2010-powerbooter-powertutor.pdf](zhang-2010-powerbooter-powertutor.pdf) | Zhang et al., “Accurate Online Power Estimation and Automatic Battery Behavior Based Power Model Generation for Smartphones” ([PowerTutor project](https://ziyang.eecs.umich.edu/projects/powertutor/)) | 2010 | Component-level power modeling and calibration |
| [liu-2013-edoctor-abnormal-battery-drain.pdf](liu-2013-edoctor-abnormal-battery-drain.pdf) | Ma et al., “eDoctor: Automatically Diagnosing Abnormal Battery Drain Issues on Smartphones” ([USENIX](https://www.usenix.org/conference/nsdi13/technical-sessions/presentation/ma)) | 2013 | App-phase analysis and actionable abnormal-drain diagnosis |
| [oliner-2013-carat-energy-diagnosis.pdf](oliner-2013-carat-energy-diagnosis.pdf) | Oliner et al., “Carat: Collaborative Energy Diagnosis for Mobile Devices” ([SenSys PDF](https://www.cs.helsinki.fi/group/carat/pubs/caratSensys13.pdf)) | 2013 | Cohort baselines, anomaly confidence, user-facing recommendations |

All seven files passed PDF metadata/readability checks. The older power-model and diagnostic papers are included for methodology; their phone/OS-specific coefficients and results should not be assumed to transfer to current phones.

## Relevant papers reviewed online; PDF not saved

| Paper | Source | Access note |
|---|---|---|
| Wu et al. (2026), “A Sensor-Aware Physics-Based Framework for Continuous Smartphone Battery State and Lifetime Prediction” | [Sensors DOI](https://doi.org/10.3390/s26154707) · [full article](https://www.mdpi.com/1424-8220/26/15/4707) | Article text accessible; PDF endpoint returned 403 and PMC attempt returned HTML |
| Hu et al. (2026), “A Fusion Mechanism-Coordinated Dynamic Modeling Approach for Smartphone Battery Depletion Prediction” | [Energies DOI](https://doi.org/10.3390/en19153669) | Article text accessible; publisher PDF endpoint returned 403 |
| “Battery depletion time prediction based on T-SPM” (2026) | [Springer open article](https://doi.org/10.1186/s44147-026-01101-8) | PDF endpoint returned HTML; cell-level model is adjacent background |
| “Predicting smartphone battery usage using cell tower ID monitoring” (2014) | [Publisher article](https://doi.org/10.1016/j.pmcj.2013.06.003) | Paper abstract and indexed text reviewed; no valid PDF saved |
| “Control of Battery Usage in Smartphones Based on a Regression Model” (2025) | [IEEE DOI](https://doi.org/10.1109/ICCE-Taiwan66881.2025.11207917) | Abstract-only access; no full text available |
| Ding et al. (2024), “Energy Optimization for Mobile Applications by Exploiting 5G Inactive State” | [IEEE DOI](https://doi.org/10.1109/TMC.2024.3377696) · [author PDF](https://www.emnets.cn/zh/publication/tmc-5gsaver/Energy_Optimization_for_Mobile_Applications_by_Exploiting_5G_Inactive_State.pdf) | Full author version reviewed online; requires carrier cooperation for direct radio-state control |
| Gupta et al. (2024), “3 W’s of smartphone power consumption: Who, Where and How much is draining my battery?” | [ACM DOI](https://doi.org/10.1145/3636534.3695905) · [author page/PDF](https://wayslab.github.io/ue-power/) | Full three-page paper reviewed; ODPM measurements on Pixel 7a and trend check on Samsung S23+ |
| Dong & Zhong (2011), “Chameleon: A Color-Adaptive Web Browser for Mobile OLED Displays” | [arXiv paper/PDF](https://arxiv.org/abs/1101.1240) | Full text reviewed; OLED-specific, older-device measurements |
| Xu et al. (2013), “V-edge: Fast Self-constructive Power Modeling of Smartphones Based on Battery Voltage Dynamics” | [USENIX paper](https://www.usenix.org/conference/nsdi13/technical-sessions/presentation/xu_fengyuan) · [author PDF](https://www.cs.wm.edu/~qxlixx/paper/nsdi13.pdf) | Full paper reviewed; method requires voltage-dynamics access beyond ordinary app APIs |
| Lu et al. (2010), “The Jigsaw Continuous Sensing Engine for Mobile Phone Applications” | [ACM SenSys PDF](https://sensys.acm.org/2010/Papers/p71-Lu.pdf) | Full paper reviewed; adaptive sensing method tested on legacy phone platforms |
| Kim et al. (2016), “An Adaptive Location Detection Scheme for Energy-Efficiency of Smartphones” | [DOI and full article](https://doi.org/10.1016/j.pmcj.2016.04.012) | Full article text reviewed; reported savings come from simulations |
| Rosen et al. (2015), “Revisiting Network Energy Efficiency of Mobile Apps: Performance in the Wild” | [ACM DOI](https://doi.org/10.1145/2815675.2815686) · [author PDF](https://web.eecs.umich.edu/~zmao/Papers/IMC2015.pdf) | Full paper reviewed; 20-user, 342-app observational study, older app/network ecosystem |
| Yoon et al. (2012), “AppScope: Application Energy Metering Framework for Android Smartphones using Kernel Activity Monitoring” | [USENIX paper and PDF](https://www.usenix.org/conference/atc12/technical-sessions/presentation/yoon) | Full paper reviewed; process-level models rely on kernel visibility and device-specific power coefficients |
| Pathak et al. (2012), “Where is the energy spent inside my app? Fine Grained Energy Accounting on Smartphones with Eprof” | [ACM DOI](https://doi.org/10.1145/2168836.2168841) · [author PDF](https://www.cs.columbia.edu/~lierranli/coms6998-7Spring2014/papers/eprof_eurosys2012.pdf) | Full paper reviewed; instruments app routines and explicitly allocates asynchronous hardware tail energy |
| Pathak et al. (2012), “What is keeping my phone awake? Characterizing and Detecting No-Sleep Energy Bugs in Smartphone Apps” | [ACM MobiSys PDF](https://www.cs.columbia.edu/~lierranli/coms6998-11Fall2012/papers/nosleep_mobisys12.pdf) | Full paper reviewed; static analysis found wakelock lifecycle bugs, but targets legacy Android APIs |
| Chen et al. (2015), “Smartphone Background Activities in the Wild: Origin, Energy Drain, and Optimization” | [ACM MobiCom PDF](https://www.sigmobile.org/mobicom/2015/papers/p40-chenA.pdf) | Full paper reviewed; HUSH personalized screen-off background suppression, requiring OS-level control |
| Li et al. (2020), “Detecting and Diagnosing Energy Issues for Mobile Applications” | [ISSTA paper](https://doi.org/10.1145/3395363.3397350) · [author PDF](https://yepangliu.github.io/files/ISSTA2020.pdf) | Full paper reviewed; tests input sequences and contexts such as poor network to find app energy bugs |
| Groza et al. (2024), “A Developer-Oriented Framework for Assessing Power Consumption in Mobile Applications: Android Energy Smells Case Study” | [Sensors full article](https://doi.org/10.3390/s24196469) | Full paper reviewed; controlled smell/refactoring comparisons on one older Android device |
| Rua & Saraiva (2023), “E-MANAFA: Energy Monitoring and ANAlysis tool For Android” | [ASE paper](https://doi.org/10.1145/3551349.3561342) · [open tool repository](https://github.com/greensoftwarelab/E-MANAFA) | Tool paper and repository reviewed; software-based component estimates, not a privileged live meter for all installed apps |

## Scope exclusion

The 2025 BatteryLife benchmark paper focuses on battery-cell cycle-life/capacity degradation across electrochemical datasets. That can inform long-term battery health, but it is not the same as predicting whether a smartphone can finish a planned workload before its next charge, so it is not included in the 26-paper reviewed set.
