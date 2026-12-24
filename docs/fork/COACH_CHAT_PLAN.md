# Coach chat and coach settings overhaul (2026-12-08)

Owner request 2026-12-08: the chat looks dated, the coach's portrait does not show, and a modern AI chat's
usual functions are missing. Decisions from that conversation are recorded in `decisions.md` (voice
messages). Branch `feature/coach-chat` (worktree `.claude/worktrees/coach-chat`), target fork.

Engine work goes into `Strand/AI` (compiled into `NoopCoreJNI` for Android), so iOS and Android share it.
Each platform only draws the screens.

## A. Look

| # | Item | iOS | Android |
|---|---|---|---|
| A1 | Header: large portrait with name and status that shrinks into the bar on scroll | built | built |
| A2 | Bigger coach portrait beside each reply group, with the coach's name | built | built |
| A3 | Own questions on a calm tinted surface; accent only on Send; same width on both platforms | built | built |
| A4 | Icon row under a reply: copy, read aloud, thumbs, regenerate, look closer | built | built |
| A5 | Thinking: a status line naming what the coach reads, not dots in a bubble | built | built |
| A6 | Composer: one pill, plus on the left, microphone and Send on the right | built | built |
| A7 | Empty chat: portrait, greeting, four suggestion cards with symbols | built | built |
| A8 | "Jump to latest" button in long chats | built | built |

## B. Functions

| # | Item | Engine | iOS | Android |
|---|---|---|---|---|
| B1 | Photos in the chat (providers that read images) | built | built | built |
| B2 | Read aloud on the device, chosen voice | built | built | built |
| B3 | Voice messages: audio to the provider where it transcribes, on-device otherwise; transcript under the bubble | built | built | built |
| B4 | Thumbs up or down per reply, kept on the device | built | built | built |
| B5 | Topic for a chat (sleep, training, food, recovery) | built | built | built |
| B6 | Reply length per chat | built | built | built |
| B7 | Search inside the open chat | built | built | built |
| B8 | Edit an older question: a new chat branches off, the old one stays | built | built | built |
| B9 | Earlier versions of a regenerated reply ("1 of 2") | built | built | built |
| B10 | Reply to a passage of an answer (quote) | built | built | built |
| B11 | iOS keeps the half-typed draft | n/a | built | done before |
| B12 | Private chat: not saved, nothing remembered | built | built | built |
| B13 | Share a whole chat as text | built | built | built |
| B14 | Type ahead while the coach answers; the next question waits | built | built | built |

## C. Coach settings, regrouped on both platforms

1. Personality: identity, style preset with tone, length and emoji under it, own instructions.
2. Chat: voice messages, read aloud and voice, suggestions, chat summaries, keep chats for.
3. When the coach gets in touch: one main switch, brief, morning suggestion, check-in, plan reminders.
4. Memory: facts, correct and delete. Retrieval diagnostics move to the Test Centre.
5. Data and privacy: one level from Off to Expert, the areas under "Adjust", audio and photo switches,
   what was last sent.
6. Provider and model: key, model, background models, usage, what the provider understands (audio,
   images).

Moved out: Goal and journey (own page), banner and floating button (Today settings).
New: daily question limit, coach language, read-aloud voice, delete chats after a chosen time,
export all chats.

## State (2026-12-08)

"built" means written and compiled (iOS simulator, macOS and `compileFullDebugKotlin`), not yet looked at on a
real phone. Known differences on Android: a voice message is sent without a transcript of the phone's own (Android
cannot run its recogniser and a raw recording at once), so it needs a provider that transcribes, which is the only
case the button shows; the empty chat shows topic chips and the suggestion chips, not the iOS start cards.

The iOS simulator photo round is done (chat, header menu, settings hub and its pages); it fixed the jump to the
latest reply, the header title fade, a doubled description on the proactive and reply-length cards, and nine
preset and reply-length words that never reached the catalogue. The Android APK and its photo round are open.

## Order

1. Engine (B1, B3, B4, B5, B6, B8, B9, B12, B13, B14), with `swift test` where the package covers it.
2. iOS look (A) and functions (B) in `CoachView`.
3. iOS settings (C).
4. Android in one pass, then one APK.
5. i18n, `Tools/` tests, one iOS simulator build and one Android build, photo round side by side.
