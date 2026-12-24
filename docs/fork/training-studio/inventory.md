# Training Studio: inventory of the current iOS planning UI

Read-only inventory, 2026-12-10, branch `feature/training-studio`. Rule behind it: no existing feature may be lost
when the separate planners (strength planner with card intake and live week board, walking and running ladder plans,
race plan, coach day proposals) become one Training Studio. Every function, setting, option, lever, toggle, picker,
action, sheet, text block and navigation entry of the current iOS planning UI is listed with a proposed home.

Path shorthand used in the "Where" and "Notes" columns:

- `S/` = `Strand/Screens/`
- `F/` = `StrandiOS/Forge/`
- `A/` = `android/app/src/main/java/com/noop/ui/forge/` (Android counterpart)
- Core packages: `ST` = `Packages/StrandTraining/Sources/StrandTraining`, `SC` = `Packages/StrandCore/Sources/StrandCore`,
  `SA` = `Packages/StrandAnalytics/Sources/StrandAnalytics`

Proposed homes are the Studio parts from the brief: Entry (New plan chooser), Goal stack card, Week card, Place &
equipment card, Body card, Health card, Nutrition card, Strategy choice, Season band, Week board, Session editor
(strength / endurance steps / mobility), Plan settings, Plan audit page, Simulation page, Athlete profile page, Today
card, Updates inbox, Guided session, Coach draft review. `NEW:` marks a part the brief does not name.

Android counterparts seen (all in `A/`): `ForgePlanBoard.kt` (builder and board), `ForgePlans.kt` (library, detail,
templates, plan editor, `KeepSessionAsRoutineCard`, `PlanReviewCard`), `ForgePlanChecks.kt`, `ForgeTrainingFlagship.kt`
(ladders, safety notes, mode, body care, new-plan sheet, fitness profile), `ForgeWeekPlan.kt`, `ForgeCoach.kt`
(`ForgeCoachPlanPage` line 160, time sheet 314, reschedule 341, swap 366), `ForgeMorningSuggestion.kt`,
`ForgeLongTermGoals.kt` (`LongTermJourneyPage` 761), `ForgeRoutineEditor.kt`, `UpdatesInboxScreen.kt`.

Important naming fact: there is no separate "race plan" screen. The race plan is the **ambitious tier of the running
ladder plan** (`LadderPlan.Tier.ambitious`, weeks built by `RunWeekPlanner`, written through `LadderPlanSync`) and it
lives inside `TrainingLadderSetupSheet` and `ForgeLadderPlanPage`. The words "racePlan", "walkPlan", "runPlan" in the
code are `PlannedDay.Source` values (`ST/PlannedWeek.swift:20-22`) and the settings keys `training.walkPlan` and
`training.runPlan` (`ST/LadderPlan.swift:70-78`).

---

## 0. Map of entry points (how a wearer reaches planning today)

| ID | Entry | Where | Opens |
|---|---|---|---|
| E1 | Training tab, section "Your plans" (`ForgeTrainingFlagship`) | `F/ForgeTrainingFlagship.swift:16`, hosted `F/ForgeTrainingView.swift:323` | strength card, walk card, run card, "New plan" row |
| E2 | Training tab, "Week" link beside "Your plans" | `F/ForgeTrainingFlagship.swift:69` | `ForgeWeekPlanView` (route `.weekPlan`) |
| E3 | Training tab, row "Plan and library" | `F/ForgeTrainingView.swift:357` | `TrainingHubView` (`MoreDestination.training`) |
| E4 | Training tab, "Your week" card + "Goals" link | `F/ForgeTrainingView.swift:~290` | `ForgeEnoughWeekCard`, Goals page |
| E5 | Training tab, gear / settings sheet | `F/ForgeTrainingView.swift:150` | `TrainingSettingsSheet` |
| E6 | Today: "Next up" card (`PlanTodayCard`) | `S/PlanTodayCard.swift:13`, used `TodayView.swift:1630` and 3 other dashboards | `CoachPlanView` |
| E7 | Today: morning suggestion card | `S/MorningSuggestionCard.swift:17`, Forge `F/ForgeTodayView.swift:1447` | accept / change / decline |
| E8 | Today widget "Week plan" | `F/ForgeTodayWidgets.swift:591,1003`, `F/ForgeTodayMoreWidgets.swift:~195` | `ForgeWeekPlanView`, "Plan this week" button |
| E9 | Coach chat tools `propose_plan`, `propose_strength_plan`, `propose_hevy_routine`, `propose_hevy_workout`, `propose_diet_change`, `propose_goal_setup` | `Strand/AI/CoachTools.swift:75-112`, `AICoach+PlanTools.swift:20` | Coach plan book, builder prefill |
| E10 | Updates inbox | `S/UpdatesInboxView.swift:22,90-125` | `PlanChecksView`, coach plan offer rows |
| E11 | Goal and Journey page | `S/JourneyView.swift:12` | goal editor, milestones, planned vs actual |
| E12 | Search: "This week's plan" | `F/ForgeSearchView.swift:37` | `ForgeWeekPlanView` |
| E13 | Start sheet "Start today's plan" | `S/WorkoutSelectionScreen.swift:272-306` | starts routines of today |
| E14 | Settings: week start, equipment places | `S/SettingsView.swift:1972` (week), `5883` (`TrainingEquipmentSettingsView`) | prefs the planners read |

---

## 1. `TrainingPlanBuilderView.swift` (`S/`, 433 lines): "Build a plan" wizard, ready-made list

Android: `A/ForgePlanBoard.kt:139 ForgePlanBuilder`, templates `A/ForgePlans.kt:564 ForgePlanTemplates`.

| Item | What it does | Where | Core type | Proposed Studio home | Notes |
|---|---|---|---|---|---|
| 1.1 Builder sheet shell | Cards (guided way) then the board; navigation title "Build a plan" / "Your plan" / "Adjust plan" | `S/TrainingPlanBuilderView.swift:13,60` | `PlanBuilderState`, `PlanIntake.path` | Entry (New plan chooser) + the card stack | `adjusting:` opens a saved plan straight on the board (line 16, 77-81) |
| 1.2 Cancel button | Dismisses the builder without saving | `:66` | none | Entry | Nothing is written until Save (health, body marks, eating plan only on save, `:303-321`) |
| 1.3 Save (toolbar, board only) | Saves the plan (`follow: adjusting?.isActive`) | `:68-71` | `TrainingHubModel.saveBoardPlan` | Week board | Disabled while saving or empty |
| 1.4 "Tell the coach about you" entry | Opens a fresh coach chat with a sentence to finish; the coach's answers prefill the cards | `:105-136` | `PlanCoachBrief` (`SC/PlanCoachBrief.swift`), tool `propose_strength_plan` | Coach draft review | Only when coach on, provider takes tools, not when adjusting (`:44`); half-sheet coach cover `:84` |
| 1.5 Coach chat coach-filled caption | Caption flips to "The coach filled in your answers. Check them as you go." once a brief exists | `:119`, `S/TrainingPlanBoardText.swift:358` | `PlanCoachBrief` | Coach draft review | |
| 1.6 Coach data line | Explanatory footnote under the coach entry about what is sent | `:133`, text `PlanBoardText.coachDataLine` (`TrainingPlanBoardText.swift:352`) | none | Coach draft review | Privacy text, keep |
| 1.7 Reload brief on coach close | Reads the brief again when the coach sheet closes | `:85`, `TrainingPlanBoard.swift:234` | `PlanCoachBrief.decode` | Coach draft review | |
| 1.8 Step progress bar | One capsule per card in the card colour; accessibility "Step n of m" | `:141-155` | `PlanIntake.Card` | Entry (stepper of the card stack) | `PlanTint.card` colours (`TrainingPlanBoard.swift:352-395`) |
| 1.9 Back button | Chevron back to previous card | `:180-190` | none | Entry | |
| 1.10 Next / "Show my plan" button | Advances; last card says "Show my plan" with sparkles | `:192-203` | none | Entry | Whole width tappable |
| 1.11 "Plan so far" capsule | Words only: days and exercise count of the live draft, shown after `planVisibleAfter` cards | `:160-178`, text `PlanBoardText.planSoFar` | `PlanIntake.Path.planVisibleAfter`, `PlanDraft` | Week board (live preview) | The plan grows beside the cards |
| 1.12 Intake path logic | Decides which of six cards appear and prefill (days, minutes, experience) from what the app knows | `PlanBuilderState.start` `TrainingPlanBoard.swift:153-184`; core `ST/PlanIntake.swift:61` | `PlanIntake.path`, `PlanIntake.Known`, `ExperienceCheck`, `PlanIntake.typicalDays` | Entry (which cards to show) | Skips place, health, nutrition when already known |
| 1.13 Board screen (`board`) | After the last card: the live board, review card, save buttons | `:232-270` | `PlanBoardView`, `PlanReviewCard` | Week board + Plan audit page | |
| 1.14 Plan review card on save screen | Sets per region, session minutes, findings for the draft | `:236-240` | `PlanReview`, `TrainingHubModel.review` (`TrainingHubModel.swift:307`) | Plan audit page | Passes `askedMinutesPerSession` and `experience` for the volume band |
| 1.15 If-then plan chips (save screen) | "When does it happen" cue chips beforeWork / lunchBreak / afterWork / evening / weekendMorning, tap again clears | `:273-290` | `PlanIntent.Cue`, `PlanIntentText.ifThen` | Week card (time of day) | Also a Detailed lever (`.ifThen`, see 3.40). Duplicate of 3.40 |
| 1.16 If-then sentence + note | Shows the generated "if X then I train" sentence and explanation | `:280-285` | `PlanIntentText.ifThen`, `ifThenNote` | Week card | |
| 1.17 "Save and follow this plan" | Saves and activates the plan (new plan) | `:251-255` | `saveBoardPlan(activate: true)` | Week board | |
| 1.18 Rests-notice | "X goes back to resting" when another active strength plan exists | `:228,256-260` | `TrainingProgram.isActive` | Plan settings (one strength plan followed at a time) | Strength only; ladders have no such rule |
| 1.19 "Save for later" + note | Saves as resting plan | `:261-265` | `saveBoardPlan(activate: false)` | Week board | Note `PlanBoardText.saveNote` |
| 1.20 "Save changes" + adjust note (adjusting) | Saves over the opened plan | `:243-249` | `PlanBuilder.replacing` | Week board | Keeps follow state |
| 1.21 Save side effects | Health answers to safety record, sore spots to body marks, eating goal to diet plan, brief cleared | `:304-321` | `TrainingSafetyPrefs`, `BodyCare`, `DietPlan`, `PlanEatingGoal.apply` (`SC/Food/Plan/PlanEatingGoal.swift`) | Health card / Body card / Nutrition card (write on Studio save) | Must stay "only on save" |
| 1.22 `enduranceDays()` | Reads this week's run and walk plan days so strength keeps off them | `:89-98` | `PlanEndurance.days`, `PlannedDay.Source.runPlan/.walkPlan` | Week board (one board knows all kinds) | Becomes unnecessary in a unified board but the conflict logic stays |
| 1.23 Ready-made plans list | Sheet "Ready-made plans" listing `TrainingProgramCatalog` templates; footer "rests until you follow it" | `:331-360` | `TrainingProgramCatalog.templates` (`ST/TrainingProgramCatalog.swift`) | Entry (New plan chooser: "Proven systems") | Older route; second implementation of 3.12 template picker. Duplicate |
| 1.24 Template row | Title, summary, week strip of the days it makes, credit/origin, "Needs <equipment>" warning | `:376-407` | `Template.origin`, `TrainingWeekStrip` | Entry | Strip filled asynchronously (`loadWeeks` `:364`) |
| 1.25 Missing equipment note | Names equipment the wearer has not said they have; still offered | `:411-417` | `TrainingPreferences.availableEquipment`, `TrainingEquipmentCatalog` | Place & equipment card | |
| 1.26 Pick template | Writes it as a resting plan, opens its page | `:419-432` | `saveBuiltPlan(activate: false)` | Entry | |
| 1.27 Template catalog content | 10 own builder templates (`own-fullbody-3`, `own-upper-lower-4`, `own-ppl-6`, `own-bodyweight-3`, `own-minimum-2`, `own-home-3`, `own-from60-2`, `own-strength-3`, `own-muscle-4`, `own-legs-3`) plus published programmes (StrongLifts 5x5, Greyskull LP, ...) | `ST/TrainingProgramCatalog.swift:70-139+` | `TrainingProgramCatalog.Template` | Strategy choice | Keep every template id (stored in `origin.board.templateId`) |

