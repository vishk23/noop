"""The morning advice keeps its wording in every language (owner 2026-11-28: "dass die Texte gut bleiben, auch in
anderen Sprachen").

Every sentence `TrainingGuidanceText.headline` and `.reason` can show must be translated into all nine app languages,
differ from the English source, carry no dashes, and the German must not slip back into English training words
("Cardio", "Recovery") the old wording used. The Android app shows the same sentences through the core, so this guards
both apps.
"""

import json
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "Strand/Screens/TrainingGuidanceText.swift"
CATALOG = ROOT / "Strand/Resources/Localizable.xcstrings"
LANGUAGES = ["de", "es", "fr", "it", "pl", "pt-PT", "ru", "zh-Hans", "zh-Hant"]
# "Recovery" is not here: it is the score's name, kept English in every language since 2026-12-07 (`ScoreNaming`).
GERMAN_ENGLISH_WORDS = ["Cardio", "Push", "Strength", "Easy", "Workout", "Session"]


def advice_sentences() -> list[str]:
    text = SOURCE.read_text(encoding="utf-8")
    keys: list[str] = []
    for name in ("headline", "reason"):
        start = text.index(f"static func {name}(_ advice: MorningAdviceReading)")
        end = text.index("\n    }\n", start)
        keys += re.findall(r'String\(localized: "((?:[^"\\]|\\.)*)"\)', text[start:end])
    return sorted(set(keys))


class AdviceWordingTests(unittest.TestCase):
    def setUp(self):
        self.catalog = json.loads(CATALOG.read_text(encoding="utf-8"))["strings"]
        self.keys = advice_sentences()

    def test_the_source_has_the_advice_sentences(self):
        self.assertGreaterEqual(len(self.keys), 20, "the parser found too few sentences: it no longer reads the source")

    def test_every_sentence_is_translated_into_every_language(self):
        for key in self.keys:
            entry = self.catalog.get(key)
            self.assertIsNotNone(entry, f"missing from the catalogue: {key}")
            localizations = entry.get("localizations", {})
            for lang in LANGUAGES:
                value = localizations.get(lang, {}).get("stringUnit", {}).get("value", "")
                self.assertTrue(value, f"{lang} missing for: {key}")
                self.assertNotEqual(value, key, f"{lang} is still English for: {key}")

    def test_no_dashes_in_any_language(self):
        for key in self.keys:
            for lang, loc in self.catalog[key].get("localizations", {}).items():
                value = loc.get("stringUnit", {}).get("value", "")
                self.assertNotIn("–", value, f"{lang}: {value}")
                self.assertNotIn("—", value, f"{lang}: {value}")

    def test_german_uses_no_english_training_words(self):
        for key in self.keys:
            value = self.catalog[key]["localizations"]["de"]["stringUnit"]["value"]
            for word in GERMAN_ENGLISH_WORDS:
                self.assertNotRegex(value, rf"\b{word}\b", f"de: {value}")


if __name__ == "__main__":
    unittest.main()
