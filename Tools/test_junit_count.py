#!/usr/bin/env python3
"""Pins Tools/junit_count.py on Gradle- and XCTest-shaped JUnit XML."""

from __future__ import annotations

import io
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path

import junit_count as jc

GRADLE = """<?xml version="1.0" encoding="UTF-8"?>
<testsuite name="com.noop.analytics.RecoveryTest" tests="4" skipped="1" failures="{failures}" errors="0">
  <testcase name="a" classname="com.noop.analytics.RecoveryTest" time="0.01"/>
  <testcase name="b" classname="com.noop.analytics.RecoveryTest" time="0.01"/>
  <testcase name="c" classname="com.noop.analytics.RecoveryTest" time="0.01"><skipped/></testcase>
  <testcase name="d" classname="com.noop.analytics.RecoveryTest" time="0.01">{failure}</testcase>
</testsuite>
"""

XUNIT = """<?xml version="1.0" encoding="UTF-8"?>
<testsuites>
  <testsuite name="TestResults" errors="0" failures="0" skipped="0" tests="2">
    <testcase classname="WhoopStoreTests.MigrationTests" name="testA" time="0.1"></testcase>
    <testcase classname="WhoopStoreTests.MigrationTests" name="testB" time="0.1"></testcase>
  </testsuite>
</testsuites>
"""


class JunitCountTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def suite_dir(self, name: str, files: dict[str, str]) -> str:
        d = self.root / "test-results" / name
        d.mkdir(parents=True)
        for fname, text in files.items():
            (d / fname).write_text(text)
        return str(d)

    def run_main(self, *argv: str) -> tuple[int, str, str]:
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err):
            code = jc.main(list(argv))
        return code, out.getvalue(), err.getvalue()

    def test_counts_testcases_per_directory(self):
        d = self.suite_dir("testFullDebugUnitTest", {
            "TEST-a.xml": GRADLE.format(failures=0, failure=""),
            "TEST-b.xml": GRADLE.format(failures=0, failure=""),
        })
        code, out, err = self.run_main(d, "--floor", "testFullDebugUnitTest=8")
        self.assertEqual(code, 0, err)
        self.assertIn("testFullDebugUnitTest: 8 tests, 0 failed, 0 errors, 2 skipped (2 files, floor 8)", out)

    def test_below_the_floor_fails(self):
        d = self.suite_dir("testFullDebugUnitTest", {"TEST-a.xml": GRADLE.format(failures=0, failure="")})
        code, _, err = self.run_main(d, "--floor", "testFullDebugUnitTest=5")
        self.assertEqual(code, 1)
        self.assertIn("4 tests ran, the floor is 5", err)

    def test_a_failure_fails(self):
        d = self.suite_dir("t", {"TEST-a.xml": GRADLE.format(failures=1, failure="<failure message='x'/>")})
        code, _, err = self.run_main(d)
        self.assertEqual(code, 1)
        self.assertIn("1 failed", err)

    def test_a_missing_or_empty_directory_fails(self):
        code, _, err = self.run_main(str(self.root / "nope"))
        self.assertEqual(code, 1)
        self.assertIn("no such directory", err)
        empty = self.suite_dir("testDemoDebugUnitTest", {})
        code, _, err = self.run_main(empty)
        self.assertEqual(code, 1)
        self.assertIn("no JUnit XML", err)

    def test_a_floor_for_a_directory_not_given_fails(self):
        d = self.suite_dir("testFullDebugUnitTest", {"TEST-a.xml": GRADLE.format(failures=0, failure="")})
        code, _, err = self.run_main(d, "--floor", "testDemoDebugUnitTest=1")
        self.assertEqual(code, 1)
        self.assertIn("observes nothing", err)

    def test_xunit_from_swift_test_and_a_floors_file(self):
        d = self.suite_dir("swift", {"xunit.xml": XUNIT})
        floors = self.root / "floors.txt"
        floors.write_text("# swift packages\nswift 2\n")
        summary = self.root / "summary.md"
        code, out, err = self.run_main(d, "--floors", str(floors), "--summary", str(summary))
        self.assertEqual(code, 0, err)
        self.assertIn("swift: 2 tests", out)
        self.assertIn("| swift | 2 | 0 | 0 | 0 |", summary.read_text())

    def test_a_malformed_floor_is_a_usage_error(self):
        d = self.suite_dir("x", {"a.xml": XUNIT})
        self.assertEqual(self.run_main(d, "--floor", "x=many")[0], 2)


if __name__ == "__main__":
    unittest.main()
