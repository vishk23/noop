# Onboarding, help and the in-app guide: plan (package O)

Status: **plan, nothing built.** Written 2026-12-08 from the owner's request; the owner builds and tests
locally (this plan was written in a session without Swift or Xcode). The owner took all sixteen decisions in
section 10 as recommended on 2026-12-08 (`decisions.md`, same date). Next package: O1.

Score names: this plan uses the internal names Charge, Effort and Rest, which are also the catalogue keys.
Since 2026-12-07 the app shows them as Recovery, Strain and Sleep by default, or in the wearer's language
behind a switch (`decisions.md`, 2026-12-07). Articles name scores through the same catalogue keys, so they
follow that setting by themselves.

Analysis migration required: **no**. Everything here is presentation, preferences, help text, onboarding flow
and coach prompt. No scoring, window, baseline or stored derived value changes, so `AnalysisRecipe` stays put.

## 1. The request in one paragraph

NOOP Forge is large. New wearers need to be led into it, not dropped onto Today. The owner wants an onboarding
that is better than other apps have: it sets the app up for the person (priorities, Today tiles, reminders,
look), explains what they need to know to set everything that matters, connects what can be connected at the
start (strap, history, backup and an AI coach, with a one-tap sign-in where one exists, an API key otherwise,
and always a way to skip), and tells them where help lives. The help articles in Settings become longer and
step by step. The coach gets the same help as its knowledge of the app, so "how do I change X" gets a correct
answer. And because the app keeps changing, a test and an agent skill make sure the onboarding, the help and
the coach's knowledge are adapted whenever a screen, setting or tile changes.

## 2. What exists today

A lot of the ground is already laid (onboarding round 7, 2026-11-28). The plan grows it; it does not start a
second system beside it.

| Piece | Where | What it does now |
|---|---|---|
| Onboarding wizard | `Strand/Onboarding/OnboardingWizard.swift` (iOS, macOS), `android/.../ui/OnboardingScreen.kt` | 15 steps, same order on both: welcome, what it does, expectations, Bluetooth, wear, scan, bonded, profile, priorities, tiles, import, backup, notifications, appearance, done. Ends by starting the tour. |
| Priorities and tile proposal | `Strand/Onboarding/OnboardingPackage.swift` (shared into the core; `onboarding.packages`, `onboarding.tiles`) | 7 packages, up to 3 ranked, propose up to 8 of 20 tiles, each with one sentence; the wearer drops what they do not want. |
| One help source | `Strand/Help/HelpCatalog.swift` (shared; `help.topics`, `help.split`) | 20 topics in 6 sections, each a title, **one or two sentences**, a symbol and a "Show me" target. |
| Help page | `StrandiOS/Forge/ForgeHelpView.swift`, `android/.../forge/ForgeHelpPage.kt` | "Quick guide", first row of Settings: search, tour button, tips switch, the 20 topics. |
| Tour and tips | `Strand/Help/HelpTour.swift` (shared; `tour.*`, `tips.*`) | 4 hands-on steps on Today (hold a tile, bell, plus, coach); at most one tip a day, Today only, first 14 days. |
| First week line | `Strand/Data/FirstWeekLine.swift` | "Learning, day 3" style line until the baseline settles, a look back after a week. |
| Coach knowledge of the app | `HelpCatalog.coachClause`, added last but one in `AICoachEngine.systemPrompt` | The 20 topics as a list in every system prompt, plus the `[[show:topic]]` marker that becomes a "Show me" button in the chat. |
| Settings index | `Strand/Screens/SettingsSearchCatalog.swift` (app target only) | 18 pages, 31 sections, English keywords per section; drives Settings search. Android has its own `MoreDest` index. |
| Longer guides | Settings › Help › Guides ("How NOOP works", scores), `docs/FAQ.md` | Separate from the Quick guide; the FAQ lives only on GitHub. |
| Coach setup | `Strand/Screens/CoachSettingsView.swift` (3,200 lines), `CoachFeaturePrefs` | Off on a fresh install. Five providers (OpenAI, Anthropic, Gemini, OpenRouter, Custom), all by pasted API key, reached only through Settings › AI Coach › Connection & model. |
| Wording guard | `Tools/test_help_wording.py` | Every help sentence translated into the nine languages, no dashes. |
| Parity gate | `Tools/check_platform_parity.py`, `docs/fork/android/screen-map.json` | A change to an iOS screen brings its Android side or says why not; trailers, debt, `--strict` before a release. |

Measured gaps (2026-12-08):

1. **Help covers a small part of the app.** The 20 topics reach about 6 of the 31 Settings sections and 7 of the
   24 screen groups in `screen-map.json`. Zones, units, alarms and wind-down, strap actions, battery and
   recording, heart rate sharing, calculations and score repair, the Lab, Siri, cycle, journal, food, energy,
   water, weight, AgeLess, rhythm, Trends and the weekly report have no help at all.
2. **Help is too short to follow.** One or two sentences say where a thing is, not how to do it step by step,
   what to watch out for, or what happens afterwards.
3. **Nothing keeps help and onboarding current.** `test_help_wording.py` checks translations only. A new
   setting, tile, screen or onboarding step can ship without a word of help, and an article can keep naming a
   button that was renamed. The coach then confidently describes a screen that no longer exists.
4. **The coach is not in the onboarding.** It starts off, and connecting it means finding a key, finding the
   page and pasting the key. No sign-in, no test, no explanation of privacy and cost at the moment it matters.
5. **The onboarding cannot be resumed, skipped in part, or run again.** The current step is view state, so a
   killed app starts over at Welcome. A skipped step leaves no trace. There is no "set up again" in Settings and
   no way to show an existing wearer a new setup step after an update.
6. **The coach knows only 20 short topics** and nothing of the Settings map or the Today tile catalogue, so
   "where do I change my heart rate zones" has no grounded answer.
7. **Help is easy to miss.** The done step does not say where help is; tips appear on Today only.

## 3. Principles

1. **One source for every explanation.** Help page, article pages, tour, tips, ready list, onboarding texts
   that explain a feature, the coach and the GitHub help page all read the same articles. Two places that
   explain one thing must not be able to disagree (AGENTS.md: two readouts of one fact).
2. **Led, never forced.** Every step after the terms can be skipped. What is skipped lands on a ready list with
   one tap back to it. Nothing is lost by skipping, and the onboarding resumes where it was left.
3. **Value before questions.** The live pulse arrives early (it already does on the bonded step); each question
   visibly changes something (the Today preview reacts as tiles are toggled).
4. **Set up, then taught in place.** The wizard sets things; teaching happens where the thing is (tour, first
   visit tips, the "?" on each screen), not in slides.
5. **Shaped by the person.** Priorities, experience and choices decide tiles, reminders, how much explanation,
   and the coach's first message.
