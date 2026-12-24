"""The pure logic of the page capture (Tools/screens): reading a uiautomator dump, the scroll loop and its stop
condition, the app preferences a capture writes, the artifact layout and manifest, and the language lists.
No device: the scroll loop runs against a scripted fake of the adb calls."""
from __future__ import annotations

import argparse
import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from screens import android_prefs, capture_android, languages, layout, registry, uidump  # noqa: E402

PKG = "io.github.dx23876.noop.demo.debug"


def node(text="", desc="", bounds=(0, 0, 0, 0), pkg=PKG, cls="android.widget.TextView", scrollable=False, children=""):
    b = "[%d,%d][%d,%d]" % bounds
    return (f'<node index="0" text="{text}" resource-id="" class="{cls}" package="{pkg}" content-desc="{desc}" '
            f'checkable="false" checked="false" clickable="false" enabled="true" focusable="false" focused="false" '
            f'scrollable="{"true" if scrollable else "false"}" long-clickable="false" password="false" '
            f'selected="false" bounds="{b}">{children}</node>')


def dump(*inner: str, trailer: str = "UI hierchary dumped to: /dev/tty") -> str:
    """A dump as `adb exec-out uiautomator dump /dev/tty` prints it: XML, then a status line on the same stream."""
    root = node(cls="android.widget.FrameLayout", bounds=(0, 0, 1080, 2400), children="".join(inner))
    return ("<?xml version='1.0' encoding='UTF-8' standalone='yes' ?><hierarchy rotation=\"0\">" + root +
            "</hierarchy>" + trailer)


LIST = (0, 200, 1080, 2100)


def page_dump(rows: list[str], offset: int = 0) -> str:
    """A scrolling page: a status bar from another package, a title, a list holding `rows`, and a tab bar."""
    items = "".join(node(text=r, bounds=(40, 260 + 200 * i - offset, 1040, 420 + 200 * i - offset))
                    for i, r in enumerate(rows) if 260 + 200 * i - offset < 2100 and 420 + 200 * i - offset > 200)
    return dump(
        node(text="12:00", pkg="com.android.systemui", bounds=(0, 0, 200, 80)),
        node(text="Today", bounds=(40, 100, 600, 180)),
        node(cls="androidx.compose.ui.platform.ComposeView", scrollable=True, bounds=LIST, children=items),
        node(text="", desc="Sleep", cls="android.view.View", bounds=(0, 2150, 270, 2400)),
        node(text="Sleep", desc="Sleep", bounds=(0, 2300, 270, 2400)),
    )


class DumpParsing(unittest.TestCase):
    def test_exec_out_trailer_and_xml_declaration_are_dropped(self):
        nodes, screen = uidump.parse_dump(page_dump(["Recovery", "Strain"]))
        self.assertEqual(screen, (0, 0, 1080, 2400))
        self.assertIn("Recovery", [n.text for n in nodes])

    def test_a_device_answer_without_hierarchy_raises(self):
        with self.assertRaises(uidump.DumpError):
            uidump.parse_dump("ERROR: could not get idle state.")
        with self.assertRaises(uidump.DumpError):
            uidump.parse_dump("<hierarchy rotation=\"0\"></hierarchy>")

    def test_bounds(self):
        self.assertEqual(uidump.parse_bounds("[1,-2][30,40]"), (1, -2, 30, 40))
        self.assertEqual(uidump.parse_bounds(None), (0, 0, 0, 0))

    def test_visible_texts_keep_the_apps_own_window_only(self):
        nodes, screen = uidump.parse_dump(dump(
            node(text="12:00", pkg="com.android.systemui", bounds=(0, 0, 200, 80)),
            node(text="Shown", bounds=(0, 100, 500, 200)),
            node(text="Collapsed", bounds=(0, 300, 0, 300)),
            node(text="Below", bounds=(0, 2500, 500, 2600)),
            node(text="Same", desc="Same", bounds=(0, 400, 500, 500)),
            node(desc="Close", cls="android.widget.Button", bounds=(900, 100, 1000, 200)),
        ))
        texts = uidump.visible_texts(nodes, screen, PKG)
        self.assertEqual([(t["text"], t["source"]) for t in texts], [("Shown", "text"), ("Same", "text"), ("Close", "desc")])
        self.assertEqual(texts[0]["bounds"], [0, 100, 500, 200])
        self.assertEqual(texts[2]["cls"], "Button")
        everything = uidump.visible_texts(nodes, screen)
        self.assertIn("12:00", [t["text"] for t in everything])


