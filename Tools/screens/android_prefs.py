"""The Android app's own settings a capture writes before a cold start: the UI language and the first-run gates.

The demo build keeps both in `noop_prefs` (SharedPreferences): `noop.appLanguage` (`AppLanguagePrefs`), and the
accepted terms version, the onboarding flag and the last changelog seen (`NoopPrefs` in MainActivity.kt). A
capture writes what accepting the terms, finishing onboarding and choosing a language in Settings would write,
so every page opens straight from its start route; iOS does the same with `--demo-data` (the shared demo account) in a debug build. The
current versions are read from the Kotlin sources, so a terms or changelog bump needs no edit here.
"""
from __future__ import annotations

import re
import xml.etree.ElementTree as ET

from . import routes

MAIN = routes.ROOT / "android/app/src/main/java/com/noop/ui"
PREFS_FILE = "shared_prefs/noop_prefs.xml"
KEY_LANGUAGE = "noop.appLanguage"
KEY_TERMS = "noop.acceptedTermsVersion"
KEY_ONBOARDED = "noop.onboarded"
KEY_CHANGELOG = "noop.lastSeenChangelogVersion"


def _const(path, name: str) -> str:
    m = re.search(rf'const val {name}\s*=\s*"([^"]+)"', path.read_text(encoding="utf-8"))
    if not m:
        raise routes.RouteParseError(f"{name} not found in {path.name}")
    return m.group(1)


def terms_version() -> str:
    return _const(MAIN / "TermsGate.kt", "CURRENT_VERSION")


def changelog_version() -> str:
    return _const(MAIN / "AppChangelog.kt", "CURRENT_VERSION")


def prefs_xml(existing: str | None, strings: dict[str, str | None] | None = None,
              booleans: dict[str, bool] | None = None) -> str:
    """`existing` SharedPreferences XML with the given entries set (a None string removes its key); every
    other entry is kept as it was."""
    root = None
    if existing and "<map" in existing:
        try:
            root = ET.fromstring(existing[existing.index("<map"):])
        except ET.ParseError:
            root = None
    if root is None or root.tag != "map":
        root = ET.Element("map")

    def drop(name: str) -> None:
        for el in list(root):
            if el.get("name") == name:
                root.remove(el)

    for name, value in (strings or {}).items():
        drop(name)
        if value is not None:
            el = ET.SubElement(root, "string", {"name": name})
            el.text = value
    for name, value in (booleans or {}).items():
        drop(name)
        ET.SubElement(root, "boolean", {"name": name, "value": "true" if value else "false"})
    body = ET.tostring(root, encoding="unicode")
    return "<?xml version='1.0' encoding='utf-8' standalone='yes' ?>\n" + body + "\n"


def capture_prefs(existing: str | None, language: str | None) -> str:
    """The prefs a capture starts from: gates passed, and `language` as the app language (None: follow the
    phone, which the pseudo-locale run needs)."""
    return prefs_xml(existing,
                     strings={KEY_LANGUAGE: language, KEY_TERMS: terms_version(), KEY_CHANGELOG: changelog_version()},
                     booleans={KEY_ONBOARDED: True})
