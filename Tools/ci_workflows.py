#!/usr/bin/env python3
"""Read `.github/workflows/*.yml` the way GitHub does, for the tools that must agree with it.

Three tools need the same facts about the workflows and must not each keep their own copy:

- `Tools/local_tests_select.py` reads the Android and app path lists, so `Tools/local-tests.sh` runs the
  Android leg for exactly the paths `android.yml` names (it once kept its own list and lost `Strand/**`);
- `Tools/pre_push_ci.py` works out which workflows a push to `main` must have started;
- `Tools/test_inventory.py` finds which job runs which test suite.

So the trigger and path-filter semantics live here, once. Files are read through a `Tree`, either the
working tree or a commit (`GitTree`), so a hook can ask about the commit being pushed rather than about
whatever happens to be checked out.

Path filters follow GitHub's filter-pattern cheat sheet: `*` does not cross `/`, `**` does, `**/` also
matches nothing (the root), `?` and `+` quantify the preceding character, `[...]` is a class, a leading
`!` negates, and the last matching pattern decides.
"""

from __future__ import annotations

import itertools
import re
import subprocess
from dataclasses import dataclass, field
from pathlib import Path

import yaml

WORKFLOW_DIR = ".github/workflows"


# --- file access -------------------------------------------------------------------------------------------

class Tree:
    """The working tree under `root`."""

    def __init__(self, root: Path):
        self.root = Path(root)

    def read(self, path: str) -> str | None:
        p = self.root / path
        try:
            return p.read_text(encoding="utf-8")
        except (FileNotFoundError, IsADirectoryError, NotADirectoryError):
            return None

    def exists(self, path: str) -> bool:
        return (self.root / path).exists()

    def listdir(self, path: str) -> list[str]:
        p = self.root / path
        return sorted(c.name for c in p.iterdir()) if p.is_dir() else []


class GitTree(Tree):
    """The tree of one commit, read from git objects (a hook must see the pushed commit, not the checkout)."""

    def __init__(self, root: Path, rev: str):
        super().__init__(root)
        self.rev = rev
        out = _git(root, "ls-tree", "-r", "-t", "-z", "--full-tree", rev)
        self.entries: dict[str, tuple[str, str]] = {}   # path -> (mode, object id)
        for item in out.split("\0"):
            if not item:
                continue
            meta, path = item.split("\t", 1)
            mode, _kind, oid = meta.split(" ")
            self.entries[path] = (mode, oid)
        self._cache: dict[str, str] = {}

    def read(self, path: str) -> str | None:
        entry = self.entries.get(path)
        if entry is None or entry[0] == "040000":
            return None
        if path not in self._cache:
            self._cache[path] = _git(self.root, "cat-file", "-p", entry[1])
        return self._cache[path]

    def read_many(self, paths: list[str]) -> dict[str, str]:
        """Contents of many blobs in one `git cat-file --batch` call."""
        wanted = [p for p in paths if p in self.entries and self.entries[p][0] != "040000"]
        missing = [p for p in wanted if p not in self._cache]
        if missing:
            proc = subprocess.run(["git", "cat-file", "--batch"], cwd=self.root, check=True,
                                  input="".join(self.entries[p][1] + "\n" for p in missing).encode(),
                                  capture_output=True)
            data, pos = proc.stdout, 0
            for p in missing:
                header_end = data.index(b"\n", pos)
                size = int(data[pos:header_end].split(b" ")[2])
                start = header_end + 1
                self._cache[p] = data[start:start + size].decode("utf-8", "replace")
                pos = start + size + 1
        return {p: self._cache[p] for p in wanted}

    def exists(self, path: str) -> bool:
        return path in self.entries

    def listdir(self, path: str) -> list[str]:
        prefix = path.rstrip("/") + "/" if path.strip("/") else ""
        return sorted({p[len(prefix):].split("/", 1)[0] for p in self.entries if p.startswith(prefix)})

    def symlinks(self, under: str) -> dict[str, str]:
        """Every symlink below `under`, mapped to its raw target."""
        prefix = under.rstrip("/") + "/"
        links = [p for p, (mode, _) in self.entries.items() if mode == "120000" and p.startswith(prefix)]
        return self.read_many(links)

    def files(self, under: str = "") -> list[str]:
        prefix = under.rstrip("/") + "/" if under else ""
        return sorted(p for p, (mode, _) in self.entries.items()
                      if mode != "040000" and p.startswith(prefix))