---

## 2. `PlanBuilderState` and the guided cards (`S/TrainingPlanBoard.swift` lines 1-1020)

Android: `A/ForgePlanBoard.kt` (`CardContent` 749, `GoalCard` 828, `BodyCard` 891, `YesNo` 944, `ChoiceTile` 1007).

| Item | What it does | Where | Core type | Proposed Studio home | Notes |
|---|---|---|---|---|---|
| 2.1 State: `daysPerWeek` (2...6) | Sessions a week | `TrainingPlanBoard.swift:16` | `PlanRequest.daysPerWeek` | Week card | Range clamp in `PlanRequest.init` (`ST/PlanBuilder.swift:60`) |
| 2.2 State: `minutes` (20...180 core; tiles 20..120) | Minutes per session | `:17` | `PlanRequest.minutesPerSession` | Week card | |
| 2.3 State: `experience` | beginner / intermediate / advanced | `:18` | `TrainingExperience`, `ExperienceCheck.suggest` | Athlete profile page (asked on Goal card when unknown) | Detailed lever 3.34 |
| 2.4 State: `emphasis` | balanced / strength / hypertrophy / upperBody / lowerBody | `:19` | `TrainingEmphasis`, `PlanIntent.emphasis(for:)` | Strategy choice | Goal change resets emphasis (`:25`) |
| 2.5 State: `blockWeeks` | Run plan for N weeks (4...16) | `:20` | `TrainingProgramBlock` | Season band | Detailed lever 3.35 |
| 2.6 State: `weightStepKg` | Smallest loadable step (0.5...5) | `:21` | `TrainingPreferences.weightStep` | Plan settings (progression) | Detailed lever 3.36 |
| 2.7 State: `goal`, `dueDate`, `important`, `cue`, `place` | Goal intent (Q46, Q61) | `:23-34` | `PlanIntent` (`ST/PlanIntent.swift:10`) | Goal stack card (goal, date), Week card (cue), Place card (place) | `PlanIntent.Urgency` longTerm / dated / datedImportant derived |
| 2.8 State: body (`focus`, `spare`, `pins`) | Regions to grow, spots to spare, exercises chosen | `:36-38` | `TrainingBodyRegion`, `BodyCare.Part`, `PlanPin` (`ST/PlanShaping.swift:50`) | Body card; pins to Session editor (strength) | |
| 2.9 State: health (`knownCondition`, `pulseMedication`, `lifeState`, `coachSigns`, `signsConfirmed`) | Safety answers that shape the plan right away | `:41-47` | `TrainingSafety.Settings`, `PlanSafety.limits` (`SC/PlanSafety.swift`) | Health card | Written only on save |
| 2.10 State: `eating` / `suggestedEating` | "Not now" until picked; goal suggests an eating goal | `:49-50`, `PlanIntake.suggestedEating` (`ST/PlanIntake.swift:120`) | `PlanIntake.EatingGoal` | Nutrition card | |
| 2.11 State: `templateId`, `existing`, `makeOwn` | Ready-made vs own vs adjusting a saved plan | `:52-55` | `PlanBoardMemory` (`ST/PlanBoardMemory.swift`) | Strategy choice | `keepsShape` (`:116`) and `movesDays` (`:121`) |
| 2.12 State: `weekdays`, `endurance` | Moved session days; run/walk days | `:57-58` | `PlanRequest.weekdays/endurance`, `PlanBuilder.moving` (`ST/PlanBuilder.swift:579`) | Week board | |
| 2.13 State: `brief`, `recommended` | Coach brief and which critique the wearer took | `:60-61` | `PlanCoachBrief.Critique` | Coach draft review | |
| 2.14 `equipment` resolver | Place's equipment from saved profiles, else usual selection | `:73-80` | `PlanIntake.equipment(for:profiles:)`, `EquipmentProfiles` (`ST/EquipmentProfiles.swift`) | Place & equipment card | gym = no filter; home = bodyweight/dumbbell/band; outside = bodyweight/pull-up-bar |
| 2.15 `safety` overlay | Safety record with the health answers laid over it | `:83-99` | `TrainingSafety.Settings` | Health card | |
| 2.16 `limits` | `PlanLimits` (stop, holdWeights, noMaxStrength, clearance) | `:101` | `PlanSafety.limits`, `TrainingSafety.constraints` | Health card | Drives plan notes (4.3) |
| 2.17 `templates` filter | Hides programmes the safety layer holds back | `:106` | `PlanSafety.offers` | Entry | |
| 2.18 `request` assembly | Builds `PlanRequest` incl. coach `avoided` and pins merge (swap on board beats coach wish) | `:124-150` | `PlanRequest`, `PlanCoachBrief.request` | Coach draft review | |
| 2.19 `apply(brief)` | Coach answers prefill cards; health answers become suggestions to confirm; days clamp 2...6, minutes 20...120 | `:211-232` | `PlanCoachBrief.healthSuggestion` | Coach draft review | |
| 2.20 `choose(critique:)` | Wearer takes own wish or coach recommendation per lever | `:246-263` | `PlanCoachBrief.Critique.lever` (goal, days, minutes, place, experience, emphasis, focus, exercise) | Coach draft review | |
| 2.21 `makeItOwn()` | Turns a ready-made programme or saved plan into an own plan built from answers | `:277-290` | `PlanIntake.turnsIntoOwnPlan`, `PlanBoardMemory.madeOwn` | Strategy choice | Confirmation alert 4.12 |
| 2.22 `rebuild()` | Rebuilds the draft on every change (own / template / saved shape) | `:293-307` | `PlanBuilder.draft` (`ST/PlanBuilder.swift:345`), `PlanBuilder.draft(template:)` (`ST/PlanShaping.swift:139`) | Week board | One funnel, keep |
| 2.23 `toggle(region)`, `toggle(spot)`, `choose(exerciseId,for:)`, `move(routine,to:)` | Mutations of body, pins, days | `:308-330` | `PlanPin.setting`, `PlanBuilder.moving` | Body card, Session editor, Week board | |
| 2.24 `memory` / `adjusted` | What is saved with the plan so Adjust can reopen it | `:332-343` | `PlanBoardMemory.of` | Plan settings | Must stay (round-trips Adjust) |
| 2.25 Intake card chrome | Orb symbol, "STEP n OF m", question, one line, content | `PlanIntakeCard` `:424-467`, text `PlanBoardText.title/line/symbol(card)` `TrainingPlanBoardText.swift:10-41` | `PlanIntake.Card` | Entry / each card | Card titles: "What are you training for?", "How much time do you have?", "Where do you train?", "Your body", "Two quick health questions", "And your eating?" |
| 2.26 `PlanChoiceTile` | Big or compact tile; selected state | `:469-556` | none | NEW: shared choice tile component | UI primitive, keep |
| 2.27 `PlanTrack` | Capsule track selector (days 2...6, minutes, front/back) | `:558-595` | none | NEW: shared track component | |
| 2.28 `PlanFlowChips`, `PlanFlowLayout` | Wrapping chip rows | `:948-1020` | none | NEW: shared chips | |
| 2.29 **Goal card tiles** | Five goals: stronger, muscle, healthy, sport, everyday; picking clears template | `PlanGoalChoices` `:619-657` | `PlanIntent.Goal`, `PlanBoardText.symbol(goal)` | Goal stack card | Text from `PlanIntentText.goal` |
| 2.30 **Sixth tile "A proven system"** | Opens template picker; shows the chosen programme title | `:633-640` | `TrainingProgramCatalog` | Entry / Strategy choice | Picking one skips the week card (`fromTemplate`) |
| 2.31 Experience question (conditional) | "How long have you trained?" three compact tiles (New to this / A while / Years) when the log says nothing | `:641-653`, `PlanExperienceTiles` `:659-671` | `PlanIntake.Path.asksExperience` | Athlete profile page (asked inline on Goal card) | |
| 2.32 Import hint | Line pointing to import of history so experience is known | `:652`, `PlanBoardText.importHint` | none | Athlete profile page | Link to Strong/FitNotes import (see 9.27) |
| 2.33 Template picker sheet | List of allowed programmes, days a week, origin name, "Needs <equipment>", checkmark, footer note, "Back to my own plan" | `PlanTemplatePicker` `:673-729` | `Template.missingEquipment(available:)` | Entry (Strategy choice) | Duplicate of 1.23 |
| 2.34 **Week card: days a week** | Track 2...6 with live week strip (`weekShape`) titled with session names | `PlanWeekChoices` `:731-752` | `PlanBuilder.weekShape(daysPerWeek:emphasis:)` (`ST/PlanBuilder.swift:530`) | Week card | Strip shows which days will be used |
| 2.35 **Week card: minutes** | Track 20, 30, 45, 60, 75, 90, 120 | `:733,746-750` | `PlanRequest.minutesPerSession` | Week card | |
| 2.36 **Place card** | Gym / Home / Outside tiles with captions | `PlanPlaceChoices` `:754-776` | `PlanIntent.Place`, `PlanBoardText.placeTitle/placeCaption` | Place & equipment card | |
| 2.37 Missing-at-place warning | A chosen programme that needs what the place lacks | `:766-775`, `PlanBoardText.missingAtPlace` | `Template.missingEquipment` | Place & equipment card | |
| 2.38 **Body card: muscle map** | Tappable body figure (male/female by profile sex), highlights chosen regions; "What should grow?" | `PlanBodyChoices` `:778-861` (`@AppStorage profile.sex`) | `TrainingBodyRegion`, `TrainingMuscleMapAppearance`, MuscleMap | Body card | Android draws `BodyPair` (`ForgePlanBoard.kt:1095`) |
| 2.39 Front / back track | Rotates figure; chip tap turns to the right side (`side(showing:)`) | `:781,810-822` | none | Body card | |
| 2.40 Region chips (words) | Same choice as chips for VoiceOver | `:824-840` | `TrainingBodyRegion.allCases` minus `.other` | Body card | Accessibility twin of the map |
| 2.41 **Sore spots chips** | "Does anything hurt?" chips for `BodyCare.Part` + hurt note | `:842-861` | `BodyCare.Part` (`ST/BodyCare.swift`) | Body card | Saved as body marks on Save (see 1.21); same marks as "Go easy on" (10.7) |
| 2.42 **Health card: coach-heard signs** | Coach heard warning signs; yes/no to put them in the record | `PlanHealthChoices` `:863-883` | `TrainingSafety.WarningSign`, `coachSigns` | Health card | Only appears with a brief |
| 2.43 Health: known condition yes/no | + caption | `:873`, text `TrainingFlagshipText.knownCondition` | `TrainingSafety.Settings.knownCondition` | Health card | |
| 2.44 Health: pulse medication yes/no | + caption | `:875` | `Settings.pulseMedication` | Health card | |
| 2.45 Health: pregnancy / after birth | Three compact tiles (No / Pregnant / After birth) + caption; shown for female or unset profile sex | `:877,884-901` | `TrainingSafety.LifeState` | Health card | `lifeStateSince` set on change (`:90`) |
| 2.46 **Nutrition card** | Eating goal tiles lose / maintain / gain / recomp, "Not now" tile, suggestion button from goal, note | `PlanEatingChoices` `:920-946` | `PlanIntake.EatingGoal`, `PlanEatingGoal.apply` | Nutrition card | `eatingNeedsWeight` text exists (`TrainingPlanBoardText.swift:126`); card hidden when an eating plan exists |
| 2.47 `PlanTint` colour map | Card, goal, place, eating, hurt colours | `:352-395` | none | NEW: Studio colour tokens | |
| 2.48 `PlanOrb` | Lit symbol orb | `:398-421` | none | NEW: shared component | |