class ScrollContainer(unittest.TestCase):
    def test_the_largest_tall_scrollable_wins_and_a_carousel_does_not_count(self):
        nodes, screen = uidump.parse_dump(dump(
            node(cls="Carousel", scrollable=True, bounds=(0, 300, 1080, 700)),
            node(cls="Small", scrollable=True, bounds=(0, 800, 1080, 1300)),
            node(cls="List", scrollable=True, bounds=LIST),
        ))
        self.assertEqual(uidump.scroll_container(nodes, screen, PKG), LIST)

    def test_no_container(self):
        nodes, screen = uidump.parse_dump(dump(
            node(text="Static", bounds=(0, 100, 500, 200)),
            node(cls="Carousel", scrollable=True, bounds=(0, 300, 1080, 700)),
        ))
        self.assertIsNone(uidump.scroll_container(nodes, screen, PKG))

    def test_swipe_moves_content_up_inside_the_container(self):
        x1, y1, x2, y2 = uidump.swipe_for(LIST)
        self.assertEqual(x1, x2)
        self.assertGreater(y1, y2)
        for y in (y1, y2):
            self.assertTrue(LIST[1] < y < LIST[3])
        self.assertAlmostEqual((y1 - y2) / (LIST[3] - LIST[1]), 0.55, places=2)

    def test_signature_ignores_what_sits_outside_the_container(self):
        a = [{"text": "Row", "bounds": [0, 300, 100, 400]}, {"text": "Tab", "bounds": [0, 2300, 100, 2400]}]
        b = [{"text": "Row", "bounds": [0, 300, 100, 400]}, {"text": "Tab badge", "bounds": [0, 2300, 100, 2400]}]
        self.assertEqual(uidump.signature(a, LIST), uidump.signature(b, LIST))
        self.assertNotEqual(uidump.signature(a, None), uidump.signature(b, None))

    def test_stop_reasons(self):
        self.assertEqual(uidump.stop_reason(None, ("a",), 1, 10, None), "no-scroll")
        self.assertIsNone(uidump.stop_reason(None, ("a",), 1, 10, LIST))
        self.assertIsNone(uidump.stop_reason(("a",), ("b",), 2, 10, LIST))
        self.assertEqual(uidump.stop_reason(("a",), ("a",), 2, 10, LIST), "stable")
        self.assertEqual(uidump.stop_reason(("a",), ("b",), 10, 10, LIST), "cap")


class FakeCapture(capture_android.Capture):
    """The capture with every adb call replaced by a scripted list of dumps."""

    def __init__(self, dumps: list[str], **overrides):
        args = argparse.Namespace(serial=None, adb="adb", verbose=False, package=PKG, activity="", max_viewports=10,
                                  start_wait=0, settle=0, swipe_ms=1, pseudo_method="app")
        for k, v in overrides.items():
            setattr(args, k, v)
        super().__init__(args, {"defaults": {}})
        self.dumps, self.calls = list(dumps), []

    def start(self, page):
        self.calls.append(("start", page["id"]))

    def dump(self):
        self.calls.append(("dump",))
        return self.dumps.pop(0) if len(self.dumps) > 1 else self.dumps[0]

    def screenshot(self, path):
        self.calls.append(("shot", path.name))
        path.write_bytes(b"\x89PNG")

    def swipe(self, *xy):
        self.calls.append(("swipe",) + xy)

    def crashed(self):
        return False


ROWS = [f"Row {i}" for i in range(14)]
PAGE = {"id": "tab:today", "title": "Today", "scrolls": True}


