"""The page registry, docs/fork/pages.json: one entry per page, with a stable id, how each platform opens it and
whether it does.

    python3 -m screens.registry --check                      # what Tools/test_screen_registry.py asserts
    python3 -m screens.registry --list --platform android --tier core
    python3 -m screens.registry --suggest                    # skeleton entries for unregistered launch items
    python3 -m screens.registry --items --ids "tab:today goals"   # launch items for parity_shots.sh

Run from Tools/ (the package imports as `screens`). The format is described in the registry's own `_about`.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

if __package__ in (None, ""):
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
    __package__ = "screens"

from . import routes  # noqa: E402

ROOT = routes.ROOT
REGISTRY = ROOT / "docs/fork/pages.json"
SCREEN_MAP = ROOT / "docs/fork/android/screen-map.json"

PLATFORMS = ("ios", "android")
STATUSES = ("opens", "missing", "n/a")
TIERS = ("core", "extended")
ID_PATTERN = re.compile(r"^(?:tab:|screen:)?[a-z0-9][a-z0-9_-]*$")


def load(path: Path = REGISTRY) -> dict:
    return json.loads(Path(path).read_text(encoding="utf-8"))


def pages(reg: dict) -> list[dict]:
    return reg["pages"]


def by_id(reg: dict) -> dict[str, dict]:
    return {p["id"]: p for p in reg["pages"]}


def dir_name(page_id: str) -> str:
    """The folder a page's captures go to: the id with ':' made safe for every filesystem."""
    return page_id.replace(":", "_")


def items_of(page: dict, platform: str) -> list[str]:
    """Every launch item a page claims on one platform: its launch, then its aliases."""
    side = page.get(platform) or {}
    out = [side["launch"]] if side.get("launch") else []
    return out + list(side.get("aliases", []))


def family_of(item: str, reg: dict, platform: str) -> dict | None:
    for fam in reg.get("families", []):
        if fam["platform"] == platform and item.startswith(fam["prefix"]):
            return fam
    return None


def screen_map_groups() -> set[str]:
    return set(json.loads(SCREEN_MAP.read_text(encoding="utf-8"))["groups"])


