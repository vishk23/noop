# Training Studio on Android: parity inventory

Owner order 2026-12-11: "den Android-Teil 1:1 nachbauen ... es darf halt kein Code fehlen". Every iOS file under
`StrandiOS/Forge/Studio/` and every Studio entry outside it is listed here with what it shows and does, and the
Android file that carries it. A row counts as done only when every listed part is on Android.
`Tools/check_studio_parity.py` checks the mechanical half: every iOS Studio view has a mapped Android composable, and
every catalogue text an iOS Studio file shows is read by an Android Studio file.

## How Android is built

**Logic and words live in the shared core; Kotlin draws.** Nothing an iOS Studio file computes is written again in
Kotlin.

- **The controller is shared.** `Strand/Data/StudioController.swift` (symlinked into NoopCore `Shared/`) is the one
  `StudioController` both platforms run. iOS gives it `Repository` (`StudioRepository+Repository.swift`); Android
  gives it `CoreStudio.Host` (NoopCoreJNI `CoreStudio.swift`), and the core keeps one controller per process.
- **The texts are shared.** The `Studio*Text` enums are in `Strand/Screens/StudioTexts.swift` (shared). Colours they
  name are `StudioTint` tokens (`sport:<key>`, `charge`, `rest`, `trainingAccent`, `food`); Kotlin maps a token to the
  Forge colour (`studioTint(token)` in `ForgeStudioKit.kt`).
- **One op per iOS view.** Each iOS view gets a core op `studio.<group>.<view>` in its group's file
  (`CoreStudio<Group>.swift`) that returns a JSON view model: every text, number, flag and tint token the iOS view
  shows, computed by calling the same shared functions the iOS view calls on the same models. Actions are ops too
  (`studio.<group>.<action>`). A plan or session travels as the shared Codable (`CoreStudio.encode`/`decode`), so
  Kotlin hands back exactly the object it got, edited only through ops.
- **Literal texts** an iOS view writes inline (`Text("Next")`, `String(localized: "...")`) Kotlin reads through
  `StudioText.t("Next")` (`com.noop.core.StudioText`, core op `l10n.format`), with the key exactly as the catalogue
  holds it (`"%lld weeks"`, values as Kotlin Int, Double or String). Never an Android string resource for a Studio text.
- **Kotlin files** are `android/app/src/main/java/com/noop/ui/forge/studio/ForgeStudio*.kt`, package
  `com.noop.ui.forge.studio`. Every iOS view `struct X: View` has a composable `fun X(` with the same name. Design
  only through Forge tokens (`Forge.colors`, `Forge.type`, `ForgeTokens`), as the rest of Forge.
- **Photos** are the drawables the iOS asset names map to in snake_case (`goalPhoto_run` → `R.drawable.goal_photo_run`).
- **SF Symbols** map to Material icons through `studioSymbol(name)` in `ForgeStudioKit.kt`.
- **Platform parts:** device calendar busy times through `CalendarContract`, text recognition for an import photo
  (on-device ML Kit when present, otherwise the photo source is hidden with the reason in the exceptions file),
  PDF text through `PdfRenderer` plus recognition, session reminders through the app's notification channel,
  guided sessions through `TextToSpeech` and `Vibrator`.
- **The gate:** `python3 Tools/check_studio_parity.py` fails while an iOS view or a text it shows has no Android
  counterpart. A deliberate gap goes in `docs/fork/android/studio-parity-exceptions.json` with its reason.

## Inventory

Legend: [ ] missing, [x] on Android.

### Entry (ForgeTrainingFlagship.swift, Studio parts)
- [ ] Active plan card (StudioActiveCard) on the Training tab under "Your plans", before strength, walk, run
- [ ] Draft rows: symbol (sparkles for coach or imported, doc.text otherwise), plan title, origin line; opens StudioDraftReview
- [ ] Followed strength programme hidden when it carries a Studio plan's routines (`StudioPlanSync.isCarrier`)
- [ ] New plan: StudioStartSheet unless the safety layer stops training (then the old sheet without Studio)
- [ ] Walk or run setup from the start sheet rests a followed Studio plan first
- [ ] Coach start text and import text handed to the coach
- [ ] Builder opens as an item (system, quick)
- [ ] Load: walk, run, studio.load, studio.loadAgeLess(age, sex)
- [ ] Reminder replan when the app comes to the foreground (StrandiOSApp)
- [ ] Logged strength routine of the followed plan ends on the Studio completion screen (ActiveSessionPresentation, StudioLoggedCompletionGate)
- [ ] Coach settings: "Weekly Training Studio review" switch (StudioCoachReview.settingKey)