class ScrollLoop(unittest.TestCase):
    def run_loop(self, dumps, shots=True, page=PAGE, **overrides):
        cap = FakeCapture(dumps, **overrides)
        with tempfile.TemporaryDirectory() as tmp:
            rec = cap.capture_page(page, Path(tmp), "light", shots)
            files = sorted(p.name for p in Path(tmp).iterdir())
        return cap, rec, files

    def test_scrolls_until_a_swipe_changes_nothing_and_keeps_every_row(self):
        dumps = [page_dump(ROWS, 0), page_dump(ROWS, 1000), page_dump(ROWS, 1700), page_dump(ROWS, 1700)]
        cap, rec, files = self.run_loop(dumps)
        self.assertEqual(rec["status"], "ok")
        self.assertEqual(rec["end"], "stable")
        self.assertEqual(len(rec["viewports"]), 3)  # the fourth repeats the third and is not kept
        self.assertEqual(files, ["light-01.png", "light-02.png", "light-03.png"])
        self.assertEqual(sum(1 for c in cap.calls if c[0] == "swipe"), 3)
        union = {t["text"] for t in layout.union_texts([rec])}
        self.assertTrue(set(ROWS) <= union, set(ROWS) - union)
        self.assertNotIn("12:00", union)

    def test_the_cap_ends_a_page_that_never_stops_changing(self):
        dumps = [page_dump(ROWS, 100 * i) for i in range(20)]
        _, rec, _ = self.run_loop(dumps, max_viewports=4)
        self.assertEqual((rec["end"], len(rec["viewports"])), ("cap", 4))

    def test_a_page_without_scrolling_container_takes_one_viewport(self):
        _, rec, _ = self.run_loop([dump(node(text="Only", bounds=(0, 100, 500, 200)))])
        self.assertEqual((rec["end"], len(rec["viewports"])), ("no-scroll", 1))

    def test_a_page_registered_as_not_scrolling_is_not_swiped(self):
        cap, rec, _ = self.run_loop([page_dump(ROWS, 0), page_dump(ROWS, 1000)], page=dict(PAGE, scrolls=False))
        self.assertEqual(len(rec["viewports"]), 1)
        self.assertFalse([c for c in cap.calls if c[0] == "swipe"])

    def test_text_only_languages_take_no_screenshots(self):
        _, rec, files = self.run_loop([page_dump(ROWS, 0), page_dump(ROWS, 0)], shots=False)
        self.assertEqual(files, [])
        self.assertIsNone(rec["viewports"][0]["png"])
        self.assertTrue(rec["viewports"][0]["texts"])

    def test_a_broken_dump_is_recorded_with_its_screenshot(self):
        _, rec, files = self.run_loop(["ERROR: could not get idle state."])
        self.assertEqual(rec["status"], "error")
        self.assertIn("viewport 1", rec["error"])
        self.assertEqual(files, ["light-01.png"])


class Prefs(unittest.TestCase):
    EXISTING = ("<?xml version='1.0' encoding='utf-8' standalone='yes' ?>\n<map>\n"
                '    <string name="noop.appLanguage">de</string>\n    <int name="noop.units" value="1" />\n</map>\n')

    def test_set_keeps_other_entries_and_replaces_the_key(self):
        out = android_prefs.prefs_xml(self.EXISTING, strings={"noop.appLanguage": "ru"}, booleans={"noop.onboarded": True})
        self.assertIn('<string name="noop.appLanguage">ru</string>', out)
        self.assertNotIn(">de<", out)
        self.assertIn('<int name="noop.units" value="1" />', out)
        self.assertIn('<boolean name="noop.onboarded" value="true" />', out)
        self.assertTrue(out.startswith("<?xml"))

    def test_none_removes_the_key_and_garbage_starts_empty(self):
        out = android_prefs.prefs_xml(self.EXISTING, strings={"noop.appLanguage": None})
        self.assertNotIn("appLanguage", out)
        self.assertIn("<map", android_prefs.prefs_xml("run-as: package not debuggable", strings={"a": "b"}))

    def test_capture_prefs_pass_the_gates_with_the_current_versions(self):
        out = android_prefs.capture_prefs("", "pt-PT")
        self.assertIn(f'<string name="{android_prefs.KEY_TERMS}">{android_prefs.terms_version()}</string>', out)
        self.assertIn(f'<string name="{android_prefs.KEY_CHANGELOG}">{android_prefs.changelog_version()}</string>', out)
        self.assertIn(f'<boolean name="{android_prefs.KEY_ONBOARDED}" value="true" />', out)
        self.assertIn(">pt-PT<", out)
        self.assertNotIn(android_prefs.KEY_LANGUAGE, android_prefs.capture_prefs("", None))

    def test_language_values_are_the_apps_storage_values(self):
        kotlin = (registry.ROOT / "android/app/src/main/java/com/noop/ui/AppLanguage.kt").read_text(encoding="utf-8")
        for tag in languages.for_platform("android"):
            self.assertIn(f'("{tag}", ', kotlin, f"{tag} is not an AppLanguage storage value")


