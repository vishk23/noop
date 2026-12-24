"""The iOS side of the page capture that runs without Xcode: the plan the UI test reads, the attachment names it
writes, and the merge into the shared layout. The UI test itself (NOOPiOSUITests/ScreenCaptureTests.swift) only
compiles and runs on macOS; this pins the contract between it and Tools/screens."""
from __future__ import annotations

import json
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from screens import ios_export, ios_plan, languages, layout, registry  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
SWIFT = ROOT / "NOOPiOSUITests/ScreenCaptureTests.swift"


class Plan(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.reg = registry.load()

    def test_core_plan(self):
        plan = ios_plan.build_plan(self.reg, Path("/tmp/run"), langs="all", pseudo=True)
        self.assertEqual(plan["out"], str(Path("/tmp/run").resolve() / "ios"))
        self.assertEqual([r["lang"] for r in plan["runs"]], languages.for_platform("ios", pseudo=True))
        core = [p for p in self.reg["pages"] if p["tier"] == "core" and p["ios"]["status"] == "opens"]
        self.assertEqual([p["id"] for p in plan["pages"]], [p["id"] for p in core])
        for page in plan["pages"]:
            self.assertEqual(page["args"][0], "--demo-data", page["id"])
            self.assertIn(page["args"][-2], ("--demo-tab", "--demo-route", "--demo-screen"))
            self.assertNotIn("__", page["folder"])

    def test_languages_and_screenshots(self):
        plan = ios_plan.build_plan(self.reg, Path("/tmp/run"), ids=["tab:today"], langs="de zh-Hant", shots="de")
        runs = {r["lang"]: r for r in plan["runs"]}
        self.assertEqual(runs["de"]["args"], ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"])
        self.assertEqual(runs["zh-Hant"]["args"][:2], ["-AppleLanguages", "(zh-Hant)"])
        self.assertEqual((runs["de"]["shots"], runs["zh-Hant"]["shots"]), (True, False))

    def test_the_swift_side_reads_every_plan_key(self):
        """The Decodable structs and their CodingKeys name exactly the keys ios_plan writes."""
        plan = ios_plan.build_plan(self.reg, Path("/tmp/run"), ids=["tab:today"], langs="de")
        swift = SWIFT.read_text(encoding="utf-8")
        for key in ("out", "appearance", "attach", "runs", "pages"):
            self.assertRegex(swift, rf"\blet {key}:", key)
        for key in ("attachment_prefix", "max_viewports", "start_wait"):
            self.assertIn(f'"{key}"', swift)
        for key in plan["runs"][0]:
            self.assertRegex(swift, rf"\blet {key}:", key)
        for key in plan["pages"][0]:
            self.assertRegex(swift, rf"\blet {key}:", key)
        self.assertIn('environment["NOOP_SCREENS_PLAN"]', swift)
        # The attachment names ios_export.parse_attachment_name reads.
        self.assertIn('"\\(plan.attachmentPrefix)__\\(run.lang)__\\(plan.appearance)__\\(page.folder)__"', swift)

    def test_the_swift_record_matches_the_layout(self):
        swift = SWIFT.read_text(encoding="utf-8")
        for name in ("appearance", "status", "error", "end", "viewports", "index", "png", "texts",
                     "text", "source", "bounds", "cls"):
            self.assertRegex(swift, rf"\b(let|var) {name}:", name)
        self.assertIn('"\\(appearance)-" + String(format: "%02d", index) + ".png"', swift)
        self.assertEqual(layout.viewport_png("dark", 3), "dark-03.png")

    def test_no_type_named_like_a_property_wrapper(self):
        # The pinned Xcode rejects a nested type named State, Binding, Environment ... (AGENT_RULES).
        swift = SWIFT.read_text(encoding="utf-8")
        self.assertIsNone(re.search(r"\b(?:struct|enum|class)\s+(State|Binding|Environment|Published|Observable)\b",
                                    swift))


class Attachments(unittest.TestCase):
    def test_names(self):
        self.assertEqual(ios_export.parse_attachment_name("noopscreen__de__light__tab_today__01_0_ABCD-1234.png"),
                         {"prefix": "noopscreen", "lang": "de", "appearance": "light", "folder": "tab_today",
                          "part": "01"})
        parts = ios_export.parse_attachment_name("noopscreen__zh-Hant__dark__metric-hrv__capture.json")
        self.assertEqual((parts["lang"], parts["folder"], parts["part"]), ("zh-Hant", "metric-hrv", "capture"))
        self.assertEqual(ios_export.target_name(parts), "capture-dark.json")
        self.assertEqual(ios_export.target_name(dict(parts, part="07")), "dark-07.png")
        self.assertIsNone(ios_export.parse_attachment_name("Screenshot 2026-12-08.png"))
        self.assertIsNone(ios_export.parse_attachment_name("other__de__light__tab_today__01.png"))


def capture(appearance: str, texts: list[str]) -> dict:
    """A capture-<appearance>.json as the Swift test encodes it (nil optionals left out)."""
    return {"appearance": appearance, "status": "ok", "end": "stable",
            "viewports": [{"index": 1, "png": f"{appearance}-01.png",
                           "texts": [{"text": t, "source": "label", "bounds": [0, 0, 10, 10], "cls": "StaticText"}
                                     for t in texts]}]}


class Merge(unittest.TestCase):
    def test_files_and_attachments_end_in_texts_json_and_the_manifest(self):
        reg = registry.load()
        with tempfile.TemporaryDirectory() as tmp:
            run = Path(tmp) / "run"
            folder = run / "ios" / "de" / "tab_today"
            folder.mkdir(parents=True)
            (folder / "capture-dark.json").write_text(json.dumps(capture("dark", ["Heute", "Schlaf"])))
            (folder / "capture-light.json").write_text(json.dumps(capture("light", ["Heute"])))
            (folder / "light-01.png").write_bytes(b"\x89PNG")
            export = Path(tmp) / "export"
            export.mkdir()
            (export / "a.json").write_text(json.dumps(capture("light", ["Ziele"])))
            (export / "b.png").write_bytes(b"\x89PNG")
            (export / "manifest.json").write_text(json.dumps([{"testIdentifier": "ScreenCaptureTests/testCapturePages()",
                "attachments": [
                    {"exportedFileName": "a.json", "suggestedHumanReadableName": "noopscreen__de__light__goals__capture_0_X.json"},
                    {"exportedFileName": "b.png", "suggestedHumanReadableName": "noopscreen__de__light__goals__01_1_Y.png"},
                    {"exportedFileName": "c.txt", "suggestedHumanReadableName": "log.txt"}]}]))
            self.assertEqual(ios_export.place_attachments(export, run), 2)
            self.assertTrue((run / "ios/de/goals/light-01.png").is_file())
            written = ios_export.merge(run, reg)
            self.assertEqual(sorted(p.name for p in written), ["goals", "tab_today"])
            record = json.loads((folder / "texts.json").read_text(encoding="utf-8"))
            self.assertEqual([c["appearance"] for c in record["captures"]], ["light", "dark"])
            self.assertEqual([t["text"] for t in record["texts"]], ["Heute", "Schlaf"])
            self.assertEqual((record["page"], record["platform"], record["lang"]), ("tab:today", "ios", "de"))
            manifest = layout.build_manifest(run)
            today = next(e for e in manifest["entries"] if e["page"] == "tab:today")
            self.assertEqual(today["pngs"], ["ios/de/tab_today/light-01.png", "ios/de/tab_today/dark-01.png"])


class Scripts(unittest.TestCase):
    def test_shell_syntax(self):
        for script in ("Tools/screens/run_ios.sh", "Tools/screens/export_ios.sh"):
            with self.subTest(script=script):
                subprocess.run(["bash", "-n", str(ROOT / script)], check=True)

    def test_run_ios_names_the_scheme_and_test_project_yml_defines(self):
        script = (ROOT / "Tools/screens/run_ios.sh").read_text(encoding="utf-8")
        project = (ROOT / "project.yml").read_text(encoding="utf-8")
        self.assertIn("-scheme NOOPiOSScreens", script)
        self.assertIn("NOOPiOSUITests/ScreenCaptureTests/testCapturePages", script)
        self.assertIn("TEST_RUNNER_NOOP_SCREENS_PLAN", script)
        self.assertRegex(project, r"\n  NOOPiOSScreens:\n")
        self.assertRegex(project, r"\n  NOOPiOSUITests:\n    type: bundle.ui-testing\n")


if __name__ == "__main__":
    unittest.main()