---

## 3. `PlanBoardView` (`S/TrainingPlanBoard.swift` 1023-1612): the live week board

Android: `A/ForgePlanBoard.kt` (`BoardHero` 1107, `Levers` 1151, `LeverEditor` 1186, `DayColumn` 1267, `SwapList` 1354, `RestColumn` 536, `BoardNotes` 503).

| Item | What it does | Where | Core type | Proposed Studio home | Notes |
|---|---|---|---|---|---|
| 3.1 Notes block | Lines the plan was built under: stopped, holdingWeights, noMaxStrength, clearance, legsBeforeKeyRun | `:1106-1125`, text `PlanBoardText.note` (`TrainingPlanBoardText.swift:262-285`) | `PlanNote` (`ST/PlanBuilder.swift:99`) | Health card + Week board banners | `.stopped` blocks the plan |
| 3.2 Coach critiques | One card per disagreement: "My wish" vs "Your recommendation" tiles + why | `:1127-1155` | `PlanCoachBrief.critiques` | Coach draft review | |
| 3.3 Hero | Title (template / saved / goal), focus and spare pills, whole-week muscle figure, week strip | `:1157-1208` | `TrainingMuscleProjection.routine`, `TrainingMusclePicture` | Week board (head) | Android `BoardHero` |
| 3.4 Reason pills | "More for: X", "Easy on: Y", "Your choice" | `:1210`, `PlanBoardText.reason` | `PlanReason` (`ST/PlanShaping.swift:72`) | Session editor (strength) | |
| 3.5 Lever chips row | Horizontal chips showing the current answer; Simple 5, Detailed 11, template 2 | `:1220-1253` | `PlanIntake.levers(detailed:fromTemplate:)` (`ST/PlanIntake.swift:135`) | Plan settings + each card | Mode from `TrainingDetailMode.settingKey` |
| 3.6 Chip: days | Opens `.days` editor | `:1478`, value `:1595` | `Lever.days` | Week card | Detailed-mode independent (Simple too) |
| 3.7 Chip: minutes | `.minutes` | `:1478` | `Lever.minutes` | Week card | Simple |
| 3.8 Chip: goal | `.goal` | `:1479` | `Lever.goal` | Goal stack card | Simple |
| 3.9 Chip: place | `.place` ("My equipment" when none) | `:1480,1600` | `Lever.place` | Place & equipment card | Simple |
| 3.10 Chip: body | `.body` ("Body, n marked") | `:1481,1601` | `Lever.body` | Body card | Simple; the only lever a ready-made programme can use without turning own |
| 3.11 Chip: experience | Segmented picker New to this / A while / Years | `:1482-1488` | `Lever.experience` | Athlete profile page | Detailed only |
| 3.12 Chip: emphasis ("Lean towards") | Tiles Balanced / Strength / Size / Upper body / Lower body + "A lean adds to the plan rather than taking anything out." | `:1489-1497` | `TrainingEmphasis` | Strategy choice | Detailed only |
| 3.13 Chip: block | Toggle "Run for a set number of weeks" + Stepper 4...16 "the last one lighter" | `:1498-1506` | `TrainingProgramBlock` | Season band | Detailed only; default 8 weeks |
| 3.14 Chip: weight step | Stepper 0.5...5 step 0.5 in kg/lb | `:1507-1508`, text `PlanBoardText.weightStep` | `PlanRequest.weightStepKg` | Plan settings (progression) | Detailed only |
| 3.15 Chip: when (if-then) | Cue picker (Not yet + 5 cues) + sentence + note | `:1509-1519` | `PlanIntent.Cue`, `PlanIntentText` | Week card | Detailed only; duplicate of 1.15 |
| 3.16 Chip: by a date | Toggle "By a date", DatePicker (default +3 months, from today), toggle "The date matters to me", note | `:1520-1535` | `PlanIntent.dueDay`, `important` | Goal stack card / Season band | Detailed only |
| 3.17 Lever editor sheet | Medium/large sheet with "Done" | `:1066-1076` | none | Plan settings | |
| 3.18 "Make it your own plan?" alert | Confirm before a lever turns a programme into an own plan (Make it mine / Cancel) | `:1089-1100`, texts `ownPlanTitle/Message/Confirm` | `PlanIntake.turnsIntoOwnPlan` | Strategy choice | |
| 3.19 Week columns | One column per session/day in the wearer's week order; run/walk days grey; rest days drop targets | `:1255-1303`, `weekColumns` `:1273` | `TrainingWeekStart.weekdays`, `PlanEndurance` | Week board | Week start from `training.weekStartsOn` |
| 3.20 Session column | Weekday, session title, minutes (`SessionEstimate`), muscle picture, endurance run icon with key/normal label, tint per day | `:1333-1380` | `SessionEstimate.minutes`, `TrainingMuscleProjection.routine` | Week board / Session editor (strength) | |
| 3.21 Exercise card | Picture, name, sets x reps / seconds, planned weight target in kg/lb, "Last time ...", reason pill, swap arrow | `:1382-1436`, `PlanBoardText.sets/target/lastTime` | `RoutineExercise`, `TrainingPerformanceHistory.lastTime` | Session editor (strength) | |
| 3.22 Swap sheet | Current exercise (pin, "Tap it to keep it ...") + 8 "Same movement" suggestions filtered by equipment | `PlanBoardSwapSheet` `:1538-1590` | `ExerciseSwap.suggestions` (`ST/ExerciseSwap.swift`), `PlanPin` | Session editor (strength) | Android `SwapList` |
| 3.23 Drag session to another day | Long-press drag payload = routine id, drop on any day | `PlanDayDrag` `:1438`, `PlanDayDrop` `:1451` | `PlanBuilder.moving` | Week board | Only when `movesDays` (own plan) |
| 3.24 Drop highlight + "Move here" | Targeted day lights | `:1306-1330` | none | Week board | |
| 3.25 Move hint | "Hold a day and drag it to move it" | `:1096`, `PlanBoardText.moveHint` | none | Week board | |
| 3.26 Rest-day column | Moon icon, "Rest day" | `restColumn` `:1306` | none | Week board | |
| 3.27 Run/walk day column | "Run or walk" / "Key run" grey column | `:1306` | `PlanEndurance` (true = key run) | Week board | Becomes a real endurance session in Studio |
| 3.28 Unscheduled session | A saved session with no day stands after the week, "No day" | `:1288-1301,1345` | `TrainingProgram.schedule` | Week board | |
| 3.29 Empty-plan text | "noPlan" text when no routines (not when stopped) | `:1081-1086`, `PlanBoardText.noPlan` | none | Week board | |
| 3.30 Reason tint | focus accent / spares hurt / chosen cyan | `:1415` | none | Session editor | |

---

## 4. `TrainingPlanBoardText.swift` (`S/`, 402 lines): all words of the guided way

Not a screen. Text blocks that must move with their feature (every key is a localisation key; see
`docs/fork/AGENT_RULES.md` i18n rules). Listed here so none is dropped.

| Item | What it does | Where | Core type | Proposed Studio home | Notes |
|---|---|---|---|---|---|
| 4.1 Card titles, lines, symbols | six cards | `TrainingPlanBoardText.swift:10-41` | `PlanIntake.Card` | each card | |
| 4.2 Goal / place / eating symbols and names | | `:43-130` | `PlanIntent`, `EatingGoal` | cards | `eatingNote`, `eatingNeedsWeight`, `eatingSuggestion` |
| 4.3 Safety notes text | five `PlanNote` sentences | `:262-285` | `PlanNote` | Health card, Week board | |
| 4.4 Body words | region names, `hurtNote`, `growPrompt`, `hurtPrompt`, front/back | `:80-102` | `TrainingBodyRegion`, `BodyCare.Part` | Body card | Part names via `TrainingFlagshipText.part` |
| 4.5 Session-title localiser | `session(_:)` localises seeded session names | `:132-150` | none | Session editor | |
| 4.6 Skip-reason texts and symbols | noTime, tired, pain, notFeelingIt, ill, travel; "Not today"; "Just skip it" | `:379-402` | `PlanSkipReason` (`ST/PlanSkipReason.swift`) | Today card (skip menu) | Used by strength card menu (10.18) |
| 4.7 Plan-check texts | lighter week, test week, still hurts | `:360-377` | `LighterWeekOffer`, `TestWeekCheck` | Updates inbox | |
| 4.8 Coach-planner texts | tellCoach, tellCoachCaption, tellCoachPrompt, coachDataLine, coachTitle, myWish, coachRecommendation | `:345-358` | none | Coach draft review | |
| 4.9 Template texts | provenSystem, templatesTitle/Note, needs, missingAtPlace, dropTemplate | `:298-313` | none | Entry | |

