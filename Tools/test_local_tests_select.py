#!/usr/bin/env python3
"""Pins Tools/local_tests_select.py: changed paths in, local test legs out.

The selection decides what `Tools/local-tests.sh` runs and what `.githooks/pre-push` requires, so a wrong
answer here is a push that went out with a suite unrun. The cases are the gaps of I18N_CI_PLAN §4.2:
dependents of a changed package (T5), the Android core and the app files linked into it (T1), the
Android path list read from android.yml (T6) and the iOS tests' own folder (T4).
"""

from __future__ import annotations

import subprocess
import unittest
from pathlib import Path

import ci_workflows as cw
import local_tests_select as lts

ROOT = Path(__file__).resolve().parent.parent


def facts() -> lts.RepoFacts:
    P = lts.PackageInfo
    packages = {
        "Packages/WhoopProtocol": P("Packages/WhoopProtocol", set(), True),
        "Packages/WhoopStore": P("Packages/WhoopStore", {"Packages/WhoopProtocol"}, True,
                                 test_reads={"android/app/src/test/resources/schema_oracle.json"}),
        "Packages/StrandAnalytics": P("Packages/StrandAnalytics",
                                      {"Packages/WhoopProtocol", "Packages/WhoopStore"}, True),
        "Packages/StrandDesign": P("Packages/StrandDesign", set(), True),
        "Packages/NoopCoreJNI": P("Packages/NoopCoreJNI", {"Packages/StrandAnalytics"}, True,
                                  linked={"Strand/AI/CoachPersona.swift", "StrandTests/GoalTests.swift",
                                          "Packages/StrandDesign/Sources/StrandDesign/ChargeBand.swift"}),
        "Tools/SleepBench": P("Tools/SleepBench", {"Packages/StrandAnalytics"}, True),
        "Tools/EnergyBench": P("Tools/EnergyBench", {"Packages/StrandAnalytics"}, False),
    }
    return lts.RepoFacts(
        packages=packages,
        app_packages={"Packages/WhoopProtocol", "Packages/WhoopStore", "Packages/StrandAnalytics",
                      "Packages/StrandDesign"},
        android_paths=["android/**", ".github/workflows/android.yml", "project.yml", "Packages/**",
                       "Strand/**", "Tools/parity_cases/**"],
        app_paths=["Strand/**", "StrandTests/**", "StrandiOS/**", "NOOPWatch/**", "Packages/**", "project.yml",
                   *lts.APP_EXTRA_PATHS])


