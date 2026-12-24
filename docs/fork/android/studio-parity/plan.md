# Training Studio parity: plan group (`studio.plan.*`)

iOS files: `StudioPlanView.swift` (StudioPlanView, StudioForecastPage, StudioOutlookRow), `StudioSeasonBand.swift`,
`StudioWeekBoard.swift`, `StudioSessionSheet.swift`, `StudioAuditView.swift`, `StudioAthleteProfileView.swift`.

Android: `android/.../ui/forge/studio/ForgeStudioPlan.kt` (plan page, forecast page, outlook row),
`ForgeStudioPlanBoard.kt` (season band, week board), `ForgeStudioPlanSheet.kt` (session sheet),
`ForgeStudioPlanAudit.kt` (audit, athlete profile). Core: `Packages/NoopCoreJNI/Sources/NoopCore/CoreStudioPlan.swift`.
Shared rules moved out of the iOS views: `Strand/Screens/StudioPlanLogic.swift` (`StudioPlanLogic`,
`StudioSessionSheetLogic`, `StudioAuditLogic`, `StudioAthleteProfileLogic`), symlinked into NoopCore `Shared/`; the
iOS views call it with no change in behaviour.

Ops: `studio.plan.page`, `.extras`, `.save`, `.move`, `.sessionSave`, `.sessionRemove`, `.stepUp`, `.notYet`, `.rate`,
`.sheet`, `.forecast`, `.makeAudit`, `.audit`, `.profile`, `.bandWords`.

Legend: [ ] missing, [x] on Android.