---

## 5. `PlanTodayCard.swift` (`S/`, 172 lines): "Next up" on Today (coach proposals)

Android: `A/ForgeMorningSuggestion.kt` / Today hint (`ForgeTodayHint.kt`); plan book `A/ForgeCoach.kt:160`.

| Item | What it does | Where | Core type | Proposed Studio home | Notes |
|---|---|---|---|---|---|
| 5.1 Next-up card | Next committed coach session ("Next up: <summary>"), tap opens the plan book | `S/PlanTodayCard.swift:93-131` | `PlanTodaySelection.next` (`Strand/AI/PlanTodaySelection.swift`), `PlanProposal` | Today card | Silent when nothing to show |
| 5.2 Emphasis states | none / approaching / due: colour + breathe; subtitle "Starting soon", "Due now", "Today / no time set", "Tomorrow", day | `:134-171` | `PlanTodaySelection.emphasis`, `approachLead`, `graceAfter` | Today card | Reduce Motion aware |
| 5.3 "Plan needs your check" variant | Replaces next-up when a reconciliation is open: "Possible workout found for X" / "X is still open" | `:66-92` | `PlanReconciliationResolution` (`Strand/AI/PlanWorkoutMatcher.swift:14`) | Updates inbox + Today card | |
| 5.4 Effort target in summary | `summary(effortScale:)` honours the 0-100 or other Effort axis | `:14-18,102` | `UnitPrefs.effortScaleKey`, `EffortScale` | Today card | #268 |
| 5.5 Momentum flag | `shouldFlagInMomentum`, untimed reminder hour | `:30-42` | `PlanTodaySelection` | Updates inbox | Shared with Android core |
| 5.6 Hosts | Placed in Today, Overview, Trends, Liquid today | `TodayView.swift:1630`, `OverviewDashboardView.swift:187`, `TrendsDashboardView.swift:175`, `Liquid/LiquidTodayView.swift:808` | none | Today card | |
| 5.7 `MorningSuggestionCard` | Today's session suggestion: "Working out today's session...", "That's right"/"Fix it" (recovery check), Accept / Change / Not this one, titles "Rest day suggested", "Mobility suggested", "Today's session" | `S/MorningSuggestionCard.swift:17-190` | `CoachPlanStore.accept/decline`, `MorningSuggestionState` | Today card | Android `ForgeMorningSuggestion.kt:65` |
| 5.8 Forge Today proposal row | Accept / change right on Today | `F/ForgeTodayView.swift:1218,1447-1458` | `CoachPlanStore.pending` | Today card | |
| 5.9 Forge Today "Plan this week" / week widget | Day columns with planned effort, 7-day strip, "Plan this week" button when nothing planned | `F/ForgeTodayWidgets.swift:591,1003`, `F/ForgeTodayMoreWidgets.swift:195-230` | `ForgeWeekStrip` | Today card + Week board | Also tile kind `.weekPlan` (`ForgeTodayWidgets.swift:19,257,2118`) |

---

## 6. `CoachPlanView.swift` (`S/`, 787 lines): the plan book (coach day proposals)

Android: `A/ForgeCoach.kt:160 ForgeCoachPlanPage`, sheets 314 / 341 / 366.

