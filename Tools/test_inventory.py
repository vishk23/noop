#!/usr/bin/env python3
"""Every test suite in the repository and where it runs: the gate that no suite runs nowhere.

I18N_CI_PLAN §4.3 found the root cause of every unexplained gap in the test runs: nothing said which
suite has to run where, so a new suite or package came in without anything asking for it to be put into
a run. The 42 iOS tests, the Android core's 554 and two device tests ran nowhere, and nobody decided
that. This tool is that missing place. It discovers

- the suites: Swift packages with a test target (`Packages/*`, `Tools/*`), the Xcode test targets of
  `project.yml`, the Android `test` and `androidTest` source sets, every folder of Python `test_*.py`
  files, and the `Tools/test-*.sh` harnesses;
- the runs: every job of `.github/workflows/*.yml` (matrix entries expanded, `if: matrix…` honoured,
  reusable `workflow_call` chains followed to the workflow that starts them), the shell scripts they
  call, and `Tools/local-tests.sh`, which `.githooks/pre-push` enforces for a push to main;

and fails (as a unittest module that `tools-python.yml` runs on every push, or with `--check`) when

1. a suite runs in no push/PR CI, no `local-tests.sh` leg and no release gate, unless MANUAL_ONLY below
   names it with a reason (a filtered run such as `--filter` does not count);
2. an entry points at nothing: a `uses:` of a missing or uncallable workflow, a working directory, scheme,
   package or script that does not exist, or a MANUAL_ONLY entry for a suite that is gone or does run;
3. an Android test exclusion (`excludeTestsMatching` in `android/app/build.gradle.kts`) names a test
   class or method that does not exist, since a future test of that name would be excluded silently;
4. `docs/fork/TEST_MATRIX.md` is not what this tool generates.

The recognisers read commands, not intent: `swift test`, `xcodebuild … test`, Gradle `test*UnitTest` /
`connected*AndroidTest`, `python -m unittest` / `discover` and `run_tests.py`. A suite started some other
way is not seen, and shows up here as running nowhere; teach the recogniser rather than allow-listing it.

Usage:
    python3 Tools/test_inventory.py            # print the problems and the matrix
    python3 Tools/test_inventory.py --write    # regenerate docs/fork/TEST_MATRIX.md
    python3 Tools/test_inventory.py --check    # exit 1 on any problem or a stale TEST_MATRIX.md
    python3 Tools/test_inventory.py --counts   # approximate test count per suite (not in the file)
"""

from __future__ import annotations

import argparse
import os
import posixpath
import re
import subprocess
import sys
import unittest
from dataclasses import dataclass, field
from pathlib import Path

import yaml

import ci_workflows as cw

ROOT = Path(__file__).resolve().parent.parent
MATRIX = "docs/fork/TEST_MATRIX.md"
LOCAL_TESTS = "Tools/local-tests.sh"
GRADLE_FILE = "android/app/build.gradle.kts"

# Workflows that gate what reaches users. A suite one of them runs counts as running.
RELEASE_WORKFLOWS = {"fork-release.yml": "release", "publish-ios-release.yml": "release",
                     "fork-testing-build.yml": "testing build"}

# Suites allowed to run only by hand, each with the reason. An entry here for a suite that does run
# somewhere, or no longer exists, is itself a failure: the list may only say what is true.
MANUAL_ONLY = {
    "gradle:android/app/src/androidTest":
        "Needs an emulator or a device. Every Android leg builds it (assembleFullDebugAndroidTest), none can "
        "run it; `Tools/android-core-replay.sh` does, by hand. An emulator job is planned (I18N_CI_PLAN §5 "
        "item 5, owner decision E3); .github/workflows/android-screens.yml runs it on dispatch until its first "
        "runs are green.",
    "xcode:NOOPiOSUITests":
        "The page capture (NOOPiOSScreens scheme), not a correctness suite: it records texts and screenshots of "
        "every page for Tools/i18n_screen_scan.py and the screen-review skill. Run by Tools/screens/run_ios.sh "
        "on a named simulator before a release (I18N_CI_PLAN §3.3, owner decision E4).",
    "python:Tools/PatPressure":
        "Research tooling for the PAT and blood-pressure feasibility question, no app code and no stored value "
        "depends on it; run by hand with `python3 Tools/PatPressure/run_tests.py` while that research is open.",
    "script:Tools/test-gps-recorder.sh":
        "Fast standalone loop (swiftc + XCTest, macOS) over app files and a StrandTests file that the Strand "
        "scheme runs anyway (local-tests.sh, app-build.yml).",
    "script:Tools/test-gps-route.sh":
        "Fast standalone loop over GpsRouteMathTests, which the Strand scheme runs anyway.",
    "script:Tools/test-workout-recording.sh":
        "Fast standalone loop over a StrandAnalytics test file, which the package suite runs anyway.",
    "script:Tools/test-workout-speed-display.sh":
        "Fast standalone loop over WorkoutSpeedDisplayTests, which the Strand scheme runs anyway.",
}

