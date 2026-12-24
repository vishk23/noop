"""The plan the iOS UI test (NOOPiOSUITests/ScreenCaptureTests.swift) works through: which pages, in which
languages, with which launch arguments, and where to write. All the decisions live here, where they are
unit-tested; the Swift side only launches, scrolls and records.

    python3 -m screens.ios_plan --tier core --langs all --pseudo --out artifacts/screens/<run> > plan.json

The test reads the plan from the path in NOOP_SCREENS_PLAN (xcodebuild passes TEST_RUNNER_NOOP_SCREENS_PLAN to
the test process without its prefix) and writes, per page and language, <out>/ios/<lang>/<page folder>/
capture-<appearance>.json and its viewport PNGs. ios_export.py then turns those into the shared texts.json.
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

if __package__ in (None, ""):
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
    __package__ = "screens"

from . import languages, layout, registry  # noqa: E402

DEFAULT_SHOTS = "en de ru pl zh en-pseudo"
ATTACHMENT_PREFIX = "noopscreen"


def build_plan(reg: dict, out: Path, appearance: str = "light", tier: str = "core", ids: list[str] | None = None,
               langs: str = "all", pseudo: bool = False, shots: str = DEFAULT_SHOTS, max_viewports: int = 10,
               start_wait: float = 3.0, attach: bool = False) -> dict:
    pages = registry.select(reg, "ios", tier, ids)
    tags = languages.resolve(langs, "ios", pseudo)
    shot_tags = set(tags) if shots == "all" else set() if shots == "none" else set(shots.split())
    return {
        "schema": layout.SCHEMA,
        "out": str(Path(out).resolve() / "ios"),
        "appearance": appearance,
        "attach": attach,
        "attachment_prefix": ATTACHMENT_PREFIX,
        "max_viewports": max_viewports,
        "start_wait": start_wait,
        "runs": [{"lang": tag, "args": languages.ios_language_args(tag), "shots": tag in shot_tags} for tag in tags],
        "pages": [{"id": p["id"], "folder": registry.dir_name(p["id"]), "title": p.get("title", ""),
                   "scrolls": p.get("scrolls", True), "args": registry.ios_launch_args(p, reg)} for p in pages],
    }


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", type=Path, required=True, help="run folder (artifacts/screens/<run>)")
    ap.add_argument("--appearance", choices=("light", "dark"), default="light",
                    help="the label the captures get; the simulator's appearance is set outside (simctl ui)")
    ap.add_argument("--tier", choices=registry.TIERS + ("all",), default="core")
    ap.add_argument("--pages", default="", help="space-separated page ids (overrides --tier)")
    ap.add_argument("--langs", default="all")
    ap.add_argument("--pseudo", action="store_true", help="add the en-pseudo run (doubled, accented strings)")
    ap.add_argument("--shots", default=DEFAULT_SHOTS, help="languages that get screenshots: tags, 'all' or 'none'")
    ap.add_argument("--max-viewports", type=int, default=10)
    ap.add_argument("--start-wait", type=float, default=3.0)
    ap.add_argument("--attach", action="store_true", help="also attach every file to the test result")
    ap.add_argument("--registry", type=Path, default=registry.REGISTRY)
    args = ap.parse_args(argv)
    plan = build_plan(registry.load(args.registry), args.out, args.appearance, args.tier,
                      args.pages.split() or None, args.langs, args.pseudo, args.shots, args.max_viewports,
                      args.start_wait, args.attach)
    json.dump(plan, sys.stdout, ensure_ascii=False, indent=1)
    print()
    return 0


if __name__ == "__main__":
    sys.exit(main())