## StudioPlanView
- [x] Plan hero (photo, name, week line, figures) at the top, under the status bar (`StudioPlanHero`, kit)
- [x] Bar: back, the plan's name once the hero has scrolled under it (hero bottom < 110), menu button white on the photo, accent once the photo is gone; label "Plan options"
- [x] Menu: plan check (`StudioWarmText.auditTitle`, checklist), forecast (`forecastTitle`, chart symbol), "What your training shows" (person.text.rectangle), "Reminders" (bell), divider, "Put plan aside" (destructive, pause.circle)
- [x] Put aside: confirmation "Put this plan aside?" with its message, "Put aside" (destructive); rests the plan, then the page closes
- [x] Season band in a card, selected week starts at the current week (else 0)
- [x] Week header: "Week n of N" (title, bold), date range, phase capsule; merged as a heading
- [x] Week mix (`StudioWeekMix`, kit)
- [x] Notice line (info.circle, caption) with what the validator changed, faded in and out
- [x] Week board for the selected week, cross-fade with a small rise on a week change
- [x] Board rule: a session moves only to today or later (`movable`, core)
- [x] Tap a session: session sheet with that week; nutrition line and today's routine resolved by the core
- [x] Move: `StudioPlanLogic.moved`, then validated and stored (`studio.plan.move`)
- [x] Save from the sheet: whole-plan swaps first, liked exercises, then this week's edit (`StudioPlanLogic.edited`), validated and stored; pending swaps and likes cleared on save and on cancel
- [x] Remove from the sheet: `plan.removing`, validated and stored
- [x] Rate an exercise: liked ones kept for the save, the rating stored at once (`studio.rate`)
- [x] Start guided from the sheet: full-screen `StudioGuidedSessionView` with `{session, planId, week, profile}` (session group records the finish)
- [x] Start strength from the sheet: only a strength session whose routine is open in the logger today (`StudioMaterialize.routine(of:among:)` over today's open, not skipped routines); `onStartRoutine({"id"})`
- [x] Balance step-up offer (`StudioBalanceLevel.offersStepUp`): "Ready for the next level?" with figure.stand, the next level's text, "Step up" (filled) and "Not yet"
- [x] AgeLess line: hourglass, headline, basis, countdown; detailed mode toggles the minutes on tap; "Change your answers" / "Start from your own week" when not measured, opens `StudioAgeLessAnswersSheet`
- [x] Food week line (health goal, from the food log): "This week: vegetables n of 5 portions a day." plus "Whole grains on n days." as its own sentence; leaf symbol
- [x] Weight card for a weight-loss plan (`StudioWeightCard`, session group) with the snapshot, motives and picture
- [x] Reminders sheet (`StudioRemindersSheet`, session group)
- [x] Validation on every edit through the one validator (`StudioPlanLogic.checked`)
- [ ] Hero-gone bar animation (iOS eases the bar in over 0.2 s; Android switches at once)
- [ ] Spring animation on week change of the title's number (`contentTransition(.numericText)`)

## StudioForecastPage
- [x] Photo header 300 high: first goal's photo (else goalPhoto_fitness), plan name as eyebrow, forecast title; photo page chrome
- [x] Simulates the plan on open (`studio.simulate`)
- [x] Forecast chart in a card, 240 high, event day flagged (`StudioForecastChart`, builder group, from `CoreStudioBuilder.chart`)
- [x] One outlook row per goal outlook
- [x] Note "The curve shows how fresh you are likely to be..."
- [x] Spinner while no forecast, 240 high

## StudioOutlookRow
- [x] Goal's deep symbol (40) in the goal's tint, goal title (callout semibold), outlook line, coverage word (footnote semibold); in a card, one accessibility element

## StudioSeasonBand
- [x] Weeks as columns over the season curve (`StudioSeasonCurve`, kit), slot = band width shared out, at least 24 scaled
- [x] Curve 120 high (40 compact), scale lines labelled (not compact)
- [x] Phase strip over the columns (not compact): runs placed by their first week, name only when the run is at least 48 wide, current run darker
- [x] Week number under each column, bold when selected; a dot under the current week
- [x] Tap selects; scrolls to the current week on appear and centres the selected week on change
- [x] Scale words (durations of the top and half level) at the visible right edge, outside the scroll (`studio.plan.bandWords`)
- [x] Selection haptic
- [x] Accessibility per week: "Week n", phase, "n min planned", "Lighter week", "Event", "This week"; selected state
- [ ] Phase name shrinking to 0.7 (`minimumScaleFactor`); Android ellipsises instead
- [ ] Text size caps of the strip and scale (`dynamicTypeSize(...xxLarge)`)

## StudioWeekBoard
- [x] Seven day rows, 8 apart, no card around the week
- [x] Day column 52 wide: short weekday (bold; accent today, tertiary on a free day), "Today" capsule or the date in digits
- [x] Free day: moon.zzz.fill in the rest colour and "Recovery. Tomorrow: <next session>." or "Rest day"
- [x] Sessions as cards side by side, stacked at large text sizes (approximation of `ViewThatFits`: stacked when one session or font scale >= 1.3)
- [x] Tap opens a session
- [x] Long-press lifts a session (compact card, 180 wide, follows the finger); drop on another day moves it
- [x] Refused days dim to 0.4 while a lifted session is over the board; target row gets the fill behind it
- [x] A drop on the same day or a refused day does nothing; selection haptic on target change, success haptic on a move

## StudioSessionSheet
- [x] Sheet with Cancel and Done (Done saves and closes); title in the bar only for non-editor kinds
- [x] Strength: `StudioStrengthEditor` with the setup, whole-plan swaps and rating, header on top
- [x] Endurance: `StudioEnduranceEditor`, header on top
- [x] Mobility: day and length, balance note ("Stand next to a counter or a sturdy chair.", "Recommended by the WHO for people over 65."), "Drills" with name, cue, dose; swipe to delete a drill
- [x] Other kinds: day and length only
- [x] Header: kind photo (`StudioKind.photo`), weekday eyebrow, title, figures (length, exercises, sets without warm-ups, steps when more than one) from `StudioSessionSheetLogic.figures`; details card with day and length and the nutrition line (fork.knife)
- [x] Day picker (every weekday), length stepper 10 to 240 in fives (not for endurance)
- [x] Bottom actions: start (filled, play.fill, "Start guided" for endurance, "Start" for strength with a routine today) with a red trash circle labelled "Remove"; else a "Remove" capsule

## StudioAuditView
- [x] Photo header 300 (first goal's photo), plan name eyebrow, audit title; photo page chrome
- [x] Week picker: chevrons (disabled at the ends), "Week n of N", phase
- [x] Sections with their findings for the week (`StudioAuditLogic` code sets): effort mix, hard sets, load ramp, spacing, coverage
- [x] Effort mix bar (easy in Charge green, harder in Effort orange darkening with effort), the floor marker, "n % easy · aim at least n %"
- [x] Hard sets per region: name (96 wide), target band, bar, count with up to one decimal; "No strength work this week."; footnote on the shaded part; "Aim a to b" as the bar's value
- [x] Load ramp bars, the chosen week full, lighter weeks paler, every third week numbered from one; "Planned load per week"
- [x] Spacing: "n h" per gap, short gaps in Effort orange, the explanation; "At most one hard session this week."
- [x] Coverage per goal: symbol, title, coverage word, meter bar
- [x] "Adjusted for you": findings no section holds
- [x] Finding row: wrench (repaired, accent) or info.circle, the sentence

## StudioAthleteProfileView
- [x] Photo header 280 (goalPhoto_daily) "What your training shows"; photo page chrome
- [x] Story card: up to three sentences with a deep symbol (36) each
- [x] Strength: lifts with a catalogue name, heaviest first; "Gain per week"
- [x] Endurance: easy pace and threshold pace with their notes, cycling power, swim threshold pace, highest and resting pulse
- [x] Recovery per kind with "until your Charge is back to usual"
- [x] Habits: "Days you train most reliably" (top three), "Share of a session you usually do"
- [x] Section = photo (120) with the title and the deep symbol in the corner, values in a card joined to its foot
- [x] Value row: title, value (title3 bold), note, basis line in detailed mode or for a typical value (tertiary)
- [x] Empty state: four symbols, "This fills in as you train" and its line
- [x] Closing note on typical values when not empty

## Not on Android yet, and why
- Kit `studioSymbol` has no mapping for `checklist` and `bell` (menu icons fall back to the default icon); kit group.
- The two iOS animation details and the text size caps listed above.
