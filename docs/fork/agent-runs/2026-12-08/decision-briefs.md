# Decision briefs for the owner (2026-12-08)

The seven items under "Open decisions for the owner" in `docs/fork/STATE.md`, plus the open question on
Momentum and the inbox. Read only: nothing was changed. Checked against `claude/sweet-edison-goz7rj` at
`e808f5b`. This clone is shallow, so the code before the 2026-12-06 core fixes cannot be shown; each "today"
describes the current code.

Size: S is under half a day, M is one to two days, L is several days on both platforms. "Analysis" applies the
rules in `AGENT_RULES.md`: AI-40 is unreleased, so any analysis change rides on it and needs no new bump.

## Overview

| # | Decision | Options | Recommended | Size | Migration / analysis | Android |
|---|---|---|---|---|---|---|
| 1 | Import rows already read wrong (decimal comma, kJ, day-first dates) | A keep, ask for re-import · B A plus dedupe swapped lab dates on re-import · C stored-value repair by heuristic | **B**, plus port the dotted-date rule to Android | S–M | none · no (C would be a `legacyRepairs` input repair) | Lab CSV import on Android is still Kotlin and still reads `03.04.2026` as 4 March |
| 2 | Rep/rest range in a program sheet stored as its lower bound | A keep lower · B upper · C middle · D reps low, rest high | **A**, plus a preview warning when a range was shortened | S | none · no | none (no program import on Android) |
| 3 | Volume counts a per-implement dumbbell weight once | A keep · B label it "per dumbbell" · C store an implement count | **A** (B only if testers ask) | A 0 · B S · C L | C: column or JSON field · no | C needs Android editor UI |
| 4 | Re-importing a program clears secondary muscles set by hand | A keep · B blank sheet cell keeps stored secondaries · C sheet never touches known exercises | **B** | S | none · no | none |
| 5 | After a restore every history ack waits for a restart | A keep · B Android always relaunches, both show a "restart to resume syncing" banner · C reopen the store in-process | **B** | S | none · no | Kotlin only for the relaunch; banner on both |
| 6 | v10 diet plans not repaired; overwritten typed average HR lost | A accept · B store an explicit "typed" marker for avg HR · C recover from an old backup | **A** | A 0 · B M · C L | B: new column/table, no rebuild | B: Kotlin editor writes the marker |
| 7 | Strength/cardio week summaries, muscle stimulus, training history are Monday-only | A keep, say so in the setting's note · B follow the setting everywhere (25 sites) · C only the week navigation | **B**, as its own package after package 4 | L | none · no | core + 3 Kotlin call sites |
| 8 | Momentum messages in the inbox when the tile is not on Today? | A no · B all open messages · C only urgent kinds not already alerted | **A** | A 0 · B M · C S–M | none · no | B/C need the Kotlin `UpdateStore` too |

---

## 1. Import rows already read wrong stay wrong

**Today**
- The three parsers are fixed, each with a regression test: decimal comma in `CSVParsing.double`
  (`Packages/StrandImport/Sources/StrandImport/CSVParsing.swift:460-490`, `CSVNumberParsingTests`), kJ in Apple
  Health exports (`AppleHealthAggregator.swift:146-153`, used at `AppleHealthImporter.swift:535-538`,
  `AppleHealthEnergyUnitTests`), dotted day-first lab dates (`LabMarkerCsvImport.swift:464-480`,
  `LabMarkerDottedDateTests`).
- Rows imported before the fixes are not repaired. The raw file is not stored, so the original cell (unit,
  separator, date order) cannot be recovered from the database.
- Re-importing fixes in place what is keyed by time: workouts (`ON CONFLICT(deviceId, startTs, sport)`,
  `JournalWorkoutAppleCache.swift:170`) and daily series (`MetricSeriesStore.swift:92`).
