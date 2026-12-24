#!/usr/bin/env python3
"""Pins when .githooks/pre-push lets a push to main through.

No CI runs StrandTests or the package tests on a push, so this hook is the only thing standing between
an untested app change and main. A hook nobody has seen refuse anything is not known to work, so each
case here runs the real script against a throwaway repository with a fabricated push line. GitHub is
replaced by a fake `gh` on PATH that answers from fixture runs in the shape of the REST API
(`GET /repos/{repo}/actions/runs?head_sha=...`), so no network is needed.

Standard `unittest`, discovered by `tools-python.yml` alongside the other Tools/ suites.
"""

from __future__ import annotations

import json
import os
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HOOK = Path(__file__).resolve().parent.parent / ".githooks" / "pre-push"
ZERO = "0" * 40

# Just enough of the real workflows for the hook's two halves: the path lists local_tests_select.py reads
# and one unfiltered push workflow.
WORKFLOWS = {
    ".github/workflows/android.yml": """name: Android CI
on:
  push:
    branches: [main]
    paths: ['android/**', '.github/workflows/android.yml', 'Packages/**', 'Strand/**']
jobs: {}
""",
    ".github/workflows/app-build.yml": """name: App build
on:
  pull_request:
    paths: ['Strand/**', 'StrandTests/**', 'StrandiOS/**', 'NOOPWatch/**', 'Packages/**', 'project.yml']
  workflow_dispatch:
jobs: {}
""",
    ".github/workflows/tools-python.yml": """name: Tools Python CI
on:
  push:
    branches: [main]
jobs: {}
""",
}

FAKE_GH = """#!/usr/bin/env python3
import json, os, re, sys
if os.environ.get("FAKE_GH_FAIL"):
    print("HTTP 502: bad gateway", file=sys.stderr); sys.exit(1)
url = sys.argv[2]
sha = re.search(r"head_sha=([0-9a-f]+)", url).group(1)
page = int(re.search(r"page=([0-9]+)", url.split("per_page")[1]).group(1))
runs = json.load(open(os.environ["FAKE_GH_RUNS"])).get(sha, []) if page == 1 else []
print(json.dumps({"total_count": len(runs), "workflow_runs": runs}))
"""


def run(path: str, name: str, sha: str, status: str = "completed", conclusion: str | None = "success",
        run_id: int = 1) -> dict:
    return {"id": run_id, "name": name, "path": path, "head_branch": "main", "head_sha": sha,
            "event": "push", "status": status, "conclusion": conclusion,
            "html_url": f"https://github.com/x/y/actions/runs/{run_id}"}


class PrePushTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        tmp = Path(self.tmp.name)
        self.repo = tmp / "repo"
        self.repo.mkdir()
        bin_dir = tmp / "bin"
        bin_dir.mkdir()
        gh = bin_dir / "gh"
        gh.write_text(FAKE_GH.replace("/usr/bin/env python3", sys.executable, 1))
        gh.chmod(gh.stat().st_mode | stat.S_IEXEC)
        self.runs_file = tmp / "runs.json"
        self.env = {**os.environ, "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@example.invalid",
                    "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@example.invalid",
                    "PATH": f"{bin_dir}{os.pathsep}{os.environ.get('PATH', '')}",
                    "FAKE_GH_RUNS": str(self.runs_file), "NOOP_PRE_PUSH_SETTLE_SECONDS": "0"}
        for var in ("NOOP_SKIP_LOCAL_TESTS", "NOOP_ALLOW_RED_MAIN", "FAKE_GH_FAIL"):
            self.env.pop(var, None)
        self.git("init", "-q", "-b", "main")
        self.git("config", "core.hooksPath", "/dev/null")
        self.base = self.commit({"README.md": "base\n", **WORKFLOWS})
        self.set_runs({self.base: self.green(self.base)})

    def tearDown(self):
        self.tmp.cleanup()

    # --- helpers ---------------------------------------------------------------------------------------

    def git(self, *args: str) -> str:
        return subprocess.run(["git", *args], cwd=self.repo, env=self.env, check=True,
                              capture_output=True, text=True).stdout.strip()

    def commit(self, files: dict[str, str], message: str = "change") -> str:
        for name, text in files.items():
            path = self.repo / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)
            self.git("add", name)
        self.git("commit", "-q", "-m", message)
        return self.git("rev-parse", "HEAD")

    def green(self, sha: str) -> list[dict]:
        return [run(".github/workflows/android.yml", "Android CI", sha, run_id=11),
                run(".github/workflows/tools-python.yml", "Tools Python CI", sha, run_id=12)]

    def set_runs(self, runs: dict[str, list[dict]]) -> None:
        self.runs_file.write_text(json.dumps(runs))

    def push(self, local: str, remote: str, **extra_env: str) -> subprocess.CompletedProcess:
        line = f"refs/heads/main {local} refs/heads/main {remote}\n"
        return subprocess.run(["bash", str(HOOK), "origin"], cwd=self.repo, input=line, text=True,
                              env={**self.env, **extra_env}, capture_output=True)

    def stamp(self, sha: str, legs: str) -> None:
        tree = self.git("rev-parse", f"{sha}^{{tree}}")
        stamps = Path(self.git("rev-parse", "--git-common-dir"))
        stamps = (self.repo / stamps) if not stamps.is_absolute() else stamps
        with open(stamps / "noop-local-tests", "a") as f:
            f.write(f"{tree} 2026-10-10T00:00:00Z {legs}\n")

    # --- (1) local test stamp -----------------------------------------------------------------------------

    def test_docs_only_push_needs_no_stamp(self):
        head = self.commit({"docs/x.md": "doc\n"})
        result = self.push(head, self.base)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_app_change_without_stamp_is_refused(self):
        head = self.commit({"Strand/App/A.swift": "let a = 1\n"})
        result = self.push(head, self.base)
        self.assertEqual(result.returncode, 1)
        self.assertIn("Tools/local-tests.sh", result.stderr)

    def test_package_and_project_changes_need_a_stamp(self):
        pkg = self.commit({"Packages/WhoopStore/Sources/WhoopStore/X.swift": "let x = 1\n"})
        self.assertEqual(self.push(pkg, self.base).returncode, 1)
        proj = self.commit({"project.yml": "name: x\n"})
        self.assertEqual(self.push(proj, pkg).returncode, 1)

    def test_stamp_for_the_pushed_tree_lets_it_through(self):
        head = self.commit({"StrandiOS/App/B.swift": "let b = 1\n"})
        self.stamp(head, "app")
        result = self.push(head, self.base)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_stamp_must_name_every_leg_the_tree_needs(self):
        """Strand/ feeds the Android core too, so an app-only run does not cover it (T6)."""
        head = self.commit({"Strand/App/A.swift": "let a = 1\n"})
        self.stamp(head, "app")
        result = self.push(head, self.base)
        self.assertEqual(result.returncode, 1)
        self.assertIn("android", result.stderr)
        self.stamp(head, "android")
        self.assertEqual(self.push(head, self.base).returncode, 0)

    def test_stamp_for_another_tree_does_not_count(self):
        first = self.commit({"Strand/App/A.swift": "let a = 1\n"})
        self.stamp(first, "app android")
        second = self.commit({"Strand/App/A.swift": "let a = 2\n"})
        self.assertEqual(self.push(second, self.base).returncode, 1)

    def test_a_skip_needs_its_reason_in_the_pushed_commits(self):
        head = self.commit({"NOOPWatch/C.swift": "let c = 1\n"})
        result = self.push(head, self.base, NOOP_SKIP_LOCAL_TESTS="1")
        self.assertEqual(result.returncode, 1, "the variable alone used to skip without a trace")
        self.assertIn("Local-tests: skipped", result.stderr)
        traced = self.commit({"NOOPWatch/C.swift": "let c = 2\n"},
                             "change\n\nLocal-tests: skipped (no Mac at hand; watch-only string)")
        result = self.push(traced, self.base)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("no Mac at hand", result.stderr)

    def test_an_empty_reason_is_not_a_reason(self):
        head = self.commit({"NOOPWatch/C.swift": "let c = 1\n"}, "change\n\nLocal-tests: skipped ( )")
        self.assertEqual(self.push(head, self.base).returncode, 1)

    def test_new_branch_and_deletion_are_not_checked(self):
        head = self.commit({"Strand/App/A.swift": "let a = 1\n"})
        self.assertEqual(self.push(head, ZERO).returncode, 0)
        self.assertEqual(self.push(ZERO, head).returncode, 0)

    def test_a_remote_main_this_clone_lacks_is_refused(self):
        head = self.commit({"docs/x.md": "doc\n"})
        result = self.push(head, "1" * 40)
        self.assertEqual(result.returncode, 1)
        self.assertIn("git fetch", result.stderr)

    # --- (2) CI on main -----------------------------------------------------------------------------------

    def push_docs(self, **extra_env: str) -> subprocess.CompletedProcess:
        head = self.commit({"docs/x.md": "doc\n"})
        return self.push(head, self.base, **extra_env)

    def test_red_main_is_refused(self):
        self.set_runs({self.base: [run(".github/workflows/android.yml", "Android CI", self.base,
                                       conclusion="failure", run_id=11),
                                   run(".github/workflows/tools-python.yml", "Tools Python CI", self.base,
                                       run_id=12)]})
        result = self.push_docs()
        self.assertEqual(result.returncode, 1)
        self.assertIn("Android CI: failure", result.stderr)

    def test_no_runs_at_all_is_not_green(self):
        self.set_runs({})
        result = self.push_docs()
        self.assertEqual(result.returncode, 1)
        self.assertIn("no workflow runs at all", result.stderr)

    def test_runs_still_going_are_not_green(self):
        self.set_runs({self.base: [run(".github/workflows/android.yml", "Android CI", self.base,
                                       status="in_progress", conclusion=None, run_id=11),
                                   run(".github/workflows/tools-python.yml", "Tools Python CI", self.base,
                                       run_id=12)]})
        result = self.push_docs()
        self.assertEqual(result.returncode, 1)
        self.assertIn("in_progress", result.stderr)

    def test_an_expected_run_that_never_registered_is_not_green(self):
        self.set_runs({self.base: [run(".github/workflows/tools-python.yml", "Tools Python CI", self.base)]})
        result = self.push_docs()
        self.assertEqual(result.returncode, 1)
        self.assertIn("no run registered: Android CI", result.stderr)

    def test_github_unreachable_is_not_green(self):
        result = self.push_docs(FAKE_GH_FAIL="1")
        self.assertEqual(result.returncode, 1)
        self.assertIn("NOT VERIFIED", result.stderr)

    def test_override_needs_its_reason_in_the_pushed_commits(self):
        self.set_runs({})
        result = self.push_docs(NOOP_ALLOW_RED_MAIN="1")
        self.assertEqual(result.returncode, 1, "the variable alone used to pass without a trace")
        self.assertIn("Main-CI: overridden", result.stderr)
        head = self.commit({"docs/y.md": "doc\n"}, "fix\n\nMain-CI: overridden (this is the fix for main)")
        result = self.push(head, self.base)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("this is the fix for main", result.stderr)


if __name__ == "__main__":
    unittest.main()