| Item | What it does | Where | Core type | Proposed Studio home | Notes |
|---|---|---|---|---|---|
| 6.1 Plan book page | Sections: Needs your check, goal context, Waiting for your call, Agreed, Recently; Done button | `S/CoachPlanView.swift:40-85` | `CoachPlanStore` (`Strand/AI/CoachPlanStore.swift`), `PlanProposal` | Coach draft review + Week board | All coach sessions are single-day items; they must show on the unified board |
| 6.2 Reconciliation card | "Possible workout found": Yes, link it / Not this workout per candidate, Done, Move day, "Didn't happen" | `:116-172`, actions `:41-58` | `PlanWorkoutMatcher`, `confirmWorkout/rejectWorkout` | Updates inbox | Overdue vs candidates kinds |
| 6.3 Goal context card | "Working towards" with each active goal and runway ("n weeks to go", "target date passed", "No target date set"), or "No goal set" hint | `:320-372` | `CoachGoalStore.activeGoals`, `CoachGoal.weeksRemaining` | Goal stack card | Same store as Journey |
| 6.4 Pending card | Summary, day, rationale; Accept (opens time sheet), Change (swap), Not this one | `:184-216` | `CoachPlanStore.accept/decline` | Coach draft review | Accept always asks a time (comment `:205-208`) |
| 6.5 Commitment card | Agreed session: "swapped from X", Set a time / Change time, Move day, Swap, Done, "Didn't happen"; completed shows effect feedback | `:218-262` | `CoachPlanStore.complete`, `skip`, `setTime`, `reschedule`, `swap` | Week board + Guided session | |
| 6.6 Skip reason dialog | "Why didn't it happen?" six reasons; pain and ill trigger caution | `:100-110`, `PlanProposal.SkipReason` (`Strand/AI/PlanProposal.swift:96-112`) | `triggersCaution` | Today card / Week board | Duplicates strength skip reasons (`PlanSkipReason`). Duplicate |
| 6.7 History rows | Last 10 decided sessions with status line (completed - effect, didn't happen - reason, moved from ...) | `:263-286,410-432` | `PlanProposal.Status` | Plan audit page | |
| 6.8 Effect feedback control + sheet | Helpful / No noticeable effect / Felt worse + optional note; "stored separately, missing never means no effect" | `:287-300`, `PlanEffectFeedbackSheet` `:444-523` | `PlanProposal.EffectFeedback`, `recordEffect`, `CoachRecommendationAdaptation` | Plan audit page | Feeds coach adaptation |
| 6.9 Swap sheet | New activity (free text), "How hard" picker (Rest/Easy/Moderate/Hard/Mobility), "What your history says" consequence sentence | `PlanSwapSheet` `:525-610` | `PlanConsequence` (`inputs`), `CoachPlanStore.swap` | Simulation page (consequence) + Session editor (endurance steps) | |
| 6.10 Time sheet | Wheel time picker, "Which goals does this support?" multi-link, Remove time, Accept without a time, Set | `PlanTimeSheet` `:612-735` | `CoachPlanStore.setTime/accept/linkGoals`, `PlanReminder` | Week card (times) | Reminder scheduled via `PlanReminder.schedule` (`Strand/AI/PlanReminder.swift:64`) |
| 6.11 Reschedule sheet | Graphical date picker from today on ("Move") | `PlanRescheduleSheet` `:737-787` | `CoachPlanStore.reschedule` | Week board | |
| 6.12 Empty state | "No plan yet": ask the coach, nothing is scheduled behind your back | `:303-316` | none | Entry (empty Studio) | Consent principle: coach can only propose |
| 6.13 Goal link per session | Suggestions to confirm, one activity may serve several goals | `:640-660` | `CoachGoal`, `PlanGoalAttributionMigration` | Goal stack card | |
| 6.14 Plan tools in the coach | `propose_plan` (day, sport, intent, time, duration, target effort, goal ids; dedup, caution blocks) | `Strand/AI/AICoach+PlanTools.swift:20-110` | `CoachPlanStore.propose` | Coach draft review | Coach-only; refuses when a session for that sport is already committed |
| 6.15 Coach `propose_strength_plan` | Fills the planner cards from a chat | `Strand/AI/CoachTools.swift:112` | `PlanCoachBrief` | Coach draft review | Coach-only; needs tool-calling provider |
| 6.16 Coach `propose_hevy_routine/workout`, `propose_diet_change`, `propose_goal_setup` | Further coach proposals | `CoachTools.swift:75-110` | `HevyRoutineDraft`, `DietTrainingPlan` | Coach draft review | Coach-only |
| 6.17 "Plan today with the coach" chip | Pre-written prompt for today | `F/ForgeTrainingFlagship.swift:91-95` | coach `onAsk` | Today card | Only when no plan has a session left today |
| 6.18 "Change the plan with the coach" chip | Pre-written prompt for the rest of the week | `F/ForgeWeekPlanView.swift:96-99` | `onAsk` | Week board | Coach on only |
| 6.19 Strength menu quick asks | "Shorter, please", "Other routine" | `F/ForgeTrainingFlagship.swift:591-598` | `onAsk` | Today card | Coach on only |

---

## 7. `JourneyView.swift` (`S/`, 874 lines): Goal and Journey

Android: `A/ForgeLongTermGoals.kt:761 LongTermJourneyPage`. Goals are the target the planner serves; the Studio goal stack must keep every one.

| Item | What it does | Where | Core type | Proposed Studio home | Notes |
|---|---|---|---|---|---|
| 7.1 Journey page shell | Done, edit goal sheet, set-aside dialog | `S/JourneyView.swift:12,89-117` | `CoachGoalStore`, `CoachGoalEditorView` | Goal stack card | |
| 7.2 Goal editor | Goal type, target and start, target date toggle + picker, same-start-and-target warning, pace warning ("faster than usually recommended", reason field, Save anyway), combined load note, motivation tags, "Share this with the coach", replace/limit alerts | `S/CoachGoalView.swift:11-487` (e.g. `:117-139,201-216,285-303`) | `CoachGoal`, `CoachGoalStore.maxActiveGoals` | Goal stack card | Android `A/ForgeGoalEditor.kt` |
| 7.3 Route card | Waypoints between start and target; "Reset to suggestion"; tap waypoint to move it | `:130-163`, `waypointRow` `:164` | `GoalJourney`, `GoalTrackingSnapshot`, `MilestoneEditorSheet` | Season band | "edited" marker |
| 7.4 Closure / expiry cards | "You made it", "This goal was set aside", "Your measured target appears reached" (Mark as achieved / Keep working), "Your target date has passed" (I reached it / Extend the date / Set aside) | `:225-310` | `goalStore.markAchieved`, `setAside` | Goal stack card | |
| 7.5 Set-aside dialog | Four reasons + "nothing is lost" note | `:110-118` | `goalStore.setAside(reason:)` | Goal stack card | |
| 7.6 Header card | Title, time summary, "Pace acknowledged: <reason>" | `:312-343` | `GoalJourney.timeSummary` | Goal stack card | |
| 7.7 Progress card | Measured fraction + line, "How is this worked out?" disclosure | `:345-453` | `measuredProgress`, `GoalTrackingEngine` | Goal stack card | |
| 7.8 Log something for this goal | Inline text field "Log it", Cancel | `:455-514` | `logSession(for:)` | Goal stack card | |
| 7.9 Trend card | Trend towards the goal | `:516-548` | `GoalTrackingModel` | Goal stack card | |
| 7.10 Goal weeks card | Streak, "Plan n/m", "Daily actions n/m", best streak, weekly columns | `:550-627` | `GoalTrackingSnapshot.GoalWeek` | Plan audit page | |
| 7.11 Supporting activities | Up to 8 workouts attributed to the goal; tap to edit attribution | `:629-662`, `GoalWorkoutAttributionSheet` | `CoachPlanStore` contributions | Goal stack card | "execution, not proof of the outcome" |
| 7.12 Milestones ("What you've reached") | Reached milestones, empty text | `:664-731` | `JourneyMilestones` | Season band | |
| 7.13 Readiness card | Readiness level label | `:737-756` | `ReadinessEngine.Level`, `coach.currentReadiness()` | Athlete profile page | |
| 7.14 Planned vs actual | List of plan rows with status icon and line | `:778-843` | `PlanProposal`, `planRow` | Plan audit page | "Nothing planned yet." |
| 7.15 Changes to this goal (history) | Audit trail of edits | `:845-865` | `CoachGoalStore` history | Goal stack card | |
| 7.16 No goal state | "Set one from Coach settings" | `:867-870` | none | Goal stack card | |
| 7.17 Long-term goals (adjacent) | `Strand/Screens/Goals/LongTermGoalPage.swift`, `Strand/AI/LongTermGoalContent.swift` (references ladders) | listed by grep | `LongTermGoal` | Goal stack card | Not planner UI, but Studio goals must link to it |

---

## 8. `TrainingHubModel.swift` (`S/`, 528 lines): the plan store behind all strength planning UI

| Item | What it does | Where | Core type | Proposed Studio home | Notes |
|---|---|---|---|---|---|
| 8.1 `load(...)` | Loads exercises, plan, programs, workouts, history, trackers, overrides, week start | `S/TrainingHubModel.swift:54` | `TrainingPlan`, `TrainingProgram` | Studio store | |
| 8.2 `routines(on:)`, `openRoutines(on:)`, `skippedToday` | Which routines fall on a date; hides ones already done or skipped | `:94-118` | `TrainingHubModel.routines(in:on:)` | Today card, Week board | |
| 8.3 `skipToday(routine, reason)` | Records a skipped session with reason | `:106` | `PlanSkipReason` | Today card | |
| 8.4 `restartBlock` | Carry on: runs the same block again | `:126` | `TrainingBlockState` | Season band | Button "Carry on" (9.15) |
| 8.5 `activeStrengthProgram`, `program(_)` | One strength plan followed at a time | `:163-172` | `TrainingProgram.isActive` | Plan settings | |
| 8.6 `saveProgram`, `duplicateProgram`, `deleteProgram`, `activateProgram`, `deactivateProgram` | Plan lifecycle | `:192-294` | `TrainingProgramStore` (`Packages/WhoopStore`) | Plan settings | |
| 8.7 `saveBuiltPlan`, `saveBoardPlan` | Write plan and routines; adjusting replaces | `:225-275` | `PlanBuilder.replacing` | Week board | |
| 8.8 `review(of:...)` | `PlanReview.evaluate` with history | `:307` | `PlanReview`, `PlanHistory` | Plan audit page | |
| 8.9 `saveRoutine(s)`, `duplicateRoutine`, `deleteRoutine`, `weekdays(of:)`, `addStarter` | Routine CRUD with weekdays | `:181,324-378` | `RoutineEditing` (`ST/RoutineEditing.swift`) | Session editor (strength) | |
| 8.10 `planArchiveData`, `importPlan` | JSON plan export/import | `:380-397` | `TrainingExchange` (`ST/TrainingExchange.swift`) | Plan settings (export/import) | |
| 8.11 History and routine imports | `prepareHistoryImport` (Strong/FitNotes CSV), `prepareOpenGymImport`, `prepareHevyImport`, `confirmRoutineImport(includingSchedule:)` | `:399-486` | `TrainingRoutineImport` (`ST/TrainingRoutineImport.swift`) | Entry (Import) | |
| 8.12 `saveSchedule`, `saveOverride`, `clearOverride` | Weekly schedule and one-day overrides | `:486-520` | `TrainingDayOverride`, `TrainingProgram.schedule` | Week board | |

---

## 9. `TrainingProgramViews.swift` and `TrainingHubView.swift` (`S/`): plan page, editor, library, routines, schedule

Android: `A/ForgePlans.kt` (`ForgePlanLibrary` 85, `ForgePlanDetail` 158, `ForgePlanEditor` 599, `ForgePlanTemplates` 564), `A/ForgeRoutineEditor.kt`, `A/ForgeWeekPlan.kt`.

### 9a. Plan page `TrainingProgramDetailView` (`TrainingProgramViews.swift:157`)

| Item | What it does | Where | Core type | Proposed Studio home | Notes |
|---|---|---|---|---|---|
| 9.1 Plan page shell | Title, "Done" when opened as a sheet; reload on plan change fingerprint | `S/TrainingProgramViews.swift:157-250` | `TrainingProgram` | Plan settings / Week board | |
| 9.2 State card | "Being followed" or "Follow this plan" / "Let this plan rest"; "X goes back to resting"; coach card button | `:352-398` | `activateProgram/deactivateProgram` | Plan settings | |
| 9.3 Plan checks (inline) | Lighter week / test week / still-hurts cards for the followed plan | `:189-191` | `PlanChecks`, `PlanChecksView` | Updates inbox (also here) | One answer closes it in both places |
| 9.4 Week review card | Last week of a followed strength plan in two sentences ("done n of m"), toned by urgency | `:273-286,255-271` | `WeekReview.make` (`ST/WeekReview.swift:19`) | Plan audit page | Strength only; counts native and imported sessions |
| 9.5 Intent card | Plan's goal line with urgency and if-then sentence | `:288-303` | `PlanIntent`, `PlanIntentText.goalLine` | Goal stack card | |
| 9.6 Block card | "Week n of m", state, next lighter week, "Carry on" / "Adjust" / "New goal" when finished, "Nothing has changed by itself" | `:411-452` | `TrainingBlockState` (`ST/TrainingBlockState.swift`) | Season band | |
| 9.7 Lighter-week card | "A lighter week: this week's sessions are prescribed at n %" | `:400-409` | `TrainingBlockState.lighterWeekFactor`, `LighterWeekOffer` | Season band | |
| 9.8 Running block card | "This block so far": done vs planned sessions, work sets, load moved, unpriced-sets note, strength readout (per-lift progress, protein line) | `:519-553,304-350` | `BlockReport` (`ST/BlockReport.swift`), `BlockStrengthText`, `FoodCarbIntake.dailyProtein` | Plan audit page | |
| 9.9 Earlier blocks history | Finished runs with dates and comparison line | `:555-603` | `TrainingBlockRun` | Plan audit page | |
| 9.10 Targets card | "n sessions a week", "n cardio minutes a week" | `:454-473` | `TrainingProgramTargets` (`ST/TrainingProgram.swift:13`) | Week card | Used by `WeekReview` |
| 9.11 Plan review card | Weekly sets per region with bars vs the experience range ("The green band is a to b hard sets"), time per session range, up to three findings + "n more worth a look" | `PlanReviewCard` `:769-890`, `VolumeBar` `:890` | `PlanReview`, `VolumeTargets.range` (`ST/VolumeTargets.swift`) | Plan audit page | Findings: regionUntrained and others (`PlanReview.Finding`, `ST/PlanReview.swift:17`) |
| 9.12 Routines card | Routine title + weekday label per routine | `:475-510` | `TrainingRoutine` | Week board | |
| 9.13 Actions card | "Adjust plan", "Edit plan", "Duplicate plan", "Delete plan" with confirm ("Its routines and its week go with it...") | `:605-625,229-237` | `deleteProgram` | Plan settings | Delete is confirmation-gated |
| 9.14 Adjust (opens builder on the saved plan) | | `:217-221` | `TrainingPlanBuilderView(adjusting:)` | Week board | |
| 9.15 New goal (block report) | Opens builder fresh | `:214-216,430` | | Entry | |
| 9.16 Keep session as routine | After a workout: "Keep this as a routine", name field, Plan picker, "Save as routine", saved/failed states, Try again | `KeepSessionAsRoutineCard` `:668-767` | `RoutineFromWorkout` (`ST/RoutineFromWorkout.swift`) | Session editor (strength) / Entry ("From a session") | Android `ForgePlans.kt:737`. Hosted in workout detail, not only plans |

### 9b. Plan editor `TrainingProgramEditorView` (`TrainingProgramViews.swift:46`)

| Item | What it does | Where | Core type | Proposed Studio home | Notes |
|---|---|---|---|---|---|
| 9.17 Name | Text field | `:72` | `TrainingProgram.title` | Plan settings | |
| 9.18 Kind | Picker Strength / Conditioning / Mobility | `:73-77` | `TrainingProgramKind` | Plan settings (mode) | Conditioning and mobility plans exist only here; one strength plan + one other kind at a time |
| 9.19 Notes | Free text | `:78` | `TrainingProgram.notes` | Plan settings | |
| 9.20 Explanation | "One strength plan is followed at a time, and one plan of another kind can run beside it." | `:82` | | Plan settings | Rule must survive or be restated |
| 9.21 Sessions per week stepper | "What this plan asks of a week" | `:86-89` | `TrainingProgramTargets.sessionsPerWeek` | Week card | |
| 9.22 Cardio minutes per week stepper | | `:90-94` | `TrainingProgramTargets.cardioMinutesPerWeek` | Week card | Cardio target only editable here |
| 9.23 Block toggle "Run for a set number of weeks" | + Stepper 2...52 weeks | `:101-103` | `TrainingProgramBlock.weeks` | Season band | Range 2...52 here vs 4...16 on the board |
| 9.24 Lighter final week toggle | | `:104` | `deloadInFinalWeek` | Plan settings (deload) | |
| 9.25 "A lighter week every few weeks" | Toggle + Stepper "Every n weeks" | `:105-111` | `deloadEveryWeeks` | Plan settings (deload) | |
| 9.26 Prescriptions over the block | Picker: Only what you earn / A weight step each week / A set more each week | `:112-117` | `BlockProgressionPolicy` | Plan settings (progression) | |
| 9.27 Save / Cancel | | `:129-137` | | Plan settings | |

### 9c. Training hub (`TrainingHubView.swift`, 4582 lines; reached from "Plan and library")

| Item | What it does | Where | Core type | Proposed Studio home | Notes |
|---|---|---|---|---|---|
| 9.28 Hub header "Training plan" + coach card | | `S/TrainingHubView.swift:272-290` | `CoachCardButton` | Entry | |
| 9.29 Start card / Resume workout | "Workout in progress", Resume | `:301-315` | `ActiveSessionController` | Guided session | |
| 9.30 This week card + Edit | 7-day strip, dot where routines, tap a day to edit that date; "Edit" opens schedule editor | `:329-362` | `TrainingPlan` | Week board | |
| 9.31 Day editor (one-day override) | Toggle "Rest day", routines toggles, "Use weekly schedule"; "A day change affects this date only" | `TrainingDayEditorView` `:4506`, saved `saveOverride` | `TrainingDayOverride` | Week board | |
| 9.32 Weekly schedule editor | Per weekday toggles for each routine of the plan; "Create or add a routine before building your week" | `TrainingScheduleEditorView` `:4446` | `TrainingProgram.schedule` | Week board | One plan only (comment `:106-113`) |
| 9.33 Plans card + "New plan" menu | Build a plan / Ready-made plans / Empty plan | `:365-380` | | Entry | |
| 9.34 Plan rows | Name, "n days a week", "Week n of m" / "Block finished" / "n week block", "lighter week", "Resting", "Following" badge; sorted active first | `:384-447` | `TrainingBlockState.shown` | Entry (existing plans list) | |
| 9.35 Routines card + "Add" | Empty state "Build a repeatable plan" with Build a plan / New routine; Forge routine rows with muscle picture, play button, options | `:449-555` | `TrainingRoutine` | Week board / Session editor | |
| 9.36 Add-actions sheet | Build a plan; Ready-made plans; New routine; A routine from a template; Exercise library; Share training plan; Export plan as PDF; Import training plan; Import Hevy routines; Import OpenGym plan; Import FitNotes or Strong history; Log past workout | `AddRoutineActionsSheet` `:3886-3940` | `TrainingExchange`, `TrainingRoutineImport` | Entry (Import and share) | Twelve entries, all must have a Studio home |
| 9.37 Starter plans sheet | Starter routines list, "Templates are editable and stay on your device" | `:632-660`, `TrainingStarterCatalog.starterRoutines()` | `TrainingStarterCatalog` | Entry | "A routine from a template" |
| 9.38 Routine actions sheet | Preview / Edit / Duplicate | `RoutineActionsSheet` `:3942` | | Session editor (strength) | |
| 9.39 Routine preview | Muscle preview, workout preview with sets/rest, warm-up, superset, "Start workout" | `TrainingRoutinePreviewView` `:4206` | `SessionEstimate` | Session editor (strength) / Guided session | |
| 9.40 Routine editor | Name, notes, "Exclude from automatic progression", muscle preview, scheduled weekday toggles ("Other routines on the same days stay; one-day change takes priority"), exercises list with Superset / Remove superset, Add exercise, "About n minutes", Progression (Off / Linear / Double progression / Greyskull LP / Time progression, rep range, weight step, "Deload after n misses"), Delete routine | `RoutineEditorView` `:3984-4204` | `ProgressionPolicy`, `RoutineEditing` | Session editor (strength) | Android `A/ForgeRoutineEditor.kt` |
| 9.41 Exercise-in-routine editor | Rest seconds (0...600 step 15), bar weight, exercise notes, sets list, Add working set, Add warm-up set, progression override ("Use routine default" or any method) | `RoutineExerciseEditor` `:4297` | `RoutineExercise`, `WarmupPlanner` (`ST/WarmupPlanner.swift`) | Session editor (strength) | |
| 9.42 Set editor | Type working / warm-up; technique Normal / Drop set / Rest-pause / AMRAP / To failure; reps min/max, weight, duration fields | `RoutineSetEditor` `:4353` | `TrainingSetPhase`, `TrainingSetIntensifier` | Session editor (strength) | |
| 9.43 Exercise library | Pick / add exercises | `TrainingExerciseLibraryView` (hub `:218`, `:3258`) | `TrainingCatalog`, `BundledExerciseCatalog` | Session editor (strength) | Equipment filter via `TrainingPreferences.availableEquipment` |
| 9.44 Routine import preview | Pick Hevy / OpenGym routines, mark imported-before, "Add to my weekly schedule", note "Only routines are imported ..." | `TrainingRoutineImportPreviewView` `:769` | `RoutineImportPreview` | Entry (Import) | |
| 9.45 History import preview | FitNotes / Strong CSV counts (workouts, exercises, sets) and notes | `TrainingHistoryImportPreviewView` `:888` | `HistoryImportPreview` | Athlete profile page (history) | History, not a plan; feeds experience |
| 9.46 Log past workout | | `PastWorkoutStartView` `:1373` | | NEW: not planner (keep in Training tab) | |
| 9.47 Analysis rows | Links to Training Load, Strength, Cardio | `:556-592` | | NEW: not planner | Keep as-is |
| 9.48 Share plan / PDF | `exportPlan`, `exportPlanPDF` | `:728-760` | `planArchiveData` | Plan settings | |
| 9.49 Start sheet "Start today's plan" | Strength start card with today's routines, freestyle, saved routines | `S/WorkoutSelectionScreen.swift:272-390` | `TrainingContext.plan` | Guided session | |

---

## 10. Training tab planning surfaces (`F/ForgeTrainingFlagship.swift`, `F/ForgeWeekPlanView.swift`, `S/TrainingFlagshipViews.swift`, `S/TrainingPlanChecks.swift`, `S/TrainingGuidanceViews.swift`)

Android: `A/ForgeTrainingFlagship.kt` (`PlanTodayCard` 366, `PlanPage` 437, `PlanSetupDialog` 539, `NewPlanSheet` 746, `UnwellDialog` 519, `BodyCareDialog` 702, `RaceDatePicker` 800), `A/ForgeWeekPlan.kt:65`, `A/ForgePlanChecks.kt`.

### 10a. Your plans, new plan chooser

| Item | What it does | Where | Core type | Proposed Studio home | Notes |
|---|---|---|---|---|---|
| 10.1 "Your plans" section | Safety notes, then strength card, walk card, run card, New plan row, coach chip, Detailed offer | `F/ForgeTrainingFlagship.swift:60-97` | `TrainingGuidanceReader.Snapshot` | Entry + Today card | Section can be hidden/arranged (`F/ForgeTrainingLayout.swift:39`) |
| 10.2 "Week" link | Opens week plan page | `:66-73` | | Week board | |
| 10.3 "New plan" row | Opens chooser | `:144-163` | | Entry (New plan chooser) | |
| 10.4 New plan chooser sheet | "Which plan?": Strength / Walking / Running, one line each; a running plan already there is not offered again | `ForgeNewPlanSheet` `:663-716`, texts `newPlanQuestion`, `strengthPlanPitch`, `walkPlanPitch`, `runPlanPitch` | `LadderPlan.Kind` | Entry (New plan chooser) | Only 3 choices today: conditioning, mobility, race, hybrid have no door here |
| 10.5 Sequential sheets rule | Chooser closes first, then the chosen sheet opens | `:132-141` | | Entry | UI constraint |
| 10.6 Safety notes | Doctor note + "I have had it checked" (clear warnings), pregnancy / postpartum signs, clearance note, RED-S "professional" note, pulse-medication yes/no | `TrainingSafetyNotes` `S/TrainingFlagshipViews.swift:64-125` | `TrainingSafety.Constraints` (`SA/TrainingSafety.swift`) | Health card (and banner on Week board) | Warning signs stop progression and test steps |
| 10.7 "Go easy on a body part" | Sheet: part picker, how long (1 week / 2 weeks / until removed), caption | `BodyCareSheet` `S/TrainingFlagshipViews.swift:386`, rows `F/ForgeTrainingFlagship.swift:182-240` | `BodyCare`, `BodyCarePrefs` | Body card | Same marks as 2.41 |
| 10.8 Spared-part rows | "Sparing <part> until ..." with Remove | `F/ForgeTrainingFlagship.swift:207-223` | `TrainingFlagshipText.sparing` | Body card | |
| 10.9 "Not feeling well?" | Warning-sign toggles + footer, Save pauses advice/step-ups/tests | `TrainingUnwellSheet` `S/TrainingFlagshipViews.swift:26-60` | `TrainingSafety.WarningSign`, `Settings.report` | Health card | |
| 10.10 Detailed-mode offer line | "Show Detailed" / "Keep simple", once after ~4 weeks | `ForgeModeOfferLine` `:481-498`, `TrainingModeOffer` `S/TrainingFlagshipViews.swift:375` | `TrainingDetailMode` | Plan settings (mode) | |
| 10.11 Mode setting | Segmented Simple / Detailed + caption | `TrainingModeSettings` `S/TrainingFlagshipViews.swift:356` and in `TrainingSettingsSheet` (`S/TrainingGuidanceViews.swift:150-190`) | `TrainingDetailMode` | Plan settings (mode) | Governs which levers show (3.5) |

### 10b. Walking and running plans (ladders) and the race plan

| Item | What it does | Where | Core type | Proposed Studio home | Notes |
|---|---|---|---|---|---|
| 10.12 Ladder state read | Plan settings, current step, this week's days (-3 to +6) | `TrainingLadderState.read` `S/TrainingFlagshipViews.swift:128-145` | `LadderPlan`, `LadderProgress.currentStep(holdProgression:)`, `PlannedDay` | Week board | Settings in `UserDefaults` keys `training.walkPlan`/`training.runPlan`, days in the store |
| 10.13 Setup sheet intro | Walking / running plan intro text (new plan only) | `TrainingLadderSetupSheet` `:147,189-195` | `TrainingFlagshipText.walkPlanIntro/runPlanIntro` | Strategy choice | |
| 10.14 Run kind picker | Segmented tier: Beginner (run and walk in turns) / Leisure (easy runs that grow) / Ambitious (race); race tier hidden when the safety layer bars it (under 18, pregnancy) | `:176-179,196-203` | `LadderPlan.Tier`, `noAmbitiousTier` | Strategy choice | Walking has one tier only |
| 10.15 Race date | DatePicker, earliest 4 weeks out | `:204-209,181` | `LadderPlan.raceDay` | Season band | Race plan |
| 10.16 Race distance picker | `RunAnchor.RaceDistance` options (5K, 10K, ... via `RunTimesText.distance`) | `:210-212` | `RunAnchor.RaceDistance` | Goal stack card | |
| 10.17 Weekly minutes now | Stepper 60...600 step 15, "weeklyMinutesNow", `weeklyMinutes(n)` | `:213-219` | `LadderPlan.startMinutes` | Week card | Starting volume for `RunWeekPlanner` |
| 10.18 Race intro text | `raceIntro` | `:206` | | Season band | |
| 10.19 Run days | Seven weekday round buttons (2-letter), min one day | `:222-244` | `LadderPlan.weekdays` | Week card | Caption `daysCaption` |
| 10.20 Start at step | Picker "Stage n of m" + session description; hidden when editing; ladder from `LadderCatalog` | `:245-258` | `LadderCatalog.ladder`, `LadderPlan.startStep` | Strategy choice / Session editor (endurance steps) | Experienced walker starts higher |
| 10.21 Pain note | "painNote" footer | `:256` | | Health card | |
| 10.22 Start / Done button | New plan starts today; changed plan keeps start and stage while tier is the same, else restarts | `:272-295` | `LadderPlan` encode, `repo.refreshTrainingGuidance` | Week board (Save) | Disabled with no days |
| 10.23 Plan settings (existing) | Same sheet as edit: days, kind, race; saving keeps where it stands | `:147-175,260-265`; opened `F/...:102-105` via slider button `ForgePlanSettingsButton` `:520` | | Plan settings | |
| 10.24 End plan | Destructive "End plan" with confirmation; removes setting and writes `LadderPlanSync.end` (open days ended) | setup `:260-265,300-309`, page `F/...:365-381,465-473` | `LadderPlanSync.end` (`SC/LadderPlanSync.swift`) | Plan settings | Confirmation-gated; raw data stays |
| 10.25 Today card (walk/run) | Symbol tile, overline "Today" or day name, session headline, line `planLine`, plan bar, answers | `ForgePlanTodayCard` `:247-335` | `LadderProgress.step(of:)` | Today card | One card per kind |
| 10.26 Answer buttons | Done (filled), menu: "It hurt" (painful) / "Skipped"; done or skipped shows state and Undo | `:285-316,331-338` | `LadderPlanSync.Answer` (done, painful, skipped, undo) | Today card / Guided session | Painful answer holds progression |
| 10.27 Plan bar | Thin progress bar: stage share or race weeks gone | `ForgePlanBar` `:502`, `ForgeLadderPlanPage.share` `:392` | `LadderPlan.weeksToRace` | Season band | One rule for bar and ring |
| 10.28 Ladder plan page | Ring header with plan progress, race distance and date, current step description | `ForgeLadderPlanPage` `:343-429` | `RunAnchor.RaceDistance` | Plan audit page | |
| 10.29 Coming days list | Days >= today with step description, done check | `:432-462` | `LadderProgress.step(of:)` | Week board | |
| 10.30 "How it grows" text | `howItGrows` vs `howItGrowsRace` | `:356-364` | | Plan settings | Explains 10 % growth, ceiling 20 %, lighter week every 4th, taper |
| 10.31 Ladder step catalog | Walk / run ladders; block kinds walk, briskWalk, incline, easyRun, steadyRun, hardRun | `ST/LadderPlan.swift:25-190` | `LadderBlock`, `LadderStep`, `LadderCatalog` | Session editor (endurance steps) | Not editable today; Studio should make steps editable or at least viewable |
| 10.32 Race week planner | `week(kind:days:lastWeekMinutes:startMinutes:weekIndex:...)`: sessions easy / long / threshold / intervals, phases base / build / peak / taper / race, reasons grew / capped / lighter / taper / raceWeek / start; guards 1.10 session, 1.10 weekly, 1.20 ceiling, lighter every 4 weeks at 0.80, long 0.30, hard 0.20, easy floor 0.80, taper 0.70 and 0.50 | `ST/RunWeekPlanner.swift:20-160` | `RunWeekPlanner` | Season band + Session editor (endurance steps) | Not user-editable; phase must be shown on the Season band |
| 10.33 Ladder entries to store | Writes planned days for the walk/run source | `SC/LadderPlanSync.swift`, `ST/LadderPlan.swift:269 entries` | `LadderProgress.entries` | Week board | Capped by `longestRecentMinutes` (`:259`) |
| 10.34 Hybrid conflicts | Heavy leg day within two days before a key run: label per conflict with suggested day | `F/ForgeWeekPlanView.swift:72-82,115-125` | `HybridWeek.conflicts` (`ST/HybridWeek.swift:49`), `HybridWeekText.conflict` | Simulation page + Week board banner | Also `HybridWeek.fits(budgetMinutes:)` (`:68`) and `taperedSets` (`:74`) for race taper, `leansOnLegs` (`:89`): not surfaced in UI |

### 10c. Strength plan card and plan-followed checks

| Item | What it does | Where | Core type | Proposed Studio home | Notes |
|---|---|---|---|---|---|
| 10.35 Strength plan card | Muscle picture of today's/next routine, overline Today or day name, routine title, "n exercises . progress", block bar | `ForgeStrengthPlanCard` `F/ForgeTrainingFlagship.swift:541-659` | `TrainingFlagshipText.strengthProgress`, `TrainingBlockState.resolve` | Today card | Tap opens plan page (9.1). Start lives in the tab's big button |
| 10.36 Card menu | Shorter, please; Other routine (coach); "More today" other routines start; "Not today" with six reasons or "Just skip it" | `:589-624` | `PlanSkipReason`, `TrainingHubModel.skipToday` | Today card | Coach items only with coach on |
| 10.37 Next strength session | First routine in the coming 7 days when none open today | `:39-49` | `hub.routines(on:)` | Today card | |
| 10.38 "Start training" big button + chips | Opens shared start sheet; chip menu: Add workout, Live, Interval timer | `F/ForgeTrainingView.swift:238-266` | | Guided session | Not planner but the door into a planned session |
| 10.39 Lighter-week check | "A lighter week?" names main lifts that slipped, "Take a lighter week" / "Not now" | `PlanChecksView.lighterCard` `S/TrainingPlanChecks.swift:123-135` | `LighterWeekOffer.evaluate/applies/mainLifts` (`ST/LighterWeekOffer.swift`), `LighterWeekReading.offer` (`SC/LighterWeekReading.swift`) | Updates inbox | Answer written to program; diet-aware (`dieting`) |
| 10.40 Test-week check | "Did the weights fit?": per exercise old to new weight toggles (all on), "Take the checked weights" / "Keep them as they are" | `testCard` `:137-168` | `TestWeekCheck.suggestions/taking` (`ST/TestWeekCheck.swift:35,80`) | Updates inbox | Uses `weightStepKg`; marks `testWeekAnswered` |
| 10.41 Still-hurts check | "Does it still hurt? <part>": Still hurts / It is fine | `hurtCard` `:170-181` | `BodyCare.toAsk/answer` | Updates inbox | |
| 10.42 Checks host | Inline on the plan page (planId) and in the Updates inbox | `PlanChecks.load` `:36-64` | `PlanChecks` | Updates inbox | Android `A/ForgePlanChecks.kt:62,163` |
| 10.43 Yesterday check | "How was yesterday?" effort (`YesterdayCheck.Effort`) and soreness chips | `YesterdayCheckCard` `S/TrainingFlagshipViews.swift:315-353` | `YesterdayAnswer` | Updates inbox | Feeds advice, not a plan edit |
| 10.44 Training advice card | Headline/reason, offers (incl. `.planned`), "easier fits <routine>", "Move to tomorrow" | `TrainingAdviceCard` `S/TrainingGuidanceViews.swift:14-96` | `TrainingGuidanceReader.movablePlan` (`Strand/Data/TrainingGuidanceReader.swift:88`) | Today card | Moves a planned session to tomorrow |
| 10.45 Enough this week | Minutes line and strength-days line vs target, carried, balance hint, "What this means" | `TrainingEnoughCard` `S/TrainingGuidanceViews.swift:99`, `ForgeEnoughWeekCard` `F/ForgeTrainingFlagship.swift:1002` | `EnoughTarget`, `TrainingFocus` | Goal stack card / Week card | |
| 10.46 Weekly goal sheet | Where the target comes from (WHO, focus, own), own goal: active minutes and strength days | `TrainingWeeklyGoalSheet` `S/TrainingGuidanceViews.swift:~262`, host `F/...:1050` | `OwnWeeklyGoal`, `TrainingFocus` | Goal stack card | Plan-like target; keep |
| 10.47 Training settings sheet | Focus picker, Simple/Detailed, "pulse unreliable" toggle, "morning advice" toggle, "lab instruments" toggle, health block (pregnancy picker, known condition, pulse medication) | `TrainingSettingsSheet` `S/TrainingGuidanceViews.swift:150-250` | `TrainingGuidancePrefs`, `TrainingSafety` | Plan settings + Health card | Host `F/ForgeTrainingView.swift:150` |
| 10.48 Fitness profile + self tests | "Your fitness" dimensions vs 8 weeks ago, self-test list | `ForgeFitnessProfileCard` `F/...:720`, `ForgeSelfTestsSection` `:1098` | `FitnessProfile`, `SelfTests` | Athlete profile page | Not editing a plan but feeds experience |
| 10.49 What works card | Which recommendations helped | `ForgeWhatWorksCard` `F/...:816` | | Plan audit page | |

### 10d. This week's plan page (`ForgeWeekPlanView`)

| Item | What it does | Where | Core type | Proposed Studio home | Notes |
|---|---|---|---|---|---|
| 10.50 Header | "This week's plan" detail header | `F/ForgeWeekPlanView.swift:69` | | Week board | |
| 10.51 Effort columns | Per day Effort bar: filled = done, dashed = planned target | `:131-166` | `ForgeToday.effortText` | Week board | |
| 10.52 Day rows | Date, title (done sports, else first planned, else "Nothing planned"/"No workout"), detail ("done - Effort", extra items, "target Effort about"), tags done / today | `:171-211` | `CoachPlanStore.proposals(forDay:)`, `hub.routines(on:)` | Week board | Merges coach sessions + strength routines; ladders are NOT here |
| 10.53 Conflicts block | Heavy leg day too close before a key run | `:72-82` | `HybridWeek` | Simulation page | See 10.34 |
| 10.54 "Schedule and routines" link | Opens the hub | `:90-95` | | Week board | |
| 10.55 Coach chip | See 6.18 | `:96-99` | | Coach draft review | |
| 10.56 Week start | `training.weekStartsOn` Monday / Sunday | `S/SettingsView.swift:1972` | `TrainingWeekStart` | Plan settings | Setting text: "Used by training, the weekly review, Trends and the goal calendar." |

---

## 11. Core types the UI calls

| Type | Where | Used by |
|---|---|---|
| `PlanIntake` (Card, Known, Path, Prefill, EatingGoal, Lever, `levers`, `turnsIntoOwnPlan`, `typicalDays`, `equipment(for:)`, `suggestedEating`) | `ST/PlanIntake.swift` | builder, board, levers |
| `PlanBuilder` (`build`, `draft`, `weekShape`, `moving`, `replacing`), `PlanRequest`, `PlanLimits`, `PlanNote`, `TrainingExperience`, `TrainingEmphasis` | `ST/PlanBuilder.swift` | board |
| `PlanShaping` types: `PlanPin`, `PlanReason`, `PlanDraft`, `PlanPinSlot`, `draft(template:)` | `ST/PlanShaping.swift` | board, swaps |
| `PlanReview`, `PlanHistory`, `Finding` | `ST/PlanReview.swift` | review card |
| `WeekReview` (First, Second, Review) | `ST/WeekReview.swift` | plan page |
| `TestWeekCheck`, `LighterWeekOffer`, `LighterWeekReading` (SC) | `ST/`, `SC/LighterWeekReading.swift` | plan checks |
| `LadderPlan`, `LadderStep`, `LadderBlock`, `LadderCatalog`, `LadderProgress`, `LadderPlanSync` (SC) | `ST/LadderPlan.swift`, `SC/LadderPlanSync.swift` | walk and run plans, race plan |
| `RunWeekPlanner`, `RunAnchor.RaceDistance` | `ST/RunWeekPlanner.swift` | race plan |
| `HybridWeek`, `PlanEndurance` | `ST/HybridWeek.swift` | conflicts, board |
| `TrainingProgram`, `TrainingProgramKind`, `TrainingProgramTargets`, `TrainingProgramOrigin`, `TrainingProgramBlock`, `BlockProgressionPolicy` | `ST/TrainingProgram.swift` | plan page, editor |
| `TrainingProgramCatalog` | `ST/TrainingProgramCatalog.swift` | templates |
| `PlanBoardMemory` (`of`, `request(for:)`, `rebuilds`, `madeOwn`, `replacing`) | `ST/PlanBoardMemory.swift` | Adjust |
| `PlanIntent` (Goal, Cue, Place, Urgency) and `PlanIntentText` | `ST/PlanIntent.swift` | goal card, if-then |
| `TrainingBlockState`, `BlockPrescription`, `BlockReport`, `TrainingRotation` | `ST/` | blocks, lighter weeks |
| `PlannedWeek`, `PlannedDay` (Source routine / coach / runPlan / walkPlan, Intent, Family, Status) | `ST/PlannedWeek.swift` | store of planned days |
| `PlanSkipReason`, `PlannedToday` | `ST/` | skip, today |
| `EquipmentProfiles`, `TrainingEquipmentCatalog`, `BodyCare`, `ExerciseSwap`, `ExperienceCheck`, `SessionEstimate`, `VolumeTargets`, `WarmupPlanner`, `ProgressionEngine` | `ST/` | place card, body card, swap, experience, review |
| `PlanCoachBrief`, `PlanSafety`, `PlanEatingGoal`, `LighterWeekReading` | `SC/` | coach, safety, eating |
| `TrainingSafety` (Settings, Constraints, WarningSign, LifeState), `TrainingGuidance` | `SA/TrainingSafety.swift`, `SA/TrainingGuidance.swift` | health, notes |
| `PlanProposal`, `CoachPlanStore`, `PlanTodaySelection`, `PlanReminder`, `PlanWorkoutMatcher`, `CoachRecommendationAdaptation` | `Strand/AI/` | coach sessions (app-target Swift, not core; Android reaches them through its own coach code) |

Note for the core-first rule: `PlanProposal`/`CoachPlanStore`/`PlanTodaySelection` are app-target Swift today
(`Strand/AI/`); the comments say the rules are "shared with the Android core". The Studio's single week board needs
coach sessions, ladder days and routines as one list, so this is the piece that most likely needs to move into
`Packages/`.

---

## 12. Things that have no obvious home

1. **Conditioning and mobility plan kinds** (editor picker 9.18). The strength planner builds strength only; the
   plan editor lets a wearer create "Conditioning" or "Mobility" plans, which have no builder, no board and no steps.
   Proposed: Session editor (mobility) and Session editor (endurance steps) cover sessions, but there is no
   generator. NEW: "Plan kind" gate in the Entry chooser.
2. **"One strength plan followed at a time, one plan of another kind beside it"** (9.20, 1.18, 8.5). The Studio week
   board holds several plan kinds at once; the active/resting rule needs restating per kind. NEW: "Active plans" list
   on the board or in Plan settings.
3. **Resting (saved, not followed) plans and Follow / Let rest** (9.2, 9.34). Ladders have no resting state, only
   "end plan". NEW: plan library (list with following badge).
4. **Import and share** (9.36, 9.44, 9.45, 9.48, 8.10, 8.11): Hevy routines, OpenGym plan, Strong/FitNotes history,
   plan JSON, PDF export, "Log past workout". Closest: Entry (New plan chooser) for imports, Plan settings for
   export. NEW: "Import and share" sheet.
5. **Exercise library** (9.43) and **warm-up planner / set techniques / supersets / progression policies** (9.40-9.42):
   fit Session editor (strength) but are a large editor, not a card.
6. **Keep this session as a routine** (9.16): starts from a finished workout, not from the Studio. NEW: "From a
   session" door in the Entry chooser.
7. **Per-day override** ("a day change affects this date only", 9.31) and **Move to tomorrow** (10.44): Week board
   needs a one-day exception layer distinct from the weekly schedule.
8. **Coach plan book consent flow** (6.1-6.5): accept asks a time, "Not this one", effect feedback with
   adaptation. Closest Coach draft review, but it handles single days, whereas Coach draft review is about a whole
   plan draft. Both needed.
9. **Reconciliation of planned vs actual workouts** (5.3, 6.2): link or reject a detected workout. Closest Updates
   inbox.
10. **Effect feedback on recommendations** (6.8): Plan audit page.
11. **Yesterday check, Training advice, Enough this week, weekly goal sheet, focus** (10.43-10.47): training
    guidance, not plan editing. Closest Goal stack card (weekly target) and Updates inbox; the rest may stay on the
    Training tab.
12. **Self tests and fitness profile** (10.48): Athlete profile page, but they are measurements, not planning.
13. **Detailed vs Simple mode** (10.10, 10.11, 3.5): needs an explicit Studio-wide rule on which parts are hidden in
    Simple (levers experience, emphasis, block, weight step, if-then, date are Detailed only).
14. **Tell the coach about you** (1.4) and **coach critiques** (3.2): Coach draft review, but it needs a place before
    the first card (Entry) as well as on the board.
15. **Today widgets and tile board** (5.9, E8): the unified week must feed `.weekPlan` widget and the week-plan tile;
    not a Studio part.
16. **Race plan phases and guards** (10.32): shown nowhere in the UI today beyond the "How it grows" text and the
    ring; the Season band is new surface area, not a move of existing UI.
17. **Ladder step contents** (10.31): the walking and running ladders (names, blocks, minutes) are not viewable as a
    list today, only today's step. Session editor (endurance steps) is new.
18. **Hybrid helpers never surfaced** (`HybridWeek.fits(budgetMinutes:)`, `taperedSets`, `leansOnLegs`,
    `ST/HybridWeek.swift:68-102`): core logic with no UI caller found in the screens read. Confirm before relying on
    them.
19. **`TrainingProgramTargets.cardioMinutesPerWeek`** (9.22): only editable in the plan editor and shown in the
    targets card; no board lever.
20. **Eating plan link** (2.46): the nutrition card writes `DietPlan` and hides itself when a plan exists; the Studio
    Nutrition card needs the same rule, and `DietTrainingPlan` (`Strand/Data/DietTrainingPlan.swift`) feeds
    `LighterWeekReading` (diet-aware lighter week).

## 13. Duplicates between screens

| Duplicate | Locations | Suggestion |
|---|---|---|
| Template pickers: "Ready-made plans" list vs "A proven system" sheet | 1.23-1.26 (`TrainingTemplateListView`, resting save, week strips) vs 2.30/2.33 (`PlanTemplatePicker`, becomes the plan via the board) | One picker in Entry; keep both behaviours: save as resting, or take to the board |
| If-then / "When" cue | 1.15-1.16 (save screen) vs 3.15 (lever editor) | One control in Week card |
| Skip reasons | `PlanSkipReason` (strength, 4.6) vs `PlanProposal.SkipReason` (coach, 6.6) | Same six reasons; unify the type |
| Sore-spot marks | Body card chips (2.41), "Go easy on" sheet (10.7), still-hurts check (10.41), plan-board hero pill | One `BodyCare` writer, one editor |
| Health questions | Health card (2.42-2.45), `TrainingSafetyNotes` (10.6), `TrainingUnwellSheet` (10.9), `TrainingSettingsSheet` health block (10.47), Settings | One Health card, one safety record |
| Mode switch | `TrainingModeSettings` (10.11), settings sheet segmented picker, Detailed offer line (10.10) | One control in Plan settings |
| Weekly schedule | Plan page routines card (9.12), hub week card + schedule editor (9.30, 9.32), `ForgeWeekPlanView` (10.52), board columns (3.19), lever "days" | One Week board |
| Block settings | Board lever "block" (3.13: 4...16 weeks, last week lighter) vs plan editor (9.23-9.26: 2...52 weeks, extra deload rules, progression policy) | One Season band + Plan settings; keep the wider range and the three progression policies |
| Goal display | `CoachPlanView.goalContextCard` (6.3), `JourneyView` (7.x), plan page `intentCard` (9.5), `PlanIntent` on the goal tile (2.29) | One Goal stack card |
| Plan checks | Updates inbox and the plan page show the same three checks | Keep both hosts, one component |
| "Adjust plan" | Plan page action (9.13), `PlanBoardText.adjustPlan`, Updates inbox plan offer "Adjust plan" (`UpdatesInboxView.swift:394-397`), block card "Adjust" (9.6) | One entry point, many doors |
| Strength skip / today logic | `TrainingHubModel.skipToday` (8.3) vs card menu (10.36) vs hub routine rows | One Today card |
| Walking vs running plan setup | Same `TrainingLadderSetupSheet` for both with `kind` branches | Keep one sheet, tier/race only for run |
| Coach "plan today" prompts | `ForgeTrainingFlagship` chip (6.17), strength card menu (6.19), week plan chip (6.18), `Strand/Screens/CoachEntry.swift:442` | One coach entry per context |
| Two board hosts | `TrainingPlanBuilderView` as sheet from the Training tab, from the plan page ("New goal", "Adjust"), and from the hub | One Studio |
| Two skins | `TrainingHubView` is the pre-Forge hub (`forgeHubSkin` branches `:449-555`) still reached through "Plan and library" | Retire only after every item above has a home |

---

## 14. Counts

See the report returned with this file for the totals (items per section, items with no obvious home).
