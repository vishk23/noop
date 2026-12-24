#!/usr/bin/env python3
"""Apply a filled translation work list to the String Catalogs and the Android resources.

The work list comes from `python3 Tools/i18n_audit.py --backlog-export <lang> --out <file>`: one item per
backlog entry (an echo or a missing translation), each with its English, the current value, the catalog
comment and the glossary hints. A translator (a person or an agent) fills in, per item, either

  "translation": "the text"          a string, or an object of forms for a plural or an array
                                     ({"plural.one": "...", "plural.few": "...", ...})
  "keep": {"kind": ..., "reason": ...}  the English is right in this language (a brand, a unit, a cognate);
                                     the item becomes an entry of Tools/i18n_allow.json

and leaves the rest null. This script then

  1. checks every filled item: the item still exists, a translation carries exactly the placeholders of
     its English (positional `%1$@` may move), it is not the English again, and its edges carry no
     whitespace that Android would strip; a `keep` has a known kind and a reason. Any problem stops the
     whole run before anything is written (`--skip-invalid` applies the good items and lists the rest);
  2. writes String Catalog values as Xcode does (`stringUnit` with state `translated`, two-space indent,
     `" : "`, new keys placed as the neighbouring keys are ordered), so the diff shows only the values;
  3. writes Android values-<q>/*.xml as text edits: the element's text is replaced in place, with AAPT
     escaping (`\\'`, `\\"`, `\\n`, `&amp;`, `&lt;`); a missing string is added before `</resources>` of the
     locale file matching the English one. An element holding markup (`<b>`, `<xliff:g>`) is refused;
  4. adds the `keep` items to Tools/i18n_allow.json;
  5. runs `i18n_audit.py --prune`, so the backlog loses the entries that no longer read English.

Usage: python3 Tools/i18n_apply.py WORKLIST.json [--dry-run] [--skip-invalid] [--no-prune]
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path
from xml.sax.saxutils import unescape as xml_unescape

sys.path.insert(0, str(Path(__file__).resolve().parent))
import i18n_audit as audit  # noqa: E402

ROOT = audit.ROOT
RES = ROOT / audit.ANDROID_CATALOG


class ApplyError(Exception):
    pass


# ---------------------------------------------------------------------------
# Checks
# ---------------------------------------------------------------------------

_POSITIONAL = re.compile(r"%(\d+)\$")


def placeholder_signature(text: str) -> list[str]:
    """The placeholders of a text as a sorted list, positions dropped: `%1$@ of %2$lld` and
    `%2$lld von %1$@` both give ['%@', '%lld']."""
    return sorted(_POSITIONAL.sub("%", p) for p in audit.PLACEHOLDER_PATTERN.findall(text))


def _forms(item: dict) -> dict[str, str]:
    """The item's translation as {variation: text}. A plain string is the item's own variation."""
    value = item.get("translation")
    if isinstance(value, str):
        return {item.get("variation", ""): value}
    if isinstance(value, dict) and all(isinstance(k, str) and isinstance(v, str) for k, v in value.items()):
        return dict(value)
    raise ApplyError("`translation` must be a string or an object of form -> text")


def _english_of(item: dict, variation: str) -> str:
    english = item.get("english")
    if isinstance(english, str):
        return english
    if isinstance(english, dict):
        if variation in english:
            return english[variation]
        if variation.startswith("plural."):
            return english.get("plural.other") or next(iter(english.values()), "")
    raise ApplyError(f"no English for form {variation!r}")


def check_item(item: dict, lang: str) -> list[str]:
    """What is wrong with one filled item; empty when it can be applied."""
    problems = []
    translation, keep = item.get("translation"), item.get("keep")
    if translation is not None and keep is not None:
        return ["both `translation` and `keep` are set; choose one"]
    if keep is not None:
        if not isinstance(keep, dict) or keep.get("kind") not in audit.ALLOW_KINDS:
            problems.append(f"`keep.kind` must be one of {sorted(audit.ALLOW_KINDS)}")
        if not isinstance(keep, dict) or not isinstance(keep.get("reason"), str) or len(keep["reason"].strip()) < 3:
            problems.append("`keep.reason` must say why the English is right in this language")
        return problems
    try:
        forms = _forms(item)
    except ApplyError as error:
        return [str(error)]
    android = item.get("catalog") == audit.ANDROID_CATALOG
    for variation, text in forms.items():
        try:
            english = _english_of(item, variation)
        except ApplyError as error:
            problems.append(str(error))
            continue
        where = f" [{variation}]" if variation else ""
        if not text.strip():
            problems.append(f"empty translation{where}")
            continue
        if placeholder_signature(text) != placeholder_signature(english):
            problems.append(f"placeholders differ from the English{where}: {placeholder_signature(english)} in "
                            f"{english!r}, {placeholder_signature(text)} in {text!r}")
        keep_case = lang in audit.LATIN_LANGS
        if audit._norm(text, keep_case) == audit._norm(english, keep_case) and audit._LETTER.search(
                audit.strip_placeholders(english)):
            problems.append(f"the translation{where} is the English again; use `keep` with a reason if that is "
                            f"right")
        if android and text != text.strip():
            problems.append(f"edge whitespace{where}: AAPT2 strips it; keep the joining space in code")
    return problems


# ---------------------------------------------------------------------------
# String Catalogs
# ---------------------------------------------------------------------------


def _insert(mapping: dict, key: str, value: object) -> object:
    """Add a key where Xcode would: in sorted position when the existing keys are sorted, else last."""
    if key in mapping:
        return mapping[key]
    keys = list(mapping)
    if keys == sorted(keys):
        items = list(mapping.items()) + [(key, value)]
        items.sort(key=lambda kv: kv[0])
        mapping.clear()
        mapping.update(items)
    else:
        mapping[key] = value
    return value


def set_catalog_value(catalog: dict, key: str, lang: str, variation: str, value: str) -> None:
    """Write one form: `variation` is the audit's path ("", "plural.one", "substitutions.x.plural.few")."""
    entry = (catalog.get("strings") or {}).get(key)
    if entry is None:
        raise ApplyError("the key is no longer in the catalog")
    localizations = entry.get("localizations")
    if localizations is None:
        localizations = _insert(entry, "localizations", {})
    node = localizations.get(lang)
    if node is None:
        node = _insert(localizations, lang, {})
    parts = variation.split(".") if variation else []
    if len(parts) % 2:
        raise ApplyError(f"cannot read the form path {variation!r}")
    for kind, name in zip(parts[0::2], parts[1::2]):
        if kind == "substitutions":
            group = node.get("substitutions") or _insert(node, "substitutions", {})
        else:
            variations = node.get("variations") or _insert(node, "variations", {})
            group = variations.get(kind) or _insert(variations, kind, {})
        node = group.get(name) or _insert(group, name, {})
    unit = node.get("stringUnit")
    if isinstance(unit, dict):
        unit["state"] = "translated"
        unit["value"] = value
    else:
        _insert(node, "stringUnit", {"state": "translated", "value": value})


