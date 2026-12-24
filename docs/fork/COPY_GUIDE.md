# Copy guide: how NOOP Forge talks

Rules for every word a wearer reads: screen text, notices, notifications, release notes. Code comments and
docs follow `AGENTS.md` (neutral project voice) instead. When this guide and a translation disagree, the
English source is fixed first, then every language follows.

## Voice

- **Plain words over method names.** Say what a measure means for the wearer, not how it is computed:
  "how much your heart rate varies between beats", not "RMSSD". Keep only everyday units (km, kg or lb,
  h, min, bpm, %, kcal). A method name may sit behind an info symbol, never on the page.
- **Short.** One idea per sentence, two sentences per card at most. A figure the tile already shows is not
  repeated in the sentence under it.
- **Say what is true, not what is hoped.** A countdown is only shown for something that will happen; a
  verdict only when there is enough data, and the page says how much is missing otherwise.
- **Association, not cause.** Patterns in the wearer's own data are "goes with", never "causes".
- **No blame, no alarm.** "Not enough nights yet", not "You failed to wear the strap". Health words stay
  descriptive; NOOP does not diagnose.
- **No other products.** Screens never send anyone to another app to fix, pair or update a strap.
- **Second person, present tense, sentence case.** "Your Charge", "Log a meal". Titles in sentence case,
  except the score names below, which are proper names.

## Words

| English | German | Meaning and rule |
|---|---|---|
| Charge | Charge | Morning readiness score, 0 to 100. A proper name, never translated in German or French. |
| Effort | Effort | The day's load from movement and heart rate. Proper name. Use "load" for training load in general. |
| Rest | Rest | The night's sleep score. Proper name. Do not use for "rest day" (that is "rest day", "Ruhetag"). |
| Strap | Strap (der Strap) | The device on the wrist. German always says Strap, never Band or Armband. |
| Momentum | Momentum | The rolling list of what to do next. Proper name. |
| AgeLess | AgeLess | The body age estimate. Proper name, one word, capital L. |
| Journal | Tagebuch | The daily questions. German says Tagebuch on screen. |
| Timeline | Tagesverlauf | The day's events in order. |
| Trends | Trends | The page with ranges and changes over time. |
| What works | Was wirkt | Patterns between habits and scores. |
| Sleep debt | Schlafdefizit | Hours short of sleep need, carried over days. |
| Weight | Gewicht | Always in the wearer's unit (kg or lb), never kilograms only. |

Score names stay in English in German and French because they are the app's names for its own scores.
Every other language follows the existing catalog entry; change a translated term only together with all
its other uses in that language.

## Numbers and plurals

- A count beside a noun needs a plural form (`variations.plural` in the String Catalog, `<plurals>` on
  Android), also when today's ranges never reach one: "1 day", "2 days". `Tools/test_singular_blind_strings.py`
  counts the places that do not, and the count may only go down.
- Figures use the wearer's locale (decimal comma in German). Never build a number with a fixed `.`.

## Process

1. Write the English line by these rules.
2. iOS: a command-line build does not write new keys into `Localizable.xcstrings`. Take the exact keys
   from the build's `.stringsdata` files (one per source file under the DerivedData `Objects-normal`
   folder), append them to the catalog with Python `json` (`indent=2`, separators `(",", " : ")`, key order
   kept), and add all nine languages: de, es, fr, it, pl, pt-PT, ru, zh-Hans, zh-Hant. Mirror them into
   `Tools/translations/<lang>.json`. Android: the same meaning in `values*/strings.xml`.
3. Run `python3 Tools/i18n_audit.py --ci origin/main` and `cd Tools && python3 -m unittest test_singular_blind_strings`.
   Judge them by exit code, not by their last line.