def validate(reg: dict, ios_items: dict[str, str] | None = None, android_items: dict[str, str] | None = None,
             groups: set[str] | None = None) -> list[str]:
    """Every problem with the registry against the parsed route tables, as readable lines. Empty means sound."""
    ios_items = ios_items if ios_items is not None else routes.ios_items()
    android_items = android_items if android_items is not None else routes.android_items()
    groups = groups if groups is not None else screen_map_groups()
    parsed = {"ios": ios_items, "android": android_items}
    problems: list[str] = []
    seen_ids: set[str] = set()
    seen_dirs: set[str] = set()
    claimed: dict[str, dict[str, str]] = {"ios": {}, "android": {}}

    for fam in reg.get("families", []):
        if fam.get("platform") not in PLATFORMS or not fam.get("prefix") or not fam.get("note"):
            problems.append(f"family {fam!r}: needs platform, prefix and note")
        elif not any(i.startswith(fam["prefix"]) for i in parsed[fam["platform"]]):
            problems.append(f"family {fam['prefix']!r} ({fam['platform']}) matches no launch item any more")

    for page in reg.get("pages", []):
        pid = page.get("id", "")
        where = f"page {pid!r}"
        if not ID_PATTERN.match(pid):
            problems.append(f"{where}: id must be tab:<name>, screen:<name> or a route name")
        if pid in seen_ids:
            problems.append(f"{where}: duplicate id")
        seen_ids.add(pid)
        if "__" in dir_name(pid):
            problems.append(f"{where}: '__' separates fields in attachment names and cannot be part of an id")
        if dir_name(pid) in seen_dirs:
            problems.append(f"{where}: folder name {dir_name(pid)!r} collides with another page")
        seen_dirs.add(dir_name(pid))
        if not page.get("title"):
            problems.append(f"{where}: no title")
        if page.get("tier") not in TIERS:
            problems.append(f"{where}: tier must be one of {TIERS}")
        if page.get("group") is not None and page["group"] not in groups:
            problems.append(f"{where}: group {page['group']!r} is not a screen-map.json group")
        if not isinstance(page.get("scrolls"), bool):
            problems.append(f"{where}: scrolls must be true or false")
        if not any((page.get(p) or {}).get("status") == "opens" for p in PLATFORMS):
            problems.append(f"{where}: opens on neither platform")
        for platform in PLATFORMS:
            side = page.get(platform)
            if not isinstance(side, dict):
                problems.append(f"{where}: no {platform} entry")
                continue
            status = side.get("status")
            if status not in STATUSES:
                problems.append(f"{where}: {platform} status must be one of {STATUSES}")
                continue
            if status == "opens" and not side.get("launch"):
                problems.append(f"{where}: {platform} opens but names no launch item")
            if status != "opens" and side.get("launch"):
                problems.append(f"{where}: {platform} is {status} but names a launch item")
            if status != "opens" and not side.get("reason"):
                problems.append(f"{where}: {platform} is {status} without a reason")
            for item in items_of(page, platform):
                kind, _ = item.partition(":")[0], None
                if ":" not in item or kind not in routes.KINDS:
                    problems.append(f"{where}: {platform} item {item!r} is not tab:/route:/screen:<name>")
                    continue
                if platform == "android" and kind == "screen":
                    problems.append(f"{where}: Android has no --demo-screen harness ({item!r})")
                if item not in parsed[platform]:
                    problems.append(f"{where}: {platform} item {item!r} opens nothing in the route tables")
                if item in claimed[platform]:
                    problems.append(f"{where}: {platform} item {item!r} is already claimed by {claimed[platform][item]!r}")
                claimed[platform][item] = pid
            if platform == "ios":
                for arg in side.get("args", []):
                    if not arg.startswith("-"):
                        problems.append(f"{where}: iOS extra argument {arg!r} is not a flag")

    not_pages = reg.get("not_pages", {})
    for platform in PLATFORMS:
        for item, why in not_pages.get(platform, {}).items():
            if item not in parsed[platform]:
                problems.append(f"not_pages {platform} {item!r}: opens nothing in the route tables any more")
            if item in claimed[platform]:
                problems.append(f"not_pages {platform} {item!r}: also claimed by page {claimed[platform][item]!r}")
            if not why:
                problems.append(f"not_pages {platform} {item!r}: no reason")
        for item in sorted(parsed[platform]):
            if item in claimed[platform] or item in not_pages.get(platform, {}):
                continue
            if family_of(item, reg, platform):
                continue
            problems.append(f"{platform} launch item {item!r} ({parsed[platform][item]}) has no registry entry")
    return problems


def unregistered(reg: dict, platform: str, parsed: dict[str, str]) -> list[str]:
    claimed = {i for p in reg["pages"] for i in items_of(p, platform)}
    claimed |= set(reg.get("not_pages", {}).get(platform, {}))
    return sorted(i for i in parsed if i not in claimed and not family_of(i, reg, platform))


def select(reg: dict, platform: str, tier: str | None = None, ids: list[str] | None = None,
           include_unopened: bool = False) -> list[dict]:
    """The pages a capture on `platform` visits, in registry order. `tier="core"` keeps the core set; `ids` keeps
    exactly those pages (and fails on an unknown id)."""
    known = by_id(reg)
    if ids:
        unknown = [i for i in ids if i not in known]
        if unknown:
            raise KeyError(f"unknown page ids: {', '.join(unknown)}")
        chosen = [known[i] for i in ids]
    else:
        chosen = [p for p in reg["pages"] if tier in (None, "all") or p["tier"] == tier]
    if include_unopened:
        return chosen
    return [p for p in chosen if p[platform]["status"] == "opens"]