CATEGORY_COLUMNS = (("ci", "Push / PR CI"), ("local", "`local-tests.sh` (pre-push)"),
                    ("release", "Release / testing build"), ("other", "Dispatch or schedule only"))


@dataclass
class Suite:
    id: str
    kind: str
    path: str
    note: str = ""


@dataclass
class Entry:
    suite: str
    category: str        # ci | local | release | other
    label: str
    partial: bool = False


@dataclass
class Inventory:
    suites: dict[str, Suite] = field(default_factory=dict)
    entries: list[Entry] = field(default_factory=list)
    problems: list[str] = field(default_factory=list)
    exclusions: list[tuple[str, str, str]] = field(default_factory=list)   # (list name, entry, status)
    skips: dict[str, int] = field(default_factory=dict)
    roster: list[tuple[str, str, str]] = field(default_factory=list)       # (name, file, filter)


# --- the repository --------------------------------------------------------------------------------------

class Repo:
    def __init__(self, root: Path):
        self.root = root
        self.tree = cw.Tree(root)
        out = subprocess.run(["git", "ls-files", "-co", "--exclude-standard", "-z"], cwd=root, check=True,
                             capture_output=True).stdout.decode()
        self.files = sorted(p for p in out.split("\0") if p and (root / p).exists())
        self.project = yaml.safe_load(self.tree.read("project.yml") or "") or {}

    def text(self, path: str) -> str:
        return self.tree.read(path) or ""

    def is_link(self, path: str) -> bool:
        return os.path.islink(self.root / path)

    def exists(self, path: str) -> bool:
        return (self.root / path).exists()


def discover_suites(repo: Repo) -> dict[str, Suite]:
    suites: dict[str, Suite] = {}
    for root in ("Packages", "Tools"):
        for name in repo.tree.listdir(root):
            manifest = f"{root}/{name}/Package.swift"
            code = re.sub(r"//[^\n]*", "", repo.text(manifest))
            targets = re.findall(r"\.testTarget\(\s*name:\s*\"([^\"]+)\"", code)
            if targets:
                suites[f"swift:{root}/{name}"] = Suite(f"swift:{root}/{name}", "swift test", f"{root}/{name}",
                                                       ", ".join(targets))
    for name, target in (repo.project.get("targets") or {}).items():
        if str((target or {}).get("type", "")).startswith(("bundle.unit-test", "bundle.ui-testing")):
            sources = (target.get("sources") or [""])[0]
            path = sources if isinstance(sources, str) else str((sources or {}).get("path", ""))
            suites[f"xcode:{name}"] = Suite(f"xcode:{name}", "xcodebuild test", path, str(target.get("platform", "")))
    for source_set, kind in (("test", "Gradle JVM unit tests"), ("androidTest", "Gradle device tests")):
        path = f"android/app/src/{source_set}"
        if any(f.startswith(path + "/") and f.endswith((".kt", ".java")) for f in repo.files):
            suites[f"gradle:{path}"] = Suite(f"gradle:{path}", kind, path)
    for d in sorted({posixpath.dirname(f) for f in repo.files
                     if re.fullmatch(r"test_[^/]*\.py", posixpath.basename(f))}):
        suites[f"python:{d}"] = Suite(f"python:{d}", "Python unittest", d)
    for f in repo.files:
        if re.fullmatch(r"Tools/test-[^/]*\.sh", f):
            suites[f"script:{f}"] = Suite(f"script:{f}", "shell harness", f)
    return suites


# --- recognising what a command runs --------------------------------------------------------------------

def _join(cwd: str, rel: str) -> str:
    rel = rel.strip().strip("'\"")
    if rel in ("", "."):
        return posixpath.normpath(cwd or ".")
    return posixpath.normpath(posixpath.join(cwd or ".", rel)) if not rel.startswith("/") else rel


def _arrays(script: str) -> dict[str, list[str]]:
    """Bash array literals by name; an entry's text before a `|` is its name (`"Name|reason"`)."""
    out: dict[str, list[str]] = {}
    for name, body in re.findall(r"\b(\w+)=\(([^)]*)\)", script):
        body = re.sub(r"(^|\s)#[^\n]*", " ", body)
        items = re.findall(r"\"([^\"]*)\"|'([^']*)'|([^\s\"']+)", body)
        out[name] = [next(x for x in item if x).split("|", 1)[0] for item in items if any(item)]
    return out


def _excluding(name: str) -> bool:
    return bool(re.search(r"EXCLU|SKIP|IGNORE", name, re.I))


