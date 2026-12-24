# Studio parity: editor group

iOS files: `StudioStrengthEditor.swift`, `StudioStrengthViews.swift`, `StudioEnduranceEditor.swift`,
`StudioStepSheet.swift`. Android: `ForgeStudioEditor.kt` (strength editor, set row, shared editor pieces),
`ForgeStudioEditorStrength.kt` (prefs card, reason chip, why sheet, swap sheet), `ForgeStudioEditorEndurance.kt`
(endurance editor, step sheet). Core: `CoreStudioEditor.swift`. Shared rules moved out of the iOS views:
`Strand/Screens/StudioEditorLogic.swift` (`StudioStepperRule`, `StudioStrengthEdit`, `StudioSetEdit`, `StudioWhySymbol`,
`StudioStrengthPrefsEdit`, `StudioStepRef`, `StudioEnduranceEdit`, `StudioStepEdit`), symlinked into NoopCore.

Ops: `studio.editor.strength`, `studio.editor.setRow`, `studio.editor.why`, `studio.editor.swapOptions`,
`studio.editor.prefs`, `studio.editor.endurance`, `studio.editor.step`. Each edit op takes the Codable plus an `edit`
(`{"do": ...}`) and answers the edited Codable with the view model.

Legend: [ ] missing, [x] on Android. Checked against the code, not yet photographed side by side.

## StudioStrengthEditor
- [x] Signature: session + onChange, detailed, setup, onSwapWholePlan (exercise, choice as JSON text), onRate, top
- [x] `top` above the exercises, scrolled with them
- [x] One inset-grouped section per exercise, superset toggle as its footer between neighbours
- [x] Exercise row: picture 64 (muscle figure or demo still when in the catalogue, else dumbbell deep tile), number badge (caption rounded bold, white, min 22, strength deep tile radius 11, offset −6/−6)
- [x] Name (body rounded bold, 2 lines), summary "N × reps · reserve · M:SS rest" (core, `StudioStrengthEdit.summary`), reason chip (padding top 2), chevron up/down tertiary
- [x] Tap toggles the set table (one open at a time); accessibility hint "Shows the sets"
- [x] Leading swipe: Swap (strength tint), only with a setup; opens the swap sheet not disliking
- [x] Trailing swipe: Delete
- [x] Context menu (long press): Like it, Don't like it (rates, then opens the swap sheet as dislike with a setup), Move up (not first), Move down (not last); Like/Don't like only with onRate
- [x] Set table: one StudioSetRow per set, swipe to delete a set (iOS onDelete)
- [x] "Add set" (repeats the last set or 8–10 at RIR 2) and "Rest %@" with stepper 15–600 s in 15 s steps, disabled at the bounds
- [x] Superset toggle: "Join as superset" / "Superset with the next", link / link.badge.plus, caption, semibold and strength tint when joined; group rules from `StudioStrengthEdit.toggleSuperset`
- [x] "Add exercise" (plus.circle.fill, callout semibold) opens the exercise library (Android `ForgeExerciseLibrary` in a full-screen dialog); added with 3 × 8–12 at RIR 2, 90 s rest, reason "Your choice"
- [x] Why sheet from the chip
- [x] Swap sheet: swap applies to this session (exercise, variant cleared, reason chosen); whole-plan scope also calls onSwapWholePlan
- [x] Held exercises after a joint report (14 days) read by the core from the same settings key
- [ ] Animation `.snappy` on open: Android uses `animateContentSize` on the section (close, not identical)

## StudioSetRow
- [x] Signature: set + onChange, number, detailed (optional `view` when the caller has it)
- [x] Collapsed row: number (footnote bold, 20 wide), kind (footnote secondary), reps (callout medium), reserve (footnote secondary) when set
- [x] Disclosure: Kind picker (five kinds), Reps from / Reps to (1–50, kept ordered), Reps in reserve (Detailed) or In the tank (0–5)
- [x] Detailed: Of your max (30–100 % in 2.5 % steps, percent text), Tempo text field ("Tempo, e.g. 3-1-1", no capitals, empty clears)

