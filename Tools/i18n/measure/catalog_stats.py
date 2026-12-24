#!/usr/bin/env python3
"""Per catalogue and language: missing entries, states, and values identical to the English text (echoes).

Read-only. Unlike `Tools/i18n_audit.py`, an echo here is compared with the English VALUE and includes plural
variations, so the numbers are a little higher than the audit's. Usage: python3 Tools/i18n/measure/catalog_stats.py
"""
from __future__ import annotations

import collections
import re

from _common import CATALOGS, TARGET_LANGS, english_value, has_words, leaves, load_strings

for rel in CATALOGS:
    strings = load_strings(rel)
    print(f"== {rel} ({len(strings)} keys)")
    for lang in TARGET_LANGS:
        missing = echo = total = 0
        states: collections.Counter = collections.Counter()
        for key, entry in strings.items():
            if entry.get("shouldTranslate") is False or not re.search(r"[A-Za-z]", key):
                continue
            total += 1
            unit = (entry.get("localizations") or {}).get(lang)
            if not unit:
                missing += 1
                continue
            source = english_value(key, entry).strip()
            for state, value in leaves(unit):
                states[state] += 1
                if value.strip() == source and has_words(source):
                    echo += 1
        print(f"  {lang:7} keys={total} missing={missing} states={dict(states)} echoes={echo}")
