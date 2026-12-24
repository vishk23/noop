# Package 4 (13.1): Android to the iOS state — plan

> **Written against `origin/main` at `e808f5b1b` (2026-12-08 14:41 UTC), not against the owner's tree.** The
> 13.1 working branch named in `STATE.md` (`feature/ui-night-polish`, worktree `.claude/worktrees/data-sources`)
> is not on `origin`, and the owner has many local, unpushed changes on their Mac. Before any step below is
> started, re-run the two checks in section 1 on that tree and re-check every "done on origin/main" verdict and
> every file/line reference: a step may already be done there, or the code it names may have moved.
>
> Nothing under `android/`, `Strand*/` or `Packages/` was edited for this plan. Every item is display only:
> `Analysis migration required: no` throughout; no `AnalysisRecipe` bump.

## 0. Headline

Most of package 4 already landed on `origin/main` on 2026-12-06/07, in commits that did not always close their
follow-up by sha. What is really left:

| Item from the package 4 brief | State on origin/main | Left |
|---|---|---|
| Journal head | Superseded. The journal redesign (`48151bdc3`, merged `8e2b66c82`, `4e25bf080`) replaced the Forge head on **both** platforms; Android's `JournalBook.kt` is the 1:1 counterpart of `Strand/Screens/Journal/**` and reads the core (`journal.*`). | Close follow-up `ae0c13e925`; delete the dead head on both sides (section 4, A5). |
| Health Connect disconnect | Done (`774d2eac3`, closes `305b9254e6`). | Photo check only. |
| You page ring and runtime | Done (`72c27a4f8`, closes `e5a679de62`). | The rest of the You page: "ground facts" row and small-tile subtitles (A3). |
| Trends summary through the core | Core + JNI done (`f09cd9e77`, `trends.changeSummary`). | Android card lacks the line under the headline, the "Other measures" card, heart badges from the core rows, basis lines and the Wear calendar (C3, A1). Follow-ups `98482df5dc`, `f09cd9e77a` open. |
| Goals series tiles, week columns, period detail | Mostly done (`b51fb4e04`). | Projection, ramp card, `todayClosed`, sport kind and minutes in the columns, per-day readings with the target line (the follow-up `b51fb4e04f`), plus counted-item corrections, pending "same session?" pairs, chain card and settings card (C1, C2, A2). |
| Yesterday sheet | Done (`b51fb4e04`: `ForgeYesterdayCheck.kt`, hosted in `ForgeRoot`, inbox row). | Debug route + photo check. |
| Today caption | Done in Kotlin (`b51fb4e04`, "Latest sleep"), but the staleness rule is a Kotlin twin (`isCarryStale`, `CARRY_FRESHNESS_DAYS = 2`). | Read it from the core (C4, A4). |
| Today glass | Not done. Android's hero is `ForgeCard(glass = true)` at fixed opacity; iOS's `ForgeHeroChamber` follows Card transparency with a light/dark chamber. `organicHeroChamber*` tokens exist on Android but are unused. | A4. |
| Route extra and `Tools/parity_shots.sh` | Done (`6a034f7bd`). | Routes for the package 4 pages (T1), then the comparison round (C2 checkpoint). |

## 1. Parity gate output (2026-12-08, origin/main `e808f5b1b`)

### `python3 Tools/check_platform_parity.py --debt` (since `v13.0.0-dx`)

10 open follow-ups:

| Follow-up sha | Text | Verdict on origin/main |
|---|---|---|
| `ae0c13e925` | journal head composables use CoreMath.journalProgress | **Obsolete**: the head was replaced by the journal redesign on both platforms; `ForgeJournalHead.kt` and iOS `JournalForgeParts.swift` are now dead code (no caller). Close + delete. |
| `98482df5dc` | Trends summary names the same lead measure in its headline and the line under it (core summary) | **Half done**: the headline reads the core lead (`leadIndex`); the line under it (the lead's "meaning") is not on Android. Closes with A1. |
| `f09cd9e77a` | Trends card shows the per-measure cards and the line under the headline (needs strings) | **Open**. A1. |
| `b51fb4e04f` | goal period page still lacks session minutes and sport kind, per-day readings with the target line, the projection, the next-step ramp card and todayClosed; each needs a core op first | **Open**. C1 + A2. |
| `f1199459a6` | port this round (core APIs StrapBatteryStatus, VitalReadout, SleepNeedGap, SleepDebtHistory, BedtimeRegularity, CompareReading, DataBasis, WearCalendar, DataExits) to the Forge screens | **Partly done**: VitalReadout (`c7ef24770`, `forge.usualBand`) and SleepNeedGap (`fd676acd8`, `forge.needGap`). DataBasis and WearCalendar are in A1 here; the other five are section 6 (package 4b). Keep open until all are in. |
| `222bf80952` | NoopLimitationsScreen and ForgeSettingsLimitations get the MG column and the same blood oxygen, ECG and respiratory rows | **Done for the Forge page** by `3a90f53b3`, whose closing line carried text instead of a sha (`Android-closes: NoopLimitationsScreen ...`), so the tool cannot see it. The classic `NoopLimitationsScreen.kt` still has one combined "5.0/MG" column (A8). |
| `9e0537ee8e` | read these through NoopCoreJNI in package 4 | **Done** by `b247eb1e8` (`forge.pulseLevels`, `forge.daySummary`, `forge.detailTrend`). Close. |
| `b963a4c0c4` | port sleep lanes and week strip, Your day card, morning sheet, metric detail band and mean, vital verdict word, log sheet, need chip in package 4 | **Done** by `b247eb1e8`, `fd676acd8`, `fc061cbeb`, `c7ef24770`; the morning sheet was later folded into the journal's (`4e25bf080`). Close. |
| `b247eb1e89` | the vital verdict chip needs the "Against your usual" section and a core usual-band call | **Done** by `c7ef24770` (`forge.usualBand`, `ForgeVitalBands.kt`). Close. |
| `591bf01848` | Momentum stack, goal rings and the tile kit on the Android Today board | **Done** by `c4687f504` (`ForgeTileKit.kt`, `ForgeMomentum.kt`, goal rings). Compiled, not photographed. Close after the photo round. |

`--debt --since origin/main`: no follow-ups in `origin/main..HEAD` (this clone has no local commits).
`--check-map`: passes.

### `python3 Tools/check_platform_parity.py --unmapped`

132 iOS screen files are in no group. The ones that matter for package 4, and the group they belong in:

| Unmapped iOS file | Belongs to | Android side that exists today |
|---|---|---|
| `Strand/Screens/Journal/JournalBookModel.swift`, `JournalDayCard.swift`, `JournalEffectsSection.swift`, `JournalMorningSheet.swift`, `JournalSheets.swift` | `journal` (its iOS glob `Strand/Screens/Journal*.swift` does not cross into the `Journal/` folder) | `JournalBook.kt`, `JournalBookSheets.kt` (already matched by `Journal*.kt`), `forge/ForgeMorningSheet.kt` |
| `StrandiOS/Forge/ForgeMorningSheet.swift` | `journal` | `forge/ForgeMorningSheet.kt` |
| `StrandiOS/Forge/ForgeTileKit.swift`, `StrandiOS/Forge/ForgeGoalRows.swift` | `today` | `forge/ForgeTileKit.kt` (goal rings live in `forge/ForgeGoals.kt`) |
| `StrandiOS/Forge/ForgeSleepHead.swift`, `ForgeStageLanes.swift`, `ForgeSleepDebtView.swift`, `ForgeSleepPeriodsView.swift`, `ForgeBedtimeRegularityCard.swift` | `sleep` | `forge/ForgeSleepHead.kt` (already matched), `forge/ForgeStageLanes.kt` |
| `StrandiOS/Forge/ForgeVitalBands.swift`, `ForgeVitalsReadout.swift` | `health` | `forge/ForgeVitalBands.kt` |
| `StrandiOS/Forge/ForgeWearCalendar.swift` | `trends` | `forge/ForgeTrends.kt` (already matched); add `forge/ForgeChangeSummary.kt` |
| `Strand/Screens/YesterdayCheckSheetHost.swift` | `training` (or a new `yesterday` group) | `forge/ForgeYesterdayCheck.kt` |
| `Strand/Screens/UpdatesInboxView.swift` | new `inbox` group | `ui/UpdatesInboxScreen.kt` |
| `Strand/Screens/BatteryDetailView.swift`, `Strand/Screens/StrapBatteryStatusReader.swift` | `you` | `forge/ForgeStrapBattery.kt` |
| `Strand/Screens/NoopLimitationsView.swift` | `settings` | `ui/NoopLimitationsScreen.kt`, `forge/ForgeSettingsLimitations.kt` |
| `Strand/Screens/YourDataView.swift`, `CompareView.swift` | `settings` / new `compare` | Your data: **missing** on Android; Compare: `ui/CompareScreen.kt` |

The rest of the 132 (Elevation*, Ecg*, Workout* loggers, Dashboard*, Liquid helpers, ...) are outside package 4;
they are listed by the tool and need a separate mapping pass.

## 2. Rules this plan keeps

- No Kotlin logic. Where Android computes something iOS also computes, the rule moves into `Packages/` (or into a
  file under `Strand/` that `Packages/NoopCoreJNI/Sources/NoopCore/Shared/` already links, as
  `PeriodGoalTracker.swift` and `CarriedRecovery.swift` are) and reaches Android through `NoopCoreJNI`. Kotlin
  keeps words (string resources), formatting of a figure the core gives, and layout.
- A core change changes both platforms: every new core rule is also read by iOS in the same commit, with a
  `swift test`.
- Each commit that touches a mapped iOS screen also touches its Android side, or carries `Android:` /
  `Android-follow-up:`; each commit that finishes a follow-up carries `Android-closes: <sha>` (a sha, not text).
- Strings in all nine languages (`Tools/translations/*.json`, `values-*/strings.xml`), checked by
  `python3 Tools/i18n_audit.py --ci origin/main`.

## 3. Inventory per gap, with core and JNI needs

### 3.1 Journal head (follow-up `ae0c13e925`)

- **iOS today**: `Strand/Screens/Journal/JournalDayCard.swift` (day pills Today/Yesterday/weekday, hint lines,
  "How was your day?" day check, sets row, one card per group, "Mostly the same", actions incl. "Rest: no",
  footer), `JournalSheets.swift` (entry editor with last eight weeks and "What it went with", catalogue, own
  entry with the coach assistant, tidy-up, entry picker, set editor), `JournalEffectsSection.swift`,
  `JournalMorningSheet.swift` (night span + sleep rating on top, `4e25bf080`), `JournalBookModel.swift`.
- **Android today**: `ui/JournalBook.kt` (`DayPills`, `HintLines`, `DayCheck`, `ScaleRow`, `StackRow`,
  `RowsCard`, `Actions`, `JournalEffectsSection`, `WeekCard`, `JournalMorningSheet`), `ui/JournalBookSheets.kt`;
  everything through `CoreJournal` (`journal.page`, `journal.hints`, `journal.week`, `journal.cards`,
  `journal.morningDue`, ...).
- **Dead on both sides**: `android/.../forge/ForgeJournalHead.kt` (496 lines; no function in it has a caller)
  and `Strand/Screens/JournalForgeParts.swift` (201 lines; `JournalGroupIcon`, `JournalDayRing`,
  `JournalWeekStrip`, `JournalAnswerButtons`, `JournalUndoToast` have no caller). With them the only users of
  `math.journalProgress` (`CoreMath.swift` / `CoreMath.kt`) and of `StrandCore.JournalDayProgress` go.
- **Missing on Android**: nothing found by inventory; confirm in the photo round (`journal`, `journal-morning`
  routes, T1).
- **Core first?** No. Optional clean-up: drop `math.journalProgress`, `CoreMath.journalProgress`,
  `JournalDayProgress` and their two test files, and the 15 `journal_head_*` strings, if the owner agrees that
  the streak/"same as the day before" head is not coming back.
- **JNI**: none new. `math.journalProgress` exists and becomes unused.

### 3.2 Health Connect disconnect

- **iOS**: `Strand/Screens/AppleHealthView.swift`: "Disconnect Apple Health" (destructive, confirm alert), the
  "To fully disconnect, use Settings › Health › ..." note.
- **Android**: `ui/DataSourcesScreen.kt` (`forge_hc_disconnect`, confirm dialog, `vm.disconnectHealthConnect()`
  revokes permissions, partial-revoke notice), `ui/AppViewModel.kt`. Done in `774d2eac3`.
- **Missing**: nothing. The C1 decimal-mark and German zip fixes on the iOS Apple Health page have no Android
  counterpart text (`98482df5d` says so).
- **Core / JNI**: none.

### 3.3 You page ring and runtime, and the rest of the You page

- **iOS** `StrandiOS/Forge/ForgeYouView.swift`:
  - head: avatar 64 + "Your profile" (opens profile), `ForgeYouStrapRuntime` ("~9 days left",
    `StrapBatteryCopy.runtimeBadge`, hidden while charging/untrusted), `DashboardBatteryButton` on glass (opens
    battery page);
  - `ForgeYouGroundFacts`: **Sleep need** (`WindDownNudge.sleepNeedMinutes`, source "learned"/"starting value")
    and **Bedtime** (`ForgeToday.plannedBedtime`, source "from your wake time"/"starting value", "Not set yet";
    tap opens Alarms);
  - two tall tiles Journal, My goals; grid of 8 small tiles (What works, Momentum, Achievements, Explore, Health
    records, Body, Breathe, Compare), **each small tile with a grey subtitle**; illustrations by name with SF
    symbol fallback (owner delivers the ten pictures);
  - Settings row.
- **Android** `forge/ForgeYou.kt`: head with avatar, `YouStrapRuntime` and `TodayHeaderBattery` (done,
  `72c27a4f8`), tall tiles, grid, Settings row.
- **Missing on Android**: the ground facts row (both facts, their source words, the Alarms link); subtitles on
  the eight small tiles (`subRes = null` today; iOS strings "What goes with your scores", "What is next", "Badges
  and records", "Your lab values", "Weight and measurements", "Paced breathing", "Every measure", "Measures side
  by side" exist in the iOS catalogue and the translation JSONs).
- **Core first?** Yes for the bedtime: iOS `ForgeToday.bedtime(now:wakeMinutes:sleepNeedMinutes:)` lives in
  `Strand/Forge/ForgeToday.swift` (app side, not linked into the core), Android has its own arithmetic in
  `alarm/WindDownStore.kt` and `forge/ForgeSleepNewDesign.kt:695`. Move the rule into StrandCore (C4).
  The sleep need and the two "learned/set" flags are stored preferences (`WindDownStore` on Android): reading
  them is not logic.
- **Kotlin twin noted, not in scope**: the runtime estimate uses `analytics/BatteryEstimator.kt`, a Kotlin twin
  of `StrandAnalytics.BatteryEstimator`, guarded by `CoreParityTest`. Moving it to a JNI op is package 4b
  (section 6, with `StrapBatteryStatus`).
- **JNI**: `today.plannedBedtime` (new, C4).

### 3.4 Trends summary through the core

- **iOS** `StrandiOS/Forge/ForgeTrendsView.swift` (+ `Strand/Screens/TrendsChangeSummary.swift`,
  `TrendsView.swift`, `TrendsWeekByDay.swift`, `ForgeWearCalendar.swift`), in order:
  1. header with the range sentence; range picker W, M, 3M, 6M, 1Y, All;
  2. **overview card**: "Compared with the N days before", headline + detail from `TrendsChangeSummary.headline`,
     **the lead's meaning line** (`TrendsChangeSummary.lead(rows).meaning`), better/worse/steady tally bar,
     card washed in Charge or Effort by the majority;
  3. score card (Charge/Effort/Rest tabs, range average, change badge, "More about X" link, data-basis line);
  4. **Heart**: HRV and resting HR tiles, badge = the core row's move (`moveBadge`, "Steady" or "↑ n %" toned
     by verdict) or the empty basis phrase; one basis line under both ("Both: ...", or per measure);
  5. **Other measures**: every core row except recovery/strain/hrv/rhr; moved ones as rows (icon, title,
     "before → now", basis line from the recent span's reading count, "↑/↓ n %" chip toned by verdict, opens the
     measure); steady ones in one line "Holding steady: a, b and c";
  6. Week by week (arrows bounded at the first week held, digest, goals review block, week by day, Share recap);
  7. **Calendar**: picker Charge / Worn; Charge heat calendar with legend; **Wear calendar** from
     `WearCalendar.days` + `WearCalendar.tally`;
  8. More: Training history, Export trends report (sheet).
- **Android** `forge/ForgeTrends.kt`: header, range bar (with a Kotlin reading count), `ChangeSummaryCard`
  (headline + detail from `CoreTrendsChange`, tally), score tabs (`RangeCard`), Heart tiles, `WeekReview`,
  Training history row, `YearCalendarCard` (Charge only), export card.
- **Missing on Android**: the meaning line and the wash (2); the whole "Other measures" card (5); heart badges
  from the core rows; today the tiles compute their own change with the Kotlin `TrendStats.of` (4); every
  data-basis line (3, 4, 5); the Worn calendar view and its tally (7); the goals review block and week-by-day
  under the week (6, outside the follow-ups but on the same page); section order (iOS puts the calendar before
  More).
- **Core first?** Yes:
  - per-row basis: the JNI row has `split` but not the recent reading count. Add `recentReadings` (=
    `values.count - split`) and the encoded `DataBasis` phrase to `trends.changeSummary` rows;
  - chart basis: `DataBasis.count(dayKeys:today:windowDays:firstWeekday:)` for the score and heart charts.
    New op `trends.dataBasis` (or fold it into `trends.changeSummary` as `basisByKey` for the shown window);
  - wear calendar: new op `trends.wearCalendar` (`WearCalendar.days(from:through:metrics:workoutDays:)` over
    the stored daily rows and workout start days the core can read itself, plus `WearCalendar.tally`);
  - the wording of a basis (`Strand/Screens/DataBasisWording.swift`) and of the meanings (in
    `TrendsChangeSummary.meaning`) is words: Android string resources, keyed by the phrase kind / by
    (key, verdict, direction). About 20 meaning strings + 6 basis strings + section titles, nine languages.
- **Not in scope, noted**: the week digest on Android is the Kotlin twin `analytics/WeeklyDigest.kt`
  (`WeeklyDigestEngine`, under `CoreParityTest`); the widening of an empty range (`resolveWindow`) is a Kotlin
  copy of `HostedTrendData.resolve`. Both are candidates for a later core move.
- **JNI**: `trends.changeSummary` (exists; extend rows), `trends.dataBasis` (new), `trends.wearCalendar` (new).

### 3.5 Goals: series tiles, week columns, period detail

- **iOS** `Strand/Screens/Goals/PeriodGoalDetailView.swift` (961 lines) with `GoalSeriesTiles.swift`,
  `GoalWeekColumns.swift`, `GoalPresentation.swift` (`dayDots`), snapshot from `Strand/AI/PeriodGoalTracker.swift`
  (`PeriodGoalSnapshot`, linked into the core):
  - Forge stage: head with state, week columns (one block per workout sized by **minutes**, coloured by **sport
    kind**, sorted by `startTs`; for a days goal with readings, **per-day readings against the threshold line**
    (`dayReadings`, default threshold 7 h / 8 000 steps); otherwise amounts), stage tiles: "Target by today",
    "Target", **"Projected" (`result.projected`, only with more than one day left and not achieved/out of
    reach/protected/no data)**, "Best of N weeks/months";
  - **pending pairs block**: cross-source sessions in the period waiting for "Same session?" with "Keep
    separate" / "Same session" (`repo.decideTrainingSessionPair`);
  - **ramp card** "Next step": "Your long-term plan suggests X this week instead of Y", "Take X"
    (`setTarget` + `markRampAnswered`), "Stay at Y" (`markRampAnswered`);
  - plan card: "Plan to the end of the week/month", "Suggested: ..." or "Every day left counts: ..." (counts open
    planned days from today, **from tomorrow once `todayClosed`**), rest days left, "That is X per planned day";
  - history card with the series head and its rule, series tiles (last eleven + running);
  - counted card (folded): counted / not counted, source chip, "Corrected by you" mark, **menu: Doesn't count /
    Counts / Let NOOP decide** (`GoalCountingCorrections.set`);
  - **chain card**: link to a long-term goal or "No long-term goal" (sets `parentGoalId`), opens the journey;
  - **settings card**: target value with "Save new target" ("Applies from this week on; earlier ones keep their
    target."), **advanced rest days for this goal** with "Use my usual rest days", Resume/Pause (with reasons),
    End goal, Delete goal (confirm).
- **Android** `forge/ForgeGoalPeriodViews.kt` + `forge/ForgeGoals.kt` (`PeriodGoalPage`): `PeriodStageCard`,
  `GoalWeekColumns` (built by Kotlin `buildWeekColumns`/`dayState`, fixed `DEFAULT_SESSION_MINUTES`, sport
  icon guessed from the title, workout check `metric == "workouts"`), `PeriodFiguresCard`, `PeriodPlanCard`,
  `PeriodHistoryCard` + `GoalSeriesTiles`, `PeriodCountedCard` (no correction menu), target stepper (saves on
  every tap), Pause/Resume/End/Delete.
- **Missing on Android**: projection tile; ramp card; `todayClosed` in the plan count; minutes, sport kind and
  start order of workout blocks; the threshold-line columns for days goals; pending pairs block; correction
  menu; chain card; draft target + save; rest-day override; the iOS `isWorkoutBased` set (Android checks only
  `"workouts"`).
- **Logic in Kotlin today that must move**: `dayState` (twin of `PeriodGoalSnapshot.dayDots`' state rule in
  `GoalPresentation.swift`), the default thresholds and the workout-metric test in `buildWeekColumns`.
- **Core first?** Yes. All of `PeriodGoalSnapshot` is already in the core; what is missing is its encoding and
  three write actions:
  - extend `CoreGoals.Period` (`Packages/NoopCoreJNI/Sources/NoopCore/CoreGoals.swift`, `period(_:)`) with
    `projected`, `todayClosed`, `rampSuggestion`, `dayReadings`, `thresholdLine` (goal threshold or the
    tracker default), `isWorkoutBased`, `dayStates` (the state rule moved from `GoalPresentation.dayDots` into a
    pure function on `PeriodGoalSnapshot` in `PeriodGoalTracker.swift`, which iOS's `dayDots` then calls), and
    on `Contribution` the `source` (sport kind), `minutes` and `startTs`;
  - `pendingPairs` for the period (the ambiguous cross-source groups between the period's first and last day,
    the same reader iOS's `loadPendingPairs` uses), answered with the existing `training.decidePair`;
  - `goals.changePeriod` gains actions `rampAnswered` (optionally with `target`), `link` (`parentGoalId` or
    null) and `restWeekdays` (array, or null for "use my usual");
  - new op `goals.correctCount` (`goalId`, `workoutKey`, `counts: true|false|null`) over
    `GoalCountingCorrections` (already part of `CoreGoalState`'s context).
- **JNI**: `goals.snapshot` (exists; extend), `goals.changePeriod` (exists; three actions), `goals.correctCount`
  (new), `training.decidePair` (exists), `goals.longTermPage`/`goals.journey` (exist; chain card).

### 3.6 Yesterday sheet

- **iOS** `Strand/Screens/YesterdayCheckSheetHost.swift`: sheet sized to the card, Done button, opens once
  while a session waits for its rating (`trainingGuidance.askRating`), kept open after the effort answer; inbox
  row opens the same sheet.
- **Android** `forge/ForgeYesterdayCheck.kt`: `ForgeYesterdayCheckHost` (in `ForgeRoot`), sheet with Done,
  `ForgeYesterdayCheckContent` (rating through `CoreTrainingSession.rate`, soreness through
  `CoreTrainingFlagship.answerSoreness`), `ForgeYesterdayCheckInboxSection` in `UpdatesInboxScreen.kt`. Done.
- **Missing**: nothing found; a `yesterday` debug route on both platforms so the photo round can open it (T1).
- **Core / JNI**: none new.

### 3.7 Today caption and glass

- **iOS** `StrandiOS/Forge/ForgeTodayView.swift`:
  - `dayAnswer`: "<Recovery> · <carried caption>" under the rings only while Charge is carried; the caption is
    `CarriedRecovery.caption(priorDayKey:todayKey:)` ("Last night · 6 Dec" or "Latest sleep · 3 Dec" past
    `CarriedRecovery.freshnessDays = 2`); while carried, the effort target and advice range are withheld
    (`carriedCaption == nil` guards at the advice and effort lines);
  - `ForgeHeroChamber`: light appearance = raised surface at `max(0.72, opacity)` with a white top-edge
    gradient stroke and two warm shadows; dark = `organicHeroChamber` at `0.78 + 0.22·opacity` with a
    `organicHeroChamberLift` glass layer below full opacity; the whole chamber fades out below a third of the
    Card transparency setting (`presence`); Reduce Transparency forces it solid;
  - `pinnedBar`: card colour at 0.88 behind `liquidGlass` in a capsule.
- **Android** `forge/ForgeToday.kt`: caption via `scores.chargeCarriedDay` and Kotlin `isCarryStale`
  (`ui/TodayScoring.kt`, `CARRY_FRESHNESS_DAYS = 2L`); `Hero` = `ForgeCard(glass = true)`, i.e. fixed opacity 1,
  `heroFill` with alpha ≥ 0.92, `heroBorder`; pinned bar `surface` at 0.98.
- **Missing**: the hero chamber's dependence on Card transparency, its light stroke/shadows and dark chamber
  (tokens exist, unused); the pinned bar's translucency; check that the advice/effort target is withheld while
  carried, as on iOS.
- **Core first?** For the caption, yes: the staleness rule is a Kotlin twin. Expose `CarriedRecovery`
  (already linked into the core via `Shared/CarriedRecovery.swift`) as `today.carry` returning
  `{stale: Bool, priorDay}`; the words stay Android strings. The glass is pure UI.
- **JNI**: `today.carry` (new, C4).

## 4. Work in order (core and JNI first)

Sizes: S = under half a day, M = about a day, L = two days or more. Every step: `Analysis migration required: no`.

### Round 1: core and JNI (Opus; `swift test` in the touched package, `swift build` in `Packages/NoopCoreJNI`)

| Step | What | Files (expected) | Size |
|---|---|---|---|
| **C1** | Goal snapshot encoding: `projected`, `todayClosed`, `rampSuggestion`, `dayReadings`, `thresholdLine`, `isWorkoutBased`, `dayStates`; contribution `source`, `minutes`, `startTs`. Move the day-state rule out of `GoalPresentation.dayDots` into `PeriodGoalSnapshot` (pure), iOS `dayDots` reads it. Tests in `NoopCoreTests` (encoding) and for the day-state rule. | `Strand/AI/PeriodGoalTracker.swift`, `Strand/Screens/Goals/GoalPresentation.swift`, `Packages/NoopCoreJNI/Sources/NoopCore/CoreGoals.swift`, tests | M |
| **C2** | Goal writes and pairs: `goals.changePeriod` actions `rampAnswered`, `link`, `restWeekdays`; new `goals.correctCount`; `pendingPairs` on the period. Tests for each action against a temporary store. | `CoreGoals.swift`, `CoreCall.swift`, `CoreGoalState.swift` (if the context needs the session reader), tests | M |
| **C3** | Trends: `trends.changeSummary` rows gain `recentReadings` + encoded `DataBasis`; new `trends.dataBasis` (window basis per shown series) and `trends.wearCalendar` (days + tally). iOS `ForgeTrendsView` keeps reading `WearCalendar`/`DataBasis` directly, so no iOS change beyond what the tests need. | `CoreTrendsChange.swift`, new `CoreTrendsCalendar.swift` (or inside `CoreTrendsChange.swift`), `CoreCall.swift`, tests | M |
| **C4** | Today/You: `today.carry` over `CarriedRecovery`; move `ForgeToday.bedtime` into StrandCore (e.g. `PlannedBedtime.bedtime(now:wakeMinutesByWeekday:sleepNeedMinutes:)`), iOS `ForgeToday.plannedBedtime` calls it; new `today.plannedBedtime`. | `Strand/Forge/ForgeToday.swift`, `Packages/StrandCore/Sources/StrandCore/` (new file), `CoreTodayStatus.swift` or new `CoreToday.swift`, `CoreCall.swift`, tests | S |
| **C5** (owner's call) | Journal head clean-up in the core: remove `math.journalProgress`, `JournalDayProgress` and their tests, once A5 has removed the last callers. | `CoreMath.swift`, `StrandCore/JournalDayProgress.swift`, two test files | S |

Checkpoint after round 1: `swift test` in StrandCore, StrandAnalytics and NoopCoreJNI; `swift build` in
`Packages/NoopCoreJNI`; `cd Tools && python3 -m unittest discover -p 'test_*.py'`. No Xcode build yet: the iOS
side of C1/C4 is a call-site change, compiled in the round 2 checkpoint.

### Round 2: Kotlin wrappers and Android UI (Opus for A2, Sonnet is enough for A3, A5, A8, T1, T2)

| Step | What | Files (expected) | Size |
|---|---|---|---|
| **K1** | Kotlin wrappers: `CoreGoals.Period`/`Contribution` new fields + `pendingPairs`, `CoreGoals.changePeriodGoal` actions, `CoreGoals.correctCount`; `CoreTrendsChange.Row` new fields, `CoreTrendsChange.dataBasis`, `CoreTrendsChange.wearCalendar` (or `CoreTrendsCalendar`); `CoreTodayStatus.carry`, `plannedBedtime`. Parse tests on fixed JSON. | `android/.../core/CoreGoals.kt`, `CoreTrendsChange.kt`, `CoreTodayStatus.kt` (+ tests) | S |
| **A1** | Trends page to the iOS layout: meaning line + wash on the summary card; "Other measures" card with rows, chips and "Holding steady"; heart badges from the core rows (retire `TrendStats.of` for them); basis lines; Charge/Worn calendar picker with the Wear calendar and tally; section order as iOS. Strings in nine languages from the iOS catalogue. Closes `98482df5dc`, `f09cd9e77a`. | `forge/ForgeTrends.kt`, `forge/ForgeChangeSummary.kt` (Today widget reads the same rows), `res/values*/strings.xml` | L |
| **A2** | Goal period page: projection tile; ramp card; plan card with `todayClosed`; week columns from core `dayStates`, minutes, sport kind, start order, threshold line (retire Kotlin `dayState`, default thresholds, `metric == "workouts"`); pending pairs block; correction menu; chain card; draft target + "Save new target"; rest-day override. Closes `b51fb4e04f`. | `forge/ForgeGoalPeriodViews.kt`, `forge/ForgeGoals.kt`, strings | L |
| **A3** | You page: ground facts row (sleep need + source, bedtime from `today.plannedBedtime` + source, opens Alarms); subtitles on the eight small tiles. | `forge/ForgeYou.kt`, strings | S |
| **A4** | Today: caption from `today.carry` (retire `isCarryStale` for it, keep its other readers until each moves); hero chamber as iOS (`organicHeroChamber*`, transparency, light stroke and shadows); pinned bar translucency; check the advice/effort target is withheld while carried. | `forge/ForgeToday.kt`, `forge/ForgeComponents.kt` (a chamber variant of `ForgeCard`), `ui/TodayScoring.kt` | M |
| **A5** | Delete the dead journal head: `forge/ForgeJournalHead.kt`, iOS `Strand/Screens/JournalForgeParts.swift`, the `journal_head_*` strings and their catalogue entries. Then C5 if the owner agrees. Closes `ae0c13e925`. | as named | S |
| **A8** | Classic `ui/NoopLimitationsScreen.kt`: separate 5.0 and MG columns as `ForgeSettingsLimitations.kt`, or point `Destination.NoopLimitations` at the Forge page. Closes `222bf80952`. | `ui/NoopLimitationsScreen.kt` or `ui/AppRoot.kt` | S |
| **T1** | Debug routes on both platforms for the comparison: `you`, `journal`, `journal-morning`, `log` (iOS has the last three; Android lacks them), `yesterday`, `goal` (first open period goal). Add them to `Tools/parity_shots.sh` `DEFAULT_ROUTES` and `Tools/test_parity_shots.py`. | `forge/ForgeDemoStart.kt`, `StrandiOS/App/RootTabView.swift`, `Tools/parity_shots.sh` | S |
| **T2** | `docs/fork/android/screen-map.json`: add the globs of section 1 (journal `Strand/Screens/Journal/**` + `StrandiOS/Forge/ForgeMorningSheet.swift` ↔ `forge/ForgeMorningSheet.kt`; today `ForgeTileKit.swift`, `ForgeGoalRows.swift` ↔ `ForgeTileKit.kt`; sleep five files ↔ `ForgeStageLanes.kt`; health two files ↔ `ForgeVitalBands.kt`; trends `ForgeWearCalendar.swift` ↔ `ForgeChangeSummary.kt`; training `YesterdayCheckSheetHost.swift` ↔ `ForgeYesterdayCheck.kt`; new `inbox` group; you `BatteryDetailView.swift`, `StrapBatteryStatusReader.swift`; settings `NoopLimitationsView.swift` ↔ `NoopLimitationsScreen.kt`). Every glob must match a tracked file (`Tools/test_check_platform_parity.py`). | `docs/fork/android/screen-map.json` | S |
| **T3** | Bookkeeping: one commit (may be the T2 commit) with `Android-closes: 9e0537ee8e`, `Android-closes: b963a4c0c4`, `Android-closes: b247eb1e89`, `Android-closes: 591bf01848` (after the photo round confirms the tile kit), each with a line saying which commit did the work. | commit message only | S |

Checkpoint after round 2 (one named checkpoint, in the background, never with Xcode at the same time):
`./gradlew compileFullDebugKotlin`, the touched unit tests (`testFullDebugUnitTest --tests "com.noop.core.*"`,
`"com.noop.ui.forge.*"`), `./gradlew --stop`; then one macOS + one iOS simulator build for the C1/C4/A5/T1
call sites; `python3 Tools/i18n_audit.py --ci origin/main`; the `Tools/` Python tests;
`python3 Tools/check_platform_parity.py --debt --strict` (only `f1199459a6` may remain, see section 6).

### Round 3: comparison round (package C2)

`Tools/parity_shots.sh --appearance both` over `tab:today tab:trends route:you route:journal
route:journal-morning route:goals route:goal route:yesterday route:datasources` plus the defaults; one
difference list, fixed in one pass, one APK, one more round (AGENT_RULES "Photo rounds"). The Android visuals of
`c4687f504` (tile kit, Momentum stack, goal rings) are compiled but were never photographed: include them.

### Then

`Tools/local-tests.sh` once on the final tree (C3 package), push only on the owner's yes. App-target Swift is
reported as "compiled under Xcode <local>, not under the pinned Xcode".

## 5. JNI functions: needed vs existing

| Op | Exists? | Used for |
|---|---|---|
| `trends.changeSummary` | yes (`f09cd9e77`) | Trends summary, rows; **extend** with `recentReadings` and basis |
| `trends.dataBasis` | **no** | basis lines under the score and heart charts |
| `trends.wearCalendar` | **no** | Worn calendar view and tally |
| `goals.snapshot` | yes | period page; **extend** the `Period`/`Contribution` encoding (C1) and add `pendingPairs` (C2) |
| `goals.changePeriod` | yes (`setTarget`, `pause`, `resume`, `end`, `remove`) | **add** `rampAnswered`, `link`, `restWeekdays` |
| `goals.correctCount` | **no** | counted-item menu |
| `training.decidePair` | yes | pending pairs block |
| `goals.longTermPage`, `goals.journey` | yes | chain card targets |
| `today.carry` | **no** | Today caption staleness |
| `today.plannedBedtime` | **no** | You page bedtime fact (and later the Sleep page's wind-down line) |
| `math.journalProgress` | yes, unused after A5 | remove with C5 if agreed |
| `forge.usualBand`, `forge.needGap`, `forge.pulseLevels`, `forge.daySummary`, `forge.detailTrend`, `forge.rangeVerdict`, `forge.smoothStages` | yes | already read by Android (closures in T3) |
| `journal.*` (37 ops) | yes | Android journal (done) |

## 6. Open debt outside the package 4 brief (package 4b proposal)

`f1199459a6` stays open after package 4. What it still needs, each with a new JNI op over an existing core type:

| Core API | iOS screen | Android today | New op | Size |
|---|---|---|---|---|
| `StrapBatteryStatus` (StrandAnalytics) | battery page, strap settings, hub row (`StrapBatteryStatusReader.swift`, `BatteryDetailView.swift`) | `forge/ForgeStrapBattery.kt`, own reading; runtime from Kotlin `BatteryEstimator` | `forge.strapBattery` (+ `battery.estimate` to retire the Kotlin twin) | M |
| `SleepDebtHistory` | sleep debt page `ForgeSleepDebtView.swift` | `sleep.debt` ledger card only, no page | `sleep.debtHistory` | M |
| `BedtimeRegularity` | `ForgeBedtimeRegularityCard.swift` | missing | `sleep.bedtimeRegularity` | M |
| `CompareReading` | `CompareView.swift` (gaps not joined, shared days, day shift) | `ui/CompareScreen.kt` without these | `compare.reading` | M |
| `DataBasis` (rest of the app) | "how much data" lines on every measure page | missing | reuse `trends.dataBasis` | S |
| `DataExits` (StrandCore) | `YourDataView.swift` | **page missing** | `data.exits` | M |

These are not needed for the package 4 brief; the owner decides whether they join 13.1 or 13.2.

## 7. Open questions for the owner

1. Journal head: delete the dead Forge head on both platforms (A5) and the unused `JournalDayProgress` /
   `math.journalProgress` (C5)? The streak and "Same as the day before" exist nowhere else now.
2. Classic `NoopLimitationsScreen`: give it the MG column, or route it to the Forge page (A8)?
3. Package 4b (section 6): in 13.1 or later?
