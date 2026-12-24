# Maintenance audit, 2026-12-08

Tree: `claude/sweet-edison-goz7rj` @ `e808f5b1b` (same content as `main` at the time of the run). Read-only audit:
nothing in the repository was changed besides this file. Out of scope here, because other agents cover them:
logic that should move into the shared core, and bug hunts in the packages.

## How this was measured, and what it cannot see

- Static heuristics only. Swift and the Android SDK are not installed on the audit machine, so nothing was
  compiled. Every number below comes from throwaway Python scanners (comment-aware lexer, token index, brace
  matching, line-window clone hashing) plus `Tools/code_health.py` (method version 2) run against `HEAD`.
- The 219 symlinks under `Packages/NoopCoreJNI` (208 sources, 11 tests, all pointing into `Strand/`) are
  excluded from every count, so nothing is counted twice.
- Product code: 1,960 Swift files / 510,355 lines; 851 Kotlin files / 286,918 lines. Tests: 1,444 Swift
  files / 189,475 lines; 822 Kotlin files / 110,255 lines. Tools: 126 Python files / 29,134 lines, 63 Swift
  files / 11,614 lines.
- The clone is shallow (graft at `29f0d5cfa`, 2026-12-06), so file ages and TODO ages cannot be dated
  reliably; most files show 2026-12-06 as their last change.
- Upstream (`ryanbr/noop`) was listed from a blob-less shallow clone in the scratchpad: its last commit is
  2026-10-26, so it has been idle for six weeks, but `sync-upstream.yml` still runs every Monday. Files that
  also exist upstream are marked, because deleting or splitting them costs merge work if upstream wakes up.
- Spot checks: 25 randomly drawn dead-code candidates were checked by hand with `git grep -w`. All 25 occur
  only at their declaration. The string checks were sampled the same way (numbers below).

## Summary

| Area | Finding |
|---|---|
| Dead declarations | 140 Swift/Kotlin types and functions occur only at their own declaration (about 3,400 lines). Another 159 are reached only from tests (test hooks named `*ForTest` not counted). |
| Lost wiring | Three features are fully built but have no caller: the Android journal head (`ForgeJournalHead.kt`, 495 lines, orphaned by `48151bdc3` one day after it landed), the iOS lift Live Activity and lift log screens, and the iOS training-plan photos (Android still shows them). |
| Localisation | 1,068 of 12,922 keys in the main String Catalog are marked `stale` by Xcode; 723 of those match no Swift literal at all. 461 of 8,681 Android strings (×9 languages) have no `R.string` reference. |
| Assets | 4 iOS image sets (1.2 MB) and 2 Android drawables (311 KB) are referenced nowhere. |
| Tools / workflows | 15 top-level `Tools/` entries are referenced nowhere; `fork-release.yml` (427 lines) has never run in this repository. |
| Size | 20 files over 3,200 lines; 46 Swift and 75 Kotlin functions over 200 lines; the longest are a 3,746-line Compose function and a 2,810-line analysis function. |
| Duplication | 4.3% of normalised Swift and 5.6% of Kotlin product lines sit in renamed-identifier clones of 15+ lines (1.2% / 1.3% exact). The worst are 13 private functions defined twice in two Android Today files and a ~300-line sleep-stages section that exists twice on iOS. |
| Fragile spots | Few hard crashes (4 `try!`, 0 `as!`, 5 `fatalError`, 203 Kotlin `!!`), but errors are swallowed on a large scale: 2,009 `try?` (694 of them `try? await store.`), 1,199 `runCatching`, and 186 catch blocks that neither log nor use the error. Only 2 real TODOs. |
| Test gaps | The 554 NoopCoreJNI tests and the 42 iOS unit tests run in no CI job and in no `local-tests.sh` path. `local-tests.sh` skips the Android build for `Strand/**` changes, although 208 `Strand/` files are compiled into the Android core. |
| Tooling | Building the Demo flavour and the androidTest APK locally roughly doubles the Kotlin compile. Every package change rebuilds the Swift core for Android, including packages the core does not link. The Tools test floor is 114 while 505 tests run. |

---

## 1. Dead code

### 1.1 Swift and Kotlin declarations

Method: every `class/struct/enum/actor/protocol/typealias/func` (Swift) and `class/object/interface/fun`
(Kotlin) in product code. A declaration counts as dead when its name appears in no other token of product
code, tests, manifests, Gradle files or the Swift/Kotlin sources of the other platform. Comments are
stripped and string literals are kept, so JNI and reflective names count as used. The scanner skips
`override`, `@objc`, `@_cdecl`, `external` and `@main` declarations. Protocol witnesses such as delegate
callbacks, `appendInterpolation` and drop delegates were then removed by hand.

| | dead (name occurs only at its declaration) | reached only from tests |
|---|---|---|
| Swift | 30 types, 46 functions (~2,040 lines) | 102 |
| Kotlin | 2 types, 62 functions (~1,430 lines) | 57 |

51 of the 140 sit in fork-only files; 89 sit in files that also exist upstream.

**Whole features left without a caller.** Check these first. Each one is either a lost feature or a block
of dead code:

