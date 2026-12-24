# Training Studio round 2: plan (2026-12-10, overnight)

Ordered by the owner through the Apple Watch session (2026-12-10 evening): Opus agents spec the packages of the
outside review, the specs are merged here, then built in batch rounds without waiting for answers, followed by a
code review and a morning report. Source of the packages: the review note (kept outside the repository) and
decisions S23, S24. Decisions S25 onward in `docs/fork/decisions.md`.

Points marked **(agent, owner checks)** were decided by the agent overnight under the order "in doubt take the
best recommendation". Everything not built tonight stays here as a spec, not half in code.

## Order of work

| Prio | Package | Tonight | Spec section |
|---|---|---|---|
| P0 | Fixed hard sessions as key days in solver, validator and audit | built (S25) | A.2 |
| P0 | Guided session saves a workout; BodyCare marks reach the morning offer | built (S25) | B.0 |
| P0 | Engine version in the plan document, persona bank with golden plans | built (S27) | A.1, A.5 |
| P0 | Diet gaps (window of 21 days, past Studio rows) | built (S29) | A.4 |
| P0 | Lighter-week bridge for Studio plans | built (S35) | A.4 |
| P0 | Nutrition card in the builder | built (S32) | A.3, C.P3.4.1 |
| P5 | Completion screen with effort and feeling, warm words | built (S30), the rest-day line on the board built (S34); "Tell me more" built (S45); the strength logger's path built (S51) | B.4.1, B.2.1, B.4.5 |
| P1 | "Your week" with the weekly question, 80 % counts as a good week | built (S33); the benefit line stays spec | B.4.2, B.2.3 |
| P2 | AgeLess per strategy and on the plan page | built (S31); answers and countdown built (S43) | C.P2.1, C.P2.2, C.P2.4 |
| P3 | Weight loss: three strength sessions with ample time | tried, withdrawn (see decisions) | C.P3.2 |
| P1 | Choose today's session, spare a painful spot, like or dislike an exercise, liked kinds, coach reads it | built (S42); Android later | B.2.2, B.2.4 to B.2.8 |
| P2 | Lever "Into my plan", weekly ageing pace, reasons with rotation | built (S43); measured reason lines and "Plan it in the Studio" built (S48) | C.P2.3, C.P2.5, C.P2.6 |
| P3 | One target weight, weight picture, benefits, nutrition per goal | built: benefits, session nutrition lines, core bands (S44); target-weight resolver, forecast picture (S49); low-energy rule and food week (S50) | C.P3.1 to C.P3.4 |
| P4 | Strength for experienced lifters | built (S37, S39, S40); Android later | D |
| P5 | Quick start and reveal, recommendation first, profile story, small joys | built (S34, S45); the strength logger's path into the completion screen built (S51) | B.4.3 to B.4.8 |
| P6 | App links (goals, sleep, journal, WhatWorks, load, Journey, cycle, coach) | built (S45); the coach's weekly review built (S52) | C.P6 |
| P0 | Reminders as if-then plans, solver meter | built (S36, S38); Android op later | A.6, A.7 |
| P7 | Watts, swimming, triathlon, team-sport seasons, climbing and more, balance for older wearers | slice 6 built (S46, levels S56); slices 4 and 5 built (S54, S55); slice 1 built on a stated power (S57); slice 2 built on a stated swim test (S58); slice 3 (triathlon) moves to round 3 (S59) | E |
| P8 | Exercise names in nine languages, beginner instructions: a cheap check | check and the 32 reachable names built (S45); instruction rewrites built (S53) | A.8 |

## Decisions taken overnight (agent, owner checks)

Approved by the owner on 2026-12-11 ("Ich nicke alles ab"), together with decisions S35 to S61 in
`docs/fork/decisions.md`. The list below stays as it was decided.

1. Effort after a session uses the existing session-RPE store (`trainingSessionRating`, 1 to 10); no second store.
   Feeling and the other answers get one small table when they are built.
2. AgeLess for new wearers asks two questions (weekly training, share out of breath), not three: sleep cannot
   move a plan's effect. Imported Apple Health days do not fill AgeLess (resting heart rate differs by definition);
   filling them would be an analysis change and needs the owner.
3. A weight-loss goal keeps two strength sessions. Tried overnight: a third with ample time (Sardeli 2018)
   displaced the brisk walk in the persona bank's weight-loss plan (111 to 90 minutes, coverage 0.77 to 0.64), so
   it was withdrawn until the solver can add strength without taking walking minutes.
4. A sport's played days do not count as training days for the diet's calorie shift for now. A past Studio day
   counts for the diet only when it was done.
5. Warm words get new keys, so no stale translation shows old meaning.
6. Reminders, when built, are off by default and only an offer.
7. Exercise names are translated only for the set the solver reaches, after the persona bank pins it.
8. AgeLess prices the wearer's own fixed sessions on the plan's side as well: a steady one as moderate minutes, a hard
   or key one with a quarter of its minutes hard (`StudioAgeLess.fixedHardShare`, Stølen 2005). Without it a
   footballer's plan read as less training than today. Found by the code review.
9. A plan day kept without its leg lifts before a match is titled "Upper body" (S28); a second such day in the same
   week carries the same name, without a letter.
10. "Your week" counts days with any recorded session against the planned training days (as the week review did),
    not the plan's done rows: only a guided session marks a row done, so rows would undercount a week logged elsewhere.
11. The weekly answer "too much" leaves key endurance sessions as they are and keeps every session's main lift; the
    lighter week then lowers the growth caps' reference, so the weeks after it may be eased too (S33).
12. "Too little" adds one set to one accessory per strength session and relies on the validator to hold each
    region at its ceiling, as for every taken offer, instead of a second region check in the offer.


## What the persona bank found on its first run (2026-12-10 night)

The bank (`Packages/StrandTraining/Tests/StrandTrainingTests/Personas`, eight wearers, golden plans as readable
text) caught these on its first run. Fixed tonight:

- **Too many hard sets for a region (fixed).** The experienced lifter's second block held 22 hard shoulder sets
  against a ceiling of 20, which the validator then had to trim (breaks S15). The solver now trims each phase
  template by the validator's own limit and order (`StudioCatalogue.regionLimit`, `cappingRegionSets`).

Open, with the recommended fix (next round, each with an engine version bump and new goldens):

1. **(Fixed the same night, S28.) A footballer who said yes to strength got none.** Played days Tuesday and Saturday plus a hard club
   training on Thursday leave Monday, Wednesday and Friday, each the day before a key day. Two strength sessions
   are full-body templates that lean on the legs, so the 48-hour rule forbids every free day. Fix: when every
   free day is too close to a key day, plan an upper-body and trunk session there (no main squat, hinge or lunge);
   `legsTemplates` and `makeStrengthSession` take a per-slot "no heavy legs" choice. Built: such a day keeps its
   template without the leg lifts (title "Upper"), at a search cost that still prefers a safe day for the legs.
   The balanced plan now holds one upper-body day and no false "too little time"; a second strength day is still
   open.
2. **(Fixed, S41.) The hybrid runner and lifter gets one strength day in five.** Its strength goal reads 0.50 in every
   strategy, even with a free 90-minute Saturday. Not the cause of item 1 (the S28 change left this golden
   unchanged): the search places easy runs before a second strength day. Check the demand order and the placement
   weights for a strength goal ranked second.
3. **The experienced lifter's balance.** The balanced plan holds 4 hard chest sets a week against 15 to 17 for the
   back and 22 for the arms. That is the P4 balance item (push and pull, section D.5); it should be the first P4
   piece built.
4. **(Fixed, S41: the sentence only when the week is full.) Little coverage for the beginner, the weight-loss wearer and the over-60 wearer.** Each plan says "gives
   up" its own only goal with "too little time" while minutes stay free (beginner 75 to 112 of 135 minutes,
   weight loss 111 to 141 of 180). Partly honest (the WHO 150 minutes do not fit three 45-minute days), partly the
   solver keeping beginners short. Check the wording ("gives up" for the only goal reads harsh) and whether the
   strategies should fill the offered minutes up to the safety caps.
5. **(Fixed, S41: two sets for strength that is no goal.) Short strength sessions with one set for beginners.** The weight-loss beginner's primary-first plan holds
   two 15-minute strength sessions with one set per exercise while 45-minute days have room. One set works for a
   beginner, but the session length is the leftover of the day, not a choice. Check `strengthSetCap` and the
   strength item size for beginners.
6. **Age is not read.** The over-60 wearer gets the same plan as a younger one (`StudioRequest` has no age). The
   P7 spec covers balance work and age.

## A. P0 safety net and P8 (agent spec)

## Training Studio spec: P0 safety net and P8

All of this was found by reading the code on `feature/training-studio` (HEAD b6ad53708). I changed no files.

**Work already in progress for item 2.** The working tree has an uncommitted change to `PlanSolverWeek.swift:261-279` that makes `fixedKeyDays` use `effort.isHard || isKey || isSportDay` for any family. It also adds `StudioOffersTests.testAHardClubTrainingOfAnyFamilyIsAKeyDay`. Another session wrote this. Item 2 below only covers what that change leaves open. Its doc comment cites "S25", but `decisions.md` has no S25 entry yet.

Effort scale: S under half a day, M one to two days, L more than that.

---

### 1. Persona bank (golden plans)

**What exists**
- Test helpers already cover most of the harness:
  - `PlanSolverTests` (`Tests/StrandTrainingTests/PlanSolverTests.swift`): `library` (starter plus bundled catalogue) `:8`, `days()` `:15`, `runner()` `:19`, `request()` `:24`.
  - `violations()` `:58` checks the day minutes, the one-session rule and the 48 h key spacing.
  - `capViolations()` `:99`, plus `isStrength`, `loadsLegs` and `keyEndurance`.
  - `PeriodizationTests.start = "2027-01-04"`.
- S15 (a solver plan needs no validator repair) is held in `StudioEngineAgreementTests`.
- Fixtures already have a regeneration convention: `CoreParityOracleTests` reads beside `#filePath` and rewrites with `NOOP_WRITE_PARITY=1`.

**Change**
- New folder `Packages/StrandTraining/Tests/StrandTrainingTests/Personas/` with:
  - `StudioPersonas.swift`: `struct StudioPersona { id, request: StudioRequest, age: Int?, note: String }` and `static let all`.
  - `StudioPersonaBankTests.swift`.
  - `golden/<id>.json`, `golden/<id>.md` and `golden/<id>.plan.json`.
- In `Package.swift`, add `exclude: ["Personas/golden"]` to the test target so SwiftPM does not warn about unhandled files.
- Every persona uses start and today `2027-01-04`, `now: 0`, catalogue `PlanSolverTests.library` and a synthetic `AthleteProfile`.

**The eight personas**

| id | goals | week | setup and profile |
|---|---|---|---|
| beginner | health | Mon, Wed, Sat, 45 min each | beginner, gym, `addsStrength` true, empty profile |
| hybrid | endurance running, then strength | Mon to Thu 60 min, Sat 90 min | intermediate, `runner()` |
| cyclist | endurance cycling, then health | Tue, Thu 60 min, Sat 180 min, Sun 90 min | `addsStrength` false (the S23 "no" path), longest cycling 120 min |
| footballer | sport football, played Tue and Sat 90 min (`setSportDays`) | Mon, Wed, Fri 45 min | extra fixed "Club training": family `.other`, effort `.hard`, Thu 75 min; `addsStrength` true |
| over60 | health, then mobility | four days, 40 min | intermediate, home, spare knee, `ValidationContext.age` 67 |
| littleTime | strength, then health | Tue and Sat, 30 min | intermediate |
| weightLoss | weightLoss | four days, 45 min | beginner, `addsStrength` true |
| lifter | strength (lifts with targets), then muscle | five days, 75 min | advanced, gym, `oneRepMax` set for squat, bench and deadlift |

**Golden JSON** (`StudioGolden.canonical`: sorted keys, every Double rounded to 1e-3)
- Header fields: `engineVersion` (item 5), `catalogContentVersion` and `catalogChecksum` (`BundledExerciseCatalog.contentVersion` and `.sourceChecksum`).
- For each strategy:
  - `weeklyMinutes`, `sacrifices`, `conflicts`;
  - outlooks as `goalId` → `coverage`;
  - `totalWeeks`, phases as (kind, weeks);
  - for every week, every session: weekday, family, effort, intent, minutes, isKey, title, reasons, and `content`. Strength content is exercise ids with set count, reps and RIR. Endurance content is step kinds and seconds.
  - the solver meter (item 6).

**Compare**
- The test compares the canonical text exactly. On a difference it prints the first 20 differing paths and fails with: *"Solver output changed for <id>. If intended, bump StudioEngine.version and rewrite with NOOP_WRITE_PERSONAS=1."*
- If the output changed but `engineVersion` in the golden still equals `StudioEngine.version`, the writer refuses. The only bypass is `NOOP_PERSONAS_SAME_ENGINE=1` (for example a changed catalogue text that no stored plan holds).
- Regenerate with: `cd Packages/StrandTraining && NOOP_WRITE_PERSONAS=1 swift test --filter StudioPersonaBankTests`.

**Summary `.md`** (written by the same writer, compared like the JSON, so a reviewer sees the diff in git)
- Persona and inputs in one paragraph.
- For each strategy:
  - a table of week 1 by weekday (title, minutes, effort);
  - the phases;
  - per week: total minutes, strength sessions, hard sessions, easy share %;
  - goal coverage in words and numbers;
  - conflicts;
  - audit notices;
  - meter counts.
- Last line: `Reviewed: <name> <date> <sha256 of golden json>`. The writer clears this line whenever the hash changes.
- `Tools/check_persona_review.py --strict` lists unreviewed personas. It runs before a release, like the parity `--debt --strict` check, not on every commit.

**Invariants asserted for every persona and strategy, besides the golden**
- `PlanValidator.validate` gives no `.repaired` finding (S15).
- `violations()` is empty for every week, and `capViolations()` is empty.
- No heavy legs within `heavyLegsBeforeKeyRunHours` before any session where `anchorsKeyDay` is true (item 2).
- Easy share is at least `easyShareFloor` (S8).
- Region hard sets stay within `StudioConstants.regionHardSets` (S12).
- At least one rest day unless all seven days are offered.
- Primary-goal coverage is at least 0.8 on `primaryFirst`, or the candidate carries `tooLittleTime` (littleTime).
- With `strengthDose` true there are at least `whoStrengthDays` strength days; cyclist has 0.
- footballer: the sport days are present as fixed sessions, and no heavy legs fall the day before Sat or Thu.
- Every title is known to `StudioSessionTitle`.
- No title or note contains "optimal".
- Solving twice gives identical canonical text.
- `StudioPlan.decode(<id>.plan.json)` is not nil and expands to exactly the golden weeks (item 5).

**Expected finding:** the solver ignores age. `Periodization.maintenanceDose(age: nil)` at `PlanSolverWeek.swift:93`, and `StudioController.context` passes no age, so over60 equals a younger wearer. The golden documents this. Open point: add `StudioRequest.age`. I recommend yes, in a separate change that bumps the engine version.

**Effort:** L (harness M, plus a human review of eight summaries). **Analysis migration required: no.**

---

### 2. Fixed hard sessions as key days

**What exists**
- The solver change in the working tree (see top) covers the solver only.
- The validator and the audit still read `isHardEndurance`, which is `StudioSession.swift:265` and requires `content == .endurance`. So no fixed session counts for them at all, not even a sport day:
  - `PlanValidator.heavyLegs` `:552`
  - `PlanValidator.hardDays` `:520`
  - `PlanAudit.legs` `:355`
- So a coach-written plan with heavy legs before a club training or a match is neither repaired nor flagged. That breaks "two readouts of one fact".

**Rule:** a session anchors a key day when either of these holds:
- it is endurance with `effort.isHard || isKey`;
- it is fixed with `effort.isHard || isKey || StudioAvailability.isSportDay`.

This applies in any family, for sessions from the fixed-session editor (`StudioFixedSessionsSheet.swift:88`, the hard toggle gives `.hard`) and from the coach's `fixed` field (`CoachStudioTools.swift:243`). It does not count toward `maxHardEnduranceSessions` or the easy share (`PlanSolverWeek.swift:602, 672-674` stay endurance-only), because a club session is not endurance intensity.

**Change**
- Add `public var anchorsKeyDay: Bool` on `StudioSession` (`StudioSession.swift`, beside `isHardEndurance`).
- Solver: `fixedKeyDays = fixed.filter(\.anchorsKeyDay)`.
- Validator `heavyLegs` and audit `legs`: use `anchorsKeyDay`.
- Validator `hardDays`: pairs are `isHardEndurance` or a fixed anchor. The victim is never a fixed session (`Self.isFixed`).
- Record **S25** in `decisions.md`.

**Tests**
- The uncommitted solver test.
- `PlanValidatorTests.testHeavyLegsBeforeAHardClubTrainingAreMoved`: a hand-written plan with legs on Wed and a hard `.other` fixed session on Thu gets `legsBeforeKeySession` repaired.
- `PlanAuditTests.testAuditFlagsLegsBeforeAMatchDay`.
- `StudioEngineAgreementTests` still passes for the footballer persona.