- **Re-importing does not fix a wrong lab date.** A lab row's key includes `takenAt`, which is noon of the parsed
  day (`Strand/Screens/LabBookView.swift:549-560`, upsert at `LabMarkerStore.swift:126-133`). A re-import adds the
  correct 3 April row and leaves the old 4 March row in place, so the reading appears twice.
- **Android never got the dotted-date fix.** Its lab CSV import is still Kotlin
  (`android/app/src/main/java/com/noop/ui/LabBookScreen.kt:143` → `ingest/LabMarkerCsvImport.kt:576-593`, regex at
  `:565`), so `03.04.2026` is still read month-first on Android today. WHOOP and Apple Health imports on Android
  go through the core (`WhoopCsvImporter.kt:97-98`, `AppleHealthImporter.kt:107-108`) and are fixed.

**Options**
- **A. Keep, tell people to re-import.** One release-note line naming the three cases. S. No risk. Leaves
  duplicate lab rows for anyone who re-imports a dotted-date file.
- **B. A, and make a lab re-import remove its own swapped-date duplicate.** In the import path
  (`LabBookView.swift:549-569`, and the Android path once it uses the core), before the upsert, delete rows from
  the same `source` with the same `markerKey` and value whose day is the incoming day with month and day swapped.
  Changes `LabMarkerStore.swift` (new delete method plus a test) and the import call. S–M. Low risk: it deletes
  only an exact swapped twin. No migration, no analysis rebuild (lab rows are wearer input; the
  `lab-book` projection is rebuilt by the upsert, `LabMarkerStore.swift:104-150`). Move Android's lab import onto
  the core (`CoreImport` kind) or port the dotted rule to `LabMarkerCsvImport.kt` with a test.
- **C. Repair stored values by heuristic** (a `LegacyRepair` in `AnalysisRecipe.swift:431-446`): divide energy
  that looks 4.184× too high, swap ambiguous lab dates. M. High risk: a hard workout, or a genuine 4 March
  reading, is indistinguishable from a bad row. A repair of stored input is allowed by the rules, but only when
  idempotent and certain, and this is not certain.

**Recommendation: B.** Re-importing is the only way to get the truth back, and without B the re-import that
would fix the data creates a duplicate instead; the Android lab gap is a live bug either way.

---

## 2. Rep and rest ranges in a program sheet keep the lower bound

**Today**
- `LiftProgramSheetImporter.doubleFrom` reads only the first number, so "8-10" gives 8 and "90-120 s" gives 90
  (`Packages/StrandImport/Sources/StrandImport/LiftProgramSheetImporter.swift:306-327`). Rest has its own parser
  that uses the same rule (`:331-342`), and so does the sets×reps form "4 × 6-8" (`:346-353`).
- The values are used at `:217-237`. Tests: `LiftProgramRangeTests.testARangeKeepsItsLowerBound`,
  `LiftProgramRestTests`.
- The store has a `targetRepsHigh` column (`LiftLogStore.swift:129`), but the import writes nil
  (`Strand/Screens/LiftProgramImportSheet.swift:251-256`). The editor deliberately plans one rep count and does
  not fill it either (`LiftProgramItemSheet.swift:348-350`). Rest has no upper-bound column.
- The import preview shows the stored number ("3 x 8", "90s", `LiftProgramImportSheet.swift:174-181`), but there
  is no warning that a range was shortened (warnings at `LiftProgramSheetImporter.swift:164-209` cover other
  cases). `docs/LIFT_LOG_PROGRAM_IMPORT.md` says "One rep count, not a range" and does not mention rest ranges.

**Options** (B to D change the same three places: `intValue(row, repsKeys)` at `:219`, `setsByReps` at
`:346-353` and `restSeconds` at `:331-342`, plus the two test files. `doubleFrom` stays as it is, because
weights and sets go through it too.)
- **A. Keep the lower bound.** For reps this suits double progression (start at the bottom, add weight at the
  top). Add a warning, "8-10 read as 8", to the preview and one line in the doc. S.
