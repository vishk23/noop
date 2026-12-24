"""Turn what the iOS UI test wrote into the shared layout (layout.py), so the scan and the screen review read iOS
exactly as they read Android.

The test writes, per page and language, <run>/ios/<lang>/<page folder>/capture-<appearance>.json plus the
viewport PNGs, straight to the host folder the plan names (a simulator process can write there). When it
cannot, or with `attach` in the plan, the same files travel as test attachments named
`noopscreen__<lang>__<appearance>__<page folder>__<NN|capture>`; export_ios.sh exports them from the result
bundle (`xcresulttool export attachments`) and `--attachments` puts them in place.

    python3 -m screens.ios_export --run artifacts/screens/<run>                       # merge, write texts.json
    python3 -m screens.ios_export --run artifacts/screens/<run> --attachments <dir>   # place exported files first
"""
from __future__ import annotations

import argparse
import json
import re
import shutil
import sys
from pathlib import Path

if __package__ in (None, ""):
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
    __package__ = "screens"

from . import layout, registry  # noqa: E402

_ATTACHMENT = re.compile(r"^(?P<prefix>[a-z]+)__(?P<lang>[A-Za-z-]+)__(?P<appearance>light|dark)__"
                         r"(?P<folder>[a-z0-9_-]+?)__(?P<part>\d{2}|capture)(?:[_.].*)?$")


def parse_attachment_name(name: str, prefix: str = "noopscreen") -> dict | None:
    """The parts of an attachment file name as xcresulttool exports it (the attachment's name, possibly with
    an index and a UUID appended, then the extension), or None for an attachment that is not a capture."""
    m = _ATTACHMENT.match(Path(name).name)
    if not m or m.group("prefix") != prefix:
        return None
    return m.groupdict()


def target_name(parts: dict) -> str:
    if parts["part"] == "capture":
        return f"capture-{parts['appearance']}.json"
    return layout.viewport_png(parts["appearance"], int(parts["part"]))


def place_attachments(export_dir: Path, run_dir: Path, prefix: str = "noopscreen") -> int:
    """Copy exported attachments into <run>/ios/<lang>/<folder>/. Reads export_dir/manifest.json when
    xcresulttool wrote one (its `suggestedHumanReadableName` carries the attachment's name; `exportedFileName`
    is the file), else the file names themselves."""
    pairs: list[tuple[Path, str]] = []
    manifest = export_dir / "manifest.json"
    if manifest.is_file():
        for test in json.loads(manifest.read_text(encoding="utf-8")):
            for att in test.get("attachments", []):
                pairs.append((export_dir / att.get("exportedFileName", ""), att.get("suggestedHumanReadableName", "")))
    else:
        pairs = [(p, p.name) for p in export_dir.iterdir() if p.is_file()]
    placed = 0
    for path, name in pairs:
        parts = parse_attachment_name(name, prefix)
        if not parts or not path.is_file():
            continue
        dest = Path(run_dir) / "ios" / parts["lang"] / parts["folder"] / target_name(parts)
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(path, dest)
        placed += 1
    return placed


def merge(run_dir: Path, reg: dict) -> list[Path]:
    """Write texts.json for every iOS page folder from its capture-<appearance>.json files."""
    by_folder = {registry.dir_name(p["id"]): p for p in registry.pages(reg)}
    written = []
    for folder in sorted((Path(run_dir) / "ios").glob("*/*")):
        captures_files = sorted(folder.glob("capture-*.json"))
        if not captures_files:
            continue
        page = by_folder.get(folder.name)
        if page is None:
            print(f"ios_export: {folder} is no registered page; skipped", file=sys.stderr)
            continue
        captures = []
        for path in captures_files:
            try:
                captures.append(json.loads(path.read_text(encoding="utf-8")))
            except ValueError as exc:
                captures.append({"appearance": path.stem.split("-", 1)[-1], "status": "error",
                                 "error": f"unreadable {path.name}: {exc}", "end": None, "viewports": []})
        captures.sort(key=lambda c: c.get("appearance") != "light")
        written.append(layout.write_page(run_dir, layout.page_record(page, "ios", folder.parent.name, captures)))
    return written


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--run", type=Path, required=True, help="run folder (artifacts/screens/<run>)")
    ap.add_argument("--attachments", type=Path, help="folder xcresulttool exported the attachments to")
    ap.add_argument("--registry", type=Path, default=registry.REGISTRY)
    args = ap.parse_args(argv)
    if args.attachments:
        print(f"ios_export: {place_attachments(args.attachments, args.run)} attachments placed")
    written = merge(args.run, registry.load(args.registry))
    layout.write_manifest(args.run)
    print(f"ios_export: {len(written)} iOS page records in {args.run}")
    return 0 if written else 1


if __name__ == "__main__":
    sys.exit(main())
