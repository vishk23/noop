#!/usr/bin/env python3
"""Find English on screens that should show another language (docs/fork/I18N_CI_PLAN.md §3.3), and text that
skipped every translation table in a pseudo-locale run (§3.2).

Reads the visible texts a capture wrote (Tools/screens: artifacts/screens/<run>/<platform>/<lang>/<page>/texts.json,
the same format from Android and iOS) and compares them with every English source the app has:

- Android resources (`res/values/*.xml`) and their translations (`values-<qualifier>/`);
- every String Catalog (`*.xcstrings`), English values and translations;
- the core's keys (`String(localized:)` in the shared Swift packages), which Android shows through the core's
  tables built from the catalogs, so a catalog text whose key the core uses is reported with origin `core`.

A visible text in language X is a finding when

- english-source: it equals an English source text (or fills one with placeholders, "3 days left" for
  "%lld days left") and is not also a translation into X of some other string;
- english-words: it contains a word of the English sources that no translation into X uses (so X says it
  differently), e.g. a composed sentence or a hard-coded literal;
- not-pseudo (en-XA on Android, en-pseudo on iOS): a word the pseudo-locale did not transform, which therefore
  came from no table: hard-coded, composed in code, or from the core without a table.

Exempt: words and texts the glossary keeps in English for X (docs/fork/i18n/glossary.json), echoes allowed
per key in Tools/i18n_allow.json, the screen-specific exemptions in Tools/screens/scan_allow.json, resources
marked translatable="false" and catalog entries with shouldTranslate=false, and text without letters.
The glossary and the allowlist are read tolerantly: when one is missing or unreadable the scan says so and
runs with what it has.

    python3 Tools/i18n_screen_scan.py artifacts/screens/<run>                 # every platform and language
    python3 Tools/i18n_screen_scan.py artifacts/screens/<run> --platform android --langs "de ru" --fail
    python3 Tools/i18n_screen_scan.py <run> --out report.json --suggest-allow  # entries to triage into scan_allow

Exit 1 with --fail when a finding is not covered by an exemption.
"""
from __future__ import annotations

import argparse
import datetime as _dt
import json
import re
import sys
import xml.etree.ElementTree as ET
from dataclasses import dataclass, field
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "Tools"))

from screens import languages, layout  # noqa: E402

ANDROID_CATALOG = "android/app/src/main/res"     # the catalog name Tools/i18n_audit.py gives Android
GLOSSARY = Path("docs/fork/i18n/glossary.json")
I18N_ALLOW = Path("Tools/i18n_allow.json")
SCAN_ALLOW = Path("Tools/screens/scan_allow.json")
CORE_PACKAGES = ("StrandCore", "StrandAnalytics", "StrandTraining", "StrandImport", "WhoopStore", "NoopCoreJNI")
SKIP_DIRS = {".build", "build", "DerivedData", "artifacts", "node_modules", ".git", ".gradle"}

# printf placeholders on both platforms, String Catalog substitutions, App Intents parameters (as the audit).
PLACEHOLDER = re.compile(
    r"%%|%#@\w+@|\$\{\w+\}"
    r"|%(?:\d+\$)?[-+ 0#']*(?:\d+|\*)?(?:\.\d+|\.\*)?(?:hh|h|ll|l|q|z|t|j|L)?[@diuoxXfFeEgGaAcCsSp]"
)
SWIFT_INTERPOLATION = re.compile(r"\\\((?:[^()]|\([^()]*\))*\)")
LETTER = re.compile(r"[^\W\d_]")
WORD = re.compile(r"[^\W\d_]+(?:['’][^\W\d_]+)*")
ASCII_WORD = re.compile(r"(?<![^\W\d_])[A-Za-z]+(?![^\W\d_])")
URLISH = re.compile(r"\bhttps?://\S+|\b[\w.+-]+@[\w-]+\.[\w.]+\b|\b[\w-]+\.(?:com|org|net|io|app|dev)\b", re.I)
PSEUDO_BRACKETS = re.compile(r"\[[^\[\]]*\]")
MIN_WORD = 3
NATIVE_SHARE = 0.3        # see LangTable.native
# Used only when the glossary cannot be read, so a missing file does not turn every unit into a finding.
FALLBACK_KEEP = ["NOOP", "NOOP Forge", "WHOOP", "Oura", "HRV", "bpm", "BPM", "SpO2", "SpO₂", "OK", "ID", "kcal"]


