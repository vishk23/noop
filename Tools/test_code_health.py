#!/usr/bin/env python3
"""Pins the measuring rules of code_health.py.

The code-health report compares each run against the previous one, so a silent change in how a line
or a type is counted would show up as a trend that never happened. These tests fix the rules on small
Swift snippets; a deliberate rule change has to update them and bump METHOD_VERSION together.

Standard `unittest`, discovered by `tools-python.yml` alongside the other Tools/ suites. No git needed.
"""

from __future__ import annotations

import unittest
from collections import Counter

import code_health as ch


def swift(path: str, src: str) -> ch.SwiftFile:
    return ch.SwiftFile(path, src)


def kotlin(path: str, src: str) -> ch.KotlinFile:
    return ch.KotlinFile(path, src)


class LexerTests(unittest.TestCase):
    def test_comments_are_not_code_lines(self):
        src = "// header\n\nlet a = 1 // trailing\n/* block\n still block */\nlet b = 2\n"
        masked, lines = ch.scan_swift(src)
        self.assertEqual(lines, {3, 6})
        self.assertNotIn("header", masked)
        self.assertNotIn("block", masked)
        self.assertEqual(len(masked), len(src))

    def test_nested_block_comment(self):
        _, lines = ch.scan_swift("/* a /* b */ still */\nlet x = 1\n")
        self.assertEqual(lines, {2})

    def test_strings_are_blanked_but_count_as_code(self):
        src = 'let s = "{ not a brace // not a comment }"\nlet t = """\n  { inside }\n  """\n'
        masked, lines = ch.scan_swift(src)
        self.assertNotIn("{", masked)
        self.assertEqual(lines, {1, 2, 3, 4})

    def test_interpolation_with_nested_string(self):
        masked, _ = ch.scan_swift('let s = "a \\(f("}")) b"\nstruct A {}\n')
        self.assertEqual(masked.count("{"), 1)
        self.assertEqual(masked.count("}"), 1)

    def test_raw_string_keeps_quotes_inside(self):
        masked, _ = ch.scan_swift('let r = #"say "hi" { "#\nstruct B {}\n')
        self.assertEqual(masked.count("{"), 1)

    def test_escaped_quote(self):
        masked, _ = ch.scan_swift('let e = "a \\" {"\nstruct C {}\n')
        self.assertEqual(masked.count("{"), 1)


class DeclarationTests(unittest.TestCase):
    def test_types_extensions_and_nesting(self):
        f = swift("Strand/A.swift", (
            "import struct Foundation.Date\n"
            "final class Model: ObservableObject {\n"
            "    @Published var a = 1\n"
            "    class func make() -> Model { Model() }\n"
            "    struct Inner { let x = 1 }\n"
            "}\n"
            "extension Model {\n"
            "    func go() {}\n"
            "}\n"
            "struct Screen<T: Equatable>: View where T: Hashable {\n"
            "    var body: some View { Text(\"\") }\n"
            "}\n"))
        names = [(d["kind"], d["qualified"]) for d in f.decls]
        self.assertEqual(names, [("class", "Model"), ("struct", "Model.Inner"), ("extension", "Model"),
                                 ("struct", "Screen")])
        types = ch.analyse_types([f])
        self.assertEqual(types["Model"]["blocks"], 2)
        self.assertEqual(types["Model"]["code"], 5 + 3)
        self.assertTrue(types["Model"]["observable_object"])
        self.assertTrue(types["Screen"]["is_view"])
        self.assertFalse(types["Model"]["is_view"])

    def test_inheritance_clause(self):
        self.assertEqual(ch.inheritance("<T: P>: View, Sendable where T: Q "), ["View", "Sendable"])
        self.assertEqual(ch.inheritance(" "), [])
        self.assertEqual(ch.inheritance(": SwiftUI.View"), ["SwiftUI.View"])

    def test_view_modifier_is_not_a_view(self):
        f = swift("Strand/M.swift", "struct Glow: ViewModifier {\n func body(content: Content) -> some View { content }\n}\n")
        self.assertFalse(ch.analyse_types([f])["Glow"]["is_view"])


