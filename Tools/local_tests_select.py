#!/usr/bin/env python3
"""Which local test legs a change needs: the one resolver behind `Tools/local-tests.sh` and `.githooks/pre-push`.

`local-tests.sh` runs what no CI runs on a push, and `pre-push` refuses a push to `main` without a passing
run for exactly that tree. Both used to carry their own `case` lists of paths, and the lists drifted: the
Android leg missed `Strand/**` although `android.yml` names it (I18N_CI_PLAN T6), a package change ran
only that package's tests and none of the packages built on it (T5), and the Android core
(`Packages/NoopCoreJNI`) ran only when a file in its own folder changed, never for the seven packages it
is built from or the app files linked into it (T1). So the selection lives here, read from the files
that define it, and both callers ask this one resolver.

What decides each leg:

- **Packages.** Every `Package.swift` under `Packages/` and `Tools/` is read for its `.package(path:)`
  dependencies. A package is selected when a file under it changes, when the target of a symlink inside
  it changes (NoopCoreJNI compiles app files from `Strand/` and runs `StrandTests` files through links),
  or when its tests name a repository path as a string literal and that path changes (the parity oracles
  under `android/app/src/test/resources`). Then every package that depends on a selected one, directly
  or not, is selected too. Only packages with a test target run.
- **Android** (`android` leg): a path matching the `paths` filter of `.github/workflows/android.yml`,
  read from that file, so the two cannot drift again.
- **Apple apps** (`app` leg: macOS StrandTests and the iOS NOOPiOSTests): a path matching the `paths`
  filter of `.github/workflows/app-build.yml`, plus `StrandiOSTests/**`, which that workflow does not
  watch because it never runs the iOS tests. A change under `Packages/<X>/` counts only when the apps
  link X (the `packages:` of `project.yml` and what they depend on): the Android core and the local
  access CLI are not part of either app.

The files are read from a commit (`--head`, default HEAD), never from the checkout, so the hook judges
the commit it is about to push.

Limits: a test that reads a repository file through a path it builds at run time (not one literal) is
not seen; the workflows' own filters share that limit.

Usage:
    local_tests_select.py --base REF [--head REF] [--format shell|legs|explain]
"""

from __future__ import annotations

import argparse
import posixpath
import re
import shlex
import subprocess
import sys
from dataclasses import dataclass, field
from pathlib import Path

import ci_workflows as cw

PACKAGE_ROOTS = ("Packages", "Tools")

# app-build.yml compiles the iOS app but never runs NOOPiOSTests, so it does not watch their folder; the
# local app leg does run them.
APP_EXTRA_PATHS = ["StrandiOSTests/**"]


@dataclass
class PackageInfo:
    path: str                                       # repo-relative, e.g. Packages/WhoopStore
    deps: set[str] = field(default_factory=set)     # repo-relative paths of path dependencies
    has_tests: bool = False
    linked: set[str] = field(default_factory=set)   # repo paths that symlinks inside the package point at
    test_reads: set[str] = field(default_factory=set)  # repo path prefixes its tests name as literals

    @property
    def name(self) -> str:
        return self.path.rsplit("/", 1)[-1]


@dataclass
class RepoFacts:
    packages: dict[str, PackageInfo]
    app_packages: set[str]          # package paths compiled into the Apple apps (closure over deps)
    android_paths: list[str]
    app_paths: list[str]


@dataclass
class Selection:
    app: bool = False
    android: bool = False
    packages: list[str] = field(default_factory=list)      # in dependency order, Packages/ before Tools/
    reasons: dict[str, str] = field(default_factory=dict)  # leg token -> why

    def legs(self) -> list[str]:
        """The stamp tokens: one per package, then `app`, then `android`."""
        return ([f"pkg:{p}" for p in self.packages] + (["app"] if self.app else [])
                + (["android"] if self.android else []))


# --- reading the repository --------------------------------------------------------------------------------

_PATH_DEP = re.compile(r"\.package\(\s*path:\s*\"([^\"]+)\"")
_LITERAL = re.compile(r"\"([A-Za-z][A-Za-z0-9_.-]*/[^\"\\\s]*)")


def _strip_comments(swift: str) -> str:
    return re.sub(r"//[^\n]*", "", swift)


def load_facts(tree: cw.GitTree) -> RepoFacts:
    packages: dict[str, PackageInfo] = {}
    for root in PACKAGE_ROOTS:
        for name in tree.listdir(root):
            manifest = tree.read(f"{root}/{name}/Package.swift")
            if manifest is None:
                continue
            path = f"{root}/{name}"
            code = _strip_comments(manifest)
            info = PackageInfo(path=path, has_tests=".testTarget(" in code)
            for dep in _PATH_DEP.findall(code):
                info.deps.add(posixpath.normpath(posixpath.join(path, dep)))
            for link, target in tree.symlinks(path).items():
                resolved = posixpath.normpath(posixpath.join(posixpath.dirname(link), target.strip()))
                if not resolved.startswith("..") and not resolved.startswith(path + "/"):
                    info.linked.add(resolved)
            packages[path] = info

    top_level = set(tree.listdir(""))
    for info in packages.values():
        test_files = [p for p in tree.files(f"{info.path}/Tests") if p.endswith(".swift")]
        links = tree.symlinks(f"{info.path}/Tests")
        real = [posixpath.normpath(posixpath.join(posixpath.dirname(p), links[p].strip()))
                if p in links else p for p in test_files]
        for text in tree.read_many(real).values():
            for lit in _LITERAL.findall(text):
                lit = lit.rstrip(".,;:)")
                if lit.split("/", 1)[0] in top_level and (tree.exists(lit) or tree.exists(lit.rstrip("/"))):
                    if not lit.startswith(info.path + "/"):
                        info.test_reads.add(lit.rstrip("/"))

    app_packages: set[str] = set()
    project = cw.yaml.safe_load(tree.read("project.yml") or "") or {}
    for spec in (project.get("packages") or {}).values():
        local = (spec or {}).get("path") if isinstance(spec, dict) else None
        if local:
            app_packages.add(posixpath.normpath(local))
    app_packages = _closure(app_packages, {p: i.deps for p, i in packages.items()})

    android = cw.load_workflow(tree, "android.yml").paths_for("push", "pull_request")
    app = cw.load_workflow(tree, "app-build.yml").paths_for("pull_request", "push") + APP_EXTRA_PATHS
    if not android or not app:
        raise ValueError("android.yml or app-build.yml lost its paths filter; the legs cannot be selected")
    return RepoFacts(packages=packages, app_packages=app_packages, android_paths=android, app_paths=app)