def norm(text: str) -> str:
    return " ".join(text.split())


def fold(text: str) -> str:
    return norm(text).casefold()


def has_letters(text: str) -> bool:
    return bool(LETTER.search(PLACEHOLDER.sub(" ", text)))


def words(text: str) -> list[str]:
    return WORD.findall(text)


def skeleton(text: str) -> str:
    """A text with every placeholder (printf, catalog, Swift interpolation) as `%`, for comparing a Swift key
    with the catalog key the compiler derives from it."""
    text = SWIFT_INTERPOLATION.sub("%", text)
    text = PLACEHOLDER.sub("%", re.sub(r"%(\d+)\$", "%", text))
    return fold(text)


@dataclass(frozen=True)
class Source:
    origin: str        # android, catalog or core
    catalog: str       # ANDROID_CATALOG or the catalog's repo-relative path
    key: str
    english: str

    def describe(self) -> dict:
        return {"origin": self.origin, "ref": f"{self.catalog}::{self.key}", "english": self.english}


@dataclass
class Pattern:
    regex: re.Pattern
    source: Source | None


def make_pattern(text: str) -> tuple[str, re.Pattern] | None:
    """A text with placeholders as a regex over what the screen shows, and its anchor: the longest literal word,
    which a screen text must contain for the pattern to be tried. None when nothing literal is left to match."""
    if not PLACEHOLDER.search(text):
        return None
    parts = PLACEHOLDER.split(text)
    literal = " ".join(parts)
    candidates = [w for w in words(literal) if len(w) >= MIN_WORD]
    if not candidates:
        return None
    anchor = max(candidates, key=len).casefold()
    body = "(.+?)".join(r"\s+".join(re.escape(p) for p in part.split()) if part.strip() else
                        (r"\s*" if part else "") for part in parts)
    try:
        return anchor, re.compile(r"\s*" + body + r"\s*", re.I | re.S)
    except re.error:
        return None


def word_set(text: str) -> set[str]:
    return {w.casefold() for w in words(PLACEHOLDER.sub(" ", text))}


@dataclass
class LangTable:
    """What one language's translations look like, from its genuine translations (not echoes of their English).

    A word's standing in the language comes from the translation pairs, not from mere presence: translations
    that are partly English would otherwise make every English word look native. For each word, `stats` counts
    the pairs that keep it (in the English and in the translation), introduce it (only in the translation) and
    translate it away (only in the English). A word is native when it survives in at least NATIVE_SHARE of the
    pairs it appears in: "Training" and "App" in German are, "the", "today" and "left" are not."""
    texts: set[str] = field(default_factory=set)
    stats: dict[str, list[int]] = field(default_factory=dict)
    patterns: dict[str, list[Pattern]] = field(default_factory=dict)

    def add(self, english: str, value: str) -> None:
        self.texts.add(fold(value))
        en, tr = word_set(english), word_set(value)
        for w in en | tr:
            counts = self.stats.setdefault(w, [0, 0, 0])
            counts[0 if w in en and w in tr else 1 if w in tr else 2] += 1
        made = make_pattern(value)
        if made:
            self.patterns.setdefault(made[0], []).append(Pattern(made[1], None))

    def native(self, word: str) -> bool:
        kept, introduced, away = self.stats.get(word.casefold(), (0, 0, 0))
        present = kept + introduced
        return present > 0 and present >= NATIVE_SHARE * (present + away)