class FanoutTests(unittest.TestCase):
    def test_observable_object_observers(self):
        model = swift("Strand/Store.swift", (
            "final class Store: ObservableObject {\n  @Published var a = 0\n  @Published var b = 0\n}\n"))
        views = swift("Strand/Views.swift", (
            "struct One: View {\n  @EnvironmentObject var store: Store\n  var body: some View { EmptyView() }\n}\n"
            "struct Two: View {\n  @StateObject private var store = Store()\n  var body: some View { EmptyView() }\n}\n"
            "struct Three: View {\n  @ObservedObject var s: Store\n  @ObservedObject var t: Store\n"
            "  var body: some View { EmptyView() }\n}\n"))
        types = ch.analyse_types([model, views])
        oo, ob = ch.analyse_fanout([model, views], types)
        self.assertEqual(ob, [])
        row = oo[0]
        self.assertEqual((row["name"], row["published"], row["observers"], row["sites"]), ("Store", 2, 3, 4))

    def test_observable_macro_observers(self):
        model = swift("Strand/Obs.swift", (
            "@Observable\n@MainActor\nfinal class Feed {\n  var a = 0\n  var b: Int { a + 1 }\n"
            "  @ObservationIgnored var c = 0\n  func f() { var local = 1; local += 1 }\n}\n"))
        views = swift("Strand/FeedViews.swift", (
            "struct A: View {\n  @Environment(Feed.self) private var feed\n  var body: some View { EmptyView() }\n}\n"
            "struct B: View {\n  @State private var feed = Feed()\n  var body: some View { EmptyView() }\n}\n"
            "struct C: View {\n  @Bindable var feed: Feed\n  var body: some View { EmptyView() }\n}\n"
            "struct D: View {\n  let feed: Feed\n  var body: some View { EmptyView() }\n}\n"))
        types = ch.analyse_types([model, views])
        _, ob = ch.analyse_fanout([model, views], types)
        row = ob[0]
        self.assertEqual(row["name"], "Feed")
        self.assertEqual(row["vars_estimate"], 1)
        self.assertEqual((row["env"], row["state"], row["bindable"], row["property"], row["observers"]),
                         (1, 1, 1, 1, 4))