def _list_words(script: str) -> set[str]:
    """Words of the bash arrays and `for … in` lists a script loops over (not its exclusion arrays)."""
    words: set[str] = set()
    for name, items in _arrays(script).items():
        if not _excluding(name):
            words.update(items)
    for body in re.findall(r"\bfor\s+\w+\s+in\s+([^;\n]*)", script):
        words.update(w for w in re.findall(r"[\w./-]+", body) if "*" not in w)
    return words


@dataclass
class Hit:
    suite: str
    detail: str = ""
    partial: bool = False


class Recogniser:
    def __init__(self, repo: Repo, universe: list[str] | None = None):
        self.repo = repo
        # What local-tests.sh can run: local_tests_select.py picks any package with a test target.
        self.universe = universe if universe is not None else sorted(
            k.split(":", 1)[1] for k in self.with_tests())
        self.problems: list[str] = []
        self.schemes = {name: [t if isinstance(t, str) else str((t or {}).get("name", ""))
                               for t in ((s or {}).get("test") or {}).get("targets") or []]
                        for name, s in (repo.project.get("schemes") or {}).items()}

    def scan(self, text: str, cwd: str, where: str, script: str = "", seen: frozenset = frozenset()) -> list[Hit]:
        hits: list[Hit] = []
        text = re.sub(r"\\\n\s*", " ", text)
        for raw in text.splitlines():
            line = re.sub(r"\s#.*$", "", raw.strip())
            # Comments, and lines that only print: `echo "swift test in $pkg"` runs nothing.
            if not line or line.startswith("#") or re.match(r"(echo|printf|note|log)\b", line):
                continue
            here = cwd
            m = re.search(r"\bcd\s+(\"[^\"]+\"|'[^']+'|[^\s;&|)]+)\s*&&", line)
            if m:
                here = _join(cwd, m.group(1))
            hits += self._swift(line, here, where, script)
            hits += self._xcode(line, where)
            hits += self._gradle(line)
            hits += self._python(line, here, where)
            for py in re.findall(r"\bpython3?\s+(?:-\S+\s+)*(Tools/[\w./-]+\.py)\b", line):
                if not self.repo.exists(py):
                    self.problems.append(f"{where}: runs {py}, which does not exist")
            # A script counts where it is run (command position), not where a line merely names it.
            for s in re.findall(r"(?:^|[;&|(]\s*|\b(?:bash|sh|exec|source)\s+)(?:\./)?(Tools/[\w.-]+\.sh)\b", line):
                if s in seen:
                    continue
                if not self.repo.exists(s):
                    self.problems.append(f"{where}: runs {s}, which does not exist")
                    continue
                body = self.repo.text(s)
                hits += self.scan(body, ".", f"{where} → {s}", body, seen | {s})
        return hits

    def _swift(self, line: str, cwd: str, where: str, script: str) -> list[Hit]:
        out = []
        for m in re.finditer(r"\bswift\s+test\b([^;&|]*)", line):
            args = m.group(1)
            pp = re.search(r"--package-path\s+(\"[^\"]+\"|'[^']+'|\S+)", args)
            target = _join(cwd, pp.group(1)) if pp else cwd
            partial = "--filter" in args
            detail = "filtered" if partial else ""
            if "$" in target:
                out += [Hit(f"swift:{p}", detail, partial) for p in self._expand(target, script, where)]
                continue
            if not self.repo.exists(f"{target}/Package.swift"):
                self.problems.append(f"{where}: `swift test` in {target}, which is not a package")
                continue
            if f"swift:{target}" not in self.with_tests():
                continue    # a build-only package behind a `grep -q testTarget` guard
            out.append(Hit(f"swift:{target}", detail, partial))
        return out

    def _expand(self, template: str, script: str, where: str) -> list[str]:
        """The packages a `swift test` in a shell-variable folder reaches, from what the script loops over."""
        if "local_tests_select.py" in script:
            return list(self.universe)
        prefix = template.split("$", 1)[0]
        tested = {k.split(":", 1)[1] for k in self.with_tests()}
        glob = re.search(r"\bfor\s+\w+\s+in\s+((?:Packages|Tools)/\*)/Package\.swift", script)
        if glob:
            # Every package of that folder with a test target, minus the script's exclusion arrays.
            excluded = {n for name, items in _arrays(script).items() if _excluding(name) for n in items}
            root = glob.group(1)[:-2]
            found = sorted(p for p in tested if p.startswith(root + "/") and p.rsplit("/", 1)[1] not in excluded)
        else:
            found = sorted({posixpath.normpath(w if w.startswith(("Packages/", "Tools/")) else prefix + w)
                            for w in _list_words(script)} & tested)
        if not found:
            self.problems.append(f"{where}: `swift test` in {template}, and no package list could be read")
        return found

    def with_tests(self) -> set[str]:
        if not hasattr(self, "_with_tests"):
            self._with_tests = {k for k in discover_suites(self.repo) if k.startswith("swift:")}
        return self._with_tests

    def _xcode(self, line: str, where: str) -> list[Hit]:
        if "xcodebuild" not in line:
            return []
        cmd = line[line.index("xcodebuild"):]
        if not re.search(r"(?<![\w/.-])test(?![\w.-])", cmd):
            return []
        m = re.search(r"-scheme\s+(['\"]?)([^'\"\s]+)\1", cmd)
        if not m:
            return []
        scheme = m.group(2)
        if scheme not in self.schemes:
            self.problems.append(f"{where}: `xcodebuild test -scheme {scheme}`, a scheme project.yml does not define")
            return []
        return [Hit(f"xcode:{t}", f"scheme {scheme}") for t in self.schemes[scheme]]

    @staticmethod
    def _gradle(line: str) -> list[Hit]:
        if "gradlew" not in line:
            return []
        hits = [Hit("gradle:android/app/src/test", variant)
                for variant in re.findall(r"\btest(\w+)UnitTest\b", line)]
        hits += [Hit("gradle:android/app/src/androidTest", variant or "connected")
                 for variant in re.findall(r"\bconnected(\w*)AndroidTest\b", line)]
        return hits

    def _python(self, line: str, cwd: str, where: str) -> list[Hit]:
        dirs: list[tuple[str, bool]] = []
        if re.search(r"unittest\s+discover|defaultTestLoader\.discover", line):
            s = re.search(r"(?:\s-s\s+|discover\(\s*)(\"[^\"]+\"|'[^']+'|[^\s,)]+)", line)
            dirs.append((_join(cwd, s.group(1)) if s else cwd, False))
        else:
            m = re.search(r"-m\s+unittest\b([^;&|]*)", line)
            if m:
                # Named modules are a subset; a list the shell builds (`"${modules[@]}"`) is the folder.
                names = [t for t in m.group(1).split() if not t.startswith("-")]
                dirs.append((cwd, bool(names) and not any("$" in t for t in names)))
        for rt in re.findall(r"(\S*run_tests\.py)", line):
            dirs.append((posixpath.dirname(_join(cwd, rt)), False))
        hits = []
        for d, partial in dirs:
            if not any(posixpath.dirname(f) == d and posixpath.basename(f).startswith("test_")
                       for f in self.repo.files):
                self.problems.append(f"{where}: runs Python tests in {d}, which holds none")
                continue
            hits.append(Hit(f"python:{d}", "filtered: named modules" if partial else "", partial))
        return hits


