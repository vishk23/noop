# Studio parity: builder group

iOS files: `StudioBuilderView.swift`, `StudioStrategyGrid.swift` (StudioStrategyHero, StudioStrategyGrid),
`StudioForecastChart.swift`, `StudioGoalStackView.swift` (StudioGoalStackView, StudioConflictSheet),
`StudioGoalDetailSheet.swift`, `StudioMotiveCard.swift`, `StudioWeekCard.swift`, `StudioFixedSessionsSheet.swift`,
`StudioEatingCard.swift`. Android: `ForgeStudioBuilder.kt` (StudioBuilderView, the cards, the footer),
`ForgeStudioBuilderParts.kt` (motive, week, fixed sessions, eating, strategy hero and grid, forecast chart, the shared
row pieces), `ForgeStudioGoals.kt` (goal stack, conflict sheet, goal details). Core: `CoreStudioBuilder.swift`,
`CoreStudioGoals.swift`.

Shared rules moved out of the iOS views into `Strand/Screens/StudioBuilderLogic.swift` (symlinked into NoopCore
`Shared/`): `StudioBuilderState` (card order, canAdvance, go, adjust, request, solve/review/finish, on-open seeding,
coach tags, AgeLess start, system, sport goal days, quick path, option lists), `StudioGoalStackLogic`,
`StudioGoalDetailLogic`, `StudioMotiveLogic`, `StudioWeekCardLogic`, `StudioFixedSessionsLogic`,
`StudioStrategyLogic`, `StudioForecastChartModel`. The iOS views keep only layout and call these.