| What | Evidence | Lines |
|---|---|---|
| Android journal head: `ForgeJournalHead`, `ForgeJournalGroupBlock`, `JournalDayRing`, `JournalWeekStrip`, `JournalUndoToast` and 7 more in `android/app/src/main/java/com/noop/ui/forge/ForgeJournalHead.kt` | Added by `e6dd3ab8c` (2026-12-06, "the Android journal opens on what is still open today", `Android-closes: 0af56e17c6`) and called from `JournalLog.kt`. `48151bdc3` (2026-12-07, "the journal runs on the shared core") deleted `JournalLog.kt`, and none of the 12 functions has had a caller since. STATE.md still lists "journal head" as open parity debt. Either the new journal is missing its head, or the file and its 27 strings ×9 languages are dead. | 495 |
| iOS lift Live Activity: `LiftLiveActivity` (`StrandiOSWidgets/LiftLiveActivity.swift`), `LiftLiveActivityController` (`StrandiOS/Widgets/`) | The widget is not listed in `NOOPWidgetBundle.body`, and nothing instantiates the controller. | ~360 |
| iOS Lift Log: `LiftLogView` (`Strand/Screens/LiftLogView.swift`), `LiftSessionBar`, `LiveLogCard` (`LiveView.swift:1606`) | No caller since before the shallow-clone boundary (2026-10-01 or earlier). | ~580 |
| iOS training-plan photos `trainingPlanRun/Walk(Female)` (`StrandiOS/Resources/Assets.xcassets`, 1.2 MB) | Added on 2026-11-30 (`4b24a5e99`, `89338f767`). The iOS reference was removed by `ea1a67665` (2026-12-02, "the Training tab is for acting"). Android still draws `training_plan_*` (`ForgeTrainingFlagship.kt:680`), so the platforms now differ. | assets |
| Android `goal_photo_ride` / `goal_photo_swim` drawables (311 KB) | iOS maps ride and swim goals to their photos (`LongTermGoalPage.swift:47`); Android's `ForgeGoals.kt:1530` mapping has no ride or swim branch. | assets |

**Other dead declarations, largest first** (all verified by `git grep -w`):
`SleepConsistencyCard`, `DurationTrend`, `TrendLegend` and `SleepEmptyState` (`SleepMetricCardsUi.kt`),
`SleepReorderableSection` (`SleepSectionReorder.kt`), `SleepCustomizationSheet.swift` (78 lines, whole
file), `ForgeGlowArea`/`ForgeTileFigure` (`ForgeTileKit.swift`), `LiquidScoreGauge`, `LiquidHeartRateGrid`,
`LiquidHeaderMetrics`, `SettingsChoiceTiles`, `LongTermGoalRow`/`DailyGoalIndicator` (`GoalRows.swift`),
`MultiLineChart` (`Charts.kt`), `chatStream` (`AiCoach.kt`), `importCapture`, `WeeklyDigestView` /
`WeeklyDigestScreen`, `BodyClockDialSection.swift` and `ProjectInfo.swift` (whole files), `GuidedCapture`,
`StrandPressableButtonStyle`, `MoreRowAppleHealthColors`, `noopPanel`/`additiveBloom`/`noopElevation`
(StrandDesign), `captureRawAccel` (BLEManager), `saveNativeTrainingPlan`, `ownedSleepRowSnapshot`,
`journalAliasesChanged`, `nativeJournalAnswers`, `appleStepTotal` and `stepSamplesFromBusiestSource`
(Repository), `clearChat`/`appendGeneratedBrief`/`latestLoggedWeightKg` (AICoach), 5 unused `NoopPrefs`
setters in `MainActivity.kt`, `LiftSetEntity` (Room-era entity), `ScoringGuidePrefs`.

**Kept alive only by their own tests** (Kotlin twins that the core replaced, or never wired):
`CaptureImporter` (418 lines + 239 test), `HevyApi` (305 + 213), `PmdDecoder` (144 + 105),
`EcgResearchAllowList` + `EcgResearchLog` (483), `HrZoneSetCache`, `HistoryHeal`. On the Swift side:
`MuscleMapView`, `HeatmapLegendUIView`, `MuscleSelection` (MuscleMap), `BlockProgression`,
`EnergyValidation`, `FoodSweat`, `TrainingStorageBudget`, `WorkoutAnnouncementPlanner`, `CoreDemo`, and 43
WhoopStore functions. Most of the WhoopStore ones are deliberate test hooks; `latestBodyWeight`,
`setHighwater`/`readHighwater`, `upsertHevyRoutines`, `deleteHevyWorkouts`, `pendingRawBatches` and
`markRawBatchSynced` are not.

Classic screens (`TodayView`, `ClassicTodayScreen.kt`, Overview, Trends) are NOT dead code. The owner
decided on 2026-11-15 (decisions.md) that "the old screens keep their design and must stay fully usable".
The packages below leave them in place.

### 1.2 Unused localisation keys

**Apple String Catalogs** (Xcode's `extractionState`, then a literal search over all non-symlink Swift. A
key counts as used when it equals a Swift string literal, or matches one with `%@`/`%lld` read as an
interpolation):

| Catalogue | keys | stale | stale and no literal | auto and no literal |
|---|---|---|---|---|
| `Strand/Resources/Localizable.xcstrings` (23.6 MB) | 12,922 | 1,068 | **723** | 739 |
| `Packages/StrandDesign/.../Localizable.xcstrings` | 172 | 51 | 1 | 4 |
| `NOOPWatch/Localizable.xcstrings` | 400 | 9 | 4 | 3 |
| `StrandiOSWidgets/Localizable.xcstrings` | 194 | 2 | 2 | 4 |
| `NOOPWatchComplications/Localizable.xcstrings` | 87 | 0 | 0 | 3 |

The stale entries carry 1.46 MB (10.7%) of the main catalogue's JSON, each translated into 9 languages, and
`buildCoreLocalization` parses all of it on every Android build. Sampling: in 60 of the 723 "stale and no
literal" keys, the longest fixed fragment of 14 appears anywhere in Swift (often in a comment or a reworded
string), so at least ~550 are certainly dead. In 60 of the 739 "auto and no literal" keys the fragment
appears for 22, so roughly 460 more are dead and simply not yet re-marked by Xcode. One miss was
`"Reminder at %@"` (`ForgeSleepView.swift:576`), an interpolation with nested parentheses that the matcher
does not follow. About 80 lookups take the key from a variable (`LocalizedStringKey(x)`,
`LocalizationValue(x)`); a key built at run time from pieces cannot be found by any literal search, so
every key must still be checked before it is deleted.

