# Bug hunt: StrandTraining and StrandCore (2026-12-08)

Read-only audit of `Packages/StrandTraining` and `Packages/StrandCore` (training load, volume, plans, schedules,
units, `AnalysisRecipe`). No Swift toolchain was available, so nothing was executed: "confirmed" means the failure
follows from the code path, with a concrete input traced by hand; "plausible" means the mechanism is in the code
but the outcome depends on data or a caller I could not run.

Left out on purpose (open owner decisions in `docs/fork/STATE.md`): rep/rest ranges stored as the lower bound,
per-implement dumbbell weight counted once, re-import clearing hand-set secondary muscles, Monday-fixed weeks in
the strength/cardio summaries. No overlap with `bughunt-StrandAnalytics.md` from the same day, and no prior
report on these symbols in `docs/fork/code-health/` or in the git log (the history is shallow: 141 commits).

Severity order: data effect and training safety first, then planner readouts, then hardening.

---

## 1. Assisted machine and band exercises in the bundled catalogue are logged as lifted load

- **Where:** `Packages/StrandTraining/Sources/StrandTraining/Resources/exercise-catalog.json` (for example
  `exdb:0017` "Assisted Pull-Up", `exdb:1431` "Assisted Standing Chin-Up", `exdb:0572` "Lever Assisted Chin-Up",
  `exdb:0009`/`0019`/`2364` assisted dips, `exdb:0970` "Band Assisted Pull-Up"). Of 29 catalogue titles that
  contain "assist", 12 are `weight_reps` and carry no `loadSemantics`. They then resolve through
  `TrainingModels.swift:68-75` (`ExerciseLoadSemantics.defaultValue`): `weight_reps` plus `machine` gives
  `.machineValue`, plus `band` gives `.totalExternalLoad`.
- **Status:** confirmed (catalogue data checked with a script; code path read).
- **Failure:** Assisted Pull-Up, 30 kg of assistance, 8 reps. The session snapshot reads `.machineValue`, so
  `NativeWorkoutEngine.summary` (`WorkoutEngine.swift:407-414`) and `BlockReport.make` (`BlockReport.swift:73-90`)
  count 240 kg of lifted volume. Their own exclusion (`semantics != .assistance`, covered by `WorkVolumeTests`)
  never applies, because the snapshot is not `.assistance`. The logger shows a plain weight column, progression
  treats more kilograms as progress (finding 2), and `WarmupPlanner` ramps the assistance (finding 3). The anatomy
  resolver maps the title onto the reviewed `assisted-pull-up` entry, which is `.assistedBodyweight`, but the
  definition keeps the catalogue's `weight_reps`. So muscles and mode disagree about the same exercise.
- **Reach through the plan builder (plausible, not run):** `PlanBuilder.rank` gives a reviewed `machine` main
  lift 4 points, the same as a reviewed `cable` lift, and breaks ties by title (`PlanBuilder.swift:230-233`).
  "Assisted Pull-Up" sorts before the starter "Lat Pulldown", so a plan built with no equipment filter (the
  default `equipment: []`) or with machines picks Assisted Pull-Up as the main vertical pull, with `.linear`
  (beginner) or `.doubleProgression` attached.
- **Fix:** in `Tools/build_exercise_catalog.py`, map assisted machine and band movements to
  `assisted_bodyweight` (or emit `loadSemantics: "assistance"`) and bump `BundledExerciseCatalog.contentVersion`
  so the definitions are seeded again. Stored workouts keep their snapshot, as designed. Optionally, let the
  reviewed anatomy's mode win over a provider's mode when the two disagree.
- **Analysis migration:** no. Volume and prescriptions are computed on read; the strength lane load is
  sRPE × minutes (`StrengthEffort`), which does not use volume.
- **Android:** yes. The same catalogue and `BlockReport` reach Android through `NoopCoreJNI` (`CorePlans.swift:282`).

## 2. Progression moves assistance the wrong way

- **Where:** `ProgressionEngine.swift:137-139` (deload), `:165-196` (linear, double progression, Greyskull),
  `:74-91` (`limited`, "never raises anything" means `min`). No branch looks at `.assistedBodyweight` or at
  `.assistance` semantics.