6. **Logic in the core.** Article model, coverage, ready list, onboarding progress and the coach's app map live
   in shared Swift (`Strand/Help`, `Strand/Onboarding`, linked into `Packages/NoopCoreJNI/Sources/NoopCore/Shared`),
   so Android shows the same words through JNI and Kotlin draws only.
7. **Offline and private.** Help ships inside the app, is never fetched from a server, and the app map sent to a
   coach provider contains no personal data.
8. **Kept current by machine.** Tests and a commit gate fail when the app changes and the help does not; an
   agent skill says how to fix it. Remembering it does not work (the parity rule learned that with 52 of 251
   commits).

## 4. Target picture: five layers

```
 Terms gate (unchanged)
   │
 L1  Setup wizard, in chapters ── resumable, skippable, can be run again per chapter
   │     Hello · Your strap · About you · Your Today · Connections · Reminders and look · Ready
   │
 L2  Ready list ── a card on Today and a section in Help: what is still open, one tap to finish it
   │
 L3  Taught in place ── tour on Today, one first-visit tip per screen in the first 14 days, "?" on every screen,
   │                    first-week journey (FirstWeekLine)
   │
 L4  Help centre ── one hub: search, articles with steps, "Show me", FAQ, guides, tour, set up again
   │
 L5  The coach as app guide ── app map in the prompt, a get_app_help tool, "Show me" in the chat,
                                local answer from the articles when no coach is connected
```

All five read from one article catalogue (section 5.1); L5's map also reads the Settings map and the tile
catalogue, which the screens themselves use, so it cannot describe an app that is not the one installed.

### A new wearer's first two weeks

| When | What they meet |
|---|---|
| Install | Terms, then the wizard in seven chapters (about five minutes, anything skippable). They feel their own pulse on the bonded step, see Today change as they pick tiles, connect a coach or leave it for later, and end on a summary that says what is set, what is open and where help is. |
| First minutes on Today | The tour card (hold a tile, the bell, the plus, the coach) and the ready list card with what they skipped. The "?" in the header opens the articles for Today. |
| First evening | The reminders they chose (wind-down, bedtime) arrive; the first-week line says the first night is being recorded. |
| Day 1 morning | The first Rest. One tip explains the rings. The ready list ticks "first night recorded" by itself. If a coach is connected, it can explain the night and the app in their language. |
| Days 2 to 3 | First visits to Sleep, Training or Goals each bring one tip, at most one a day, with "More" to the full article. |
| Day 4 | The first Charge from their own baseline; the list ticks it. |
| Day 7 | The first-week look back (exists). |
| Day 14 | The baseline has settled; tips stop by themselves. The ready list is gone once everything is done, dismissed, or 21 days have passed. Help, the "?" and the coach stay. |

## 5. Workstreams

### 5.1 A: The help source grows into articles

**Model.** `HelpTopic` stays the stable id (its raw values are already stored in prefs, sent over JNI and used in
the coach marker). Each topic gets an article:

```swift
struct HelpArticle: Sendable {
    let topic: HelpTopic              // stable id
    let section: HelpTopic.Section
    let symbol: String
    let target: HelpTarget?           // "Show me"
    let covers: [String]              // SettingsSectionID raw values this article explains
    let screens: [String]             // screen-map.json groups it belongs to (context help, impact, coverage)
    let labels: [String]              // English UI labels the text names word for word (anchor test, 5.7)
    let platforms: HelpPlatforms      // .both, .iOS, .android (Siri, Health Connect, sideload notes)
    let level: HelpLevel              // .basic or .advanced (beginners see basics first)
    let title: String
    let summary: String               // today's `body`: tips, tour, coach index, search result line
    let steps: [String]               // numbered, one action per step, names real labels
    let notes: [String]               // why, what to watch, limits; at most three
    let related: [HelpTopic]
}
```

- Written as **one Swift literal table** in `Strand/Help/HelpArticles.swift`, one `HelpArticle(...)` per topic,
  arguments in a fixed order, every text a `String(localized: "...")` literal. A computed `static var all`, so an
  in-app language switch takes effect. Reason over a JSON file: the catalogue, `i18n_audit`, `test_help_wording`
  and the String Catalog extraction already work on `String(localized:)` literals, targets stay compile-checked,
  and the Python tools can still parse a table in a fixed shape (owner decision D1 if a data file is preferred).
- `covers` uses raw strings because `SettingsSectionID` lives in the app target. Better: move `SettingsSectionID`,
  `SettingsPage` (ids, titles, subtitles) and the English section keywords from `SettingsSearchCatalog.swift`
  into a shared `Strand/Help/SettingsMap.swift` linked into the core, so the core can type-check `covers` and
  the Android coach knows the Settings map too. `SettingsSearchCatalog` keeps its search behaviour on top.
- `CoreHelp` (`help.topics`) gains `help.article` (one article with steps) and keeps its row shape for the list,
  so the Android page changes only by gaining an article page.