class PathAndRiskTests(unittest.TestCase):
    def test_product_paths(self):
        self.assertTrue(ch.is_product_swift("Strand/App/AppModel.swift"))
        self.assertTrue(ch.is_product_swift("Packages/WhoopStore/Sources/WhoopStore/Reads.swift"))
        self.assertFalse(ch.is_product_swift("Packages/WhoopStore/Tests/WhoopStoreTests/X.swift"))
        self.assertFalse(ch.is_product_swift("StrandTests/FooTests.swift"))
        self.assertFalse(ch.is_product_swift("Tools/SleepBench/main.swift"))
        self.assertFalse(ch.is_product_swift("Vendor/Nomic/x.swift"))
        self.assertFalse(ch.is_product_swift("Packages/WhoopStore/Package.swift"))
        self.assertTrue(ch.is_test_path("StrandiOSTests/A.swift"))

    def test_risk_markers_ignore_comments_and_strings(self):
        f = swift("Strand/R.swift", (
            "let a = try! x()\nlet b = y as! Z\nfatalError(\"no\")\n"
            "// try! in a comment\nlet s = \"as! in a string\"\n"))
        self.assertEqual(ch.analyse_risk([f]),
                         [{"file": "Strand/R.swift", "try!": 1, "as!": 1, "fatalError": 1, "!!": 0, "TODO()": 0,
                           "total": 3}])

    def test_kotlin_paths_and_areas(self):
        core = {"StrandCore", "NoopCoreJNI"}
        main = "android/app/src/main/java/com/noop/ui/forge/ForgeToday.kt"
        self.assertTrue(ch.is_product_kotlin(main))
        self.assertFalse(ch.is_product_kotlin("android/app/src/test/java/com/noop/ui/XTest.kt"))
        self.assertFalse(ch.is_product_kotlin("android/app/src/debug/java/com/noop/Debug.kt"))
        self.assertFalse(ch.is_product_kotlin("android/app/build.gradle.kts"))
        self.assertTrue(ch.is_test_kotlin("android/app/src/test/java/com/noop/ui/XTest.kt"))
        self.assertTrue(ch.is_test_kotlin("android/app/src/androidTest/java/com/noop/A.kt"))
        self.assertFalse(ch.is_product_swift("android/app/src/main/x.swift"))
        self.assertEqual(ch.area_of(main, core), "Android")
        self.assertEqual(ch.area_of("Packages/StrandCore/Sources/StrandCore/A.swift", core), "Core")
        self.assertEqual(ch.area_of("Packages/StrandDesign/Sources/StrandDesign/A.swift", core), "Apple")
        self.assertEqual(ch.area_of("Strand/App/AppModel.swift", core), "Apple")
        self.assertEqual(ch.android_package(main), "ui")
        self.assertEqual(ch.android_package("android/app/src/main/java/com/noop/NoopApplication.kt"), "(Wurzel)")

    def test_core_packages_follow_path_dependencies(self):
        manifests = {
            "Packages/NoopCoreJNI/Package.swift": '.package(path: "../StrandCore"),\n'
                                                  '// .package(path: "../StrandDesign") is commented out\n',
            "Packages/StrandCore/Package.swift": '.package(path: "../WhoopStore")',
            "Packages/WhoopStore/Package.swift": '.package(url: "https://github.com/groue/GRDB.swift")',
            "Packages/StrandDesign/Package.swift": "",
        }
        self.assertEqual(ch.core_packages(manifests), {"NoopCoreJNI", "StrandCore", "WhoopStore"})
        self.assertEqual(ch.core_packages({}), set())

    def test_kotlin_risk_markers(self):
        f = kotlin("android/app/src/main/java/com/noop/R.kt", (
            'val a = b!!.c\nval d = e != f\nval g = TODO("later")\n// x!! in a comment\nval s = "y!!"\n'))
        row = ch.analyse_risk([f])[0]
        self.assertEqual((row["!!"], row["TODO()"], row["try!"], row["total"]), (1, 1, 0, 2))


class GitParsingTests(unittest.TestCase):
    def test_name_only_log_counts_each_commit_once(self):
        log = "\x00\n\na.swift\nb.swift\n\x00\n\na.swift\na.swift\n"
        self.assertEqual(ch.parse_name_only_log(log), {"a.swift": 2, "b.swift": 1})


class DocDriftTests(unittest.TestCase):
    MAIN = {"Strand/App/AppModel.swift", "docs/fork/decisions.md", "StrandiOS/App/RootTabView.swift",
            "android/app/src/main/java/com/noop/ui/forge/ForgeToday.kt"}

    def drift(self, text, doc="docs/fork/x.md", ignored=frozenset()):
        return ch.analyse_doc_drift({doc: text}, code_words={"AppModel", "RootTabView", "ForgeTodayScreen"},
                                    declared={"AppModel"}, main_paths=self.MAIN,
                                    is_ignored=lambda p: p in ignored)

    def test_findings(self):
        text = ("`Strand/App/AppModel.swift` `AppModel.swift:12` `Strand/Old.swift` `Gone.swift` "
                "`ForgeToday.kt` `Gone.kt` `AppModel.shared` `GoneView` `ForgeTodayScreen` "
                "`Settings` `groue/GRDB.swift` `vX.Y.Z.md` `Config/Secret.xcconfig` `StrandiOS`\n"
                "```\n`InsideFence`\n```\n")
        found = {(d["ref"], d["kind"]) for d in self.drift(text, ignored={"Config/Secret.xcconfig"})}
        self.assertEqual(found, {("Strand/Old.swift", "file"), ("Gone.swift", "file"), ("Gone.kt", "file"),
                                 ("GoneView", "type")})

    def test_scope(self):
        self.assertFalse(ch.is_doc_in_scope("docs/CHANGELOG.md"))
        self.assertFalse(ch.is_doc_in_scope("docs/fork/releases/v12.0.1.md"))
        self.assertFalse(ch.is_doc_in_scope("docs/fork/code-health/2026-10-10.md"))
        self.assertFalse(ch.is_doc_in_scope("README.md"))
        self.assertFalse(ch.is_doc_in_scope("docs/fork/decisions.md"))
        self.assertTrue(ch.is_doc_in_scope("docs/fork/COACH.md"))


