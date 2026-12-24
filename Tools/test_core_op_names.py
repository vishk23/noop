"""Every operation name the Android app sends to the shared core has a case in the core's dispatch.

Why this exists (code-health report 2026-12-08, item 6): Kotlin reaches the core through
`SwiftCore.call("<op>", json)`, and `CoreCall.perform` answers an unknown name with `{"error":"unknownOp"}`.
Most Kotlin wrappers turn that answer into null, and the screen then computes its own figure or shows
nothing. A renamed or mistyped name therefore fails silently. This test reads both sides from source:

- Kotlin: every `SwiftCore.call` site, every function that hands one of its parameters on to such a site
  (directly, through a string template, or through a local `val`), and every call of those functions with a
  literal name (`Tools/core_op_names.py`).
- Swift: every string literal in a `case` pattern or an `op == "…"` comparison in the core's own files
  under `Packages/NoopCoreJNI/Sources/NoopCore` (the symlinked app files are skipped).

A Kotlin name that the parser cannot resolve to literal text is not skipped: it must be listed in
`DYNAMIC_SITES` with the reason, and an entry that no longer matches a site fails too. The reverse direction
(dispatch cases no Kotlin site names) is printed as information and never fails: iOS-only, test-only and
retired cases are legitimate.
"""
import unittest

import core_op_names as ops

# Sites whose operation name is not literal text in the source, keyed by `file:function`, with why the
# names they can produce are still covered. Must match the parser's unresolved list exactly.
DYNAMIC_SITES: dict[str, str] = {
    "android/app/src/main/java/com/noop/ui/ActiveWorkoutStore.kt:shared":
        "the journal's transport lambda; ActiveWorkoutJournal calls it only with the literals in "
        "DYNAMIC_SITE_NAMES, which RepositoryTest checks against the file and the core",
    "android/app/src/main/java/com/noop/ui/forge/studio/ForgeStudioEditor.kt:run":
        "the Studio editors' one sender; `rememberStudioEditor` refuses any op outside `studioEditorOps`, the "
        "literals listed in DYNAMIC_SITE_NAMES",
}

# The names each dynamic site sends, written out, because the census cannot follow them (a constructor
# lambda). Each must appear as a quoted literal in the site's file and be a case the core answers, so a
# rename on either side still fails here (review 2026-12-08).
DYNAMIC_SITE_NAMES: dict[str, set[str]] = {
    "android/app/src/main/java/com/noop/ui/ActiveWorkoutStore.kt:shared":
        {"workout.journal.store", "workout.journal.load", "workout.journal.clear"},
    "android/app/src/main/java/com/noop/ui/forge/studio/ForgeStudioEditor.kt:run":
        {"studio.editor.strength", "studio.editor.setRow", "studio.editor.prefs", "studio.editor.endurance",
         "studio.editor.step"},
}

# Kotlin names that no case spells out but a prefix handler in the core answers on purpose.
# Each is the "read the state, change nothing" form of a family whose actions are cases: the family's
# `hasPrefix` branch in `CoreCall.perform` hands it to a runner whose `switch` falls to `default: break` and
# answers the current state.
PREFIX_HANDLED: dict[str, str] = {
    "coach.drafts": "CoreCoachDrafts.run, default branch: the open Hevy drafts",
    "coach.plan": "CoreCoach -> CorePlan.run, default branch: the plan proposals",
    "goals.editor": "CoreGoalEditor.run, default branch: the draft handed in",
    "goals.editor.load": "CoreGoalEditor.run, default branch: the stored goal named by `id`, or a blank draft",
    "goals.onboarding": "CoreGoalOnboarding.run, default branch: the onboarding draft",
}


