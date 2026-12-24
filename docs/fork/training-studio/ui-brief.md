# Training Studio: design brief (iOS first)

Status: confirmed by the owner, 2026-12-10 (days as rows, comparison grid, season band on the entry). Implementation in SwiftUI in the real app; no HTML mockups.
Android follows 1:1 once the owner calls iOS final.

## 1. Job and audience

The wearer, alone, sets up and lives with one training plan for everything they do. Two moments:
- **Setting up** (a few times a year, calm, 5 to 15 minutes, often talking to the coach): choose goals, say when
  there is time, compare three ways to train, look ahead, confirm.
- **Living with it** (daily, seconds): what is today, does it still fit, take or skip an offer, run the session.

Mode: **Operate**. The ambition shows as precision: one clear picture of the season and the week, every number
traceable, nothing decorative. Two pages carry the showcase moment: the **season band** and the **strategy choice**.

## 2. Outcome and proof

- Success when setting up: the wearer can say in one sentence what the next weeks hold and why (which goal leads,
  what was given up), and has confirmed it.
- Success day to day: today's session is one tap from starting, an offer is one tap from taken.
- Proof the Studio can show that a template app cannot: the wearer's own numbers with their origin (measured,
  yours, typical), a forecast as a band, the audit's findings in plain words, "what your training shows about you".

## 3. Selected direction

**Visual authority:** the incumbent Forge world (ForgeTheme, ForgeComponents, colour profiles). Nothing new at the
world level. Training tab look in Colorful: Apple's grouped grey and black, its green the only press colour.

**Thesis: the plan is a landscape of weeks.** Time runs left to right everywhere (season band, simulation, audit
load ramp), days run top to bottom (week board). One visual grammar for a session, reused on every page:
- **Kind colour and symbol** from the one source `AppleInspiredColors.role(forSport:)` (walking mint, running green,
  cycling yellow, water cyan, strength teal, intervals pink, mobility purple, sport indigo). Rowing and swimming
  share cyan; their symbol tells them apart. Colour appears only on sessions and their bars; pages stay calm.
- **Effort as height:** an endurance session is drawn as its step profile (bars, height by effort, width by time),
  the same shape on the board, in the editor, on the watch and in the guided session.
- **Strength as rows:** exercise picture, name, sets × reps @ RIR, the trained muscle as a small tag.

**Focal moments:**
1. Season band: phases as soft bands, weeks as columns of stacked kind-colour minutes, the event as a flag on the
   last column, today as a marker. Scrolls horizontally, snaps by week, tapping a week opens it on the board.
2. Strategy choice: a comparison the eye reads in one pass (goals as rows, the three ways as columns, a bar per
   goal for coverage, weekly time and what each gives up underneath).

**Motion with meaning:** the card path moves forward with a progress line; confirming a plan lets the sessions
settle into the board week by week (staggered, short); dragging a session lifts it with a spring and a haptic
tick on each day it crosses. Reduce Motion and Low Power: cross-fades only.

## 4. Scope and boundaries

- In scope (iOS): entry, card path (goals, week, place, body; coach path alternative), strategy choice, simulation,
  season band, week board, session editors (strength, endurance, mobility, fixed), audit, athlete profile, Today
  offer card, guided session (iPhone; watch in the same round).
- Untouched: Today's layout beyond the one offer card, the logger, the coach chat shell, Charge/Effort/Rest.
- Every function of the old planners keeps a home (inventory.md); the old entry rows go once the Studio holds them.
- Anti-goals: no dashboard of gauges, no gamification (streaks, red for misses), no "optimal", no wall of numbers in
  Simple mode, no rainbow page backgrounds, no italics, no rims on cards.

## 5. States and ranges

- Goals: 1 to 6. Plan length: 4 to 52 weeks (band must read at 4 and at 52; 52 shows phase labels only).
- Week: 0 to 14 sessions; a day holds 0 to 2 (3 with a fixed sport session). Session titles up to ~30 characters,
  German longer than English.
- Strength session: 1 to 10 exercises, 1 to 8 sets each, supersets of 2 to 3.
- Endurance session: 1 to 40 flattened steps (a 10 × 400 m session is 20+).
- Data states per profile value: measured, yours (personal), typical (population), unknown. Simple mode hides the
  basis word but keeps the band; Detailed mode shows it.
- States: no plan (four ways in), draft (coach or engine, not confirmed), active, paused by another plan, finished
  (block review), safety stop (Studio blocked with the safety notes, no plan building).
- Errors: coach unavailable (engine path offered), validator repairs (one line "adjusted: …", expandable), calendar
  permission denied (manual windows only).

## 6. Interaction and layout, per page