class KotlinLexerTests(unittest.TestCase):
    def test_comments_strings_and_templates(self):
        src = ('// header\n/* a /* nested */ still */\nval s = "a ${f("}")} { b"\n'
               'val r = """\n  { raw } ${x}\n"""\nclass A {}\n')
        masked, refs, lines = ch.scan_kotlin(src)
        self.assertEqual(masked.count("{"), 1)
        self.assertEqual(masked.count("}"), 1)
        self.assertNotIn("header", masked)
        self.assertNotIn("nested", refs)
        self.assertIn("{ raw }", refs)  # strings stay in the reference text
        self.assertEqual(lines, {3, 4, 5, 6, 7})
        self.assertEqual(len(masked), len(src))
        self.assertEqual(len(refs), len(src))

    def test_char_literals_and_backtick_names(self):
        masked, _, _ = ch.scan_kotlin("val q = '\"'\nval b = '\\''\nfun `it's fine`() {}\nclass B {}\n")
        self.assertEqual(masked.count("{"), 2)
        self.assertIn("class B", masked)

    def test_raw_string_with_trailing_quote(self):
        masked, _, _ = ch.scan_kotlin('val r = """say "hi""""\nclass C {}\n')
        self.assertIn("class C {}", masked)


class KotlinDeclarationTests(unittest.TestCase):
    def test_types_bodies_and_companions(self):
        f = kotlin("android/app/src/main/java/com/noop/ui/A.kt", (
            "data class Row(val a: Int)\n"
            "class Screen(\n    private val x: Int,\n) : Base(),\n    Other {\n"
            "    companion object {\n        const val K = 1\n    }\n"
            "    object Named { }\n"
            "}\n"
            "val k = Screen::class\n"
            "interface Port { fun send() }\n"))
        names = [(d["kind"], d["qualified"]) for d in f.decls]
        self.assertEqual(names, [("class", "Screen"), ("object", "Screen.Companion"),
                                 ("object", "Screen.Named"), ("interface", "Port")])

    def test_composables(self):
        f = kotlin("android/app/src/main/java/com/noop/ui/C.kt", (
            "@Composable\nfun Big(\n    a: Int,\n) {\n    Text(\"x\")\n    Text(\"y\")\n}\n"
            "@Preview\n@Composable\nprivate fun BigPreview() { Big(1) }\n"
            "fun plain() {}\n"))
        rows = ch.analyse_composables([f])
        self.assertEqual([(r["name"], r["code"]) for r in rows], [("Big", 6), ("BigPreview", 1)])

    def test_header_body_open(self):
        text = "fun f(a: Int): Int = a\nfun g() {\n}\n"
        self.assertIsNone(ch.header_body_open(text, text.index("(")))
        self.assertEqual(ch.header_body_open(text, text.index("g(")), text.index("{"))
        multi = "class X(\n  a: Int\n) : Y,\n  Z\n{\n}\n"
        self.assertEqual(ch.header_body_open(multi, multi.index("(")), multi.index("{"))


