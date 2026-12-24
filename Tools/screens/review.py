"""Batches for the visual screen review and the merge of its findings (.claude/skills/screen-review).

The review is done by cheap subagents, each looking at a few pages' screenshots against a fixed checklist; this
module decides what each one sees and checks what each one returns, so the model only judges pictures.

    python3 -m screens.review batches artifacts/screens/<run> [--langs "de ru pl zh"] [--max-images 24]
        -> <run>/review/batches.json: per batch, the pages (one page x language, iOS and Android side by side)
           with the absolute paths of their screenshots
    python3 -m screens.review merge artifacts/screens/<run>
        -> reads <run>/review/batch-NN.json (each subagent's answer, saved as returned), checks it against the
           schema and the batch it was given, and writes <run>/review/review.json: every finding by page id

A subagent's answer (FINDINGS_SCHEMA in the skill):

    {"batch": "batch-01",
     "pages": [{"page": "tab:today", "lang": "de",
                "findings": [{"check": "truncated", "severity": "major", "platform": "android",
                              "image": "android/de/tab_today/light-02.png", "where": "second card, title",
                              "text": "Erholungsverl...", "description": "title cut off with an ellipsis"}]}]}

English words on a translated screen are not a check here: Tools/i18n_screen_scan.py finds them from the texts.
"""
from __future__ import annotations

import argparse
import datetime as _dt
import json
import re
import sys
from pathlib import Path

if __package__ in (None, ""):
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
    __package__ = "screens"

from . import layout  # noqa: E402

CHECKS = {
    "truncated": "text cut short: an ellipsis or a word broken off where the whole text should fit",
    "clipped": "glyphs or controls cut by the edge of their card, button or row",
    "overlap": "elements drawn over each other (text over text, text over an icon or a chart)",
    "offscreen": "text or controls running past the screen edge",
    "empty": "an empty or placeholder card: no content, a lone dash, a spinner or skeleton that never resolved",
    "layout": "broken layout: misaligned columns, collapsed or huge gaps, wrapping that makes a line unreadable, "
              "text that cannot be read against its background",
    "wrong-language-look": "the page as a whole does not look like the run's language: another script, a block "
                           "in another language (single English words are the text scan's job, not this one)",
    "platform-diff": "iOS and Android show the same page differently: a section, card, control or value one "
                     "has and the other lacks, or a different order",
}
SEVERITIES = ("major", "minor")
PLATFORMS = ("ios", "android", "both")
DEFAULT_LANGS = "de ru pl zh"


def review_units(manifest: dict, langs: set[str] | None = None, platforms: set[str] | None = None) -> list[dict]:
    """One unit per page x language that has screenshots, with each platform's images in viewport order."""
    units: dict[tuple[str, str], dict] = {}
    for entry in manifest.get("entries", []):
        if "page" not in entry or not entry.get("pngs"):
            continue
        if langs and entry["lang"] not in langs:
            continue
        if platforms and entry["platform"] not in platforms:
            continue
        unit = units.setdefault((entry["page"], entry["lang"]), {
            "page": entry["page"], "lang": entry["lang"], "title": entry.get("title", ""), "images": {}, "texts": {}})
        unit["images"][entry["platform"]] = list(entry["pngs"])
        unit["texts"][entry["platform"]] = f"{entry['dir']}/texts.json"
    return [units[k] for k in sorted(units, key=lambda k: (k[1], k[0]))]


def image_count(unit: dict) -> int:
    return sum(len(v) for v in unit["images"].values())


def make_batches(units: list[dict], max_images: int = 24) -> list[dict]:
    """Units packed in order into batches of at most `max_images` screenshots (a longer unit goes alone), so
    one subagent's context holds every picture it judges."""
    out: list[list[dict]] = []
    current: list[dict] = []
    count = 0
    for unit in units:
        n = image_count(unit)
        if current and count + n > max_images:
            out.append(current)
            current, count = [], 0
        current.append(unit)
        count += n
    if current:
        out.append(current)
    return [{"batch": f"batch-{i:02d}", "units": b, "images": sum(image_count(u) for u in b)}
            for i, b in enumerate(out, 1)]


def validate(answer: dict, batch: dict) -> list[str]:
    """What is wrong with one subagent's answer, given the batch it was sent."""
    problems = []
    if answer.get("batch") != batch["batch"]:
        problems.append(f"answers batch {answer.get('batch')!r}, was sent {batch['batch']!r}")
    sent = {(u["page"], u["lang"]): u for u in batch["units"]}
    seen = set()
    for page in answer.get("pages") or []:
        key = (page.get("page"), page.get("lang"))
        if key not in sent:
            problems.append(f"page {key} was not in the batch")
            continue
        seen.add(key)
        images = {img for imgs in sent[key]["images"].values() for img in imgs}
        for i, f in enumerate(page.get("findings") or []):
            where = f"{key[0]} {key[1]} finding {i + 1}"
            if f.get("check") not in CHECKS:
                problems.append(f"{where}: unknown check {f.get('check')!r}")
            if f.get("severity") not in SEVERITIES:
                problems.append(f"{where}: severity must be one of {SEVERITIES}")
            if f.get("platform") not in PLATFORMS:
                problems.append(f"{where}: platform must be one of {PLATFORMS}")
            if f.get("image") and f["image"] not in images:
                problems.append(f"{where}: image {f['image']} was not in the batch")
            if not str(f.get("description", "")).strip():
                problems.append(f"{where}: needs a description")
    for key in sorted(set(sent) - seen):
        problems.append(f"page {key} has no answer (an empty findings list says it was looked at)")
    return problems