**Android `strings.xml`**: 461 of 8,681 names (`string`, `plurals`) in `values/strings.xml` have no
`R.string.` / `R.plurals.` / `@string/` reference. Every locale carries the same 461 (459 in `values-ru`),
so about 4,150 translated strings are dead. Prefixes: `l10n_sleep_*` 74, `forge_w_*` 27,
`forge_settings_*` 22, `l10n_today_*` 16, `forge_ed_*` 14. All 12 of a random sample had zero references.
`strings_score_names.xml` (187) is looked up by name at run time and is correctly kept by
`res/raw/keep_score_names.xml`. No locale has keys that are missing from the base file.

### 1.3 Unused assets

- iOS: 166 asset-catalogue entries. After allowing for names built at run time (`alps\(n)`, `dietForm_\(x)`,
  `onboarding-day\(i)`, `foodMotif_\(m)`), the only unreferenced ones are the 4 `trainingPlan*` sets (above).
- Android: 119 drawable/raw names, 37 with no `R.drawable` reference. 34 are the `diet_*` images that
  `ForgeDietProgress.kt:88` loads with `getIdentifier` (by name at run time, so not dead). The other two are
  `goal_photo_ride` / `goal_photo_swim` (above). The `getIdentifier` lookups hide those 34 from the
  resource shrinker and from this check; a `when` mapping to `R.drawable` would make them visible.

### 1.4 `Tools/` scripts

Of 84 top-level `Tools/` entries (not counting tests): 21 run in automation (workflows, hooks, Gradle),
33 are used by other tools or product code, 9 appear only in docs, 6 only in tests, and **15 are
referenced nowhere**:

`ActivityBench/` (630 lines), `EcgQTDB/` (131), `google-health-export/` (544), `build-v7-artifacts.sh` (a
v7-era release script; the app is at 13.1), `gen_r20_oracle.py`, `make_brand_pack.py`,
`make_contact_sheet.py`, `make_ring_icon.sh`, `refresh-stats-badges.py`, `seed-string-catalog.py`,
`translate-it.py` (523), and four manual scripts `test-gps-recorder.sh`, `test-gps-route.sh`,
`test-workout-recording.sh`, `test-workout-speed-display.sh`. Their `test-` prefix makes them look like
tests, but no runner collects them.

Also stale:
- `Tools/tests/` holds only an `__init__.py`.
- `Tools/code_health.py` still declares `android/` as deliberately deleted (`DELIBERATE_DELETIONS`, from
  2026-07-23; Android is back since 2026-10-25). It prints German, while AGENTS.md says repository text is
  English. It measures Swift only, and the last report (`docs/fork/code-health/2026-10-14.md`) is eight
  weeks old.
- `Tools/release.sh` → `forgejo-release.sh`, `update-homebrew-cask.sh` and `update-altstore-source.sh` is
  upstream's release path. The fork releases through `publish-ios-release.yml`. Leave these in place for
  merge reasons, but say in `FORK_GUIDE.md` that the fork does not use them.

### 1.5 Workflows

The last runs were queried with `gh run list` on `DX23876/noop_forge`:

| Workflow | Last run | Remark |
|---|---|---|
| `fork-release.yml` (427 lines) | never | FORK_GUIDE calls it the "older release path"; `publish-ios-release.yml` (last run 2026-11-29) replaced it. Candidate for deletion. |
| `android-signing-check.yml` | 2026-10-25 | Run by hand on purpose; keep. |
| `swift-packages.yml` | 2026-11-29 (dispatch) | Only `workflow_dispatch`/`workflow_call` now. AGENTS.md's CI table still calls it "active, path-filtered". Its matrix lacks `NoopCoreJNI` (see §5). |
| `sync-upstream.yml` | 2026-12-07 | Upstream has been idle since 2026-10-26; keep it, it costs one Linux minute a week. |
| `watch-screenshots.yml` | 2026-12-06 | Triggered on push only when its own file changes. Fine. |

Stale tooling text: the header of `Tools/local-tests.sh` says `app-build.yml` "runs only before a
release", while AGENTS.md says it runs on PRs. `AGENT_RULES.md` tells agents to run
`gh run list -R DX23876/noop`, but the remote and `.githooks/pre-push` use `DX23876/noop_forge`.

---

## 2. Size: largest files, longest functions, god objects

### 2.1 The 20 largest product source files

| File | Lines | Exists upstream |
|---|---|---|
| `android/app/src/main/java/com/noop/ble/WhoopBleClient.kt` | 14,288 | yes |
| `Strand/BLE/BLEManager.swift` | 8,688 | yes |
| `android/app/src/main/java/com/noop/ui/ClassicTodayScreen.kt` | 7,560 | fork |
| `Strand/Screens/TodayView.swift` | 6,235 | yes |
| `Strand/Screens/SettingsView.swift` | 6,040 | yes |
| `Strand/AI/AICoach.swift` | 5,265 | yes |
| `Packages/StrandCore/Sources/StrandCore/DailyAnalysis.swift` | 5,113 | fork |
| `Strand/Screens/TrainingHubView.swift` | 4,562 | fork |
| `android/app/src/main/java/com/noop/ui/AppViewModel.kt` | 4,317 | yes |
| `Strand/Liquid/LiquidTodayView.swift` | 4,206 | yes |
| `android/app/src/main/java/com/noop/ui/SettingsScreen.kt` | 4,169 | yes |
| `StrandiOS/Health/HealthKitBridge.swift` | 4,128 | yes |
| `Strand/Data/Repository.swift` | 4,062 | yes |
| `Strand/App/AppModel.swift` | 3,815 | yes |
| `android/app/src/main/java/com/noop/analytics/SleepStager.kt` | 3,629 | yes |
| `Strand/BLE/OuraLiveSource.swift` | 3,554 | yes |
| `android/app/src/main/java/com/noop/data/WhoopRepository.kt` | 3,521 | yes |
| `android/app/src/main/java/com/noop/analytics/IntelligenceEngine.kt` | 3,446 | yes |
| `Packages/StrandAnalytics/Sources/StrandAnalytics/SleepStager.swift` | 3,428 | yes |
| `Strand/Screens/CoachSettingsView.swift` | 3,210 | yes |