- **B. Upper bound.** S. For reps, it plans the hardest version from the first session.
- **C. Middle** (8-10 → 9, 90-120 → 105). S. Needs a rounding rule (8-11 → 10?). It is a number nobody typed.
- **D. Reps low, rest high.** S. The rest timer never ends before the shortest rest the plan allows.
- (Storing both bounds needs editor and session UI for a range plus a rest column: M–L. It contradicts the
  one-count editor, so it is not offered here.)

No migration and no analysis rebuild for any option: these are planned targets, not derived values. Android
has no program sheet import.

**Recommendation: A with the preview warning.** It matches the one-count editor, and the warning makes the
choice visible before anything is written.

---

## 3. Volume counts a per-implement dumbbell weight once

**Today**
- A set's volume is `weightKg × reps` (`Packages/WhoopStore/Sources/WhoopStore/HevyModels.swift:216-219`; Lift
  Log `StrandAnalytics/LiftMetrics.swift:57-63`, whose Kotlin twin is `android/.../analytics/LiftMetrics.kt`). It
  is summed in `StrengthSession.swift:206,253,364,420`, `StrengthOverview.swift:77`, `StrengthProgress.swift:184`,
  `StrengthDetail.swift:269` and the weekly tonnes (`Strand/Data/StrengthWeeklyVolume.swift`).
- The exercise knows that its load is per implement (`ExerciseLoadSemantics.perImplement` for dumbbell or
  kettlebell, `StrandTraining/TrainingModels.swift:52-75`, snapshotted per workout exercise as
  `loadSemanticsJSON`, `NativeTrainingStore.swift:99-104`). It does not know whether one or two implements were
  used. `isUnilateral` (`TrainingModels.swift:201`) is no substitute: a goblet squat or a kettlebell swing is
  bilateral with one implement.
- Volume is computed on read. The only stored copies are workout note texts ("volume load … kg",
  `HevySyncEngine.swift:418-420`, `LiftingImporter.volumeLoadNote`).