class AndroidShellTests(unittest.TestCase):
    def test_logic_without_core(self):
        body = "fun f() {}\n" * ch.SHELL_LOGIC_LINES
        files = [
            kotlin("android/app/src/main/java/com/noop/analytics/Math.kt", "package com.noop.analytics\n" + body),
            kotlin("android/app/src/main/java/com/noop/analytics/Wrap.kt",
                   "package com.noop.analytics\nimport com.noop.core.CoreSleep\n" + body),
            kotlin("android/app/src/main/java/com/noop/ui/Screen.kt", "package com.noop.ui\n" + body),
        ]
        shell = ch.analyse_android_shell(files)
        self.assertEqual([r["path"].rsplit("/", 1)[-1] for r in shell["logic_without_core"]], ["Math.kt"])
        analytics = next(p for p in shell["packages"] if p["package"] == "analytics")
        self.assertEqual((analytics["files"], analytics["core_files"], analytics["shell"]), (2, 1, False))


class ReachabilityTests(unittest.TestCase):
    def test_islands_are_found(self):
        base = "android/app/src/main/java/com/noop/"
        files = [
            kotlin(base + "ui/MainActivity.kt", "class MainActivity : ComponentActivity() {\n    fun f() { Home() }\n}\n"),
            kotlin(base + "ui/Home.kt", "@Composable\nfun Home() { val x = helperValue }\n"),
            kotlin(base + "ui/Helpers.kt", "val helperValue = 1\n"),
            kotlin(base + "analytics/OldEngine.kt", "class OldEngine {\n    fun run() = OldStager().go()\n}\n"),
            kotlin(base + "analytics/OldStager.kt", "class OldStager {\n    fun go() = OldEngine()\n}\n"),
        ]
        manifest = ['<activity android:name=".ui.MainActivity" />']
        rows = ch.kotlin_reachability(files, manifest)
        self.assertEqual([r["path"].rsplit("/", 1)[-1] for r in rows], ["OldEngine.kt", "OldStager.kt"])
        self.assertEqual(ch.kotlin_reachability(files, []), [])