# ---------------------------------------------------------------------------
# Android resources
# ---------------------------------------------------------------------------


def android_escape(text: str) -> str:
    """A display text as an Android resource value (the inverse of `i18n_audit.android_unescape`)."""
    out = (text.replace("\\", "\\\\").replace("&", "&amp;").replace("<", "&lt;")
           .replace("'", "\\'").replace('"', '\\"').replace("\n", "\\n").replace("\t", "\\t"))
    if out[:1] in ("@", "?"):
        out = "\\" + out
    if audit.android_unescape(xml_unescape(out)) != text:
        raise ApplyError(f"cannot write {text!r} as an Android resource")
    return out


def _element_pattern(tag: str, name: str) -> re.Pattern[str]:
    return re.compile(rf'(<{tag}\s+name="{re.escape(name)}"[^>]*>)(.*?)(</{tag}>)', re.S)


_TAG_OF = {"": "string", "plural": "plurals", "item": "string-array"}


def _android_tag(base_entry: audit.AndroidEntry | None, variation: str) -> str:
    if base_entry is not None:
        return base_entry.tag
    return _TAG_OF[variation.split(".")[0] if variation else ""]


def _replace_inner(inner: str, variation: str, value: str) -> str:
    """Replace one <item> inside a plurals or string-array body, or add a missing plural quantity."""
    kind, name = variation.split(".", 1)
    items = list(re.finditer(r"(<item\b[^>]*>)(.*?)(</item>)", inner, re.S))
    if any("<" in m.group(2) for m in items):
        raise ApplyError("the element holds markup; edit it by hand")
    if kind == "plural":
        for m in items:
            if re.search(rf'quantity="{re.escape(name)}"', m.group(1)):
                return inner[:m.start(2)] + value + inner[m.end(2):]
        indent = re.search(r"\n([ \t]*)<item", inner)
        pad = indent.group(1) if indent else "        "
        tail = inner.rstrip()
        closing_ws = inner[len(tail):]
        return f'{tail}\n{pad}<item quantity="{name}">{value}</item>{closing_ws}'
    index = int(name)
    if index >= len(items):
        raise ApplyError(f"the array has no item {index}")
    m = items[index]
    return inner[:m.start(2)] + value + inner[m.end(2):]


