# Studio start group: inventory

iOS files: `StudioStartSheet.swift`, `StudioDraftReview.swift`, `StudioDemoPages.swift`, `StudioCalendar.swift`.
Android: `ForgeStudioStart.kt`, `ForgeStudioDraft.kt`, `ForgeStudioCalendar.kt`; core ops `studio.entry.*` in
`CoreStudioStart.swift`; shared rules in `Strand/Screens/StudioStartLogic.swift` (`StudioStartLogic`,
`StudioDraftLogic`), which the iPhone's views now call too.

Legend: [ ] missing, [x] on Android.

## StudioPictureTile
- [x] Photo filling the tile, cropped (`GoalHeroImage` → `StudioPhotoImage`)
- [x] Fall to dark: clear to 30 %, black 78 % at 90 %
- [x] Symbol (subheadline semibold), title (rounded semibold, 2 lines), subtitle (caption, 85 %, 2 lines), white, padding 12, spacing 4
- [x] Ratio 4:3 by default; at the accessibility sizes at least 16:9
- [x] Card radius clip; symbol hidden from accessibility

## StudioStartSheet
- [x] Title "New plan" (large title, rounded bold, header) and its line (body, secondary)
- [x] Quick start hero: goalPhoto_other, black 0 → 75 % fade, "Quick start" (title rounded bold) and its line (subheadline medium, on-photo secondary), bolt in a 52 orange circle (on-accent ink, hidden), padding 20, min height 240, card radius, press style, combined accessibility; picks quick
- [x] Four tiles, 2 columns with 12 spacing (1 column at accessibility sizes)
- [x] Plan with the coach (goalPhoto_fitness, sparkles): "Needs the coach" and disabled at 50 % without coach; picks coach
- [x] Build it yourself (scene_wishes, square.stack.3d.up.fill); picks compose
- [x] Proven systems (goalPhoto_strength, checkmark.seal.fill, `StudioWarmText.systemsTitle`); opens the systems list inside the sheet
- [x] Import a plan (goalPhoto_habits, doc.viewfinder): "Needs the coach" and disabled at 50 % without coach; opens the import page inside the sheet
- [x] "Just one kind" (section, header) in a grouped card: Strength plan always, Walk plan only when offered, Run plan only when offered; dividers inset 72
- [x] Row: deep symbol 40 in the kind colour (`StudioKind.tint`), title (body semibold), pitch (caption secondary), chevron (tertiary, hidden); padding 16/12
- [x] Texts from `TrainingFlagshipText` (strengthPlan, strengthPlanPitch, planName(.walk/.run), walk/runPlanPitch) through the core
- [x] Press style (0.97 under the finger) on tiles and hero
- [x] Background: Training canvas; tint Training orange
- [x] Pages stack inside the sheet; Back pops a page (sheet bar back chevron)

## StudioSystemsList
- [x] Intro line (body secondary)
- [x] Systems by area in `StudioSystem.Area` order, empty areas left out (`StudioStartLogic.areas`), area title (section, header)
- [x] Row: photo 72 × 72 (inner radius 10), name (body rounded semibold), suits (caption secondary, 2 lines, unlimited at accessibility sizes), dot 8 in the area tint + "N weeks · N days · H:MM h" (caption rounded, text colour; `StudioStartLogic.summary`), chevron; padding 12, card surface; combined accessibility
- [x] At accessibility sizes the photo stands above the text, full width, 120 high
- [x] Title `StudioWarmText.systemsTitle` inline in the bar
- [x] A row opens the system's detail

## StudioSystemDetail
- [x] Picture tile 16:10 with name and area
- [x] Three figures (weeks, days a week, hours a week as H:MM): value title2 rounded bold, label caption secondary; under each other at accessibility sizes; each combined
- [x] "How it works" (section, header): method (body), suits (body secondary)
- [x] "A usual week" (section, header): seven columns from the wearer's first weekday (`StudioStartLogic.week`, `training.weekStartsOn`), minutes above (caption2 rounded), bar in the area tint, height max(8, 72 × minutes / most) or a 4 grey bar, short weekday below; strip 112 high, padding 16, card surface
- [x] Column accessibility label: "Mo, 45 min" or "Mo, Rest day" (core)
- [x] "You change the days and minutes on the next step." (caption secondary)
- [x] Bottom bar: "Fit it to my week" (prominent, orange, min 44); picks the system
- [x] Bar keeps only the way back (no title)