`code_health.py` agrees: 139 Swift files have at least 500 code lines and 43 have at least 1,000; the
largest Swift type is the `WhoopStore` actor (8,644 code lines across 58 files, already split by extension).

### 2.2 Longest functions (brace-matched; for SwiftUI also `var x: some View`)

Functions ≥ 200 lines: Swift 46, Kotlin 75. Functions ≥ 400 lines: Swift 7, Kotlin 24.

| Lines | Function |
|---|---|
| 3,746 | `SettingsScreen` — `android/.../ui/SettingsScreen.kt:188` (one composable) |
| 2,810 | `performAnalyzeRecent` — `Packages/StrandCore/.../DailyAnalysis.swift:1697` |
| 2,401 | `makeMigrator` — `Packages/WhoopStore/.../Database.swift:6` (every migration inline) |
| 1,840 | `TodayScreen` — `android/.../ui/ClassicTodayScreen.kt:294` |
| 1,483 | `analyzeRecentOnCpu` — `android/.../analytics/IntelligenceEngine.kt:631` |
| 1,314 | `perform` — `Packages/NoopCoreJNI/.../CoreCall.swift:19` (the JNI dispatch switch) |
| 1,114 | `DataSourcesScreen` — `android/.../ui/DataSourcesScreen.kt:116` |
| 854 | `analyzeDay` — `Packages/StrandAnalytics/.../AnalyticsEngine.swift:363` |
| 773 | `analyzeDay` — `android/.../analytics/AnalyticsEngine.kt:330` |
| 698 | `import` — `android/.../ingest/HealthConnectImporter.kt:526` |
| 639 | `LiveScreen` — `android/.../ui/LiveScreen.kt:96` |
| 592 | `VitalDetailScreen` — `android/.../ui/HealthScreen.kt:1908` |
| 567 | `handle` — `Strand/BLE/FrameRouter.swift:84` |
| 565 | `BreatheScreen` — `android/.../ui/BreatheScreen.kt:220` |
| 551 | `ForgeFoodPage` — `android/.../ui/forge/ForgeFood.kt:111` |
| 541 | `handleFrame` — `android/.../ble/WhoopBleClient.kt:9192` |
| 503 | `handleDisconnect` — `WhoopBleClient.kt:12799` |
| 454 | `sendWithTools` — `Strand/AI/CoachTools.swift:1027` |
| 433 | `sync` — `StrandiOS/Health/HealthKitBridge.swift:859` |
| 386 | `body` — `Strand/Liquid/LiquidTodayView.swift:679` |

### 2.3 God objects

| Type | Files | Lines | Functions | Observable state | Product files using it |
|---|---|---|---|---|---|
| `Repository` (Swift) | 25 | 10,283 | 508 | 17 `@Published` (35 counted with helpers) | 334 |
| `WhoopStore` (Swift actor) | 63 | 18,022 | 646 | — | 544 |
| `AICoachEngine` (Swift) | 20 | 10,727 | 357 | 33 `@Published` | 55 |
| `BLEManager` (Swift) | 1 | 8,688 | 245 | 4 | 83 |
| `AppModel` (Swift) | 4 | 4,041 | 158 | 37 `@Published` | 140 |
| `LiveState` (Swift) | 1 | 1,429 | 43 | 66 `@Published`, 72 observing types | 99 |
| `WhoopBleClient` (Kotlin) | 1 | 14,288 | 374 | 17 flows | 83 |
| `WhoopRepository` (Kotlin) | 1 | 3,521 | ~340 | — | 80 |
| `AppViewModel` (Kotlin) | 1 | 4,317 | 214 | 44 state holders | 134 |
| `MainActivity.kt` (file) | 1 | 1,902 | 211 | — | — |

`Repository` is observed by 215 view types (code_health §3a). Any of its 17 `@Published` properties
re-renders every one of them. `MainActivity.kt` is mostly `object NoopPrefs` (lines 326–1756, 1,430 lines
of preference accessors). `WhoopBleClient`'s companion object alone is 1,660 lines (545–2204: constants
and 59 functions).

### 2.4 A realistic split for the worst five

All five splits move code only: no logic edits, one commit per move, each move compiled. They are ordered
by value per risk.

1. **`WhoopBleClient.kt` (14.3k lines, upstream file).** (a) Move the companion object (1,660 lines of
   constants and pure helpers) to `WhoopBleClientPolicy.kt`, an `internal object`, keeping a
   `companion`-level `typealias`/import so call sites stay the same. (b) Move the sections that already
   have MARK banners into `internal` extension files in `com.noop.ble`: `WhoopBleClient+Offload.kt`
   (historical offload, 3286–4112 and 11894–12728), `+Keepalive.kt` (9891–10430), `+StrapSharing.kt`
   (10430–11060), `+WriteQueue.kt` (11060–11708), `+RawCapture.kt` (13461–end). Kotlin extensions cannot
   see `private` members, so each move widens a few to `internal`. Risk is medium (BLE: compile-checked
   only, and the strap paths must be re-checked on hardware by a tester). Size L, done as 6 S commits.
2. **`Repository` (Swift).** 24 extension files already exist. `Repository.swift` still holds five
   sections that can move as they are: native training (958–1644), detail passthroughs (1644–2345), deep
   timeline (2366–2762), the cross-source resolver (2762–3574) and workout editing (3574–3903). That cuts the
   file to about 1,000 lines. The structural step, splitting the 17 `@Published` properties into small
   `ObservableObject`s so a sleep change does not re-render the training views, is a separate L package.
   Risk is low for the moves and medium for the observation split.