@dataclass
class Sources:
    english: dict[str, list[Source]] = field(default_factory=dict)
    patterns: dict[str, list[Pattern]] = field(default_factory=dict)
    vocab: set[str] = field(default_factory=set)
    fixed: set[str] = field(default_factory=set)                       # translatable=false, shouldTranslate=false
    tables: dict[str, LangTable] = field(default_factory=dict)         # by catalog language code (zh-Hans)
    by_ref: dict[tuple[str, str], list[str]] = field(default_factory=dict)
    core_skeletons: set[str] = field(default_factory=set)
    notes: list[str] = field(default_factory=list)

    def add_english(self, src: Source) -> None:
        text = norm(src.english)
        if not text or not has_letters(text):
            return
        self.english.setdefault(fold(text), []).append(src)
        self.by_ref.setdefault((src.catalog, src.key), []).append(text)
        self.vocab.update(w.casefold() for w in words(PLACEHOLDER.sub(" ", text)))
        made = make_pattern(text)
        if made:
            self.patterns.setdefault(made[0], []).append(Pattern(made[1], src))

    def add_translation(self, lang: str, english: str, value: str) -> None:
        if not value or not has_letters(value):
            return
        if fold(value) == fold(english):
            return        # an echo says nothing about how the language writes a word
        self.tables.setdefault(lang, LangTable()).add(english, value)

    def table(self, lang: str) -> LangTable:
        return self.tables.get(lang) or LangTable()


# --- reading the sources --------------------------------------------------------------------------------------

_ANDROID_UNESCAPES = {"n": "\n", "t": "\t", "'": "'", '"': '"', "@": "@", "?": "?", "\\": "\\"}


def android_unescape(raw: str) -> str:
    text = raw.strip()
    if len(text) >= 2 and text.startswith('"') and text.endswith('"'):
        text = text[1:-1]
    out, i = [], 0
    while i < len(text):
        ch = text[i]
        if ch == "\\" and i + 1 < len(text):
            nxt = text[i + 1]
            if nxt == "u" and re.fullmatch(r"[0-9A-Fa-f]{4}", text[i + 2:i + 6] or ""):
                out.append(chr(int(text[i + 2:i + 6], 16)))
                i += 6
                continue
            out.append(_ANDROID_UNESCAPES.get(nxt, nxt))
            i += 2
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def android_folder(folder: Path) -> tuple[dict[str, list[str]], set[str]]:
    """{resource name: displayed forms} of every string, plural and array in one values folder, and the names
    marked translatable="false"."""
    forms: dict[str, list[str]] = {}
    fixed: set[str] = set()
    for path in sorted(folder.glob("*.xml")):
        try:
            root = ET.parse(path).getroot()
        except ET.ParseError:
            continue
        for el in root:
            name = el.get("name")
            if not name or el.tag not in ("string", "plurals", "string-array"):
                continue
            if el.get("translatable") == "false":
                fixed.add(name)
            if el.tag == "string":
                values = ["".join(el.itertext())]
            else:
                values = ["".join(item.itertext()) for item in el.findall("item")]
            forms[name] = [android_unescape(v) for v in values]
    return forms, fixed


def load_android(sources: Sources, res: Path, rel: str, qualifiers: dict[str, str]) -> None:
    if not (res / "values").is_dir():
        sources.notes.append(f"no Android resources at {res}")
        return
    base, fixed = android_folder(res / "values")
    for name, values in base.items():
        if name in fixed:
            sources.fixed.update(fold(v) for v in values)
            continue
        for v in values:
            sources.add_english(Source("android", rel, name, v))
    for lang, qualifier in qualifiers.items():
        folder = res / f"values-{qualifier}"
        if not folder.is_dir():
            continue
        translated, _ = android_folder(folder)
        for name, values in translated.items():
            english = base.get(name)
            if not english or name in fixed:
                continue
            for i, v in enumerate(values):
                sources.add_translation(lang, english[min(i, len(english) - 1)], v)


def leaf_units(node, path: tuple[str, ...] = ()):
    if not isinstance(node, dict):
        return
    unit = node.get("stringUnit")
    if isinstance(unit, dict):
        yield path, unit
    for kind, variants in (node.get("variations") or {}).items():
        if isinstance(variants, dict):
            for name, sub in variants.items():
                yield from leaf_units(sub, path + (kind, name))
    for name, sub in (node.get("substitutions") or {}).items():
        yield from leaf_units(sub, path + ("substitutions", name))


