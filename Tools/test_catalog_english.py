#!/usr/bin/env python3
"""A keyed string (`a.b.c`) needs English words: an English value equal to its key is shown as the raw key."""

import json
import pathlib
import re
import subprocess
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
KEY = re.compile(r"^[a-z]+(\.[A-Za-z0-9_]+)+$")


class CatalogEnglishTest(unittest.TestCase):
    def test_no_english_value_is_its_own_key(self):
        files = subprocess.check_output(["git", "-C", str(ROOT), "ls-files", "*.xcstrings"]).decode().split()
        self.assertTrue(files)
        bad = []
        for name in files:
            strings = json.loads((ROOT / name).read_text())["strings"]
            for key, entry in strings.items():
                unit = entry.get("localizations", {}).get("en", {}).get("stringUnit", {})
                if KEY.match(key) and unit.get("value") == key:
                    bad.append(f"{name}: {key}")
        self.assertEqual(bad, [])


if __name__ == "__main__":
    unittest.main()
