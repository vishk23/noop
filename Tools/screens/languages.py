"""The languages a capture runs in, read from the one list the app offers (`AppLanguageCatalog`, StrandCore), and
how each platform is put into one.

Android: the app's own language setting (`noop.appLanguage` in noop_prefs, `AppLanguagePrefs`), written while the
app is stopped; the pseudo-locale en-XA has no app setting, so the app is left on "follow the phone" and given
en-XA as its per-app locale. iOS: `-AppleLanguages` / `-AppleLocale`, which is also what the app's own picker
writes (`AppLanguage.apply`); pseudo runs use Apple's double-length and accented pseudo-language arguments.
"""
from __future__ import annotations

import re
from dataclasses import dataclass

from . import routes

CATALOG = routes.ROOT / "Packages/StrandCore/Sources/StrandCore/AppLanguageCatalog.swift"
ANDROID_RES = routes.ROOT / "android/app/src/main/res"

PSEUDO_ANDROID = "en-XA"
PSEUDO_IOS = "en-pseudo"
PSEUDO = (PSEUDO_ANDROID, PSEUDO_IOS)

# Region for -AppleLocale, so dates and numbers read as they would on a phone set to that language.
IOS_REGION = {"en": "US", "de": "DE", "es": "ES", "fr": "FR", "it": "IT", "pt-PT": "PT", "pl": "PL", "ru": "RU",
              "zh": "CN", "zh-Hant": "TW"}

# Apple's pseudo-language switches: every localized string doubled and accented, and a log line for each key
# missing from every table. Text that reaches the screen without these marks came from no table.
IOS_PSEUDO_ARGS = ["-NSDoubleLocalizedStrings", "YES", "-NSAccentuateLocalizedStrings", "YES",
                   "-NSShowNonLocalizedStrings", "YES"]

_ENTRY = re.compile(
    r'\.init\(tag:\s*"([^"]+)",\s*autonym:\s*"([^"]+)",\s*englishName:\s*"([^"]+)",\s*'
    r'(?:appleCatalogCode:\s*"([^"]*)",\s*)?'
    r'androidQualifier:\s*(?:"([^"]+)"|nil)\)', re.S)


@dataclass(frozen=True)
class Language:
    tag: str
    english: str
    apple_code: str
    android_qualifier: str | None

    @property
    def on_android(self) -> bool:
        folder = "values" if self.android_qualifier is None else f"values-{self.android_qualifier}"
        return (ANDROID_RES / folder / "strings.xml").is_file()


def offered(text: str | None = None) -> list[Language]:
    text = text if text is not None else CATALOG.read_text(encoding="utf-8")
    found = [Language(tag, english, apple or tag, qualifier or None)
             for tag, _autonym, english, apple, qualifier in _ENTRY.findall(text)]
    if not found:
        raise routes.RouteParseError(f"no languages found in {CATALOG}; the catalogue's shape changed")
    return found


def for_platform(platform: str, pseudo: bool = False) -> list[str]:
    """Language tags a capture on `platform` runs in: every offered language the platform has a UI for, then the
    platform's pseudo-locale when asked."""
    langs = [l.tag for l in offered() if platform == "ios" or l.on_android]
    if pseudo:
        langs.append(PSEUDO_ANDROID if platform == "android" else PSEUDO_IOS)
    return langs


def resolve(spec: str, platform: str, pseudo: bool = False) -> list[str]:
    """`all`, or a space/comma separated list of tags, checked against what the platform offers."""
    allowed = for_platform(platform, pseudo=True)
    if spec in ("", "all"):
        return for_platform(platform, pseudo)
    langs = [s for s in re.split(r"[\s,]+", spec) if s]
    unknown = [l for l in langs if l not in allowed]
    if unknown:
        raise ValueError(f"languages {unknown} are not offered on {platform} (offered: {' '.join(allowed)})")
    if pseudo:
        extra = PSEUDO_ANDROID if platform == "android" else PSEUDO_IOS
        if extra not in langs:
            langs.append(extra)
    return langs


def apple_code(tag: str) -> str:
    for l in offered():
        if l.tag == tag:
            return l.apple_code
    return tag


def ios_language_args(tag: str) -> list[str]:
    """Launch arguments that put the iOS app in one language (or the pseudo-language)."""
    if tag == PSEUDO_IOS:
        return ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + IOS_PSEUDO_ARGS
    code = apple_code(tag)
    region = IOS_REGION.get(tag, "US")
    base = code.split("-")[0]
    return ["-AppleLanguages", f"({code})", "-AppleLocale", f"{base}_{region}"]