def load_catalog(sources: Sources, path: Path, rel: str, langs: list[str]) -> None:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        sources.notes.append(f"{rel} unreadable: {exc}")
        return
    source_lang = data.get("sourceLanguage", "en")
    for key, entry in (data.get("strings") or {}).items():
        if not isinstance(entry, dict):
            continue
        localizations = entry.get("localizations") or {}
        english = {p: u.get("value", key) for p, u in leaf_units(localizations.get(source_lang))} or {(): key}
        if entry.get("shouldTranslate") is False:
            sources.fixed.update(fold(v) for v in english.values())
            continue
        origin = "core" if skeleton(key) in sources.core_skeletons else "catalog"
        for value in dict.fromkeys(english.values()):
            sources.add_english(Source(origin, rel, key, value))
        for lang in langs:
            for p, unit in leaf_units(localizations.get(lang)):
                if unit.get("state") in ("new", "needs_review") or not unit.get("value"):
                    continue
                en = english.get(p) or english.get(p[:-1] + ("other",) if p else ()) or english.get(()) or key
                sources.add_translation(lang, en, unit["value"])


def core_keys(packages: Path) -> set[str]:
    """Skeletons of every literal `String(localized:)` key in the shared core."""
    found: set[str] = set()
    pattern = re.compile(r'String\(\s*localized:\s*"((?:[^"\\]|\\.)*)"')
    for name in CORE_PACKAGES:
        folder = packages / name
        if not folder.is_dir():
            continue
        for path in folder.rglob("*.swift"):
            if SKIP_DIRS & set(path.parts) or "/Tests/" in path.as_posix():
                continue
            try:
                text = path.read_text(encoding="utf-8")
            except (OSError, UnicodeDecodeError):
                continue
            found.update(skeleton(m.group(1).replace('\\"', '"')) for m in pattern.finditer(text))
    return found


def catalogs(root: Path) -> list[Path]:
    out = []
    for path in sorted(root.rglob("*.xcstrings")):
        if not SKIP_DIRS & set(path.relative_to(root).parts):
            out.append(path)
    return out


def load_sources(root: Path = ROOT) -> Sources:
    sources = Sources()
    offered = languages.offered((root / languages.CATALOG.relative_to(languages.routes.ROOT)).read_text(encoding="utf-8"))
    apple_langs = [l.apple_code for l in offered if l.tag != "en"]
    qualifiers = {l.apple_code: l.android_qualifier for l in offered if l.tag != "en" and l.android_qualifier}
    sources.core_skeletons = core_keys(root / "Packages")
    load_android(sources, root / ANDROID_CATALOG, ANDROID_CATALOG, qualifiers)
    for path in catalogs(root):
        load_catalog(sources, path, path.relative_to(root).as_posix(), apple_langs)
    return sources


# --- exemptions ---------------------------------------------------------------------------------------------------

def _read_json(path: Path, label: str, notes: list[str]):
    if not path.is_file():
        notes.append(f"{label} ({path}) is missing; running without it")
        return None
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        notes.append(f"{label} ({path}) is unreadable ({exc}); running without it")
        return None


def _langs_of(value) -> set[str] | None:
    """None for every language ("*" or absent), else the set named."""
    if value in (None, "*", "all"):
        return None
    return {value} if isinstance(value, str) else set(value)


