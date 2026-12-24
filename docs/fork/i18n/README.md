# Translation gate

`Tools/i18n_audit.py` decides whether English can reach a translated screen through any way a static
check can see. CI runs `--ci <base>` (`.github/workflows/i18n-coverage.yml`) on every pull request and
every push to `main`; `--strict` is the same check over the whole tree with no base, and it also fails on
list entries that no longer match anything. The plan behind it is `docs/fork/I18N_CI_PLAN.md` (Q1, Q5, Ü9).

## What it checks

| Check | Fails when | Pre-existing cases live in |
|---|---|---|
| Languages | the language list cannot be read from `AppLanguageCatalog.offered` (Apple) or `AppLanguage.kt` (Android) | — |
| Coverage | a key has no translation in an offered language (every catalog, every `values-<q>` folder, all XML files merged) | `Tools/i18n_backlog.json` (`missing`) |
| Echoes | a translation reads exactly as its English value | `Tools/i18n_backlog.json` (`echo`) |
| Placeholders | a translation's placeholders differ from its English | — |
| Hardcoded literals | Compose text not read from resources; Swift text missing from its catalog | `Tools/i18n_audit_baseline.json` |
| Stale entries | Xcode marks an entry stale and no Swift source spells its key | `stale` in `Tools/i18n_allow.json` |
| Core | a `String(localized:)` key in a core package has no catalog entry; a plain English sentence in core source | `Tools/i18n_core_baseline.json` |
| Ratchets | a list above grew over the base, or still lists something that is fixed | — |

Every language either picker offers is hard-checked; there is no soft tier. A language offered on Apple
only (zh-Hant today) is checked on Apple and named in a note for Android.

## Echo rules