**Effort:** S. **Analysis migration required: no.** It changes solver output, so bump `StudioEngine.version` (item 5).

---

### 3. Nutrition card in the Studio builder

**What exists**
- The Studio builder has no eating choice. `StudioBuilderView.swift:244-258` (`healthAndFood`) only shows a read-only food line when a weight-loss goal is in the stack.
- The old builder has the card:
  - UI: `PlanEatingChoices` at `Strand/Screens/TrainingPlanBoard.swift:920-946`.
  - Hidden when a diet plan exists: `PlanIntake.swift:66` (`hasEatingPlan`, set at `TrainingPlanBoard.swift:167`).
  - Written only on save: `TrainingPlanBuilderView.swift:311-318` through `PlanEatingGoal.apply` (`StrandCore/Food/Plan/PlanEatingGoal.swift:13`).
  - Android op `plans.eatingGoal` at `CoreCall.swift:1089`.

**Change**
- **Core (StrandTraining):** `StudioSetup.suggestedEating(_ goals: StudioGoalStack) -> PlanIntake.EatingGoal`:
  - a `weightLoss` goal anywhere in the stack gives `.lose`;
  - otherwise a lead `muscle` goal gives `.gain`;
  - otherwise `.maintain`.
- **Core:** add `StudioSetup.eating: PlanIntake.EatingGoal?` (optional, so older setups decode), so a draft keeps the choice.
- **Core:** `PlanEatingGoal.apply(..., strength: Bool = true)`. Studio passes `setup.strengthDose(goals) || goals.contains { $0.isStrength }`, so an endurance-only plan does not set `DietPlan.strength`.
- **iOS:** new view `StudioEatingCard` (a file-level struct, not nested).
  - Place it in the `.body` card directly under `healthAndFood`.
  - Show it only when `DietPlan.decode(UserDefaults…DietPlan.storageKey) == nil`, read once in `onAppear`.
  - Content: four tiles (`PlanIntake.EatingGoal.allCases`) and a "Not now" tile (the default). While nothing is picked, show a suggestion button. Last, a caption line.
  - With a goal picked and `repo.latestWeightKg()` nil, show the needs-weight line instead of the caption.
  - Forge tokens only: `ForgeColor.food`, `ForgeFont.caption`, `.forgeCard()`.
- **Write rule:** "Start plan" writes. `StudioController.activate` applies `plan.setup.eating` through `PlanEatingGoal.apply` only when no diet plan exists at that moment. "Save draft" only stores it in the setup. Cancel writes nothing.

**Strings**
- Reused (already in all nine languages): "And your eating?", "Set your daily calories to match. Optional.", "Lose weight", "Keep my weight", "Build up", "Less fat, more muscle", "Not now", "For this goal most people pick %@.", "Add your weight first, then the eating goal can be set."
- New: "Your calories and protein are set on the food page from this when you start the plan."
  - German: "Kalorien und Eiweiß stellt die Ernährungsseite danach ein, sobald du den Plan startest."
  - It must go into all nine catalogue languages.

**Tests**
- `StudioPlanTests.testSuggestedEatingFollowsTheStack`.
- `PlanEatingGoalTests.testEnduranceOnlyPlanDoesNotMarkStrength`.
- A setup without `eating` decodes.

**Android:** add a `studio.suggestedEating` op. Apply reuses `plans.eatingGoal` with a `strength` argument.

**Effort:** M. **Analysis migration required: no** (a setting the wearer chose).

---

### 4. Do Studio days reach the diet plan and the lighter week?

**Diet calorie shift: connected.**
- Path:
  - `StudioController.activate` / `update` (`StudioController.swift:96-118`), `TrainingCardioLoad.swift:151` and `CoreTrainingGuidance.swift:172` call `StudioPlanSync.refresh` (`StrandCore/StudioPlanSync.swift:95`).
  - That runs `StudioMaterialize.plannedDays` (`StudioMaterialize.swift:96`), then `store.upsertPlannedDays` with source `.studio`.
  - `DietTrainingPlan.days(store:today:weekStart:)` (`Strand/Data/DietTrainingPlan.swift:21`) reads `store.plannedDays(from:to:)` and `PlannedWeek.resolve`.
  - `counts()` filters only `.routine`, then `PlannedDay.isTrainingDayForDiet` (`PlannedWeek.swift:101`) applies: hard intent or a strength family.
- **Gap a, the window.** `weeksAhead = 3` counts from the current week's start, but the diet reads `daysAhead = 21`. On a Sunday only 14 days ahead exist, so days 15 to 21 read as rest on the Food page. Fix: `StudioPlanSync.weeksAhead = 4`. Test: a Sunday refresh covers today+21.
- **Gap b, the past.** An unanswered past Studio row (`status .planned`, which `isOnPlan` accepts) still counts as a training day in the 60-day window. Fix in `DietTrainingPlan.days` `counts()`: a non-routine row with `day < today` counts only when `.done`. The logged workouts already say what happened. Test in `DietTrainingPlanTests`.
- Open point: should sport played days (effort `.steady`, so intent moderate) count for the diet? I recommend no for now; revisit with the persona data.

**LighterWeekReading: not connected.**
- `TrainingPlanChecks.load` (`Strand/Screens/TrainingPlanChecks.swift:36-56`) takes only `programs.first { $0.isActive && $0.kind == .strength }`.
- The Studio carrier program is `isActive: false` (`StudioPlanSync.swift:113`).
- `LighterWeekOffer.applies` also requires active and origin own or builder (`LighterWeekOffer.swift:80`).
- `PlanAdaptation.weeklyOffer` accepts `lighterWeek:` (`PlanAdaptation.swift:424`), but `StudioController.loadWeekBehind` (`:186`) never passes it.

**The bridge**
- New `LighterWeekReading.studioOffer(plan:weekIndex:library:workouts:templates:dietPlanJSON:today:tzOffsetSeconds:) -> LighterWeekOffer.Offer?` in `StrandCore/LighterWeekReading.swift`.
  - Main lifts: the first exercise of each strength session of `plan.week(weekIndex)`, in weekday order, unique.
  - Nil when `plan.isLighterWeek(weekIndex)` or the week is in a taper phase.
  - Otherwise `LighterWeekOffer.evaluate(lifts:today:dieting:)` with `dieting(dietPlanJSON)`.
  - The answered state is `StudioOfferMemory` under the existing id `lighterWeek:<plan>:<week>`.
- The controller passes the result into `weeklyOffer`. `StudioOfferCard.swift:121` already words `lighterWeekSignal`.
- Android op: `studio.lighterWeek`.
- Tests: three falling sessions give an offer; a lose-weight diet gives nil; an already lighter week gives nil.

**Effort:** S for the diet gaps, M for the bridge. **Analysis migration required: no.**

---

### 5. Engine version in the plan document

**What exists**
- `StudioPlan.schemaVersion = 1` (`StudioPlan.swift:256`) uses synthesized Codable. `decode` uses `try?` (`:404`), so a missing non-optional field silently drops a stored plan.
- Weeks are computed when they are read: `StudioPlan.week()` (`:320`) runs `StudioGrowthRule.apply` (`:411`). So a change to the growth rule changes a running plan's future weeks on the next `StudioPlanSync.refresh`, with no rebuild at all.
- No stored plan is ever re-solved today. The solver runs only in the builder (`StudioController.solve`) and in the coach tools.

**Change**
- `public enum StudioEngine { public static let version = 1 }` in `StudioConstants.swift`.
- `StudioPlan.engine: Int?` (optional; nil reads as 1) and `var engineVersion: Int { engine ?? 1 }`.
  - Stamped by `PlanSolver.solve`.
  - Stamped by `PlanValidator.validate` on any plan it passes (coach, hand or import), so a plan records the rules it was checked under.
