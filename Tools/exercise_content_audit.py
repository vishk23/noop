#!/usr/bin/env python3
"""Exercise content audit (Training Studio round-2 plan A.8).

Counts what makes the exercise catalogue hard to read for a beginner or in another language: long titles, artefacts in
titles, duplicate titles, untranslated names, instruction length, boilerplate steps, jargon, equipment named in the
text but missing from `equipmentIds`, advanced patterns. Each count is reported over all exercises and over the
solver-reachable set (every exercise id in the persona goldens plus the starter catalogue).

`--check` compares against `Tools/exercise_content_baseline.json`: a count may fall but never rise. The gate runs
before a release, not per commit. `--write-baseline` records today's counts.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CATALOG = ROOT / "Packages/StrandTraining/Sources/StrandTraining/Resources/exercise-catalog.json"
STARTER = ROOT / "Packages/StrandTraining/Sources/StrandTraining/TrainingCatalog.swift"
GOLDENS = ROOT / "Packages/StrandTraining/Tests/StrandTrainingTests/Personas/golden"
STRINGS = ROOT / "Strand/Resources/ExerciseNames.xcstrings"
BASELINE = ROOT / "Tools/exercise_content_baseline.json"

ARTEFACTS = re.compile(r"\((?:male|female)\)|\bpov\b|\bv\.\s*\d", re.I)
GENDERED = re.compile(r"\((?:male|female)\)", re.I)
BOILERPLATE = "repeat for the desired number of repetitions"
JARGON = ["scapula", "scapulae", "retract", "protract", "supinate", "supination", "pronate", "pronation",
          "isometric", "dorsiflex", "plantarflex", "eccentric", "concentric", "lumbar", "thoracic"]
ADVANCED = re.compile(r"\b(clean|snatch|pistol|handstand|muscle-up|one arm|one-arm)\b", re.I)
EQUIPMENT_WORDS = {"barbell": "barbell", "dumbbell": "dumbbell", "kettlebell": "kettlebell", "cable": "cable",
                   "band": "band", "bench": "bench", "machine": "machine", "smith": "smith-machine"}


def load_catalog() -> list[dict]:
    return json.loads(CATALOG.read_text(encoding="utf-8"))["exercises"]


def starter_ids() -> set[str]:
    text = STARTER.read_text(encoding="utf-8")
    return {"noop:" + m for m in re.findall(r'exercise\("([a-z0-9-]+)"', text)}


def reachable_ids() -> set[str]:
    ids = set(starter_ids())
    for golden in sorted(GOLDENS.glob("*.txt")):
        ids |= set(re.findall(r"\b(?:noop|exdb):[A-Za-z0-9-]+", golden.read_text(encoding="utf-8")))
    return ids


def translated_keys() -> set[str]:
    if not STRINGS.exists():
        return set()
    data = json.loads(STRINGS.read_text(encoding="utf-8"))
    return {k for k, v in data.get("strings", {}).items()
            if k.startswith("exercise.") and k.endswith(".title") and v.get("localizations")}


def counts(entries: list[dict], translated: set[str]) -> dict[str, int]:
    titles = [e.get("title", "") for e in entries]
    lowered = [t.lower() for t in titles]
    out = {
        "titles": len(entries),
        "title_translated": sum(1 for e in entries if f"exercise.{e['id']}.title" in translated),
        "title_over_30": sum(1 for t in titles if len(t) > 30),
        "title_over_40": sum(1 for t in titles if len(t) > 40),
        "title_artefacts": sum(1 for t in titles if ARTEFACTS.search(t)),
        "title_gendered": sum(1 for t in titles if GENDERED.search(t)),
        "title_duplicates": len(lowered) - len(set(lowered)),
        "title_non_ascii": sum(1 for t in titles if any(ord(c) > 127 for c in t)),
        "steps_outside_3_to_8": 0,
        "instructions_over_120_words": 0,
        "boilerplate_step": 0,
        "jargon": 0,
        "equipment_named_not_listed": 0,
        "advanced_pattern": sum(1 for t in titles if ADVANCED.search(t)),
        "no_media": sum(1 for e in entries if not e.get("mediaId")),
    }
    for e in entries:
        steps = e.get("instructions") or []
        if steps and not 3 <= len(steps) <= 8:
            out["steps_outside_3_to_8"] += 1
        text = " ".join(steps).lower()
        if len(text.split()) > 120:
            out["instructions_over_120_words"] += 1
        if BOILERPLATE in text:
            out["boilerplate_step"] += 1
        if any(re.search(rf"\b{w}", text) for w in JARGON):
            out["jargon"] += 1
        listed = set(e.get("equipmentIds") or [])
        for word, eq in EQUIPMENT_WORDS.items():
            if re.search(rf"\b{word}s?\b", text) and not any(eq in x for x in listed):
                out["equipment_named_not_listed"] += 1
                break
    return out


def report() -> dict[str, dict[str, int]]:
    entries = load_catalog()
    translated = translated_keys()
    reach = reachable_ids()
    by_id = {e["id"]: e for e in entries}
    starters = [{"id": i, "title": i.split(":", 1)[1].replace("-", " ").title(), "mediaId": "starter"}
                for i in sorted(starter_ids()) if i not in by_id]
    reachable = [by_id[i] for i in sorted(reach) if i in by_id] + [s for s in starters if s["id"] in reach]
    return {"all": counts(entries, translated), "reachable": counts(reachable, translated)}


def regressions(now: dict, base: dict) -> list[str]:
    # Counts that should fall: everything except the totals and the translated count, which should rise.
    rising_is_good = {"titles", "title_translated"}
    out = []
    for scope, values in now.items():
        for key, value in values.items():
            old = base.get(scope, {}).get(key)
            if old is None:
                continue
            if key in rising_is_good:
                if key == "title_translated" and value < old:
                    out.append(f"{scope}.{key} fell from {old} to {value}")
            elif value > old:
                out.append(f"{scope}.{key} rose from {old} to {value}")
    return out


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true", help="fail when a count got worse than the baseline")
    parser.add_argument("--write-baseline", action="store_true")
    args = parser.parse_args(argv)
    now = report()
    if args.write_baseline:
        BASELINE.write_text(json.dumps(now, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    if args.check:
        base = json.loads(BASELINE.read_text(encoding="utf-8"))
        bad = regressions(now, base)
        if bad:
            print("exercise content got worse:\n  " + "\n  ".join(bad))
            return 1
        print("OK exercise content no worse than the baseline")
        return 0
    print(json.dumps(now, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