class DeadCodeTests(unittest.TestCase):
    def run_dead(self, files, others=None, tests=None, own_types=None):
        corpus = {lang: {"product": Counter(), "tests": Counter(), "tools": Counter()} for lang in ("swift", "kotlin")}
        for f in files:
            corpus[f.lang]["product"].update(ch.WORD_RE.findall(f.refs))
        lang = files[0].lang
        for role, texts in (("product", others or []), ("tests", tests or [])):
            for t in texts:
                corpus[lang][role].update(ch.WORD_RE.findall(t))
        own = own_types if own_types is not None else {d["name"] for f in files for d in f.decls}
        areas = {f.path: "Apple" for f in files}
        return {(r["name"], r["verdict"]) for r in ch.analyse_dead_code(files, areas, corpus, own)["candidates"]}

    def test_swift_private_and_global(self):
        f = swift("Strand/A.swift", (
            "struct A {\n"
            "    private func unusedHelper() {}\n"
            "    private func usedHelper() {}\n"
            "    func run() { usedHelper() }\n"
            "    func orphanMethod() {}\n"
            "    // orphanMethod is only named in this comment\n"
            "    func onlyTested() {}\n"
            "    static let orphanConstant = 1\n"
            "    let storedField = 2\n"
            "    override func overridden() {}\n"
            "    @objc func selectorTarget() {}\n"
            "    var body: Int { 1 }\n"
            "}\n"
            "func runner() { A().run() }\n"))
        # `runner` is only named in a string elsewhere in the shipped code, which keeps it alive.
        found = self.run_dead([f], others=['register("runner")'], tests=["A().onlyTested()"])
        self.assertEqual(found, {("unusedHelper", "privat"), ("orphanMethod", "projektweit"),
                                 ("onlyTested", "nur-tests"), ("orphanConstant", "projektweit")})

    def test_swift_protocol_witnesses_are_kept(self):
        f = swift("Strand/B.swift", (
            "protocol Store { func load() }\n"
            "private struct Impl: Store {\n    func load() {}\n    func helper() {}\n}\n"
            "final class Delegate: NSObject, CBCentralManagerDelegate {\n"
            "    func centralManagerDidUpdateState(_ c: CBCentralManager) {}\n"
            "    private func reallyDead() {}\n}\n"
            "func make() -> Store { Impl() }\n"))
        found = self.run_dead([f], others=["make()", "Delegate()"])
        self.assertEqual(found, {("helper", "projektweit"), ("reallyDead", "privat")})

    def test_swift_codable_fields_and_wrappers(self):
        f = swift("Strand/C.swift", (
            "struct Saved: Codable {\n    private var version = 1\n}\n"
            "struct V: View {\n    @AppStorage(\"k\") private var flag = false\n"
            "    var body: some View { Text(\"\") }\n}\n"))
        product = Counter(ch.WORD_RE.findall(f.refs) + ["V", "Saved"])
        rows = ch.analyse_dead_code([f], {f.path: "Apple"},
                                    {"swift": {"product": product, "tests": Counter(), "tools": Counter()}},
                                    {"Saved", "V"})["candidates"]
        self.assertEqual([(r["name"], r["wrapper"]) for r in rows], [("flag", "@AppStorage")])

    def test_kotlin_rules(self):
        f = kotlin("android/app/src/main/java/com/noop/ui/K.kt", (
            "private fun deadPrivate() {}\n"
            "private fun livePrivate() {}\n"
            "fun caller() { livePrivate() }\n"
            "@Preview\n@Composable\nfun KPreview() {}\n"
            "@Suppress(\"unused\")\nfun keptOnPurpose() {}\n"
            "class Receiver : BroadcastReceiver() {\n"
            "    override fun onReceive(c: Context, i: Intent) {}\n}\n"
            "object Native {\n    external fun nativeUnused(): Int\n    external fun nativeUsed(): Int\n}\n"
            "class Row(private val field: Int)\n"))
        found = self.run_dead([f], others=["<receiver android:name=\".ui.Receiver\" />", "caller()",
                                           "Native.nativeUsed()", "Row(1)"])
        self.assertEqual(found, {("deadPrivate", "privat"), ("nativeUnused", "projektweit")})

    def test_twins_do_not_keep_each_other_alive(self):
        sw = swift("Packages/StrandAnalytics/Sources/StrandAnalytics/SleepStager.swift",
                   "public struct SleepStager {}\n")
        kt = kotlin("android/app/src/main/java/com/noop/analytics/SleepStager.kt", "class SleepStager {\n}\n")
        corpus = {lang: {"product": Counter(), "tests": Counter(), "tools": Counter()} for lang in ("swift", "kotlin")}
        for f in (sw, kt):
            corpus[f.lang]["product"].update(ch.WORD_RE.findall(f.refs))
        corpus["swift"]["product"].update(["SleepStager"])  # the Apple app uses the Swift one
        rows = ch.analyse_dead_code([sw, kt], {sw.path: "Core", kt.path: "Android"}, corpus,
                                    {"SleepStager"})["candidates"]
        self.assertEqual([(r["name"], r["area"]) for r in rows], [("SleepStager", "Android")])
        self.assertEqual(ch.corpus_language("android/app/src/main/AndroidManifest.xml"), "kotlin")
        self.assertEqual(ch.corpus_language("project.yml"), "swift")

    def test_corpus_roles(self):
        tests = {"StrandTests/A.swift"}
        self.assertEqual(ch.corpus_role("StrandTests/A.swift", tests), "tests")
        self.assertEqual(ch.corpus_role("Tools/SleepBench/main.swift", tests), "tools")
        self.assertEqual(ch.corpus_role("android/app/src/main/AndroidManifest.xml", tests), "product")
        self.assertEqual(ch.corpus_role("Packages/StrandCore/Package.swift", tests), "product")