Ops: `studio.builder.open` {system?, quick, fromAgeLess, weekStartsOn, dietPlan, equipmentProfiles, painReports}
answers the page with its `id`; then with `id`: `.page`, `.set` {set: {field: value}}, `.next` / `.back`
{busy? | busyRefused?}, `.solve`, `.pick` {strategy}, `.adjust`, `.finish` {activate}, `.close`.
`studio.goals.tap` {tile} (answers `openDetails` when a goal's details open), `.move` {from, to}, `.remove` {goalId},
`.detail` {goalId}, `.edit` {sheet, change}, `.save` {sheet}. The core keeps one `StudioBuilderState` per open builder.

Legend: [ ] missing, [x] on Android. Checked against the code, not yet photographed side by side, not compiled by this
group (the lead builds Android and iOS).

## StudioBuilderView
- [x] Signature `StudioBuilderView(onFinished, onClose, system, quick, fromAgeLess)`; the caller hosts it full screen
- [x] Bar: Cancel (leading); Save draft (trailing, semibold) on the review, off while saving
- [x] Progress line in the training accent, "Step %lld of %lld" for accessibility
- [x] Title (title, rounded bold) when `showsTitle`; titles from `StudioBuilderState.title`
- [x] Each card scrolls from its top; slide in from the trailing edge with fade
- [x] On open: system, quick, fromAgeLess, week start, experience, coach motivation tags, today (`StudioBuilderState.open`)
- [x] hasEatingPlan from the stored eating plan, hasWeight from the latest weight
- [x] Goals card: intro text, goal stack, strength offer, balance offer, quick time and place on the quick path
- [x] Strength offer (S23): dumbbell tile, title, line, "Yes, add them" / "No, endurance only", no default, selected state
- [x] Balance offer (65+): figure.stand tile, title, line, WHO line tertiary, "Yes, add balance" / "Not now"
- [x] Quick time: "How much time do you have?", days segmented (2–5), minutes segmented (30/45/60), "Where do you train?" Gym/Home/Outside
- [x] Why card: StudioMotiveCard
- [x] Week card: StudioWeekCard, fixed sessions sheet
- [x] Body card: "Where you train" three place tiles (picture and word, chosen filled accent, selection haptic)
- [x] Experience segmented New / Some years / Many years; below-system caption
- [x] "Your running now" card when a running goal has no runs: longest recent run (Not sure, minutes), usual week (None yet, hours and minutes)
- [x] "Cycling power" card when the plan rides: "Your power (CP or FTP)" (Not sure, 100–400 W by 10)
- [x] "Your swimming" card when the plan swims: pool length 25 m / 50 m segmented, 400 m and 200 m times (Not sure, m:ss)
- [x] "Spare these" toggles per body part
- [x] StudioStrengthPrefsCard when the plan trains strength (prefs, recommended, detailed)
- [x] "Health and food": safety line (heart tile, charge) and food line (fork.knife, food) in one group, read only
- [x] StudioEatingCard when no eating plan exists
- [x] "Detailed sessions" toggle with its line
- [x] Strategy card: solving (spinner, "Weighing your goals against your week…"), empty (stop or "No plan fits yet")
- [x] StrategyHero of the chosen way, "Compare three ways" disclosure (chevron turns), StrategyGrid, AgeLess footnote
- [x] Conflict sentences (arrow.left.arrow.right), forecast card "How fresh you are likely to be"
- [x] Picking a way runs the forecast again (core `pick`)
- [x] Review card: plan hero (300, top inset 72, week time), quick reveal line, season band, Adjust
- [x] "Your first week" week board (nothing moves), "Adjusted for you" card, "Check the whole plan" opens the audit
- [x] Footer: Back circle (not on goals), Next (accent when it can advance, fill otherwise), Start plan with spinner while saving
- [x] Next solves before the strategy card and solves and reviews on the quick path (`StudioBuilderState.go`)
- [x] Calendar busy times read before Next while the week uses the calendar; refused access turns the calendar off (`calendarRead(nil)`)
- [x] Start / Save draft: `finishedPlan` (template origin for a system, reasons), activate or save, then onFinished
- [x] A sport goal taken off the stack takes its played days with it
- [x] Light impact haptic on a card change (on Next and Back)

## StudioStrategyHero / StudioStrategyGrid
- [x] Hero: leading goal's photo, title (`heroTitle`), per week and sessions figures, reason, each goal's coverage bar and word
- [x] Grid: goal column, three way columns, chosen column raised, check circle header, coverage bar and word per cell
- [x] AgeLess row when there is a gain, "AgeLess" label, cell labels for accessibility
- [x] "Per week" row: hours, "%lld sessions", what the way gives up
- [x] Tapping a column picks the way

## StudioForecastChart
- [x] Points, trend (7-day centred mean), drawn past and planned days, zone marks and names, event word, summary from `StudioForecastChartModel`
- [x] Recovery valleys shaded, usual line, trend area, past line, faint planned line, trend line, event rule with flag, today dot, month axis
- [x] Accessibility: "Form curve" and the summary
- [x] Swift Charts plottable labels ("Form", "Part", "Usual") are not shown on iOS: listed in studio-parity-exceptions.json

## StudioGoalStackView / StudioConflictSheet
- [x] Picture tiles two a row (one at large text), photo, gradient, symbol, title; rank badge with "+" when repeated, tint border
- [x] Disabled at six goals; "Rank %lld", "Adds this goal" / "Removes this goal"
- [x] Tap: toggles, or adds and opens the details (`StudioGoalStackLogic.tap`)
- [x] "Your goals, most important first", drag line; rows: delete, rank, symbol, title, detail line, "Leads", Details
- [x] Drag to reorder (handle or long press), move up/down and delete as accessibility actions
- [x] First conflict sentence with "Why"; the conflict sheet with the sentence and the reason

## StudioGoalDetailSheet
- [x] Cancel / Done; Done saves goal, played days, minutes, matches on played days
- [x] Race: distance, sport, race day (not in the past), importance, target time toggle with hours and minutes, footer
- [x] Endurance: sport as an inline list
- [x] Strength: main lifts as toggles, at most three, header and footer
- [x] Muscle: regions as toggles
- [x] Weight loss: the app's one target weight in the wearer's unit, set or change it (Android long-term goal setup), footer
- [x] Sport: sport menu, day chips, minutes each time stepper, footer by days; matches among played days; season dates toggle and two dates
- [x] Health, mobility, maintain: "Nothing to set..."

## StudioMotiveCard
- [x] "Pick up to three, or write your own.", six groups of chips (accent when picked, disabled at three)
- [x] "In my own words" opens a text field with its prompt, clipped to the maximum

## StudioWeekCard
- [x] "Time you have" with the week's total
- [x] Seven day rows from the week's first day: name, minutes off the presets, presets (Rest day, 30, 45, 60, 90)
- [x] Start time (time picker) and "Two sessions" on days with time
- [x] "Use my calendar" with its line; fixed sessions row (tile, title, list or prompt, chevron)

## StudioFixedSessionsSheet
- [x] "In your week": sessions with tile, title, weekday and minutes; sport goal days cannot be deleted here
- [x] "Add a fixed session": name, kind, day, minutes stepper (15–240 by 15), hard work, "Add to my week" (needs a name), footer
- [x] Done

## StudioEatingCard
- [x] "And your eating?", four goals two a row with tile and check, "Not now", the suggestion one tap away, footers
