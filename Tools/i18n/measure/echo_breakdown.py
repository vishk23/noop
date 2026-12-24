#!/usr/bin/env python3
"""Echoes in the main catalogue by the audit's own rule, split into active and `stale` keys, with examples.

Read-only. Usage: python3 Tools/i18n/measure/echo_breakdown.py [lang-for-examples]
"""
from __future__ import annotations

import collections
import random
import re
import sys

from _common import ROOT, load_strings

sys.path.insert(0, str(ROOT / "Tools"))
import i18n_audit  # noqa: E402

example_lang = sys.argv[1] if len(sys.argv) > 1 else "de"
strings = load_strings("Strand/Resources/Localizable.xcstrings")
per_lang: collections.Counter = collections.Counter()
by_state: collections.Counter = collections.Counter()
long_ones: collections.Counter = collections.Counter()
examples = []
for key, entry in strings.items():
    if not i18n_audit._has_translatable_words(key):
        continue
    for lang, unit in (entry.get("localizations") or {}).items():
        if lang == "en":
            continue
        su = unit.get("stringUnit") or {}
        if su.get("state") == "translated" and su.get("value") == key:
            per_lang[lang] += 1
            by_state[entry.get("extractionState", "auto")] += 1
            if len(re.findall(r"[A-Za-z]{2,}", key)) >= 3:
                long_ones[lang] += 1
            if lang == example_lang and entry.get("extractionState") != "stale":
                examples.append(key)
print("echoes per language:", dict(sorted(per_lang.items())))
print("by extraction state:", dict(by_state))
print("with 3+ words:", dict(sorted(long_ones.items())))
random.seed(4)
random.shuffle(examples)
print(f"active examples ({example_lang}):")
for key in examples[:25]:
    print("  ", key[:100])