def _git(root: Path, *args: str) -> str:
    return subprocess.run(["git", *args], cwd=root, check=True, capture_output=True,
                          text=True).stdout


def changed_paths(root: Path, base: str, head: str) -> list[str]:
    """Paths that differ between two commits; a rename lists both sides, so a move out of a package counts."""
    out = _git(root, "diff", "--name-only", "--no-renames", "-z", base, head)
    return sorted(p for p in out.split("\0") if p)


# --- GitHub filter patterns --------------------------------------------------------------------------------

def _glob_regex(pattern: str) -> re.Pattern[str]:
    out, i = [], 0
    while i < len(pattern):
        c = pattern[i]
        if c == "\\" and i + 1 < len(pattern):
            out.append(re.escape(pattern[i + 1]))
            i += 2
            continue
        if pattern.startswith("**/", i):
            out.append("(?:.*/)?")
            i += 3
            continue
        if pattern.startswith("**", i):
            out.append(".*")
            i += 2
            continue
        if c == "*":
            out.append("[^/]*")
        elif c in "?+":
            out.append(c)
        elif c == "[":
            end = pattern.find("]", i + 1)
            if end == -1:
                out.append(re.escape(c))
            else:
                out.append(pattern[i:end + 1])
                i = end
        else:
            out.append(re.escape(c))
        i += 1
    return re.compile("".join(out) + r"\Z")


def filter_matches(patterns: list[str], value: str) -> bool:
    """GitHub semantics: patterns apply in order, `!` excludes, the last match wins."""
    included = False
    for raw in patterns:
        raw = str(raw)
        negate = raw.startswith("!")
        pat = raw[1:] if negate else raw
        if _glob_regex(pat).match(value):
            included = not negate
    return included


# --- workflows ---------------------------------------------------------------------------------------------

@dataclass
class Step:
    name: str
    run: str
    uses: str
    working_directory: str
    condition: str
    with_: dict


@dataclass
class Job:
    id: str
    runs_on: str
    uses: str                      # a reusable workflow this job calls, if any
    default_working_directory: str
    condition: str
    matrix: list[dict]             # expanded combinations; [{}] when there is no matrix
    steps: list[Step]
    needs: list[str]


@dataclass
class Workflow:
    path: str                      # .github/workflows/x.yml
    name: str
    triggers: dict                 # event -> filter dict (empty dict when unfiltered)
    jobs: dict[str, Job] = field(default_factory=dict)

    @property
    def file(self) -> str:
        return self.path.rsplit("/", 1)[-1]

    def paths_for(self, *events: str) -> list[str]:
        """The union of the `paths` filters of the given events, in order, without duplicates."""
        out: list[str] = []
        for event in events:
            for p in (self.triggers.get(event) or {}).get("paths") or []:
                if str(p) not in out:
                    out.append(str(p))
        return out

    def runs_on_push(self, branch: str, changed: list[str]) -> bool:
        """Whether a push of `changed` to `branch` starts this workflow."""
        if "push" not in self.triggers:
            return False
        f = self.triggers["push"] or {}
        if "branches" in f:
            if not filter_matches([str(b) for b in f["branches"]], branch):
                return False
        elif "branches-ignore" in f:
            if any(filter_matches([str(b)], branch) for b in f["branches-ignore"]):
                return False
        elif "tags" in f or "tags-ignore" in f:
            return False            # a tags-only push trigger never fires for a branch
        if "paths" in f:
            return any(filter_matches([str(p) for p in f["paths"]], c) for c in changed)
        if "paths-ignore" in f:
            ignore = [str(p) for p in f["paths-ignore"]]
            return any(not filter_matches(ignore, c) for c in changed)
        return True


def _triggers(doc: dict) -> dict:
    on = doc.get("on", doc.get(True))   # YAML 1.1 reads a bare `on` key as the boolean True
    if isinstance(on, str):
        return {on: {}}
    if isinstance(on, list):
        return {str(e): {} for e in on}
    if isinstance(on, dict):
        return {str(k): (v if isinstance(v, dict) else {}) for k, v in on.items()}
    return {}