# --- where each workflow is started from -----------------------------------------------------------------

def _trigger_summary(wf: cw.Workflow) -> str:
    parts, filtered = [], False
    if "push" in wf.triggers:
        branches = (wf.triggers["push"] or {}).get("branches")
        parts.append("push " + "/".join(map(str, branches)) if branches else "push")
        filtered |= bool({"paths", "paths-ignore"} & set(wf.triggers["push"] or {}))
    if "pull_request" in wf.triggers:
        parts.append("PR")
        filtered |= bool({"paths", "paths-ignore"} & set(wf.triggers["pull_request"] or {}))
    return " · ".join(parts) + (", path-filtered" if filtered else "")


def _own_category(wf: cw.Workflow) -> str | None:
    if wf.file in RELEASE_WORKFLOWS:
        return "release"
    if {"push", "pull_request"} & set(wf.triggers):
        return "ci"
    if set(wf.triggers) - {"workflow_call"}:
        return "other"
    return None


def routes(flows: dict[str, cw.Workflow], problems: list[str]) -> dict[str, list[tuple[str, ...]]]:
    """For every workflow, the chains of workflow files from a workflow that starts on its own to it."""
    callers: dict[str, list[str]] = {}
    for path, wf in flows.items():
        for job in wf.jobs.values():
            if not job.uses.startswith("./.github/workflows/"):
                continue
            callee = job.uses[2:].split("@", 1)[0]
            target = flows.get(callee)
            if target is None:
                problems.append(f"{wf.file} › {job.id}: uses {callee}, which does not exist")
            elif "workflow_call" not in target.triggers:
                problems.append(f"{wf.file} › {job.id}: uses {target.file}, which has no workflow_call trigger")
            else:
                callers.setdefault(callee, []).append(path)

    memo: dict[str, list[tuple[str, ...]]] = {}

    def walk(path: str, stack: tuple[str, ...]) -> list[tuple[str, ...]]:
        if path in memo:
            return memo[path]
        out = [(path,)] if _own_category(flows[path]) else []
        for c in sorted(set(callers.get(path, []))):
            if c not in stack:
                out += [r + (path,) for r in walk(c, stack + (path,))]
        memo[path] = out
        return out

    return {p: walk(p, ()) for p in flows}


