#!/usr/bin/env python3
"""Pins Tools/ci_workflows.py: GitHub's path-filter and trigger semantics, and matrix expansion.

Three gates read the workflows through this module (local-tests selection, the pre-push CI roster, the
test inventory). If it reads a filter differently from GitHub, all three are wrong together and none of
them can tell, so the semantics are pinned here against GitHub's documented cases.
"""

from __future__ import annotations

import subprocess
import tempfile
import unittest
from pathlib import Path

import ci_workflows as cw

ROOT = Path(__file__).resolve().parent.parent


class FilterPatternTests(unittest.TestCase):
    def test_single_star_does_not_cross_a_slash(self):
        self.assertTrue(cw.filter_matches(["docs/*"], "docs/a.md"))
        self.assertFalse(cw.filter_matches(["docs/*"], "docs/sub/a.md"))

    def test_double_star_crosses_slashes(self):
        self.assertTrue(cw.filter_matches(["Packages/**"], "Packages/WhoopStore/Sources/X.swift"))
        self.assertFalse(cw.filter_matches(["Packages/**"], "PackagesX/a"))

    def test_leading_double_star_slash_also_matches_the_root(self):
        # GitHub's cheat sheet: '**/migrate-*.sql' matches 'migrate-10909.sql' at the root.
        self.assertTrue(cw.filter_matches(["**/migrate-*.sql"], "migrate-10909.sql"))
        self.assertTrue(cw.filter_matches(["**/migrate-*.sql"], "db/sept/migrate-v1.sql"))

    def test_negation_and_last_match_wins(self):
        patterns = ["docs/**", "!docs/fork/**", "docs/fork/keep.md"]
        self.assertTrue(cw.filter_matches(patterns, "docs/a.md"))
        self.assertFalse(cw.filter_matches(patterns, "docs/fork/x.md"))
        self.assertTrue(cw.filter_matches(patterns, "docs/fork/keep.md"))

    def test_dots_are_literal(self):
        self.assertTrue(cw.filter_matches(["project.yml"], "project.yml"))
        self.assertFalse(cw.filter_matches(["project.yml"], "projectXyml"))


WORKFLOW = """name: Example
on:
  push:
    branches: [main]
    paths: ['android/**', 'Strand/**']
  pull_request:
    paths: ['android/**', 'Tools/parity_cases/**']
  workflow_dispatch:
jobs:
  build:
    runs-on: ubuntu-latest
    defaults:
      run:
        working-directory: android
    strategy:
      matrix:
        package: [A, B]
        include:
          - package: B
            runner: macos
          - package: C
    steps:
      - run: swift test
        working-directory: Packages/${{ matrix.package }}
      - if: matrix.package == 'A'
        run: echo only A
"""


class WorkflowTests(unittest.TestCase):
    def setUp(self):
        self.wf = cw.parse_workflow(".github/workflows/example.yml", WORKFLOW)

    def test_triggers_and_paths(self):
        self.assertEqual(set(self.wf.triggers), {"push", "pull_request", "workflow_dispatch"})
        self.assertEqual(self.wf.paths_for("push", "pull_request"),
                         ["android/**", "Strand/**", "Tools/parity_cases/**"])

    def test_push_trigger_honours_branch_and_paths(self):
        self.assertTrue(self.wf.runs_on_push("main", ["Strand/A.swift"]))
        self.assertFalse(self.wf.runs_on_push("main", ["docs/a.md"]))
        self.assertFalse(self.wf.runs_on_push("feature", ["Strand/A.swift"]))

    def test_unfiltered_push_and_tags_only_push(self):
        plain = cw.parse_workflow("x.yml", "on:\n  push:\n    branches: [main]\njobs: {}\n")
        self.assertTrue(plain.runs_on_push("main", ["anything"]))
        tags = cw.parse_workflow("x.yml", "on:\n  push:\n    tags: ['v*']\njobs: {}\n")
        self.assertFalse(tags.runs_on_push("main", ["anything"]))
        ignore = cw.parse_workflow("x.yml", "on:\n  push:\n    paths-ignore: ['docs/**']\njobs: {}\n")
        self.assertFalse(ignore.runs_on_push("main", ["docs/a.md"]))
        self.assertTrue(ignore.runs_on_push("main", ["docs/a.md", "Strand/b.swift"]))

    def test_matrix_include_extends_and_adds(self):
        combos = self.wf.jobs["build"].matrix
        self.assertEqual(combos, [{"package": "A"}, {"package": "B", "runner": "macos"}, {"package": "C"}])

    def test_matrix_of_includes_only_keeps_each_include(self):
        """app-build.yml's shape: no base keys, two includes, two legs (not one merged leg)."""
        combos = cw.expand_matrix({"matrix": {"include": [{"scheme": "Strand", "runner": "macos-26"},
                                                          {"scheme": "NOOPiOS", "runner": "macos-26"}]}})
        self.assertEqual([c["scheme"] for c in combos], ["Strand", "NOOPiOS"])

    def test_matrix_substitution_and_step_conditions(self):
        step = self.wf.jobs["build"].steps[0]
        self.assertEqual(cw.substitute_matrix(step.working_directory, {"package": "B"}), "Packages/B")
        only_a = self.wf.jobs["build"].steps[1].condition
        self.assertTrue(cw.condition_holds(only_a, {"package": "A"}))
        self.assertFalse(cw.condition_holds(only_a, {"package": "B"}))
        self.assertTrue(cw.condition_holds("github.event_name == 'push'", {"package": "B"}))

    def test_default_working_directory(self):
        self.assertEqual(self.wf.jobs["build"].default_working_directory, "android")


class GitTreeTests(unittest.TestCase):
    def test_reads_a_commit_not_the_checkout(self):
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp)

            def git(*args: str) -> str:
                return subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.invalid",
                                       *args], cwd=repo, check=True, capture_output=True,
                                      text=True).stdout.strip()

            git("init", "-q")
            (repo / "a").mkdir()
            (repo / "a" / "f.txt").write_text("one\n")
            (repo / "a" / "link.txt").symlink_to("f.txt")
            git("add", ".")
            git("commit", "-q", "-m", "one")
            first = git("rev-parse", "HEAD")
            (repo / "a" / "f.txt").write_text("two\n")
            tree = cw.GitTree(repo, first)
            self.assertEqual(tree.read("a/f.txt"), "one\n")
            self.assertEqual(tree.symlinks("a"), {"a/link.txt": "f.txt"})
            self.assertEqual(tree.listdir(""), ["a"])
            self.assertIsNone(tree.read("a"))


class RealWorkflowsTests(unittest.TestCase):
    def test_every_workflow_in_the_repository_parses(self):
        flows = cw.load_workflows(cw.Tree(ROOT))
        self.assertIn(".github/workflows/android.yml", flows)
        for path, wf in flows.items():
            with self.subTest(path=path):
                self.assertTrue(wf.jobs, f"{path} has no jobs")


if __name__ == "__main__":
    unittest.main()
