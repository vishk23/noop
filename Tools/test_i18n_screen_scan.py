"""Tools/i18n_screen_scan.py: English on a translated screen, and text a pseudo-locale did not transform.

Most tests run against a small fixture repository (strings.xml, a String Catalog, a core source, the glossary
and both allowlists) so each rule is pinned by a case; one class checks the real sources load and judge a few
known texts the way the rules intend."""
from __future__ import annotations

import contextlib
import io
import json
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import i18n_screen_scan as scan  # noqa: E402
from screens import layout  # noqa: E402

LANGUAGE_CATALOG = """
    static let all: [AppLanguageCatalog.Entry] = [
        .init(tag: "en", autonym: "English", englishName: "English", androidQualifier: nil),
        .init(tag: "de", autonym: "Deutsch", englishName: "German", androidQualifier: "de"),
        .init(tag: "zh", autonym: "简体中文", englishName: "Chinese (Simplified)",
              appleCatalogCode: "zh-Hans", androidQualifier: "zh"),
    ]
"""

STRINGS_EN = """<resources>
    <string name="settings">Settings</string>
    <string name="days_left">%1$d days left</string>
    <string name="training">Training</string>
    <string name="training_plan">Training plan</string>
    <string name="training_load">Training load</string>
    <string name="heart_rate">Heart rate</string>
    <string name="heart_rate_high">Your heart rate is high</string>
    <string name="sleep_today">Your sleep today</string>
    <string name="credit" translatable="false">Photos by Gym visual</string>
    <plurals name="workouts"><item quantity="one">%d workout</item><item quantity="other">%d workouts</item></plurals>
</resources>
"""

STRINGS_DE = """<resources>
    <string name="settings">Einstellungen</string>
    <string name="days_left">Noch %1$d Tage</string>
    <string name="training">Training</string>
    <string name="training_plan">Trainingsplan</string>
    <string name="training_load">Training Belastung</string>
    <string name="heart_rate">Herzfrequenz</string>
    <string name="heart_rate_high">Deine Herzfrequenz ist hoch</string>
    <string name="sleep_today">Dein Schlaf heute</string>
    <plurals name="workouts"><item quantity="one">%d Einheit</item><item quantity="other">%d Einheiten</item></plurals>
</resources>
"""

CATALOG = {
    "sourceLanguage": "en",
    "strings": {
        "Core sentence %@": {"localizations": {
            "en": {"stringUnit": {"state": "translated", "value": "Core sentence %@"}},
            "de": {"stringUnit": {"state": "translated", "value": "Kernsatz %@"}}}},
        "Plain catalog text": {"localizations": {
            "de": {"stringUnit": {"state": "translated", "value": "Einfacher Katalogtext"}}}},
        "Name": {"localizations": {"de": {"stringUnit": {"state": "translated", "value": "Name"}}}},
        "Debug only": {"shouldTranslate": False},
        "Sync now": {"localizations": {"de": {"stringUnit": {"state": "new", "value": "Sync now"}}}},
    },
}

CORE_SWIFT = 'let a = String(localized: "Core sentence \\(value)")\nlet b = 1\n'

GLOSSARY = {"terms": [
    {"term": "NOOP", "kind": "brand", "all": "keep"},
    {"term": "HRV", "kind": "term", "all": "keep", "zh-Hans": "心率变异性"},
]}

I18N_ALLOW = {"echo": [{"catalog": "Strand/Resources/Localizable.xcstrings", "key": "Name", "lang": "de",
                        "kind": "cognate", "reason": "Name is German too"}]}

SCAN_ALLOW = {
    "words": [{"word": "plan", "lang": "*", "reason": "a word allowed everywhere"}],
    "texts": [{"text": "Training load", "lang": "de", "reason": "a text allowed in German only"}],
    "patterns": [{"pattern": "Settings v\\d+(\\.\\d+)+", "lang": "*", "reason": "a version line"}],
    "findings": [{"text": "Your sleep today", "lang": "de", "page": "tab:sleep", "reason": "reviewed: fixed later"}],
}


def make_repo(tmp: Path, glossary: bool = True) -> Path:
    def write(rel: str, text: str) -> None:
        path = tmp / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    write("Packages/StrandCore/Sources/StrandCore/AppLanguageCatalog.swift", LANGUAGE_CATALOG)
    write("Packages/StrandCore/Sources/StrandCore/Core.swift", CORE_SWIFT)
    write("android/app/src/main/res/values/strings.xml", STRINGS_EN)
    write("android/app/src/main/res/values-de/strings.xml", STRINGS_DE)
    write("Strand/Resources/Localizable.xcstrings", json.dumps(CATALOG))
    if glossary:
        write("docs/fork/i18n/glossary.json", json.dumps(GLOSSARY))
    write("Tools/i18n_allow.json", json.dumps(I18N_ALLOW))
    write("Tools/screens/scan_allow.json", json.dumps(SCAN_ALLOW))
    return tmp


