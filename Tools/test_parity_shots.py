"""parity_shots.sh names only pages that both apps open, through the page registry.

A page renamed or dropped in docs/fork/pages.json, or one that stops opening on a platform, fails here instead of
producing a blank screenshot. The route-name checks this file used to carry moved to test_screen_registry.py,
which holds the registry to both apps' start-route tables.
"""
import re
import subprocess
import sys
import unittest
from pathlib import Path

from screens import registry

ROOT = Path(__file__).resolve().parent.parent
SCRIPT = ROOT / "Tools" / "parity_shots.sh"


def script_list(name):
    m = re.search(rf'^{name}="([^"]+)"', SCRIPT.read_text(), re.M)
    assert m, f"{name} not found in {SCRIPT.name}"
    return m.group(1).split()


class ParityShotsTests(unittest.TestCase):
    def test_default_pages_parse(self):
        self.assertGreaterEqual(len(script_list("DEFAULT_PAGES")), 12)

    def test_default_pages_open_on_both_platforms(self):
        pages = registry.by_id(registry.load())
        unknown = [p for p in script_list("DEFAULT_PAGES") if p not in pages]
        self.assertEqual(unknown, [], "DEFAULT_PAGES ids missing from docs/fork/pages.json")
        one_sided = [p for p in script_list("DEFAULT_PAGES")
                     if any(pages[p][x]["status"] != "opens" for x in registry.PLATFORMS)]
        self.assertEqual(one_sided, [], "DEFAULT_PAGES that do not open on both platforms")

    def test_pairs_output_is_what_the_script_reads(self):
        out = subprocess.run([sys.executable, "-m", "screens.registry", "--pairs", "--ids",
                              " ".join(script_list("DEFAULT_PAGES"))],
                             cwd=ROOT / "Tools", capture_output=True, text=True, check=True).stdout
        lines = [line.split("\t") for line in out.splitlines()]
        self.assertEqual(len(lines), len(script_list("DEFAULT_PAGES")))
        for folder, ios, android in lines:
            self.assertRegex(folder, r"^[a-z0-9_-]+$")
            self.assertRegex(ios, r"^--demo-data( --[a-z-]+)* --demo-(tab|route) [a-z0-9-]+$")
            self.assertRegex(android, r"^--es demo_(tab|route) [a-z0-9-]+$")

    def test_script_is_valid_bash(self):
        subprocess.run(["bash", "-n", str(SCRIPT)], check=True)


if __name__ == "__main__":
    unittest.main()
