---
name: screen-review
description: Visual review of a page-capture run (artifacts/screens/<run>, from Tools/screens/capture_android.py, Tools/screens/run_ios.sh or the Android screens workflow). Splits the screenshots into batches, has cheap low-effort Haiku subagents check each batch against a fixed checklist (truncated or clipped text, overlaps, text off screen, empty cards, broken layout, wrong-language look, iOS vs Android differences), and merges their findings into one report per page id. Use when asked to review, check or look over captured screens or screenshots of the app's pages.
---

# Screen review

A run folder holds, for every page id of `docs/fork/pages.json`, platform and language, the page's visible texts
(`texts.json`) and one screenshot per scrolled viewport (`light-01.png`, ...). Layout: `Tools/screens/layout.py`.
This skill has cheap subagents look at the screenshots for **visual** problems only.

- **Privacy:** every screenshot comes from the demo seed (iOS `--demo-data`, the shared demo account the Android demo flavour seeds too):
  synthetic data, no personal data. Do not review screenshots from anywhere else with this skill.
- **Not the model's job:** English words on a translated screen. `Tools/i18n_screen_scan.py` finds them from the
  texts, for every language, exactly; a model looking at pictures would only add noise and miss some. Run the
  scan for all languages; run this visual review for de, ru, pl and one CJK language (zh) by default: German
  and Russian have the longest words and lines, Polish the longest plural forms, Chinese another script and line
  height. Add other languages only when asked.

## 1. Find the run

- Local: the folder `capture_android.py` or `run_ios.sh` printed (`artifacts/screens/<run>`).
- From CI: download the `screens-*` artifacts of an `Android screens` run into one folder
  (`gh run download <id> -p 'screens-*' -D artifacts/screens`), then rebuild the manifest:
  `python3 Tools/screens/layout.py --manifest artifacts/screens/android-<id>`.
- Check `manifest.json` exists and lists entries with `pngs`. Languages captured as text only have none.

## 2. Make the batches

```bash
cd Tools && python3 -m screens.review batches ../artifacts/screens/<run> --langs "de ru pl zh"
```

This writes `<run>/review/batches.json`: batches of at most 24 screenshots, each unit one page in one language
with the iOS and Android screenshots side by side when both were captured. Every batch lists
`absolute_images`. Pass `--langs all` or `--platforms android` to widen or narrow it.

## 3. One subagent per batch

Start one subagent per batch, in parallel, with **model `haiku` and low effort**. Use the prompt below as it
is, with the batch's JSON object (from `batches.json`) pasted where marked. One batch per subagent; never two
writers on one file: the orchestrating agent (you) saves each answer, the subagents write nothing.

```text
You review screenshots of a fitness app for visual defects. They come from demo data; nothing in them is
personal. Read every image listed in "absolute_images" below with the Read tool, then judge each unit (one
page in one language; "images" lists its screenshots per platform, in scroll order, consecutive screenshots
overlap). Check ONLY these, and name each finding by its key:

- `truncated`: text cut short (an ellipsis, a word broken off) where the whole text should fit
- `clipped`: glyphs or controls cut by the edge of their card, button or row
- `overlap`: elements drawn over each other (text over text, over an icon or a chart)
- `offscreen`: text or controls running past the screen edge
- `empty`: an empty or placeholder card (no content, a lone dash, a spinner or skeleton that never resolved)
- `layout`: misaligned columns, collapsed or huge gaps, wrapping that makes a line unreadable, text that
  cannot be read against its background
- `wrong-language-look`: the page as a whole does not look like the unit's language (another script, a whole
  block in another language). Do NOT report single English words or brand names: another tool does that.
- `platform-diff`: when a unit has both "ios" and "android" images, a section, card, control or value one
  platform shows and the other lacks, or a clearly different order. Ignore styling differences
  (fonts, colours, chart rendering, status bar) and different numbers in demo data.

Report only what you can see. When unsure, leave it out. A page with nothing to report gets an empty
"findings" list; every unit must appear in your answer. Answer with JSON only, exactly this shape:

{"batch": "<the batch id>",
 "pages": [{"page": "<page id>", "lang": "<lang>",
            "findings": [{"check": "<one key above>", "severity": "major|minor",
                          "platform": "ios|android|both", "image": "<the image path as listed in images>",
                          "where": "<which card or row, from the top>", "text": "<the affected text, if any>",
                          "description": "<one sentence>"}]}]}

major: a user cannot read or use something. minor: it looks wrong but everything can be read and used.

Batch:
<paste the batch object here>
```

Save each subagent's reply, unchanged, as `<run>/review/<batch id>.json` (for example `batch-03.json`).

## 4. Merge

```bash
cd Tools && python3 -m screens.review merge ../artifacts/screens/<run>
```

This checks every answer against the schema and against the batch it was sent (known check keys, severities,
platforms, only images and pages from that batch, every page answered) and writes `<run>/review/review.json`:
all findings by page id, counts per check, and a `problems` list. For each batch named in `problems`, start
the subagent once more; if it fails again, or a subagent says it could not decide, hand that batch to an Opus
subagent (docs/fork/AGENT_RULES.md, "Choosing models for agents") rather than guessing.

## 5. Report

Give the owner: the run, the languages and platforms reviewed, the counts per check, and the major findings
grouped by page id with the image path for each, then the minor ones in one line per page. Say which batches,
if any, have no valid answer. Put the scan's result (`scan-android.json` or a fresh
`python3 Tools/i18n_screen_scan.py <run>`) next to it as its own section, since that is where English text
shows up. Findings are a work list for one fix pass (AGENT_RULES "Photo rounds"): change nothing in the app
from this skill.