- **Status:** confirmed for any assisted exercise with a policy other than `.off`. The builder (finding 1) and any
  routine whose default is `.doubleProgression` (`TrainingStarterCatalog.routine`) set such a policy.
- **Failure:** an assisted pull-up at 40 kg of assistance under `.linear`. A successful session prescribes 42.5 kg
  (`successfulSession`), which is easier. Three failed sessions prescribe
  `min(40, snap(36, 2.5)) = 35` kg (`stalledDeload`), which is harder right after failing. The safety hold and
  the light week (`limited`) take `min(next, current)`, so a hold never lets assistance rise. "Held for safety"
  can therefore still mean "harder".
- **Fix:** pass the effective load semantics (or the effective mode) into `next`/`limited`/`accelerated`. For
  `.assistance`, invert the sign of the weight step, divide by `deloadFactor` on a deload, and use `max` in
  `limited`. Alternatively, leave assisted exercises out of weight progression and progress reps only, as for
  `.bodyweightReps`. The caller is `Strand/Data/StrengthDraftBuilder.swift:174` (it passes `definition.mode`).
- **Analysis migration:** no.
- **Android:** none today. Progression at session start is applied only in the iOS app layer
  (`StrengthDraftBuilder`); `NoopCoreJNI` does not call `TrainingProgressionEngine`. It will matter as soon as
  Android ports it.

## 3. Warm-up ramp for an assisted movement is harder than the work set

- **Where:** `WarmupPlanner.swift:9` accepts `.assistedBodyweight`; `:15-20` ramps 35 % → 80 % of the work
  "weight".
- **Status:** confirmed.
- **Failure:** mode `.assistedBodyweight`, first work set 40 kg of assistance, step 2.5, three warm-ups. The
  suggestions are 12.5, 22.5 and 30 kg of assistance. Each warm-up gives less help than the work set, so every
  warm-up is harder than the working set. The bundled assisted exercises of finding 1 are `weight_reps`, so they
  get the same ramp.
- **Fix:** return `[]` for `.assistedBodyweight` and for `.assistance` semantics. If an assisted ramp is wanted,
  it starts above the work set's assistance and descends towards it. The iOS caller
  (`NativeWorkoutSessionModel.addWarmup`) should pass the effective mode
  (`TrainingSetColumns.effectiveMode(mode, semantics:)`).
- **Analysis migration:** no.
- **Android:** none (iOS-only caller).

## 4. A lighter block week compounds its own reduction, and the week after it inherits it

- **Where:** `BlockPrescription.swift:47-54` (`prefilledWeight`), as composed by
  `Strand/Data/StrengthDraftBuilder.swift:80-107`. The prefill comes from the newest session holding the
  exercise, `weeksSince = state.week - sourceWeek`, and `loadFactor` is applied without knowing whether the
  source session already had it.
- **Status:** confirmed.
- **Failure:** a 6-week block, lighter final week, factor 0.9, the exercise trained three times a week:
  - Week 6, Monday: prefill from week 5 (100 kg) gives 90 kg. Lifted 90.
  - Wednesday: source is Monday (week 6, `weeksSince` 0), so 90 × 0.9 = 81 kg.
  - Friday: 72.9 kg.

  With `deloadEveryWeeks: 3` the following week then prefills from the reduced 72.9 kg. Under `.none` that week
  is not touched at all (`state.isDeload || .weeklyLoad` is false). Under `.weeklyLoad` it is 72.9 + 1 step,
  never back to 100 + step.
- **Fix:** give `prefilledWeight` the source session's own load factor (`sourceLoadFactor`) and apply
  `loadFactor / sourceLoadFactor`. Resolving the source week's state is already done in the caller (`sourceWeek`).
  A test: two sessions in one lighter week, and the week after it.
- **Analysis migration:** no.
- **Android:** none today (Android does not apply block prescriptions at session start); the core function is shared.

## 5. Two readouts of one session's volume disagree (unilateral sets, assistance)