def expand_matrix(strategy: dict | None) -> list[dict]:
    """The job's matrix combinations, with `include` and `exclude` applied as GitHub does."""
    matrix = (strategy or {}).get("matrix")
    if not isinstance(matrix, dict):
        return [{}]
    base_keys = [k for k in matrix if k not in ("include", "exclude")]
    lists = []
    for k in base_keys:
        v = matrix[k]
        lists.append(v if isinstance(v, list) else [v])
    combos = [dict(zip(base_keys, values)) for values in itertools.product(*lists)] if base_keys else []
    for exc in matrix.get("exclude") or []:
        combos = [c for c in combos if not all(c.get(k) == v for k, v in exc.items())]
    # An include extends the ORIGINAL combinations it does not contradict; one that extends none is a
    # combination of its own. Combinations an earlier include created are not original, so with no base
    # keys every include is its own combination.
    added: list[dict] = []
    for inc in matrix.get("include") or []:
        matched = False
        for c in combos:
            if all(c.get(k) == v for k, v in inc.items() if k in base_keys):
                c.update({k: v for k, v in inc.items() if k not in base_keys})
                matched = True
        if not matched:
            added.append(dict(inc))
    return (combos + added) or [{}]


def _parse_job(job_id: str, raw: dict) -> Job:
    steps = []
    for s in raw.get("steps") or []:
        if not isinstance(s, dict):
            continue
        steps.append(Step(name=str(s.get("name", "")), run=str(s.get("run", "") or ""),
                          uses=str(s.get("uses", "") or ""),
                          working_directory=str(s.get("working-directory", "") or ""),
                          condition=str(s.get("if", "") or ""), with_=dict(s.get("with") or {})))
    defaults = ((raw.get("defaults") or {}).get("run") or {})
    needs = raw.get("needs") or []
    return Job(id=job_id, runs_on=str(raw.get("runs-on", "")), uses=str(raw.get("uses", "") or ""),
               default_working_directory=str(defaults.get("working-directory", "") or ""),
               condition=str(raw.get("if", "") or ""), matrix=expand_matrix(raw.get("strategy")),
               steps=steps, needs=[needs] if isinstance(needs, str) else list(needs))


def parse_workflow(path: str, text: str) -> Workflow:
    doc = yaml.safe_load(text) or {}
    wf = Workflow(path=path, name=str(doc.get("name") or path), triggers=_triggers(doc))
    for job_id, raw in (doc.get("jobs") or {}).items():
        if isinstance(raw, dict):
            wf.jobs[str(job_id)] = _parse_job(str(job_id), raw)
    return wf


def load_workflows(tree: Tree) -> dict[str, Workflow]:
    """Every workflow in the tree, keyed by its path."""
    out = {}
    for name in tree.listdir(WORKFLOW_DIR):
        if name.endswith((".yml", ".yaml")):
            path = f"{WORKFLOW_DIR}/{name}"
            text = tree.read(path)
            if text is not None:
                out[path] = parse_workflow(path, text)
    return out


def load_workflow(tree: Tree, file: str) -> Workflow:
    """One workflow by file name; a missing file is an error, never an empty filter."""
    path = f"{WORKFLOW_DIR}/{file}"
    text = tree.read(path)
    if text is None:
        raise FileNotFoundError(f"{path} is missing; the path list it holds cannot be read")
    return parse_workflow(path, text)


def substitute_matrix(text: str, combo: dict) -> str:
    """Replace `${{ matrix.key }}` with the combination's value."""
    def repl(m: re.Match[str]) -> str:
        key = m.group(1)
        return str(combo[key]) if key in combo else m.group(0)
    return re.sub(r"\$\{\{\s*matrix\.([A-Za-z0-9_-]+)\s*\}\}", repl, text)


def condition_holds(condition: str, combo: dict) -> bool:
    """Evaluate the `matrix.x == 'v'` / `!=` conjunctions a step's `if:` uses; anything else counts as true."""
    cond = condition.strip()
    if cond.startswith("${{") and cond.endswith("}}"):
        cond = cond[3:-2].strip()
    if not cond or "||" in cond:
        return True
    for part in cond.split("&&"):
        m = re.fullmatch(r"\s*matrix\.([A-Za-z0-9_-]+)\s*(==|!=)\s*'([^']*)'\s*", part)
        if not m or m.group(1) not in combo:
            continue
        equal = str(combo[m.group(1)]) == m.group(3)
        if equal != (m.group(2) == "=="):
            return False
    return True
