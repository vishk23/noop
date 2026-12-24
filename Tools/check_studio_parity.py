#!/usr/bin/env python3
"""Training Studio parity gate: Android carries every iOS Studio view and every text it shows.

Owner order 2026-12-11: the Android Training Studio is a 1:1 port of the iPhone's, and nothing may be missing.
Remembering it did not work before, so this checks the mechanical half:

1. Every SwiftUI view (`struct X: View`), view modifier (`ViewModifier`), button style (`ButtonStyle`) and shape
   (`Shape`) under `StrandiOS/Forge/Studio/` has a `fun X(` in an Android Studio file (`android/.../ui/forge/studio/*.kt`),
   or, for a modifier, style or shape, a `fun Modifier.x(` named in lower camel case, unless `docs/fork/android/studio-parity-exceptions.json` names it
   with the reason it has no counterpart (an iOS-only wrapper, say).
2. Every catalogue key an iOS Studio file shows (`Localizable.xcstrings`, matched verbatim or with its format
   specifiers standing for Swift interpolations) appears verbatim in an Android Studio file, where Kotlin reads it
   through `StudioText.t`, or in the core's Studio view models (`NoopCore/CoreStudio*.swift`), which resolve it for
   Kotlin. Keys shown only by the shared text enums (`Strand/Screens/StudioTexts.swift`) come resolved from the core
   and need no Kotlin copy. Keys made only of format specifiers and punctuation (`%@ · %@`) are not texts.

3. The other way round: every literal key Kotlin reads through `StudioText.t("...")` is a key of the shared catalogue
   (`Localizable.xcstrings` or `ExerciseNames.xcstrings`). The i18n gate takes those literals as keys, not as
   hardcoded copy, so a key with a typo would otherwise show its English key on every screen.

Exit code 0 when nothing is missing; otherwise the missing views and keys per iOS file, and exit code 1.
`--list` prints the per-file counts without failing.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
IOS = ROOT / "StrandiOS/Forge/Studio"
ANDROID = ROOT / "android/app/src/main/java/com/noop/ui/forge/studio"
CORE = ROOT / "Packages/NoopCoreJNI/Sources/NoopCore"
CATALOG = ROOT / "Strand/Resources/Localizable.xcstrings"
EXCEPTIONS = ROOT / "docs/fork/android/studio-parity-exceptions.json"

VIEW = re.compile(r"^\s*(?:private\s+|fileprivate\s+)?struct\s+(\w+)\s*(?:<[^>]*>)?\s*:\s*[^{]*"
                  r"\b(?:View|ViewModifier|ButtonStyle|Shape)\b", re.M)
SPEC = re.compile(r"%(?:\d+\$)?[-+ #0]*\d*(?:\.\d+)?(?:lld|ld|d|@|f|lf|u|llu)")


def catalogue_keys() -> list[str]:
    return list(json.loads(CATALOG.read_text(encoding="utf-8"))["strings"].keys())


def key_pattern(key: str) -> re.Pattern[str] | None:
    """A key with format specifiers as the Swift literal that produces it: each specifier is an interpolation."""
    parts = SPEC.split(key)
    if len(parts) == 1:
        return None
    body = r"\\\([^\"\n]*?\)".join(re.escape(p) for p in parts)
    return re.compile('"' + body + '"')


def keys_in(source: str, keys: list[str], patterns: dict[str, re.Pattern[str] | None]) -> set[str]:
    found = set()
    for key in keys:
        if len(key) < 2:
            continue
        pattern = patterns[key]
        if pattern is None:
            if f'"{key}"' in source:
                found.add(key)
        elif pattern.search(source):
            found.add(key)
    return found


def strip_comments(source: str) -> str:
    source = re.sub(r"/\*.*?\*/", "", source, flags=re.S)
    return "\n".join(re.sub(r"(^|[^:])//.*$", r"\1", line) for line in source.splitlines())


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--list", action="store_true", help="print per-file counts and exit 0")
    args = parser.parse_args()

    exceptions = json.loads(EXCEPTIONS.read_text(encoding="utf-8")) if EXCEPTIONS.exists() else {}
    views_ok = set(exceptions.get("views", {}))
    keys_ok = set(exceptions.get("keys", {}))

    kotlin = "\n".join(p.read_text(encoding="utf-8") for p in sorted(ANDROID.glob("*.kt"))) if ANDROID.exists() else ""
    composables = set(re.findall(r"\bfun\s+(?:[\w.]+\.)?(\w+)\s*\(", kotlin))
    core = "\n".join(p.read_text(encoding="utf-8") for p in sorted(CORE.glob("CoreStudio*.swift")))
    keys = [k for k in catalogue_keys() if re.search(r"[A-Za-z]", SPEC.sub("", k))]
    patterns = {k: key_pattern(k) for k in keys}

    missing_total = 0
    for path in sorted(IOS.glob("*.swift")):
        source = strip_comments(path.read_text(encoding="utf-8"))
        views = [v for v in VIEW.findall(source) if v not in views_ok]
        missing_views = [v for v in views if v not in composables and v[:1].lower() + v[1:] not in composables]
        shown = keys_in(source, keys, patterns) - keys_ok
        in_core = keys_in(core, sorted(shown), {k: patterns[k] for k in shown})
        missing_keys = sorted(k for k in shown - in_core if f'"{k}"' not in kotlin and f'"""{k}"""' not in kotlin)
        missing_total += len(missing_views) + len(missing_keys)
        if args.list:
            print(f"{path.name}: views {len(views) - len(missing_views)}/{len(views)}, "
                  f"texts {len(shown) - len(missing_keys)}/{len(shown)}")
            continue
        if missing_views or missing_keys:
            print(f"{path.name}")
            for v in missing_views:
                print(f"  view  {v}")
            for k in missing_keys:
                print(f"  text  {k!r}")
    # 3. Every `StudioText.t` key Kotlin spells exists in a catalogue.
    known = set(catalogue_keys()) | set(json.loads(
        (ROOT / "Strand/Resources/ExerciseNames.xcstrings").read_text(encoding="utf-8"))["strings"])
    unknown = sorted({k for k in re.findall(r'\bStudioText\.t\(\s*"((?:[^"\\]|\\.)*)"', kotlin)
                      if k.encode().decode("unicode_escape") not in known and k not in known})
    if unknown:
        print("Kotlin StudioText.t keys not in the catalogue")
        for k in unknown:
            print(f"  key   {k!r}")
        missing_total += len(unknown)
    if args.list:
        return 0
    if missing_total:
        print(f"\n{missing_total} missing on Android. A view or text with no Android counterpart by design goes in "
              f"{EXCEPTIONS.relative_to(ROOT)} with its reason.")
        return 1
    print("Training Studio parity: every iOS view and text is on Android.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
