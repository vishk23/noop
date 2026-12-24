"""The coach's meaning-based question routing (Tools/coach_routes): its inputs cover every app language, and the
trained weights belong to the model file both phones download."""
import json
import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
ROUTES = json.loads((ROOT / "Tools/coach_routes/routes.json").read_text(encoding="utf-8"))
# The app catalogue's languages: one Tools/translations file each (the prefixed ones are other catalogues).
APP_LANGUAGES = {"en"} | {p.stem for p in (ROOT / "Tools/translations").glob("*.json")
                          if re.fullmatch(r"[a-z]{2}(-[A-Za-z]+)?", p.stem)}


def pinned(path: str, pattern: str) -> str:
    match = re.search(pattern, (ROOT / path).read_text(encoding="utf-8"))
    assert match, f"no model hash in {path}"
    return match.group(1)


class CoachRoutesTests(unittest.TestCase):
    def test_every_route_has_anchors_in_every_app_language(self):
        self.assertEqual(set(ROUTES["anchors"]), {"history", "workouts", "catalog", "logs", "none"})
        for route, languages in ROUTES["anchors"].items():
            self.assertEqual(set(languages), APP_LANGUAGES, route)
            for language, texts in languages.items():
                self.assertGreaterEqual(len(texts), 2, f"{route} {language}")

    def test_every_route_has_held_out_checks_in_every_app_language(self):
        self.assertEqual(set(ROUTES["tests"]), set(ROUTES["anchors"]))
        for route, languages in ROUTES["tests"].items():
            self.assertEqual(set(languages), APP_LANGUAGES, route)

    def test_no_check_is_also_an_anchor(self):
        anchors = {t for langs in ROUTES["anchors"].values() for texts in langs.values() for t in texts}
        for langs in ROUTES["tests"].values():
            for texts in langs.values():
                for text in [texts] if isinstance(texts, str) else texts:
                    self.assertNotIn(text, anchors)

    def test_the_weights_belong_to_the_model_both_phones_download(self):
        weights = pinned("Strand/AI/CoachRouteWeights.swift", r'modelSHA256 = "([0-9a-f]{64})"')
        self.assertEqual(weights, pinned("StrandiOS/AI/CoachMemoryModelDownload.swift", r'sha256 = "([0-9a-f]{64})"'))
        self.assertEqual(weights, pinned("android/app/src/main/java/com/noop/ai/CoachMemoryModel.kt",
                                         r'SHA256 = "([0-9a-f]{64})"'))
        self.assertEqual(weights, pinned("Tools/bootstrap-nomic.sh", r'NOMIC_SHA256="([0-9a-f]{64})"'))

    def test_the_generated_checks_match_the_held_out_questions(self):
        generated = (ROOT / "Packages/NoopCoreJNI/Tests/NoopCoreTests/CoachRouteChecks.swift").read_text(
            encoding="utf-8")
        count = sum(1 if isinstance(t, str) else len(t) for langs in ROUTES["tests"].values() for t in langs.values())
        self.assertEqual(generated.count('\n        ("'), count, "rerun build_route_vectors.py")


if __name__ == "__main__":
    unittest.main()
