# Logic that should move into the shared core: candidates (2026-12-08)

Read-only survey of branch `claude/sweet-edison-goz7rj` at `a1e30bb32`. The rules applied are those in `docs/fork/AGENT_RULES.md` ("Android is a
shell around the shared core"), `docs/fork/android/CORE-ONLY-PLAN.md` and `docs/fork/android/STATUS.md`. Every claim
below comes from reading the code. Nothing was built or run, so a "concrete input" is a worked example traced
through the source, not an observed output.

## How to read this

- **Where:** `file:line` today. Kotlin paths are relative to `android/app/src/main/java/com/noop/`.
- **Twin:** the other platform's copy, and whether the two can disagree.
- **Target:** the package the logic belongs in. "StrandCore" means a pure type beside `StoreReader`, `StressMath` or
  `CarriedRecovery`.
- **Op:** the new operation on the one JNI door (`CoreCall.run(op, argsJSON)` in `Packages/NoopCoreJNI`), plus a
  thin Kotlin wrapper in `com.noop.core`. No new `@_cdecl` export is needed for any candidate.
- **Size:** S (under a day, one commit), M (2 to 4 commits), L (a commit series of its own).
- **Benefit:** 1 to 5. A 5 is a live divergence in a score or a stored value. A 1 is a duplicate that cannot
  currently disagree.
- **Rank:** benefit divided by effort (S=1, S-M=1.5, M=2, M-L=2.5, L=3). Ties go to the higher benefit.

Context for every candidate: on Android the core is always present (`NoopApplication.kt:81` sets
`IntelligenceEngine.coreOwnsScores = { SwiftCore.available }`). So a Kotlin computation that is still called is
either a second readout of something the core also computes, or the only copy of logic iOS keeps in an app target.
Since the Shared symlink farm (`Packages/NoopCoreJNI/Sources/NoopCore/Shared`, 208 app files), much "app-target"
Swift is already compiled into the Android core. A Kotlin twin of one of those files is pure duplication.

## Ranked list

| # | Candidate | Benefit | Size | Ratio | Proven divergence |
|---|---|---|---|---|---|
| C2 | Today's Effort target band (one resolver) | 4 | S | 4.0 | yes (Android vs iOS, and three readouts inside Android) |
| C4 | Charge recalibration epochs owned by the core | 4 | S | 4.0 | yes (the core coach on Android reads epoch 0) |
| C5 | Daily stress model (`StressModel`) | 4 | S | 4.0 | yes (Android ignores the recalibration cut) |
| C1 | Daily-row merge: the #993 bare-sleep rule and one merge for all Android readers | 5 | S-M | 3.3 | yes (live regression; widget/notification vs Today) |
| C6 | Body clock bins and habitual wake | 3 | S | 3.0 | yes (Android always assumes 07:00) |
| C10 | Score words and bands | 3 | S | 3.0 | yes (inside Apple: Rest 75 is "Good" on one screen and "Fair" on another) |
| C3 | Rest composite rebuilt from daily rows (`RestScorer`) | 4 | S-M | 2.7 | none found; a score kept as a Kotlin copy with no oracle |
| C23 | Today-row selection and carry rules | 3.5 | S-M | 2.3 | yes (Android uses the calendar day, iOS the logical day) |
| C7 | Fused record builder | 2.5 | S | 2.5 | yes (metric set, day window, owner priority) |
| C15 | Caffeine log and estimate | 2.5 | S | 2.5 | likely (separate stores; Health intakes) |
| C17 | HR zone set, time in zone, live zone | 2.5 | S | 2.5 | yes (classic live hero uses fixed %HRmax) |
| C19 | Smart alarm next-fire resolver | 2.5 | S | 2.5 | not shown |
| C14 | Manual sleep writes (add nap, edit times) | 3.5 | S-M | 2.3 | not shown; the stored row is composed in Kotlin |
| C8 | Vital signs snapshot (Health tab and dashboard bands) | 4 | M | 2.0 | yes (row selection, skin-temperature lead) |
| C11 | Trends report, week review, window stats | 3 | S-M | 2.0 | yes (week start; "All history" capped at 800 days) |
| C12 | Sleep page model (`SleepModel`) | 5 | L | 1.7 | not shown; about 900 Kotlin lines against about 660 Swift |
| C16 | Hydration log and history | 2.5 | S-M | 1.7 | feature gap (iOS has per-drink entries) |
| C13 | Remaining file importers and the CSV exporter through `StrandImport` | 4 | M-L | 1.6 | not shown; separate parsers write stored inputs |
| C9 | Charge breakdown (drivers, tier, calibration nights) | 3 | M | 1.5 | swept identical today (oracle) |
| C18 | Notification decision policies | 3 | M | 1.5 | not shown |
| C21 | Kotlin fallbacks to delete | 3 | M | 1.5 | only when the core is not loaded |
| C20 | Swept Kotlin analytics copies still called by Forge screens | 2 | M | 1.0 | no (oracles hold them equal) |
| C22 | Apple: the symlinked app files compiled into the core | 2 | L | 0.7 | no (structural) |

## Candidates

### C1. Daily-row merge: the #993 rule and one merge for every Android reader

- **Where:** `data/WhoopRepository.kt:3322` (`mergeDaily`), `:3122` (`bareSleepAggregate`), `:3162`
  (`unionByDay`/`coalesceDay`), `:2269`/`:2305`/`:2333` (`daysMerged`, `daysMergedFlow`, `recentDaysMergedFlow`).
  Kotlin-merge readers: `ble/WhoopConnectionService.kt:351` and `:128-134` (ongoing notification and the
  background widget producer), `ingest/WhoopCsvExporter.kt:356` (CSV export), `ai/AiCoach.kt:111,200,355`
  (fallback coach), `testcentre/AndroidDiagnostics.kt:406`, `ui/AppViewModel.kt:2587` (`mergedDays`, before its
  core swap). Core-merge readers: `ui/AppViewModel.kt:896-901` (`recentDays` through `CoreDailyRows.rows`) and
  every core op (coach, momentum, illness, cycle, goals, fitness, energy, sleep debt, journal effects).
- **What:** the per-day precedence of imported and computed daily rows.
- **Twin:** `Packages/StrandCore/Sources/StrandCore/StoreReader.swift:651` (`mergeDaily`), used by
  `CoreRead.dailyRows` (`Packages/NoopCoreJNI/Sources/NoopCore/CoreRead.swift:329`). **They disagree.** The Swift
  merge has no #993 rule (a bare imported sleep total never overrides a scored night) and additionally applies
  `applyingEditedSleepSessions`. The Kotlin comment "No Swift twin needed: only Android's HC importer backfills
  under the strap source" stopped being true on 2026-11-01, when the core became Android's only reader: Health
  Connect still writes bare `my-whoop` rows (`ingest/HealthConnectImporter.kt:59-84,1128`).
  *Input:* Health Connect row `{day 2026-12-07, totalSleepMin 450, efficiency null, stages null}`, computed row
  `{totalSleepMin 402, efficiency 0.91, deep 80, rem 95, light 227}`. Kotlin gives 402 with the computed stages. The
  core gives 450 beside the computed stage minutes, an inconsistent row. So Today (core) and the widget and
  notification (Kotlin) show different sleep for the same night, and every core reader on Android has the #993 bug
  back.
- **Target:** StrandCore (`StoreReader.mergeDaily`: add `bareSleepAggregate`, with a test). Android readers switch
  to `read.dailyRows` (exists; `CoreDailyRows.rows`), and the Kotlin merge is deleted.
- **Op:** existing `read.dailyRows`. The widget producer and the notification need a change signal; they already
  combine `CoreShadow.dataRevision`.
- **Size:** S-M. **Benefit:** 5.
- **Analysis migration:** decide. `JournalEffectsPass` and `EnergyCorrections` read `mergeDaily`. If either stores
  what it derives, the change is a source-precedence change, so the answer is "yes" and the change rides on the
  unshipped recipe. iOS output is unchanged in practice, because Apple Health rows live under `apple-health`.

### C2. Today's Effort target band

- **Where:** `ui/CoupledLogic.kt:46-58` (`todayBandOverride`, a `@Volatile` global set at
  `core/CoreTrainingGuidance.kt:218` only when guidance was read in this process; `optimalStrainRange`),
  `ui/forge/ForgeScorePages.kt:62-63` (`effortTargetStored`: Charge band only), `ui/AppViewModel.kt:1267-1274`
  (strain-target notifier: advice, else the Charge band).
- **Twin:** `Strand/Screens/CoupledView.swift:385-388` (`todayBand`: the persisted `TrainingGuidanceAdviceStore`
  band, else the Charge band) and `:718`; `Strand/Forge/ForgeToday.swift:14`;
  `StrandiOS/Forge/ForgeScoreDetailViews.swift:25` and `ForgeChargeDetailView.swift:160` (advice target, else the
  Charge band); `Strand/App/AppModel.swift:3176` (notifier). **They disagree.** *Input:* Charge 72, morning advice
  capped at 10 to 14. iOS Effort page: 10 to 14. Android Effort page: 14 to 18 (`ForgeScorePages` ignores the
  advice). Android Coupled card in a process that has not read guidance yet: 14 to 18. The notifier on both
  platforms: 10 to 14.
- **Target:** StrandTraining (beside the morning advice) or StrandAnalytics: `EffortTarget.today(recovery:, advice:)`
  over the stored advice. One function, and every readout calls it.
- **Op:** `today.effortTarget` → `{low21, high21, lowStored, highStored, source: "advice"|"charge"|null}`.
- **Size:** S. **Benefit:** 4.

### C3. Rest composite rebuilt from daily rows (`RestScorer`)

- **Where:** `analytics/AnalyticsEngine.kt:1548` (`object RestScorer`), `:1771` (`restFromDaily`). It is called in
  nine files outside `analytics/`: `ble/WhoopConnectionService.kt:133` (widget Rest), `ui/TodayScoring.kt:93` (the
  Charge driver's sleep term), `data/WhoopRepository.kt` (`dailyColumn` for `sleep_performance` in the resolver
  fallback), `ui/SleepHeroLogic.kt`, `ui/SleepModelLogic.kt`, `ui/WeeklyDigestCard.kt`, `ui/InsightsScreen.kt`,
  `ui/InsightsHubScreen.kt`, `ui/AppViewModel.kt`.
- **What:** the 0 to 100 Rest score (weights, personalised need, restorative share, consistency).
- **Twin:** `Packages/StrandAnalytics/Sources/StrandAnalytics/AnalyticsEngine.swift:1284` (`Rest`), `:1435`
  (`composite(daily:inputs:)`). There is no oracle file for it in `android/app/src/test/resources/core_parity/`.
  No disagreement was found by reading, but a future Rest change in the core leaves the widget and the Charge
  driver row on the old formula with nothing failing.
- **Target:** StrandAnalytics (exists). Kotlin reads Rest as a series (`CoreRead.Metric.Rest`, exists) or asks per row.
- **Op:** existing `read.metricSeries`/`read.tileHistory` for series; a new `math.restFromDaily` for the few
  row-shaped callers until they read series.
- **Size:** S-M. **Benefit:** 4.

### C4. Charge recalibration epochs owned by the core

- **Where:** `analytics/Baselines.kt:122,664` (keys and `recalibrateRecoveryBaselines`, writing Kotlin
  `NoopPrefs`), `ui/forge/ForgeSettingsScoreRepair.kt:138`. The epochs are passed into the core per call at
  `core/CoreShadow.kt:267-268` and `core/CoreMomentum.kt:53-54`, and read for the Kotlin breakdown at
  `ui/AppViewModel.kt:953-954`.
- **Twin:** `Packages/NoopCoreJNI/Sources/NoopCore/CoreCoachData.swift:66-70` resolves the coach's Charge baselines
  with `Baselines.hrvBaselineEpoch()` from the core's own `UserDefaults` (`StrandAnalytics/Baselines.swift:454`).
  On Android that is `CoreDefaults` (`CoreDefaults.swift`), a separate store nobody writes the epoch to. **They
  disagree.** *Input:* the wearer taps "Recalibrate your Charge baseline" on Android. The score and the breakdown
  use the new epoch. The coach's tier and baseline lines (`AICoach.swift:3990,4103,4320,4397`) still fold the full
  history (epoch 0), so the coach describes a baseline the score no longer uses.
- **Target:** StrandAnalytics `Baselines` (exists). The epoch lives only in the core's defaults; Kotlin calls an
  op to set it and stops passing it.
- **Op:** `charge.recalibrate` (writes both epochs and returns them) and `charge.epochs`.
- **Size:** S. **Benefit:** 4.

### C5. Daily stress model (`StressModel`)

- **Where:** `ui/StressScreen.kt:1696-1860` (`StressModel`, `build` at `:1728`, `rawScore` at `:1830`, `squash` at
  `:1845`, the explanation copy). Used by `ui/StressScreen.kt:198` (reached from Forge More,
  `ui/forge/ForgeMoreIndex.kt:564`) and `ui/ClassicTodayScreen.kt:617`.
- **Twin:** `Strand/Screens/StressView.swift:1100-1215` over `Packages/StrandCore/Sources/StrandCore/StressMath.swift`
  (`squash`, `rawScore`, `reference(before:in:cut:)` at `:46`). **They disagree.** Swift builds the baseline with
  `StressMath.reference(..., cut:)` ("minus the nights a recalibration dropped"); Kotlin takes the plain
  `takeLast(30)`. *Input:* a recalibration five days ago. iOS scores today against five nights, Android against
  30, so the band and the "calm time" percentage differ. The Swift explanation also takes `usingStored`; the Kotlin
  one does not.
- **Target:** StrandCore (`StressMath.dailyModel(days:stored:cut:)`; the explanation stays a localised key).
- **Op:** `stress.daily` → score, band, deltas, trend points, calm share.
- **Size:** S. **Benefit:** 4.

### C6. Body clock: activity bins and habitual wake

- **Where:** `ui/AppViewModel.kt:637-653` (`circadianActivityBins`), `:3857-3862` (`v5Snapshot`, which calls
  `V5HealthSignals.evaluate` with no `habitualWakeHour`); `analytics/V5HealthSignals.kt:40-58` (default `7.0`).
- **Twin:** `Strand/App/AppModel.swift:3299-3341` (`computeCircadianPhase`) and `:3385` (`habitualWakeHour` from the
  last night's wake). **They disagree.** `CircadianEngine.estimatePhase` uses the wake hour for `idealTempMin`
  (`StrandAnalytics/CircadianEngine.swift:230`). *Input:* a wearer who wakes at 05:30. iOS compares the fitted phase
  with 05:30, Android with 07:00, so the schedule offset on the Sleep and Health pages differs by 1.5 h.
- **Target:** StrandAnalytics (`CircadianEngine.bodyClock(buckets:tzOffset:habitualWakeHour:)`, including the
  24-bucket and 6-bin floors) and a `StoreReader` read for the buckets and the last wake.
- **Op:** `health.bodyClock`.
- **Size:** S. **Benefit:** 3.

### C7. Fused record builder

- **Where:** `ui/FusionDayAdapter.kt:22-141`, used at `ui/AppViewModel.kt:3912`.
- **Twin:** `Strand/App/AppModel.swift:3403-3470` (`buildTodayFusedRecord`, `fusionColumn`). **They disagree.**
  The metric sets differ (iOS 6; Android 9, adding active energy, deep and REM). iOS takes each source's newest row
  in the last three days; Android takes the exact day. Only Android includes Health Connect. The day owner uses
  `MetricArbitrationPolicy.sourcePriority` on iOS and a hand-written priority on Android. *Input:* Apple Health's
  newest row is yesterday's. iOS fuses it into today's record; Android drops the source.
- **Target:** StrandCore (`FusedRecordBuilder.build(reader:day:activeStrap:)` over `FusionResolver`).
- **Op:** `fusion.day`.
- **Size:** S. **Benefit:** 2.5.

### C8. Vital signs snapshot (Health tab, heart page bands, dashboard status)

- **Where:** `ui/HealthVitalsLogic.kt:280-470` (`latestVitals`: row choice, skin-temperature lead and partition,
  population ranges, SpO₂ candidate, captions), `ui/forge/ForgeDashboards.kt:716-729` (`healthStatus`, the same
  ranges typed again), `ui/forge/ForgeVitalBands.kt:60-73` (keeps the core's `usualBand` only "when it agrees" with
  the Kotlin band: two answers reconciled by a filter).
- **Twin:** `Strand/Screens/VitalSignsSummary.swift:144-420` and `Strand/Screens/OverviewHealthStatus.swift:23-40`;
  the banding itself is `StrandAnalytics/VitalReadout.swift:105`. **They disagree** on which night a tile shows: iOS
  carries each vital from its freshest night (`latest()` with `Baselines.freshestCarried`, `:166-170`), Android reads
  the selected day's merged row. Both files say so in comments. *Input:* night 12-07 HRV 55; night 12-08 resting HR
  52 and HRV blank (over-count). iOS HRV tile: 55, dated 12-07. Android: blank with the over-count caption. The
  skin-temperature lead also differs: iOS picks the absolute from the newest day among deviation and absolute,
  Android takes both from one row.
- **Target:** StrandAnalytics/StrandCore `VitalSignsSnapshot.build(reader:day:prefs:)` returning per-vital value,
  day, band, basis, history, kind and caption keys. Kotlin keeps formatting and colours.
- **Op:** `health.vitals`.
- **Size:** M. **Benefit:** 4.

### C9. Charge breakdown (drivers, tier, calibration nights)

- **Where:** `ui/TodayScoring.kt:36-117` (`recoveryCalibrationNights`, `recoveryChargeDrivers`,
  `chargeConfidenceTier`), `analytics/RecoveryDrivers.kt`, `analytics/ChargeBaselines.kt`,
  `analytics/ScoreConfidence.kt`; inputs assembled at `ui/AppViewModel.kt:917-975`; shown at
  `ui/forge/ForgeChargeBreakdown.kt:81-82` and `ui/forge/ForgeScorePages.kt:381-382`.
- **Twin:** `Strand/Screens/ChargeBreakdownWiring.swift:20` and `Strand/Data/Repository.swift:215`
  (`chargeBaselines(forDay:)`); the core already has `CoreCoachData.chargeBaselines` for the coach. The oracles
  `ChargeBaselines.resolve.json` and `ChargeDrivers.chargeDrivers.json` hold the copies equal today. The risk is that
  the score is the core's while its explanation is a Kotlin copy: a recipe change ships both only if someone
  regenerates the oracle.
- **Target:** StrandAnalytics (move `ChargeBreakdownWiring` out of the app target; it is pure).
- **Op:** `charge.breakdown` (day) → drivers, tier, calibration nights, baselines.
- **Size:** M. **Benefit:** 3. Depends on C3 and C4.

### C10. Score words and bands

- **Where:** `ui/SleepHeroLogic.kt:8` (`sleepScoreWord`), `ui/forge/ForgeSleep.kt:413` (`RestWord`, the same bands
  again), `ui/CoupledLogic.kt:22` (`strainBandWord`).
- **Twin, and a disagreement inside Apple:** `Strand/Forge/ForgeToday.swift:89` (`restWord`: 50/70/85, Poor, Fair,
  Good, Optimal) against `Strand/Screens/OverviewDashboardView.swift:829` (60/80, Low, Fair, Good; plus "quality
  good" at 70 at `:836` and an effort sentence at a fixed 60 at `:823`). The overview is a tab on iOS
  (`StrandiOS/App/RootTabView.swift:124`) and on macOS. *Input:* Rest 75. The overview says "Fair"; the Forge sleep
  head (`StrandiOS/Forge/ForgeSleepHead.swift:177`) and Android say "Good".
- **Target:** StrandCore `ScoreWords` (band → key) beside `ChargeBand`, so every surface maps keys to localised words.
- **Op:** none needed if the bands are returned as keys by the ops that return scores; otherwise `score.band`.
- **Size:** S. **Benefit:** 3.

### C11. Trends report, week review, window statistics

- **Where:** `ui/TrendsReport.kt:68-157` (`TrendsReportData`: a Kotlin copy of a file the core already compiles),
  fed `vm.recentDays` at `ui/forge/ForgeTrends.kt:880-893`; `ui/forge/ForgeTrends.kt:93-104` (`TrendStats`),
  `:264` (`WeeklyDigestEngine.build`), `:693-704` (`rangeVerdict`, a copy of the core op `forge.rangeVerdict`, which
  `ui/HealthScreen.kt:2167` already calls); `ui/forge/ForgeWeeklyReport.kt:62-86,110` (`ForgeWeekly`).
- **Twin:** `Strand/AI/TrendsReportData.swift` (in Shared), `Strand/Forge/ForgeWeekly.swift:40`,
  `StrandiOS/Forge/ForgeWeeklyReportView.swift:30-40`, `StrandAnalytics/MetricDetailTrend.swift:23`. **They
  disagree.** The iOS week starts on the wearer's setting (`weekStartRaw`, Sunday or Monday); Android is hard-coded to
  Monday ("Android never stores another start"). Android's "All history" PDF reads `recentDays`, which
  `RECENT_DAYS_CAP = 800` (`data/WhoopRepository.kt:2854`) bounds per source.
- **Target:** StrandCore (report data, week split with the week-start setting, window stats);
  StrandAnalytics (`WeeklyDigestEngine`, `MetricDetailTrend`, both exist). The PDF rendering stays Kotlin.
- **Op:** `trends.report` (range) → `RangeReport`; `trends.weekly` (anchor) → digest and both weeks;
  `trends.window` (metric, days) → current, previous and change; use the existing `forge.rangeVerdict`.
- **Size:** S-M. **Benefit:** 3.

### C12. Sleep page model

- **Where:** `ui/SleepModelLogic.kt:118` (`buildSleepModel`), `:320` (`fallbackSleepModel`), `:419`
  (`consistencySeries`); `ui/SleepNightSelection.kt:25-299` (`selectNight`, `mainSleepGroup`,
  `napSleepMinutesByDay`, `consistencyNightSpans`, the stub rules); `ui/SleepModels.kt`;
  `data/WhoopRepository.kt:3485` (`mergeSleepRichness`); assembled at `ui/forge/ForgeSleep.kt:747-785`
  (`nightDetailModel`, `nightSteadiness`).
- **Twin:** `Strand/Screens/SleepModel.swift:222-663` (`SleepModel.build`, tiles, typical stages, trend points,
  `SleepDebtLedger`); `StrandCore/SleepNight` already owns the night builder (`sleep.nightFacts`, `CoreRead.nights`).
  No divergence was traced, but this is about 900 Kotlin lines mirroring about 660 Swift lines on the screen people
  compare most, while the night itself already comes from the core.
- **Target:** StrandCore (`SleepModel` minus formatting; `AppClock` formatting stays in the apps).
- **Op:** `sleep.model` (selected day) → metrics (latest, latestDay, typical, series), typical stages, trend points,
  ledger.
- **Size:** L. **Benefit:** 5.

### C13. Remaining file importers and the CSV exporter

- **Where:** these Kotlin parsers with no core path: `ingest/ActivityFileImporter.kt` (GPX/TCX/FIT, 890 lines),
  `ingest/NutritionCsvImporter.kt` (284), `ingest/LabMarkerCsvImport.kt:103` with `WhoopBiomarkerExportParser.kt`
  (`ui/LabBookScreen.kt:143`), and `ingest/WhoopCsvExporter.kt` (429, reads the Kotlin `daysMerged`, so C1 applies)
  with `ingest/RouteExport.kt`. Entry points are at `ui/DataSourcesScreen.kt:258-306`. These importers keep a full
  Kotlin parser behind the core call: `WhoopCsvImporter.kt:98`, `AppleHealthImporter.kt:108`,
  `WearableExportImporter.kt:114`, `XiaomiBandImporter.kt:62`.
- **Twin:** `Packages/StrandImport/Sources/StrandImport/` `ActivityFileImporter.swift`, `NutritionCsvImport.swift`,
  `LabMarkerCsvImport.swift`, `WhoopBiomarkerExportParser.swift`, `WhoopCsvExporter.swift`, `RouteExporter.swift`.
  The two sides write different stored inputs from the same file whenever the parsers drift. CORE-ONLY-PLAN decision
  8 ("every file import parses with StrandImport in the core") is not yet true for these.
- **Target:** StrandImport (exists); core `import.file` gains kinds.
- **Op:** `import.file` with `activityFile`, `nutritionCsv`, `labMarkersCsv`; `export.csv` (range); the existing
  `export.route`.
- **Size:** M-L. **Benefit:** 4. Analysis migration: no (inputs, not derivations; rows already imported stay).

### C14. Manual sleep writes

- **Where:** `data/WhoopRepository.kt:1141-1188` (`addManualNap`: the clamp through Kotlin `SleepEditGuard`, the
  stages through the core restage with a Kotlin fallback, `sleepEfficiency` computed in Kotlin, the row inserted with
  SQL) and `:982` (`updateSleepSessionTimes`); called from `ui/AppViewModel.kt:2356,2506,2529` (and from accepted
  detected naps).
- **Twin:** `Strand/Data/Repository.swift:2241` (`addManualNap`) and `:2268` (`sleepEfficiency`). The core already
  has `sleep.editTimes`, `sleep.addPreflight`, `sleep.addSeed` and `sleep.restage`. The stored row (efficiency, flags,
  `startTsAdjusted`) is composed twice.
- **Target:** StrandCore (a `SleepEdits.addNap` beside the existing edit ops).
- **Op:** `sleep.addNap`; route `updateSleepSessionTimes` callers to `sleep.editTimes`.
- **Size:** S-M. **Benefit:** 3.5.

### C15. Caffeine log and estimate

- **Where:** `ui/CaffeineLog.kt` (Kotlin store under `noop.caffeineIntakes` in SharedPreferences, journal mirroring
  by hand) and `analytics/CaffeineDecay.kt`.
- **Twin:** `Strand/Data/CaffeineLog.swift` (already in Shared): `CaffeineDecay`, `CaffeineLogStore` with
  `journalOnly`, `replaceImported` (Apple Health) and `estimate`, under `caffeine.intakes`. Two stores, two key
  names, two retention and merge rules.
- **Target:** StrandCore (move the file into a package; it is pure).
- **Op:** `caffeine.log`, `caffeine.remove`, `caffeine.estimate`.
- **Size:** S. **Benefit:** 2.5.

### C16. Hydration log and history

- **Where:** `analytics/HydrationStore.kt:17-213` (log, set, remove, totals, the 7-day history, import window),
  used at `ui/forge/ForgeLogSheet.kt:102-137`, `ui/forge/ForgeTodayExtras.kt:136-155` and
  `ui/forge/ForgeTodayWidgets.kt:1660-1664`.
- **Twin:** `Strand/Data/HydrationStore.swift:20-260` with `HydrationRead` (core), plus per-drink
  `HydrationEntries` (edit and delete one drink) that Android lacks. The core already has raw `input.water*`.
- **Target:** StrandCore (`HydrationLog`).
- **Op:** `water.log`, `water.remove`, `water.day`, `water.history`.
- **Size:** S-M. **Benefit:** 2.5.

### C17. HR zone set, time in zone, live zone

- **Where:** `ui/ProfileStore.kt:443` (`hrZoneSet` built in Kotlin), `ui/AppViewModel.kt:2750-2766`
  (`workoutZoneMinutes` via Kotlin `HrZones.timeInZone`), `ui/LiveWorkoutScreen.kt:447`,
  `ui/HealthLiveHrLogic.kt:30-36` (`hrZone`: fixed 60/70/80/90 % of max) used by `ui/HealthScreen.kt:1335-1336`.
- **Twin:** `Strand/Screens/HealthView.swift:365-368` uses the wearer's zone set (`profile.hrZoneSet`). **They
  disagree** on the classic live hero. *Input:* custom zones, HR 140, max 190: Android zone 3 (0.74 of max), iOS
  whatever the custom set says. The settings page already reads `profile.zones` from the core
  (`core/CoreProfile.kt:55-61`).
- **Target:** StrandAnalytics `HRZones` (exists).
- **Op:** existing `profile.zones`; add `zones.timeInZone` (window, source) and `zones.of` (bpm).
- **Size:** S. **Benefit:** 2.5.

### C18. Notification decision policies

- **Where:** `notif/BatteryAlertNotifier.kt:33-147` (`StaleBatteryAlertPolicy`, `BatteryAlertPolicy`: thresholds 15,
  25, 100, the stale window, the age label), `notif/StrainTargetNotifier.kt` (`StrainTargetPolicy`,
  `ScheduledReportPolicy`), `notif/FertileReminder.kt`, `notif/JournalReminder.kt`,
  `notif/BodyMeasurementReminder.kt`, `notif/ActivitySuggestionNotifier.kt`.
- **Twin:** `Strand/System/BatteryNotifier.swift`, `StrainTargetNotifier.swift`, `FertileReminder.swift`,
  `JournalReminder.swift`, `BodyMeasurementReminder.swift`, `SyncReminder.swift`, `WindDownNudge.swift`. The
  precedent is already in the core: `GoalEventPlan`, `notify.decide`/`notify.quiet` (`CoreRhythm.swift:40-90`) and
  `alerts.trainingLoad`/`alerts.hrCeiling` (`CoreAlerts.swift`).
- **Target:** StrandCore `NoticePolicies` (decision and wording keys only; posting stays per platform).
- **Op:** `notify.policy` (kind, inputs) → fire, key, args; or one op per kind.
- **Size:** M. **Benefit:** 3.

### C19. Smart alarm next-fire resolver

- **Where:** `ui/AppViewModel.kt:4218` (`nextSmartAlarmEpochSec`, with per-weekday overrides) and
  `earliestStrapAlarmEpochSec`; `alarm/SmartAlarmScheduler.kt`.
- **Twin:** `Strand/App/AppModel.swift:2717` (`nextSmartAlarmDate`). No divergence was traced. AGENTS.md names the
  Alarms screen as the worked example of "two readouts of one fact", so the next-alarm fact should have one
  resolver for both apps.
- **Target:** StrandCore `AlarmSchedule`.
- **Op:** `alarm.next` (minutes, weekdays, overrides, now, zone).
- **Size:** S. **Benefit:** 2.5.

### C20. Swept Kotlin analytics copies the Forge screens still call

- **Where:** `WeeklyDigestEngine` (`ui/forge/ForgeTrends.kt:264`), `VitalBands`/`Baselines` cfgs
  (`ForgeDashboards.kt:718-722`, `HealthVitalsLogic.kt`), `StagePercentages` (`ForgeSleep.kt:629`,
  `ForgeStageLanes.kt:156`), `BatteryEstimator` (`ForgeStrapBattery.kt:182`, `ForgeMomentum.kt:79`),
  `HydrationGoal` (`ForgeTodayExtras.kt:155`), `ScoreConfidence` (`ForgeChargeBreakdown.kt:146`), `StressIndex`
  and `HrvFreqDomain` (`ui/StressScreen.kt:185`, over beats from the Kotlin union read, while the stress curve uses
  the core's union with the WHOOP 5 alias guard).
- **Twin:** StrandAnalytics, covered by the `core_parity` oracles. They cannot disagree while the oracles are
  regenerated, but the rule ("Logic lives in the core, never in Kotlin") says they go.
- **Target:** StrandAnalytics (exists). **Op:** fold into the ops of C8, C9, C11 and C5 where possible; otherwise
  small ops (`math.stagePercentages`, `battery.estimate`, `stress.lenses`).
- **Size:** M. **Benefit:** 2.

### C21. Kotlin fallbacks to delete

- **Where:** the Kotlin scoring pass behind `coreOwnsScores` (`analytics/IntelligenceEngine.kt:383,515,618,2782`,
  plus `SleepStager.kt`, `SleepStagerV2.kt` and `StagerCache.kt` on that path); the Kotlin coach for headless workers
  (`ui/CoachBriefScheduler.kt:124-136`, `ai/AiCoach.kt`, which builds its own context from the Kotlin merge); the
  `resolvedSeries` fallback (`data/WhoopRepository.kt:2525-2545`); the `DaytimeStress` fallback
  (`ui/StressScreen.kt:271-305`); the restage fallback (`analytics/SleepStageHealer.kt:79+`); the importer fallbacks
  listed in C13.
- **Why:** each one answers only when the core is not loaded in the process (a worker started before the app). That
  is exactly when nobody is looking, and the answer then follows different rules (see C1). The cure is to load the
  core in workers, not to keep a second implementation.
- **Size:** M. **Benefit:** 3. Removes on the order of 10,000 Kotlin lines.

### C22. Apple: app files compiled into the core through symlinks

- **Where:** `Packages/NoopCoreJNI/Sources/NoopCore/Shared/` holds 208 links: 125 to `Strand/AI`, 62 to
  `Strand/Data` (for example `CarriedRecovery.swift`, `Units.swift`, `CaffeineLog.swift`, `HydrationStore` reads,
  `TrendsReportData.swift`), and 6 to `Strand/Screens`.
- **Why:** this logic is shared already, but it lives in an app target. `swift test` in a package does not cover it.
  An Apple refactor can break the Android build. A Kotlin author cannot see that it is core. Moving the pure ones
  into `StrandCore` (as C15, C10, C11 and C23 do for theirs) makes the boundary visible.
- **Size:** L (move as touched). **Benefit:** 2.

### C23. Today-row selection and carry rules

- **Where:** `ui/LogicalDay.kt:29-160` (`logicalDay`, `resolveTodayRow`, `widgetRows`, `lastVitalsRow`,
  `lastSpo2Row`), `ui/TodayScoring.kt:120-200` (`lastScoredRecoveryDay`, `isCarryStale`, `freshRestScore`,
  `carriedCaption`, `ScoreState`), `ui/forge/ForgeToday.kt:540`, `ui/forge/ForgeTodayExtras.kt:116,140`; and the
  core's own `CoreMomentum.logicalDay()` used at `ui/forge/ForgeMomentum.kt:104`.
- **Twin:** `Strand/Data/CarriedRecovery.swift` (`LogicalDay`, `CarriedRecovery`, already in Shared),
  `Strand/Data/Repository.swift:668-765` (`resolveToday`, `widgetRows`, `lastVitalsDay`),
  `Strand/Screens/TodayView.swift:810-870`; and a third logical-day copy at
  `Strand/Screens/VitalSignsSummary.swift:490`. **They disagree.** Android's `isCarryStale(day)` defaults to
  `LocalDate.now()` (the calendar day); iOS passes the logical-day key. *Input:* at 01:30 on 12-08, Charge carried
  from the night keyed 12-05. iOS (logical today 12-07, two days) shows "Last night · 5 Dec". Android (12-08, three
  days) shows "Latest sleep · 5 Dec".
- **Target:** StrandCore (`TodaySelection`: today row, widget rows, carried Charge and Rest, staleness, all from one
  supplied clock).
- **Op:** `today.rows` (now) → today row, widget rows, carried day, staleness. The widget producers, Forge Today and
  the notification all read it.
- **Size:** S-M. **Benefit:** 3.5.

## Work packages

Each package is one commit series on one branch, tested narrowly (`swift test` in the touched package,
`swift build` in `Packages/NoopCoreJNI`, `./gradlew compileFullDebugKotlin`, the Android unit tests), with
`Tools/local-tests.sh` run once on the final tree. Every commit that changes a mapped iOS screen carries its Android
side or an `Android:` line (`Tools/check_platform_parity.py`). The Kotlin copy is deleted in the same commit that
reroutes its last caller, with its oracle file and Kotlin parity test.

### WP1: One daily row, one score readout (C1, C2, C3, C4, C10, C23)

All S or S-M, and all close live divergences on Today, the widgets and the notification. Suggested order: C1 (with
its Analysis-migration decision) → C23 → C3 → C4 → C2 → C10. Afterwards no Android surface merges daily rows,
rebuilds Rest, or picks "today" by itself, and `WhoopConnectionService` reads the same rows as Today.

### WP2: Health and stress readouts (C5, C6, C8, C9, C17, C7)

Moves the Health tab, the heart page bands, the Charge breakdown, the stress page, the body clock and the fused
record behind core ops. Order: C5 → C6 → C17 → C7 → C8 → C9 (C9 builds on WP1's C3 and C4). Deletes `VitalBands`,
`ChargeBaselines`, `RecoveryDrivers` and `ScoreConfidence` from the Android UI path.

### WP3: Sleep page and sleep writes (C12, C14)

The largest single item. Start with C14 (small, and it fixes how stored rows are written), then C12 tile by tile:
`SleepModel.build` into StrandCore first with iOS calling it, then the `sleep.model` op, then the Kotlin
`SleepModelLogic`, `SleepNightSelection` and `mergeSleepRichness` removed. Includes the photo round on both phones
the rules ask for.

### WP4: Inputs and logs (C13, C15, C16)

Every file import and export through `StrandImport`, and the caffeine and water logs through the core. Order: C15 →
C16 → C13 (activity files, then nutrition, then lab markers, then the CSV export, then the Kotlin fallback parsers).

### WP5: Trends, notices, schedules and cleanup (C11, C18, C19, C20, C21, C22 as touched)

C11 and C19 first (small, and they fix the week-start divergence). C18 next, following `GoalEventPlan`. C20 and C21
last, as each caller is already gone after WP1 to WP4. The aim is that `analytics/` keeps only formatting and trace
helpers (`ClockFormat`, `SkinTempDisplay` formatting, `*Trace`), as CORE-ONLY-PLAN's inventory allows.

## Deliberately not candidates

- **Unit formatting** (`ui/Units.kt` ↔ `Strand/Data/Units.swift`): presentation, and the pinned factors and the
  pace format match. They can move with C22 but carry little risk.
- **Widget trace geometry** (`widget/HrTrace.kt`, `widget/StressTrace.kt` ↔ `StrandiOSShared/HrTrace.swift`,
  `StressTrace.swift`): chart layout and encoding for the widget, not facts.
- **Transport and device decoding** (`ble/`, `oura/`, `polar/`, `protocol/`, `RrEmissionStats`, `BatterySocLine`,
  Health Connect reads and writes): Kotlin by the rules.
- **Watch and iOS widgets:** they read the `StrandWatchLink` snapshot and the published widget snapshot. No
  duplicated scoring was found there.

## Top 8 (by benefit per effort)

1. **C2:** Today's Effort target band. One resolver instead of six readouts; the Android Effort page ignores the
   advice cap. S.
2. **C4:** Charge recalibration epochs owned by the core. On Android the coach folds a baseline the score dropped.
   S.
3. **C5:** Daily stress model into `StressMath`. Android ignores the recalibration cut iOS applies. S.
4. **C1:** Daily-row merge. The #993 bare-sleep rule is only in Kotlin, so every core reader on Android regressed,
   and the widget and notification disagree with Today. S-M. Highest benefit; decide the analysis migration first.
5. **C6:** Body clock bins and habitual wake. Android always assumes 07:00. S.
6. **C10:** Score words and bands. Rest 75 reads "Fair" on the iOS overview and "Good" everywhere else. S.
7. **C3:** Rest composite from rows. A score kept as an unguarded Kotlin copy in nine files. S-M.
8. **C23:** Today-row selection and carry rules. Android judges staleness by the calendar day and iOS by the
   logical day. S-M.