@dataclass
class Exemptions:
    keep: dict[str, set[str]] = field(default_factory=dict)        # lang -> spellings kept English ("*": every lang)
    keep_everywhere: set[str] = field(default_factory=set)         # kept in every language (the pseudo runs)
    echo: dict[str, set[str]] = field(default_factory=dict)        # lang -> folded English allowed to stand
    texts: list[tuple[set[str] | None, str]] = field(default_factory=list)
    patterns: list[tuple[set[str] | None, re.Pattern]] = field(default_factory=list)
    findings: list[dict] = field(default_factory=list)
    notes: list[str] = field(default_factory=list)
    _keep_re: dict[str, re.Pattern | None] = field(default_factory=dict)
    _echo_words: dict[str, tuple[set[str], set[str]]] = field(default_factory=dict)

    def echo_ok(self, code: str) -> tuple[set[str], set[str]]:
        """Folded English texts allowed to stand untranslated in `code`, and their folded words."""
        if code not in self._echo_words:
            texts = self.echo.get(code, set()) | self.echo.get("*", set())
            self._echo_words[code] = (texts, {w.casefold() for t in texts for w in words(t)})
        return self._echo_words[code]

    def kept(self, lang: str) -> set[str]:
        if lang in languages.PSEUDO:
            return self.keep_everywhere | self.keep.get("*", set()) | self.keep.get(lang, set())
        return self.keep.get("*", set()) | self.keep.get(lang, set())

    def keep_regex(self, lang: str) -> re.Pattern | None:
        if lang not in self._keep_re:
            spellings = sorted(self.kept(lang), key=len, reverse=True)
            self._keep_re[lang] = re.compile(
                r"(?<![^\W_])(?:" + "|".join(re.escape(s) for s in spellings) + r")(?![^\W_])") if spellings else None
        return self._keep_re[lang]

    def strip_kept(self, text: str, lang: str) -> str:
        text = URLISH.sub(" ", text)
        rx = self.keep_regex(lang)
        return rx.sub(" ", text) if rx else text

    def text_allowed(self, text: str, lang: str) -> bool:
        f = fold(text)
        if any((langs is None or lang in langs) and f == t for langs, t in self.texts):
            return True
        return any((langs is None or lang in langs) and rx.fullmatch(norm(text)) for langs, rx in self.patterns)

    def finding_allowed(self, finding: dict) -> dict | None:
        for entry in self.findings:
            if fold(entry.get("text", "")) != fold(finding["text"]):
                continue
            if entry.get("page", "*") not in ("*", finding["page"]):
                continue
            if entry.get("platform", "*") not in ("*", finding["platform"]):
                continue
            langs = _langs_of(entry.get("lang", "*"))
            if langs is not None and finding["lang"] not in langs:
                continue
            return entry
        return None


def load_exemptions(root: Path, sources: Sources, apple_langs: list[str]) -> Exemptions:
    ex = Exemptions()
    glossary = _read_json(root / GLOSSARY, "glossary", ex.notes)
    if glossary is None:
        ex.keep["*"] = set(FALLBACK_KEEP)
        ex.keep_everywhere = set(FALLBACK_KEEP)
    else:
        for raw in glossary.get("terms") or []:
            if not isinstance(raw, dict) or not isinstance(raw.get("term"), str):
                continue
            term = raw["term"]
            spellings = set(raw.get("spellings") or []) | {term}
            every = True
            for lang in apple_langs:
                rendering = raw.get(lang, raw.get("all"))
                alternatives = [a.strip() for a in str(rendering or "").split("|")]
                if "keep" in alternatives or any(a in spellings for a in alternatives):
                    ex.keep.setdefault(lang, set()).update(spellings)
                else:
                    every = False
            if every:
                ex.keep_everywhere.update(spellings)
    allow = _read_json(root / I18N_ALLOW, "echo allowlist", ex.notes)
    for raw in (allow or {}).get("echo") or []:
        if not isinstance(raw, dict):
            continue
        texts = sources.by_ref.get((raw.get("catalog"), raw.get("key")), [])
        for lang in (_langs_of(raw.get("lang", "*")) or set(apple_langs) | {"*"}):
            ex.echo.setdefault(lang, set()).update(fold(t) for t in texts)
    scan = _read_json(root / SCAN_ALLOW, "screen-scan exemptions", ex.notes) or {}
    for raw in scan.get("words") or []:
        # scan_allow names languages as the reports do (zh, en-XA); the kept words are keyed by catalog code.
        for lang in (_langs_of(raw.get("lang", "*")) or {"*"}):
            ex.keep.setdefault(lang if lang == "*" else table_lang(lang), set()).add(raw["word"])
    for raw in scan.get("texts") or []:
        ex.texts.append((_langs_of(raw.get("lang", "*")), fold(raw["text"])))
    for raw in scan.get("patterns") or []:
        try:
            ex.patterns.append((_langs_of(raw.get("lang", "*")), re.compile(raw["pattern"], re.S)))
        except re.error as exc:
            ex.notes.append(f"scan_allow pattern {raw.get('pattern')!r} is not a regex: {exc}")
    ex.findings = [f for f in scan.get("findings") or [] if isinstance(f, dict) and f.get("text")]
    return ex


# --- the scan ---------------------------------------------------------------------------------------------------

def table_lang(lang: str) -> str:
    """The catalog language code a screen language reads its translations from."""
    return languages.apple_code(lang)