**Options**
- **A. Keep** (the owner's current choice). No work. A two-dumbbell press shows half its tonnage, consistently
  over time, so trends within one exercise stay correct.
- **B. Label it.** Add "per dumbbell" beside volume for an exercise with `perImplement` in the session detail
  and strength cards, on both platforms. S. New copy in nine languages.
- **C. Store an implement count.** Add a curated count (1/2) per catalogue exercise, an override in the
  exercise editor, a field in the equipment snapshot (new column or JSON field, so a migration), carry it through
  `ResolvedStrengthHistory` to `HevySet.volumeLoadKg`, and change every sum above. L. Risk: medium. Older
  workouts and imports (Hevy, CSV, Lift Log) have no count and would mix ×1 and ×2 history. Analysis: no stored
  derived value changes (the note texts stay as they are), so no bump. Android: core, plus the editor field in
  `ForgeExercise*.kt`.

**Recommendation: A.** Within one exercise, which is what volume is meant for (`LiftMetrics.swift:50-55`), the
trend is already right, and C costs a schema field and a mixed history for a cross-exercise comparison the app
deliberately does not make.

---

## 4. Re-importing a lift program clears secondary muscles set by hand

**Today**
- Each import creates new programs, then upserts every exercise by name with the sheet's classification
  (`Strand/Screens/LiftProgramImportSheet.swift:265-276`).
- `upsertLiftExercises`: the primary is kept when the sheet leaves it blank (`COALESCE`). When the sheet names a
  primary, the secondaries are replaced, so an empty sheet cell clears them
  (`Packages/WhoopStore/Sources/WhoopStore/LiftLogStore.swift:400-410`). The empty-list-clears rule is
  deliberate for the in-app editor (`LiftExercisePicking.swift:34`; core-fix-b, "cleared secondary muscles
  stay cleared").
- The sheet parser cannot tell a blank cell from an explicit "none": both give `[]`
  (`LiftProgramSheetImporter.swift:187-200`).
- `docs/LIFT_LOG_PROGRAM_IMPORT.md` says a blank "stays blank rather than becoming a zero" and "can be filled in
  later in the app". Clearing a hand-set value on a blank cell goes against that.

**Options**
- **A. Keep.** No work. The sheet is the whole classification whenever it names a primary.
- **B. A blank secondary cell keeps what is stored; a filled cell replaces it.** This is the same rule the
  primary already follows. Changes: `ImportedProgramLine.secondaryMuscles` becomes optional, nil when blank
  (`LiftProgramSheetImporter.swift:26,35-40,187,232`); `LiftProgramImportSheet.swift:268-276` passes it on;
  `upsertLiftExercises` gets a "keep secondaries when not given" mode so that the editor's clear still works
  (`LiftLogStore.swift:381-421`); add a WhoopStore test and a StrandImport test; one line in the doc. S. Low risk.
  The one cost is that a sheet can no longer clear secondaries; that is done in the app.
- **C. The sheet never changes an exercise that already exists**, and only new names take its classification.
  S. This also stops a sheet from correcting a primary on purpose.

No migration, no analysis rebuild. Android has no program import.

**Recommendation: B.** It makes blank mean "not given" for both muscle columns, as the doc already promises,
and it keeps the editor's explicit clear.

---

## 5. After a restore, every history ack is held until the app restarts

**Today**
- A restore latches "store replaced". From then on the Backfiller holds every ack, so the strap keeps its
  history for the next process. On Apple: `Strand/Data/DataBackup.swift:388,495-515` and
  `Strand/BLE/BLEManager.swift:1717-1718`. On Android: `Packages/NoopCoreJNI/Sources/NoopCore/ShadowSession.swift:192-235,263`.
- Anything recorded after the restore goes into the removed file and is lost. History is not lost, because the
  strap sends it again after the restart. Live readings in between are lost.
- **Android, Forge backup page:** relaunches the process itself 0.8 s after the restore
  (`android/.../ui/forge/ForgeSettingsBackupSync.kt:94-117`), so the hold barely lasts. **Android, "All
  settings"** (the classic `SettingsScreen` hosted at `ForgeSettings.kt:790-801`): only shows a toast, "Fully close
  and reopen NOOP" (`ui/SettingsScreen.kt:513-523, 3238-3249`). The hold then lasts until the wearer does it.
- **iOS/macOS:** an alert asks to quit and reopen (`Strand/Screens/SettingsView.swift:3808`,
  `BackupSyncView.swift:484`). Once it is dismissed, nothing says that syncing is paused.

**Options**
- **A. Keep.** Safe, since no history is lost while the strap has room, but silent: a wearer who misses the toast
  can go days without syncing.
- **B. Android always relaunches; both platforms show a banner.** Copy the relaunch from
  `ForgeSettingsBackupSync.kt:101-112` into the two `SettingsScreen.kt` branches. Add a persistent line, "Restart
  NOOP to resume syncing", wherever strap status is shown, while the latch is set (`LiveStoreReplacement.happened`
  on Apple; `ShadowSession.storeReplaced` through JNI on Android). S. Low risk. Copy in nine languages. iOS cannot
  relaunch itself cleanly, so it keeps the banner only.
- **C. Reopen the store in the same process**: close and reopen every pool, re-point the Backfiller and
  ShadowSession, clear the latch. L. High risk: every reader holds a pool to the removed file, and that is
  exactly what the latch exists to avoid.

No migration, no analysis rebuild.

**Recommendation: B.** The hold is correct and should stay, but it should never last longer than it takes the
wearer to see one line, and on Android it need not exist at all.

---

## 6. Diet plans already on v10 are not repaired; an overwritten typed average HR is lost

**Today: the burn model half**
- `DietBurnModelChange.adopt` used to compare model versions as text, so "v9" sorted after "v10". It now
  compares numbers (`Packages/StrandCore/Sources/StrandCore/Food/Plan/DietBurnModelChange.swift:23-48`, test in
  `DietBurnModelChangeTests`).
- That comparison decides only `gained`, which feeds **only the one-off note**, `burnModelNoteKcal` (`:29-34`).
  Callers: `StrandiOS/Forge/Food/ForgeFoodModel.swift:225` and `NoopCore/CoreDietPlan.swift:357`. The reset of
  the adjustments and the hold happened either way, and the goal follows the burn, which already contains the
  everyday share. So for a plan that moved early, the goal is right and the note was missing or showed the wrong
  amount.
- The plan now stores `whoop-bucket-v10`, and its old version is gone, so the note cannot be issued again
  correctly.

**Today: the typed-HR half**
- The rescore keeps an average HR that the wearer typed, but it recognises one only by inference: `maxHr == nil
  && strain == nil` (`Packages/StrandCore/Sources/StrandCore/DailyAnalysis.swift:4665-4670`). A row that an
  earlier rescore already filled has a max HR and a strain, so its typed value cannot be told apart and is gone.
- If the wearer types it again, `preservingCaptured` keeps the rescored max HR and strain
  (`WorkoutSource.swift:529-536`; Android `ui/WorkoutEditing.kt:476`). The new value is therefore not recognised as
  typed either. It survives only because the rescore revisits a row with a strain only when its energy still
  looks under-scored (`DailyAnalysis.swift:4641-4642`).

**Options**
- **A. Accept.** One release-note line: plans changed before the fix showed no note or a wrong one; an average
  HR typed by hand may have been replaced and can be typed again. No work.
- **B. Store an explicit "typed" marker for avg HR** (a table keyed like `WorkoutEnergySourceStore`, or a
  column, so a migration). Written by the iOS sheet (`ManualWorkoutSheet.swift:548-559`) and the Android editor
  (`WorkoutsScreen.kt:2140-2150`), read at `DailyAnalysis.swift:4667`. M. No rebuild: this protects input. It
  does not bring back the values already lost.
- **C. Recover lost values from an older `.noopbak` the wearer still has.** L, for a handful of rows.

**Recommendation: A.** Nothing derived is wrong now, and nothing can bring the lost values back; B is only
worth doing if testers report re-typed values disappearing again.

---

## 7. The week start: strength and cardio summaries, muscle stimulus and training history are Monday-only

**Today**
- The setting is read through one resolver, `TrainingWeekStart` (`training.weekStartsOn`,
  `Strand/Data/TrainingPreferences.swift:41,84-85`), by the plan, the week strip, the weekly tonnes, the activity
  grid, the Trends weekly review (`TrendsView.swift:361`, `ForgeTrendsView.swift:565`) and `StrengthOverview`.
- A Sunday-aware helper already exists, `WeeklyDigestEngine.weekStart(containing:firstWeekday:)`
  (`StrandAnalytics/WeeklyDigest.swift:479-488`). Everything listed below calls `mondayOfWeek` instead.
- On Android, Strength passes `firstWeekday` to the core (`ForgeTrainingReports.kt:105-111`), but the core uses
  it only for the overview and the activity grid. The week shown and its arrows stay Monday
  (`CoreTrainingReports.swift:32-50`). Cardio takes no week start at all (`CoreTrainingReports.swift:317`,
  `CoreCall.swift:1182-1189`, `CoreTrainingReports.kt:98-104`).
- No stored value depends on these weeks; all are computed on read. No parity oracle covers them
  (`android/app/src/test/resources/core_parity/`).

**Every place option B changes** (25):

*Analytics (StrandAnalytics): add `firstWeekday`, default 2*
1. `StrengthSession.week(containing:)`, `StrengthSession.swift:400-420`
2. `StrengthSession.typicalWeeklySets`, `:506-511`
3. `CardioSession.week(containing:)`, `CardioSession.swift:364-411`
4. `CardioSession.typicalWeeklyMinutes`, `:538-541`
5. `CardioSession.inWeek` (private), `:579-581`
6. `CardioSession.typicalWeeklyAverageHr`, `:632-635`
7. `MuscleStimulus.SessionStimulusIndex.week` and `weeklyStimulus`, `MuscleStimulus.swift:301-321`
8. `MuscleStimulus.typicalWeeklyStimulus` (both overloads), `:336-370`
9. `StrengthBalance.typicalRatios`, `StrengthBalance.swift:97-102`
10. `TrainingHistory.range(.week)`, `TrainingHistory.swift:175-189`

*Shared preparation (compiled into the core)*

11. `StrengthPreparation.week`, `Strand/Data/StrengthPreparation.swift:98-133`, including the `mondayKey + 6`
    filter at `:106-107`
12. `CardioPreparation`, `Strand/Data/CardioPreparation.swift:48-60`
13. `TrainingHistoryPreparation.build`, `:116-118`, and `CoreTrainingHistory.read` (`:35`), which takes the
    argument
14. `TrainingLoadLanes.readingDay(monday:)`, `Strand/Screens/TrainingLoadLanes.swift:241-244` (parameter only)
15. `TrainingDesignKit` load bars (`.week` and whole-Monday spans), `Strand/Screens/TrainingDesignKit.swift:589-596`
16. `WeekReviewText.lastWeek`, `Strand/Screens/TrainingFlagshipText.swift:920-923`, and its callers
    `TrainingProgramViews.swift:249` and `NoopCore/CorePlans.swift:164`

*Apple week navigation*

17. `StrengthModel`: week cache keyed by Monday, stepping, minimum offset; `Strand/Screens/StrengthModel.swift:102,258-300,447-466`
    (the cache must also be dropped when the setting changes)
18. `CardioModel`, the same: `Strand/Screens/CardioModel.swift:176-216,284-296`
19. `StrengthView` week label and "day n of 7", `Strand/Screens/StrengthView.swift:1694-1727`
20. `CardioView` week label, `Strand/Screens/CardioView.swift:1172-1176`

*Core for Android*

21. `CoreTrainingReports.Selection` (Monday and Sunday fields, minimum offset), `CoreTrainingReports.swift:28-50`,
    used at `:251` and `:344`
22. `CoreTrainingReports.cardio` gets `firstWeekday`, `:317`, plus the `training.cardio` dispatch,
    `CoreCall.swift:1182-1189`

*Android*

23. `CoreTrainingReports.kt:98-104` (cardio argument) and `:9,231` (the `Selection` field names)
24. `ForgeTrainingReports.kt:290-318`: pass `WeekStartPrefs.sundayFirst` and key the `LaunchedEffect` on it, as
    Strength does at `:105-111`
25. The training history page: `core/CoreTrainingHistory.kt:24` passes the week start

*Left Monday on purpose (analysis weeks, not display weeks):* `WhatWorksFeed.week` (lighter-week filter,
`WhatWorksFeed.swift:80-84`), `ExerciseVO2max.weekly` (`:183-257`), `ExperienceCheck.suggest`
(`StrandTraining/ExperienceCheck.swift:27`). Also unchanged: the diet week (`CoreDietPlan.swift:118`,
`DietTargets.swift:251`), food badges and `YearHeatStrip`.

**Options**
- **A. Keep Monday and say so.** Reword the setting's note, which today claims "training, the weekly review,
  Trends and the goal calendar", to name what follows it. S. Copy in nine languages. Two week definitions stay
  on one Training tab.
- **B. Follow the setting everywhere** (the 25 places above). Pass one `TrainingWeekStart` from the resolver
  through every call. Do not read the setting a second time inside any function, per "one resolver" in
  `AGENT_RULES.md`. L. Medium risk: off-by-one errors at Sunday boundaries, the week cache, and the "usual week"
  bands, which are rebuilt from Sunday-aligned weeks and shift slightly. Unit tests with a Sunday case go in
  StrandAnalytics. No migration and no analysis rebuild, because everything is computed on read. Android:
  the core change plus three Kotlin call sites, and both platforms need a photo round.
- **C. Only the week the screen shows and its arrows** (items 1, 3, 11-12, 17-24), keeping Monday for the
  "usual" bands (2, 4-10). M. Leaves a Sunday week compared against bands built from Monday weeks.

**Recommendation: B, as its own package after package 4.** The setting promises one week, the shared helper
already exists, and doing it in the core makes both platforms right at once; C would leave a mismatched
comparison on screen.

---

## 8. Should Momentum messages land in the inbox when the Momentum tile is not on Today?

**Today**
- With the tile on the board, the tile is the one place for Momentum: a stack of open messages
  (`StrandiOS/Forge/ForgeTodayWidgets.swift:1044-1110`; Android `ui/forge/ForgeMomentum.kt:141-195`). The card
  under the rings leaves Momentum out (`StrandiOS/Forge/ForgeTodayView.swift:1226-1229`).
- Without the tile, that card carries the first open message and a count of the rest waiting, with a link to
  the Momentum page (`ForgeTodayView.swift:1272-1293, 1360-1393`). The day timeline also carries the notable
  ones as notices (`:2190-2207`, `ForgeNotices.notices`). The Momentum page keeps every message.
- The inbox (`Strand/Screens/UpdatesInboxView.swift:83-124`; Android `ui/UpdatesInboxScreen.kt`) holds the
  yesterday check, open activity suggestions and `UpdateStore` items: What's New, readings, a new version,
  restorable cards and alerts (`Strand/Data/UpdateStore.swift:15-35`). Two Momentum topics already reach it as
  alerts: strap battery and illness (`Strand/System/AlertInbox.swift:6-20`, posted by `BatteryNotifier` and
  `IllnessNotifier`).
- The tile is on the default board (`ForgeTodayWidgets.swift:255`), so the question only arises for wearers
  who removed it.

**Options**
- **A. No.** Without the tile, the Today card plus the Momentum page is Momentum's place. No work.
- **B. Yes, every open message.** Add an `UpdateItem.Kind.momentum` (`UpdateStore.swift:15`); `alertKey`
  `momentum:<kind>:<day>`, expiring at the end of the day. Post when the tile is absent; remove when the message
  is ticked or snoozed (`MomentumDoneToday`, `MomentumResolver.snoozing`). Skip the one the Today card shows and
  the kinds `AlertInbox` already posts. The same in the Kotlin `UpdateStore.kt` and `ForgeMomentum.kt`. M.
  Risks: the bell lights up every day; done/snooze state must be kept in step in two places; and a new
  `Kind` raw value fails to decode in an older build after a downgrade.
- **C. Only urgent kinds not already alerted** (for example `restDayNeeded`, `planDeviation`, a weekly goal at
  risk), with the same mechanics as B. S–M. Needs a judgement on which kinds count as urgent.

No migration, no analysis.

**Recommendation: A.** The owner set "every message has one place" on 2026-12-07, and without the tile the
Today card already is that place and points to the rest; the inbox would show the same message twice.

---

## Found on the way (not decisions, worth a ticket)

- Android Lab Book CSV import still reads dotted dates month-first (brief 1). It is Kotlin logic that belongs
  in the core under the core-only rule.
- Android Cardio takes no week start at all. Strength's `firstWeekday` reaches only the overview and the grid
  (brief 7).
- `docs/LIFT_LOG_PROGRAM_IMPORT.md` does not say how ranges are read, or that a named primary replaces stored
  secondaries (briefs 2 and 4).
- A typed average HR is recognised by inference, not stored as a fact (`DailyAnalysis.swift:4667`, brief 6).