### StudioStartSheet.swift
- [ ] Title "New plan" with its line
- [ ] Quick start hero (photo goalPhoto_other, bolt in orange circle, two lines), picks .quick
- [ ] Four tiles in a 2-column grid (1 column at accessibility sizes): Plan with the coach (disabled without coach, "Needs the coach"), Build it yourself, Proven systems (StudioWarmText.systemsTitle), Import a plan (disabled without coach)
- [ ] "Just one kind": Strength plan, Walk plan (only offerWalk), Run plan (only offerRun) rows with deep symbol and pitch
- [ ] StudioPictureTile (photo, bottom fade, symbol, title, subtitle)
- [ ] StudioSystemsList: intro, systems by area (StudioSystem.Area order), row: photo 72, name, suits, dot + "N weeks · N days · H:MM h"
- [ ] StudioSystemDetail: picture tile 16:10, three figures (weeks, days a week, hours a week), "How it works" (method, suits), "A usual week" seven-column strip with minutes, week start order, note, bottom button "Fit it to my week"
- [ ] StudioImportView: intro, Photo (on-device text recognition) and PDF sources, text editor with placeholder, reading spinner, problems ("No text found in it.", photo or PDF could not be opened), privacy line, "Give it to the coach" enabled from 20 characters
- [ ] StudioSystemText: name, method, suits, area, photo, tint, clock, hours

### StudioBuilderView.swift
- [ ] Progress bar (step n of 6), card title, Cancel, "Save draft" on the review card
- [ ] Cards: goals, why, week, body, strategy, review; slide transition (opacity with reduce motion)
- [ ] Goals card: intro line, StudioGoalStackView, strength offer (two answers, must be answered), balance offer from 65, quick time and place (quick path)
- [ ] Why card: StudioMotiveCard
- [ ] Week card: StudioWeekCard with fixed sessions sheet
- [ ] Body card: place tiles (gym, home, outside), experience segmented with note when below the system's, running start (longest run, weekly running), cycling power (100 to 400 W), swimming (pool 25 or 50, 400 m and 200 m times), spare these toggles (BodyCare parts), strength prefs card, health and food (limits line, weight-loss food line), eating card while no eating plan, detailed sessions toggle
- [ ] Strategy card: solving spinner and line, empty text (stop or nothing fits), hero of the chosen, "Compare three ways" toggle, grid with AgeLess per strategy and footnote, conflicts, forecast chart "How fresh you are likely to be" with event day
- [ ] Review card: hero (300 high, week time), quick reveal line, season band and Adjust (quick), first week board, "Adjusted for you" (up to 5 findings), "Check the whole plan" opens the audit
- [ ] Footer: back circle, Next (disabled look), Start plan with spinner while saving
- [ ] Rules: canAdvance per card, quick path solve and reveal, start day, request building (equipment by place, recommended strength, preferred families, busy times when the calendar switch is on, age, held exercises), solve picks the recommended way unless picked by hand, review validates, finish sets origin, motives, own why, activates or saves
- [ ] On open: experience from the profile, motives from coach goal tags, AgeLess start (health goal plus AgeLess motive), system fills goals, week, model, presumed running
- [ ] Goal detail sheet; sport goal days written into the week; a sport goal removed takes its played days
- [ ] Device calendar busy times (Android: CalendarContract), switch goes off when access is refused

### StudioController.swift (shared since 2026-12-11, Strand/Data/StudioController.swift)
- [ ] load: exercises, athlete profile, lift names, active plan, drafts, cardio lane history
- [ ] AgeLess start, answers, per-plan gain cache
- [ ] solve, validate, audit, simulate
- [ ] saveDraft, activate (ladder keys cleared, eating plan applied when none, weight target adopted, guidance refresh, reminders replanned), update, rest, discard
- [ ] exerciseName
- [ ] recordGuided (manual workout, session RPE, answers), recordAnswers (feeling, length, sore, liked, planned row done), recap
- [ ] feedback summary, sore marks with spare offer, rate exercise, answer offers
- [ ] app signals (journal, cycle symptoms, sleep debt), today choices, morning offer
- [ ] week behind (Sunday 17:00 to day three, demo flag), weekly answer offer, motive rotation and line (sleep, stress, race), week pace
- [ ] lighter week (main lifts falling, low energy), answer lighter, answer week, take, keep
- [ ] StudioOfferMemory (answered offers, keep 60)
