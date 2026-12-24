"""Tools/screens/review.py: what each review subagent is shown, and how its answer is checked and merged."""
from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from screens import review  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]


def entry(page, lang, platform, n):
    folder = page.replace(":", "_")
    return {"page": page, "lang": lang, "platform": platform, "title": page, "dir": f"{platform}/{lang}/{folder}",
            "pngs": [f"{platform}/{lang}/{folder}/light-{i:02d}.png" for i in range(1, n + 1)]}


MANIFEST = {"entries": [
    entry("tab:today", "de", "ios", 3), entry("tab:today", "de", "android", 4),
    entry("goals", "de", "android", 2), entry("goals", "es", "android", 2),
    entry("tab:sleep", "ru", "android", 30),
    {"page": "weight", "lang": "de", "platform": "android", "dir": "android/de/weight", "pngs": []},
    {"dir": "ios/de/broken", "status": "error", "error": "unreadable"},
]}


class Batches(unittest.TestCase):
    def test_units_pair_platforms_and_skip_text_only_pages(self):
        units = review.review_units(MANIFEST, {"de", "ru"})
        self.assertEqual([(u["page"], u["lang"]) for u in units], [("goals", "de"), ("tab:today", "de"), ("tab:sleep", "ru")])
        today = units[1]
        self.assertEqual(sorted(today["images"]), ["android", "ios"])
        self.assertEqual(today["texts"]["ios"], "ios/de/tab_today/texts.json")

    def test_packing_respects_the_image_budget(self):
        batches = review.make_batches(review.review_units(MANIFEST, {"de", "ru"}), max_images=10)
        self.assertEqual([b["batch"] for b in batches], ["batch-01", "batch-02"])
        self.assertEqual([b["images"] for b in batches], [9, 30])  # a long page goes alone

    def test_write_batches_lists_absolute_paths(self):
        with tempfile.TemporaryDirectory() as tmp:
            run = Path(tmp) / "r"
            run.mkdir()
            (run / "manifest.json").write_text(json.dumps(MANIFEST))
            out = review.write_batches(run, {"de"}, None, 24)
            data = json.loads(out.read_text(encoding="utf-8"))
        self.assertEqual(len(data["batches"]), 1)
        self.assertTrue(all(Path(p).is_absolute() for p in data["batches"][0]["absolute_images"]))
        self.assertEqual(set(data["checks"]), set(review.CHECKS))


class Answers(unittest.TestCase):
    BATCH = review.make_batches(review.review_units(MANIFEST, {"de"}))[0]

    def answer(self, **finding):
        base = {"check": "truncated", "severity": "major", "platform": "android",
                "image": "android/de/tab_today/light-02.png", "where": "card", "text": "Erh...",
                "description": "cut off"}
        base.update(finding)
        return {"batch": "batch-01", "pages": [{"page": "tab:today", "lang": "de", "findings": [base]},
                                               {"page": "goals", "lang": "de", "findings": []}]}

    def test_a_good_answer(self):
        self.assertEqual(review.validate(self.answer(), self.BATCH), [])

    def test_bad_answers(self):
        self.assertTrue(review.validate(self.answer(check="english"), self.BATCH))
        self.assertTrue(review.validate(self.answer(severity="high"), self.BATCH))
        self.assertTrue(review.validate(self.answer(image="android/de/other/light-01.png"), self.BATCH))
        self.assertTrue(review.validate(self.answer(description=""), self.BATCH))
        missing = self.answer()
        missing["pages"].pop()
        self.assertIn("has no answer", " ".join(review.validate(missing, self.BATCH)))

    def test_json_in_a_fence_or_a_sentence(self):
        self.assertEqual(review.extract_json('Here:\n```json\n{"a": {"b": 1}}\n```')["a"], {"b": 1})
        self.assertEqual(review.extract_json('Result {"a": 2} done')["a"], 2)

    def test_merge(self):
        with tempfile.TemporaryDirectory() as tmp:
            run = Path(tmp) / "r"
            run.mkdir()
            (run / "manifest.json").write_text(json.dumps(MANIFEST))
            review.write_batches(run, {"de", "ru"}, None, 10)
            (run / "review" / "batch-01.json").write_text("```json\n" + json.dumps(self.answer()) + "\n```")
            report, problems = review.merge(run)
            self.assertTrue((run / "review" / "review.json").is_file())
        self.assertEqual(report["by_check"], {"truncated": 1})
        self.assertEqual(report["findings"][0]["page"], "tab:today")
        self.assertEqual(problems, ["batch-02: no answer (batch-02.json missing)"])


class Skill(unittest.TestCase):
    def test_the_skill_names_every_check_and_the_tools(self):
        text = (ROOT / ".claude/skills/screen-review/SKILL.md").read_text(encoding="utf-8")
        self.assertTrue(text.startswith("---\nname: screen-review\n"))
        for check in review.CHECKS:
            self.assertIn(f"`{check}`", text)
        for needle in ("python3 -m screens.review batches", "python3 -m screens.review merge", "haiku",
                       "i18n_screen_scan.py", "demo seed"):
            self.assertIn(needle, text)


if __name__ == "__main__":
    unittest.main()