def _new_element(tag: str, name: str, forms: dict[str, str]) -> str:
    if tag == "string":
        return f'    <string name="{name}">{forms[""]}</string>\n'
    if tag == "plurals":
        body = "".join(f'        <item quantity="{v.split(".", 1)[1]}">{t}</item>\n' for v, t in forms.items())
        return f'    <plurals name="{name}">\n{body}    </plurals>\n'
    ordered = [forms[v] for v in sorted(forms, key=lambda v: int(v.split(".", 1)[1]))]
    return f'    <string-array name="{name}">' + "".join(f"<item>{t}</item>" for t in ordered) + "</string-array>\n"


class AndroidWriter:
    """Text edits on the values-<q> files of one language, written at the end."""

    def __init__(self, lang: str) -> None:
        if lang not in audit.ANDROID_LOCALE_DIRS:
            raise ApplyError(f"{lang} has no Android values folder in the picker (AppLanguage.kt)")
        self.folder = RES / audit.ANDROID_LOCALE_DIRS[lang]
        self.base = audit._android_base()
        self.texts: dict[Path, str] = {}

    def _text(self, path: Path) -> str:
        if path not in self.texts:
            self.texts[path] = (path.read_text(encoding="utf-8") if path.is_file()
                                else '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n</resources>\n')
        return self.texts[path]

    def _find(self, tag: str, name: str) -> tuple[Path, re.Match[str]] | None:
        for path in sorted(self.folder.glob("*.xml")) + [p for p in self.texts if not p.is_file()]:
            match = _element_pattern(tag, name).search(self._text(path))
            if match:
                return path, match
        return None

    def set(self, name: str, forms: dict[str, str]) -> None:
        base_entry = self.base.get(name)
        if base_entry is None:
            raise ApplyError("the key is no longer in values/")
        tag = base_entry.tag
        escaped = {v: android_escape(t) for v, t in forms.items()}
        found = self._find(tag, name)
        if found is None:
            if tag == "string" and "" not in escaped:
                raise ApplyError("a string takes a plain translation")
            path = self.folder / base_entry.file
            text = self._text(path)
            end = text.rfind("</resources>")
            if end < 0:
                raise ApplyError(f"{path.name} has no </resources>")
            self.texts[path] = text[:end] + _new_element(tag, name, escaped) + text[end:]
            return
        path, match = found
        inner = match.group(2)
        if tag == "string":
            if "" not in escaped:
                raise ApplyError("a string takes a plain translation")
            if "<" in inner:
                raise ApplyError("the element holds markup; edit it by hand")
            inner = escaped[""]
        else:
            for variation, value in escaped.items():
                inner = _replace_inner(inner, variation, value)
        text = self._text(path)
        self.texts[path] = text[:match.start(2)] + inner + text[match.end(2):]

    def write(self) -> list[Path]:
        for path, text in self.texts.items():
            path.write_text(text, encoding="utf-8")
        return sorted(self.texts)


# ---------------------------------------------------------------------------
# The run
# ---------------------------------------------------------------------------