# --- the inventory ---------------------------------------------------------------------------------------

def build(root: Path = ROOT) -> Inventory:
    repo = Repo(root)
    inv = Inventory(suites=discover_suites(repo))
    rec = Recogniser(repo)
    flows = cw.load_workflows(repo.tree)
    chains = routes(flows, inv.problems)

    for path, wf in sorted(flows.items()):
        for job in wf.jobs.values():
            if job.uses:
                continue
            hits: list[tuple[Hit, str]] = []
            for combo in job.matrix:
                for step in job.steps:
                    if not cw.condition_holds(step.condition, combo):
                        continue
                    wd = cw.substitute_matrix(step.working_directory or job.default_working_directory, combo)
                    if wd and "${{" not in wd and not repo.exists(wd):
                        inv.problems.append(f"{wf.file} › {job.id}: working directory {wd} does not exist")
                        continue
                    run = cw.substitute_matrix(step.run, combo)
                    for hit in rec.scan(run, wd or ".", f"{wf.file} › {job.id}"):
                        hits.append((hit, combo_label(combo, hit)))
            for chain in chains.get(path, []):
                root_wf = flows[chain[0]]
                category = _own_category(root_wf) or "other"
                via = " → ".join(f"`{flows[p].file}`" for p in chain[:-1])
                base = (f"{via} → " if via else "") + f"`{wf.file}` › {job.id}"
                trig = _trigger_summary(root_wf) if category == "ci" else ""
                for hit, extra in hits:
                    detail = ", ".join(x for x in (hit.detail, extra, trig) if x)
                    inv.entries.append(Entry(hit.suite, category, base + (f" ({detail})" if detail else ""),
                                             hit.partial))

    local = repo.text(LOCAL_TESTS)
    if not local:
        inv.problems.append(f"{LOCAL_TESTS} is missing")
    for hit in rec.scan(local, ".", LOCAL_TESTS, local):
        why = {"swift": "when it or a package it depends on changes", "xcode": "for the paths app-build.yml watches",
               "gradle": "for the paths android.yml watches"}.get(hit.suite.split(":", 1)[0], "")
        detail = ", ".join(x for x in (hit.detail, why) if x)
        inv.entries.append(Entry(hit.suite, "local", "`local-tests.sh`" + (f" ({detail})" if detail else ""),
                                 hit.partial))
    inv.problems += rec.problems

    for suite_id, suite in sorted(inv.suites.items()):
        counted = [e for e in inv.entries if e.suite == suite_id and not e.partial
                   and e.category in ("ci", "local", "release")]
        if suite_id in MANUAL_ONLY:
            if counted:
                inv.problems.append(f"{suite_id} is listed as manual-only but runs in "
                                    f"{counted[0].label}; drop it from MANUAL_ONLY")
        elif not counted:
            inv.problems.append(f"{suite_id} ({suite.kind}) runs in no CI, local-tests.sh or release run; "
                                "add it to one, or to MANUAL_ONLY in Tools/test_inventory.py with the reason")
    for suite_id in sorted(set(MANUAL_ONLY) - set(inv.suites)):
        inv.problems.append(f"MANUAL_ONLY names {suite_id}, which does not exist")
    for e in inv.entries:
        if e.suite not in inv.suites:
            inv.problems.append(f"{e.label} runs {e.suite}, which is not a known suite")

    inv.exclusions = android_exclusions(repo, inv.problems)
    inv.skips = skips(repo)
    inv.roster = [(wf.name, wf.file, _push_filter(wf)) for _, wf in sorted(flows.items())
                  if "push" in wf.triggers and _push_on_main(wf)]
    inv.problems = sorted(set(inv.problems))
    return inv


def _push_filter(wf: cw.Workflow) -> str:
    f = wf.triggers.get("push") or {}
    if f.get("paths"):
        return ", ".join(f"`{p}`" for p in f["paths"])
    if f.get("paths-ignore"):
        return "every push except " + ", ".join(f"`{p}`" for p in f["paths-ignore"])
    return "every push"


def _push_on_main(wf: cw.Workflow) -> bool:
    f = wf.triggers.get("push") or {}
    if "branches" in f:
        return cw.filter_matches([str(b) for b in f["branches"]], "main")
    return not ("tags" in f or "tags-ignore" in f)


def combo_label(combo: dict, hit: Hit) -> str:
    """Matrix values that are not already the suite's own name, e.g. the runner of an app-build leg."""
    tail = hit.suite.split(":", 1)[1].rsplit("/", 1)[-1]
    return ", ".join(f"{v}" for k, v in sorted(combo.items())
                     if isinstance(v, (str, int)) and str(v) != tail and k not in ("destination", "extra_args")
                     and k in ("runner", "os"))