class Layout(unittest.TestCase):
    def capture(self, appearance, rows):
        return {"appearance": appearance, "status": "ok", "error": None, "end": "stable",
                "viewports": [{"index": i + 1, "png": layout.viewport_png(appearance, i + 1),
                               "texts": [{"text": r, "source": "text", "bounds": [0, 0, 1, 1]} for r in vp]}
                              for i, vp in enumerate(rows)]}

    def test_union_is_first_seen_order_without_duplicates(self):
        union = layout.union_texts([self.capture("light", [["A", "B"], ["B", "C"]]), self.capture("dark", [["C", "D"]])])
        self.assertEqual([(t["text"], t["first"]) for t in union], [("A", "light-01"), ("B", "light-01"),
                                                                    ("C", "light-02"), ("D", "dark-01")])

    def test_manifest_pairs_platforms_per_page_and_language(self):
        page = {"id": "tab:today", "title": "Today", "group": "today"}
        other = {"id": "goals", "title": "Goals", "group": "goals"}
        with tempfile.TemporaryDirectory() as tmp:
            run = Path(tmp) / "r1"
            for platform in ("ios", "android"):
                layout.write_page(run, layout.page_record(page, platform, "de", [self.capture("light", [["A"]])]))
            layout.write_page(run, layout.page_record(other, "android", "de", [], same_as="tab:today"))
            (run / "ios/de/broken").mkdir(parents=True)
            (run / "ios/de/broken/texts.json").write_text("{", encoding="utf-8")
            manifest = json.loads(layout.write_manifest(run).read_text(encoding="utf-8"))
        self.assertEqual(manifest["run"], "r1")
        self.assertIn("demo seed", manifest["note"])
        self.assertEqual(manifest["platforms"], ["android", "ios"])
        pair = next(p for p in manifest["pairs"] if p["page"] == "tab:today")
        self.assertEqual((pair["ios"], pair["android"]), ("ios/de/tab_today", "android/de/tab_today"))
        today = next(e for e in manifest["entries"] if e.get("dir") == "android/de/tab_today")
        self.assertEqual(today["pngs"], ["android/de/tab_today/light-01.png"])
        self.assertEqual(today["status"], "ok")
        goals = next(e for e in manifest["entries"] if e.get("page") == "goals")
        self.assertEqual((goals["same_as"], goals["status"]), ("tab:today", "empty"))
        self.assertIn("error", next(e for e in manifest["entries"] if e.get("dir") == "ios/de/broken"))


class Languages(unittest.TestCase):
    def test_platform_lists(self):
        android, ios = languages.for_platform("android"), languages.for_platform("ios")
        self.assertEqual(android[0], "en")
        self.assertTrue({"de", "ru", "pl", "zh", "pt-PT"} <= set(android))
        self.assertIn("zh-Hant", ios)
        self.assertNotIn("zh-Hant", android)  # no values-b+zh+Hant
        self.assertEqual(languages.for_platform("android", pseudo=True)[-1], languages.PSEUDO_ANDROID)
        self.assertEqual(languages.for_platform("ios", pseudo=True)[-1], languages.PSEUDO_IOS)

    def test_resolve(self):
        self.assertEqual(languages.resolve("de, ru", "android"), ["de", "ru"])
        self.assertEqual(languages.resolve("de", "android", pseudo=True), ["de", "en-XA"])
        with self.assertRaises(ValueError):
            languages.resolve("zh-Hant", "android")
        with self.assertRaises(ValueError):
            languages.resolve("xx", "ios")

    def test_ios_arguments(self):
        self.assertEqual(languages.ios_language_args("zh"), ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"])
        self.assertEqual(languages.ios_language_args("pt-PT")[:2], ["-AppleLanguages", "(pt-PT)"])
        pseudo = languages.ios_language_args(languages.PSEUDO_IOS)
        self.assertIn("-NSDoubleLocalizedStrings", pseudo)
        self.assertIn("-NSShowNonLocalizedStrings", pseudo)


class Plan(unittest.TestCase):
    def test_list_needs_no_device(self):
        import contextlib
        import io
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            self.assertEqual(capture_android.main(["--list", "--pages", "tab:today goals", "--langs", "de"]), 0)
        self.assertIn("tab:today --es demo_tab today", buf.getvalue())
        self.assertIn("2 pages x 1 languages", buf.getvalue())


if __name__ == "__main__":
    unittest.main()