class SelectionTests(unittest.TestCase):
    def legs(self, *changed: str) -> list[str]:
        return lts.select(list(changed), facts()).legs()

    def test_docs_select_nothing(self):
        self.assertEqual(self.legs("docs/x.md", "README.md"), [])

    def test_a_package_brings_every_dependent_in_dependency_order(self):
        self.assertEqual(self.legs("Packages/WhoopProtocol/Sources/WhoopProtocol/Frame.swift"),
                         ["pkg:Packages/WhoopProtocol", "pkg:Packages/WhoopStore", "pkg:Packages/StrandAnalytics",
                          "pkg:Packages/NoopCoreJNI", "pkg:Tools/SleepBench", "app", "android"])

    def test_a_package_without_tests_is_not_run(self):
        self.assertNotIn("pkg:Tools/EnergyBench", self.legs("Packages/StrandAnalytics/Sources/X.swift"))

    def test_a_linked_app_file_runs_the_android_core(self):
        self.assertEqual(self.legs("Strand/AI/CoachPersona.swift"), ["pkg:Packages/NoopCoreJNI", "app", "android"])

    def test_an_unlinked_app_file_does_not(self):
        self.assertEqual(self.legs("Strand/Screens/Today.swift"), ["app", "android"])

    def test_a_linked_strand_test_runs_the_core_and_the_app_but_not_android(self):
        self.assertEqual(self.legs("StrandTests/GoalTests.swift"), ["pkg:Packages/NoopCoreJNI", "app"])

    def test_a_link_into_another_package_counts(self):
        self.assertEqual(self.legs("Packages/StrandDesign/Sources/StrandDesign/ChargeBand.swift"),
                         ["pkg:Packages/StrandDesign", "pkg:Packages/NoopCoreJNI", "app", "android"])

    def test_the_android_core_alone_does_not_run_the_apple_apps(self):
        self.assertEqual(self.legs("Packages/NoopCoreJNI/Sources/NoopCore/Bridge.swift"),
                         ["pkg:Packages/NoopCoreJNI", "android"])

    def test_a_file_a_package_test_reads_runs_that_package(self):
        self.assertEqual(self.legs("android/app/src/test/resources/schema_oracle.json"),
                         ["pkg:Packages/WhoopStore", "pkg:Packages/StrandAnalytics", "pkg:Packages/NoopCoreJNI",
                          "pkg:Tools/SleepBench", "android"])

    def test_ios_tests_run_the_app_leg(self):
        self.assertEqual(self.legs("StrandiOSTests/WeightWriteBackGuardTests.swift"), ["app"])

    def test_strand_runs_the_android_leg_because_android_yml_says_so(self):
        """T6: local-tests.sh kept its own list and lost Strand/**."""
        self.assertIn("android", self.legs("Strand/Data/WatchWriteApplier.swift"))
        self.assertIn("android", self.legs("Tools/parity_cases/x.json"))

    def test_reasons_name_the_cause(self):
        sel = lts.select(["Packages/WhoopProtocol/Sources/X.swift"], facts())
        self.assertEqual(sel.reasons["pkg:Packages/WhoopStore"], "depends on WhoopProtocol")
        self.assertTrue(sel.reasons["pkg:Packages/WhoopProtocol"].startswith("changed: "))


class RepositoryFactsTests(unittest.TestCase):
    """The real tree, read from HEAD: the facts the selection rests on must still hold."""

    @classmethod
    def setUpClass(cls):
        cls.facts = lts.load_facts(cw.GitTree(ROOT, "HEAD"))

    def test_android_paths_come_from_android_yml(self):
        android = cw.load_workflow(cw.GitTree(ROOT, "HEAD"), "android.yml")
        self.assertEqual(self.facts.android_paths, android.paths_for("push", "pull_request"))
        self.assertIn("Strand/**", self.facts.android_paths)

    def test_the_android_core_depends_on_the_core_packages_and_links_app_files(self):
        core = self.facts.packages["Packages/NoopCoreJNI"]
        self.assertTrue({"Packages/WhoopStore", "Packages/StrandAnalytics", "Packages/StrandCore"} <= core.deps)
        self.assertGreater(sum(p.startswith("Strand/") for p in core.linked), 150)
        self.assertTrue(any(p.startswith("StrandTests/") for p in core.linked))
        self.assertNotIn("Packages/NoopCoreJNI", self.facts.app_packages)

    def test_a_whoopstore_change_reaches_the_android_core(self):
        sel = lts.select(["Packages/WhoopStore/Sources/WhoopStore/Database.swift"], self.facts)
        self.assertIn("Packages/NoopCoreJNI", sel.packages)
        self.assertIn("Packages/StrandAnalytics", sel.packages)
        self.assertLess(sel.packages.index("Packages/WhoopStore"), sel.packages.index("Packages/NoopCoreJNI"))

    def test_the_universe_covers_every_package_with_tests(self):
        uni = lts.universe(self.facts)
        self.assertIn("Packages/NoopCoreJNI", uni)
        self.assertIn("Tools/SleepPSG", uni)
        self.assertNotIn("Tools/Backfill", uni)

    def test_cli_shell_output_is_evaluable(self):
        out = subprocess.run(["python3", str(ROOT / "Tools/local_tests_select.py"), "--base", "HEAD",
                              "--head", "HEAD", "--format", "shell"], cwd=ROOT, check=True,
                             capture_output=True, text=True).stdout
        self.assertEqual(out, "APP=0\nANDROID=0\nPACKAGES=()\n")


if __name__ == "__main__":
    unittest.main()