# --- Android exclusions ----------------------------------------------------------------------------------

def android_exclusions(repo: Repo, problems: list[str]) -> list[tuple[str, str, str]]:
    gradle = repo.text(GRADLE_FILE)
    lists = set(re.findall(r"(\w+)\.forEach\s*\{\s*excludeTestsMatching\(it\)", gradle))
    classes: dict[str, str] = {}
    for f in repo.files:
        if f.startswith(("android/app/src/test/", "android/app/src/androidTest/")) and f.endswith(".kt"):
            text = repo.text(f)
            pkg = re.search(r"^package\s+([\w.]+)", text, re.M)
            for cls in re.findall(r"^(?:(?:internal|open|abstract|data|private)\s+)*class\s+(\w+)", text, re.M):
                classes[f"{pkg.group(1)}.{cls}" if pkg else cls] = text
    out = []
    for name in sorted(lists):
        m = re.search(rf"val\s+{name}\s*=\s*listOf\((.*?)\n\)", gradle, re.S)
        if not m:
            problems.append(f"{GRADLE_FILE}: {name} is used for exclusions but its listOf(...) could not be read")
            continue
        for entry in re.findall(r"\"([^\"]+)\"", m.group(1)):
            status = _exclusion_status(entry, classes)
            out.append((name, entry, status))
            if status != "ok":
                problems.append(f"{GRADLE_FILE}: {name} excludes {entry!r}: {status}; a future test of that "
                                "name would be excluded silently")
    return out


def _exclusion_status(entry: str, classes: dict[str, str]) -> str:
    if "*" in entry:
        rx = re.compile(re.escape(entry).replace(r"\*", ".*"))
        return "ok" if any(rx.fullmatch(c) or rx.match(c) for c in classes) else "matches no test class"
    if entry in classes:
        return "ok"
    for i in range(len(entry), 0, -1):
        if entry[i - 1] != ".":
            continue
        cls, method = entry[:i - 1], entry[i:]
        if cls in classes:
            text = classes[cls]
            if f"fun `{method}`" in text or re.search(rf"\bfun\s+{re.escape(method)}\s*\(", text):
                return "ok"
            return f"class {cls.rsplit('.', 1)[-1]} has no test {method!r}"
    return "no such test class"


# --- skips ------------------------------------------------------------------------------------------------

SKIP_PATTERNS = {
    ".swift": re.compile(r"\bXCTSkip(?:If|Unless)?\b"),
    ".kt": re.compile(r"@Ignore\b|\bassume(?:True|False|NotNull|That)\s*\("),
    ".py": re.compile(r"\.skipTest\(|@unittest\.skip|\bskip(?:If|Unless)\("),
}


def skips(repo: Repo) -> dict[str, int]:
    out = {}
    for f in repo.files:
        ext = posixpath.splitext(f)[1]
        if ext not in SKIP_PATTERNS or repo.is_link(f) or f == "Tools/test_inventory.py":
            continue
        in_tests = (re.match(r"(Packages|Tools)/[^/]+/Tests/", f) or f.startswith(("StrandTests/", "StrandiOSTests/",
                    "android/app/src/test/", "android/app/src/androidTest/"))
                    or (ext == ".py" and posixpath.basename(f).startswith("test_")))
        if in_tests:
            n = len(SKIP_PATTERNS[ext].findall(repo.text(f)))
            if n:
                out[f] = n
    return out


# --- TEST_MATRIX.md --------------------------------------------------------------------------------------

