# Studio parity: session group

iOS files: `StudioGuidedSessionView.swift`, `StudioCompletionView.swift`, `StudioOfferCard.swift`,
`StudioYourWeekCard.swift`, `StudioRemindersSheet.swift`, `StudioReminderScheduler.swift`, `StudioAddDoseSheet.swift`.
Android: `ui/forge/studio/ForgeStudioSession*.kt`, `StudioReminderScheduler.kt`; core `CoreStudioSession.swift`
(`studio.session.*`); shared rules `Strand/Screens/StudioSessionLogic.swift` (symlinked into NoopCore).

Legend: [ ] missing, [x] on Android. Built against the core with `swift build`; the Kotlin is not yet compiled by
this group (the lead builds Gradle).

## StudioGuidedSessionView (`ForgeStudioSessionGuided.kt`)
- [x] Model logic shared: `StudioGuidedRun` (player, start and end wall clock, bar of step, finish), iOS model wraps it
- [x] Script: session, profile (`plan.setup.effectiveProfile`), plan id, week; `records: false` for a demo
- [x] One-second tick with the strap pulse (`studio.session.guidedTick`), Skip (`guidedSkip`), Pause/Resume (`guidedPause`)
- [x] Photo header 190 high fading into the dark stage, eyebrow "Step n of m", session title
- [x] Header: End (xmark, label "End") and Speak/Mute cues (speaker symbols, labels) in dark circles 44
- [x] Step title on the tinted tile (radius 18), big figure 88 in a 248 ring, scaled down for a long figure
- [x] Ring fills by the timed step's share (`StudioGuidedRun.progress`), animated linear 1 s, none with reduced motion
- [x] Aim line, pulse row (heart in food colour, bpm or "–", band gauge with 20 bpm either side, max 160 wide)
- [x] "Next: …" while a next step exists that is not the closing marker
- [x] Step profile 56 high with the current bar lit (endurance only)
- [x] Controls: Pause/Resume in Training's orange, Skip as a white outline capsule, both 56 high; hidden when finished
- [x] Haptic on each step change by the new step's haptic (Vibrator: long, double, triple, tap)
- [x] Spoken cues through TextToSpeech, headphones only unless the workout speaker setting allows; no cut-off
- [x] Screen kept awake and navigation bar hidden while running; awake released on the completion screen
- [x] Combined accessibility description of the current step
- [x] Finished: completion screen on the dark stage with padding 24; recap read once over (`guidedRecap`)
- [x] Save and Not now record through the core (`guidedFinish` → `StudioController.recordGuided`), then onFinish
- [x] End and Back without recording (`guidedEnd`)

## StudioCompletionView, StudioEffortPicker (`ForgeStudioSessionCompletion.kt`)
- [x] Hero: photo header 240 with session title, "Well done.", duration figure with "studio.hero.length"; scale and fade in
- [x] Minutes: recap's timed minutes, else the session's own (`StudioCompletionLogic.minutes`)
- [x] Facts line "n of m steps · p % in your pulse range", each half when known
- [x] Best set line, "Your first session in this plan."
- [x] Goal lines "n of m sessions for … this week" with the growing progress capsule (8 high)
- [x] "Next: weekday, title" with arrow symbol
- [x] Effort picker (when asked): title, two rows of five circles 44, Easy / All out, labels "Effort n of 10", reselect clears
- [x] "How did it feel?": five feelings in an adaptive grid (min 96), reselect clears, selection haptic
- [x] "Tell me more": exercises (strength) with Like it / Don't like it, Length (Too short / Too long), "Something hurt?" parts grid and the spare note
- [x] Save session (prominent, 52) with answers; Not now
- [x] Success haptic on appear

## StudioLoggedCompletionGate (`ForgeStudioSessionGuided.kt`)
- [x] Load, find the session of a routine of the followed plan (`StudioCompletionLogic.session(ofRoutines:)`), recap
- [x] Records empty answers at once (planned row done); Save records the answers; Not now closes
- [x] Best set from the stored workout (`StudioCompletionLogic.bestSet`), in the wearer's unit
- [x] "See the workout" switches to the summary; no match shows the summary; spinner while loading

## StudioOfferCard (`ForgeStudioSessionCards.kt`)
- [x] Symbol in Training's orange and title, the because line (core `studio.session.offerCard`)
- [x] Before (faded) over after session cards with the arrow, only when both exist and differ
- [x] Take it (prominent) and Keep my plan; success haptic per offer

## StudioYourWeekCard, StudioWeekRing (`ForgeStudioSessionCards.kt`)
- [x] Heading "Your week", good / kind sentence, ring on the right (stacked at large text)
- [x] Review line, motive, pace line (held or faster, numbers from the core)
- [x] Weekly question: three chips (Too much, About right, Too little), stacked at large text, effect line
- [x] Next week line with the family symbol and tint, with the phase when known
- [x] Buttons: answer's offer (Take it / Keep my plan), smaller week, or Got it; side by side or stacked
- [x] Ring: charge track, glowing drawn share, checkmark when good, "n of m", drawn in once

## StudioRemindersSheet (`ForgeStudioSessionReminders.kt`)
- [x] Switch "Remind me before planned sessions" with the Android 13 permission; denied note with bell.slash
- [x] Note line; a time per training weekday of the current week (`StudioRemindersLogic.weekdays`, `prefill`)
- [x] "Where" segmented place picker, the if-then sentence for the first weekday, the if-then note
- [x] Done saves the intention when changed (`StudioRemindersLogic.saving`) and plans the notes again
- [ ] The denied note's catalogue text names the iPhone settings (kept for parity; needs an Android wording key)

## StudioReminderScheduler (`StudioReminderScheduler.kt`)
- [x] Off by default, device setting `studio.reminders`; on only with notifications allowed
- [x] Notes of the coming seven days from the core (`StudioReminders.plan` via `studio.session.reminderNotes`)
- [x] Title "Today at time: session", body with minutes or title and place; device clock format
- [x] Delivered through WorkManager, all replaced on each plan; `replanIfChanged` after a plan change
- [ ] Called on app launch and foreground: the entry group's hook (`StudioReminderScheduler.replan(context)`)

## StudioAddDoseSheet file
- [x] ForgeAgeLessPlanButton beside the three training levers on the AgeLess page (`ForgeAgeLess.kt`): "Into my plan" with a followed plan, else "Plan it in the Studio" opening the builder from AgeLess
- [x] StudioAddDoseSheet: sentence per lever, "Next week" with session cards, "Add to my plan", "No free day for it this week.", spinner, Cancel
- [x] StudioAgeLessAnswersSheet: minutes stepper 0 to 900 by 15, out-of-breath segmented, privacy line, Cancel and Save
- [x] StudioWeightCard: plan line or "Set a target weight" (opens the long-term goal setup), forecast lines, benefits, strength line