def write_batches(run_dir: Path, langs: set[str] | None, platforms: set[str] | None, max_images: int) -> Path:
    run_dir = Path(run_dir)
    manifest_path = run_dir / "manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8")) if manifest_path.is_file() \
        else layout.build_manifest(run_dir)
    batches = make_batches(review_units(manifest, langs, platforms), max_images)
    for batch in batches:
        batch["absolute_images"] = [str((run_dir / img).resolve()) for u in batch["units"]
                                    for imgs in u["images"].values() for img in imgs]
    out = run_dir / "review" / "batches.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps({"run": run_dir.name, "note": manifest.get("note", layout.PRIVACY_NOTE),
                               "checks": CHECKS, "batches": batches}, ensure_ascii=False, indent=1) + "\n",
                   encoding="utf-8")
    return out


def extract_json(text: str) -> dict:
    """The JSON object in a subagent's reply, also when it came wrapped in a code fence or a sentence."""
    text = text.strip()
    fence = re.search(r"```(?:json)?\s*(\{.*\})\s*```", text, re.S)
    if fence:
        text = fence.group(1)
    start, end = text.find("{"), text.rfind("}")
    return json.loads(text[start:end + 1])


def merge(run_dir: Path) -> tuple[dict, list[str]]:
    run_dir = Path(run_dir)
    plan = json.loads((run_dir / "review" / "batches.json").read_text(encoding="utf-8"))
    findings, problems, answered = [], [], 0
    for batch in plan["batches"]:
        path = run_dir / "review" / f"{batch['batch']}.json"
        if not path.is_file():
            problems.append(f"{batch['batch']}: no answer ({path.name} missing)")
            continue
        try:
            answer = extract_json(path.read_text(encoding="utf-8"))
        except (ValueError, json.JSONDecodeError) as exc:
            problems.append(f"{batch['batch']}: not JSON ({exc})")
            continue
        issues = validate(answer, batch)
        problems += [f"{batch['batch']}: {p}" for p in issues]
        answered += 1
        for page in answer.get("pages") or []:
            for f in page.get("findings") or []:
                findings.append({"page": page.get("page"), "lang": page.get("lang"), "batch": batch["batch"],
                                 **{k: f.get(k) for k in ("check", "severity", "platform", "image", "where",
                                                         "text", "description")}})
    by_check: dict[str, int] = {}
    for f in findings:
        by_check[f["check"]] = by_check.get(f["check"], 0) + 1
    report = {
        "run": plan.get("run"),
        "generated": _dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "note": plan.get("note"),
        "batches": len(plan["batches"]), "answered": answered,
        "units": sum(len(b["units"]) for b in plan["batches"]),
        "by_check": by_check,
        "findings": sorted(findings, key=lambda f: (f["page"] or "", f["lang"] or "", f["severity"] != "major")),
        "problems": problems,
    }
    (run_dir / "review" / "review.json").write_text(json.dumps(report, ensure_ascii=False, indent=1) + "\n",
                                                     encoding="utf-8")
    return report, problems


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    b = sub.add_parser("batches", help="split a run's screenshots into review batches")
    b.add_argument("run", type=Path)
    b.add_argument("--langs", default=DEFAULT_LANGS, help="languages to review ('all' for every one)")
    b.add_argument("--platforms", default="ios android")
    b.add_argument("--max-images", type=int, default=24)
    m = sub.add_parser("merge", help="check and merge the subagents' answers")
    m.add_argument("run", type=Path)
    args = ap.parse_args(argv)
    if args.cmd == "batches":
        langs = None if args.langs == "all" else set(args.langs.split())
        out = write_batches(args.run, langs, set(args.platforms.split()), args.max_images)
        data = json.loads(out.read_text(encoding="utf-8"))
        print(f"{out}: {len(data['batches'])} batches, "
              f"{sum(len(b['units']) for b in data['batches'])} page x language units, "
              f"{sum(b['images'] for b in data['batches'])} screenshots")
        return 0 if data["batches"] else 1
    report, problems = merge(args.run)
    for p in problems:
        print(f"problem: {p}")
    print(f"{args.run}/review/review.json: {len(report['findings'])} findings from {report['answered']} of "
          f"{report['batches']} batches {report['by_check']}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