**Entry (Training tab, "Your plans").** With an active plan: a compact season band (current phase highlighted,
this week's sessions as dots by kind) and today's session as the first row with Start. Without: four tiles, two by
two, with owner photos later and drawn symbols now: Plan with the coach, Build it yourself, Proven systems,
Import a plan.

**Card path** (sheet, max six cards in Simple, progress line on top, Back always):
1. Goals: large tiles by kind; picked goals form a stack below, drag to rank, the first marked "leads". A conflict
   sentence appears under the stack when there is one (one sentence, tap for why).
2. Week: seven day rows; each a minutes slider with presets (none, 30, 45, 60, 90), preferred time, a toggle for two
   sessions; fixed sessions added as rows; calendar switch ("only free times are used").
3. Place and equipment; 4. Body (spare parts from BodyCare, limits); 5. Event details when a goal has a date
   (distance, date, tier A/B/C, target time optional); 6. Detail level (Simple or Detailed).

**Strategy choice.** Header sentence: "Three ways to train for this". Comparison grid: goals as rows (rank order,
kind colour), columns "Goal 1 first", "Balanced", "Little time"; each cell a coverage bar with a word (full,
most, some, maintained). Below each column: hours a week, sessions a week, "gives up: …". One column pre-selected
(Balanced), tap to choose, primary button "Look ahead".

**Simulation ("If you train like this").** A form curve to the event or to the end of block 1 with its band, the
wearer's real past curve continuing in solid, planned future dashed. Recovery valleys as soft shaded dips with a
label on tap. Under it, per goal: expected range ("13 to 16 % stronger in the squat") only when the profile
supports it, else "not enough of your own data yet, typical range: …". Buttons: Confirm, Change.

**Season band** (top of the active plan page). See focal moment 1. Below it the week board for the selected week.

**Week board.** Seven day rows (Mon to Sun), each with the date and up to three session cards side by side; empty
days show "rest". A card: a kind-coloured symbol tile, title, minutes, the step profile or the
first exercises; key sessions carry a small "key" mark. Tap opens the editor; long-press lifts and drag moves to
another day (invalid days dim: too close to a hard day, no time). Week header: phase name, week of total, lighter
week badge, a "Plan B" switch showing the smallest effective week.

**Strength editor.** Exercise rows with picture; tap expands sets as a compact table (kind, reps range, RIR, kg or
%1RM, tempo, rest); swipe to delete, drag to reorder, link two rows as a superset (a link glyph joins them).
Add exercise opens catalogue search filtered by equipment and spared parts. Simple mode shows sets × reps and
"leave 2 in the tank"; Detailed shows RIR, tempo, %1RM.

**Endurance editor.** The step profile on top, full width, tappable per step. Below, the steps as rows (warm-up,
repeat groups as nested blocks with ×N, cool-down). A step sheet: length (time, distance, until heart rate below),
target (feeling in Simple; zone, pace, heart rate or power in Detailed). The profile updates live.

**Mobility editor.** Drill rows with side and hold time; rounds.

**Audit.** Plain-word sections, each with one small chart: Effort mix (a single stacked bar per week, easy share
line against its floor), Hard sets per muscle (a body outline or region list with bars against the tolerance band),
Load ramp (columns per week, the ceiling as a line), Spacing (a week strip with hard days and their gaps), Goal
coverage (bars in rank order). Findings as rows with a sentence; repaired ones say what was changed.

**Athlete profile ("What your training shows about you").** Sections: Strength (estimated max per main lift with
trend sparkline and band), Endurance (critical speed as an easy pace and a threshold pace, heart-rate zones),
Recovery (hours after each kind of session), Habits (best days and times, how much of a planned session is
usually done). Each value with its basis word and how many sessions it rests on.

**Today offer card.** One sentence (the reason), the change as a before/after mini profile, buttons Take and Keep.

**Guided session.** Full screen, dark: the current step huge (time left or distance), the target band as a gauge
with the live value (pace or heart rate from the strap), the profile underneath with the current step lit, next
step preview, haptics on step changes, spoken cues optional. Strength: current set, suggested kg from the last
RIR, rest timer. Watch: the same structure on one screen.

## 7. Constraints and open decisions

- iOS 17+, SwiftUI, Forge tokens only (ForgeColor, ForgeFont, ForgeRadius, ForgeComponents); glass only on iOS 26.
- Dynamic Type to accessibility sizes (board rows wrap, profiles keep a minimum height), VoiceOver labels for every
  chart (a sentence, not numbers in a row), Dark Mode, all languages of the catalogue, German says "Strap".
- No type named like a SwiftUI property wrapper nested in a view (pinned Xcode gap).
- Charts: Swift Charts where it fits (season band, load, audit); the step profile as a custom shape (shared view).
- Owner photos for entry tiles and goal tiles: prompts written by Claude, made by the owner.
- Decided 2026-12-10: the week board has days as rows; strategies are compared in one grid; the Training tab shows
  the compact season band and today's session while a plan runs.

Analysis migration required: no.

## 8. Design round 2026-12-10 (owner: "not yet high quality")

The photo round showed the pages working but plain: small symbols on white cards, a table where the brief asked
for a comparison the eye reads in one pass, a sawtooth form curve. Rules for this round, from
`swiftui-design-principles` and `ui-ux-pro-max` (chart, swiftui, pro-rules checklist), inside the Forge world:

- **Grid and type:** spacing only 4, 8, 12, 16, 20, 24, 32; at most five type sizes per page, hierarchy by weight;
  big figures light, never bold. No arbitrary paddings (the goal tile's 14 goes to 16).
- **Goal grid:** tiles become picture tiles (4:3, a soft wash in the kind colour with a large drawn symbol until the
  owner's photos from `photo-prompts.md` arrive, title on the picture). A chosen tile shows its rank (1, 2, 3)
  instead of a tick: the order is the weighting, so the tile says it.
- **Strategy choice:** the comparison grid stays (owner decision); the chosen way stands as a raised column, the
  bars grow to 10 pt, the weekly time becomes a light large figure, labels never shrink to fit.
- **Form forecast:** a line with named zones (fresh above, tired below, usual in between) labelled directly in the
  chart, the planned trend solid, the daily values faint, the event day with its word ("fresh") at the flag.
- **Week board:** each session a card with a 4 pt kind-colour edge, its symbol, title, minutes as a figure and the
  step profile or muscle tags; the week header carries one stacked capsule of minutes by kind.
- **Season band:** phases as labelled soft bands behind the week columns; the current week marked.
- **Motion:** sessions settle into the board with a short stagger; strategy cards page with a spring; dragging a
  session ticks a haptic per day. Reduce Motion and Low Power: cross-fades only.
- **Checks per page:** both themes, largest Dynamic Type, colour never the only cue, 44 pt targets, then an
  `impeccable` critique of at least 32/40.
