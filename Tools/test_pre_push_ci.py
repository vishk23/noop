#!/usr/bin/env python3
"""Pins the CI decision of `.githooks/pre-push` (Tools/pre_push_ci.py) on fixture runs in the REST shape.

The fixtures are `GET /repos/{owner}/{repo}/actions/runs?head_sha=...` bodies: `workflow_runs` entries
with `id`, `name`, `path`, `head_branch`, `head_sha`, `status` and `conclusion`. Each case is one of the
ways a poll can look finished without being green (AGENTS.md: never gate a CI poll on failures == 0).
"""

from __future__ import annotations

import unittest

import ci_workflows as cw
import pre_push_ci as ppc

SHA = "a" * 40
EXPECTED = {".github/workflows/android.yml": "Android CI", ".github/workflows/tools-python.yml": "Tools Python CI"}


def api_run(path: str, name: str, *, status="completed", conclusion="success", run_id=1, sha=SHA,
            branch="main", event="push") -> dict:
    return {"id": run_id, "name": name, "path": path, "head_branch": branch, "head_sha": sha, "event": event,
            "status": status, "conclusion": conclusion, "run_attempt": 1,
            "html_url": f"https://github.com/DX23876/noop_forge/actions/runs/{run_id}"}


def body(*runs: dict) -> list[dict]:
    """What fetch_runs returns for one page: the `workflow_runs` of the API body."""
    return {"total_count": len(runs), "workflow_runs": list(runs)}["workflow_runs"]


GREEN = body(api_run(".github/workflows/android.yml", "Android CI", run_id=11),
             api_run(".github/workflows/tools-python.yml", "Tools Python CI", run_id=12),
             api_run(".github/workflows/i18n-coverage.yml", "i18n Coverage", run_id=13))


class EvaluateTests(unittest.TestCase):
    def test_all_expected_present_and_successful_is_green(self):
        self.assertTrue(ppc.evaluate(EXPECTED, GREEN, SHA).green)

    def test_no_runs_at_all_is_its_own_finding(self):
        v = ppc.evaluate(EXPECTED, [], SHA)
        self.assertFalse(v.green)
        self.assertIn("no workflow runs at all", v.headline)

    def test_nothing_expected_and_nothing_ran_is_consistent(self):
        self.assertTrue(ppc.evaluate({}, [], SHA).green)

    def test_queued_and_in_progress_are_not_green(self):
        for status in ("queued", "in_progress", "waiting", "pending", "requested"):
            with self.subTest(status=status):
                runs = GREEN[:1] + [api_run(".github/workflows/tools-python.yml", "Tools Python CI",
                                            status=status, conclusion=None, run_id=12)]
                v = ppc.evaluate(EXPECTED, runs, SHA)
                self.assertFalse(v.green)
                self.assertIn("not finished", v.headline)

    def test_action_required_cancelled_skipped_are_not_green(self):
        for conclusion in ("action_required", "cancelled", "skipped", "neutral", "stale", None):
            with self.subTest(conclusion=conclusion):
                runs = GREEN[:1] + [api_run(".github/workflows/tools-python.yml", "Tools Python CI",
                                            conclusion=conclusion, run_id=12)]
                self.assertFalse(ppc.evaluate(EXPECTED, runs, SHA).green)

    def test_red_is_named_first(self):
        runs = [api_run(".github/workflows/android.yml", "Android CI", conclusion="failure", run_id=11),
                api_run(".github/workflows/tools-python.yml", "Tools Python CI", status="queued",
                        conclusion=None, run_id=12)]
        v = ppc.evaluate(EXPECTED, runs, SHA)
        self.assertEqual(v.headline, "CI is red")
        self.assertIn("Android CI: failure", v.findings[0])

    def test_a_failed_run_of_an_unexpected_workflow_still_counts(self):
        runs = GREEN + [api_run(".github/workflows/watch-screenshots.yml", "Watch screenshots",
                                conclusion="timed_out", run_id=14)]
        self.assertFalse(ppc.evaluate(EXPECTED, runs, SHA).green)

    def test_a_missing_expected_run_is_not_green_even_when_the_rest_passed(self):
        v = ppc.evaluate(EXPECTED, [GREEN[1]], SHA)
        self.assertFalse(v.green)
        self.assertIn("no run registered: Android CI", v.findings[0])

    def test_the_newest_run_of_a_workflow_decides(self):
        rerun = [api_run(".github/workflows/android.yml", "Android CI", conclusion="failure", run_id=5)] + GREEN
        self.assertTrue(ppc.evaluate(EXPECTED, rerun, SHA).green)
        later_red = GREEN + [api_run(".github/workflows/android.yml", "Android CI", conclusion="failure",
                                     run_id=99)]
        self.assertFalse(ppc.evaluate(EXPECTED, later_red, SHA).green)

    def test_runs_of_other_branches_or_commits_do_not_count(self):
        foreign = [api_run(p, n, run_id=i, branch="feature") for i, (p, n) in enumerate(EXPECTED.items())]
        foreign += [api_run(p, n, run_id=10 + i, sha="b" * 40) for i, (p, n) in enumerate(EXPECTED.items())]
        self.assertFalse(ppc.evaluate(EXPECTED, foreign, SHA).green)

    def test_a_path_with_a_ref_suffix_still_matches(self):
        runs = [dict(r, path=r["path"] + "@refs/heads/main") for r in GREEN]
        self.assertTrue(ppc.evaluate(EXPECTED, runs, SHA).green)