class KotlinParserTest(unittest.TestCase):
    def test_a_literal_call_is_a_name(self):
        census = ops.kotlin_census({"A.kt": 'object A {\n    fun f() = SwiftCore.call("sleep.read", "{}")\n}\n'})
        self.assertEqual({"sleep.read"}, set(census.names))
        self.assertEqual([], census.unresolved)

    def test_a_forwarder_is_followed_to_its_callers(self):
        source = (
            "object CoreFood {\n"
            "    private fun call(op: String, args: JSONObject = JSONObject()): JSONObject? {\n"
            "        val text = SwiftCore.call(op, args.toString()) ?: return null\n"
            "        return JSONObject(text)\n"
            "    }\n"
            '    fun day() = call("food.day")\n'
            '    fun add() = call(\n        "food.add", JSONObject())\n'
            "}\n"
        )
        census = ops.kotlin_census({"CoreFood.kt": source})
        self.assertEqual({"food.day", "food.add"}, set(census.names))
        self.assertEqual([], census.unresolved)

    def test_a_public_forwarder_is_followed_into_other_files(self):
        math = ("object CoreMath {\n"
                "    fun call(op: String, args: JSONObject): JSONObject? {\n"
                "        val text = SwiftCore.call(op, args.toString()) ?: return null\n"
                "        return JSONObject(text)\n    }\n}\n")
        user = 'object Screen {\n    fun x() = CoreMath.call("math.zone", JSONObject())\n}\n'
        census = ops.kotlin_census({"CoreMath.kt": math, "Screen.kt": user})
        self.assertEqual({"math.zone"}, set(census.names))

    def test_a_chain_of_forwarders_and_a_named_argument(self):
        source = (
            "object CoreDeviceData {\n"
            "    private fun read(op: String, args: JSONObject): JSONObject? {\n"
            "        val answer = SwiftCore.call(op, args.toString()) ?: return null\n"
            "        return JSONObject(answer)\n    }\n"
            "    private fun ask(args: JSONObject, op: String) = read(op, args)\n"
            '    fun one() = ask(JSONObject(), "device.one")\n'
            '    fun two() = ask(op = "device.two", args = JSONObject())\n'
            "}\n"
        )
        census = ops.kotlin_census({"CoreDeviceData.kt": source})
        self.assertEqual({"device.one", "device.two"}, set(census.names))

    def test_a_template_yields_the_fixed_branch_and_each_literal_suffix(self):
        source = (
            "object CoreCoachDrafts {\n"
            "    fun call(op: String? = null, args: JSONObject = JSONObject()): Output? {\n"
            '        val raw = SwiftCore.call(if (op == null) "coach.drafts" else "coach.drafts.$op", args.toString())\n'
            "        return null\n    }\n"
            '    fun open() = call()\n'
            '    fun save() = call("save")\n'
            "}\n"
        )
        census = ops.kotlin_census({"CoreCoachDrafts.kt": source})
        self.assertEqual({"coach.drafts", "coach.drafts.save"}, set(census.names))
        self.assertEqual([], census.unresolved)

    def test_a_local_val_is_read_through(self):
        source = (
            "object CoreGoalEditor {\n"
            "    fun call(draft: Draft?, op: String? = null): State? {\n"
            "        val name = when {\n"
            '            op != null -> "goals.editor.$op"\n'
            '            draft == null -> "goals.editor.load"\n'
            '            else -> "goals.editor"\n'
            "        }\n"
            "        val raw = SwiftCore.call(name, args.toString()) ?: return null\n"
            "        return null\n    }\n"
            '    fun pick(d: Draft) = call(d, op = "pick")\n'
            "}\n"
        )
        census = ops.kotlin_census({"CoreGoalEditor.kt": source})
        self.assertEqual({"goals.editor.load", "goals.editor", "goals.editor.pick"}, set(census.names))

    def test_a_name_from_a_constant_is_listed_not_skipped(self):
        source = ('object A {\n    const val OP = "sleep.read"\n'
                  "    fun f() = SwiftCore.call(OP, \"{}\")\n}\n")
        census = ops.kotlin_census({"A.kt": source})
        self.assertEqual([], list(census.names))
        self.assertEqual(["A.kt:f"], [site.key for site in census.unresolved])

    def test_a_variable_handed_to_a_forwarder_is_listed_not_skipped(self):
        source = (
            "object A {\n"
            "    private fun call(op: String) = SwiftCore.call(op, \"{}\")\n"
            "    fun f(kind: Kind) = call(kind.opName)\n"
            "}\n"
        )
        census = ops.kotlin_census({"A.kt": source})
        self.assertEqual(["A.kt:f"], [site.key for site in census.unresolved])

    def test_a_function_reference_parameter_is_a_call_site(self):
        source = (
            "object HealthExportLedger {\n"
            "    fun plan(entries: List<Entry>, call: (String, String) -> String? = SwiftCore::call): List<V>? {\n"
            '        val raw = call("health.planExports", "{}") ?: return null\n'
            "        return null\n    }\n"
            "}\n"
        )
        census = ops.kotlin_census({"HealthExportLedger.kt": source})
        self.assertEqual({"health.planExports"}, set(census.names))

    def test_a_function_reference_held_anywhere_else_is_listed(self):
        source = "object A {\n    val sender = SwiftCore::call\n}\n"
        census = ops.kotlin_census({"A.kt": source})
        self.assertEqual(["A.kt:<top level>"], [site.key for site in census.unresolved])

    def test_comments_do_not_count(self):
        source = ('object A {\n    // SwiftCore.call("ghost.op", "{}")\n'
                  '    /** call `SwiftCore.call("ghost.two", …)` */\n    fun f() = 1\n}\n')
        census = ops.kotlin_census({"A.kt": source})
        self.assertEqual([], list(census.names))
        self.assertEqual([], census.unresolved)