def render(inv: Inventory) -> str:
    lines = [
        "<!-- GENERATED by Tools/test_inventory.py. Do not edit by hand: run "
        "`python3 Tools/test_inventory.py --write`. -->",
        "",
        "# Test matrix",
        "",
        "Which test suite runs where, read from the Package.swift manifests, `project.yml`, the Android source "
        "sets, the Python test files, `.github/workflows/*.yml` and `Tools/local-tests.sh`. "
        "`Tools/test_inventory.py` runs on every push (`tools-python.yml`) and fails when a suite runs nowhere, "
        "when an entry points at nothing, when an Android exclusion names no test, or when this file is stale.",
        "",
        "A suite counts as running when push/PR CI, a `local-tests.sh` leg (required by `.githooks/pre-push` for "
        "a push to main) or a release gate runs it unfiltered. `local-tests.sh` runs a leg only when the change "
        "needs it (`Tools/local_tests_select.py`).",
        "",
        "## Suites",
        "",
        "| Suite | Kind | " + " | ".join(t for _, t in CATEGORY_COLUMNS) + " |",
        "|---|---|" + "---|" * len(CATEGORY_COLUMNS),
    ]
    for suite_id, suite in sorted(inv.suites.items()):
        cells = []
        for cat, _ in CATEGORY_COLUMNS:
            labels = sorted({e.label + (" (filtered)" if e.partial and "filtered" not in e.label else "")
                             for e in inv.entries if e.suite == suite_id and e.category == cat})
            cells.append("<br>".join(labels) or "–")
        if suite_id in MANUAL_ONLY and all(c == "–" for c in cells[:3]):
            cells[3] = (cells[3] if cells[3] != "–" else "") + ("<br>" if cells[3] != "–" else "") + "**manual only**"
        kind = suite.kind + (f" ({suite.note})" if suite.note else "")
        lines.append(f"| `{suite.path}` | {kind} | " + " | ".join(cells) + " |")

    lines += ["", "## Manual only", "", "Allowed in `MANUAL_ONLY` of `Tools/test_inventory.py`, each with its reason.",
              "", "| Suite | Reason |", "|---|---|"]
    for suite_id, reason in sorted(MANUAL_ONLY.items()):
        lines.append(f"| `{suite_id.split(':', 1)[1]}` | {reason} |")

    lines += ["", "## Push to main: workflows that must report",
              "",
              "`.githooks/pre-push` requires a successful run of each of these whose filter matches the files the "
              "target commit changed (`Tools/pre_push_ci.py`), plus success of every other run of that commit.",
              "", "| Workflow | File | Push path filter |", "|---|---|---|"]
    for name, file, paths in inv.roster:
        lines.append(f"| {name} | `{file}` | {paths} |")

    lines += ["", "## Android test exclusions", "",
              f"Read from `{GRADLE_FILE}` (every list passed to `excludeTestsMatching`).", "",
              "| List | Entry | Status |", "|---|---|---|"]
    for name, entry, status in inv.exclusions:
        lines.append(f"| `{name}` | `{entry}` | {status} |")

    lines += ["", "## Skips", "",
              "Calls that skip a test at run time (`XCTSkip`, Kotlin `assume…`/`@Ignore`, Python `skip…`), per "
              "file. A new one changes this file, so it shows in review.", "", "| File | Count |", "|---|---|"]
    for f, n in sorted(inv.skips.items()):
        lines.append(f"| `{f}` | {n} |")
    return "\n".join(lines) + "\n"


def counts(inv: Inventory, root: Path = ROOT) -> dict[str, int]:
    repo = Repo(root)
    out = {}
    for suite_id, suite in inv.suites.items():
        base = suite.path if not suite_id.startswith("swift:") else f"{suite.path}/Tests"
        files = [f for f in repo.files if f.startswith(base + "/") or f == base]
        out[suite_id] = sum(len(re.findall(r"func test\w*\s*\(|@Test\b|def test_\w+", repo.text(f)))
                            for f in files if f.endswith((".swift", ".kt", ".py")))
    return out


# --- the gate as tests -----------------------------------------------------------------------------------

class InventoryGateTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.inv = build(ROOT)

    def test_every_suite_runs_somewhere_and_every_entry_points_at_something(self):
        self.assertEqual(self.inv.problems, [], "\n" + "\n".join(self.inv.problems))

    def test_the_known_gaps_stay_closed(self):
        """The suites I18N_CI_PLAN T1 and T4 found running nowhere."""
        for suite in ("swift:Packages/NoopCoreJNI", "xcode:NOOPiOSTests", "xcode:StrandTests",
                      "gradle:android/app/src/test"):
            with self.subTest(suite=suite):
                self.assertIn(suite, self.inv.suites)
                self.assertTrue(any(e.suite == suite and not e.partial and e.category in ("ci", "local", "release")
                                    for e in self.inv.entries))

    def test_test_matrix_is_current(self):
        committed = (ROOT / MATRIX).read_text(encoding="utf-8") if (ROOT / MATRIX).exists() else ""
        self.assertEqual(committed, render(self.inv),
                         f"{MATRIX} is stale: run `python3 Tools/test_inventory.py --write` and commit it")