class JniTests(unittest.TestCase):
    def test_demangle(self):
        self.assertEqual(ch.jni_demangle("com_noop_core_SwiftCore_open_1store"), ("SwiftCore", "open_store"))

    def test_pairing(self):
        sw = swift("Packages/NoopCoreJNI/Sources/NoopCore/JNIExports.swift", (
            '@_cdecl("Java_com_noop_core_SwiftCore_openStore")\npublic func a() {}\n'
            '@_cdecl("Java_com_noop_core_SwiftCore_gone")\npublic func b() {}\n'))
        kt = kotlin("android/app/src/main/java/com/noop/core/SwiftCore.kt", (
            "object SwiftCore {\n    external fun openStore(path: String): Long\n"
            "    external fun missing(): Int\n}\n"))
        jni = ch.analyse_jni([sw], [kt])
        self.assertEqual([r["method"] for r in jni["export_without_external"]], ["gone"])
        self.assertEqual([r["method"] for r in jni["external_without_export"]], ["missing"])


class DecisionTests(unittest.TestCase):
    def test_rows_sections_and_signals(self):
        text = ("| Date | Decision | Why |\n|---|---|---|\n"
                "| 2026-07-23 | Parity contract is **retired** | No Android |\n"
                "| 2026-07-24 | Keep tiles separate | risky |\n"
                "### 2026-10-06 — Bidirectional sync\n"
                "## The food log, after Bevel, on iOS and Android (2026-11-08)\n"
                "## Plain heading without a date\n")
        rows = ch.parse_decisions(text)
        self.assertEqual([(r["date"], r["kind"], r["signals"]) for r in rows],
                         [("2026-07-23", "row", ["retired"]), ("2026-07-24", "row", []),
                          ("2026-10-06", "section", []), ("2026-11-08", "section", [])])
        self.assertEqual(rows[2]["decision"], "Bidirectional sync")


class TrendTests(unittest.TestCase):
    def result(self, method=ch.METHOD_VERSION, files=1):
        r = {"meta": {"method_version": method, "run_date": "2026-10-10", "ref": "main", "ref_sha": "a" * 40,
                      "ref_date": "2026-10-10T10:00:00+02:00", "window_days": 60, "core_packages": ["StrandCore"]},
             "files": [{"path": "Strand/A.swift", "area": "Apple", "lang": "swift", "code": 600,
                        "physical": 700}] * files,
             "types": [], "views": [], "composables": [], "commits": 3, "hotspots": [],
             "observable_objects": [], "observable_classes": [], "test_gaps": {"types": [], "files": []},
             "risk": [], "doc_drift": [], "decisions": [],
             "android_shell": {"packages": [], "logic_without_core": [], "unreachable": []},
             "dead_code": {"candidates": [], "excluded": {}},
             "jni": {"exports": 0, "externals": 0, "export_without_external": [], "external_without_export": []}}
        r["headline"] = ch.headline(r)
        return r

    def test_delta_against_previous(self):
        md = ch.render_markdown(self.result(files=2), self.result(files=1))
        self.assertIn("| Produktdateien | 1 | 2 | +1 |", md)
        self.assertIn("| Apple: Codezeilen | 600 | 1200 | +600 |", md)
        self.assertIn("| Core: Dateien | 0 | 0 | ±0 |", md)

    def test_method_change_is_not_compared(self):
        md = ch.render_markdown(self.result(), self.result(method=ch.METHOD_VERSION - 1))
        self.assertIn("Nicht vergleichbar", md)
        self.assertNotIn("| vorher |", md)

    def test_baseline(self):
        self.assertIn("Baseline", ch.render_markdown(self.result(), None))

    def test_no_upstream_section(self):
        self.assertNotIn("Upstream", ch.render_markdown(self.result(), None))


if __name__ == "__main__":
    unittest.main()