- **Bump rule:** any change that alters persona golden output, or the read-time expansion (`week`, `StudioGrowthRule`, `StudioMaterialize.row`). The persona gate (item 1) enforces it.
- **Freeze rule:** read-time code keeps old behaviour behind `engineVersion < n` branches. `<id>.plan.json` (the stored form of each persona's balanced plan at version 1) must decode and expand to the frozen weeks forever.

**Rebuild, only as an offer** (no streak wording, never automatic)
- It appears on `StudioActiveCard` when `plan.engineVersion < StudioEngine.version`, origin is `.engine` or `.template`, the plan is not in a taper or within 14 days of a dated goal, and no comeback week is running.
- It is shown once per version: `StudioOfferMemory` id `engineRebuild:<planId>:<version>`.
- A rebuild re-solves the stored goals, availability, setup, periodization and strategy, with the current profile, from the next week's start.
- It shows a week-by-week diff (minutes and sessions), then activates the new plan through `StudioPlanSync.activate`. The old plan rests; done days stay.
- Coach and hand plans get the validator only, never a rewrite.

**Strings (new, nine languages)**
- "The planner has improved since this plan was made."
- "Your plan stays as it is. Rebuilt from %@, its weeks would change like this."
- "Show the changes"
- "Rebuild from next week"
- "Keep my plan"
- "Check against the newer rules"
- "Planned with planner version %d" (a caption in `StudioAuditView`)

**Tests**
- A plan without `engine` decodes as 1.
- The frozen `.plan.json` round trip.
- No offer during a taper.
- The offer is answered once per version.

**Effort:** M. **Analysis migration required: no** (plans are input; the recipe is untouched).

---

### 6. Measuring solver run time

**What exists**
- The search is bounded and deterministic:
  - `SolverWeights.placementNodes = 4_000`, `greedySteps = 24`, `localRounds = 8` (`PlanSolverWeek.swift:339-342`);
  - a node guard at `:609-610`;
  - a placement memo;
  - season loops capped at 20 and 60 (`PlanSolverSeason.swift:193, 241`);
  - one `PlanAudit` per candidate (`PlanSolver.swift:85`).
- `StudioController.solve` (`:51`) runs the three strategies one after another in one detached task. Nothing is measured.

**Change**
- Internal `struct SolverMeter: Codable, Equatable` with: `placements` (memo misses), `memoHits`, `nodes`, `objectiveEvaluations`, `seasonPasses`, `auditRuns`.
- Thread it through `SolverSearch`, `SolverSeason` and `PlanSolver.solve` as an optional inout, via a `@testable` entry `PlanSolver.measure(_:catalog:) -> [StudioStrategy.Kind: SolverMeter]`. The public API stays unchanged.

**Tests**
- Each persona's meter goes into its golden, compared exactly. The counts are deterministic and catch accidental blow-ups.
- `SolverWeights.nodeBudget`: twice the largest recorded per-strategy node count. Assert every persona stays at or under it.
- Document the theoretical ceiling in the comment: (greedySteps × menu + localRounds × (n + n × menu)) × placementNodes.
- Wall time is information, not a gate: the summary `.md` records milliseconds on the build machine with `-O`. One loose ceiling test (3 s per persona on the Mac) catches only explosions.

**Old iPhones**
- iOS 17 reaches iPhone XS and XR (A12). Expect roughly twice the Mac time per strategy.
- Measure on a real device with an `os_signpost` interval "StudioSolve" per strategy in `StudioController.solve`. The simulator says nothing about device speed.
- **Fallback (keeps determinism):**
  - run the three strategies in a `TaskGroup`, each with its own `SolverSeason.Cache` (today one shared cache, which is not safe to share across threads);
  - publish the balanced strategy first, since it is the default choice;
  - the grid fills as the others land.
- Never shrink budgets per device, because the coach and the screens must give the same plan for the same answers. If A12 is too slow, lower the constants for everyone and bump the engine version.
- New string: "The other ways are still being worked out…"

**Effort:** S for the meter and tests, M with concurrency.

---

### 7. Reminders of planned sessions

**What exists**
- Nothing in the Studio code.
- Patterns to follow:
  - `Strand/AI/PlanReminder.swift`: one-shot `UNCalendarNotificationTrigger` per session, off by default, asks permission when switched on, `cancelAll` when switched off.
  - `StrandiOS/Forge/Food/FoodReminders.swift`: content from the core (`FoodNotice`), worded on the platform, re-planned when the data changes.
- The old if-then cue (`PlanIntent.Cue` with `PlanIntentText.ifThen`, `TrainingFlagshipText.swift:879`) has no times.
- Android uses `com.noop.notif.*` workers.

**Change**

*Core (StrandTraining)*
- `StudioIntention: Codable { times: [TrainingWeekday: Int] (minute of day), place: PlanIntent.Place?, leadMinutes: Int = 30 }`, stored as optional `StudioPlan.intention`. It is part of the plan, so it is backed up for free and shared with Android.
- `StudioReminders.plan(rows: [PlannedDay], plan: StudioPlan, today: String, days: Int = 7) -> [StudioReminder]`. A `StudioReminder` has `id "studio-remind:<rowId>"`, `day`, `minute`, `sessionTitle`, `minutes` and `place`.
- **Rules:**
  - only open rows of the active plan (`status.isOpen`); a moved row uses its new day;
  - at most one reminder a day, for the first session;
  - none on rest days or for an answered row;
  - the time is `session.startMinute`, else `intention.times[weekday]`, else `availability.day.preferredStart`, else `profile.usualStartByWeekday`, else no reminder;
  - fires `leadMinutes` earlier, clamped to 07:00 to 21:30;
  - never a second reminder, never a "missed" note, no badge.

*iOS*
- `StrandiOS/Forge/Studio/StudioReminderScheduler.swift`.
- The preference key `studio.reminders` (device only, not in the backup whitelist, because notification permission is device-specific).
- Schedules a rolling 7-day window after every `StudioPlanSync.refresh` and every offer taken, and on launch.
- Switching it on asks permission. A refusal turns the switch back off and shows the denied line.

*UI*
- A "Reminders" entry in the `StudioPlanView` menu (`:103`) opens a sheet:
  - the toggle;
  - a time per training weekday, prefilled from the chain above;
  - a place picker;
  - the if-then sentence.

**Strings**
- New (nine languages):
  - "Reminders"
  - "Remind me before planned sessions"
  - "One quiet note on days with a session, at the time you name. Nothing on rest days, nothing if you skip."
  - "When it is %1$@ on %2$@, I train %3$@."
  - "Today at %1$@: %2$@"
  - "%1$@, %2$@. If today does not suit, you can move it in the plan."
  - "Notifications are off for NOOP. Turn them on in the iPhone settings to get these reminders."
- Reused: "at home", "at the gym", "outside", and "Naming when and where you train makes a session more likely to happen." This is the implementation-intention idea from Gollwitzer & Sheeran 2006, from the background note.

**Tests (core)**
- Answered rows give no reminder.
- One per day.
- The quiet-hours clamp.
- Without any time there is no reminder.
- A moved row follows its day.

**Android:** op `studio.reminders`, delivered by a `notif` worker.

**Effort:** M for core and iOS, M for Android later. **Analysis migration required: no.**

---

### 8. (P8) Exercise names and beginner instructions: a cheap check

**Finding:** exercise titles and instructions are English data in `Resources/exercise-catalog.json` (1324 entries). They are not in any string catalogue. `ExerciseLibraryComponents.swift:48` shows `exercise.title` verbatim, so all nine languages show English names today.

**Proposed check:** `Tools/exercise_content_audit.py` with `test_exercise_content_audit.py`. It writes a JSON report and ratchets against `Tools/exercise_content_baseline.json`, which means a count may fall but never rise. Each count is reported twice: over all exercises, and over the **solver-reachable set** (every exercise id in the persona goldens plus `TrainingStarterCatalog`).

| Check | Today, all exercises |
|---|---|
| title has a translation | 0 |
| title longer than 30 characters (week board width) | 414 |
| title longer than 40 characters | 132 |
| artefacts: "(Male)", "(Female)", "Pov", "V. 2" | 179 have brackets; 34 gendered |
| duplicate titles, ignoring case | 6 |
| non-ASCII characters | 6 (all legitimate °) |
| instruction steps outside 3 to 8 | range today is 4 to 11 |
| instruction words above 120 | median 79, max 147 |
| share of the boilerplate step "Repeat for the desired number of repetitions" | to be counted |
| jargon words for a beginner (scapula, retract, supinate, pronate, isometric, dorsiflex...) | to be counted |
| text names equipment that `equipmentIds` lacks | to be counted |
| beginner persona picks an advanced pattern (Clean, Snatch, Pistol, Handstand, Muscle-Up, One Arm) | to be counted |
| no `mediaId` | to be counted |

Gate: before a release, not per commit.

Open point: translate only the reachable set (likely 100 to 200 names) as `exercise.<id>.title` keys. I recommend yes, after the persona bank pins that set.

**Effort:** S for the script; translation is separate.

---

### Rules that bind all items

- Offers, never orders.
- No streaks.
- No planning by cycle phase.
- Never the word "optimal".
- The comeback after illness stays.
- Forge tokens only.
- No type named like a SwiftUI property wrapper nested in a view.

**Analysis migration required: no** for every item. Nothing changes stored derived values. Items 2, 5 and 6 change solver output and bump `StudioEngine.version`, not `AnalysisRecipe`.

## B. P1 participation and P5 feel-good UI (agent spec)

## Spec: P1 participation and feedback, P5 feel-good UI (Training Studio)

Read only. Nothing was changed or built. Paths: core `Packages/StrandTraining/Sources/StrandTraining/Studio/` (abbreviated `ST/`), iOS `StrandiOS/Forge/Studio/` (`FS/`).

### 0. What I found first (affects the order)

1. **A guided session saves nothing.** The "Save session" button (`FS/StudioGuidedSessionView.swift:201`) calls `onFinish`, but neither caller passes it (`FS/StudioActiveCard.swift:60`, `FS/StudioPlanView.swift:68`). A guided endurance session leaves no workout row behind. The completion screen has to fix this first, through `Repository.saveManualWorkout` (`Strand/Data/Repository.swift:3631`).
2. **Session RPE already exists, end to end.** It is stored in the `trainingSessionRating` table (v62, `Packages/WhoopStore/.../Database.swift:1593`) through `SessionRPEEntry.record` (`Strand/Data/SessionRPEEntry.swift:52`, 1 to 10). Foster's sRPE × minutes is computed in `TrainingLoad.swift:15,376` and in `StrengthEffort.swift` (a Lab switch). The 30-minute reminder is `SessionRatingReminders`. The logger already asks for it (`Strand/Screens/LiftSessionView.swift:661`, `SessionEffortPicker`). **Do not build a second effort store.**
3. **BodyCare marks do not reach the Studio week.** `StudioController.morningOffer` (`FS/StudioController.swift:149`) never passes `bodyCareSpared`.
4. **"What comes next" is worked out inside a view** (`StudioActiveCard.nextLine`, lines ~118-127). The completion screen would repeat this fact, so it must move to the core first (the rule on two readouts of one fact).
5. **`SessionEffortPicker`** (`Strand/Screens/WorkoutLogger/WorkoutLoggerComponents.swift:395`) draws 10 buttons in one row, about 31 pt each at 375 pt. That is below the 44 pt target.
6. **Haptics in the logger:** `LiftSessionView` is shared with macOS 13, and `.sensoryFeedback` needs macOS 14 or iOS 17. Guard it with `#if os(iOS)`.

### 1. Storage: one new table for answers, effects go into the plan

- Effort: the existing `trainingSessionRating` (source `manual-session-rpe`, id `session-rpe-<startTs>`).
- Pain: the existing BodyCare marks (`BodyCare.settingsKey`, `BodyCare.marking`, `plannerDays` 14). For a named exercise, also `ExerciseSwap.PainReport` (`holdDays` 14). No copy anywhere else.
- **New:** WhoopStore migration `v118-studio-feedback`, table `studioFeedback`:
  - Columns: `id TEXT PK`, `planId TEXT NOT NULL`, `day TEXT NOT NULL`, `kind TEXT NOT NULL`, `sessionId TEXT`, `family TEXT`, `exerciseId TEXT`, `value INTEGER NOT NULL`, `createdAt INTEGER NOT NULL`.
  - Index on `(planId, day)`.
  - Store file: `Packages/WhoopStore/Sources/WhoopStore/StudioFeedbackStore.swift` with `upsertStudioFeedback`, `studioFeedback(from:to:)`, `studioFeedback(planId:)`, `deleteStudioFeedback(id:)`.
  - Ids are deterministic, so answering again replaces the earlier answer: `feeling:<plan>:<day>:<session>`, `week:<plan>:<weekIndex>`, `exercise:<exerciseId>` (one per exercise, across plans), `length:<plan>:<day>:<session>`.
- **Effects** land in the plan document through what already exists: `StudioSetup.wanted`/`avoided` (`ST/StudioPlan.swift:86`), and overrides through `PlanAdaptation.apply`.
- The full backup (`VACUUM INTO`) carries the new table. Android reads it through the core. Room is not touched.

Core type `ST/StudioFeedback.swift`:

```swift
public struct StudioFeedback: Codable, Equatable, Sendable, Identifiable {
  public enum Kind: String, Codable, CaseIterable, Sendable { case feeling, week, exercise, length }
  public let id: String; public var planId: String; public var day: String; public var kind: Kind
  public var sessionId: String?; public var family: PlannedDay.Family?; public var exerciseId: String?
  /// feeling −2…2; week −1 too little, 0 about right, +1 too much; exercise −1/+1; length −1 too short, +1 too long
  public var value: Int; public var createdAt: Int
}
public struct StudioFeedbackSummary: Equatable, Sendable {   // pure, computed when read
  public static func make(_ rows: [StudioFeedback], today: String) -> StudioFeedbackSummary
  public var feelingByFamily: [PlannedDay.Family: (mean: Double, n: Int)]  // last 42 days
  public var preferred: [PlannedDay.Family]      // mean ≥ +1, n ≥ 2, best first
  public var unpleasant: PlannedDay.Family?      // last 3 answers of a family within 28 days all ≤ −1
  public var disliked: Set<String>; public var liked: Set<String>   // exercise answers, latest wins
  public func lengthTrend(sessionId: String) -> Int?   // ±1 after 2 same-direction answers within 28 days
}
```

New offer kinds go in `StudioOffer.Kind` (`ST/StudioEngineTypes.swift:303`): `otherKind`, `spare`, `length`. Reused kinds: `nextWeek` and `swap`.

New `PlanAdaptation.Because` codes (`ST/PlanAdaptation.swift:47`): `wearerFeltRough`, `wearerSaidTooMuch`, `wearerSaidTooLittle`, `wearerSaidTooLong`, `wearerSaidTooShort`, `wearerSaidHurts`, `wearerDislikes`, `wearerChose`.

Put the new logic in a new file `ST/PlanFeedback.swift`, not in `PlanAdaptation` (716 lines already).

### 2. P1 items

#### 2.1 Two taps after a session (effort, feeling)

- **Exists:** sRPE store and Foster load (above); logger effort picker.
- **Core:**
  - Record effort with `SessionEPEEntry.record`… precisely, with `SessionRPEEntry.record(store:rpe:startTs:sport:sessionId:ratedAtTs:)`, 1 to 10 only. A "0 = rest" answer makes no sense after a session, and the store refuses it.
  - Record feeling as a `StudioFeedback(kind: .feeling, value: −2…2)`. The values are the Feeling Scale (Hardy & Rejeski 1989) folded to five points.
  - Rule: when a session already has an sRPE (for example from the logger), the completion screen does not ask for it again. It shows the stored value, which can be changed.
- **iOS:** both pickers live on the completion screen (§4.1). The new `StudioEffortPicker` has two rows of five 44 pt circles. It wraps to 2 × 5 at all sizes.
- **Strings:**
  - "How hard was it?"
  - "Easy" … "All out"
  - "How did it feel?"
  - Feeling words: "Rough", "Meh", "Okay", "Good", "Great"
  - "Skip"
  - Effect line: "Because you rated it 7, this session counts as 280 load beside your heart rate."
- **Rule:** sRPE = CR10 × minutes (Foster 2001; Haddad 2017 review). The reminder asks about 30 minutes after the end, but asking right after a session is accepted and the timing is recorded (`SessionRPEEntry.Timing`).
- **Tests:** feedback id determinism; summary windows; "no second ask when an sRPE exists".
- **Effort:** S.

#### 2.2 Liked kinds weigh more; a kind that keeps feeling bad gets an offer of another

- **Exists:** goals without a family take the first endurance goal's family, else walking (`ST/PlanSolverWeek.swift:70-74`).
- **Core:**
  - `StudioSetup.preferredFamilies: [PlannedDay.Family]?` (optional, so old JSON decodes). `PlanSolverWeek.family(of:stack:)` reads it **only for goals with no family of their own** (health, weight loss, the WHO floor). The builder prefills it from `summary.preferred`.
  - `PlanFeedback.otherKindOffer(plan:weekIndex:today:summary:) -> StudioOffer?`, id `otherKind:<plan>:<family>:<weekIndex>`. It fires when `summary.unpleasant` is set. It covers easy, non-key sessions of that family over the next 7 days that serve no goal whose `family` is that family. Each becomes the best liked family (walking when running feels bad, cycling when `BodyCare.holdsSteps`) with the same minutes and effort, as one steady step.
  - A race's own family is never swapped. For those sessions the offer is "by feel" instead: pace and heart-rate targets become `.effort` (self-paced, Williams 2008). That is the same `otherKind` with a `byFeel` value.
- **iOS:** `StudioOfferCard` on the active card. No new layout.
- **Strings:**
  - "Running has felt rough three times. Cycling felt good. Swap the easy sessions this week?"
  - "Take it by feel this week? No pace to hold, just a pace you enjoy."
  - Buttons: Take / Keep, as they are now.
- **Rule:** self-chosen intensity and liked kinds feel better and raise attendance (Ekkekakis & Lind; RCT 2024, doi 10.1186/s12966-024-01636-0, 77 % more attendance). Thresholds are NOOP choices: 3 answers ≤ −1 within 28 days; liked means mean ≥ +1 with n ≥ 2.
- **Tests:**
  - the offer never touches the race family's key or long sessions;
  - the solver honours `preferredFamilies` only for family-less goals;
  - old plan JSON decodes.
- **Effort:** M.

#### 2.3 Weekly question: too much, about right, too little

- **Exists:** `PlanAdaptation.weeklyOffer` / `weekReview`; `StudioController.loadWeekBehind` (`FS/StudioController.swift:162`); `StudioGrowthCaps` (`ST/PlanValidator.swift:811`).
- **Core:** `PlanFeedback.weekAnswerOffer(plan:nextWeek:answer:profile:) -> StudioOffer?`, kind `.nextWeek`, id `weekAnswer:<plan>:<week>`, using `StudioConstants.feedbackVolumeStep = 0.10`.
  - **Too much:** endurance through `compress(toMinutes: 0.9 × minutes)`, which keeps the warm-up, cool-down and work floors. Strength drops working sets, accessories first, until the week holds ≤ 90 % of its sets, at least 1 per exercise. Key sessions keep their main block.
  - **Too little:** only easy, non-key endurance grows by ×1.10. Each is capped by `StudioGrowthCaps.limits` (week ×1.20 over the last four weeks, session ×1.10 over the longest of 30 days) and by the day's `availability` minutes. One accessory per strength session gets +1 set while its region stays at or under the top of `StudioConstants.regionHardSets` (S12).
  - Never offered in taper, race week, a lighter week or a comeback week. Nil when nothing changes.
  - **About right:** no offer.
  - The validator runs as for any taken offer (`StudioController.take`).
- **iOS:** the question sits in the "Your week" ritual (§4.2), three chips in one row (one column at the largest text sizes).
- **Strings:**
  - "This week was …"
  - "Too much", "About right", "Too little"
  - "Because you said too much: next week about 10 % lighter."
  - "Because you said too little: a little more next week, within what your body is used to."
  - "Kept as planned."
- **Rule:** ±10 % is the habit growth step (`weeklyGrowth` 1.10, `weeklyCeiling` 1.20; Buist 2008, Nielsen 2014).
- **Tests:**
  - ceiling never exceeded;
  - a taper week returns nil;
  - a "too much" plan needs no validator repair (S15 style).
- **Effort:** M.

#### 2.4 Exercise "don't like" / "like"

- **Exists:** `ExerciseSwap.suggestions` (`ST/../ExerciseSwap.swift`); `setup.wanted`/`avoided`, honoured by the solver (`PlanSolverSeason.swift:455,506`) and the validator (`PlanValidator.swift:367`).
- **Core:**
  - `PlanFeedback.swapChoices(exerciseId:plan:library:equipment:spared:) -> [TrainingExercise]`, at most 3 (Patall 2008: 2 to 4 choices).
  - `StudioPlan.swappingExercise(_ old: String, for new: String, fromWeek: Int, now: Int) -> StudioPlan`. It replaces the exercise in the templates of phases that start after the current phase, and in overrides of weeks from then on. It keeps sets, clears the fixed load and adds `old` to `setup.avoided`.
  - "Like" adds the exercise to `setup.wanted` (no swap) and writes `StudioFeedback(kind: .exercise, value: +1)`.
- **iOS:** in the completion screen's "Tell me more" (strength only) and in the strength editor row's context menu. "Don't like" opens a small sheet with three swap rows (picture, name, muscle tag) and the button "Swap from the next block".
- **Strings:**
  - "Like it"
  - "Don't like it"
  - "Swap from the next block"
  - "Because you don't like Bulgarian split squats: goblet squats from 12 Jan."
  - "Stays in your plan."
- **Rule:** autonomy and choice (Teixeira 2012). The next block, not the current one, so a phase's progression is not broken (science.md §12 rule 4: keep a plan stable for at least 8 weeks unless the wearer asks).
- **Tests:**
  - only phases after the current one change;
  - done days are untouched;
  - avoided stays honoured when the plan is solved again.
- **Effort:** M.

#### 2.5 Pain at a spot

- **Exists:** `BodyCare.marking`, `toAsk`, `answer` (`ST/../BodyCare.swift:52-75`); `PlanAdaptation.travel(week:equipment:library:)` already swaps exercises through `ExerciseSwap` (`ST/PlanAdaptation.swift:~506`).
- **Core:**
  - Generalise `travel` into `PlanAdaptation.swapping(week:keep:(TrainingExercise)->Bool, library:)` and keep `travel` as a wrapper.
  - `PlanFeedback.spareOffer(plan:today:parts:library:equipment:) -> StudioOffer?`, kind `.spare`, id `spare:<plan>:<today>`, covering days today…today+13. Strength exercises that load the part (`BodyCare.spares`) are swapped or dropped. When `holdsSteps`, running and walking become cycling with the same minutes and effort.
  - Also fix finding 3: `StudioController.morningOffer` passes `bodyCareSpared` from the active marks.
- **iOS:**
  - "Something hurt?" in "Tell me more": the existing body part chips, as in the old planner's sore-spot chips (inventory 2.41).
  - Saving writes the mark (14 days, `ask: true`) and then shows the offer.
- **Strings:**
  - "Something hurt?"
  - "Because you said your knee hurt: no lunges or runs until 24 Dec. Cycling instead."
  - "Still hurting?" (from the existing `toAsk` flow)
- **Rule:** spare, do not diagnose. No injury claims (science.md: safety said as a habit).
- **Tests:** knee spares lunges and runs; shoulder keeps runs; nil when nothing loads the part.
- **Effort:** M.

#### 2.6 Too long / too short

- **Exists:** `durationKept` in the athlete model (`StrandCore/AthleteModel.swift:868`); `PlanAdaptation.compress`.
- **Core:**
  - Store `StudioFeedback(kind: .length)`.
  - `PlanFeedback.lengthOffer(plan:sessionId:summary:today:)`, kind `.length`. It fires after `lengthTrend == ±1`, that is two same-direction answers for the same session id within 28 days. It covers that session on each remaining week of the current phase: ×0.9 through `compress` when too long; ×1.1 when too short, capped as in 2.3 and by day minutes. One answer alone only stores.
- **iOS:** "Tell me more" row with two chips.
- **Strings:**
  - "Length"
  - "Too short", "Too long"
  - "Because you said Tuesday's run was too long twice: 10 % shorter for the rest of this block."
- **Rule:** NOOP choice (two answers before acting, ±10 %).
- **Tests:** a single answer gives no offer; caps hold.
- **Effort:** S.

#### 2.7 Choose today's session

- **Exists:** the swap logic inside `morningOffer .rest` (`ST/PlanAdaptation.swift:110-136`); `PlanScheduler.check`.
- **Core:** `PlanFeedback.todayChoices(plan:weekIndex:today:advice:doneIds:busy:library:) -> [StudioOffer]`, at most 2 alternatives, kind `.swap`, id `choose:<plan>:<today>:<sessionId>`.
  - Candidates are later, not-done, not-fixed, not-sport-day sessions of this week.
  - Each swap must pass `PlanScheduler.check` both ways: the candidate today, and today's session on the candidate's day. That keeps the 48 h hard endurance spacing, heavy legs before a key run, the 72 h preference (S10) and sport days (S24).
  - Order follows the morning advice: easy or rest puts the lowest effort first; push puts key sessions first; steady keeps the plan's order.
  - Extract the shared helper from the `.rest` branch so there is one swap check.
- **iOS:** under today's row on `StudioActiveCard`, one line "Not feeling it? Pick another one this week:" with up to two compact session cards. Tapping one takes the offer.
- **Strings:**
  - "Not feeling it? Pick another one this week:"
  - "Because you chose it: intervals today, the easy run on Thursday."
- **Rule:** flexible nonlinear periodization (McNamara & Stearne 2010, n = 16); RIR-based loading is at least as good as percentages (Hickmott 2022).
- **Tests:**
  - never offers a swap that breaks 48 h spacing;
  - sport days are never moved;
  - at most 2 offers.
- **Effort:** M.

#### 2.8 The coach reads it

- **Core:** `StudioCoachDesk.context` (`Packages/StrandCore/Sources/StrandCore/StudioCoachDesk.swift`) appends a block "What the wearer said (last 6 weeks)":
  - feeling mean by kind with n;
  - the last three week answers;
  - liked and disliked exercises;
  - active BodyCare parts;
  - length answers.
- Text only, on the device, sent only within the existing coach consent.
- **Test:** the context string holds the block when rows exist and stays silent when there are none.
- **Effort:** S.

### 3. Training psychology

| Item | Core | iOS and English strings | Source and numbers | Effort |
|---|---|---|---|---|
| Benefits today, with the wearer's own data | `StudioBenefit.sleepAfterTrainingDays(nights:[String:Int], trainingDays:Set<String>, today:) -> Int?`: 56 days, at least 8 nights on each side, shown only when the difference is ≥ +10 min, rounded to 5. Negative results show nothing. Computed when shown. | Completion screen and "Your week": "On nights after a training day you sleep 20 minutes longer on average (last 8 weeks)." | Segar 2011. Observational, never stated as a cause. | S |
| Beginners: gentle first weeks | `StudioConstants.beginnerGentleWeeks = 2`. Solver post-step: for `experience == .beginner`, weeks 0 and 1 cap endurance at `.tempo` and strength at RIR ≥ 2. | None | Williams 2008; Rhodes & Kates 2015. Two weeks is a NOOP choice. | S |
| A good ending | Endurance already ends with a cool-down (`PlanSolverContent.swift:197,310,327`). Add: the last exercise of a strength session gets target RIR +1, so it is never to failure. | None | Zenko, Ekkekakis, Ariely 2016 | S |
| Habit start | `StudioHabitStart.week(plan:profile:today:) -> Int?`: 1…6 in the first six weeks when the experience is beginner or the adherence history covers fewer than 12 planned sessions. | Active card subline: "Building the habit: week 3 of 6." Text after a miss: "One missed day changes nothing. Next: Thursday." | Kaushal & Rhodes 2015: about 4 sessions a week for 6 weeks, fixed days and times, same exercises (templates already repeat within a phase). | S |
| If-then plans and plan B | `planB` exists. Spec only: `StudioPlan.ifThen: [StudioIfThen]?` (weekday, trigger rain/late/tired, fallback = `compress` or `travel(["bodyweight"])`). | Now: week header line "If the week gets tight: \(n) sessions are enough." Later: "If it rains on Tuesday: 20 min at home." | Gollwitzer & Sheeran 2006 | S now, M later |
| Autonomy and early wins | `StudioSessionRecap.firstWin`: best estimated 1RM per exercise since `plan.startDay` (`SessionRegulation.e1RM`) | "Squat +7.5 kg since you started." | Teixeira 2012 | S |
| Range goals, 80 % is a good week | `StudioWeekRecap.lowerBound = max(keyDays, floor(0.8 × planned), 1)`. `good = done ≥ lowerBound`. | "2 to 3 sessions this week." "A good week: 2 of 3." | Scott & Nowlis 2013; owner: 80 % counts as good | S |
| Gain framing | Rule for every new string: say what it brings, never what is risked | Example: "This keeps your legs fresh for Saturday." | Gallagher & Updegraff 2012 | (text) |
| Fresh starts | `StudioFreshStart.suggest(today:weekStart:breakEnded:) -> (day, reason)`: next week start, or the 1st of the month when it is within 10 days, or the day after a comeback. | Builder start-day row: "A fresh start: Monday, 1 December." | Dai, Milkman, Riis 2014 | S |
| 80/20 in one sentence | Read `StudioAudit.effortMinutes` of the week against `easyShareFloor(weeklyEnduranceMinutes:)`. | Plan page under the week mix: "About 4 in 5 of your endurance minutes are easy, so the hard ones count." | Seiler 2010; S8 (0.70 below 180 min) | S |

The comeback after illness stays as it is. There are no streaks. Nothing is planned by cycle phase.

### 4. P5 feel-good UI

#### 4.1 Completion screen

New file `FS/StudioCompletionView.swift`. It replaces `finished` (`StudioGuidedSessionView.swift:189-211`), and it is also presented after the logger saves a routine whose id matches `StudioMaterialize.routineId` for the active plan.

**Core:**
- `GuidedPlayer` gains `secondsInBand`, `secondsWithBand` and `skippedSteps`, counted in `tick` and `skip`.
- `StudioPlan.nextSession(after:) -> (day: String, session: StudioSession)?` is the one reader of "what comes next"; `StudioActiveCard.nextLine` uses it too.
- `StudioSessionRecap.make(plan:session:day:doneIdsThisWeek:player:)` returns:
  - minutes;
  - steps done of total;
  - the in-band share;
  - goal lines: per goal in `session.serves`, done against planned sessions this week; for health, active minutes against the WHO 150;
  - `next`;
  - `firstWin`.

**Layout (dark, as the guided session):**
1. Hero: minutes as `ForgeFont.figure(64)` (light), with the title above in the kind tint.
2. One line of facts: "6 of 6 steps · 82 % in your pulse range".
3. Strength adds the best set "100 kg × 5" and the win line.
4. Goal lines (at most 2), with a short bar growth animation (cross-fade under Reduce Motion).
5. "Next: Thursday, Easy run 40 min".
6. The two taps (2.1).
7. A collapsed "Tell me more" (strength: exercises like or dislike; all kinds: length, pain).
8. Primary "Save session": `Repository.saveManualWorkout`, then the sRPE, then the feedback rows. Secondary "Not now" saves the workout only.

The haptic `.success` plays on appear. At 375 pt with the largest text everything is one column and the pickers wrap.

**Strings:**
- "Well done."
- "\(done) of \(total) steps"
- "\(percent) % in your pulse range"
- "Best set: \(kg) × \(reps)"
- "\(done) of \(planned) sessions for \(goal) this week"
- "\(minutes) of 150 active minutes this week"
- "Next: \(weekday), \(title)"
- "Tell me more"
- "Save session"
- "Not now"

**Tests:** recap numbers; `nextSession` agrees with the active card; in-band counting in the player. **Effort:** M. This is the main piece of the night.

#### 4.2 "Your week" ritual

`StudioWeekRecap.make(plan:weekIndex:doneDays:minutesDone:today:)` wraps the existing `weekReview` and adds the range, `good`, the next week's first session and the 80/20 sentence. It is shown from Sunday 17:00 through the first three days of the next week (it extends `loadWeekBehind`, `FS/StudioController.swift:162`, which today shows only on days 0 to 2). It is answered once (`StudioOfferMemory`).

**Layout:** an inner card on the active card.
1. Hero figure "3 of 4", with "A good week." under it when `good` holds.
2. One benefit line (§3).
3. The weekly question (2.3).
4. "Next week: \(phase word) · first up Monday, \(title)".

**Strings:**
- "Your week"
- "A good week."
- "Every session counts. Next week starts fresh."
- "Next week: \(phase) · first up \(weekday), \(title)"

**Effort:** M.

#### 4.3 Quick start and the plan reveal

- **Core:** `StudioAvailability.quick(days:minutes:profile:)`. Its weekdays come from `profile.adherenceByWeekday`, best first, spaced at least one day apart, or from fixed defaults (2 = Tue/Sat, 3 = Mon/Wed/Sat, 4 = Mon/Tue/Thu/Sat, 5 = Mon/Tue/Thu/Fri/Sun). Start times come from `usualStartByWeekday`.
- **iOS:** `StudioBuilderView` gets a `quick` path:
  1. Goals card.
  2. "How much time?": chips 2/3/4/5 days, 30/45/60 min.
  3. Place: gym / home / outside.
  4. It solves, takes the recommended strategy, and opens the reveal.
- **Reveal:** the season band builds week by week (40 ms stagger, a cross-fade under Reduce Motion), with one sentence. Buttons "Start this plan" and "Adjust". Adjust opens the full card path at `.week` with everything filled in. All cards stay; nothing becomes less adjustable.
- **Strings:**
  - "How much time do you have?"
  - "days a week", "minutes"
  - "Where do you train?"
  - "Your way to \(goal): \(weeks) weeks, \(days) days a week."
  - "Start this plan"
  - "Adjust"
- **Effort:** M.

#### 4.4 The recommendation first

- **Core:** `PlanSolver.recommended(_ candidates:) -> (StudioStrategy.Kind, reason: String code)`. It picks the strategy with the highest primary-goal coverage (`PlanAudit.goalCoverage`, S17) that fits the available minutes; a tie goes to `balanced`.
- **iOS:** the strategy card shows the recommended way as a hero:
  - its name;
  - the weekly time as a light figure;
  - one reason sentence;
  - the coverage bars of that column only.
- "Compare three ways", "Where this takes you" (the forecast) and "Why this plan works" (the audit) open on request as disclosures or links.
- **Strings:**
  - "We suggest: \(strategy)"
  - "Every goal gets most of what it needs in \(hours) a week."
  - "Compare three ways"
- **Effort:** S.

#### 4.5 Warm words

Give each a new explicit key. Changing the English of `studio.phase.*` would leave the old translations stale.

| Today | New |
|---|---|
| Plan check | Why this plan works |
| Check the plan | Why this plan works |
| Forecast | Where this takes you |
| Proven systems | Tried and tested plans |
| Key session | Matters most this week |
| Base / Build / Peak | Groundwork / Build-up / Sharpening |
| Taper | Freshening up |
| Recovery (phase) | Easy weeks |
| Maintain | Keeping it |
| Volume / Strength / Peak strength | More reps / Heavier / Heaviest |
| Rest day (`StudioWeekBoard.swift:59`) | "Recovery. Tomorrow: \(title)." |
| Little time | Short on time |

**Effort:** S.

#### 4.6 One hero per page

- Plan page: the season band.
- Active card: today's first session as a large card.
- Completion: the minutes figure.
- Your week: "3 of 4".
- Profile: the first story sentence.
- Body text uses `ForgeFont.body`/`caption` and keeps to five sizes (brief §8).

#### 4.7 The athlete profile as a story

Above the sections of `StudioAthleteProfileView`, up to three sentences built from the profile:
- "You recover faster after strength than after long runs (\(h1) h against \(h2) h)."
- "Your best days are Tuesday and Saturday."
- "You usually do \(percent) % of a planned session."

They are shown only when the basis is personal. The numbers stay below. **Effort:** S.

#### 4.8 Small joys

- `.sensoryFeedback(.impact(weight: .light))` when a set is ticked in `LiftSessionView`, guarded with `#if os(iOS)`.
- In the guided session, rest steps draw a Forge ring: `Circle().trim` over `secondsLeft / step length`, in the kind tint, 8 pt stroke, around the big figure.

**Effort:** S.

### 5. Analysis migration required: no

- Effort, feeling and the other answers are wearer input, in a new table and in the existing `trainingSessionRating`.
- Preferences, recaps and benefits are computed when read.
- Plan changes are the wearer's plan documents.
- `AthleteProfile` gains no new field. If someone later wants feelings in the stored athlete model, that would ride on the unreleased AI-40 as one more rebuild step, not a second bump.
- An sRPE entered in the Studio feeds the existing Training Load path exactly as an sRPE entered in the logger does.

### 6. Build order for one night

**Realistic, in order. Commit each step and run `swift test` in StrandTraining and WhoopStore.**

1. Core and wiring:
   - `StudioPlan.nextSession`;
   - the `GuidedPlayer` in-band and skipped counters;
   - `StudioSessionRecap`;
   - fix finding 1 (save the guided session) and finding 3 (bodyCareSpared).
2. `StudioFeedback` type, `v118-studio-feedback` and its store, with tests.
3. The completion screen (4.1) with the two taps (2.1), `StudioEffortPicker`, "Tell me more" with length and pain (2.6 storing only, 2.5 marks). Warm words (4.5) in the same round.
4. `StudioWeekRecap`, the 80 % range, the weekly question with `weekAnswerOffer` (2.3), and the "Your week" card (4.2).
5. `todayChoices` (2.7) with the shared swap helper; `spareOffer` (2.5).
6. Exercise like or dislike with `swappingExercise` (2.4); the coach context block (2.8).
7. Small text items: habit week, fresh start, 80/20 sentence, the benefit line, haptic and rest ring.

**Then:** one checkpoint build for one named simulator, and screenshots at 375 pt in German at the largest text size (completion, Your week, active card).

**Stays spec tonight:**
- `otherKindOffer` and `preferredFamilies` in the solver (2.2, which needs feelings to exist first);
- `lengthOffer` (2.6 effect);
- quick start and the reveal (4.3);
- the recommendation-first strategy card (4.4);
- profile story (4.7);
- beginner gentle weeks;
- strength good ending;
- the `ifThen` model.

**Android:** follows through the core. The new offer kinds need a matching text table in the Android shell later.

**Strings:** English is given above; the other catalogue languages are added afterwards, and German says "Strap".

**Note for whoever builds this:** avoid types named like SwiftUI property wrappers nested in views (for example, use `CompletionStage`, not a nested `State`).
## C. P2 AgeLess, P3 weight and nutrition, P6 app links (agent spec)

I read everything and changed no files. Studio AgeLess, weight and nutrition links: spec for P2, P3 and P6.

Branch `feature/training-studio`. I checked every reference below in the code on 2026-12-10. Paths are short: ST = `Packages/StrandTraining/Sources/StrandTraining`, SC = `Packages/StrandCore/Sources/StrandCore`, SA = `Packages/StrandAnalytics/Sources/StrandAnalytics`, iS = `StrandiOS/Forge/Studio`.

### Findings that shape the spec

- **StrandTraining has no package dependencies** (`Package.swift`). It cannot see `HealthspanEngine`, `DietPlan` or `TrainingFoodSignals`. Every link below lives in **StrandCore**, which depends on StrandTraining, StrandAnalytics and WhoopStore. Android reaches StrandCore through NoopCoreJNI later.
- **AgeLess only adds up per measure.** `HealthspanEngine.compute` (SA/HealthspanEngine.swift:207) sums `overlapFactor (0.64) × rawYears(c)` over the measures (:176). So what a plan gains depends only on the three training measures before and after, plus age and sex. Sleep, steps and fitness drop out. That is why a "typical" level can be honest.
- **`years(reaching:on:from:)` is not enough for a plan** (SA/HealthspanPresentation.swift:68):
  - it changes one measure at a time;
  - it returns nil when the measure is missing;
  - it returns nil when the change gains nothing or costs years.
- **AgeLess does not read imported Apple Health days.** `healthspanDays` (SC/DailyAnalysis+Healthspan.swift:223) reads daily rows only from `computedId` (:235). Apple Health daily rows go to the separate `apple-health` source (`Strand/Data/AppleHealthImport.swift:70`, `Repository.swift:1244`). From Apple Health it does take:
  - strength workouts (`healthspanWorkouts`, :368);
  - VO₂max (`PhoneHealthReads`);
  - watch heart rate for zone minutes, on worn days only;
  - steps, through the step resolver, on computed days only (:239).
  Imported sleep and resting heart rate never fill the 30 nights.
- **Today the weight-loss goal plans only activity minutes and strength days** (ST/Studio/PlanSolverWeek.swift:161): 150 to 300 active minutes and 2 strength days. Its outlook is only active minutes (ST/Studio/PlanSolver.swift:202).
- **A third target weight already exists.** `StudioGoal.targetWeightKg` (StudioGoal.swift:87) says "the diet plan keeps the authoritative value". The coach writes it anyway (`StudioCoachBridge.swift:494`, rendered at `+Render.swift:370`). The other two sources are the weight goal on the Goals page and `DietPlan.goalWeightKg`. `WeightTrackerPreparation.goal` (`Strand/Data/WeightTrackerPreparation.swift:41`) already resolves those two (the goal wins), but it lives in the app target.
- **The diet plan already knows the Studio's training days.** `StudioPlanSync` writes 3 weeks of `.studio` planned days. `DietTrainingPlan.days` (`Strand/Data/DietTrainingPlan.swift:21`) reads them through `PlannedDay.isTrainingDayForDiet` (ST/PlannedWeek.swift:101), which counts strength days and hard days only.
- **The Studio has no nutrition card yet.** The old builder's card (inventory 2.46) is not in iS; nothing there references `DietPlan` or `PlanEatingGoal`. Retiring the old entries would lose it.
- **The Studio never sees the low-energy safety rule.**
  - The rule (SA/TrainingSafety.swift:194) needs being in a deficit, high training volume and an overdue period, so it never fires for men.
  - Its inputs are only built in `Strand/Data/TrainingGuidanceReader.swift:207`.
  - `PlanSafety.limits(settingsJSON:age:)` (SC/PlanSafety.swift:17) passes age only.
  - `TrainingFoodSignals.ateTooLittle` exists, but `PlanAdaptation` does not read it.
- **WhatWorks has no best-time-of-day finding.** `WhatWorksFeed.PairId` (SA/WhatWorksFeed.swift:42) has `lateTraining.sleep` and `carbs.longSession`. The only time-of-day data is `AthleteProfile.usualStartByWeekday`.
- **Two load readouts can disagree.**
  - The Studio forecast uses `PlanSimulation.configuration` (SC/PlanSimulation.swift:57): taus 42/7 and `minimumDays: 7`. The engine default is `minimumDays` 14.
  - The Training Load page judges lanes against weekly "usual" bands.
  - The shared series builder `TrainingLoadLanes.cardioSeries` sits in the app target (`Strand/Screens/TrainingLoadLanes.swift`), out of Android's reach.
- **Coach:** the normal coach context has no plan; planned days reach the coach only through a tool (`Strand/AI/CoachTools.swift:1611`). `StudioCoachBridge.renderPlanOutline` (+Render.swift:289) already exists. Goals already store a "why": `CoachGoal.MotivationTag` (`Strand/AI/CoachGoal.swift:184`) and a free-text `motivation` (:283), which only reaches the coach with consent (`shareMotivation`).
- **Data that does not exist yet:**
  - waist is a single profile value (`profile.waistCm`) with no history;
  - blood pressure exists only as lab markers (`bp_systolic`, `StrandImport/MarkerCatalog.swift:107`);
  - `AnalysisRecipe.currentVersion = 40` (SC/AnalysisRecipe.swift:389).

### P2: AgeLess and reasons

#### P2.1 What a plan does to AgeLess (core) — M, migration: no
**Engine** (SA/HealthspanPresentation.swift):
- Add `HealthspanEngine.years(changing: [Component: Double], from: Inputs) -> Double?`. It returns the signed difference of `compute(after).deltaYears − compute(now).deltaYears`, and nil without an age.
- Keep `years(reaching:)` as a thin wrapper with its nil rules, so the levers stay byte-identical.

**New file SC/StudioAgeLess.swift:**
```swift
public enum StudioAgeLess {
  public enum Level: String, Sendable { case measured, yours, typical }
  public struct Dose: Equatable, Sendable { zone13, zone45, strength: Double; addedSteps: Double? }  // per week / per day
  public struct Gain: Equatable, Sendable { years: Double; level: Level; before: Dose; after: Dose; nightsLeft: Int? }
  public static func dose(plan: StudioPlan, profile: AthleteProfile) -> Dose
  public static func gain(plan:, profile:, week: HealthspanEngine.Inputs?, answers: AgeLessAnswers?, age:, sex:, gap: HealthspanWindow.Gap?) -> Gain?
  public static func typicalStart(age: Double, sex: HealthspanEngine.Sex) -> HealthspanEngine.Inputs
}
```

`dose`, the plan's usual week (the mean over all weeks):
- Endurance step time goes to a heart-rate-reserve band through the **same** mapping `PlanSimulation` uses to price steps (zone middle, then reserve share). Make that helper internal-shared, not copied.
  - at or above 80 % of reserve: zone 4–5;
  - 40 to 80 %: zone 1–3;
  - below 40 %: nothing.
- Edges: `zone1LowerPctHRR` and `zone4LowerPctHRR` in HealthspanEngine.swift, around line 242.
- Strength minutes count as strength; mobility counts nothing.
- The race day is left out.
- Fixed sport sessions are left out (intensity unknown), with a note.
- Steps only for a walking plan: planned walking minutes × 100 / 7, minus the wearer's recent recorded walking minutes over the last 4 weeks × 100 / 7.
  - Source: Tudor-Locke 2018, about 100 steps/min as the moderate cadence threshold.
  - Floor of 0.

Start values per level:
- **measured**: `HealthspanWeek.inputs`, through the existing `HealthspanSnapshot.latestWeek`.
- **yours**: from the answers (P2.4).
- **typical**: the engine's own targets (`target(_:age:sex:)`, :117). This is "people your age who already do the recommended amount" and is deliberately conservative.

A missing measured value falls back to its typical start. VO₂max and lean mass are never touched.

Rounding: one decimal. Below 0.1 in either direction counts as "about the same".

Worked example, age 40, from the typical start: zone 1–3 100→150, zone 4–5 10→20, strength 40→60 comes to about −1.5 years.

**Tests** (StrandCoreTests/StudioAgeLessTests):
- the gain equals the sum of the three single-measure `years(reaching:)` gains;
- the existing lever tests stay unchanged;
- a plan below the measured values gives a positive number (older);
- a ride-only plan counts zone minutes, not running;
- sport sessions are excluded;
- the minimal strategy still gains something from the typical start;
- the walking plan's steps add only above recent walking.

#### P2.2 Strategy grid and plan page (iOS) — S, migration: no
- `iS/StudioStrategyGrid.swift:120`: one row under the goal rows, label **"AgeLess"**. Each column's cell shows **"1.2 years younger"**, **"about the same"** or **"less than now"**. Footnote: **"By the numbers, if this were your usual week for half a year. Only your training minutes change; sleep, steps and fitness stay as they are."**
- `iS/StudioPlanView.swift` header: **"If you train like this: AgeLess about 1.2 years younger by the numbers."** In detailed mode, tapping shows **"Moderate 140 → 180 min, hard 5 → 20 min, strength 0 → 45 min a week."**
- Basis line:
  - measured: **"From your own AgeLess."**
  - yours: **"From your answers."**
  - typical: **"For people your age who already do the recommended amount."**
  - If the gap allows, add **"Your own AgeLess in 23 nights."**
- When the plan gives less than the wearer does now: **"Your current training counts for more in AgeLess than this plan."** No red.
- `StudioController.load` (:33) also loads `HealthspanSnapshot.latestWeek` and `.gap`.

#### P2.3 Lever "Into my plan" — L, migration: no
- **Core:** add `PlanAdaptation.addDose(plan:fromWeek:component:minutes:catalog:) -> StudioPlan` (ST). It edits the templates of the remaining phases:
  - strength +20 adds a 20-minute full-body session on a free day through `PlanScheduler`;
  - zone 1–3 +30 lengthens easy sessions within each day's minutes;
  - zone 4–5 +10 turns part of one easy session into intervals.
  The validator then repairs the result as for any plan.
- **iOS:** `ForgeAgeLessLevers` (StrandiOS/Forge/ForgeAgeLessView.swift:348) gets a second button beside `ForgeAgeLessGoalButton` (:382) for `.zone13/.zone45/.strength`, and for `.dailySteps` with a walking goal.
  - With an active plan: **"Into my plan"** opens `StudioDraftReview` with **"Adds 20 minutes of strength a week from next week."** Confirm stores it.
  - Without a plan: **"Plan it in the Studio"** opens the start sheet with a health goal.
- **Tests:**
  - S15 still holds (no repair needed on the solver's own output);
  - the edited plan's `dose` rises by the lever step, within the day caps;
  - nothing changes when no day has room (returns nil, and the UI says **"No free day for it this week."**).

#### P2.4 New wearers: three levels and a countdown — S, plus M for the answers; migration: no
- **Countdown:** `nightsLeft = max(0, minimumNights(30) − gap.nights)` when `gap.missing` is empty. Strings:
  - **"Your own AgeLess in 23 nights."**
  - when something is missing: **"Your own AgeLess needs steps and resting heart rate first."**
  - while provisional (under 182 days): **"Your AgeLess is still settling until it has half a year of data."**
- **Answers:** new `AgeLessAnswers` (SC), stored in UserDefaults `studio.agelessAnswers` and added to the backup whitelist. It holds `trainingMinutesPerWeek` and `breathlessShare` (none/some/much, mapping to 0/15/30 % at zone 4–5), plus `strengthSessions` and a `stepsBand`.
- **Recommendation: ask two questions, not three.** The sleep answer cannot move a plan's gain, and an age built from answers would claim a value the four core measures do not carry. Questions:
  - **"How much do you train in a usual week?"**
  - **"How much of it leaves you out of breath?"**
  - for walking plans also **"How many steps on a usual day?"**
- **Filling from imported Apple Health:** recommend not tonight. Apple Health resting heart rate is the daytime value, while AgeLess uses the whole-sleep mean, so mixing them biases the result. If the owner wants imported sleep and steps to fill uncovered days, that is **migration: yes**: it rides on the unreleased AI-40 through the existing `healthspanReset` step and needs an owner decision.

#### P2.5 What the week did to the pace of ageing — M, migration: no (computed when read)
- **Core:** `StudioAgeLess.weekPace(window:recent:week: [HealthspanDay]) -> (now: Double, withWeek: Double)?`. It replaces the recent window's three training measures with last week's totals and calls `paceOfAging` (:229). Only at the measured level, and only when a pace exists. iOS reads the seven days through the public `DailyAnalysis.healthspanDays`.
- **UI:** `StudioActiveCard.weekBehindCard` (iS/StudioActiveCard.swift:65), one line:
  - **"Weeks like this one: you age about 0.8 years per year by the numbers (now 0.9)."**
  - when not lower: **"This week held your pace of ageing at 0.9."**
- **Tests:** a week equal to the recent window leaves the pace unchanged; more hard minutes lower it.

#### P2.6 Reasons ("What should it bring you?") — M, migration: no
- **Core** (new ST/Studio/StudioMotive.swift; `StudioReason` is already taken by S14):
  - `enum StudioMotive` with groups everyday (stairs, playWithKids, back), feeling (energy, mood, stress, sleep), body (clothesFit, feelAttractive, confident), health (bloodPressure, knees, breathingPauses, ageLess), performance (stronger, faster, race) and together (club, friends).
  - `measure: Measure?`: sleep → sleep hours; stress → stress score; ageLess → AgeLess; knees → knee load from weight; bloodPressure → lab markers; stronger → estimated max; faster → critical speed; race → countdown; clothesFit → waist (none today); the rest have none.
  - `StudioPlan` gets `motives: [StudioMotive]?` (at most 3) and `ownWhy: String?` (at most 140 characters). Synthesised Codable treats them as optional, so no schema bump.
  - Existing `CoachGoal.MotivationTag`s only pre-select motives (moreEnergy → energy, manageWeight → clothesFit), so no second "why" store is created.
  - `StudioMotiveRotation.next(motives:history:)`: score = (opened + kept + 1)/(shown + 2); never the same motive two weeks in a row; each one at least every fourth week. History lives in UserDefaults `studio.motiveHistory`, on the device only, with no telemetry.
- **UI:** a goal-card step after the goals in `StudioBuilderView`.
  - Header **"What should it bring you?"**, sub-line **"Pick up to three, or write your own."**
  - Group names: Everyday, Feeling, Body, Health, Performance, Together.
  - Items: "Take the stairs easily", "Play with my kids", "A back that holds up", "More energy", "Better mood", "Less stress", "Sleep better", "Clothes fit better", "Feel better and more attractive", "More confident", "Blood pressure", "Easier on my knees", "Fewer breathing pauses at night", "A younger AgeLess", "Stronger", "Faster", "A race", "My club or team", "Time with friends", and "In my own words".
  - Weekly line, measurable: **"You wanted to sleep better: 7 h 10 min a night this week, 25 minutes more than in your first plan week."**
  - Weekly line, not measurable: **"Your reason: “Play with my kids.”"** Never "will".
- **Coach:** in a hard week (a lighter-week signal, or 2 or more sessions missed), the context gets `hard_week` and the motives. `ownWhy` is included only under the existing `shareMotivation` consent.
- **Sources:**
  - Noar 2007, Psychol Bull 133:673 (r = .074);
  - Krebs 2010, Prev Med 51:214 (g = .17);
  - Teixeira 2012, IJBNPA 9:78;
  - Gallagher & Updegraff 2012, Ann Behav Med 43:101 (gain framing).
  Add them to science.md.
- **Tests:** rotation never repeats a motive in a row; a motive that is kept rises; the 3-motive cap; the tag mapping.

### P3: weight loss and nutrition

#### P3.1 One target weight — M, migration: no
- **Core:** move `WeightTrackerPreparation.goal` into SC as `WeightGoalSource.resolve(goalTarget:goalBaseline:goalCreated:goalDate:goalBand:plan:)`, taking plain values. The app's wrapper calls it.
- The Studio stops reading `StudioGoal.targetWeightKg`. The field stays decodable for old plans.
- The coach's `target_weight_kg` goes through `adoptPlanGoal` (:79) into the weight goal.
- Without a target, the Studio's weight card shows **"Set a target weight"** and opens the existing weight-goal sheet.
- **Test:** a fixture with all three sources gives one value; the Studio card and the weight page read the same resolver.

#### P3.2 One weight picture in the Studio — M, migration: no (computed when read)
**Core:** new SC/StudioWeightPicture.swift:
```swift
public struct StudioWeightPicture { forecast: DietForecast.Forecast?; milestones: WeightTracker.Milestones?;
  goalWeeks: ClosedRange<Int>?; plateauWeek: Int?; holdFromWeek: Int?; trainingShare: ClosedRange<Double>? }
public static func make(plan: StudioPlan, diet: DietPlan?, targets: DietTargets.Result?, tracker: WeightTracker.Snapshot?, weightKg: Double) -> StudioWeightPicture
```
- The forecast comes from `DietForecast.project` (DietForecast.swift:33) when there is a diet plan, otherwise from the tracker's measured rate.
- `plateauWeek`: the first week, before the goal, whose change in the middle line is under half the mean of weeks 1 to 4.
- `trainingShare`: the planned training's net kcal, (MET − 1) × kg × h with METs from the Compendium (Herrmann 2024) in `StudioConstants`, divided by the weekly deficit, shown ±30 %. Omit it when there is no diet plan. **This part is the least certain; it can stay spec.**

**Solver:** in `.weightLoss`, set `ample.strengthSessions = 3`; `full` stays 2 (Sardeli 2018, Nutrients 10:423: resistance training prevents muscle loss under caloric restriction). After the goal is reached, a hold offer switches the goal to health with at least 250 min (Donnelly 2009, ACSM: more than 250 min/week for maintenance; Wing & Phelan 2005, the NWCR).

**UI:** a weight card in `StudioGoalDetailSheet` and the plan page. Units are kg or lb through the body unit (`LongTermFormat`); never kg only.
- **"Your weight plan: 84.0 → 78.0 kg, about 14 to 19 weeks."**
- **"Training's part: about 15 to 25 % of the weekly deficit, if you don't eat it back."**
- **"Training alone moves weight little. It helps most with keeping weight off and with keeping your muscle."**
- **"Two to three strength sessions a week protect muscle while you lose."**
- **"Around week 9 the loss slows. That is expected: a lighter body burns less."**
- **"After the goal, the plan holds: lots of everyday movement and a weigh-in each week."**

**Tests:**
- the plateau week matches a hand-computed forecast;
- the solver's weight-loss plan has 3 strength sessions with ample time and 2 with little;
- the pounds rendering;
- S15 still holds.

#### P3.3 Benefits in stages — S, migration: no
- **Core:** `StudioWeightBenefits.lines(startKg:trendKg:motives:labs:since:)` returns codes and values only; the text is built on the device.
  - From 5 % lost: **"5 % less: blood pressure, blood sugar and blood fats usually improve measurably."** Before that point: **"At 79.8 kg you reach 5 % less."** (Wing 2011, Diabetes Care 34:1481)
  - Knees: **"8.0 kg less: about 32 kg less load on your knees with each step."** (Messier 2005, Arthritis Rheum 52:2026; 1 kg is about 4 kg per step, in adults with knee pain)
  - Only when "breathingPauses" is chosen: **"In one long study, 10 % less weight went with about 26 % fewer breathing pauses at night. An observation, not a promise."** (Peppard 2000, JAMA 284:3015)
  - The wearer's own data since the start: **"Since you started: resting heart rate 58 → 55, AgeLess 41.2 → 40.6."**
- The waist line (**"4 cm less at the waist: about one clothing size, as a rule of thumb."**) **stays spec**: there is no waist history to read.

#### P3.4 Nutrition per goal (new SC/StudioNutrition.swift) — M overall, migration: no
1. **Port the nutrition card** (inventory 2.46) into the builder.
   - Suggestion from the Studio goal kind: muscle → gain; weight loss → lose; otherwise maintain.
   - Written on save through `PlanEatingGoal.apply`; hidden when a diet plan exists.
   - When the plan has strength days and `DietPlan.strength == false`, offer **"Your plan has strength days. Count them in your protein target?"**, applied through `DietPlanChange`.
2. **Strength and muscle:** `proteinDays(trainingDays:protein:targetG:completeDays:) -> (reached, of)`.
   - Line: **"Protein reached on 5 of 7 days."**
   - Detail: **"Above about 1.6 g per kg, more protein adds little muscle."** (Morton 2018, BJSM 52:376; break point 1.62 g/kg)
3. **Endurance:** `carbRange(gPerKg:)` by daily training (Thomas, Erdman & Burke 2016, ACSM/AND/DC):
   - light: 3–5 g/kg;
   - about 1 h a day: 5–7;
   - 1–3 h: 6–10;
   - 4 h or more: 8–12.
   Lines:
   - eve of a session of 90 min or more: **"Long session tomorrow: a carbohydrate-rich dinner helps."**
   - sessions of 60 min or more: **"On the way: 30 to 60 g of carbohydrate an hour."**
   - 150 min or more: **"Up to 90 g an hour, from mixed sugars."**
   - race-week override for races expected over 90 min: **"Race in 2 days: more carbohydrate for the last 36 to 48 hours, about 10 to 12 g per kg."**
   - the WhatWorks `carbs.longSession` finding, only when clear: **"In your own long sessions you held on better with carbohydrate beforehand."**
4. **Weight loss:** **"Training days already have more calories in your diet plan; there is no need to eat a session back."** (`DietTargets.shiftKcal`, :207)
5. **Recovery and low energy:**
   - `PlanSafety.limits` gains `inDeficit:highVolume:periodOverdue:`, so the Studio and the morning advice share one rule.
   - `PlanAdaptation.weeklyOffer` gains `lowEnergy: Bool`, which comes from `ateTooLittle` and needs no period, giving a lighter-week offer with `Because.lowEnergy`.
   - Hint: **"Training a lot while eating little for a while can hurt health and performance. If it lasts, talk to a doctor or sports dietitian."** (Mountjoy 2023, IOC REDs consensus, BJSM 57:1073, which covers all sexes)
6. **Health:** a week line from the `FoodQuality` week note parts (vegetables, fiber, wholeGrains; FoodScore.swift:30–34), shown with 4 or more logged days: **"This week: vegetables 3 of 5 portions a day, whole grains on 4 days."**
7. **Keep it quiet:** `sessionLine(...)` returns at most one line per session, in priority order: low energy, then race loading, then the eve of a long session, then fuelling on the way, then protein. More only in detailed mode.

**Tests:**
- the carb bands at their edges;
- protein counts only complete days;
- the low-energy offer appears for a male wearer with `ateTooLittle` in a heavy week;
- the one-line cap.

### P6: links to the rest of the app (spec, mostly not tonight)

| Item | Change | Effort | Migration |
|---|---|---|---|
| Goals page vs Studio | Weight through `WeightGoalSource` (P3.1). An active Studio plan shows its goals on the Goals page as rows read from the plan (no copy). The race tile pre-fills from an open running goal. | M | no |
| Sleep need and debt | `morningOffer` gains a `sleepDebt` input (`SleepDebtRead.check`, SC/SleepDebtRead.swift:48: 3 nights, ≥30 min) giving an offer to move a key session. A new soft scheduler rule: a hard session ends at least 120 min before the usual bedtime (`UsualSleepWindow`, passed into `StudioAvailability`). Source: Stutz 2019, Sports Med 49:269. | M | no |
| Journal | Alcohol, stress or illness entries become offer reasons (`Because.journalAlcohol`, `.journalStress`; illness keeps the existing comeback offer). Only offers. | S | no |
| WhatWorks | No time-of-day finding exists; use the habit start times. A clear `lateTraining.sleep` finding tightens the bedtime rule. Carbohydrates as in P3.4. | S | no |
| Training Load vs Studio | Move `TrainingLoadLanes.cardioSeries` to SC. The Studio's "this week vs usual" sentence comes from the page's weekly bands. A test asserts the Studio's past form equals the engine's value for each day; align `minimumDays`. | M | no |
| Weekly report and Journey | A finished block and new bests (`BlockReport`) become Journey entries. | M | no |
| Cycle | No phase planning. Logged symptoms (cramps, back_pain, tired; `Strand/Data/CycleReading.swift:51`) become a "lighter today?" offer, like illness. | S | no |
| Coach | `renderPlanOutline` summary goes into `buildContext` (`Strand/AI/AICoach+Context.swift:96`). A weekly review with a proposal as an offer, behind a switch that is recommended on. All explanations already render from core codes without an API key; keep it that way. | S–M | no |

### Build order for tonight

Realistic in one batch round. Use `swift test` in StrandAnalytics, StrandTraining and StrandCore, then one iOS build.
1. `years(changing:from:)` plus `StudioAgeLess.dose/gain` and tests (P2.1).
2. The grid row and plan-page line, the countdown and the basis lines (P2.2, the P2.4 countdown).
3. Weight-loss ample strength at 3 (P3.2 solver part) and `WeightGoalSource` in the core (P3.1).
4. `PlanSafety` energy inputs plus the low-energy lighter-week offer (P3.4.5).
5. `StudioWeightPicture` without the training share: forecast, plateau, hold, plus the 5 % and knee benefit lines (P3.2, P3.3).
6. The nutrition card port (P3.4.1).
7. The coach context outline (P6 coach).

Stays spec:
- the lever plan edit (P2.3, L);
- the weekly pace line (P2.5);
- the answers sheet (P2.4);
- the reasons step and rotation (P2.6, M; possible tonight if time remains);
- the training kcal share;
- the waist line;
- filling AgeLess from Apple Health (needs an owner decision; migration yes, on AI-40);
- all P6 items except the coach context.

Every commit carries `Android-follow-up: <screen>`, since the logic is in the core and the screens follow later. App-target Swift gets reported as compiled under the local Xcode, not the pinned one.

## D. P4 strength for experienced lifters (agent spec)

# P4 spec: strength for experienced lifters (Training Studio)

Read on `feature/training-studio` at b6ad53708. Nothing was edited. Someone else currently has uncommitted edits in `PlanSolverWeek.swift` (`fixedKeyDays` → `anchorsKeyDay`, S25) and `StudioOffersTests.swift`. Leave those two files alone tonight, or rebase onto them.

### Verified state (what exists)

- **`StudioSetup`** (`Studio/StudioPlan.swift:78-108`) is synthesized Codable. Its fields are place, equipment, experience, spare, wanted, avoided, `weightStepKg` (:88), detailed, the two stated running values and `addsStrength`. There is no style, length, superset, rotation or focus field.
- **Strength content** is built in `PlanSolverSeason.makeStrengthSession` (:439-500), which calls `PlanBuilder.draft(plan, …, now: 0)`.
  - The draft is cached by `draftKey = days|emphasis|minutes|weekdays` (:459-461). The phase is not in the key, so the same exercises run in every block and only an emphasis change differs.
  - The conversion at :463-492 throws away `draft.reasons` (focus, spares, chosen; `PlanShaping.swift:72-90`), `draft.slots` and every `supersetId`.
- **Focus** comes only from strength or muscle goal regions (:450-452). The goal's `lifts` are never pinned: `pins()` (:503) reads only `setup.wanted`, and neither the iOS goal sheet nor `StudioCoachBridge` copies lifts into it. `PlanAudit.swift:134-144` still judges a strength goal by those lifts. **This is a bug:** a bench goal can be planned without a bench press.
- **Style (item 1, confirmed missing):** equipment is a hard filter only. `PlanBuilder.rank` (:319-331) puts main lifts in the order barbell, then dumbbell or kettlebell, then machine or cable, then body weight. Accessories are ordered by title alone.
- **Supersets (item 3, confirmed never set):** `StudioExercise.supersetGroup` exists (`StudioSession.swift:180`) and the solver never sets it. Everything downstream already handles it: `GuidedScript.strength` (:160-197, rounds with one rest per round), `StudioMaterialize.routine` (→ `RoutineExercise.supersetId`), `SessionEstimate.seconds` (a pair costs the longer of the two) and the editor's manual join toggle.
- **Weight step (item 4, confirmed):** in the Studio, `weightStepKg` only reaches `PlanRequest.progression`, which the conversion discards. `SessionRegulation.nextSetLoad` (:265) has no caller outside tests. The logger's −/+ uses `TrainingPreferences.weightStep(for:)` (`Strand/Data/TrainingPreferences.swift:197`) through `WeightIncrement.step`: the barbell gets two of the smallest plates, everything else gets one configured step.
- **Session length:** a strength item is 60 minutes when a strength or muscle goal exists, else 30 (`PlanSolverWeek.swift:483`). There is no wearer preference.
- **Balance (item 5):** there is no push/pull, single-leg, grip or neck rule in the solver, the validator or the audit (finding codes are at `StudioEngineTypes.swift:217-224`). The split templates are balanced by construction (`PlanBuilder.swift:153-214`), but a chest focus adds pushing only.
- **Goals:** `StudioGoal.repeats` (`StudioGoal.swift:67`) lets only races, endurance goals and sports repeat (S21). One strength goal and one muscle goal can sit together, and a strength goal holds up to three lifts.
- **Editor (iOS):** `StudioStrengthEditor` has no swap and no reason per exercise. Its "Add exercise" button does nothing: `StudioSessionSheet.swift:44` never passes `onAddExercise`. The reusable `TrainingExerciseLibraryView` (`Strand/Screens/TrainingExerciseLibraryView.swift:28`, modes `.replace` and `.addToRoutine`, `onPick`) is already there.
- **Catalogue:** it has no paused, deficit or tempo exercises. `TrainingExercise.isUnilateral` exists. The only "neck" entries are stretches and behind-the-neck presses. Grip work is "Farmers Walk" (pattern `.carry`) and the wrist curls.

### Data model (one optional block, old JSON decodes)

```swift
public enum StudioStrengthStyle: String, Codable, CaseIterable, Sendable { case mixed, freeWeights, machines, bodyweight }
public enum StudioSupersetUse: String, Codable, CaseIterable, Sendable { case never, whenShort, often }
public enum StudioRotation: String, Codable, CaseIterable, Sendable { case keep, accessories, accessoriesAndVariants }
public enum StudioSessionLength: String, Codable, CaseIterable, Sendable { case short, standard, long }
public struct StudioStrengthPrefs: Codable, Equatable, Sendable {
    public var style: StudioStrengthStyle?; public var supersets: StudioSupersetUse?
    public var rotation: StudioRotation?; public var length: StudioSessionLength?
    public var focus: [TrainingBodyRegion]?   // without a muscle goal (weak back)
    public var pins: [PlanPin]?               // swaps on the board, keyed like the old planner
}
StudioSetup.strength: StudioStrengthPrefs?    // nil or every field nil = the engine exactly as today
StudioExercise.why: [StudioExerciseReason]?; StudioExercise.slot: PlanPinSlot?; StudioExercise.variant: StudioLiftVariant?
public enum StudioExerciseReason: Codable, Hashable, Sendable {
    case mainLift(TrainingMovementPattern), goalLift(String), focus(TrainingBodyRegion), spares(BodyCare.Part),
         chosen, style(StudioStrengthStyle), rotated, pairedForTime }
public enum StudioLiftVariant: String, Codable, CaseIterable, Sendable { case paused, slowLowering, deficit }
```

- Optional properties are encoded with `encodeIfPresent`, so today's plans and today's `PlannedDay.detail` strings stay byte-identical. No row churn.
- The builder fills each preference from one core function, `StudioStrengthPrefs.recommended(goals:experience:place:week:)`, which is the coach's recommendation. The wearer can override every field.
- `StudioCoachBridge` (StrandCore, ~:440) parses `style`, `supersets`, `rotation`, `session_length` and `focus_regions`. Add them to the `CoachStudioTools` schema as well.

**Analysis migration required: no.** Plans and preferences are inputs, and the reasons describe the input.
- Variants are lighter than the plain lift, so the athlete model's best e1RM over 84 days cannot rise from them (`AthleteModel.swift:322`).
- The per-session trend in `sessionBests` will show dips on variant days. That is accepted; say it in the notes.

### Per item

#### 1. Training style (M)
- **Core:**
  - `PlanRequest.style: StudioStrengthStyle?` (default nil, so the old planner is untouched). `rank` gets one table per style, still behind the reviewed-first rule.
  - **Free weights:** barbell 0, dumbbell or kettlebell 2, cable 4, machine 5, body weight 6, for every slot.
  - **Machines:** machine 0, cable 1, smith 2, dumbbell 3, barbell 4, body weight 6.
  - **Body weight:** body weight or pull-up bar 0, band 1, dumbbell 3, others 9.
  - **Mixed:** main lifts as free weights, accessories as machines.
  - nil keeps today's order. Equipment stays the hard filter, and spared parts still use `gentleRank` first.
- **Recommended:** home or outside gives body weight, a beginner in a gym gets mixed, anyone else in a gym gets free weights.
- **iOS:** see the builder section below.
- **Tests:** a machines setup takes the machine variant for every pattern the catalogue covers; with nil the plan equals the golden fixture.

#### 2. Rotation between blocks (M)
- **Core:**
  - `PlanRequest.rotation: (index: Int, variants: Bool)?`. When set, each non-pinned accessory slot and each second or later weekly occurrence of a main pattern takes candidate number `index % min(3, count)` instead of the first one.
  - These stay fixed: the first occurrence of every main pattern, goal lifts and pins.
  - In `makeStrengthSession`, `index` = the phase index (or `weekIndex / planStabilityWeeks` (8) in a single-phase plan). `draftKey` gets `|r\(index)` only when rotation is on, so old plans keep their key.
  - Variants (`accessoriesAndVariants`) go on the second weekly occurrence of squat, hinge or push in non-peak phases. Never in realization, peak, taper or race (specificity).
    - Paused: tempo "2-2-1-0".
    - Slow lowering: tempo "4-0-1-0".
    - Deficit: hinge only, carried as a note.
  - `StudioMaterialize` writes the set's tempo and a note key.
- **Sources:**
  - Fonseca 2014 (JSCR 28:3085): varied exercises gave more complete quadriceps growth.
  - Kassiano 2022 (JSCR 36:1753): some variation helps, excessive variation does not.
  - Baz-Valle 2019 (PLoS One 14:e0226989): random variation compromised outcomes and raised motivation.
  - Schoenfeld 2015 (Sports Med 45:577): repetition durations of 0.5 to 8 s grow muscle alike.
  - Wilk 2021 (Sports Med 51:1629): tempo review.
  - Verify the DOIs into science.md §6 before quoting.
- **iOS:** a "New this block" chip, plus the variant line on the row.
- **Tests:**
  - Main lifts are identical across phases while accessories differ between phase 0 and 1.
  - With rotation `keep` or nil, the plan equals the golden fixture.
  - Every variant session passes `testValidatorRepairsNothingTheSolverWrote`.

#### 3. Supersets (M)
- **Where:** pair inside `PlanBuilder.draft` **before** `trim` (:509). Otherwise trim has already cut the accessories that pairing would have saved. `PlanRequest.supersets: StudioSupersetUse?` (nil = never).
- **Which pairs (deterministic, scanned from the last accessory upward):**
  - Antagonists: horizontal push with horizontal pull, vertical push with vertical pull, elbow flexion with extension, knee extension with flexion.
  - Non-competing: an upper accessory with calf raise or trunk work, shoulder isolation with trunk.
- **Never paired:**
  - Two leg-dominant compounds.
  - A hinge or carry with any pull (both tax the grip).
  - A main lift in a strength dose (reps ≤ 6 or RIR at or below the strength midpoint). It keeps its full rest: Schoenfeld 2016, JSCR 30:1805, 3 min beat 1 min in trained men.
  - Anything on a spared part.
- **When:**
  - `whenShort`: pair only while `SessionEstimate.seconds` is over the budget, and stop once it fits.
  - `often`: every eligible pair, from the start.
- **Rest:** both exercises carry `max(restA, restB)`, at least 90 s. `GuidedScript` already rests once per round. Reason `.pairedForTime`.
- **Conversion:** `supersetId` becomes a group number.
- **Time saved:** `SessionEstimate` already prices it, and typical accessory pairs save about 35 to 50 %.
- **Sources:**
  - Robbins 2010 (JSCR 24:2632; review JSCR 24:2873): paired sets kept volume load in about half the time.
  - Weakley 2017 (Eur J Appl Physiol 117:1877): supersets are more time-efficient and feel harder.
  - Zhang 2025 (Sports Med, meta-analysis): chronic outcomes similar. Mark the figures UNVERIFIED until read.
  - Iversen 2021 (Sports Med 51:2079): already the source for the 30-minute item.
- **Recommended:** `whenShort` for every new plan.
- **Tests:**
  - At 30 minutes with `whenShort`, the session keeps more accessories than today and fits the budget.
  - A strength-dose main lift is never grouped.
  - A hinge is never paired with a row.
  - The guided script alternates the pair.
  - nil equals the golden fixture.

#### 4. Weight steps per equipment (M, core S)
- **Core:**
  - `WeightSteps: Codable, Equatable { barbellKg?, dumbbellKg?, machineKg?, kettlebellKg?, cableKg? }`.
  - Extend the **one** resolver, `WeightIncrement.step(equipmentIds:platePairsKg:steps:fallbackKg:)`. The barbell class keeps two of the smallest plates; every other class uses its own step, else the fallback.
  - Defaults: dumbbell 2 kg / 5 lb, machine 5 kg / 10 lb, kettlebell 4 kg / 9 lb, cable 2.5 kg / 5 lb.
- **Where it lives:** in Training settings beside the plates (keys `training.weightSteps` and `.imperial`). Steps belong to the equipment, not to a plan.
  - `TrainingPreferences.weightStep(for:)` passes it on, and any future `nextSetLoad` caller and `TestWeekCheck` read the same function. That keeps it one readout of one fact.
  - `StudioSetup.weightStepKg` stays, for decoding only.
- **iOS:** a "Weight steps" group in Settings › Training. Values in the wearer's unit, never kg only.
- **Tests:** a resolver table per class in kg and lb; the barbell result is unchanged (existing `WorkoutEntryTests:47`).

#### 5. Balance (S/M)
- **Core:** one reader, `PlanAudit.strengthBalance(week:) -> (push, pull, singleLegSets)`, counted in weekly hard sets by primary pattern; single-leg = lunge pattern or `isUnilateral` lower-body work. Two new audit codes, severity `.info` (so no plan is repaired and `testAuditRaisesNoNoticeTheSolverForbids` holds):
  - `pushPullUneven` when pull < 0.8 × push.
  - `noSingleLegWork` when a week has two or more leg sessions and zero single-leg sets.
- **Solver:** only with prefs set (focus or supersets), a chest focus also adds a horizontal pull. It becomes that focus's antagonist pair.
- **Sources:**
  - Kolber 2009 (JSCR 23:148) and Kolber 2010 (JSCR 24:1696): recreational lifters lean toward the front of the shoulder. Observational, so the 0.8 is a NOOP default; say so.
  - Speirs 2016 (JSCR 30:386): unilateral and bilateral squats give similar strength gains, which is why single-leg work is an info, never an order.
- **Grip and neck stay spec:** the catalogue has no neck strengthening work, and grip belongs with climbing in S24 point 3.
- **iOS:** one line in `StudioAuditView` and two texts in `StudioFindingText`.
- **Tests:** codes fire on a hand-built push-heavy week; every persona plan is silent.

#### 6. More strength goals, focus without a muscle goal (S)
- **Core:**
  - `pins()` pins the lifts of every strength goal in rank order, then `prefs.pins`, then `wanted`. Fixes the bug above.
  - `StudioGoal.repeats` adds `.strength`: a dated lift goal beside an open one. This changes S21 and needs a decision entry. Emphasis still follows the first strength goal.
  - `plan.focus` = goal regions ∪ `prefs.focus`.
  - The audit holds a focus region to at least `regionHardSets(r).lowerBound` and words it through the existing `regionUnderTarget`.
- **iOS:** the second strength tile repeats; the builder gets an "Extra work for" chip row.
- **Tests:**
  - A goal lift appears in at least two sessions a week, so `goalCoverage` reaches 1 at two or more sessions.
  - Back focus with a health goal adds a vertical pull on upper days.
  - Old stacks decode.

#### 7. Session length (S)
- **Core:** `StudioConstants.strengthSessionMinutes` = short 40, standard 60, long 80 (NOOP; volume per week matters, per-session length does not: Schoenfeld 2019, J Sports Sci 37:1286). At :483, `size = prefs.length.map(minutes) ?? (heavy ? 60 : 30)`. Day caps still bind.
- **Recommended:** short when the usual day has 45 minutes or fewer.
- **Tests:** short gives 40-minute items; nil equals the golden fixture.

#### 8. Swap, library, "why" (M/L)
- **Core:**
  - The conversion keeps `draft.reasons` and `slots` as `why` and `slot`, adding `.mainLift` and `.goalLift`. Accessories with no reason read "Supports the main lifts".
  - `StudioSwap.options(for:session:setup:catalogue:held:)` wraps `ExerciseSwap.suggestions` (`ExerciseSwap.swift:57`) with equipment, style order, avoided, spared and exercises already in the session.
  - `StudioPlan.swapping(entryId:sessionId:week:to:scope:)` takes `.thisWeek` or `.wholePlan`. The whole-plan scope rewrites the same slot in every template and override, and writes the `PlanPin` so a rebuild keeps it.
  - `StudioExerciseWhy.lines(…)` is the one reader for chips and the sheet.
- **iOS:**
  - Leading swipe "Swap" opens `StudioSwapSheet`: same movement first, "Browse all exercises" opens `TrainingExerciseLibraryView(mode: .replace)`.
  - Wire "Add exercise" to `.addToRoutine`.
  - A reason chip under each name; tapping it opens the "Why this exercise" sheet.
- **Tests:**
  - A swap with whole-plan scope survives a rebuild.
  - Options never offer an avoided exercise or one outside the equipment.
  - An old plan (`why` nil) still yields a reason line.

### Builder: "Your strength sessions" (iOS, M)

This goes on the body card. It appears only when the plan holds strength. All controls are Forge segmented pickers and chips, using ForgeFont and ForgeColor tokens. No nested type named like a property wrapper.
- Simple mode shows style, length and focus.
- Detailed mode also shows supersets and rotation.

### Strings (English)

- **Builder**
  - "Your strength sessions", "The coach suggests these. Change anything you like.", "Recommended for you"
  - "How you like to train": "Mixed", "Free weights", "Machines", "Body weight"
  - Style captions:
    - "Main lifts with a barbell or dumbbells, the extras on machines and cables."
    - "Barbell and dumbbells first; machines only where nothing else fits."
    - "Machines and cables first: guided, quick to set up, easy to load in small steps."
    - "Your own body first; harder variations and more repetitions instead of more weight."
  - "Session length": "Short", "Standard", "Long", "About \(n) minutes"
  - "Supersets": "Never", "When time is short", "Often", "Two exercises that do not compete, done back to back. It saves time; the hard sets stay the same."
  - "Exercises between blocks": "Keep them", "Change the extras", "Change extras and variations", "Main lifts stay, so you can see them grow."
  - "Extra work for", "Adds one exercise for each region on the days that train it."
- **Reasons and the "why" sheet:** "Why this exercise", "Main lift", "Your goal lift", "Extra work for \(region)", "Gentler on your \(part)", "Your choice", "Fits how you like to train", "New this block", "Paired to fit your time", "Supports the main lifts"
- **Variants:** "Paused: hold 2 seconds at the bottom", "Slow lowering: 4 seconds down", "Deficit: stand on a low plate"
- **Swap:** "Swap", "Swap exercise", "Same movement", "Browse all exercises", "Only what I have", "Change it where?", "Only this week", "Every week of the plan", "Never plan this exercise again"
- **Audit:**
  - "Pulling \(pull) and pushing \(push) hard sets a week."
  - "More pushing than pulling this week. A row or a pull-down would even it out."
  - "No single-leg work this week. A lunge or split squat now and then helps both legs keep up."
- **Settings:** "Weight steps", "Barbell", "Dumbbells", "Machines", "Kettlebells", "Cables", "The smallest jump each kind of equipment allows. The barbell uses two of your smallest plates."

### Golden and safety tests

1. **`StudioStrengthGoldenTests`** is committed first, from HEAD.
   - Personas: strength 3-day gym; muscle 4-day; health 2-day home; hybrid; body weight outside; 30-minute busy week.
   - Each is solved with `strength = nil` and encoded with sorted keys into fixtures.
   - Asserts: P4 leaves every fixture byte-identical; `StudioStrengthPrefs()` with every field nil gives the same; materialized row `detail` strings are unchanged.
   - This seeds the persona bank STATE.md lists as next-round item 1.
2. A literal JSON of today's `StudioPlan` decodes, and re-encodes without new keys.
3. Every persona, with every option on, passes `testValidatorRepairsNothingTheSolverWrote` (S15).

### Old planner: strength features the Studio would lose

From inventory.md:
- **Covered by this package:**
  - Swap sheet and pins (3.22, 2.23) → item 8.
  - Reason pills (3.4, 3.30) → item 8.
  - Upper or lower lean (3.12) → item 6 focus.
  - Weight step lever (3.14) → item 4.
- **Not covered, needs an owner decision:**
  - Per-routine progression policies (Off, Linear, Double, Greyskull, Time), "Deload after n misses" and "Exclude from automatic progression" (9.40). Studio routines carry no `ProgressionConfiguration`; the logger only prefills last time's weights.
  - Joint-pain swap holds (`ExerciseSwap.held`, 14 days): the Studio never reads them. Pass them as `held` in `StudioSwap` and to the solver's `avoided`. Small.
  - The published programmes (StrongLifts 5×5, Greyskull, …) with A/B rotation (`TrainingRotation`): `StudioSystems` has only three strength systems.
  - The RIR load offer (`nextSetLoad`) is unwired.

### Overnight build order

**Realistic tonight**, each step its own commit. Every commit carries "Analysis migration required: no". iOS commits carry `Android-follow-up: Studio strength prefs, swap and why sheet`.
1. Golden fixtures (S).
2. Data model, decode test and coach bridge (S; also `swift build` in NoopCoreJNI).
3. Goal-lift pins, focus and repeating strength goals (S).
4. Session length (S).
5. Supersets (M).
6. Style (M).
7. Reasons, swap and library, plus the dead "Add exercise" button (M/L).
8. Builder strength section (M).
9. Balance audit (S/M).

Then run the cheap checks (`swift test` in StrandTraining and StrandCore, Tools Python, i18n audit) and one simulator build at the end.

**Stays spec:**
- Rotation and variants (M): needs the season cache change and photo review.
- Weight-step settings UI and the logger wiring (core resolver only if time is left).
- Grip and neck, progression policies, pain holds, more proven strength systems.
- Android: all of it, through the core later.
- Decision entries for the overrides (the next free S numbers after S25): prefs nil means unchanged, and strength goals now repeat.

## E. P7 sports breadth, balance and age (agent spec)

# P7 spec: watts, swimming, multisport, team seasons, sport support, balance and age

Read on `feature/training-studio` (HEAD bb8a5d5d3 plus the uncommitted engine version and persona bank). I changed no files. "Verified" means I read the code at the line given.

### 0. Facts that shape every slice (verified)

- **Power is never stored.**
  - A CPS power meter is decoded (`WhoopProtocol/FitnessSensorDecode.swift:217`, Android `ble/FitnessSensor.kt:155`) and shown live only (`LiveState.sensorPowerWatts`, `Strand/BLE/LiveState.swift:469`).
  - `WorkoutRecordingTimeline` (StrandAnalytics) holds heart rate, distance and elevation, no power.
  - The Health import reads no `cyclingPower`. Android reads no `PowerRecord`. The strap has no power.
- **Swims carry totals only.** `CardioSessionMetrics` (StrandAnalytics `CardioSession.swift:105`) has duration and distance. There are no lap splits, so a habitual CSS is impossible.
- **The athlete model reads runs only.**
  - Critical speed comes from GPS splits (`StrandCore/AthleteModel.swift:519`).
  - `StudioTargetResolver` builds pace bands for running only (`SessionRegulation.swift:173`) and gives `.power` no effort (`:102-105`).
  - Rides and swims get running-ladder content with effort targets (`PlanSolverContent.swift:87-150`, where `cs` is nil unless running).
  - The power editor defaults to a fixed 180–210 W (`StrandiOS/Forge/Studio/StudioStepSheet.swift:131`).
- **`StudioGoal.sport` is read by nothing in the engine.** It is only rendered for the coach (`StudioCoachBridge+Render.swift:373`).
  - Every sport gets the same demand: 2 strength, 1 mobility, 1 easy endurance (`PlanSolverWeek.swift:176-182`).
  - Every sport gets the same six mobility drills (`PlanSolverContent.swift:209`).
- **Played days.**
  - `setSportDays` writes fixed sessions with family `.other` and effort `.steady` (`StudioPlan.swift:68-74`).
  - All of them anchor key days (`StudioSession.anchorsKeyDay`, `StudioSession.swift:273`).
  - Nothing tells a match from a training.
- **No age reaches the solver.**
  - `StudioRequest` has no age (`StudioEngineTypes.swift:131-153`).
  - The solver calls `maintenanceDose(age: nil)` in `PlanSolverWeek.swift:93` and `PlanSolverSeason.swift:148`.
  - `PlanSolver.swift:85` and the iOS `StudioController.swift:60` build `ValidationContext` without age.
  - The coach path does pass the profile age (`Strand/AI/CoachStudioTools.swift:29-38`, `repo.coachProfile().age`, where 0 means unknown).
  - The audit already reads `context.age` (`PlanAudit.swift:153`). `StudioConstants.maintainStrength(age:)` switches at 60 (`StudioConstants.swift:83`).
- **Other gaps.**
  - There is no balance rule anywhere.
  - `twoEnduranceSports` is raised whenever two endurance families meet a race (`StudioGoal.swift:235-238`), so a triathlon is a conflict today.
- **Catalogue (1324 entries) has usable support moves.** Farmers Walk `exdb:2133`, Wrist Roller `exdb:0859`, Band Wrist Curl `exdb:1016`, Pull Up (Neutral Grip) `exdb:0651`, Chin-Up `exdb:1326`, Band Horizontal Pallof Press `exdb:0979`, Cable Twist `exdb:0243`, Dumbbell Step-Up `exdb:0431`, Barbell Lateral Lunge `exdb:1410`, Band Reverse Fly `exdb:0993`, Medicine Ball Chest Pass `exdb:1302`, Barbell Jump Squat `exdb:0053`, Balance Board `exdb:0020`, Dead Bug `exdb:0276`.
- **Catalogue gaps.** There is no dead hang, Nordic curl, tandem stance or sit-to-stand. These become `StudioDrill` keys.
- **Android has no Studio UI yet.** `screen-map.json` maps `training-studio` to `ForgeTraining*.kt`. Every iOS Studio commit carries `Android-follow-up:`. Core work reaches Android through `NoopCoreJNI`.

### Rules for all slices

- **Decoding.**
  - Every new stored field is Optional, because synthesized Codable needs that for older JSON (the pattern `WorkoutRecordingTimeline` already follows).
  - New enum cases (`StudioReason`, `StudioTarget`, `StudioGoal.Kind`/`Sport`, `StudioStep.Role`, `StudioGoalOutlook.Measure`, `StudioFinding.Code`, `StudioPhase.Kind`) decode old JSON unchanged.
  - An older app cannot read a newer plan. This is accepted, as with any feature.
  - Each slice adds a test that decodes a pinned pre-slice plan JSON.
- **Engine version.**
  - A slice that changes any persona golden bumps `StudioEngine.version` (2 in the working tree) and rewrites with `NOOP_WRITE_PERSONAS=1`.
  - Additive slices must leave all eight goldens byte-identical. The test is the bank itself.
  - Slice 6 changes `over60` on purpose.
- **Offers and wording.**
  - Everything new is an offer or a soft rule unless it is listed as hard. There are no streaks and no cycle input.
  - Never say "optimal", and never promise fewer falls or injuries (science.md topic 11e, §9.2 rule 7).
  - Simple mode shows effort words. Watts, pace per 100 m and CP appear only in detailed mode and on the athlete profile.
- **Analysis migration required.**
  - **Yes** for slices 1 and 2: `criticalPower` and `criticalSwimSpeed` are new stored derived values in `athleteProfile`. They ride on the unreleased AI-40 inside the existing `RebuildStep.athleteModel`, with no second bump.
  - If 13.1 ships before them, they ride on the next recipe as its one bump.
  - Power readings, CSS test times and plans are inputs.
  - **No** for slices 3 to 6 (planning only).

---

### Slice 1. Cycling with critical power (L overall)

**1a Stored inputs (M).**
- `WorkoutRecordingTimeline.power: [PowerReading]?` with `PowerReading { seconds: Double, watts: Int }`, at most 1 Hz, 0...2500 W. Add a `recordPower(_:at:)` beside `recordHeartRate` and an `isValid` clause.
- iOS writes it where heart rate is written (`Strand/App/AppModel.swift:1775`) from `live.sensorPowerWatts`. Android writes it from `FitnessSensor`.
- Health import: read `HKQuantityTypeIdentifier.cyclingPower` samples of imported rides (iOS 17+, a new read permission listed in the Health settings screen) and Health Connect `PowerRecord`. Store them as the same per-workout power series.
- Also stated: `StudioSetup.statedCriticalPowerW: Int?`, entered only through `effectiveProfile` and never over a measured value (the S20 pattern).

**1b Model (M).**
- `AthleteProfile.criticalPower: StudioEstimate?`, in watts.
- `AthleteModel.criticalPower(rides:maxHeartRate:today:)` mirrors `criticalSpeed`:
  - Best mean power per 2–15 min bucket in the last `csWindowWeeks`.
  - Near-maximal gate: end heart rate ≥ `csNearMaxHRFraction`·HRmax, and quarters ≥ `csEvenPaceShare`·mean.
  - Linear work-time fit W = CP·t + W′ with the same gates (`csMinEfforts`, duration ratio, R², SE).
  - Plausible ranges: CP 50–600 W, W′ 3–40 kJ (NOOP).
- New constant `cpUseWPrimeFromHabitualData = false` (hard). W′ is never stored for planning.
- A stated value enters as `.personal`, band −8 %/+5 % (NOOP). A measured fit wins.
- Sources:
  - Monod & Scherrer 1965 (Ergonomics 8:329-38)
  - Hill 1993 (Sports Med 16:237-54)
  - Jones et al. 2019, "The maximal metabolic steady state: redefining the gold standard" (Physiol Rep 7:e14098)
  - Karsten 2015, 2017; Muniz-Pumares 2019 (all science.md §7)

**1c Targets and solver (M).**
- `StudioTarget.criticalPowerShare(low:high:)`.
- Resolver table `criticalPowerShare`: Coggan's levels (Allen & Coggan, *Training and Racing with a Power Meter*) mapped onto CP as NOOP, treating CP ≈ FTP:

| Effort | Share of CP |
|---|---|
| recovery | 0.40–0.55 |
| easy | 0.56–0.75 |
| steady | 0.76–0.87 |
| tempo | 0.88–0.94 |
| threshold | 0.95–1.00 |
| hard | 1.06–1.20 |
| sprint | 1.21–1.50 |

- `effort(ofCriticalPowerShare:)` cut points: 0.56, 0.76, 0.88, 0.95, 1.03, 1.21.
- `easyCeilingFractionOfCP = 0.75`, NOOP, labelled so.
- `.power(low,high)` reads its effort against CP when it is known; that fixes easy-share counting of coach-written watt plans.
- `SolverContent.target` uses CP shares for cycling when CP exists.
- Fallback order: CP → heart-rate reserve band → effort words. This is the existing path, unchanged.
- The step sheet's default band comes from CP and the step's effort.
- New outlook `Measure.criticalPower`: `now` = CP, `expected` nil.
- CP field-test offer in test weeks for ride goals with recorded power: "3, 7 and 12 minutes hard, 30 minutes easy between" (Karsten 2017).

**Strings.**
- "Cycling power"
- "The power you can hold for a long time, from your hardest rides."
- "From what you told us"
- "Hold %lld to %lld watts"
- "Power test: three hard efforts"
- "Ride hard for 3, 7 and 12 minutes, with 30 easy minutes between."
- Simple mode keeps "Easy: you can talk".

**Tests.**
- Synthetic rides with three injected CP values, each recovered within 2 %.
- Refusals: too few efforts, uneven efforts, low heart rate.
- A stated value never beats a measured one.
- Each band's middle reads back as its own effort.
- An old timeline without power decodes.
- New persona `riderPower`: cycling endurance, measured CP 250 W, four days.
- `cyclist` unchanged.

**Dependencies.** 1a before 1b. 1c can ship first on the stated value.

### Slice 2. Swimming (M to L)

**Model.**
- `AthleteProfile.criticalSwimSpeed: StudioEstimate?`, in m/s.
- Source: a 400/200 test stored in the existing field-test store that `AthleteModelPass` reads (`FitnessFieldTests.stored()`, `AthleteModelPass.swift:156`).
- CSS = 200 / (t400 − t200). Valid only if t400 > 2·t200 and 0.5 ≤ CSS ≤ 2.0. `.measured`, trusted 8 weeks, then the band widens.
- `StudioSetup.poolLengthM: Int?` (25 default, or 50).
- `StudioEndurance.water: StudioSwimWater?` (pool, openWater). This lives in StrandTraining because StrandCore's `SwimWater` cannot be imported there.
- `StudioStep.Role.drill`.
- Sources:
  - Wakayoshi 1992 (Eur J Appl Physiol 64:153-7)
  - Wakayoshi 1993 (Int J Sports Med 14:368-72)
  - Dekerle 2002 (Int J Sports Med 23:93-8)
  - Dekerle 2005 (IJSM 26:524-30): CSS sits slightly above MLSS for many swimmers, hence the threshold band below.

**Targets.** Share of CSS (NOOP):

| Effort | Share of CSS |
|---|---|
| easy | 0.80–0.88 |
| steady | 0.88–0.93 |
| tempo | 0.93–0.97 |
| threshold | 0.97–1.01 |
| hard | 1.02–1.08 |

- Pace is shown per 100 m. A new `StudioTarget.cssShare(low:high:)`, resolved for swimming only.
- `StudioDuration` reads CSS pace for `.meters` swim steps instead of the 2:00/100 m default (`PlanAudit.swift:391`), so the validator and the audit agree (S15).

**Builder `SolverContent.swim`.**
- Pool sessions:
  - Warm-up 200–400 m easy.
  - Technique 4–8 × 25/50 m drills (catch-up, single arm, fingertip drag, kick with board, side kick, sculling), 15–20 s rest.
  - Main set by phase:
    - base: steady 100–400 m repeats
    - build: 8–15 × 100 m at threshold, 10–20 s rest
    - peak: 3–4 × 400 m at threshold
  - Cool-down 100–200 m.
- Lengths are rounded to pool multiples.
- Beginners: drills are at least one third of swim time (NOOP).
- Open water: time-based steps, effort words only, cue "sight every 6 to 9 strokes" (NOOP).
- A swim test is offered in test weeks for swim goals.
- New title `StudioSessionTitle.technique` ("Technique swim").

**Strings.**
- "Swim pace"
- "%@ per 100 m"
- "Swim test: 400 m, then 200 m"
- "Swim each as fast as you can hold evenly. Rest 5 to 10 minutes between."
- "Your 400 m time"
- "Your 200 m time"
- "Pool"
- "Open water"
- "Pool length"
- "Technique swim"
- Drill names, for example "Catch-up drill".

**Tests.**
- CSS formula and its refusals.
- Pool sets land on whole lengths.
- Duration agreement between solver and validator.
- New persona `swimmer`: swim endurance, CSS 1.1 m/s, 25 m pool, three days.

**Dependencies.** None. It shares the resolver pattern with slice 1.

### Slice 3. Triathlon and duathlon (L)

**Model.**
- `StudioGoal.multisport: Multisport?` with these formats:

| Format | Legs |
|---|---|
| triSprint | 750 m / 20 km / 5 km |
| triOlympic | 1.5 / 40 / 10 km |
| triHalf | 1.9 / 90 / 21.1 km |
| triFull | 3.8 / 180 / 42.2 km |
| duSprint | 5 / 20 / 2.5 km |
| duStandard | 10 / 40 / 5 km |

- The goal is kind `.race` with family nil.
- `StudioSession.brickAfter: String?` holds the id of the ride a run directly follows. `countsTowardDayLimit` is false for it (extends the S13 reader). There is no new `PlannedDay.Family`, because that type is shared and stored.
- The validator keeps a brick run on its ride's weekday, otherwise it clears the link (`.repaired`).

**Solver.**
- A multisport race expands into one demand per leg family. Shares of the weekly endurance minutes (NOOP, from race-time shares and coaching practice):
  - sprint and Olympic: swim 0.20, bike 0.45, run 0.35
  - half and full: 0.15, 0.55, 0.30
  - duathlon: bike 0.50, run 0.50
- Peak weeks (NOOP): sprint 300, Olympic 420, half 600, full 780 minutes. These are still capped by availability and growth.
- Long sessions (NOOP):
  - ride: 60 / 120 / 180 / 300 min
  - run: 45 / 75 / 105 / 150 min
  - swim: 1000 / 2000 / 2500 / 3800 m
- Bricks (NOOP): one a week in build and peak, every second week in base.
  - Run part 10–20 min for sprint and Olympic, 20–40 min for half and full.
  - In peak, the last 5 to 10 minutes are at race effort.
  - A brick is the key long session; the heavy-legs rules apply.
  - Sources: Millet & Vleck 2000 (Br J Sports Med 34:384-90); Hue 1998 (Eur J Appl Physiol 77:98-105). The evidence is thin, so a brick is a soft rule.
- `taperDays(multisport:)`: 7–10 days for sprint and Olympic, 10–14 for half, 14–21 for full (Bosquet 2007).
- `maxHardEnduranceSessions` counts across all three sports, unchanged.
- `twoEnduranceSports` is not raised for a race's own legs.
- Outlook: coverage per leg, with no predicted time.

**UI.**
- The race detail gets "Race type": Run, Ride, Swim, Triathlon, Duathlon, then the format.
- New tile `Tile(kind: .race, multisport: true)` after the race tile.
- The board joins a brick as "Ride, then run".

**Strings.**
- "Triathlon"
- "Duathlon"
- "Sprint"
- "Olympic"
- "Half distance"
- "Full distance"
- "Ride, then run"
- "Run straight off the bike, easy at first."
- "Swim %lld %%, ride %lld %%, run %lld %% of your time"

**Tests.**
- Leg shares within ±5 % over build weeks.
- A brick never splits across days.
- No `twoEnduranceSports` for a triathlon.
- Taper length by format.
- S15: no validator repair.
- New personas `triOlympic` (16 weeks out, six days, CSS and CP stated) and `duathlon`.

**Dependencies.** Slices 1 and 2 for the targets. It also works with effort words.

### Slice 4. Team sports and athletics (M)

**4a Match days (S to M).**
- New `StudioReason.matchDay` on fixed sport sessions.
- `setSportDays(..., matchDays:)`, with the question "Which of these are matches?". Old plans have no match days, so `footballer` stays unchanged.
- Rules:

| Rule | Kind | Detail |
|---|---|---|
| MD−1 | soft | at most easy, at most 30 min, no strength except mobility |
| MD+1 | soft | recovery only: mobility or easy for at most 30 min, no strength, nothing hard |
| Heavy legs before a match | soft 72 h, hard 48 h | the hard part already holds through `anchorsKeyDay` |
| Two matches in a week | soft | one maintenance strength session, on MD+2 |

- The MD−1 and MD+1 rules are solver weights of 0.1 each.
- New audit notices `.matchEveTooHard` and `.matchRecoveryShort`.
- Sources:
  - Malone et al. 2015 (IJSPP 10:489-97): load lowest on MD−1.
  - Nédélec et al. 2012 (Sports Med 42:997-1015): about 72 h to recover after a match.

**4b Season (M).**
- `StudioGoal.seasonStart: String?` and `seasonEnd: String?`.
- New `StudioPhase.Kind` cases `.offSeason`, `.preSeason`, `.inSeason`, used when the primary goal is a sport with dates:
  - off-season: 2 weeks of easy, active rest, then general base
  - pre-season: 6 weeks before `seasonStart`, strength intensification and 1–2 conditioning interval sessions a week
  - in-season: strength maintenance of 1 session a week (Rønnestad, Nymark, Raastad 2011, JSCR 25:2653-60), extra conditioning only with fewer than two played days
- Mid-season breaks are left to the wearer's dates.

**4c Athletics.**
- `Sport` gains `athleticsSprintJump`, `athleticsThrows`, `rugby`, `handball`, `volleyball`, `hockey`. Distance events stay running races.
- Sprint and jump support: power strength with jump squat `exdb:0053`, plus a plyometric block of 40–100 ground contacts by experience. The contact count is NOOP, UNVERIFIED against NSCA.
- Throws: medicine ball throws `exdb:1302`/`exdb:1353` and rotation.

**Strings.**
- "Match"
- "Which of these days are matches?"
- "Season starts"
- "Season ends"
- "Pre-season"
- "Season"
- "Off-season"
- "Light day before the match"
- "Recovery day after the match"

**Tests.**
- No hard session on MD−1 or MD+1 in any strategy when time allows.
- Season phases line up with the dates.
- `footballer` is unchanged.
- New persona `footballSeason`: matches Saturday, training Tuesday and Thursday, season dates.

### Slice 5. Climbing, combat sports, golf, hiking and more (M)

- **New core table `StudioSports.swift`.** `StudioSportProfile` per `Sport` holds:
  - strength focus patterns
  - preferred catalogue ids
  - mobility drill keys
  - conditioning kind (none, intervals, long easy)
  - support endurance family
- **Profiles:**
  - Climbing: vertical pull `exdb:0651`/`exdb:1326`, grip `exdb:2133`/`exdb:0859`/`exdb:1016`, push as the antagonist, core `exdb:0276`. Shoulders and hips get mobility. There is no finger-board loading (NOOP: the wall trains the fingers).
  - Combat (`martialArts`): full-body power, grip, rounds conditioning `.hiit` 3–5 × 3 min hard with 1 min easy (NOOP), medicine ball.
  - Golf: anti-rotation and rotation `exdb:0979`/`exdb:0243`, single leg `exdb:0431`, thoracic and hip drills. Walking is the support endurance.
  - Hiking: step-ups, lateral lunge `exdb:1410`, calf raises, Farmers Walk, a long weekend hike growing by `singleSessionCap`.
  - Skiing: eccentric and lateral legs, core.
  - Tennis and padel: lateral work, rotation, shoulder `exdb:0993`, short intervals.
- **Mechanism.**
  - Sessions serving a sport goal get the profile's ids as wanted exercises for that session only; `setup.wanted` is unchanged.
  - Mobility uses the profile's drill keys instead of the fixed six.
  - Pre-season adds the conditioning kind.
  - New reason `.sportSupport`.
  - Audit: at least one third of the sport's support hard sets fall in its focus patterns (NOOP), otherwise a notice.
- **Strings:**
  - "Pulling strength and grip for climbing"
  - "Rotation and a steady stance for golf"
  - "Legs and carrying for long hikes"
  - "Power and rounds for your fights"
  - "Footwork and rotation for your racket sport"
- **Never** "prevents injuries".
- **Tests.**
  - Every profile id exists in the catalogue (a test against `BundledExerciseCatalog`).
  - A climbing plan holds a pull and a grip move each strength week.
  - New personas `climber` (Tuesday and Friday at the wall, three free days) and `hiker`.
- **Dependencies.** 4a for the played days. Before translations, P8's names check must cover the new ids.

### Slice 6. Age, balance and fall prevention (M; build first)

**Age.**
- `StudioRequest.age: Int?`. The request is not Codable and the default is nil.
- The iOS builder and `StudioController` read `coachProfile().age` the way `CoachStudioTools.swift:29-30` does.
- `PlanSolverWeek.swift:93`, `PlanSolverSeason.swift:148`, the `ValidationContext` at `PlanSolver.swift:85` and `StudioController.swift:60` get the age.
- `PlanSafety.limits(…, age:)` is used as on the coach path.
- Age is not stored in the plan. The audit reads it at read time.
- Effect: from 60 the strength maintenance dose is two sessions of two sets (already in the constants), so `over60`'s golden changes. Engine bump.

**Balance.**
- New `StudioGoal.Kind.balance`: tile "Steady on my feet", shown to everyone.
- From 65, when no balance goal is in the stack, the goal card offers it once: `StudioSetup.addsBalance: Bool?` (nil means not asked), following S23.
- A yes or a balance goal plans balance blocks on 3 days a week, 15–20 min each, beside the two strength days (WHO 2020).
- Representation: family `.mobility`, so the block does not count toward the day limit (S13), plus new reason `.balance` and Otago drill keys:
  - `knee-bend`, `backward-walk`, `walk-and-turn`, `sideways-walk`, `tandem-stand`, `tandem-walk`, `one-leg-stand`, `heel-walk`, `toe-walk`, `heel-toe-walk-back`, `sit-to-stand`, `stair-walk`
  - strength moves `heel-raise` and `toe-raise`
- Four levels: supported, then less support, then longer holds, then eyes elsewhere. The plan offers to step up every 4 weeks, as an offer only. Feedback-led steps wait for P1.
- The cue "Stand next to a counter or a sturdy chair" is on every block.
- Coverage: balance days out of 3, and strength days out of 2.
- New notice `.balanceDaysShort` when a wearer aged 65 or over with a health or balance goal has fewer than 3 days.

**Sources.**
- Campbell AJ et al. 1997 (BMJ 315:1065-9)
- Robertson MC et al. 2002 (JAGS 50:905-11)
- Sherrington C et al. 2019, Cochrane CD012424: balance and functional exercise reduce the rate of falls, rate ratio about 0.76, and multiple types about 0.66. Verify the numbers before quoting them; they are never shown to the wearer.
- Sherrington 2017 (BJSM 51:1750-58)
- Bull 2020 (WHO)

**Must not claim.** "Fewer falls" or any percentage for the wearer. The allowed wording is "Recommended by the WHO for people over 65".

**Strings.**
- "Steady on my feet"
- "Add balance work?"
- "Three short sessions a week, 15 to 20 minutes, at home."
- "Balance"
- "Stand next to a counter or a sturdy chair."
- "Recommended by the WHO for people over 65."
- "Ready for the next level?"

**Tests.**
- Age 67 gives a maintenance dose of 2×2.
- Without age, plans are unchanged.
- The balance offer appears only from 65 and only once.
- Three balance days fit without breaking the day limit.
- No validator repair.
- `over60` rewritten (persona age 67 reaches the solver).
- New persona `golfer68`: golf on Wednesday and Saturday, balance yes.

### Order over the next rounds

1. **Round 3 (small, safe).** Slice 6 (age wiring, balance; engine bump) and 4a (match days, additive).
2. **Round 4.** Slice 5 (sport profiles; needs a P8 check of the new ids), 4b (season phases) and 4c.
3. **Round 5.** Slice 1c (CP targets on a stated value), 1a (recording and Health power), 1b (the fit; analysis migration yes, on AI-40 if unreleased).
4. **Round 6.** Slice 2 (CSS, swim builder; migration yes, same rider).
5. **Round 7.** Slice 3 (multisport and bricks), last, because it composes slices 1 and 2.

Each round:
- one persona rewrite with an engine bump where goldens move;
- `swift test` in StrandTraining and StrandCore, plus `swift build` in NoopCoreJNI;
- `Android-follow-up:` lines for the Studio screens;
- new strings through the Xcode catalogue build.

Effort: slice 1 L, slice 2 M to L, slice 3 L, slice 4 M, slice 5 M, slice 6 M.

### Open points for the owner

- CP ≈ FTP for a stated value, the Coggan-on-CP mapping, the CSS bands, the triathlon shares and the plyometric counts are NOOP choices, labelled so. They are worth a science.md entry before slices 1 to 3 are built.
- The Health `cyclingPower` read permission adds a prompt.
- Whether balance becomes a ninth goal kind, as proposed here, or only the 65+ offer.

Files to touch: `Packages/StrandTraining/Sources/StrandTraining/Studio/{StudioGoal,StudioEngineTypes,StudioSession,StudioPlan,StudioConstants,SessionRegulation,PlanSolverWeek,PlanSolverSeason,PlanSolverContent,PlanSolver,PlanAudit,PlanValidator,Periodization,StudioSessionTitle}.swift`, new `StudioSports.swift`; `Packages/StrandCore/Sources/StrandCore/{AthleteModel,AthleteModelPass}.swift`; `Packages/StrandAnalytics/Sources/StrandAnalytics/WorkoutRecordingTimeline.swift`; `Strand/App/AppModel.swift`; `StrandiOS/Health/HealthKitBridge.swift`; `StrandiOS/Forge/Studio/{StudioGoalDetailSheet,StudioStepSheet,StudioAthleteProfileView,StudioController,StudioBuilderView,StudioWeekBoard}.swift`; `Packages/StrandTraining/Tests/StrandTrainingTests/Personas/`.