An echo is a translated form whose text equals the English **value** of the same form (not the key: the
score names' keys say `Charge`, their English says `Recovery`). Plural forms and array items are checked
one by one; a single word counts like a sentence. Before comparing, positional indices (`%1$@` is `%@`)
and runs of whitespace are ignored. In a Latin-script language the case must match too (German writes
"1 Minute" for "1 minute"); in another script case is ignored ("sauna" in Russian is English).

Not an echo:

- English with no letter once placeholders are removed: format-only strings, numbers, punctuation,
  symbols (`%@ · %lld`, `100%`, `—`);
- English made only of glossary terms that stay English in that language, plus placeholders and
  punctuation (`%lld bpm`, `WHOOP MG`, `HRV`);
- a form listed under `echo` in `Tools/i18n_allow.json`;
- an untranslated state (that is a coverage gap, reported there).

## Files

- **`docs/fork/i18n/glossary.json`**: per term and language a rendering, `"keep"` (stays English), or
  alternatives `a|b` while a choice is open; `all` is the value for every language not listed. `kind` is
  brand, unit, term, product, score or name; `spellings` lists the forms matched (case-sensitive, whole
  words). `"context": "score-name"` limits a term to the score names' sentences: Recovery, Strain and
  Sleep stay English there by default (owner, commit 049de67), and the words are translated elsewhere.
  `--glossary-report [lang]` lists translations that render a term another way; it never fails.
- **`Tools/i18n_allow.json`**: reasoned exceptions. `echo`: `{catalog, key, lang ("*" or a list),
  variation (optional), kind, reason}`, kind one of brand, unit, term, name, cognate, code, owner. A term
  that recurs belongs in the glossary instead. `stale`: a stale entry kept on purpose, with the reason.
  `core`: a core file whose English is not UI copy (`prompt`, `developer`, `data`, `table`).
- **`Tools/i18n_backlog.json`**: today's echoes and missing translations, one item per catalog, language,
  key and form. It may only shrink: a new echo fails, the gate fails while a fixed entry is still listed
  (`--prune` removes it), and growth over the base fails, so a removed entry cannot come back.
- **`Tools/i18n_core_baseline.json`**: English sentences in core source today, per file and literal
  (never line numbers), under the same may-only-shrink rule.

## Markers in core source

The core scan covers StrandCore, StrandAnalytics, StrandTraining, StrandImport and NoopCoreJNI, without
the `Shared/` symlinks into `Strand/` (the app scan covers those). A literal counts when it starts with a
capital letter and has three or more words. Left alone: `String(localized:)` keys (checked against the
catalog instead), catalog keys returned for the UI to translate, log and assertion calls, `comment:` and
`defaultValue:` arguments, and

- `// i18n: ignore <why>` on the literal's line or the line above;
- `// i18n: prompt|developer|data|table` alone on a line in the first 40 lines of a file, or the same as a
  `core` entry in `Tools/i18n_allow.json` when the file should not carry it.

## Android: lint and the pseudo-locale

- **Not text, not translated.** A string that never reaches the screen as words (a Compose animation
  label, a format of placeholders and punctuation such as `%1$s%%`, a model name) is `translatable="false"`
  in `values/` and appears in no `values-<q>/` folder; the audit then asks no language for it.
- **Lint** (`./gradlew lintFullDebug`, Android CI) runs only the translation checks, each an error, with no
  baseline: `MissingTranslation`, `ExtraTranslation`, `Untranslatable`, `StringFormatMatches`,
  `StringFormatInvalid`, `MissingQuantity`, `ImpliedQuantity` (the `lint {}` block in
  `android/app/build.gradle.kts`). It catches what the audit sees only in part: a placeholder whose type a
  translation changed, which crashes when the string is formatted, and plural forms a language needs.
  A text with a plain percent sign that is never formatted ("Recovery %, but ...") carries
  `formatted="false"` in `values/` and in every translation. CLDR gives es, fr, it and pt a `many` form
  for exact millions ("1 000 000 de jours"); no count in the app gets there, so those forms copy `other`,
  which is also what Android shows when the form is missing.
- **Pseudo-locale.** Debug builds offer en-XA (accented and padded) and ar-XB (mirrored). In en-XA the
  core's own text comes from `core-l10n/xa.l10n`, which `buildCoreLocalization` writes for debug builds
  with the same transform (`android/buildSrc`, `PseudoLocale`). On an en-XA screen, plain English is text
  that comes from no resource and no table: hard-coded or assembled at run time.

## Commands

```
python3 Tools/i18n_audit.py --ci origin/main         # what CI runs
python3 Tools/i18n_audit.py --strict                 # whole tree, no base, list entries must all match
python3 Tools/i18n_audit.py                          # report: coverage per catalog and the backlog per language
python3 Tools/i18n_audit.py --prune                  # drop fixed entries from every ratchet file (never adds)
python3 Tools/i18n_audit.py --backlog-export de --out de.json
python3 Tools/i18n_apply.py de.json [--dry-run]      # write the filled work list, then prune
python3 Tools/i18n_audit.py --glossary-report de
python3 Tools/i18n_audit.py --stale-report [--remove-stale]
```

`--seed-ratchets` rewrites the backlog and the core baseline from the tree. It adds entries, so CI rejects
the result unless the owner agreed to a reset.

## Translating the backlog

1. `--backlog-export <lang>` writes one item per backlog entry: the English (an object of forms for an
   Android plural or array), the current value, the catalog comment, the placeholders, the glossary terms
   it contains with their rendering, and whether it is a score-name sentence.
2. Fill `translation`, or `keep` with `{kind, reason}` when the English is right in that language.
3. `Tools/i18n_apply.py` checks placeholders, refuses a translation that is the English again or that
   Android would trim, and refuses markup it cannot edit safely. It writes the catalogs as Xcode does
   (values only), edits `values-<q>/*.xml` in place (adding missing strings to the file matching the
   English one), turns `keep` items into allowlist entries, and prunes the backlog.

## Not visible to the gate

Text composed at run time (a `+` suffix, `Text(String)` holding core text, a value read from a data
file), a core label shorter than three words, and any screen state reached only at run time. The gate
prints these limits on every run; the runtime screen scan (I18N_CI_PLAN.md §3.3) is what sees them.