def match_patterns(text: str, patterns: dict[str, list[Pattern]]) -> list[Pattern]:
    hits = []
    for anchor in {w.casefold() for w in words(text) if len(w) >= MIN_WORD}:
        for pat in patterns.get(anchor, ()):
            if pat.regex.fullmatch(text):
                hits.append(pat)
    return hits


def guess_origin(platform: str, srcs: list[Source]) -> str:
    origins = {s.origin for s in srcs}
    if not origins:
        return "runtime"
    if platform == "android":
        return "android" if "android" in origins else "core"
    if "core" in origins:
        return "core"
    return "catalog" if "catalog" in origins else "runtime"


def check_text(text: str, lang: str, platform: str, sources: Sources, ex: Exemptions) -> dict | None:
    """The finding for one visible text, or None."""
    shown = norm(text)
    if not shown or not LETTER.search(shown) or fold(shown) in sources.fixed or ex.text_allowed(shown, lang):
        return None
    if lang in languages.PSEUDO:
        return check_pseudo(shown, lang, platform, sources, ex)
    code = table_lang(lang)
    rest = ex.strip_kept(shown, code)
    if not LETTER.search(rest):
        return None
    table = sources.table(code)
    echo_ok, echo_words = ex.echo_ok(code)
    if fold(shown) in echo_ok:
        return None
    # Only a word this language translates away makes a finding; "Name", "Status" or "Training" in German are
    # also German, and a text made only of such words is fine whichever table it came from.
    foreign = [w for w in dict.fromkeys(words(rest)) if len(w) >= MIN_WORD and w.casefold() in sources.vocab
               and not table.native(w) and w.casefold() not in echo_words]
    if not foreign:
        return None
    srcs: list[Source] = []
    if fold(shown) not in table.texts and not match_patterns(shown, table.patterns):
        srcs = [s for s in sources.english.get(fold(shown), []) if fold(s.english) not in echo_ok]
        if not srcs:
            srcs = [p.source for p in match_patterns(shown, sources.patterns)
                    if p.source and fold(p.source.english) not in echo_ok]
    return {"kind": "english-source" if srcs else "english-words", "text": shown, "words": foreign,
            "origin": guess_origin(platform, srcs), "sources": [s.describe() for s in srcs[:5]]}


def check_pseudo(shown: str, lang: str, platform: str, sources: Sources, ex: Exemptions) -> dict | None:
    """In a pseudo-locale every table text is transformed (bracketed and accented on Android; doubled and
    accented on iOS). A plain ASCII word outside the brackets came from no table."""
    rest = PSEUDO_BRACKETS.sub(" ", shown)
    rest = ex.strip_kept(rest, lang)
    plain = [w for w in dict.fromkeys(ASCII_WORD.findall(rest)) if len(w) >= (2 if platform == "android" else MIN_WORD)]
    if not plain:
        return None
    srcs = sources.english.get(fold(rest), []) or [p.source for p in match_patterns(norm(rest), sources.patterns) if p.source]
    return {"kind": "not-pseudo", "text": shown, "words": plain, "origin": guess_origin(platform, srcs) if srcs else "runtime",
            "sources": [s.describe() for s in srcs[:5]]}


def scan_record(record: dict, sources: Sources, ex: Exemptions) -> list[dict]:
    lang, platform = record["lang"], record["platform"]
    if lang == "en":
        return []
    out = []
    for item in record.get("texts", []):
        finding = check_text(item.get("text", ""), lang, platform, sources, ex)
        if finding:
            finding.update(page=record["page"], platform=platform, lang=lang, where=item.get("first"),
                           bounds=item.get("bounds"), field=item.get("source", "text"))
            out.append(finding)
    return out


def iter_records(paths: list[Path]):
    for path in paths:
        if path.is_file():
            yield json.loads(path.read_text(encoding="utf-8"))
        else:
            for _rel, record in layout.iter_pages(path):
                if "error" not in record:
                    yield record