## StudioImportView
- [x] Intro line (body secondary)
- [x] Two sources side by side: Photo (photo.on.rectangle), PDF (doc.richtext): symbol in orange, title subheadline semibold, min height 88, card surface, press style
- [x] Photo: picked with the system photo picker, read on the phone (Tesseract, deu+eng, the food label scan's models), upright by EXIF; "That photo could not be opened."
- [x] PDF: picked with the document picker (application/pdf), each page drawn (`PdfRenderer`, 3 px a point, white) and read by Tesseract, at most 30 pages; "That PDF could not be opened."
- [x] Read text added below with a blank line, "No text found in it." when empty (`StudioStartLogic.appended`)
- [x] "The plan as text" (section) with a spinner while reading
- [x] Text editor (body, min height 200, padding 8, card surface) with placeholder (body tertiary, padding 16)
- [x] Problem line (caption secondary)
- [x] Privacy line (caption secondary) — same catalogue key as iOS, which says "iPhone" (see report)
- [x] Bottom bar "Give it to the coach", enabled from 20 characters and not while reading (`StudioStartLogic.canImport`); picks importText with the text
- [x] Title "Import a plan" inline; keyboard lifts the bar (imePadding)

## StudioDraftReview
- [x] Bar: back and the plan's title (`StudioPlanText.title`) inline
- [x] Origin line (`StudioOriginText.line`) with sparkles (coach, imported) or square.and.pencil; footnote semibold secondary
- [x] Coach notes when present (body)
- [x] Critiques: "Where the coach suggests something else" (section); each card: "Your wish", "Coach" (labelled values), why (caption secondary), "Take the coach's suggestion" switch (changes the draft on the page only, `studio.entry.draftCritique`)
- [x] "Ask the coach to apply them" (bordered, sparkles) only with onAsk and a taken critique; message from `StudioDraftLogic.askMessage`
- [x] Season band (`StudioSeasonBand`, no current week, event week from `StudioPlanLogic.eventWeek`), a tap selects the week
- [x] Week board of the selected week (`StudioWeekBoard`, days from `CoreStudioPlan.boardDays`), nothing movable, today marked
- [x] "Adjusted for you" card: non-info findings, at most six (`StudioDraftLogic.shown`, `StudioFindingText.sentence`) over the validated plan
- [x] "Check the whole plan" (checklist, callout semibold) opens `StudioAuditView` of the checked plan with the profile's experience
- [x] Bottom bar: Discard (bordered, red) discards and closes; Start plan (prominent orange) activates the checked plan and closes; both disabled while working

## StudioDemoPages (DEBUG)
- [x] `StudioDemoPage.requested`: Intent extra `demo_studio` (iOS `--demo-studio`), once per launch, debug builds only, the same page names
- [x] Pages: plan, audit, forecast, profile, guided (first endurance session of the current week, not recorded), completion (41 min, recap, dark stage, padding 24), strength (first strength session's sheet), builder (nothing)
- [ ] Wiring into the Training tab once the followed plan has loaded (lead: `ForgeTrainingFlagship.kt`)

## StudioCalendar
- [x] `StudioCalendar.busy(context, fromDay, days)`: busy minutes by day (yyyy-MM-dd, the wearer's time zone) through `CalendarContract.Instances`, only begin, end, all-day and availability read
- [x] All-day and free events do not block time; an event across midnight blocks the end of one day and the start of the next; clipped to the window
- [x] No access → empty map (`StudioCalendar.allowed` tells it apart from a free calendar, as iOS's nil)
- [x] `rememberStudioCalendarAccess(onResult)`: asks READ_CALENDAR (answers at once when granted)
- [x] READ_CALENDAR in the manifest
- [ ] Builder: the "Use my calendar" switch goes off when access is refused (builder group)
