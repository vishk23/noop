---
whatsnew:
  title: "Training, planned for you"   # TODO(owner): confirm the title; the repo draft v13.1.0.md uses this one
  date: "December 2026"
  items:
    - "**A Training tab for doing.** One button starts a session, your strength, walking and running plans sit side by side, and the week shows what is planned and what is done."
    - "**A new journal.** Every habit once, in your language, with amount and time. Yesterday comes up in the morning, and the journal shows what went together with your days."
    - "**ECG on Android, and an Apple Watch app.** A WHOOP MG records an ECG on Android too. NOOP now has its own app on the Apple Watch."   # TODO(owner): confirm the watch app ships in 13.1.0 (see Known limits)
    - "**Every night read again.** After the update NOOP calculates your history once more. A sofa evening your strap scored awake no longer counts as sleep."
  # TODO(owner): title_locales (de, es, fr, pt-PT, zh, pl, ru, it) and the nine-language items are not drafted here.
---
# NOOP Forge 13.1.0

DRAFT of 2026-12-08, built from `git log v13.0.0-dx..origin/main` (329 commits, tip `e808f5b1`), the existing
`docs/fork/releases/v13.1.0.md` (which stops at the journal work of 2026-12-07) and `docs/fork/STATE.md`.
Delete this paragraph before release.
TODO(owner): the 13.1.0 notes already exist in `docs/fork/releases/v13.1.0.md`. This file is a fuller
replacement draft; I did not touch the original. Decide which one wins.

Training on one plan, a new journal, ECG on Android and an Apple Watch app, on top of 13.0.0. NOOP Forge is an
independent fork of NOOP by ryanbr, not the official app. Bundle identifiers, the App Group and the store
path are unchanged, so an installed app keeps its data, Health permissions and update path.

**One full recalculation after the update.** This release carries the analysis recipe AI-40. Every day with
raw strap data is scored again and every derived table is rebuilt from the stored inputs, once. Keep NOOP
open; if it is closed, it continues where it stopped. Raw data and anything you entered or imported stay as
they are, and a night you corrected or deleted stays as you left it. Details are under "The recalculation
(AI-40)" below.

## Today

- **One look for every tile.** Today's tiles share one design: a head with the tile's symbol, glowing rings,
  bars and a week strip. Goals are small rings with a quiet state chip, today's goals one bar, and open
  questions one row each with Yes and No.
- **Momentum is a stack of cards.** The first message is shown whole with a check mark, the next ones peek
  out under it, and a swipe hides one. A card says once that a swipe hides it. While Momentum is on Today, the
  card under the rings leaves its message to Momentum, so a message has one place.
- **A gear opens the You page** instead of the profile picture, and the plus opens "Add entry" at once.
- **Your day.** A card from last night's onset to now: the sleep band, the peak, a dashed resting line and
  a stress line that opens Stress.
- **A charging strap** shows its ring at the top with a pulsing bolt and the level; the device list shows the
  bolt beside the percent. iPhone and Android.
- **One age.** AgeLess heads Today. A saved fitness age or body age tile becomes the AgeLess card; both stay
  in the Lab.