**Scope.** About 70 articles instead of 20 (outline in Appendix A): every Settings section, every main screen,
every Today tile family, the onboarding choices, the strap, data and privacy, and the user-facing FAQ entries
from `docs/FAQ.md`. Each is written to `COPY_GUIDE.md` (plain words, no dashes, sentence case, real labels).
English first, the owner reviews German, then the other eight languages (agents on a cheap model per the model
rules; the owner's German review stays the bar).

Size check: about 70 articles × (title, summary, about 4 steps, 1 to 2 notes) ≈ 500 strings, × 9 languages.
That is the largest cost in the plan; it is why the articles are written in one round and translated once.

### 5.2 B: One help centre and context help

- **Merge** "Quick guide", Settings › Help › Guides and the FAQ into one **Help** page (still the first row of
  Settings, and a row in More). Top to bottom: a field "Search or ask", the ready list (L2) while anything is
  open, "Start the tour", "Set up again", then the sections. The long "How NOOP works" and scoring guides stay
  as articles of their own in a section "How NOOP works".
- **Article page**: title, summary, numbered steps, notes, "Show me", related articles, "Ask the coach about
  this" (prefills the coach with the article title when a coach is connected). Platform-specific articles show
  only on their platform.
- **"?" on every main screen** (Today, Sleep, Training, Trends, Goals, You or Health, Coach, Settings pages):
  opens Help filtered to the articles whose `screens` include that screen's group. One small button in the
  header, design tokens only.
- **Search** keeps the current word match, adds the English keywords from the Settings map and per-article
  keywords, so "zones" finds the zones article in every language. Optional later step: the local Nomic index
  (`SemanticMemory`) also indexes the articles, so a question in other words still finds the right one,
  offline.
- **Help discovery** at first start: the done step names the three places (Help in Settings, "?" on every
  screen, the coach), and the ready list carries "Have a look at Help" until Help was opened once.

### 5.3 C: The coach as app guide

- **App map in the system prompt** (replaces `HelpCatalog.coachClause`): the tabs, every Settings page with its
  sections and their English keywords (from the shared Settings map), the Today tile catalogue (names and one
  sentence), and the article index (id and title). About 2,000 tokens, built at request time from the same
  enums the screens use, filtered to the running platform. It rides the cached system block, as the tool map
  already does.
- **New read-only tool `get_app_help`** (`CoachTool.appHelp`): arguments `query` or `topic`; returns up to three
  articles with steps in the wearer's language and the topic id for the marker. It carries no personal data, so
  it is offered at every privacy level, also "Essentials", and counts as read-only for the morning note.
- **Rules in the clause**: answer questions about the app from the map and the articles only; call
  `get_app_help` before giving steps; never describe a screen, button or setting that is not in the map; end
  with at most one `[[show:topic]]` line (as today). Health advice never gets a marker.
- **Without tools** (a custom endpoint without tool calling): the local planner picks the top three articles
  for the question with `HelpCatalog.search` and adds their summaries and steps to that turn, instead of the
  whole list.
- **Without any coach**: "Search or ask" on the Help page answers from the articles locally and says that a
  connected coach can answer in its own words.
- **Always current by construction**: the map and articles are compiled into the build the wearer runs; nothing
  is downloaded. The GitHub copy (`docs/HELP.md`) is generated from the same table by `Tools/gen_help_docs.py`,
  never written by hand. Reading the help from GitHub at run time was considered and rejected: it breaks the
  offline promise, and a build would then describe screens of a newer or older version than the one installed.
- `docs/fork/COACH.md` gains a section on the app guide (what is sent, that it holds no personal data).

### 5.4 D: The setup wizard, version 2

**Chapters.** The same steps, grouped into seven chapters shown as a small chapter line at the top
("Your Today, 4 of 7") and on the first page with a time estimate ("about 5 minutes, skip anything").

| Chapter | Steps | Change |
|---|---|---|
| Hello | welcome (merged with what it does), expectations, **experience** (new) | Experience: "New to this", "Coming from the WHOOP app", "Show me everything". Sets how much is explained: tips and tour on for new wearers; a switcher page for WHOOP users; more tiles and the Lab mentioned for the third. Stored as `onboarding.experience`. |
| | **WHOOP switch** (new, only for switchers) | What is different from the WHOOP app, not a list of names (the scores carry WHOOP's names since 2026-12-07): NOOP scores on the phone from its own baseline, so numbers can differ from WHOOP's (the FAQ's resting heart rate and HRV answers); the Strain scale can be 0 to 21 or 0 to 100; your WHOOP history can come along by import; what NOOP does instead of the WHOOP features it leaves out (`docs/SCOPE.md`); keep the strap away from the WHOOP app (the existing `whoopApp` warning). |
| Your strap | Bluetooth, wear, scan, bonded | "Pair later" and "Another device" as visible choices, each leaving a ready list entry. |
| About you | profile, priorities | Unchanged in substance; priorities now also feed reminders and the coach. |
| Your Today | **tiles, improved** | A live miniature of Today (the real tile views with sample values) that changes as tiles are kept or dropped; one line each on Charge, Rest and Effort above it; "All tiles" opens the full catalogue (every `ForgeTodayWidget.Kind` and measure, grouped) to add more; the optional Today cards (water, journal) offered when a priority suggests them. |
| Connections | import, **coach** (new, 5.5), backup | Import adds Health Connect on Android and names the other sources reachable later. |
| Reminders and look | **reminders, improved**, appearance | Two to five suggested reminders from the priorities (wind-down and bedtime for sleep, stress check-ins for stress, strain target for training, weigh-in for weight loss), each a switch writing the existing setting key, then the existing OS permission priming. |
| Ready | **done, improved** | A summary of what was set (priorities, tiles, coach, backup, reminders), what is still open (goes to the ready list), where help is, and "Start the tour" (preselected for new wearers). |

**Resume and skip.** The current step, picks, dropped tiles and experience are saved after every step
(`onboarding.progress`, one JSON value through `CorePrefs` on Android), so a relaunch resumes there; the scan
step simply scans again. From the second chapter on, "Skip setup" (top bar) asks once and jumps to Ready; every
skipped chapter becomes a ready list entry.

**Set up again.** Help › "Set up again" opens a chapter picker (experience, Today, connections and coach,
reminders, look). It never re-pairs or touches data; the Today chapter asks before replacing the current tiles.

**Existing wearers after an update.** `OnboardingVersion` (an integer in the shared code). When a release adds a
chapter that matters to people who already finished setup (the coach chapter in this package), the ready list
shows it once as "New: connect a coach" instead of forcing the wizard. The What's New sheet stays as it is.

**Mac.** The Mac keeps its shorter flow (`Step.flow` filters); shared changes must keep the macOS `Strand` build
compiling.

### 5.5 E: Connecting an AI coach during setup

The coach step is one page with an honest choice and a skip:

1. **What the coach is**, in three lines: it answers about your data and about the app, it runs on a provider
   you choose, and NOOP sends only what the privacy level you pick allows.
2. **How to connect** (choices, in this order where available; section 11 has the sources):
   - **Sign in with ChatGPT** (use the wearer's ChatGPT plan, no key): OpenAI opened this in October 2026,
     including a path for open-source, locally run apps with no client secret and no server (the app registers
     itself per user, PKCE, a loopback redirect to `127.0.0.1`). Go, Plus, Pro and Business plans can spend
     their allowance in the app, with a weekly cap the wearer sets. **Not yet confirmed for phone apps**: the
     owner asks OpenAI first (decision D11). Until then this is its own sub-package (O4c) behind that answer; it
     also needs a Responses API path in the OpenAI provider (`/v1/responses`, `store: false`, streaming).
   - **Sign in with OpenRouter** (one tap, no copying): OAuth PKCE with no client registration; the app gets a
     key the wearer controls and can revoke, billed to their OpenRouter credit. The sign-in can carry a spending
     limit and a label ("NOOP Forge on this iPhone"), so the onboarding asks for a monthly cap. OpenRouter accepts
     only https or `localhost`/`127.0.0.1` callbacks, so the app listens on a loopback port during the sign-in,
     with the one-time code (valid ten minutes) as the fallback.
   - **On this device** (no key, nothing leaves the phone) where the system offers a model: Apple's Foundation
     Models on recent iPhones, Gemini Nano on some Android phones. Their window is about 4,000 tokens, too
     small for the coach's data work but enough to answer questions about the app from one or two articles.
     So the first use is an **on-device help assistant** (O4b, decision D12); a light on-device coach is a
     later question.
   - **I have an API key**: provider picker (OpenAI, Anthropic, Gemini, OpenRouter, Custom); "Get a key" opens the
     provider's key page in the browser; the key field offers the clipboard when it holds something key-shaped;
     "Test connection" sends one tiny request and shows the result in plain words (wrong key, no credit, works).
     Two honest lines: a Claude subscription cannot be used by other apps (Anthropic forbids it; an Anthropic
     API key works), and Gemini's free tier lets Google use and have people review prompts, so health questions
     belong on a paid key or another provider.
   - **Later**: the ready list keeps "Connect a coach".
3. **Privacy level** (Essentials, Personal, Deep insights; Expert stays in Settings) with "Personal"
   recommended and one line each on what is shared.
4. **Style**: the existing quick presets (`CoachPreset`) as three cards.
5. **First hello**: the coach writes one short greeting that names the wearer's priorities, which proves the
   connection works. Only then is `CoachFeaturePrefs` switched on.

All logic (option list per platform, key shape check, test request, PKCE verifier and challenge, the sign-in
URLs and code exchanges, the greeting prompt) lives in shared code; the two apps draw the page, open the
browser session (`ASWebAuthenticationSession` on iOS, Custom Tabs on Android) and run the short-lived loopback
listener (`NWListener` on iOS, a `ServerSocket` on Android) that receives the redirect. A spike on a real phone
comes first: whether the app still receives the loopback redirect while the sign-in sheet is in front.

### 5.6 F: After setup

- **Ready list** (`SetupChecklist`, shared; `setup.checklist`): items computed from state, not from taps, so an
  item done anywhere counts: strap paired (any device), profile complete, history imported or declined, backup
  folder set, coach connected or declined, reminders decided, first night recorded, first goal set, Help opened.
  Each item: title, one sentence why, a target (a `HelpTarget` or a wizard chapter), and "Not for me". Shown as
  a card on Today under the status line until everything is done or dismissed or 21 days have passed; always
  visible in Help as "Your setup". Kept short (at most seven open items shown, the rest behind "More"), because
  setup lists are finished by only about one person in five on average; what the wizard already did shows as
  ticked from the start ("Strap paired"), which measurably helps people finish the rest.
- **Import as the shortcut past the learning days.** Athlytic needs no calibration period because it reads the
  wearer's history first. If NOOP's baselines already use imported HRV and resting heart rate (to be checked in
  `StrandAnalytics` before the copy says so), the import step says it plainly: with your history, your values
  are known from day one.
- **Tour**: stays four steps (it works), its texts come from the articles' summaries.
- **First-visit tips per screen**: `HelpTips` already brakes to one a day, first 14 days, never twice. It learns
  the other main screens: each screen names its visible topics, the first visit shows one tip with "More" to the
  article. Off with the existing Tips switch. One rule taken from Apple's TipKit: a tip is spent as soon as the
  wearer has done what it explains, wherever they did it (as the tour already counts its steps), so nobody is
  taught a thing they already use. The shared `HelpTips` stays instead of TipKit itself, because Android needs
  the same brake.
- **First week**: `FirstWeekLine` stays; the ready list shows "First nights: 2 of 4 for a first Charge" while the
  baseline is learning, so the wearer knows why numbers are missing.

### 5.7 G: Keeping onboarding, help and the coach current (the test and the skill)

Four mechanisms, from cheapest to strongest. All of them say in their failure message which file to change.

1. **Coverage test** `Tools/test_help_coverage.py` (runs in `tools-python.yml`, which has no path filter; it reads
   product source, exactly the case `AGENTS.md` describes) and its Swift twin in `NoopCoreTests`:
   - every `SettingsSectionID` is in some article's `covers`, or in `HELP_EXEMPT` with a reason;
   - every `screen-map.json` group is in some article's `screens`;
   - every `ForgeTodayWidget.Kind` (iOS) and `TodayWidget.Kind` (Android) is proposable in the onboarding
     (`OnboardingTile`) or listed as not proposed with a reason, and has an article or tile sentence;
   - every `HelpTarget` is routed on iOS (`RootTabView`) and Android (`ForgeToday` help request);
   - the onboarding steps are the same on both platforms in the same order (`Step` vs `OnboardingPage`);
   - every ready list item and every tour step names an existing topic or chapter;
   - article ids, `related` ids and `covers` values exist; no article is empty.
   Lands in **report mode** first (prints the gaps, passes), switched to strict when the articles of package O1
   are written.
2. **Label anchors** (in the same test): every label an article names in `labels` must still exist as a key in
   `Localizable.xcstrings` and as a literal in an iOS screen, and an Android string with the same English value
   must exist. For each language, an article line that contains the English label must contain that label's
   translation. So renaming "Add a widget" fails the test until the article follows, and the German help says
   exactly what the German button says. Android translations that differ from the catalogue are reported first,
   enforced later (owner decision D8). Score names resolve through both name tables (`Localizable.xcstrings`
   and `ScoreNames.xcstrings`, Android's `__native` resources), so the check holds with the "Score names in my
   language" switch on or off.
3. **Change gate** `Tools/check_help_freshness.py`, same shape as `check_platform_parity.py` (shared trailer and
   debt code moves into `Tools/commit_trailers.py`). It extracts the **feature inventory** at the parent and at
   the commit: the cases of `SettingsSectionID`, `SettingsPage`, `ForgeTodayWidget.Kind`, Android `TodayWidget.Kind`
   and `MoreDest`, `OnboardingPackage`, `OnboardingTile`, `HelpTarget`, the onboarding steps on both platforms,
   the `screen-map.json` groups and the Settings keywords. If the inventory changed, the commit must also change
   `Strand/Help/**` or `Strand/Onboarding/**`, or carry `Help: <why nothing>` or `Help-follow-up: <what>`;
   `Help-closes: <sha>` settles a follow-up; `--debt --strict` must pass before a release. It runs in
   `.githooks/commit-msg` and in `tools-python.yml` over the pushed range. Structural, so an ordinary screen edit
   costs nothing; only new or removed features ask for a line.
4. **Agent skill** `.claude/skills/help-and-onboarding/SKILL.md` (draft in Appendix B), checked in so every
   session in this repository has it: when a change touches a screen, setting, tile, onboarding step or coach
   capability, run `Tools/help_impact.py` on the changed files (it prints the affected articles, onboarding
   chapters and ready list items), update them, translate, run the checks, or write the `Help:` line. A second
   mode, **help audit**, runs before a release: read every article that `help_impact.py --since <last tag>` names
   against the current code and the latest photo round, and write the findings to
   `docs/fork/help/AUDIT-<version>.md`.

Plus, in writing: a short section in `AGENT_RULES.md` (draft in Appendix C) and two lines in the release
checklist (`Tools/release.sh` runs `check_help_freshness.py --debt --strict` and the strict coverage test).

### 5.8 H: Gaps found in the review of this plan (2026-12-08)

Checked against the code after the first draft. Each item names the package it joins.

**Must have**

1. **Restore instead of setting up** (O3). Welcome offers "I already use NOOP: restore a backup" for a `.noopbak`
   (also one from the upstream NOOP app, which the 13.1 sibling import reads). After a restore the wizard
   shrinks to what a new phone needs: pair the strap again, permissions, the coach key (keys live in the
   keychain and are not in a backup, on purpose). Today there is no restore path in either onboarding. Note:
   the Forge Today tile layout and the onboarding answers are not in the backup whitelist
   (`BackupSettings.swift` carries only `today.hostedCards`), so a restored wearer gets a default Today
   (decision D13).
2. **Language first** (O3). The wizard is the most text-heavy part of the app, and neither onboarding offers the
   in-app language (`AppLanguage`). A language row on Welcome, defaulting to the system language.
3. **Android permissions that decide whether the strap keeps syncing** (O3). The onboarding asks for Bluetooth,
   notifications and Health Connect, but not for:
   - the battery optimisation exemption (`BackgroundHealth.kt` has the intent and the rule to ask only on ROMs
     that kill background work);
   - notification access, which wrist alerts for other apps need (`NoopNotificationListener`);
   - exact alarms, which the smart alarm needs.
   Each is primed in words first and asked only when the matching feature was chosen. The iOS counterparts
   are a Background App Refresh hint and Health access.
4. **The setup flows that already exist are woven in, not rebuilt** (O3, O5): `AddDeviceWizard`,
   `AppleWatchSetupView`, the goal setup (`CoachGoalOnboardingFlow`, Android `ForgeGoalOnboarding`) and the
   energy and food setup (`EnergyOnboarding`, Android `ForgeFoodSetup`). Priorities route to them: "Lose weight"
   offers the energy setup and "Get stronger" or "Build endurance" the goal setup, at the end of the wizard or as
   a ready list item. The coverage test lists every setup flow and checks that the ready list or the wizard can
   reach it.
5. **A device branch, not WHOOP only** (O3): WHOOP 4.0, WHOOP 5.0 or MG, another heart rate belt, an Apple
   Watch, no device yet (import only). Oura stays behind its experimental switch.
6. **Sleep schedule for sleep-minded wearers** (O3). With "Sleep better" picked, ask the usual bed and wake
   time and offer the smart alarm; Tonight, wind-down and the alarm all read them.
7. **Steps that differ per platform** (O1). Navigation is not always the same on iOS and Android, so an article's
   steps carry a platform tag (`HelpStep(text:, platforms:)`), and the anchor test checks iOS labels against the
   String Catalog and Android labels against `strings.xml`.
8. **"Show me" lands on the control, not just the page** (O1, O5). Arriving at a target scrolls to the section
   and outlines it briefly. A generic `HelpTarget.settings(SettingsSectionID)` lets every article that covers a
   section lead there without a new target case each time.
9. **Measuring whether it works, without telemetry** (O6). NOOP sends nothing home, so none of the research
   numbers can be measured the usual way. Instead:
   - a local onboarding log on the device (steps reached, skipped, time per chapter), shown in Test Centre and
     included only in a bug report the wearer sends themselves;
   - one tester round with a short questionnaire in a GitHub discussion;
   - the photo round.

**Should have**

10. **Empty states that teach** (O5). Every screen without data says why and what to do, with a link to its
    article. Inventory first; 22 Apple files have an empty state today.
11. **Every failure leads to help** (O3): Bluetooth denied, nothing found by the scan, a failed import, a
    rejected key. Each gets a "Help" button to the matching article.
12. **One search** (O1). Settings search also lists matching articles, and Help search also lists Settings
    sections, each with "Open".
13. **What's New links to the help** (O1). A changelog entry can name a topic ("How it works"); articles new in
    a version carry a "New" mark for that version.
14. **Upstream merges and outside pull requests** (O6). Like the parity gate, the freshness gate skips merge
    commits, so the upstream merge steps in `FORK_GUIDE.md` gain "run `help_impact.py` over the merge range".
    Its failure text explains the `Help:` line to an outside contributor, and `CONTRIBUTING.md` points to it.
15. **The extras are found** (O5): home screen widgets, the Live Activity, the Apple Watch app, Siri, and Android
    widgets. One ready list item or one tip after the first week, never in the wizard.
16. **Accessibility** (O3, C):
    - VoiceOver and TalkBack labels on every wizard page;
    - the largest text sizes without cut-off;
    - Reduce Motion (exists);
    - a text alternative for the Today preview.
    The photo round includes one pass at the largest text size.
17. **Photo round by script** (C). Every wizard step and help page can be opened by a launch argument on both
    platforms (iOS has `--onboarding-step`; Android needs the same) and is added to `Tools/parity_shots.sh`.

**Could have (owner decisions)**

18. **The coach reads and proposes settings** (D14). A read-only tool for non-health preferences (units,
    language, tiles), so "how do I change X" can say what X is set to now. Later a `propose_settings_change`
    the wearer confirms, like `propose_plan` ("put sleep first on my Today").
19. **The Mac** (D15). The help hub is iPhone only today (`ForgeHelpView` is `#if os(iOS)`), though the articles
    are shared code. Either the Mac gets the hub, or the plan says it stays out.
20. **Cycle awareness in About you** (D16). Optional, only for the wearer who wants it, since it is sensitive.
    Otherwise it stays in Settings and is reached through its article.
21. **No screenshots in articles.** Ten languages on two platforms would go stale with every redesign;
    "Show me" with the outline does the job. Recorded here so it is not re-proposed.

## 6. Core and platform split

| Shared (Swift, linked into NoopCore) | iOS draws | Android draws |
|---|---|---|
| `HelpArticles.swift`, `SettingsMap.swift`, `HelpCatalog` search and coach clause, `AppGuide` (map, tool body) | `ForgeHelpView` (hub), new `ForgeHelpArticleView`, "?" buttons | `ForgeHelpPage.kt` (hub), new article page, "?" buttons |
| `OnboardingProgress` (step, picks, experience; save, resume), `OnboardingVersion`, reminder suggestions per priority | `OnboardingWizard` chapters, Today preview, coach step | `OnboardingScreen.kt` the same |
| `SetupChecklist` (items from state) | Today card, Help section | Today card, Help section |
| `CoachConnect` (options, key check, test request, PKCE, OpenRouter and ChatGPT sign-in URLs and exchanges, greeting prompt) | `ASWebAuthenticationSession`, loopback `NWListener`, key field | Custom Tabs, loopback `ServerSocket`, key field |
| On-device help assistant prompt and retrieval (top articles for a question) | Foundation Models session | ML Kit Prompt API (Gemini Nano) |
| `CoachTool.appHelp` and its handler | (none) | (none) |

New JNI ops: `help.article`, `help.map`, `setup.checklist`, `setup.dismiss`, `onboarding.progress.get/set`,
`onboarding.reminders`, `coach.connect.options`, `coach.connect.test`, `coach.connect.oauthStart/Finish`. New
screens get their `screen-map.json` entries in the same commit (`--unmapped` lists misses).

## 7. Packages and order

Each package is one batch round (AGENT_RULES "Working method"): change, cheap checks, one checkpoint build on
the owner's Mac, both platforms before it counts as done, photo round at the end.

| Package | Content | Can be done in a cloud session | Needs the Mac |
|---|---|---|---|
| O0 | Owner decisions (section 10); English article outline reviewed | yes | no |
| O1 | Article model, `SettingsMap` move, ~70 English articles, help hub and article page on both platforms, coverage test in report mode | Python test, article texts, Kotlin | Swift build, StrandTests, photo |
| O2 | Coach app map, `get_app_help`, no-tool fallback, local answer, `COACH.md` | Swift written blind, NoopCore tests run on the Mac | `swift test`, a real chat |
| O3 | Wizard v2: chapters, resume, skip, experience, WHOOP switch, Today preview, reminders, done step, set up again, `OnboardingVersion` | Kotlin side, texts | Swift build, simulator walk-through |
| O4a | Coach connect step: key helper, test request, privacy level, style, first hello, OpenRouter sign-in | shared logic, Kotlin | iOS auth session, loopback spike, real keys |
| O4b | On-device help assistant (Foundation Models, Gemini Nano), after D12 | shared retrieval and prompt | a supported iPhone; testers with a supported Android phone |
| O4c | Sign in with ChatGPT and the Responses API path, only after OpenAI confirms a phone app may use the open-source path (D11) | shared logic | a ChatGPT account, real phone |
| O5 | Ready list, per-screen tips, "?" buttons, first-week line in the list | Kotlin, shared logic | Swift build, photo |
| O6 | Translations of everything above (nine languages), coverage test strict, label anchors, change gate, skill, AGENT_RULES section, release lines, `docs/HELP.md` generator | yes, all of it | final `Tools/local-tests.sh` |
| C | Photo round of every onboarding page and the help hub on iOS and Android, one fix pass, `local-tests.sh`, push on the owner's yes | no | yes |

Order: O0, then O1 and O6's test in report mode together (the test shows what O1 must write), then O2, O3,
O5, O4a, then O6 strict and C. O4b and O4c follow when their decisions are taken; neither blocks the rest.

## 8. Verification

- Swift: `swift test` in `Packages/NoopCoreJNI` (articles complete, clause lists every page and article, tool
  returns each article, checklist items from state, progress save and resume, reminder suggestions per
  priority, OAuth URL and exchange parsing with fixtures). StrandTests for iOS routing of every `HelpTarget`.
- Python: the new coverage, anchor and gate tests, `test_help_wording.py` extended to the new source files,
  `i18n_audit.py --ci origin/main`, `test_singular_blind_strings.py`, `check_platform_parity.py --check-map`.
- Android: `./gradlew compileFullDebugKotlin` and `testFullDebugUnitTest`; a JVM test that every onboarding page
  and help target is handled.
- By hand on the Mac: a fresh install walk-through on one simulator, killed mid-way and resumed; every chapter
  skipped; "Set up again" for each chapter; a coach connected by key and by OpenRouter; a question "how do I
  change my heart rate zones" answered with steps and a working "Show me".
- App-target Swift is reported as compiled under the local Xcode, not the pinned one (AGENT_RULES). Watch the
  known gap: no type named `State`, `Binding` or `Environment` nested in a view. The new `OnboardingProgress`
  must not be a nested `State` enum.

## 9. Risks

- **Translation volume** (about 4,500 strings). Mitigation: write once, review German first, translate in one
  pass with the wording test as the gate.
- **A longer wizard loses people.** Mitigation: chapters with a time estimate, conditional steps (WHOOP switch
  only for switchers), skip everywhere, resume, and the ready list as the safety net. Count the steps that are
  shown to a new wearer who skips nothing: the aim is no more than today's 15 plus the experience and coach steps.
  The additions from 5.8 are rows on existing pages (language on Welcome) or shown only when they apply (WHOOP
  switch, sleep schedule, Android background permissions, the restore branch, which is shorter).
- **Prompt size.** The app map adds about 2,000 tokens per request, cached. Mitigation: titles only in the map,
  steps through the tool, and the no-tool fallback sends only three articles.
- **False alarms from the gate.** It looks at inventories, not at every edit; the `Help:` line costs one sentence.
- **Credentials.** OAuth and key handling go through the existing key store; nothing is logged; the test request
  sends no health data.
- **Sign-in programmes move.** Sign in with ChatGPT is a preview with its own limits, and the terms of every
  provider can change. Mitigation: each path is one option among several, behind its own package, and the
  pasted key always remains.
- **Loopback redirects on phones.** Both sign-ins redirect to `127.0.0.1`; whether the app receives that while
  the sign-in sheet is in front is unproven on iOS and Android. Mitigation: a spike before O4a's sign-in, and
  OpenRouter's one-time code as the fallback.
- **Trademark and tone** on the WHOOP switch page: explains what differs from the WHOOP app in words, no logos, in
  the voice of the existing `whoopApp` warning (owner decision D4).

## 10. Owner decisions (all taken as recommended, 2026-12-08)

| # | Question | Recommendation |
|---|---|---|
| D1 | Articles as a Swift literal table or as a data file (JSON) with the catalogue keyed by its English text | Swift table: existing tooling works unchanged |
| D2 | Merge Quick guide, Guides and FAQ into one Help page | Yes |
| D3 | Experience question with three answers, changing how much is explained | Yes |
| D4 | WHOOP switch page for people coming from the WHOOP app (what differs, not a name list) | Yes, text only |
| D5 | Coach step in the onboarding, and which connection paths (see section 11) | Yes: key helper and OpenRouter sign-in first (O4a); on-device and ChatGPT as their own packages |
| D6 | Ready list as a card on Today (how long: until done, dismissed, or 21 days) | Yes |
| D7 | Existing wearers see new setup chapters once in the ready list, never as a forced wizard | Yes |
| D8 | Label anchors strict on Android translations from the start, or report first | Report first |
| D9 | Change gate blocking in the commit hook, or CI only | Hook and CI, as the parity gate |
| D10 | First-visit tips beyond Today | Yes, with the existing brake |
| D11 | Ask OpenAI whether a build-from-source phone app may use the open-source "Sign in with ChatGPT" path (the owner writes; an agent drafts the question) | Yes, before any O4c work |
| D12 | On-device help assistant (answers about the app with no key, on supported phones). The on-device coach stays deferred (2026-07-23) | Yes, after O2 |
| D13 | Carry the Forge Today tiles and the onboarding answers in the `.noopbak` whitelist, so a restore keeps them | Yes, as new keys |
| D14 | Coach reads non-health settings, and later proposes settings changes the wearer confirms | Read now, propose later |
| D15 | Help hub and articles on the Mac too | Yes, the code is shared |
| D16 | Cycle awareness offered in the About you chapter | No, keep it in Settings with an article |

## 11. Research notes (2026-12-08)

Web research run alongside this plan. Vendor case studies and benchmark reports are marked as such; nothing
here is a controlled study of this app's audience.

**Onboarding patterns and evidence**

- Apple's onboarding guidance: keep it brief, put off setup that is not essential, ship sensible defaults, prefer
  context-specific tips near the feature over one long flow, and never present a skipped step again on launch
  but keep it easy to find later
  ([HIG Onboarding](https://developer.apple.com/design/human-interface-guidelines/onboarding)). That is the shape
  of this plan: a wizard that sets things, a ready list for what was skipped, tips in place.
- Health and fitness apps have the longest onboarding of any category, 35.8 screens on average in a study of
  1,460 flows (descriptive, not performance data)
  ([Mobbin](https://mobbin.com/blog/the-long-onboarding-a-study-of-1-460-flows)). The 16 to 17 steps planned
  here are well under that.
- A short quiz that made Headspace's first course feel chosen for the person doubled course starts (about 31 %
  to 63 %), although everybody got the same course
  ([Irrational Labs](https://irrationallabs.com/case-studies/headspace-doubled-course-starts/)). Supports the
  priorities and experience questions, as long as each answer visibly changes something.
- Calm asked for a daily reminder right after the first session: about 40 % set one, against under 1 % who
  found it in Settings, and those users stayed about three times as often (vendor case study,
  [Amplitude](https://www.amplitude.com/case-studies/calm)). Supports the reminders chapter.
- Duolingo: skippable soft walls did better than hard walls, and moving sign-up later raised daily users by
  about 20 % ([First Round](https://review.firstround.com/the-tenets-of-a-b-testing-from-duolingos-master-growth-hacker)).
  Supports "skip anything".
- Product tours: average completion 33.5 %, tours started by the person from a checklist 64 %
  ([Chameleon 2024](https://www.chameleon.io/benchmark-report-24)); seven or more steps finish markedly less
  often than four to six ([UserGuiding](https://www.userguiding.com/blog/user-onboarding-stats/)). Keep the tour
  at four steps and offer it from the ready list and Help.
- Setup checklists are finished by about 19 % on average, median 10 %
  ([Userpilot](https://userpilot.com/blog/?p=197841)); a card that starts partly filled is finished more often
  (endowed progress, [Nunes and Drèze 2006](https://ideas.repec.org/a/oup/jconrs/v32y2006i4p504-512.html)).
  Hence a short ready list, computed from state, with what the wizard did already ticked.
- Apple's Health Checklist and the "Finish setting up" banner in iOS Settings are the same idea at system level
  ([Apple](https://support.apple.com/104997)).
- Baseline messaging elsewhere: WHOOP calibrates for a few days, Oura 2 to 4 weeks, Garmin's HRV status 3 weeks,
  Bevel 2 to 6 weeks ([Oura](https://support.ouraring.com/hc/en-us/articles/360058599753),
  [Garmin](https://www8.garmin.com/manuals/webhelp/GUID-5D183A14-BB43-4A9B-B441-5F824214CE40/EN-US/GUID-9282196F-D969-404D-B678-F48A13D8D0CB.html),
  [Bevel](https://help.bevel.health/en/articles/11257601)). Athlytic skips it by reading the history from Apple
  Health first ([Athlytic](https://athlyticapp.helpscoutdocs.com/article/13-getting-started)).
- Assistants grounded on their own help: Amplitude's answers from its docs, links the articles it used and can
  start in-app guides ([Amplitude](https://amplitude.com/docs/assistant)); Microsoft's Assist answers only from
  its support articles ([Microsoft](https://support.microsoft.com/en-us/topic/assist-service-responsible-ai-faq-8a441a12-563c-4d66-bb1c-b43b904804b3)).
  The coach's "Show me" and the article it names are the same pattern. No mobile health app with an offline,
  searchable help centre was found; this would be a first.

**Connecting an AI provider**

- **Sign in with ChatGPT**: launched around 2 October 2026. Go, Plus, Pro and Business plans can spend their
  allowance in other apps with a weekly cap per app; the app sees none of the person's conversations
  ([OpenAI help](https://help.openai.com/en/articles/20001542-using-your-chatgpt-plan-in-other-apps-and-sites)).
  Commercial apps go through an interest form and review
  ([client id](https://developers.openai.com/siwc/request-client-id)); open-source, locally run apps have their
  own path: the app registers itself per user, PKCE with no secret, a loopback redirect to `127.0.0.1`, calls to
  `/v1/responses` with `store: false` and streaming, preview limits
  ([overview](https://developers.openai.com/siwc/token-sharing-open-source),
  [sign-in](https://developers.openai.com/siwc/token-sharing-open-source/sign-in),
  [inference](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference),
  [limits](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations)). The mobile guide
  covers sign-in for identity only ([native mobile](https://developers.openai.com/siwc/native-mobile)); whether a
  phone app may use the open-source plan path is **not confirmed** (decision D11). Reusing the Codex command
  line's client id is undocumented and unnecessary now.
- **Claude subscriptions**: Anthropic forbids third-party apps from offering a Claude.ai login or using Free,
  Pro, Max or Ultra plan credentials ([Anthropic](https://code.claude.com/docs/en/legal-and-compliance)). API
  keys only.
- **Google**: no official way for an app to use a person's Google AI subscription (forum answer, not confirmed
  as Google staff); Gemini API OAuth needs a Cloud project and review
  ([AI Studio OAuth](https://aistudio.google.com/docs/oauth)); the free tier allows Google to use prompts with
  human review ([terms](https://ai.google.dev/terms)).
- **OpenRouter**: OAuth PKCE with no client registration, returning a key the person controls, with optional
  spending limit, expiry and label; callbacks must be https or `localhost`/`127.0.0.1`, and a one-time code works
  without a callback ([OAuth](https://openrouter.ai/docs/guides/overview/auth/oauth),
  [API](https://openrouter.ai/docs/api/api-reference/oauth/create-authorization-code)).
- **On the device**: Apple Foundation Models on iPhone 15 Pro, iPhone 16 and later (16 languages, about 4,000
  tokens in iOS 26, 4,000 to 8,000 in iOS 27, tool calling)
  ([Apple](https://support.apple.com/en-gb/121115),
  [WWDC26](https://developer.apple.com/videos/play/wwdc2026/241/)); Apple's larger cloud model needs an App
  Store entitlement and does not fit a sideloaded build
  ([PCC](https://developer.apple.com/private-cloud-compute/)). Gemini Nano through the ML Kit Prompt API is
  still beta, about 4,000 tokens, foreground only, on Pixel 9 and later, recent Galaxy, OnePlus and Xiaomi
  phones, not with an unlocked bootloader
  ([ML Kit](https://developers.google.com/ml-kit/genai/prompt/android)).

## Appendix A: article outline (about 70)

Sections and topics; ids in brackets are today's topics, kept as they are.

- **Getting started**: Your first week and why numbers are missing [firstDays]; The ready list; Set up again;
  Where help is; Coming from the WHOOP app; Demo and import without a strap.
- **Today**: Change your Today tiles [editTiles]; Charge, Rest and Effort [rings]; The advice for today
  [todayAdvice]; Momentum [momentum]; The bell [bell]; Sick, injured or on a break [status]; Add an entry
  [logEntry]; Every tile explained (one article per tile family: sleep, heart, load, energy and food, body,
  coach note, live heart, strap); Today cards: water and journal.
- **Your strap and devices**: Wear, charge and sync [strapWearCharge]; When it does not connect
  [strapNotConnecting]; Why not the WHOOP app [whoopApp]; Pair another strap or a heart rate belt; Share your
  heart rate with a bike, Zwift or a gym; Battery and recording; Strap actions: double tap and buzzes; Steps and
  step correction; The Apple Watch app (iOS).
- **Sleep**: Correct a night [fixNight]; Alarms and the smart alarm; Wind-down and bedtime; Naps; Sleep debt.
- **Your values**: HRV and resting heart rate [hrvRestingHR]; Heart rate zones and max heart rate; VO₂max and
  fitness age; AgeLess; Stress; Breathing rate and blood oxygen; Trends and the weekly report; What works;
  Calculations: day start, HRV window, sleep stages; If scores look wrong (score repair).
- **Training**: Start and record a workout [startWorkout]; Strength sessions, sets and rest timer; Training load;
  Plans and the next session; Live workout screen; Bring in workouts from Apple Health or Hevy [importWorkouts];
  Exercise media.
- **Body, food and cycle**: Weight and body measurements; Food and nutrition; Energy and the energy plan; Water;
  Caffeine; Journal; Cycle awareness.
- **Goals and coach**: Set a goal [setGoal]; Goal journey and badges; Connect the coach and ask it [coach];
  Coach privacy levels; Coach memory; Coach style and check-ins; What the coach costs.
- **Settings**: Profile; Language, units and week start; Appearance: theme, background, charts, motion;
  Notifications and wrist alerts; Siri and Shortcuts (iOS); Lab and experimental features.
- **Your data and help**: Backup and restore [backup]; Import your history [importHistory]; Apple Health or
  Health Connect; Storage and clean up; Report a problem [reportProblem]; Test Centre and the strap log;
  Privacy: what stays on the phone; Updates and re-signing (iOS sideload).

## Appendix B: draft of the agent skill

```markdown
---
name: help-and-onboarding
description: Keep NOOP's help articles, onboarding and the coach's app guide in step with the app. Use when a
  change adds, removes, renames or moves a screen, a Settings section or control, a Today tile, an onboarding
  step, a "Show me" target or a coach capability, and before a release (help audit).
---

1. Run `python3 Tools/help_impact.py --files <changed files>` (or `--range origin/main..HEAD`). It prints the
   articles, onboarding chapters, ready list items and tour steps that touch those files.
2. For each one, read the article in `Strand/Help/HelpArticles.swift` against the changed code. Fix steps,
   labels (`labels:` must match the button text exactly), `covers`, `screens`, `target`.
3. A new Settings section, tile, screen or target needs an article or an entry in `HELP_EXEMPT` with a reason.
   A new feature a new wearer must set up asks: does it need an onboarding step, a ready list item or a tip?
   Prefer a ready list item over a new wizard step.
4. Write to docs/fork/COPY_GUIDE.md. Add all nine languages (COPY_GUIDE "Process").
5. Run: `cd Tools && python3 -m unittest test_help_coverage test_help_wording`, `python3 Tools/i18n_audit.py
   --ci origin/main`, `python3 Tools/check_help_freshness.py --commit-msg <msg file>`; on the Mac also
   `swift test` in `Packages/NoopCoreJNI`.
6. If nothing in the help needs to change, say why in a `Help:` line in the commit message. If it must wait,
   write `Help-follow-up: <what>`; a later commit closes it with `Help-closes: <sha>`.

Help audit (before a release): run `help_impact.py --since <last release tag>`, read every named article
against the code and the latest photo round, and write the findings to docs/fork/help/AUDIT-<version>.md.
`check_help_freshness.py --debt --strict` must pass.
```

## Appendix C: draft section for AGENT_RULES.md

```markdown
## Help, onboarding and the coach's app guide stay current

Every explanation the app gives lives once, in `Strand/Help/HelpArticles.swift`, and the help page, tour, tips,
ready list, onboarding and the coach read it from there. A change that adds, removes or renames a screen,
Settings section, Today tile, onboarding step or help target updates the articles and, where a new wearer has
to set it up, the onboarding or the ready list, in the same commit, or carries `Help: <why nothing>` or
`Help-follow-up: <what>`. `Tools/check_help_freshness.py` checks this in the commit hook and in CI;
`Tools/test_help_coverage.py` checks that every section, tile, screen group and target is covered and that every
label an article names still exists. Follow the `help-and-onboarding` skill. Before a release,
`check_help_freshness.py --debt --strict` passes and the help audit is written.
```

## Appendix D: draft question to OpenAI (decision D11)

For the owner to send from the project's account; nothing personal in it. An agent does not send it.

```text
Subject: Sign in with ChatGPT, open-source path, from a native phone app

We maintain an open-source, build-from-source companion app for heart rate straps on iOS and Android
(PolyForm Noncommercial licence, no server, no accounts, no telemetry; everything runs on the phone). We would
like to let people use their own ChatGPT plan for the app's optional coach through the open-source token
sharing path (dynamic client registration, PKCE, loopback redirect), instead of pasting an API key.

1. May a native iOS or Android app that is built from source and sideloaded (not in an app store) use the
   open-source path, or is that path limited to desktop and locally hosted apps?
2. If it may: is a loopback redirect to 127.0.0.1 from an in-app browser session (ASWebAuthenticationSession,
   Android Custom Tabs) the expected way, or is there a mobile variant?
3. If it may not: is a mobile app of this kind eligible for the partner programme, given it has no server
   and no company behind it?

The coach sends health data only when the person turns sharing on, and uses store: false.
```

