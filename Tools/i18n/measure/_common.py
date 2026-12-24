"""Shared helpers for the read-only translation measurements in this folder (docs/fork/I18N_CI_PLAN.md §7)."""
from __future__ import annotations

import json
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[3]
TARGET_LANGS = ["de", "es", "fr", "it", "pt-PT", "pl", "ru", "zh-Hans", "zh-Hant"]
CATALOGS = [
    "Strand/Resources/Localizable.xcstrings",
    "StrandiOSWidgets/Localizable.xcstrings",
    "NOOPWatch/Localizable.xcstrings",
    "NOOPWatchComplications/Localizable.xcstrings",
    "Packages/StrandDesign/Sources/StrandDesign/Resources/Localizable.xcstrings",
    "StrandiOS/Resources/AppShortcuts.xcstrings",
]


def load_strings(rel: str) -> dict:
    return json.loads((ROOT / rel).read_text(encoding="utf-8"))["strings"]


def english_value(key: str, entry: dict) -> str:
    """The English text a key shows: its `en` value when the catalogue has one, else the key itself."""
    return (((entry.get("localizations") or {}).get("en") or {}).get("stringUnit") or {}).get("value", key)


def leaves(unit: dict):
    """Every (state, value) under a localization, plural variations and substitutions included."""
    if not isinstance(unit, dict):
        return
    if "stringUnit" in unit:
        su = unit["stringUnit"]
        yield su.get("state"), su.get("value", "")
    for variants in (unit.get("variations") or {}).values():
        for v in variants.values():
            yield from leaves(v)
    for v in (unit.get("substitutions") or {}).values():
        yield from leaves(v)


def has_words(text: str) -> bool:
    return bool(re.search(r"[A-Za-z]{3,}", text))