class SwiftParserTest(unittest.TestCase):
    def test_case_patterns_and_comparisons(self):
        source = (
            "enum CoreX {\n"
            "    static func run(_ op: String) -> String? {\n"
            '        if op == "x.single" { return nil }\n'
            "        switch op {\n"
            '        case "x.one", "x.two":\n            return nil\n'
            '        case "x.three",\n             "x.four": return nil\n'
            '        // case "x.comment":\n'
            '        case "x.\\(op)": return nil\n'
            "        default: return nil\n        }\n"
            "        switch (op, id) {\n"
            '        case ("x.tuple", let id?): break\n'
            "        default: break\n        }\n"
            "    }\n}\n"
        )
        self.assertEqual({"x.single", "x.one", "x.two", "x.three", "x.four", "x.tuple"},
                         ops.core_cases({"CoreX.swift": source}))


class GuardTest(unittest.TestCase):
    def test_a_name_the_core_does_not_know_is_reported_with_its_site(self):
        kotlin = {"A.kt": 'object A {\n    fun f() = SwiftCore.call("ghost.op", "{}")\n}\n'}
        swift = {"CoreCall.swift": 'switch op {\ncase "real.op": break\ndefault: break\n}\n'}
        problems = ops.check(kotlin, swift, dynamic_sites={}, prefix_handled={})
        self.assertEqual(1, len(problems))
        self.assertIn("ghost.op", problems[0])
        self.assertIn("A.kt:2", problems[0])

    def test_an_unlisted_dynamic_site_and_a_stale_entry_both_fail(self):
        kotlin = {"A.kt": 'object A {\n    fun f() = SwiftCore.call(OP, "{}")\n}\n'}
        problems = ops.check(kotlin, {}, dynamic_sites={"B.kt:g": "gone"}, prefix_handled={})
        self.assertTrue(any("A.kt:f" in p for p in problems), problems)
        self.assertTrue(any("B.kt:g" in p for p in problems), problems)


class RepositoryTest(unittest.TestCase):
    def test_every_kotlin_name_has_a_core_case(self):
        kotlin, swift = ops.repository_sources()
        problems = ops.check(kotlin, swift, dynamic_sites=DYNAMIC_SITES, prefix_handled=PREFIX_HANDLED)
        self.assertEqual([], problems, "\n" + "\n".join(problems))

    def test_dynamic_site_names_are_sent_and_answered(self):
        kotlin, swift = ops.repository_sources()
        known = ops.core_cases(swift)
        self.assertEqual(set(DYNAMIC_SITES), set(DYNAMIC_SITE_NAMES), "every dynamic site lists its names")
        for site, names in DYNAMIC_SITE_NAMES.items():
            source = kotlin[site.split(":")[0]]
            for name in sorted(names):
                self.assertTrue(f'"{name}"' in source, f"{site} no longer sends {name}")
                self.assertIn(name, known, f"{site} sends {name}, which no core case answers")

    def test_reverse_direction_is_information_only(self):
        kotlin, swift = ops.repository_sources()
        unused = ops.unused_cases(kotlin, swift)
        print(f"\n[core_op_names] {len(unused)} core cases no Kotlin site names "
              f"(information only; run `python3 Tools/core_op_names.py` for the list)")


if __name__ == "__main__":
    unittest.main()
