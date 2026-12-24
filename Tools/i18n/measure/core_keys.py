#!/usr/bin/env python3
"""Every `String(localized:)` literal in the shared packages, matched against the Apple catalogues.

On Android the core translates through a table built from these catalogues (`buildCoreLocalization`), which takes only
plain `stringUnit` entries, so a key with plural variations stays English there. Read-only.
Usage: python3 Tools/i18n/measure/core_keys.py
"""
from __future__ import annotations

import collections
import re

from _common import ROOT, TARGET_LANGS, load_strings

catalog = {}
for rel in ("Strand/Resources/Localizable.xcstrings",
            "Packages/StrandDesign/Sources/StrandDesign/Resources/Localizable.xcstrings"):
    catalog.update(load_strings(rel))
keys = set(catalog)
PATTERN = re.compile(r'String\(\s*localized:\s*"((?:[^"\\]|\\.)*)"')
PLACEHOLDER = r"%(?:\d+\$)?(?:lld|llu|lf|f|@|\.\d+f|d)"


def literal_shape(raw: str) -> str:
    """The literal with each `\\(...)` replaced by NUL and escapes resolved."""
    out, i = "", 0
    while i < len(raw):
        if raw.startswith("\\(", i):
            depth, j = 0, i + 1
            while j < len(raw):
                depth += {"(": 1, ")": -1}.get(raw[j], 0)
                if depth == 0:
                    break
                j += 1
            out, i = out + "\x00", j + 1
            continue
        if raw[i] == "\\" and i + 1 < len(raw):
            out += {"n": "\n", "t": "\t"}.get(raw[i + 1], raw[i + 1])
            i += 2
            continue
        out, i = out + raw[i], i + 1
    return out


total = found = plural = 0
missing: collections.Counter = collections.Counter()
missing_examples = []
for path in ROOT.glob("Packages/*/Sources/**/*.swift"):
    package = path.relative_to(ROOT).parts[1]
    if package == "StrandDesign":
        continue
    for m in PATTERN.finditer(path.read_text(encoding="utf-8", errors="ignore")):
        total += 1
        lit = literal_shape(m.group(1))
        if "\x00" in lit:
            rx = re.compile("^" + re.escape(lit.replace("%", "%%")).replace("\x00", PLACEHOLDER) + "$", re.S)
            hits = [k for k in keys if rx.match(k)]
        else:
            hits = [lit] if lit in keys else []
        if not hits:
            missing[package] += 1
            missing_examples.append(f"{path.relative_to(ROOT)}: {lit[:80]!r}")
            continue
        found += 1
        locs = catalog[hits[0]].get("localizations") or {}
        if any("variations" in (locs.get(lang) or {}) for lang in TARGET_LANGS):
            plural += 1
print(f"literals: {total}, in a catalogue: {found}, with plural variations (English on Android): {plural}")
print("without a catalogue entry, per package:", dict(missing))
for line in missing_examples[:20]:
    print("  ", line)