def record(platform: str, lang: str, page: str, texts: list[str], status: str = "ok") -> dict:
    cap = {"appearance": "light", "status": status, "error": None if status == "ok" else "boom", "end": "stable",
           "viewports": [{"index": 1, "png": None,
                          "texts": [{"text": t, "source": "text", "bounds": [0, 0, 1, 1]} for t in texts]}]}
    return layout.page_record({"id": page, "title": page}, platform, lang, [cap])


class Fixture(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = make_repo(Path(self.tmp.name) / "repo")
        self.run_dir = Path(self.tmp.name) / "run"

    def tearDown(self):
        self.tmp.cleanup()

    def scan(self, records: list[dict], **kw) -> dict:
        for r in records:
            layout.write_page(self.run_dir, r)
        return scan.scan([self.run_dir], root=self.root, **kw)

    def findings(self, texts: list[str], lang="de", platform="android", page="tab:today") -> dict[str, dict]:
        """The findings of one page, in a run of its own."""
        shutil.rmtree(self.run_dir, ignore_errors=True)
        report = self.scan([record(platform, lang, page, texts)])
        return {f["text"]: f for f in report["findings"]}


class EnglishOnTranslatedScreens(Fixture):
    def test_an_english_source_text_is_found_with_its_origin(self):
        found = self.findings(["Settings", "Einstellungen"])
        self.assertEqual(list(found), ["Settings"])
        f = found["Settings"]
        self.assertEqual((f["kind"], f["origin"], f["page"], f["lang"]), ("english-source", "android", "tab:today", "de"))
        self.assertEqual(f["sources"][0]["ref"], "android/app/src/main/res::settings")

    def test_a_filled_placeholder_matches_its_english_pattern(self):
        found = self.findings(["3 days left", "Noch 3 Tage", "2 workouts", "2 Einheiten"])
        self.assertEqual(sorted(found), ["2 workouts", "3 days left"])
        self.assertEqual(found["3 days left"]["kind"], "english-source")

    def test_composed_english_is_found_by_its_words(self):
        found = self.findings(["Your heart rate is still high", "Deine Herzfrequenz ist hoch"])
        f = found["Your heart rate is still high"]
        self.assertEqual((f["kind"], f["origin"]), ("english-words", "runtime"))
        self.assertIn("heart", [w.lower() for w in f["words"]])

    def test_a_word_the_language_keeps_is_no_finding(self):
        # "Training" survives in German translations; "Name" is an allowed echo; neither is English on screen.
        self.assertEqual(self.findings(["Training", "Training Belastung", "Name"]), {})

    def test_glossary_terms_numbers_and_fixed_resources_are_exempt(self):
        self.assertEqual(self.findings(["NOOP", "HRV 45 ms", "72 %", "—", "Photos by Gym visual", "Debug only"]), {})

    def test_the_glossary_is_per_language(self):
        self.assertEqual(self.findings(["HRV"], lang="zh"), {})  # HRV is not in the English vocabulary here
        self.assertEqual(self.findings(["HRV heart rate"], lang="zh")["HRV heart rate"]["words"], ["heart", "rate"])

    def test_scan_allow_words_texts_and_patterns(self):
        self.assertIn("Training load", self.findings(["Training load"], lang="zh"))
        self.assertEqual(self.findings(["plan", "Training load", "Settings v2.3.1"]), {})

    def test_reviewed_findings_are_reported_as_allowed(self):
        report = self.scan([record("android", "de", "tab:sleep", ["Your sleep today"]),
                            record("android", "de", "tab:today", ["Your sleep today"])])
        self.assertEqual([f["page"] for f in report["findings"]], ["tab:today"])
        self.assertEqual(report["allowed"][0]["allowed_by"], "reviewed: fixed later")

    def test_origins_on_ios_tell_core_from_catalog(self):
        found = self.findings(["Core sentence 5", "Plain catalog text"], platform="ios")
        self.assertEqual(found["Core sentence 5"]["origin"], "core")
        self.assertEqual(found["Plain catalog text"]["origin"], "catalog")
        on_android = self.findings(["Plain catalog text"], platform="android")
        self.assertEqual(on_android["Plain catalog text"]["origin"], "core")

    def test_an_untranslated_catalog_value_does_not_count_as_german(self):
        self.assertIn("Sync now", self.findings(["Sync now"]))

    def test_english_runs_and_duplicate_pages_are_not_scanned(self):
        dup = record("android", "de", "goals", ["Settings"])
        dup["same_as"] = "tab:today"
        report = self.scan([record("android", "en", "tab:today", ["Settings"]), dup])
        self.assertEqual((report["findings"], report["pages_scanned"]), ([], 1))

    def test_capture_problems_and_filters(self):
        report = self.scan([record("android", "de", "a", ["Settings"], status="crash"),
                            record("ios", "de", "a", ["Settings"])], platforms={"ios"})
        self.assertEqual([f["platform"] for f in report["findings"]], ["ios"])
        self.assertEqual(report["capture_problems"], [])
        report = scan.scan([self.run_dir], root=self.root)
        self.assertEqual(report["capture_problems"][0]["status"], "crash")

    def test_a_missing_glossary_is_reported_and_the_fallback_used(self):
        (self.root / "docs/fork/i18n/glossary.json").unlink()
        report = self.scan([record("android", "de", "a", ["NOOP", "Settings"])])
        self.assertTrue(any("glossary" in n and "missing" in n for n in report["notes"]))
        self.assertEqual([f["text"] for f in report["findings"]], ["Settings"])


class PseudoLocales(Fixture):
    def test_android_en_xa(self):
        found = self.findings(["[Šéţţîñĝš one two]", "[Ĥéåŕţ ŕåţé one] 72", "[Šéţţîñĝš] Today", "Heart rate", "NOOP"],
                              lang="en-XA")
        self.assertEqual(sorted(found), ["Heart rate", "[Šéţţîñĝš] Today"])
        self.assertEqual(found["[Šéţţîñĝš] Today"]["words"], ["Today"])
        self.assertEqual((found["Heart rate"]["kind"], found["Heart rate"]["origin"]), ("not-pseudo", "android"))

    def test_ios_pseudo(self):
        found = self.findings(["Ŝéţţîñĝš Ŝéţţîñĝš", "Settings", "OK"], lang="en-pseudo", platform="ios")
        self.assertEqual(sorted(found), ["Settings"])


class Cli(Fixture):
    def test_fail_and_out(self):
        layout.write_page(self.run_dir, record("android", "de", "a", ["Settings"]))
        out = Path(self.tmp.name) / "report.json"
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            code = scan.main([str(self.run_dir), "--root", str(self.root), "--out", str(out), "--fail",
                              "--suggest-allow"])
        self.assertEqual(code, 1)
        self.assertEqual(json.loads(out.read_text(encoding="utf-8"))["findings"][0]["text"], "Settings")
        self.assertIn('"reason": "TODO english-source', buf.getvalue())


class Patterns(unittest.TestCase):
    def test_pattern_needs_a_literal_word(self):
        self.assertIsNone(scan.make_pattern("%1$@ · %2$@"))
        self.assertIsNone(scan.make_pattern("Plain"))
        anchor, rx = scan.make_pattern("%lld days left")
        self.assertEqual(anchor, "days")
        self.assertTrue(rx.fullmatch("12 days left"))
        self.assertFalse(rx.fullmatch("12 days to go"))

    def test_skeleton_joins_swift_keys_to_catalog_keys(self):
        self.assertEqual(scan.skeleton('Core sentence \\(value)'), scan.skeleton("Core sentence %@"))
        self.assertEqual(scan.skeleton("%1$d of %2$lld"), scan.skeleton("%d of %lld"))

    def test_android_unescape(self):
        self.assertEqual(scan.android_unescape('"Don\\\'t"'), "Don't")
        self.assertEqual(scan.android_unescape("a\\nb \\u00e9"), "a\nb é")


class RealSources(unittest.TestCase):
    """The repository's own tables, loaded once: the rules hold on the real data, not only on the fixture."""

    @classmethod
    def setUpClass(cls):
        cls.sources = scan.load_sources()
        offered = ["de", "es", "fr", "it", "pt-PT", "pl", "ru", "zh-Hans", "zh-Hant"]
        cls.ex = scan.load_exemptions(scan.ROOT, cls.sources, offered)

    def check(self, text, lang):
        return scan.check_text(text, lang, "android", self.sources, self.ex)

    def test_sources_load(self):
        self.assertGreater(len(self.sources.english), 5000)
        self.assertGreater(len(self.sources.core_skeletons), 100)
        self.assertTrue({"de", "ru", "pl", "zh-Hans"} <= set(self.sources.tables))

    def test_known_texts(self):
        self.assertEqual(self.check("Settings", "de")["kind"], "english-source")
        self.assertIsNone(self.check("Einstellungen", "de"))
        self.assertIsNone(self.check("Training", "de"))
        self.assertEqual(self.check("Your sleep was short today", "pl")["kind"], "english-words")
        self.assertIsNone(self.check("NOOP", "ru"))
        self.assertEqual(self.check("Settings", "en-XA")["kind"], "not-pseudo")

    def test_common_english_words_are_not_native_anywhere(self):
        for code, table in self.sources.tables.items():
            for word in ("the", "your", "today", "with"):
                self.assertFalse(table.native(word), f"{word!r} counts as {code}")


if __name__ == "__main__":
    unittest.main()