- **Today's steps** no longer show yesterday's count as today's.
- **The 2x2 widget on Android** no longer carries a Charge from before a baseline reset through a day without
  data (#94).
- **Android:** every tile and timeline entry opens its page; the heart rate tile opens the whole day.
- TODO(owner): Today and Yesterday gaps on Android are still open (package 4). Confirm what to promise.

## Journal

The journal records entries now, not questions. Thanks to He1sss for the idea behind it.

- **Every habit once.** Caffeine, alcohol, supplements, medication, sauna, screens in bed and the rest each
  exist once, with a category and a name in the app's language. Questions from a WHOOP export are sorted onto
  them, so magnesium asked three ways is one entry. What fits nothing yet waits under "Tidy up".
- **Amount, time and duration.** Caffeine in mg with the time, drinks, minutes in the sauna, several times a day.
- **Fewer taps.** The day check (mood, tension, energy) comes first. Entries that come from your data or are
  like yesterday are marked as such and count only once you confirm them. "Confirm all" and "Rest: no" finish a
  normal day in two taps. Days up to three back can be filled in.
- **In the morning.** On the first opening after waking, one sheet comes up over Today with the night's span, a
  rating of how you slept, and the journal's questions. It can be switched off next to the reminder.
- **Sets.** "Morning" with creatine, magnesium and vitamin D logs all of them with one tap.
- **Your own entries** with a name, category, unit and when to ask; with the coach on, one sentence fills it in.
  Only question texts are sent to the coach, never your answers.
- **From your data.** The food log, workouts, naps, Apple Health and Health Connect fill entries such as
  caffeine, alcohol, meals and late eating. Your own answer always wins.
- **What went together.** What helps and what holds you back for Charge, HRV, resting heart rate, Rest and deep
  sleep, and what lifts or weighs on mood, energy and tension. Each line says whether it is clear, a first
  tendency or still collecting. On Sundays a short look at the week.
- **An evening reminder** on days without an entry. Off by default. On iPhone the notification carries the
  five mood faces; on Android a tap opens the journal.
- **Android** has the same journal, from the shared core. The journal opens on what is still open today.
- **The Apple Watch** lists today's journal page and writes its answers into the same journal.

Older answers stay as they were. The old catalogue, the caffeine log, dose entries and mood are moved into the
new journal once, and the originals are kept.

## Trends

- **"What changed"** is worked out once, in the core, so iPhone and Android say the same.
- **Compare** no longer joins points across gaps, counts the days both measures share and offers a day shift.
  Every measure says how much data stands behind it. What works says days with and without.
- **A wear calendar** shows on which days the strap was worn.
- **The trends report** fits the phone's screen (from @andremiliano).
- **Explore** widens an empty two-week range step by step instead of jumping to all time (from @matthiasthomas).
- **Sleep efficiency** is a percentage in every list and chart instead of 0 or 1 (from @matthiasthomas).
- TODO(owner): Trends summary on Android is "through the core (JNI)" and still open in package 4; confirm it landed.

## Goals

- **Strength goals** by a main lift's estimated maximum, and "Aim higher" opens on the goal ladder's next rung.
- **Weights, goals and strength goals follow kg or lb** everywhere.
- **Android:** the goal period page and the "How was yesterday?" check sheet follow the iPhone.
- TODO(owner): Goals series tiles and week columns on Android are open (package 4). Confirm before promising.

## Training

- **The tab is for acting, its pages are for understanding.** One button starts a session. Strength, walking
  and running plans sit next to each other with today's session first, and one "New plan" opens the right
  assistant. Training load, strength development and fitness are drawn plainly, with your own usual as the
  comparison.
- **One plan.** The strength plan, the walking and running ladders and the coach's proposals live in one week,
  so Today, the diet plan and the coach read the same days.
- **Plans that know the goal.** The builder asks for the goal and its urgency, presets your experience from the
  log, shows weekly sets per muscle group and names heavy leg days too close to a key run. A block ends with a
  report and the choice to carry on, adjust or change the goal. Twelve plan templates.
- **Running.** Your running times from your own best run or measured fitness, pace zones, a plan towards a race,
  and pace or heart-rate targets per phase. Guided phases, the pacer and distance splits are on Android too.
- **Safety first.** Joints that hurt, body parts to spare, a lighter week after a break and warning signs are
  asked about and respected by every planner.
- **Your fitness.** A fitness test with the strap, a six-minute walk, a chair stand and push-ups, each against
  your own last time. Progress per lift and per sport, with favourites. One VO2max everywhere.
- **What works for you.** Caffeine, short nights or late training against your own sessions. It says nothing
  before 20 sessions, and "clear" only when it holds for weeks.
- **Simple and Detailed.** Simple shows what to do and why; Detailed adds the method and the long view.
- **Walks count fairly.** A walk adds to training load only for the minutes at a moderate heart rate or more.
- **The Updates inbox** lists only detected activities that still wait for an answer, each with an X for "not
  training".
- **Workouts you imported** can be deleted from NOOP; they stay in the health store and do not come back.
- **Short workouts** show their Effort from five minutes of heart rate instead of ten.
- **Swap and superset** in Android's logger, as on the iPhone.

## Sleep

- **The night against its need,** in words, on top of Sleep, with a sleep debt page and a steady bedtime card.
- **A night timeline in lanes.** The night's pulse from blue to red with its lowest beat marked, and the four
  stage lanes at the same time marks. The week as seven bars against your need.
- **Evening on the sofa** counted as sleep or joined to the night. When the strap itself scored the evening
  awake and the night after it asleep, the evening is dropped (#60).
- **A night without stage times** is no longer written to the health store as one block of sleep.
- **An edited night** on Android is scored again by the shared core, and undo keeps a corrected night (#67).
- **Android:** the Sleep head, lanes, "your day" and the morning sheet follow the iPhone.

## Apple Watch

TODO(owner): confirm the watch app is part of the 13.1.0 build. STATE.md says the owner's device build has no
watch app until Xcode has a signed-in account for the watch profiles.

- **Today page** with detail pages, complications and a Smart Stack widget.
- **Quick logging and voice entries,** read offline on the watch, and a Breathe session.
- **Training on the watch** on its own: cardio with route, strength with a reworked logger, records and
  progress, voice cues. An Apple-style workout picker with every sport and an editable list. Indoor and outdoor
  are separate sports. The heart beats at the measured pulse.
- **Complications** for shortcuts and heart rate, tap links and Control Center buttons.
- **Settings on the iPhone** for the Apple Watch.
- **Watch screens** in ten languages. TODO(owner): the commit says ten, other places say nine. Check.

## Android

- **The screens iOS had and Android lacked** are in, with coloured icons and the seven chart colour styles.
  Nobody is left on the old screens.
- **ECG:** see below.
- **Health Connect** can be disconnected on its own card, and an import counts only what is new or changed.
- **The You page** shows the strap ring with its runtime left.
- **Tabs open on what they showed last,** Back returns to the page before, and the country picker offers every
  common country (from @rome6).
- **Foods and sports** are named in the app's language; the Test Centre speaks the reader's language.
- **Reporting a problem** keeps your text when you go back or the phone changes to dark. A log that did not
  arrive is named.
- **A crash Android ended on its own** now opens the crash screen at the next start (#81).
- **The cache** is trimmed once it passes 1 GB, and the log names what was removed (#91).
  TODO(owner): the cause of the 46.6 GB cache is not found; say so, or leave this out.
- **Battery:** a pass no longer recalculates every recent day because of a small change; only days with new
  data are calculated again.
- **Back-and-forth between Android and iPhone** is checked with a side-by-side photo tool. TODO(owner): drop
  this line, it is not a user-facing change.
- TODO(owner): the Android photo round (C2) is open. Say whether 13.1.0 ships Android at this state.

## ECG

- **Android records an ECG** from a WHOOP MG, with the same flow as the iPhone, from the shared core.
- **Both apps** compare two readings, mark beats, share a reading and show how to hold the clasp.
- **ECG is on by default** on an MG. A reading still needs a confirmed MG, the intended-use notice and your own
  start. The pages say Beta.

The reading has been checked on the iPhone with a WHOOP MG. The Android recording has not been tried on a real
strap yet; please report how it goes. It is not a medical device.

## WHOOP 4.0

- **Skin temperature** is read from the right place in the record (from @magnetarQ, #82). A night offloaded
  before this change shows no skin temperature on the 4.0 until it is offloaded again.
- **The strap's own sleep state** is decoded from a 4.0, so the Deep Timeline has a source on a 4.0 (@magnetarQ, #83).
- **Corrected names for 4.0 record fields** (@magnetarQ, #86). No behaviour changes.
- **No broken gravity rows** from a 4.0.
- **Blood oxygen on a 4.0** is a Lab switch, captioned "unconfirmed", and never feeds a score or a health store.
- **Breathing waveform:** a field that was never a breathing signal no longer steers 4.0 sleep staging.

## Health and Health Connect

- **A switch for each kind** written to Apple Health and Health Connect: sleep, heart rate, vitals, workouts,
  weight and steps. Everything written before stays on.
- **Steps are new and start off.** A 5/MG counts steps and you can have them written. Swims, rides and rows are
  left out. The phone's own count is usually closer, so leave it off if you carry your phone.
- **Connecting Apple Health** is offered during setup, and NOOP says it is connected only after you decided.
- **Single heartbeats reach Apple Health every night.** One night whose beats ran backwards in time used to stop
  every night after it. Nights since 1 November are filled in, a few with each sync.
- **Nights from a WHOOP export** stay out of the health store; copies already written are removed with the next
  sync (#88, thanks @elvista).
- **A busy database no longer fails a sync** (#88). Pulling down to refresh no longer calls Apple Health
  unreachable when the page was only redrawn.
- **AgeLess** counts Health Connect workouts in its zone minutes, and a workout the strap missed counts with the
  heart rate Apple Health or Health Connect kept (from @rome6, #90).
- TODO(owner): Writing steps has not been tried on a real phone yet. Keep this sentence.

## Import and backup

- **A backup from a sibling app** reads weights in their own unit, multiplies a food entry's nutrients by its
  servings and skips a row of another shape instead of failing while the store opens.
- **Importing a Hevy routine** with a set without a target no longer fails the whole sync.
- **Deleting an import's data** also deletes the marks of its removed workouts.
- **Imported rows already read wrong** (decimal comma, kJ energy, day-first dates) stay wrong until the file is
  imported again. See Known limits.

## Nutrition

- **Day and History.** Day opens first: what is eaten and left, favourites and the meals; every meal has its own
  plus. History holds the last seven days, the nutrients, the diet plan and the badges.
- **Today's energy balance** counts digestion once; every deficit read about a tenth of the intake too large.
- **Food search online** falls back to the Open Food Facts search index when the first answer fails (from @rome6).

## Languages

- **Score names.** The three scores now carry WHOOP's names (Recovery, Strain, Sleep) in every language, and
  Settings > Language has "Score names in my language", which names them in German for now (Erholung, Belastung,
  Schlaf). It covers the app, widgets, watch and the coach (refs #93).
  TODO(owner): 13.0.0 shipped Charge, Effort and Rest. Confirm that 13.1.0 changes the default names, and say so
  plainly in the first paragraph if so.
- **Journal names** and the Forge journal head in the nine app languages; plural fixes; hand-corrected German.
- **German Android widgets** name the scores correctly (#65).

## Other fixes

- **Last workout** and the workout sheet showed raw sport names or English headings (#62, #66).
- **The home-screen widgets** show the same Charge, Rest and Effort as Today, never a mix of two days.
- **The Test Centre** report says at once that it is being prepared, and the strap log shows its progress, can be
  stopped and says why it failed. It no longer counts every row first.
- **Reporting while sending is off:** the Project pages say so and turn sending on right there.
- **5/MG live heart rate:** while a live screen waits in silence, NOOP asks the strap for live heart rate again.
  Not yet confirmed on a strap.
- **Smoother on iPhone.** The stress check-in saved its state every second and redrew every tab; now at most
  once a minute.
- **The iPhone app bundle** is called NOOP Forge again, not NOOP Staging.
- **Max heart rate.** A corrected value can reach the last 21 days.
- **Core fixes of the December search:** about forty fixes in import, store and analytics, including big
  numbers that lost digits over the Android bridge. TODO(owner): list the ones a wearer would notice, or leave it
  at this line.

## The recalculation (AI-40)

What it does on the first launch after the update:

- Every day with raw strap data is scored again, and every derived table is rebuilt from the stored inputs:
  daily scores, AgeLess weeks, weekly scores, stress, rhythm days, workout heart rate, cardio load and energy
  history, and last of all the journal's "what went together" table.
- Raw samples are never erased. Anything you entered or imported stays, and a night you corrected keeps its bed
  and wake times; only its stages are worked out again. A night you deleted stays deleted.
- If NOOP is closed part way, it resumes at the step it was in. The new numbers appear when it has finished.

How long: TODO(owner): there is no measured duration for AI-40 in the repository. 13.0.0's notes give none
either. Please state a figure measured on a real store (the 2026-11-28 store?), by history length.

Why, in plain words. AI-40 is one recipe for everything below, so there is a single rebuild instead of
several. Each line is an "Analysis migration required: yes" change since 13.0.0:

- **Sleep:** an evening the strap itself scored awake is not kept as sleep (#60); an edited night is staged
  again; a sleep that began between 6 and 8 stays the open day until its fallback midnight has passed; a night's
  time in bed is clipped consistently.
- **WHOOP 4.0:** skin temperature is read from the correct field; a field that is not a breathing signal no
  longer steers sleep staging; the 4.0 blood oxygen candidate is scored when its Lab switch is on.
- **Training load:** a walk counts only its moderate minutes; a walk without a trace gets no load below that
  edge.
- **Workouts:** a confirmed activity suggestion gets its Effort from the band; a workout's Effort asks for five
  minutes of heart rate; a reading at a workout's end counts in its last minute; a strength session's load goes
  to the day it started on, with the clock offset in force then.
- **Steps:** swims, rides and rows leave out their time; the phone's steps and VO2max that AgeLess reads come
  from Apple Health and Health Connect alike.
- **AgeLess:** zone minutes include Health Connect workouts and imported heart rate; the weeks are rebuilt.
- **Days:** the day before a day scored again keeps its detected workouts in its count and Effort; the day scan
  no longer hands a stale cycle to the day before.
- **Journal:** answers are read per entry, sick and travel days are found by entry, caffeine dose counts in mg,
  and the stored "what went together" table is filled over the whole journal.

Analysis migration required: yes (AI-40). No further bump before 13.1.0 ships. Everything else in these notes:
no.

## Thanks

TODO(owner): confirm each handle; the owner's own handle is left out on purpose.

- **@rome6** for pull requests #74 to #79 and #90 (steps, Effort of a confirmed suggestion, food search, Back,
  country picker, tab contents, AgeLess with Health Connect) and the earlier #56. PR #92 was merged with their
  own commit. TODO(owner): what PR #92 changes is not named in the commit log; add one line.
- **@magnetarQ** for the WHOOP 4.0 skin temperature, sleep state and schema names (#82, #83, #86).
  TODO(owner): magnetarQ is not in ATTRIBUTION.md, the contributor list or the Acknowledgements; per
  AGENT_RULES it must be added in the same change.
- **@matthiasthomas** (ryanbr/noop #2920, #2939, #2940), **@andremiliano** (#2925) and **@newideas99** (#2946)
  for pull requests to ryanbr/noop that the fork adopted.
- **@CreasyBear** for the ideas behind the ECG strip: beats marked, the time between beats and comparing two
  readings (CreasyBear/goose).
- **@pilleuspulcher-blip** for deleting an imported workout (#73), short workouts (#80) and the widget scores.
- **@elvista** (#88), **@Meriquium** (#81) and **He1sss** (the journal idea; TODO(owner): handle or name only?)
  for reports and ideas.
- Everyone who filed the reports behind these fixes (#60 to #94). TODO(owner): reporters of #60, #61, #63, #65,
  #66, #67, #68, #71, #91, #93 and #94 are not named in the log; run `Tools/release-contributors.sh` for handles.

## Known limits

From the open decisions in `docs/fork/STATE.md` that a wearer can notice:

- **Imported rows that already read wrong** (decimal comma, kJ energy, day-first dates) stay wrong until you
  import the file again. There is no repair.
- **A rep or rest range** in a program sheet is stored as its lower bound.
- **The strength volume summary** counts a dumbbell's weight once, because a set does not record how many
  implements were used.
- **Importing a lift program again** clears secondary muscles you set by hand.
- **After an Android restore,** every history acknowledgement waits until the app restarts, as on iPhone.
- **Diet plans already on the new energy model** are not repaired by the burn model fix, and a typed average
  heart rate that an earlier rescore overwrote is lost.
- **The week starts on Monday** in the strength and cardio week summaries, muscle stimulus and the training
  history, while the plan, the weekly tonnes and the activity grid follow your week-start setting.
- **Not tried on real hardware:** Android ECG, 5/MG live heart rate re-send, writing steps to a phone, and the
  Android build on a real device. The owner has no Android device; testers confirm.
- TODO(owner): Momentum messages in the inbox when the Momentum tile is not on Today is an open question; say
  how it behaves in 13.1.0.
- TODO(owner): the ten You page pictures are still to be delivered; the Android photo round and package 4 are
  open. State what Android lacks at release.
- TODO(owner): app-target Swift was compiled locally only (newer Xcode than the workflows pin); not a user
  limit, but keep it out of these notes unless you want it there.