## StudioStrengthPrefsCard
- [x] Signature: prefs + onChange, recommended, detailed
- [x] Header: dumbbell symbol tile 34 in the strength tint, "Your strength sessions", "The coach suggests these. Change anything you like.", "Recommended for you" while it does not match (keeps pins, programme, progression)
- [x] How you like to train: 2-column chips, caption per style
- [x] Session length: segmented, "About %lld minutes"
- [x] Detailed: Supersets chips with caption; Exercises between blocks (stacked chips) with caption
- [x] Extra work for: region chips (chest, back, shoulders, arms, legs, core), toggled, caption
- [x] Detailed: How weights go up (Automatic, Add weight each session, More repetitions then more weight, By hand) as a menu
- [x] Detailed: Run a published programme (None plus the programmes) as a menu, caption "By %@. Its sessions take turns, as published."
- [x] Chips: footnote semibold, min height 44, capsule, accent fill and on-accent text when picked, selected state for accessibility
- [ ] Selection haptic (`sensoryFeedback(.selection)`) and `.snappy` animation: not on Android

## StudioReasonChip
- [x] info.circle + first reason + "+N", caption semibold, strength tint on 12 % capsule
- [x] Accessibility label "Why this exercise", value every reason joined

## StudioWhySheet
- [x] Title "Why this exercise", Done; the exercise name in the section font under the bar
- [x] Every reason with its symbol (`StudioWhySymbol`), the variant (metronome) when set
- [x] Medium detent (bottom sheet, partially expanded)
- [ ] Symbols "link" and "metronome" are not in `studioSymbol` yet (kit); they draw the fallback circle

## StudioSwapSheet
- [x] Title "Swap exercise", Cancel
- [x] With whole-plan scope: "Change it where?" segmented (Only this week, Every week of the plan) and "Never plan this exercise again" switch
- [x] Opened from "Don't like it": never again on, whole plan when possible
- [x] "Same movement": up to six options from `StudioSwap.options` (catalogue title, swap symbol in strength tint)
- [x] "Browse all exercises" opens the exercise library; a pick swaps
- [x] Pick answers exercise, scope (this week unless the whole plan can change) and never again, then closes

## StudioEnduranceEditor
- [x] Signature: session + onChange, detailed, top
- [x] `top` above, then "Session profile" (title3 rounded bold) with "Tap a bar to change it", bars 72 per unit, height of the tallest step
- [x] Tap on a bar opens the step behind it (repeats open the step they repeat; `StudioEnduranceEdit.ref`)
- [x] Accessibility: "Session profile", value "%lld steps, %lld minutes" (from the core)
- [x] Plain steps each in their own section; repeat groups as a section with header "Repeat %lld×" and stepper 1–40
- [x] Step row: deep symbol 40 (kind tint, 55 % for easy steps), title (swim drill name or role), target (Detailed numbers or feeling), length title3 rounded bold
- [x] Swipe deletes a step; a group's last child deleted removes the group
- [x] "Add a step to the set" (2 min very easy recovery)
- [x] "Add step" menu: every role from its template, divider, "Repeat set" (4 × 3 min very hard / 2 min very easy); new steps go before the cool-down
- [x] Minutes measured again after every change (`StudioDuration`, in the core)
- [x] Step sheet on tap

## StudioStepSheet
- [x] Signature: step + onChange, family, detailed, onClose; title is the role, only Done
- [x] Step picker (all roles)
- [x] How long: Time, Distance, Heart rate (Detailed only), Open (segmented); defaults 5 min, 1 km, below 120 bpm for at most 3 min
- [x] Duration stepper 5 s – 4 h (5, 30 or 60 s steps), Distance 50 m – 100 km (50, 100 or 500 m), Until the pulse is below 80–170 in 5, At most 30–600 s in 15, Open: "You end this step yourself."
- [x] Aim: Detailed "Aim by" segmented (Feeling, Zone, Pace for kinds with a pace, Pulse, Power for cycling and rowing); defaults from the current effort
- [x] Zone picker 1–5 ("Zone %lld"), Fastest/Slowest pace (/km, kept 5 s apart), From/To pulse (kept 2 apart), From/To power in W (kept 5 apart)
- [x] Feeling: the seven feelings as an inline list, the chosen one ticked
- [ ] Large detent: Android's bottom sheet can be dragged to full height, no fixed medium/large stops