class RecogniserTest(unittest.TestCase):
    """The recognisers on fixed command lines from the real workflows and scripts."""

    @classmethod
    def setUpClass(cls):
        cls.rec = Recogniser(Repo(ROOT), ["Packages/WhoopStore", "Tools/SleepBench"])

    def suites(self, text: str, cwd: str = ".", script: str = "") -> list[tuple[str, str, bool]]:
        return [(h.suite, h.detail, h.partial) for h in self.rec.scan(text, cwd, "fixture", script)]

    def test_swift(self):
        self.assertEqual(self.suites("swift test", "Packages/WhoopStore"), [("swift:Packages/WhoopStore", "", False)])
        self.assertEqual(self.suites("swift test --package-path Packages/WhoopStore --filter ReadOnlyStoreTests"),
                         [("swift:Packages/WhoopStore", "filtered", True)])
        self.assertEqual(self.suites('(cd "$pkg" && swift test)', ".", "python3 Tools/local_tests_select.py"),
                         [("swift:Packages/WhoopStore", "", False), ("swift:Tools/SleepBench", "", False)])
        script = "PACKAGES=(WhoopProtocol # pure\n  WhoopStore)\nfor p in \"${PACKAGES[@]}\"; do\n"
        self.assertEqual(self.suites('(cd "Packages/$p" && swift test)', ".", script),
                         [("swift:Packages/WhoopProtocol", "", False), ("swift:Packages/WhoopStore", "", False)])

    def test_xcodebuild_test_but_not_build(self):
        self.assertEqual(self.suites("xcodebuild -scheme Strand -configuration Debug -destination 'platform=macOS' test"),
                         [("xcode:StrandTests", "scheme Strand", False)])
        self.assertEqual(self.suites("xcodebuild -scheme NOOPiOS -destination 'generic/platform=iOS' build"), [])
        self.assertEqual(self.suites('xcodebuild -scheme NOOPiOS -derivedDataPath "$D/ios" test -quiet 2>&1 | tee x'),
                         [("xcode:NOOPiOSTests", "scheme NOOPiOS", False)])

    def test_gradle(self):
        self.assertEqual(self.suites("./gradlew testFullDebugUnitTest testDemoDebugUnitTest"),
                         [("gradle:android/app/src/test", "FullDebug", False),
                          ("gradle:android/app/src/test", "DemoDebug", False)])
        self.assertEqual(self.suites("./gradlew assembleFullDebugAndroidTest"), [])
        self.assertEqual(self.suites("./gradlew connectedFullDebugAndroidTest"),
                         [("gradle:android/app/src/androidTest", "FullDebug", False)])

    def test_python(self):
        self.assertEqual(self.suites("python3 -m unittest discover -p 'test_*.py'", "Tools"),
                         [("python:Tools", "", False)])
        self.assertEqual(self.suites("cd Tools && python3 -m unittest discover -p 'test_*.py'"),
                         [("python:Tools", "", False)])
        self.assertEqual(self.suites("suite = unittest.defaultTestLoader.discover('.', pattern='test_*.py')",
                                     "Tools/linux-capture"), [("python:Tools/linux-capture", "", False)])
        self.assertEqual(self.suites("python3 Tools/EcgPpgReference/run_tests.py"),
                         [("python:Tools/EcgPpgReference", "", False)])
        self.assertEqual(self.suites('python3 -m unittest -v "${modules[@]}"', "Tools"), [("python:Tools", "", False)])
        self.assertEqual(self.suites("python3 -m unittest test_prune_stale_branches -v", "Tools"),
                         [("python:Tools", "filtered: named modules", True)])

    def test_a_scheme_that_does_not_exist_is_a_problem(self):
        rec = Recogniser(Repo(ROOT), [])
        rec.scan("xcodebuild -scheme Nope test", ".", "fixture")
        self.assertTrue(any("Nope" in p for p in rec.problems))

    def test_exclusion_status(self):
        classes = {"com.noop.ui.A": "class A {\n  @Test fun `does a thing`() {}\n  @Test fun plain() {}\n}"}
        self.assertEqual(_exclusion_status("com.noop.ui.A.does a thing", classes), "ok")
        self.assertEqual(_exclusion_status("com.noop.ui.A.plain", classes), "ok")
        self.assertEqual(_exclusion_status("com.noop.ui.A", classes), "ok")
        self.assertIn("has no test", _exclusion_status("com.noop.ui.A.gone", classes))
        self.assertEqual(_exclusion_status("com.noop.ui.Gone.x", classes), "no such test class")


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    ap.add_argument("--write", action="store_true", help=f"regenerate {MATRIX}")
    ap.add_argument("--check", action="store_true", help="exit 1 on a problem or a stale matrix")
    ap.add_argument("--counts", action="store_true", help="approximate test count per suite")
    args = ap.parse_args(argv)
    inv = build(ROOT)
    text = render(inv)
    if args.counts:
        for suite_id, n in sorted(counts(inv).items()):
            print(f"{n:6d}  {suite_id}")
        return 0
    if args.write:
        (ROOT / MATRIX).write_text(text, encoding="utf-8")
        print(f"wrote {MATRIX}")
    for p in inv.problems:
        print(f"problem: {p}", file=sys.stderr)
    stale = (ROOT / MATRIX).read_text(encoding="utf-8") != text if (ROOT / MATRIX).exists() else True
    if args.check:
        if stale:
            print(f"problem: {MATRIX} is stale; run with --write", file=sys.stderr)
        return 1 if inv.problems or stale else 0
    if not args.write:
        print(text)
    return 1 if inv.problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