def _closure(start: set[str], edges: dict[str, set[str]]) -> set[str]:
    seen, todo = set(start), list(start)
    while todo:
        for nxt in edges.get(todo.pop(), set()):
            if nxt not in seen:
                seen.add(nxt)
                todo.append(nxt)
    return seen


# --- the selection -----------------------------------------------------------------------------------------

def _under(path: str, prefix: str) -> bool:
    return path == prefix or path.startswith(prefix.rstrip("/") + "/")


def select(changed: list[str], facts: RepoFacts) -> Selection:
    sel = Selection()
    hit: dict[str, str] = {}
    for pkg in sorted(facts.packages.values(), key=lambda i: i.path):
        for p in changed:
            if _under(p, pkg.path):
                hit.setdefault(pkg.path, f"changed: {p}")
            elif any(_under(p, t) for t in pkg.linked):
                hit.setdefault(pkg.path, f"links {p}")
            elif any(_under(p, t) for t in pkg.test_reads):
                hit.setdefault(pkg.path, f"its tests read {p}")

    dependents: dict[str, set[str]] = {}
    for pkg in facts.packages.values():
        for dep in pkg.deps:
            dependents.setdefault(dep, set()).add(pkg.path)
    reasons = dict(hit)
    todo = sorted(hit)
    while todo:
        cur = todo.pop(0)
        for d in sorted(dependents.get(cur, ())):
            if d not in reasons:
                reasons[d] = f"depends on {cur.rsplit('/', 1)[-1]}"
                todo.append(d)

    runnable = {p for p in reasons if facts.packages[p].has_tests}
    sel.packages = _dependency_order(runnable, facts)
    sel.reasons = {f"pkg:{p}": reasons[p] for p in sel.packages}

    known = set(facts.packages)
    for p in changed:
        if not cw.filter_matches(facts.app_paths, p):
            continue
        owner = next((k for k in known if _under(p, k)), None)
        if owner is not None and owner not in facts.app_packages:
            continue    # e.g. Packages/NoopCoreJNI: not compiled into either app
        sel.app = True
        sel.reasons.setdefault("app", f"changed: {p}")
    for p in changed:
        if cw.filter_matches(facts.android_paths, p):
            sel.android = True
            sel.reasons.setdefault("android", f"changed: {p}")
    return sel


def _dependency_order(selected: set[str], facts: RepoFacts) -> list[str]:
    """Dependencies first; a package whose files another links in counts as a dependency for the order."""
    order: list[str] = []
    visiting: set[str] = set()

    def before(p: str) -> set[str]:
        owners = {k for k in facts.packages for t in facts.packages[p].linked if _under(t, k)}
        return facts.packages[p].deps | owners

    def visit(p: str) -> None:
        if p in order or p in visiting:
            return
        visiting.add(p)
        for d in sorted(before(p)):
            if d in selected:
                visit(d)
        visiting.discard(p)
        order.append(p)

    for root in PACKAGE_ROOTS:
        for p in sorted(x for x in selected if x.startswith(root + "/")):
            visit(p)
    return order


def universe(facts: RepoFacts) -> list[str]:
    """Every package this selection can ever run, for the test inventory."""
    return sorted(p for p, i in facts.packages.items() if i.has_tests)


# --- command line ------------------------------------------------------------------------------------------

def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0])
    ap.add_argument("--base", required=True, help="the commit the change is measured against")
    ap.add_argument("--head", default="HEAD", help="the commit whose tree is tested (default HEAD)")
    ap.add_argument("--format", choices=["shell", "legs", "explain"], default="explain")
    args = ap.parse_args(argv)

    root = Path(subprocess.run(["git", "rev-parse", "--show-toplevel"], check=True, capture_output=True,
                               text=True).stdout.strip())
    try:
        facts = load_facts(cw.GitTree(root, args.head))
        sel = select(cw.changed_paths(root, args.base, args.head), facts)
    except (subprocess.CalledProcessError, FileNotFoundError, ValueError) as e:
        detail = e.stderr.strip() if isinstance(e, subprocess.CalledProcessError) and e.stderr else str(e)
        print(f"local_tests_select: cannot work out the test legs: {detail}", file=sys.stderr)
        return 2

    if args.format == "shell":
        print(f"APP={int(sel.app)}")
        print(f"ANDROID={int(sel.android)}")
        print("PACKAGES=(" + " ".join(shlex.quote(p) for p in sel.packages) + ")")
    elif args.format == "legs":
        print(" ".join(sel.legs()))
    else:
        if not sel.legs():
            print("nothing app-, package- or Android-side changed")
        for leg in sel.legs():
            print(f"{leg:<34} {sel.reasons.get(leg, '')}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
