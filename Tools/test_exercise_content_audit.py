"""Tests for the exercise content audit (Training Studio round-2 plan A.8)."""
import unittest

import exercise_content_audit as audit


class ExerciseContentAuditTests(unittest.TestCase):
    def test_counts_titles_and_text(self):
        entries = [
            {"id": "a", "title": "Very Long Exercise Name That Will Not Fit The Board", "equipmentIds": ["bodyweight"],
             "instructions": ["Hold the barbell.", "Retract the scapula.", "Repeat for the desired number of repetitions."]},
            {"id": "b", "title": "Push-up (Male)", "equipmentIds": ["bodyweight"], "mediaId": "m",
             "instructions": ["Down.", "Up."]},
            {"id": "c", "title": "push-up (male)", "equipmentIds": ["barbell"], "mediaId": "m",
             "instructions": ["Lift the barbell.", "Lower it.", "Again."]},
        ]
        c = audit.counts(entries, {"exercise.b.title"})
        self.assertEqual(c["title_over_40"], 1)
        self.assertEqual(c["title_gendered"], 2)
        self.assertEqual(c["title_duplicates"], 1)
        self.assertEqual(c["title_translated"], 1)
        self.assertEqual(c["boilerplate_step"], 1)
        self.assertEqual(c["jargon"], 1)
        self.assertEqual(c["equipment_named_not_listed"], 1)
        self.assertEqual(c["steps_outside_3_to_8"], 1)
        self.assertEqual(c["no_media"], 1)

    def test_a_count_may_fall_but_never_rise(self):
        base = {"all": {"title_over_30": 10, "title_translated": 5}}
        self.assertEqual(audit.regressions({"all": {"title_over_30": 9, "title_translated": 6}}, base), [])
        self.assertEqual(len(audit.regressions({"all": {"title_over_30": 11, "title_translated": 4}}, base)), 2)

    def test_the_reachable_set_is_translated_and_no_worse_than_the_baseline(self):
        now = audit.report()
        self.assertEqual(now["reachable"]["title_translated"], now["reachable"]["titles"],
                         "every name the planner reaches has a translation")
        import json
        base = json.loads(audit.BASELINE.read_text(encoding="utf-8"))
        self.assertEqual(audit.regressions(now, base), [])


if __name__ == "__main__":
    unittest.main()