def dedupe_by_destination(chosen: list[dict], platform: str, parsed: dict[str, str]) -> tuple[list[dict], dict[str, str]]:
    """Drop a page whose launch resolves to a destination an earlier page in the list already opens (two iOS
    pages can share one Android page). Returns the pages to capture and {dropped id: id captured instead}."""
    first: dict[str, str] = {}
    keep: list[dict] = []
    same_as: dict[str, str] = {}
    for page in chosen:
        launch = page[platform].get("launch")
        dest = parsed.get(launch, launch)
        if dest in first:
            same_as[page["id"]] = first[dest]
            continue
        first[dest] = page["id"]
        keep.append(page)
    return keep, same_as


def ios_launch_args(page: dict, reg: dict) -> list[str]:
    """The process arguments that open a page on iOS: the registry's default seed flags, the page's own flags,
    then the start route."""
    kind, name = routes.split_item(page["ios"]["launch"])
    flag = {"tab": "--demo-tab", "route": "--demo-route", "screen": "--demo-screen"}[kind]
    return list(reg.get("defaults", {}).get("ios", {}).get("args", [])) + list(page["ios"].get("args", [])) + [flag, name]


def android_extras(page: dict) -> list[str]:
    """The `am start` arguments that open a page on Android."""
    kind, name = routes.split_item(page["android"]["launch"])
    extra = {"tab": "demo_tab", "route": "demo_route"}[kind]
    out = ["--es", extra, name]
    for key, value in sorted((page["android"].get("extras") or {}).items()):
        if isinstance(value, bool):
            out += ["--ez", key, "true" if value else "false"]
        else:
            out += ["--es", key, str(value)]
    return out


def _suggest(reg: dict) -> str:
    lines = []
    for platform, parsed in (("ios", routes.ios_items()), ("android", routes.android_items())):
        for item in unregistered(reg, platform, parsed):
            lines.append(json.dumps({"platform": platform, "item": item, "destination": parsed[item]}))
    return "\n".join(lines) or "every launch item is registered"


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--registry", type=Path, default=REGISTRY)
    ap.add_argument("--check", action="store_true", help="validate against the route tables; exit 1 on a problem")
    ap.add_argument("--list", action="store_true", help="print the selected page ids, one per line")
    ap.add_argument("--items", action="store_true",
                    help="print the selected pages' launch items (iOS notation), space-separated, for parity_shots.sh")
    ap.add_argument("--pairs", action="store_true",
                    help="print 'folder<TAB>iOS arguments<TAB>Android am-start extras' for pages that open on both")
    ap.add_argument("--suggest", action="store_true", help="print launch items no page claims")
    ap.add_argument("--platform", choices=PLATFORMS, default="android")
    ap.add_argument("--both", action="store_true", help="with --list/--items: only pages that open on both platforms")
    ap.add_argument("--tier", choices=TIERS + ("all",), default="all")
    ap.add_argument("--ids", default="", help="space-separated page ids (overrides --tier)")
    args = ap.parse_args(argv)
    reg = load(args.registry)
    if args.check:
        problems = validate(reg)
        for p in problems:
            print(p)
        print(f"{len(reg['pages'])} pages, {len(problems)} problems", file=sys.stderr)
        return 1 if problems else 0
    if args.suggest:
        print(_suggest(reg))
        return 0
    chosen = select(reg, args.platform, args.tier, args.ids.split() or None)
    if args.both:
        chosen = [p for p in chosen if all(p[x]["status"] == "opens" for x in PLATFORMS)]
    if args.list:
        print("\n".join(p["id"] for p in chosen))
    if args.items:
        print(" ".join(p["ios"]["launch"] for p in chosen if p["ios"]["status"] == "opens"))
    if args.pairs:
        both = select(reg, "android", args.tier, args.ids.split() or None, include_unopened=True)
        unopened = [p["id"] for p in both if any(p[x]["status"] != "opens" for x in PLATFORMS)]
        if args.ids and unopened:
            print(f"pages that do not open on both platforms: {' '.join(unopened)}", file=sys.stderr)
            return 1
        for p in both:
            if p["id"] in unopened:
                continue
            print("\t".join([dir_name(p["id"]), " ".join(ios_launch_args(p, reg)), " ".join(android_extras(p))]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