- **Where:** `NativeTrainingProjection.swift:145-149` (`completedReps`) projects a unilateral set as
  `min(left, right)` and passes `weightKg` through whatever the load semantics. `HevySet.volumeLoadKg`
  (`WhoopStore/HevyModels.swift:216-219`) and `StrengthSession.summarize` (StrandAnalytics) then count
  `weight × reps`. `WorkoutEngine.swift:410-414` and `BlockReport.swift:81-84` count `left + right` ("both sides
  moved the load") and leave `.assistance` out.
- **Status:** confirmed.
- **Failure:** a split squat at 20 kg, left 10, right 10. The post-workout summary and the block report say
  400 kg; the strength history and weekly volume (through the projection) say 200 kg. In the other direction, an
  assisted pull-up with an `.assistance` snapshot (30 kg × 8) is 0 kg in the summary and 240 kg in the strength
  history.
- **Fix:** one volume rule in StrandTraining (for example `WorkVolume.kg(set:semantics:)`), used by `summary`,
  `BlockReport` and the projection. The projection should give the volume rule `left + right`; `e1RM` can keep
  the weaker side, so the projected set needs both values, or a projected volume field. Assistance should
  project with no weight, or the template type should carry the semantics.
- **Analysis migration:** no (volume is display and comparison only; nothing stored derives from it).
- **Android:** yes (weekly volume comes from the shared core, `eba6ef4f1`).

## 6. The race taper cuts race week to 35 % of peak, not 50 %

- **Where:** `RunWeekPlanner.swift:85-87` takes `base = lastWeekMinutes`; `LadderPlan.swift:305-313`
  (`plannedWeekMinutes`) chains each planned week into the next.
- **Status:** confirmed.
- **Failure:** peak week P. The second-to-last week is 0.70 P. Race week is computed from that taper week:
  0.50 × 0.70 P = 0.35 P, a 65 % cut. The header cites Bosquet et al. 2007 as a 41–60 % reduction with race
  week at 50 %, so the planned volume is outside its own stated range.
- **Fix:** apply both taper shares to the last pre-taper week, either by passing it in or by having
  `plannedWeekMinutes` remember it.
- **Analysis migration:** no (planner output, regenerated by `LadderPlanSync`).
- **Android:** yes (`LadderPlanSync` is in StrandCore).

## 7. One plan week can be sized as two different weeks

- **Where:** `LadderPlan.swift:113` (`weeksToRace(from:) = (race − day) / 7`) is called per DAY at `:347`,
  while `plannedWeekMinutes` (`:311`) evaluates it at the plan week's first day.
- **Status:** confirmed.
- **Failure:** a plan started on Monday 2026-01-05, race on Saturday 2026-03-07, run days Tue/Thu/Sun.
  - In the plan week from Monday 2026-02-23, Tue/Thu read `weeksToRace` 1 (taper, 70 % of last week).
  - Sunday 2026-03-01 reads 0: race phase, 50 %, hard sessions capped at one.
  - The long run on Sunday is therefore 30 % of a 50 % week, while Tuesday and Thursday come from a 70 % week.

  The entries of one week do not add up to any week the planner computed, and the phase label changes mid-week.
- **Fix:** compute `weeksToRace` from the plan week's start (`PlannedWeek.addDays(plan.startedOn, index * 7)`) in
  `raceEntries`, exactly as `plannedWeekMinutes` does, through one helper.
- **Analysis migration:** no.
- **Android:** yes.

## 8. A race plan's stored session minutes exceed the planner's minutes and caps

- **Where:** `LadderPlan.swift:317-331` (`step(_:minutes:)`). A threshold session is
  `10 + max(10, m − 20) + 10`; intervals are `10 + 3n + 2n + 5` with `n ≥ 3`. Both have a floor of 30 minutes,
  and `durationMin` is taken from the step's blocks (`chosen.minutes`), not from `RunWeekPlanner.Day.minutes`.
- **Status:** confirmed.
- **Failure:** a 120-minute week on three days. `RunWeekPlanner.week` gives the hard day 24 minutes; the
  `PlannedDay` stores 30. More generally, any hard session under 30 minutes is stored at 30, so:
  - the week's total exceeds what the 10 %/20 % growth guard allowed;
  - the "at least 80 % easy" rule is checked on numbers that are not the ones shown;
  - a hard day can exceed the 110 % single-session cap (`ceiling` in `RunWeekPlanner.week`).
- **Fix:** build the blocks to fit `m` (scale the warm-up and cool-down down, fewer repeats), or let
  `RunWeekPlanner` reserve at least 30 minutes for a hard day before it splits the rest, so the planner and the
  stored entry carry one number.
- **Analysis migration:** no.
- **Android:** yes.

## 9. The lighter week drags every following week down (plausible design flaw)

- **Where:** `RunWeekPlanner.swift:88-94` with the chaining in `LadderPlan.swift:305-313`.
- **Status:** plausible. The arithmetic is confirmed; whether it is intended is not documented.
- **Failure:** start at 120 minutes. The weeks run 120, 132, 145, then 116 (lighter), then 128 for the next week,
  which is lower than week 3. Net growth is 1.1² × 0.8 × 1.1 ≈ +6.5 % per four weeks, against the header's
  "grows by about 10 %" a week with a lighter fourth week.
- **Fix:** grow from the last full week, not from the lighter one: keep the pre-lighter value and base the week
  after on it.
- **Analysis migration:** no.
- **Android:** yes.

## 10. The leisure tier's steady session bypasses the 110 % cap

- **Where:** `LadderPlan.swift:283-290`. `capped(...)` runs first, then `chosen = LadderCatalog.steadySession`
  (36 minutes) replaces the capped step.
- **Status:** confirmed. The impact is small.
- **Failure:** a leisure plan in week 9 or later, with a longest recent run of 20 minutes (cap
  `max(20, 22) = 22`). The steady day is still planned at 36 minutes. The leisure ladder's step 0 is 30 minutes,
  which is also above the cap, so `capped` cannot go below it either.
- **Fix:** apply the cap after the steady-session substitution, keeping the capped easy step when the steady
  session does not fit. Document that the leisure ladder's floor is 30 minutes.
- **Analysis migration:** no.
- **Android:** yes.

## 11. The workout-history CSV import ignores pounds and distance units

- **Where:** `TrainingExchange.swift:89` matches only `weightkg`, `weightkgs` and `weight`; `:93` reads
  `distancem`/`distance` as metres; `:129-132` read no unit columns at all.
- **Status:**
  - FitNotes cases: confirmed against the header list.
  - Strong "Weight" in pounds: plausible (it depends on the export's settings).
- **Failure:**
  - FitNotes "Weight (lbs)": the header normalises to `weightlbs` and matches nothing. Every weight is dropped,
    and new exercises are created as `.repetitions` (`:115`).
  - FitNotes "Distance" with "Distance Unit" = km: 5 km is stored as `distanceM` 5.
  - Strong exports "Weight" in the wearer's unit: an imperial wearer's 225 lb is stored as 225 kg.

  StrandImport's own `LiftingImporter` converts `lb` correctly (`LiftingImporter.swift:175, 459`), so two
  importers of the same file disagree.
- **Fix:** recognise `weightlbs` and `weightlb` (×0.45359237) and an optional `weightunit`/`unit` column; read
  `distanceunit` (km, mi, m, ft, yd). Or route this screen through StrandImport's `LiftingImporter` so there is
  one parser. Per STATE.md, rows already imported stay wrong until imported again.
- **Analysis migration:** no (the import writes inputs).
- **Android:** none. The caller is iOS only (`TrainingHubModel.prepareHistoryImport`).

## 12. Cardio-load trace coverage counts a reading at the session end as an extra minute

- **Where:** `CardioLoadPricing.swift:520` (`traceCoverage`): `($0.ts - start) / 60` for `ts <= end`.
- **Status:** confirmed. The same off-by-one was fixed in `WorkoutHeartRateFill.coverage` (StrandAnalytics,
  `min(..., possible - 1)`), which AI-40 lists; this twin was not.
- **Failure:**
  - Session 0…840 s (`possible` 14), readings at minutes 0–7 and 13 plus one at exactly 840 s. Correct
    coverage is 9/14 = 0.64, so the session should fail the 70 % rule. The end reading counts as minute 14,
    giving 10/14 = 0.714: the session is priced from a trace below the rule's own bar.
  - With a 1 Hz band trace every session stores `coveredMinutes = possibleMinutes + 1` in
    `trainingSessionLoad`.
- **Fix:** `min(($0.ts - start) / 60, possible - 1)`, or call `WorkoutHeartRateFill.coverage` so there is one
  rule. Add a test with a sample at `end`.
- **Analysis migration:** yes. The ledger's stored `coveredMinutes` and the priced/unpriced decision change. It
  rides the unreleased AI-40 (`.cardioLoad` step) and needs a line in the AI-40 note. The ledger
  `cardiovascularLoadRecipeVersion` does not need to move, because the full rebuild prices every session again.
- **Android:** yes (shared core).

## 13. The VO₂max estimate uses a different resting heart rate than the cardio load it claims to share

- **Where:** `TrainingVO2max.swift:27` calls `cardioLoadRestingHR(day:restingByDay:)` without `appleByDay`.
  Pricing (`CardioLoadPricing.swift:273`) passes the Apple Watch resting rate.
- **Status:** confirmed. The header says "against the cardio load's own resting rate".
- **Failure:** a week without the band, Apple resting HR 55 that week, band readings 62 within 30 days. The load
  is priced at 55; the VO₂max estimate for the same run uses 62.
- **Fix:** read `restingHrUsed` from the session's ledger row, or pass the same `appleByDay`.
- **Analysis migration:** no (computed on read in `TrainingLoadView` and `CoreTrainingLoad`).
- **Android:** yes.

## 14. Cardio-load day keys use today's UTC offset, not the session's (plausible, low)

- **Where:** `CardioLoadPricing.swift:463-465` (`TimeZone.current.secondsFromGMT()`).
- **Status:** plausible.
- **Failure:** a run at 00:30 CEST priced (or repriced by the AI-40 rebuild) in winter files under the previous
  day. The resting-HR median window and the walking-gate resting rate shift by a day, so the stored TRIMP
  depends on the season of the rebuild. This is the same class AI-40 fixed for strength
  (`DailyAnalysis.strengthLoadByDay`).
- **Fix:** use `DailyAnalysis.deviceOffset(at: ts)` or the zone's `secondsFromGMT(for:)` at the session.
- **Analysis migration:** yes if fixed (stored loads move slightly); it would ride AI-40.
- **Android:** yes.

## 15. Swapping an exercise prefills 0 kg, which a hands-free step logs as a real set

- **Where:** `WorkoutEngine.swift:324-327` (`replaceExercise`, the branch taken after a completed set).
- **Status:** confirmed. It contradicts the rule in `setsForAddedExercise` ("0 kg would look like a real number
  and be logged as one").
- **Failure:** swap a lift after one completed set for "Dumbbell Bench Press". The new row is weight 0, reps 8.
  `hasLoggableValues(.weightReps)` is true, so a strap double-tap or the Watch's "complete set" logs 0 kg × 8.
  That 0 kg then enters last-performance prefill and progression history.
- **Fix:** use `setsForAddedExercise(lastPerformance:unilateral:mode:)` (empty weight; no reps for timed modes).
  Also call `touch(&draft)` in both branches: neither advances `updatedAt`, which the Watch sync orders by.
- **Analysis migration:** no.
- **Android:** yes (`CoreTraining.swift:609-614` calls it).

## 16. Deload streak is not reset by the deload (plausible)

- **Where:** `ProgressionEngine.swift:136-139`. `failures` counts the trailing unsuccessful sessions across
  the deload itself.
- **Status:** plausible (it depends on intent).
- **Failure:** `failuresBeforeDeload` 3. Sessions F, F, F at 100 kg deload to 90. One failed session at 90 makes
  a streak of 4 ≥ 3, so the next session deloads again to 80 (snap of 81), then 72.5, and so on: one deload per
  failure after the first three.
- **Fix:** count failures only since the last weight decrease, or since a session whose weight differs from the
  failed ones.
- **Analysis migration:** no.
- **Android:** none today (iOS-only caller).

## 17. The plan builder can put the same exercise twice in one session (plausible)

- **Where:** `PlanBuilder.swift:286-290`. The fallback `candidates(..., used: [])` ignores exercises already
  chosen for the current session.
- **Status:** plausible (it needs a library with few exercises for one pattern).
- **Failure:** 4-day plan, `.lowerBody` emphasis, equipment that leaves two hinge exercises. Lower B's main
  hinge and its extra hinge both fall back to the first candidate, which is the same exercise. That contradicts
  the comment "never ... the same movement twice under two names".
- **Fix:** keep a per-session `usedInSession` set and exclude it in the fallback too. Skip the slot when nothing
  else fits.
- **Analysis migration:** no.
- **Android:** yes, where the shared builder is reached.

## 18. Back-to-back leg days ignore Sunday → Monday (low)

- **Where:** `PlanReview.swift:194-198` pairs `zip(days, days.dropFirst())` with no wrap; `HybridWeek.daysForward`
  does wrap.
- **Status:** confirmed. The impact is minor.
- **Failure:** heavy legs on Sunday and Monday raises no finding, while the same pair one day earlier does.
- **Fix:** add the pair (`.sunday`, `.monday`).
- **Analysis migration:** no.
- **Android:** yes.

## 19. A stored block can trap on `week % 0` (hardening)

- **Where:** `TrainingBlockState.swift:95`. `TrainingProgramBlock` is decoded from `blockJSON` with the
  synthesised `Decodable` (`TrainingProgramStore.swift:38`), which skips the init's `max(2, …)` clamp.
- **Status:** plausible. Every writer clamps today; a restored or hand-edited row with `deloadEveryWeeks: 0`, or
  one from a build before the clamp, would crash every screen that resolves the block.
- **Fix:** `guard every > 0` in `isDeloadWeek`, or a custom `init(from:)` that calls the clamping init. The same
  gap applies to `ProgressionConfiguration` (`weightIncrementKg`, `deloadFactor`) and `TrainingEffortRating`
  decoded from a plan file (`TrainingPlanArchive.decode`).
- **Analysis migration:** no.
- **Android:** yes.

## 20. `AnalysisRecipe`: the number 41 is burned and the code does not say so

- **Where:** `AnalysisRecipe.swift:371` (`currentVersion = 40`) and `:505-511` (`decision`: a stored value
  greater than current reads `.upToDate`).
- **Status:** plausible (it depends on whether any device ran the 41 build).
- **What happened:**
  - `ac6107de9` (2026-12-05 14:39) bumped to AI-41, saying "AI-40 has shipped in testing-13.1.0-android".
  - `ec00dc4e1` (16:20) set it back to 40, so the work rides AI-40.
  - Any store that ran a build from that window holds cursor 41. On such a store every later AI-40 addition
    never runs: the 12-06 sleep, day-cycle and strength fixes, the 4.0 respiration change and `.journalEffects`.
  - Worse, the next real bump after 13.1 ships, if numbered 41, will also read as up to date and skip its rebuild.
- **Rules check otherwise:**
  - One bump per release: held.
  - Every bump runs the same rebuild: held.
  - `.journalEffects` is added as a step with a test (`journalEffects` before `publish`): held.
  - Legacy repairs are listed with cursors: held.
  - `firstOwedStep` still maps an old-numbering position safely.
  - The AI-40 note documents the testers' AgeLess gap ("A testing build that already ran AI-40 rebanks only the
    days its daily pass covers") but not the same gap for `behaviourEffect` (journal effects). That is accepted
    by the one-bump rule, but undocumented.
- **Fix:** add a comment beside `currentVersion` that 41 was used on main for 2026-12-05 testing builds and that
  the next bump is 42. Optionally, add a guard test that `currentVersion != 41`. Add the journal-effects tester
  gap to the AI-40 note. Finding 12 (and 14 if fixed) needs a line in the AI-40 note too.
- **Analysis migration:** not applicable (documentation and guard).
- **Android:** yes (one recipe on both platforms).

---

## Checked and not reported

- Day-key arithmetic (`PlannedWeek.dayNumber`/`dayKey`/`weekday`/`weekStart` for both week starts),
  `TrainingBlockState.resolve` before the start day, and `WeekReview` weeks-left rounding: correct.
- `PlateCalculator`, `SessionEstimate` overflow guards, `ProgressionReference`/`apply` (pyramid shifts),
  `LadderProgress.currentStep` breaks: no concrete fault.
- `AnalysisRecipe.rebuildPosition`/`firstOwedStep`, `legacyRepairs`, `rebuildDays` (UTC span): correct.
- `TrainingSessionResolver` dictionaries built with `uniqueKeysWithValues`: the keys are primary keys, and both
  writers sort pair keys, so no trap was found.
- OpenFoodFacts energy (`energy_100g` kJ ÷ 4.184) and mineral units: correct.