def scan(paths: list[Path], root: Path = ROOT, platforms: set[str] | None = None, langs: set[str] | None = None,
         sources: Sources | None = None) -> dict:
    sources = sources or load_sources(root)
    offered = languages.offered((root / languages.CATALOG.relative_to(languages.routes.ROOT)).read_text(encoding="utf-8"))
    ex = load_exemptions(root, sources, [l.apple_code for l in offered if l.tag != "en"])
    findings, allowed, pages, problems = [], [], 0, []
    for record in iter_records(paths):
        if (platforms and record.get("platform") not in platforms) or (langs and record.get("lang") not in langs):
            continue
        if record.get("same_as"):
            continue
        pages += 1
        for cap in record.get("captures", []):
            if cap.get("status", "ok") != "ok":
                problems.append({"page": record["page"], "platform": record["platform"], "lang": record["lang"],
                                 "appearance": cap.get("appearance"), "status": cap.get("status"), "error": cap.get("error")})
        for finding in scan_record(record, sources, ex):
            entry = ex.finding_allowed(finding)
            if entry:
                finding["allowed_by"] = entry.get("reason", "")
                allowed.append(finding)
            else:
                findings.append(finding)
    summary: dict[str, dict[str, int]] = {}
    for f in findings:
        per = summary.setdefault(f"{f['platform']}/{f['lang']}", {})
        per[f["kind"]] = per.get(f["kind"], 0) + 1
    return {
        "generated": _dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "inputs": [str(p) for p in paths],
        "notes": sources.notes + ex.notes,
        "pages_scanned": pages,
        "summary": summary,
        "findings": findings,
        "allowed": allowed,
        "capture_problems": problems,
    }


def suggest_allow(findings: list[dict]) -> list[dict]:
    """One scan_allow `findings` entry per distinct text and language, to triage: delete what is a real gap."""
    seen, out = set(), []
    for f in findings:
        key = (f["lang"], fold(f["text"]))
        if key in seen:
            continue
        seen.add(key)
        out.append({"text": f["text"], "lang": f["lang"], "page": "*", "platform": f["platform"],
                    "reason": f"TODO {f['kind']} ({f['origin']}) first seen on {f['page']}"})
    return out


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("paths", nargs="+", type=Path, help="run folders (artifacts/screens/<run>) or texts.json files")
    ap.add_argument("--root", type=Path, default=ROOT, help="repository whose sources and exemptions to read")
    ap.add_argument("--platform", choices=("ios", "android"), action="append", help="only this platform (repeatable)")
    ap.add_argument("--langs", default="", help="only these languages, e.g. 'de ru en-XA'")
    ap.add_argument("--out", type=Path, help="write the report as JSON here")
    ap.add_argument("--fail", action="store_true", help="exit 1 when a finding is not exempt")
    ap.add_argument("--max-print", type=int, default=60, help="findings printed per platform/language")
    ap.add_argument("--suggest-allow", action="store_true", help="print scan_allow entries for every finding")
    args = ap.parse_args(argv)

    report = scan(args.paths, root=args.root, platforms=set(args.platform) if args.platform else None,
                  langs=set(re.split(r"[\s,]+", args.langs.strip())) if args.langs.strip() else None)
    if args.out:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(json.dumps(report, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    for note in report["notes"]:
        print(f"note: {note}")
    for p in report["capture_problems"]:
        print(f"capture {p['status']}: {p['platform']}/{p['lang']} {p['page']} ({p['appearance']}): {p['error']}")
    by_group: dict[str, list[dict]] = {}
    for f in report["findings"]:
        by_group.setdefault(f"{f['platform']}/{f['lang']}", []).append(f)
    for group, items in sorted(by_group.items()):
        print(f"\n{group}: {len(items)} findings {report['summary'][group]}")
        for f in items[:args.max_print]:
            extra = f" words={','.join(f['words'])}" if f["words"] else ""
            print(f"  [{f['kind']}] {f['page']}: {f['text'][:120]!r} origin={f['origin']}{extra}")
        if len(items) > args.max_print:
            print(f"  ... {len(items) - args.max_print} more (see --out)")
    if args.suggest_allow:
        print(json.dumps(suggest_allow(report["findings"]), ensure_ascii=False, indent=1))
    print(f"\n{report['pages_scanned']} page captures scanned: {len(report['findings'])} findings, "
          f"{len(report['allowed'])} exempted by scan_allow, {len(report['capture_problems'])} capture problems")
    return 1 if args.fail and report["findings"] else 0


if __name__ == "__main__":
    sys.exit(main())
