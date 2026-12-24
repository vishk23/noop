"""The artifact layout every capture writes and every reader (the scan, the screen-review skill) reads.

    artifacts/screens/<run>/
        manifest.json                         # the run: every page x language x platform, and the iOS/Android pairs
        <platform>/<lang>/<page folder>/
            texts.json                        # what the page showed: per appearance, per viewport, with bounds
            light-01.png, light-02.png, ...   # one per viewport (absent for text-only languages)
            dark-01.png, ...

<platform> is ios or android; <lang> is the AppLanguageCatalog tag (zh is Simplified on both platforms), or a
pseudo-locale (en-XA on Android, en-pseudo on iOS); <page folder> is the registry id with ':' replaced
(`registry.dir_name`). Both platforms write the same texts.json, so the scan and the review read one format.

    python3 -m screens.layout --manifest artifacts/screens/<run>    # rebuild manifest.json from the folders
"""
from __future__ import annotations

import argparse
import datetime as _dt
import json
import sys
from pathlib import Path

if __package__ in (None, ""):
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
    __package__ = "screens"

from . import registry  # noqa: E402

SCHEMA = 1
ARTIFACTS = registry.ROOT / "artifacts" / "screens"
PRIVACY_NOTE = ("Captured from the demo seed (iOS --demo-data, the Android demo flavour): synthetic data, "
                "no personal data.")


def page_dir(run_dir: Path, platform: str, lang: str, page_id: str) -> Path:
    return Path(run_dir) / platform / lang / registry.dir_name(page_id)


def viewport_png(appearance: str, index: int) -> str:
    return f"{appearance}-{index:02d}.png"


def union_texts(captures: list[dict]) -> list[dict]:
    """Every distinct text across a page's captures, in first-seen order, with where it was first seen."""
    seen: dict[str, dict] = {}
    for cap in captures:
        for vp in cap.get("viewports", []):
            label = f"{cap.get('appearance', 'light')}-{vp['index']:02d}"
            for t in vp.get("texts", []):
                text = t.get("text", "")
                if text and text not in seen:
                    seen[text] = {"text": text, "first": label, "bounds": t.get("bounds"),
                                  "source": t.get("source", "text")}
    return list(seen.values())


def page_record(page: dict, platform: str, lang: str, captures: list[dict], same_as: str | None = None) -> dict:
    return {
        "schema": SCHEMA,
        "page": page["id"],
        "folder": registry.dir_name(page["id"]),
        "title": page.get("title", ""),
        "group": page.get("group"),
        "platform": platform,
        "lang": lang,
        "same_as": same_as,
        "captures": captures,
        "texts": union_texts(captures),
    }


def write_page(run_dir: Path, record: dict) -> Path:
    out = page_dir(run_dir, record["platform"], record["lang"], record["page"])
    out.mkdir(parents=True, exist_ok=True)
    (out / "texts.json").write_text(json.dumps(record, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    return out


def iter_pages(run_dir: Path):
    """Every page record of a run, as (relative folder, record)."""
    run_dir = Path(run_dir)
    for path in sorted(run_dir.glob("*/*/*/texts.json")):
        try:
            record = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, ValueError) as exc:
            yield path.parent.relative_to(run_dir).as_posix(), {"error": f"unreadable texts.json: {exc}"}
            continue
        yield path.parent.relative_to(run_dir).as_posix(), record


def build_manifest(run_dir: Path, created: str | None = None) -> dict:
    run_dir = Path(run_dir)
    entries, by_key = [], {}
    for rel, record in iter_pages(run_dir):
        if "error" in record:
            entries.append({"dir": rel, "status": "error", "error": record["error"]})
            continue
        caps = record.get("captures", [])
        pngs = [f"{rel}/{vp['png']}" for cap in caps for vp in cap.get("viewports", []) if vp.get("png")]
        statuses = {cap.get("status", "ok") for cap in caps} or {"empty"}
        entry = {
            "page": record["page"], "title": record.get("title", ""), "group": record.get("group"),
            "platform": record["platform"], "lang": record["lang"], "dir": rel,
            "appearances": [cap.get("appearance") for cap in caps],
            "viewports": sum(len(cap.get("viewports", [])) for cap in caps),
            "texts": len(record.get("texts", [])),
            "status": "ok" if statuses == {"ok"} else "/".join(sorted(statuses)),
            "same_as": record.get("same_as"),
            "pngs": pngs,
        }
        entries.append(entry)
        by_key.setdefault((record["page"], record["lang"]), {})[record["platform"]] = rel
    pairs = [{"page": page, "lang": lang, "ios": dirs.get("ios"), "android": dirs.get("android")}
             for (page, lang), dirs in sorted(by_key.items())]
    return {
        "schema": SCHEMA,
        "run": run_dir.name,
        "created": created or _dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "note": PRIVACY_NOTE,
        "platforms": sorted({e["platform"] for e in entries if "platform" in e}),
        "languages": sorted({e["lang"] for e in entries if "lang" in e}),
        "entries": entries,
        "pairs": pairs,
    }


def write_manifest(run_dir: Path) -> Path:
    path = Path(run_dir) / "manifest.json"
    path.write_text(json.dumps(build_manifest(run_dir), ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    return path


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--manifest", type=Path, required=True, help="run folder whose manifest.json to rebuild")
    args = ap.parse_args(argv)
    path = write_manifest(args.manifest)
    data = json.loads(path.read_text(encoding="utf-8"))
    print(f"{path}: {len(data['entries'])} page captures, {len(data['pairs'])} page x language pairs")
    return 0


if __name__ == "__main__":
    sys.exit(main())