class SettleTests(unittest.TestCase):
    def test_same_runs_twice_is_green(self):
        a = ppc.evaluate(EXPECTED, GREEN, SHA)
        self.assertTrue(ppc.settle(a, ppc.evaluate(EXPECTED, GREEN, SHA), 5).green)

    def test_a_roster_still_registering_is_not_green(self):
        first = ppc.evaluate(EXPECTED, GREEN, SHA)
        second = ppc.evaluate(EXPECTED, GREEN + [api_run(".github/workflows/source-hygiene.yml",
                                                         "Source Hygiene", run_id=20)], SHA)
        v = ppc.settle(first, second, 5)
        self.assertFalse(v.green)
        self.assertIn("still registering", v.headline)

    def test_a_second_poll_that_went_red_is_red(self):
        first = ppc.evaluate(EXPECTED, GREEN, SHA)
        red = [dict(GREEN[0], conclusion="failure")] + GREEN[1:]
        self.assertEqual(ppc.settle(first, ppc.evaluate(EXPECTED, red, SHA), 5).headline, "CI is red")


class RosterTests(unittest.TestCase):
    def test_roster_follows_push_triggers_and_path_filters(self):
        class FakeTree(cw.Tree):
            files = {
                ".github/workflows/android.yml":
                    "name: Android CI\non:\n  push:\n    branches: [main]\n    paths: ['android/**']\njobs: {}\n",
                ".github/workflows/tools-python.yml":
                    "name: Tools Python CI\non:\n  push:\n    branches: [main]\n  pull_request:\njobs: {}\n",
                ".github/workflows/app-build.yml":
                    "name: App build\non:\n  pull_request:\n  workflow_call:\njobs: {}\n",
            }

            def __init__(self):
                super().__init__(".")

            def read(self, path):
                return self.files.get(path)

            def listdir(self, path):
                return sorted(p.rsplit("/", 1)[1] for p in self.files)

        tree = FakeTree()
        self.assertEqual(ppc.expected_workflows(tree, ["docs/a.md"]),
                         {".github/workflows/tools-python.yml": "Tools Python CI"})
        self.assertEqual(set(ppc.expected_workflows(tree, ["android/app/x.kt"])),
                         {".github/workflows/android.yml", ".github/workflows/tools-python.yml"})


if __name__ == "__main__":
    unittest.main()
