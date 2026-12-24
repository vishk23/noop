#!/usr/bin/env python3
"""Count the tests a JUnit-XML-writing run executed, and fail when a suite shrank, failed or did not run.

Gradle and `swift test` print no test count, so a suite that lost half its tests to an exclusion or a
broken filter still ends "BUILD SUCCESSFUL" (I18N_CI_PLAN T8). Only the Python job checked a minimum.
This reads the result directories (Gradle: `app/build/test-results/<task>/`; `swift test --xunit-output`
writes one file) and prints, per directory, how many tests ran, failed, errored and were skipped.

It fails when
- a directory is missing or holds no XML: the suite did not run, or wrote its results elsewhere;
- any test failed or errored (the runner should have failed already; this is the backstop);
- a directory's total is below its floor;
- a floor names a directory no argument gave, because a floor that observes nothing is no floor.

Raise a floor when tests are added; never lower one to make a red run pass, unless tests were removed
on purpose, and then in the same commit that removes them.

Usage:
    junit_count.py DIR [DIR ...] [--floor NAME=N ...] [--floors FILE] [--summary FILE]
NAME is the directory as given or its last component (`testFullDebugUnitTest`). A floors file holds
`NAME N` lines; `#` starts a comment. `--summary` appends a Markdown table (e.g. $GITHUB_STEP_SUMMARY).
"""

from __future__ import annotations

import argparse
import sys
import xml.etree.ElementTree as ET
from dataclasses import dataclass
from pathlib import Path


@dataclass
class Totals:
    files: int = 0
    tests: int = 0
    failures: int = 0
    errors: int = 0
    skipped: int = 0

    def add(self, other: "Totals") -> None:
        for f in ("files", "tests", "failures", "errors", "skipped"):
            setattr(self, f, getattr(self, f) + getattr(other, f))


def count_file(path: Path) -> Totals:
    """Totals of one JUnit XML file, from its <testcase> elements (attributes disagree between writers)."""
    root = ET.parse(path).getroot()
    cases = list(root.iter("testcase"))
    t = Totals(files=1)
    if cases:
        t.tests = len(cases)
        for case in cases:
            if case.find("failure") is not None:
                t.failures += 1
            elif case.find("error") is not None:
                t.errors += 1
            elif case.find("skipped") is not None:
                t.skipped += 1
        return t
    suites = [root] if root.tag == "testsuite" else list(root.iter("testsuite"))
    for s in suites:
        t.tests += int(s.get("tests", 0))
        t.failures += int(s.get("failures", 0))
        t.errors += int(s.get("errors", 0))
        t.skipped += int(s.get("skipped", s.get("skip", 0)))
    return t


def count_dir(directory: Path) -> Totals:
    t = Totals()
    for xml in sorted(directory.rglob("*.xml")):
        t.add(count_file(xml))
    return t


def parse_floors(pairs: list[str], file: Path | None) -> dict[str, int]:
    floors: dict[str, int] = {}
    lines = list(pairs)
    if file is not None:
        for raw in file.read_text(encoding="utf-8").splitlines():
            raw = raw.split("#", 1)[0].strip()
            if raw:
                name, value = raw.rsplit(None, 1)
                lines.append(f"{name}={value}")
    for item in lines:
        name, _, value = item.rpartition("=")
        if not name or not value.strip().isdigit():
            raise ValueError(f"a floor is NAME=N, not {item!r}")
        floors[name.strip()] = int(value)
    return floors


def check(dirs: list[str], floors: dict[str, int]) -> tuple[list[str], list[str], dict[str, Totals]]:
    """(report lines, problems, totals per directory)."""
    report, problems, totals = [], [], {}
    used: set[str] = set()
    for d in dirs:
        path = Path(d)
        name = path.name or d
        floor_key = d if d in floors else name if name in floors else None
        if floor_key:
            used.add(floor_key)
        if not path.is_dir():
            problems.append(f"{d}: no such directory; the suite did not run, or wrote its results elsewhere")
            continue
        t = count_dir(path)
        totals[d] = t
        floor = floors.get(floor_key) if floor_key else None
        report.append(f"{name}: {t.tests} tests, {t.failures} failed, {t.errors} errors, {t.skipped} skipped "
                      f"({t.files} files" + (f", floor {floor})" if floor is not None else ")"))
        if t.files == 0:
            problems.append(f"{d}: no JUnit XML; the suite did not run, or wrote its results elsewhere")
        if t.failures or t.errors:
            problems.append(f"{name}: {t.failures} failed and {t.errors} errored")
        if floor is not None and t.tests < floor:
            problems.append(f"{name}: {t.tests} tests ran, the floor is {floor}. Fewer tests than before "
                            "means an exclusion or a filter took some away; find it before lowering the floor")
    for key in sorted(set(floors) - used):
        problems.append(f"the floor for {key!r} matches no directory given; it observes nothing")
    return report, problems, totals


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    ap.add_argument("dirs", nargs="+", metavar="DIR")
    ap.add_argument("--floor", action="append", default=[], metavar="NAME=N")
    ap.add_argument("--floors", type=Path, metavar="FILE")
    ap.add_argument("--summary", type=Path, metavar="FILE")
    args = ap.parse_args(argv)
    try:
        floors = parse_floors(args.floor, args.floors)
    except (OSError, ValueError) as e:
        print(f"junit_count: {e}", file=sys.stderr)
        return 2
    report, problems, totals = check(args.dirs, floors)
    for line in report:
        print(line)
    if args.summary:
        with args.summary.open("a", encoding="utf-8") as f:
            f.write("| Suite | Tests | Failed | Errors | Skipped |\n|---|---|---|---|---|\n")
            for d, t in totals.items():
                f.write(f"| {Path(d).name} | {t.tests} | {t.failures} | {t.errors} | {t.skipped} |\n")
    for p in problems:
        print(f"::error::{p}", file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