def allowance(item: dict, lang: str) -> dict:
    entry = {"catalog": item["catalog"], "key": item["key"], "lang": [lang]}
    if item.get("variation"):
        entry["variation"] = item["variation"]
    entry["kind"] = item["keep"]["kind"]
    entry["reason"] = item["keep"]["reason"].strip()
    return entry


def apply(worklist: dict, dry_run: bool = False, skip_invalid: bool = False) -> tuple[int, list[str]]:
    """Apply one filled work list; returns (number of items applied, problems)."""
    lang = worklist.get("lang")
    if lang not in audit.LANGS:
        return 0, [f"unknown language {lang!r}; offered: {', '.join(audit.LANGS)}"]
    filled = [item for item in worklist.get("items") or []
              if item.get("translation") is not None or item.get("keep") is not None]
    problems: list[str] = []
    good: list[dict] = []
    for item in filled:
        found = check_item(item, lang)
        label = f"{item.get('catalog')} :: {item.get('key')!r}" + (
            f" [{item['variation']}]" if item.get("variation") else "")
        if found:
            problems.extend(f"{label}: {p}" for p in found)
        else:
            good.append(item)
    if problems and not skip_invalid:
        return 0, problems

    catalogs: dict[str, dict] = {}
    android: AndroidWriter | None = None
    allow_new: list[dict] = []
    applied = 0
    for item in good:
        label = f"{item['catalog']} :: {item['key']!r}"
        try:
            if item.get("keep") is not None:
                allow_new.append(allowance(item, lang))
            elif item["catalog"] == audit.ANDROID_CATALOG:
                android = android or AndroidWriter(lang)
                android.set(item["key"], _forms(item))
            else:
                path = ROOT / item["catalog"]
                if item["catalog"] not in catalogs:
                    if not path.is_file():
                        raise ApplyError("the catalog does not exist")
                    catalogs[item["catalog"]] = audit.load_catalog(path)
                for variation, text in _forms(item).items():
                    set_catalog_value(catalogs[item["catalog"]], item["key"], lang, variation, text)
            applied += 1
        except ApplyError as error:
            problems.append(f"{label}: {error}")
    if problems and not skip_invalid:
        return 0, problems
    if dry_run:
        return applied, problems
    for rel, data in catalogs.items():
        audit.write_catalog(ROOT / rel, data)
        print(f"wrote {rel}")
    if android is not None:
        for path in android.write():
            print(f"wrote {path.relative_to(ROOT)}")
    if allow_new:
        raw = json.loads(audit.ALLOW_PATH.read_text(encoding="utf-8")) if audit.ALLOW_PATH.is_file() else {}
        existing = raw.setdefault("echo", [])
        for entry in allow_new:
            if entry not in existing:
                existing.append(entry)
        existing.sort(key=lambda e: (e.get("catalog", ""), e.get("key", ""), json.dumps(e.get("lang"))))
        audit.write_allowlist(raw)
        print(f"added {len(allow_new)} allowance(s) to {audit.ALLOW_PATH.relative_to(ROOT)}")
    return applied, problems


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("worklist", help="a work list from `i18n_audit.py --backlog-export`, filled in")
    parser.add_argument("--dry-run", action="store_true", help="check and report, write nothing")
    parser.add_argument("--skip-invalid", action="store_true", help="apply the good items, list the rest")
    parser.add_argument("--no-prune", action="store_true", help="leave the backlog as it is")
    args = parser.parse_args(argv)
    worklist = json.loads(Path(args.worklist).read_text(encoding="utf-8"))
    applied, problems = apply(worklist, dry_run=args.dry_run, skip_invalid=args.skip_invalid)
    for problem in problems:
        print(f"  {problem}", file=sys.stderr)
    if problems and not args.skip_invalid:
        print(f"nothing written: {len(problems)} problem(s); fix them or pass --skip-invalid", file=sys.stderr)
        return 1
    print(f"{'would apply' if args.dry_run else 'applied'} {applied} item(s)"
          + (f", skipped {len(problems)} problem(s)" if problems else ""))
    if applied and not args.dry_run and not args.no_prune:
        return subprocess.run([sys.executable, str(Path(__file__).resolve().parent / "i18n_audit.py"),
                               "--prune"]).returncode
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