3. **Settings god-views: `SettingsScreen.kt` (one 3,746-line composable) and `SettingsPageContent`
   (4,086 code lines).** The settings hub already names its pages (`SettingsHubLayout.allPages`). Give each
   page its own composable or view file (`SettingsPage+Data`, `+Strap`, `+Display`, …), with the state
   passed in. On iOS, `fiveMGCard` (open since the 2026-10-10 code-health report) goes first. Risk is
   low-medium (UI only). It triggers the platform-parity gate (`Android:` trailer on iOS-only moves).
4. **`AppViewModel.kt` + `AppModel.swift`.** Both have the same MARK structure: devices, add-device
   wizard, manual workout tracking, workouts screen, strap controls, fetch-now. Move each section to a
   feature file (`AppViewModel+Devices.kt`, `AppModel+ManualWorkout.swift`, …), and move `NoopPrefs` out
   of `MainActivity.kt` into `NoopPrefs.kt` (S, zero risk). Risk is low.
5. **`DailyAnalysis.performAnalyzeRecent` (2,810 lines, fork file, the hottest core function).** Cut it
   into named steps (`loadInputs`, `scoreDay`, `deriveSeries`, `writeCaches`, …) in
   `DailyAnalysis+Steps.swift`. Do it only under the existing real-data oracle:
   `StrandTests/RealDataAnalysisSnapshotTests` + `Tools/compare_analysis_snapshots.py` must show identical
   snapshots before and after. **Analysis migration required: no** holds only if the snapshots match.
   Risk is high, size L. Do it last.

Also cheap and mechanical: split `Database.makeMigrator` (2,401 lines) into per-range registration
functions (`registerMigrations_v1_v40(_:)` …). The migrations themselves stay byte-identical, and
`SchemaOracleTests` guards the result. S/M, low risk.

---

## 3. Duplication

Line-window clone detector over normalised lines (comments, whitespace and trivial brace lines dropped).
"Exact" means a 12-line window is identical. "Type-2" means a 15-line window is identical after lowercase
identifiers, numbers and strings are replaced by placeholders.

| | exact (≥12 lines) | type-2 (≥15 lines) |
|---|---|---|
| Swift product | 3,575 normalised lines, 1.2% | 12,908, 4.3% |
| Kotlin product | 1,840, 1.3% | 9,116, 5.6% |

Much of type-2 is legitimately repetitive data (AppChangelog entries, MuscleMap paths, enum tables, import
blocks). The real code clones are:

| Clone | Where | Size |
|---|---|---|
| 13 private functions defined in both files (`HeroVitalRow`, `DashboardCardRow`, `dashboardCardValue`, `dashboardCardFraction`, `dashboardCardTint`, `dashboardCardDestination`, `heroVitalsLastNightLine`, `localizedMetricValue`, `sleepSourceSubtitle`, `workoutCaption`, `workoutDuration`, `intStringGrouped`, `TodayEditAction`) | `ClassicTodayScreen.kt` and `ClassicTodayCards.kt` | ~220 normalised lines; a split left copies behind |
| The sleep-stages section (timeline rows, legend, stage list) | `Strand/Screens/StagesCard.swift:194–705` and `Strand/Screens/SleepView.swift:829–1527`, 5 blocks | ~310 normalised lines. Two readouts of one fact (AGENTS.md rule); the Android test that pinned their agreement (`SleepStageRowOrderTest`) was retired |
| Today hero/driver blocks | `TodayView.swift:2779–2874` ↔ `LiquidTodayView.swift:1604–1700`, `:2284` ↔ `:2279`, `TodayView.swift:2387` ↔ `CoupledView.swift:601` | ~110 |
| Probe-result sheets ×4 | `Strand/Screens/DevicesView.swift:1524/1630/1750/1905` (Android twin `DevicesScreen.kt` ×5) | ~30 each |
| `centralManagerDidUpdateState` pending-connect replay ×4 | `StandardHRSource.swift:294`, `OuraLiveSource.swift:2881`, `HuamiHRSource.swift:210`, `FTMSSource.swift:183` | 18–23 each; a BLE fix (#2433) has to be made four times |
| Dashboard tiles | `TrendsDashboardView.swift` ↔ `OverviewDashboardView.swift` (3 blocks) | ~75 |
| Scoring explanation | `ScoringGuideView.swift:145`, `HowNoopWorksView.swift:137`, `SettingsView.swift:5596` | 21 ×3 |
| Oura dump writers | `OuraRealStepsDump`, `OuraMotionDump`, `OuraActivityDump` | 15 ×3 |
| Store readers | `StrandCore/StoreReader.swift:818/851/885` | 16 ×3 |
| Write-gate checks | `WhoopProtocol/DeviceConfigWriteGate.swift:265–357` ↔ `:395–478` (and the same pair in the Kotlin twin) | ~60 |
| Forge settings page scaffolding | `ForgeSettings*.kt` (5 files share a 70–107-line head) | ~400 |
| Picture pickers | `ProfileAvatar.kt:126` ↔ `BackgroundImage.kt:222` | 22 |

---

## 4. Fragile spots

| Marker (product code, tests excluded) | Swift | Kotlin |
|---|---|---|
| `try!` | 4 (3 `LabReferenceRanges.swift`, 1 `NutritionLabelParser.swift`, regex literals) | — |
| `as!` / `fatalError(` | 0 / 5 | — |
| Force unwrap (postfix `!`, heuristic) / `!!` | ~450 (0.9 per kLOC); top: `AppleHealthAggregator.swift` 35, `SleepStagerV2.swift` 33, `SleepStager.swift` 18, `AppleDemoSeeder.swift` 12, `Baselines.swift` 11, `Interpreter.swift` 10 | 203 (0.7 per kLOC); top: `SleepStagerV2.kt` 26, `CoreCoach.kt` 16, `PpgHr.kt` 11, `WhoopBleClient.kt` 8 |
| Errors turned into `nil` | `try?` 2,009, of which `try? await store.` 694 (`DailyAnalysis.swift` 93, `Repository.swift` 72, `CoreTraining.swift` 49) | `runCatching` 1,199, of which 675 end in `.getOrNull()`/`.getOrDefault()` |
| Catch blocks that neither log, rethrow nor use the error | 109 of 409 (`Repository.swift` 7, `CoreTrainingReports.swift` 6, `WatchSessionBridge.swift` 6, `OuraSyncCoordinator.swift` 5) | 77 of 192 (`PushCoordinator.kt` 18, `HealthConnectImporter.kt` 5, `WhoopBleClient.kt` 4) |
| Literally empty `catch {}` | 16 | 4 |
| `catch (e: Exception/Throwable)` | — | 129 (`WhoopBleClient.kt` 27, `HealthConnectImporter.kt` 14) |
| `runBlocking` in product code | — | 11 (`NoopApplication.kt` 3: blocks at app start) |

The hard-crash markers are under control. The fragile pattern is silence: a failing store read becomes an
empty card with no log line. AGENTS.md's rule "do not let a path go quiet" is broken at scale. The
cheapest lever is a `store.read(_:fallback:site:)` helper that logs the first failure per call site. Adopt
it in the 694 store reads file by file.

**TODO/FIXME/HACK:** 2 TODOs (`Strand/AI/AICoach.swift:3424` and `:3456`, both "also post a
`.statusReminder` CoachNotifier item", left from a "first pass"), 0 FIXME, 0 HACK, 0 XXX. Softer markers in
comments ("for now", "temporary", "workaround", "first pass", "not yet"): 149 Swift, 28 Kotlin. Ages cannot
be read from the shallow clone.

**Deprecated API use:**
- Swift: 44 `onChange(of:)` with the one-parameter closure in 26 files (deprecated since iOS 17/macOS 14;
  needed while macOS 13 is the deployment target), 14 `Text + Text` concatenations (deprecated in the
  iOS 26 SDK), ~17 `.animation(_:)` without `value:`, 7 `.foregroundColor`, 8 `.cornerRadius`,
  2 `UIScreen.main`. There are 96 `ObservableObject` classes against 11 `@Observable`; that is not
  deprecated, but it drives the re-render fan-out above.
- Kotlin: 68 non-AutoMirrored `Icons.*.ArrowBack`-family icons in 31 files, 9
  `LinearProgressIndicator(progress = Float)`, 3 M3 `Divider`, 2 old `LocalLifecycleOwner` imports, 2
  `animateItemPlacement`, 1 `menuAnchor()`. There are 29 `@Suppress("DEPRECATION")` in 12 files, mostly the
  API-33 GATT callback overloads; those are acceptable at minSdk 26. `androidx.security:security-crypto`
  (alpha, deprecated by Google) is used in 4 files.
- Toolchain: Kotlin 1.9.24 with Compose compiler 1.5.14, Compose BOM 2024.06.00, AGP 8.5.2, targetSdk 34.
  This is a mid-2024 toolchain; Kotlin 2.x (K2) is the largest single Gradle speed-up available, but it is
  an upgrade package of its own.

---

## 5. Test gaps

**Packages** (tests counted as `func test`/`@Test`):

| Package | Source lines | Tests | Runs in CI? |
|---|---|---|---|
| StrandAnalytics | 58,746 | 3,715 | swift-packages (dispatch) |
| StrandCore | 30,276 | 807 | swift-packages (dispatch) |
| WhoopStore | 19,636 | 1,023 | swift-packages (dispatch) |
| **NoopCoreJNI** | 17,296 + 208 symlinked app files | **554** | **no** (not in the `swift-packages.yml` matrix, not in `android.yml`) |
| StrandDesign | 16,883 | 268 | swift-packages (dispatch) |
| WhoopProtocol | 14,124 | 932 | swift-packages (dispatch) |
| StrandImport | 12,127 | 438 | swift-packages (dispatch) |
| StrandTraining | 6,703 | 275 | swift-packages (dispatch) |
| MuscleMap | 4,792 | 234 | swift-packages (dispatch) |
| OuraProtocol | 4,089 | 267 | swift-packages (dispatch) |
| NoopLocalAccess, StrandWatchLink, StrandUtterance, SemanticMemory, PolarProtocol | 416–1,560 each | 15–54 | swift-packages (dispatch) |

Gaps in what actually runs:
- **NoopCoreJNI's 554 tests** run only when a file under `Packages/NoopCoreJNI/` itself changes and
  `local-tests.sh` is run. A change to any of the 208 `Strand/` files symlinked into it, or to one of the
  packages it depends on, runs none of them.
- **`local-tests.sh` tests only the changed package, never its dependents.** A `WhoopStore` change runs
  `swift test` in WhoopStore, but not in StrandAnalytics, StrandImport, StrandCore or NoopCoreJNI, which
  depend on it.
- **NOOPiOSTests (10 files, 42 tests) never run.** `local-tests.sh` and `app-build.yml` only *build*
  NOOPiOS. Five of the files guard HealthKit write-back and the legacy sweep.
- **App areas by share of types named in any test:** `Strand/Screens` 142k lines, 19%; `StrandiOS/Forge`
  30k lines, 10%; `Strand/Liquid` 7k, 23%; `NOOPWatch/Train` 5k, 10%; `StrandiOSWidgets` 1%;
  `NOOPWatchComplications` 0%; `Strand/Onboarding` 4%. Data, AI, BLE, System and App sit at 59–67%.
  code_health §6 lists 39 types of at least 500 code lines that no test names. The largest are
  `SettingsPageContent`, `AppChangelog`, `CoachSettingsView`, `ForgeTodayView`, `StrengthView` and
  `NativeWorkoutLoggerView`.
- **Tests that test nothing, or never run:**
  - The Gradle filter `forkRetiredParityTests` (`android/app/build.gradle.kts`) has 14 entries. Four name
    classes that no longer exist (`SchemaOracleTest`, `TodayWorkoutTapTest`, `SleepStageRowOrderTest`,
    `HrEmptyMessageTest`). One excludes the whole `OuraInterruptedDrainCursorTest` (4 tests). The other
    nine are methods that are compiled but never run.
  - `PostOffloadCostBenchmarkTests` has no assertion; it is a benchmark and is skipped without
    `NOOP_BENCH_DB`.
  - 31 `XCTSkip` sites, mostly real-data fixtures.
  - No Kotlin test file lacks assertions.
- **Tools Python tests:** 50 modules, 505 tests, 27 s, all green on this tree. 27 modules assert on the
  text of product source only, 11 mix that with tool tests, and 11 test a tool. Some of the source tests
  are useful architecture lints (`test_score_ring_style.py`: no screen draws `OrganicScoreRing` directly).
  Others pin exact source text (`test_training_finish_guard.py` asserts the literal
  `onFinish = { requestFinish() }`) and break on any rename without testing behaviour. 32 Kotlin and 17
  Swift test files also read source text. The `tools-python.yml` floor is "at least 114 core Tools
  tests" while 505 run, so losing 390 tests to a discovery fault would still pass.

---

## 6. Build and tooling

What slows `Tools/local-tests.sh` (about 45 min per AGENT_RULES) and the Gradle build:

1. **Kotlin is compiled about twice.** The local Android leg runs
   `assembleFullDebug assembleDemoDebug assembleFullDebugAndroidTest`. The Demo flavour differs from Full
   by two `buildConfigField`s, an `applicationIdSuffix` and one string. The androidTest APK (2 test files)
   is never run locally. `android.yml` builds all three on every relevant push anyway.
2. **Every package change rebuilds the Swift core for Android in release mode.** `buildSwiftCore`'s
   inputs are `Packages/*/Sources/**`, and `local-tests.sh` sets `ANDROID=1` for any `Packages/*` path. But
   `NoopCoreJNI`'s dependency closure is StrandCore, WhoopStore, WhoopProtocol, StrandAnalytics,
   StrandTraining, StrandImport, SemanticMemory and OuraProtocol. StrandDesign (only its String Catalog is
   an input), MuscleMap, PolarProtocol, StrandWatchLink, StrandUtterance and NoopLocalAccess changes rebuild
   it for nothing. Before narrowing, verify which package fixtures the Android unit tests read.
3. **Each worktree rebuilds the core from scratch** (`android/app/build/swift-core`), and STATE.md lists
   several live worktrees. A cache keyed on the hash of the input tree, kept in the git common dir or
   `~/Library/Caches`, would let worktrees share it.
4. **Packages compile once per `swift test`.** Each package has its own `.build`, so testing StrandCore
   and WhoopStore compiles WhoopStore twice, then Xcode compiles everything again for macOS and for iOS.
   Sharing `--cache-path` (dependency checkouts: GRDB, swift-crypto, ZIPFoundation) is safe and cheap.
5. **Rule conflicts inside the script.** The iOS leg builds for `generic/platform=iOS Simulator`, while
   AGENT_RULES says "build for one named simulator, never a generic destination". The script never runs
   `./gradlew --stop`, while AGENT_RULES says to stop the 6 GB Kotlin daemon after the Android part. The
   comment about "the Room schema snapshot" explaining the two Gradle invocations is stale (Room is gone).
6. **Trigger drift between three copies of one path list.** `android.yml` lists `Strand/**` as an Android
   input. `local-tests.sh` (whose header says it follows `android.yml`) does not, so a commit that changes
   only `Strand/AI/AICoach.swift` (compiled into `libNoopCore.so`) gets a stamp without any Android build
   or NoopCoreJNI test. `.githooks/pre-push` has a third copy of the list.
7. **Monolithic Android module.** 851 Kotlin files in one `:app` module. Module splits are an L project.
   Two cheaper levers: try `org.gradle.configuration-cache=true` (the `buildCoreLocalization` `doLast`
   must be checked for compatibility), and the Kotlin 2.x upgrade.
8. **Catalogue weight.** The 23.6 MB `Localizable.xcstrings` is parsed by Xcode's string compilation and
   by Gradle's `buildCoreLocalization` (Groovy `JsonSlurper`) on every change. Dropping ~1,000 dead keys
   removes about 10%.

Cheap checks that would catch this audit's findings automatically (all pure Python, ratchet-style with a
baseline so they land green):

| Check | Where | Catches |
|---|---|---|
| `xcstrings` keys with `extractionState: stale` must not grow (baseline count per catalogue) | `tools-python.yml` | dead Apple keys |
| `strings.xml` names without `R.string`/`R.plurals`/`@string` reference must not grow | `tools-python.yml` | dead Android keys |
| Image sets and drawables without a reference must not grow (with an allow-list for `getIdentifier` prefixes) | `tools-python.yml` | dead assets |
| The Android-input path lists in `android.yml`, `local-tests.sh` and `.githooks/pre-push` agree | `test_pre_push_local_tests.py` (extend) | trigger drift (§6.6) |
| Every `Packages/*/Package.swift` with a test target is in the `swift-packages.yml` matrix | new test | NoopCoreJNI missing |
| Every class in `forkRetiredParityTests` exists | new test | stale excludes |
| No product source file grows past its current size if it is above 3,000 lines; no new file above 1,500 | `tools-python.yml` | god files growing |
| Declarations whose name occurs only once (the scanner of §1.1) must not grow | weekly `workflow_dispatch` or code-health run | new dead code |
| Raise the core Tools floor from 114 to ~500 | `tools-python.yml` | lost discovery |

---

## 7. Clean-up packages, prioritised

Order: value per effort, with risk as the tie-breaker. Every package moves or deletes code without
changing computed output, so every one is **Analysis migration required: no** unless it says otherwise.
Packages that touch a mapped iOS screen need the Android side or an `Android:` trailer (parity gate).

| # | Package | Size | Risk | Analysis migration |
|---|---|---|---|---|
| 1 | **Test-trigger repair.** Add `Strand/*` to the Android case in `local-tests.sh`. Run `swift test` for the changed package and its dependents (static map from §6.2). Run NoopCoreJNI tests whenever the Android leg runs. Run NOOPiOSTests (`test` instead of `build` on one named simulator). Add NoopCoreJNI to the `swift-packages.yml` matrix. Add `./gradlew --stop`. Add a test that the three path lists agree. Raise the Tools floor to ~500. | S | low (tooling only; may surface failing tests that never ran) | no |
| 2 | **Owner check on lost wiring.** Decide for each: wire or delete `ForgeJournalHead.kt` (495 lines, 27 strings ×9); the iOS lift Live Activity, `LiftLogView`/`LiftSessionBar`/`LiveLogCard`; the iOS training-plan photos (Android still shows them); Android ride/swim goal photos. | S per item | low; each "wire" is a feature commit | no |
| 3 | **Dead-code removal, batch 1.** The 140 single-occurrence declarations (~3.4k lines), fork-only files first (51), then upstream files (89; upstream has been idle since 2026-10-26). Also the test-only Kotlin twins (`CaptureImporter`, `HevyApi`, `PmdDecoder`, `EcgResearch*`, ~1.35k lines + ~560 test lines) once the core-move agent confirms the core replaced them. | M | low (compile-checked; `git grep -w` per item) | no |
| 4 | **String catalogue clean-up.** Remove the 723 stale-and-unreferenced Apple keys. Re-check the 739 auto-but-unreferenced ones with Xcode's own sync, then remove them. Remove the 461 Android strings in all 9 files. Land the two ratchets from §6 in the same package. | M | low-medium (translations are lost, but stay in git history; must not drop a key used at run time) | no |
| 5 | **Remove duplicates.** The 13 twin private functions in `ClassicTodayScreen.kt`/`ClassicTodayCards.kt`. The sleep-stages section shared by `StagesCard.swift` and `SleepView.swift` (one view, two hosts). The 4× pending-connect replay in the BLE HR sources (one helper). The 4× probe sheet in `DevicesView`. The 3× scoring explanation. | M | low for UI; medium for the BLE helper (tester check on a strap) | no |
| 6 | **Mechanical splits.** `NoopPrefs` → `NoopPrefs.kt`. `WhoopBleClient` companion → `WhoopBleClientPolicy.kt`. Five sections out of `Repository.swift`. `AppViewModel`/`AppModel` sections into feature files. `makeMigrator` into per-range functions. | M (as 6–8 S commits) | low-medium | no |
| 7 | **Faster local Android leg.** Locally run `assembleFullDebug` + `testFullDebugUnitTest` only, and leave Demo and androidTest to `android.yml`. Narrow `buildSwiftCore` inputs and the `local-tests.sh` trigger to the NoopCoreJNI closure (+ the catalogues). Share a Swift-core cache across worktrees. Share SwiftPM `--cache-path`. Needs the owner's yes, because it changes what "a passing local run" covers. | S–M | low-medium | no |
| 8 | **Retire dead tooling.** Delete `fork-release.yml`. Move the 15 unreferenced `Tools/` entries to deletion (or to `Tools/attic/` with a README line each). Delete `Tools/tests/`. Delete the retired parity test methods and the 4 stale exclude entries. Fix the stale tooling text (§1.5). | S | low | no |
| 9 | **Stop swallowing errors.** A logging fallback helper for store reads (`try? await store.` ×694) and `runCatching{}.getOrNull()` (×675). Fix the 186 silent catch blocks, starting with `PushCoordinator.kt` (18) and `Repository.swift` (7). Use the Test Centre gate for per-call noise and always-on logging for first failures, per AGENTS.md. | M–L | low (log-only) | no |
| 10 | **Refresh `Tools/code_health.py`.** English output, Kotlin coverage, drop the stale `android/` deletion, add the dead-code and dead-key counts from this audit, run it monthly into `docs/fork/code-health/`. Bump `METHOD_VERSION`. | M | none | no |
| 11 | **Deprecated API sweep.** 68 AutoMirrored icons, 9 progress indicators, 3 dividers, 2 lifecycle owners, 14 `Text + Text`, 17 `.animation`, 7 `.foregroundColor`, 8 `.cornerRadius`. The 44 `onChange` sites wait for a macOS 14 floor. | S–M | low | no |
| 12 | **Structural god-object splits.** `Repository` observation split. Settings page-per-file on both platforms. `BLEManager`/`WhoopBleClient` section files (§2.4). | L | medium-high (fan-in 334; BLE needs hardware checks) | no |
| 13 | **`performAnalyzeRecent` into steps** (§2.4.5), under the real-data snapshot oracle. | L | high | no, only if `compare_analysis_snapshots.py` shows identical snapshots; otherwise yes |
| 14 | **Android toolchain upgrade** (Kotlin 2.x/K2, Compose BOM, AGP). Biggest Gradle speed-up; its own release-sized package. | L | medium-high | no |

Not proposed: deleting the classic screens (owner decision 2026-11-15), and trimming the in-app release
history (`AppChangelog`, 298 entries back to v1.0, 2.7k lines per platform, 74+ catalogue keys). The
second would be a product decision for the owner.
