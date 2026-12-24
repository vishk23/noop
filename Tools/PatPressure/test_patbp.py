"""Synthetic-only validation. Never load a user's captures in automated tests."""
import random
import unittest

import patbp
from patbp import (DAY_S, analyze, bland_altman, binned_mae, drift, estimate, feature,
                   fit_model, leave_one_session_out, ols, pair_readings, pearson, verdict,
                   within_session_r)
from reference_to_pat import pat_from_reference

# A fixed calibration shared with the Swift oracle (swift/main.swift). If this changes, regenerate
# the Swift expected literals with the command documented at the top of main.swift.
CAL_PAT = [300.0, 260.0, 230.0, 200.0, 185.0]
CAL_SBP = [110.0, 120.0, 130.0, 140.0, 148.0]
CAL_T = 1_700_000_000

T0 = 1_700_000_000


def make(model, sessions, per_session=5, pat_lo=180.0, pat_hi=300.0, shift=0.0, days=None):
    """Build (pat_rows, cuff_rows) in load_* output shape.

    Session ``s`` covers PAT ``[pat_lo + s*shift, pat_hi + s*shift]`` and sits on UTC day
    ``days[s]`` (default ``s``), so the default grouping yields one fold per session. A non-zero
    ``shift`` makes every fold different, which identical copies of one session cannot.
    ``model(pat_ms, s, i) -> (sbp, dbp)``.
    """
    days = days if days is not None else list(range(sessions))
    pat_rows, cuff_rows = [], []
    for s in range(sessions):
        base = T0 + days[s] * DAY_S
        lo, hi = pat_lo + s * shift, pat_hi + s * shift
        for i in range(per_session):
            pat = lo + (hi - lo) * i / (per_session - 1)
            t = base + i * 60
            sbp, dbp = model(pat, s, i)
            pat_rows.append({"t": t, "pat_ms": pat, "session": ""})
            cuff_rows.append({"t": t, "systolic": sbp, "diastolic": dbp, "session": ""})
    return pat_rows, cuff_rows


def truth(pat):
    return 50.0 + 18.0 * (1000.0 / pat)


def tracking_model(pat, s, i):
    # Real physiological link plus a tiny deterministic wobble, no RNG.
    sbp = truth(pat) + ((i % 3) - 1) * 0.3
    return sbp, 0.6 * sbp


def independent_model(pat, s, i):
    # BP depends only on the session, never on PAT; PAT spans the full range every session.
    sbp = 110.0 + s * 8.0 + (i % 2) * 1.0
    return sbp, 0.6 * sbp


def narrow_model(pat, s, i):
    # BP barely moves: span of 2 mmHg across everything.
    sbp = 120.0 + (i % 2) * 2.0
    return sbp, 0.6 * sbp


def ref_run(lag, matched, sens=0.95, prec=0.95, ecg_status="ok", ecg_sens=1.0):
    """One run of a reference.py report, reduced to the fields reference_to_pat reads."""
    return {"ecg_filter_sensitivity_check": {"status": ecg_status, "sensitivity": ecg_sens},
            "slots": {"A": {"50": {"foot": {"status": "ok", "lag_median_ms": lag,
                                            "matched": matched, "sensitivity": sens,
                                            "precision": prec}}}}}


class StatTests(unittest.TestCase):
    def test_ols_recovers_known_coefficients(self):
        xs = [1.0, 2.0, 3.0, 4.0]
        ys = [3.0 + 2.0 * x for x in xs]
        a, b, rmse, r = ols(xs, ys)
        self.assertAlmostEqual(a, 3.0, places=9)
        self.assertAlmostEqual(b, 2.0, places=9)
        self.assertAlmostEqual(rmse, 0.0, places=9)
        self.assertAlmostEqual(r, 1.0, places=9)

    def test_ols_refuses_constant_feature(self):
        with self.assertRaises(ValueError):
            ols([5.0, 5.0, 5.0], [1.0, 2.0, 3.0])

    def test_pearson_is_none_without_variance(self):
        self.assertIsNone(pearson([1.0, 1.0, 1.0], [1.0, 2.0, 3.0]))
        self.assertIsNone(pearson([1.0], [2.0]))
        self.assertAlmostEqual(pearson([1.0, 2.0, 3.0], [3.0, 2.0, 1.0]), -1.0, places=9)

    def test_feature_modes_and_positive_guard(self):
        self.assertAlmostEqual(feature(200.0, "inv"), 5.0, places=9)
        self.assertAlmostEqual(feature(200.0, "linear"), 200.0, places=9)
        with self.assertRaises(ValueError):
            feature(0.0, "inv")
        with self.assertRaises(ValueError):
            feature(200.0, "nonsense")

    def test_bland_altman_bias_near_zero_on_symmetric(self):
        ba = bland_altman([120.0, 130.0, 140.0, 150.0], [122.0, 128.0, 142.0, 148.0])
        self.assertAlmostEqual(ba["bias_mmhg"], 0.0, places=9)
        self.assertGreater(ba["loa_high_mmhg"], 0.0)
        self.assertLess(ba["loa_low_mmhg"], 0.0)

    def test_binned_mae_covers_multiple_bins(self):
        bins = binned_mae([112.0, 118.0, 131.0, 149.0], [113.0, 117.0, 133.0, 146.0], width=10.0)
        self.assertGreaterEqual(len(bins), 3)
        self.assertEqual(sum(b["n"] for b in bins), 4)


class PairingTests(unittest.TestCase):
    def test_pairing_matches_nearest_within_window(self):
        pat = [{"t": 1000, "pat_ms": 200.0, "session": ""},
               {"t": 1005, "pat_ms": 210.0, "session": ""}]
        cuff = [{"t": 1004, "systolic": 120.0, "diastolic": 80.0, "session": ""},  # nearest 1005
                {"t": 5000, "systolic": 130.0, "diastolic": 85.0, "session": ""}]  # no PAT in window
        pairs = pair_readings(pat, cuff, max_dt=120.0)
        self.assertEqual(len(pairs), 1)
        self.assertEqual(pairs[0].pat_ms, 210.0)
        self.assertEqual(pairs[0].t, 1004)

    def test_insufficient_pairs_reported(self):
        pat, cuff = make(tracking_model, sessions=1, per_session=3)
        report = analyze(pat, cuff, "inv", "systolic", max_dt=120.0)
        self.assertEqual(report["status"], "insufficient_pairs")
        self.assertEqual(report["verdict"], "inconclusive")


class ValidationTests(unittest.TestCase):
    def test_tracks_when_bp_depends_on_pat(self):
        pat, cuff = make(tracking_model, sessions=5, pat_lo=180.0, pat_hi=260.0, shift=10.0)
        report = analyze(pat, cuff, "inv", "systolic", max_dt=120.0)
        v = report["validation"]
        self.assertEqual(v["status"], "ok")
        self.assertGreater(v["tracking_r"], 0.95)
        self.assertTrue(0.9 <= v["calibration_slope"] <= 1.1)
        self.assertLess(v["mae_mmhg"], 3.0)
        self.assertLess(report["permutation_test"]["p_value"], 0.05)
        self.assertGreater(report["within_session_r"], 0.95)
        self.assertEqual(report["verdict"], "tracks_on_this_user_experimental_only")

    def test_does_not_track_when_bp_independent_of_pat(self):
        pat, cuff = make(independent_model, sessions=5)
        report = analyze(pat, cuff, "inv", "systolic", max_dt=120.0)
        v = report["validation"]
        self.assertEqual(v["status"], "ok")
        self.assertTrue(report["range_guard"]["adequate"])  # BP span is wide...
        self.assertTrue(v["tracking_r"] is None or v["tracking_r"] < 0.5)  # ...PAT does not explain it
        self.assertEqual(report["verdict"], "does_not_track")

    def test_range_guard_flags_narrow_span(self):
        pat, cuff = make(narrow_model, sessions=3)
        report = analyze(pat, cuff, "inv", "systolic", max_dt=120.0)
        self.assertFalse(report["range_guard"]["adequate"])
        self.assertEqual(report["verdict"], "range_too_narrow_recapture")

    def test_leave_one_session_out_folds_equal_sessions(self):
        pat, cuff = make(tracking_model, sessions=4, shift=10.0)
        v = leave_one_session_out(pair_readings(pat, cuff, 120.0), "inv", "systolic")
        self.assertEqual(v["sessions"], 4)
        self.assertEqual(len([f for f in v["folds"] if "n_test" in f]), 4)

    def test_insufficient_sessions_reported(self):
        pat, cuff = make(tracking_model, sessions=1, per_session=6)
        v = leave_one_session_out(pair_readings(pat, cuff, 120.0), "inv", "systolic")
        self.assertEqual(v["status"], "insufficient_sessions")

    def test_loso_fold_never_trains_on_held_out_session(self):
        # Session 0 is shifted 25 mmHg; any leak of a held-out session into its own fit would move
        # that fold's coefficients away from a fit on the other sessions alone.
        def model(pat, s, i):
            sbp = truth(pat) + (25.0 if s == 0 else 0.0) + ((i % 3) - 1) * 0.3
            return sbp, 0.6 * sbp
        pat, cuff = make(model, sessions=4, shift=10.0)
        pairs = pair_readings(pat, cuff, 120.0)
        v = leave_one_session_out(pairs, "inv", "systolic")
        for fold in v["folds"]:
            others = [p for p in pairs if p.session != fold["session"]]
            a, b, _, _ = ols([feature(p.pat_ms, "inv") for p in others],
                             [p.systolic for p in others])
            self.assertAlmostEqual(fold["fit_a"], a, places=9)
            self.assertAlmostEqual(fold["fit_b"], b, places=9)
            self.assertEqual(fold["n_train"], len(others))

    def test_calibration_slope_near_one_for_unbiased_noisy_estimator(self):
        # An unbiased estimator with realistic noise: predicted-on-observed would read ~r^2 and look
        # "attenuated"; observed-on-predicted (what the report uses) stays near 1.
        # Noise is large enough (10 mmHg) that r^2 sits near 0.5, so the band below separates the two
        # quantities: across 20 seeds the correct slope stayed in 0.95..1.00, the old one in 0.37..0.61.
        rng = random.Random(11)
        pat, cuff = [], []
        for s in range(8):
            for i in range(15):
                p = rng.uniform(180.0, 300.0)
                t = T0 + s * DAY_S + i * 60
                sbp = truth(p) + rng.gauss(0.0, 10.0)
                pat.append({"t": t, "pat_ms": p, "session": ""})
                cuff.append({"t": t, "systolic": sbp, "diastolic": 0.6 * sbp, "session": ""})
        v = analyze(pat, cuff, "inv", "systolic", max_dt=120.0, n_perm=50)["validation"]
        self.assertLess(v["tracking_r"], 0.9)
        self.assertTrue(0.8 <= v["calibration_slope"] <= 1.2, v["calibration_slope"])

    def test_verdict_inconclusive_when_a_control_did_not_run(self):
        ok_validation = {"status": "ok", "tracking_r": 0.95, "calibration_slope": 1.0,
                         "mae_mmhg": 2.0}
        self.assertEqual(verdict({"validation": ok_validation,
                                  "permutation_test": {"status": "not_run"},
                                  "range_guard": {"adequate": True}}), "inconclusive")
        self.assertEqual(verdict({"validation": {"status": "insufficient_sessions"},
                                  "permutation_test": {"status": "ok", "p_value": 0.001},
                                  "range_guard": {"adequate": True}}), "inconclusive")


class DriftTests(unittest.TestCase):
    def test_drift_reports_days_since_calibration(self):
        pat, cuff = make(tracking_model, sessions=4, shift=10.0, days=[0, 1, 3, 7])
        d = drift(pair_readings(pat, cuff, 120.0), "inv", "systolic")
        self.assertEqual(d["status"], "ok")
        self.assertEqual([r["days_since_calibration"] for r in d["anchored"]], [1.0, 3.0, 7.0])
        self.assertEqual([r["days_since_calibration"] for r in d["expanding"]], [1.0, 2.0, 4.0])

    def test_drift_exposes_a_shift_after_calibration(self):
        # Everything after the calibration day reads 10 mmHg higher at the same PAT.
        def model(pat, s, i):
            sbp = truth(pat) + (10.0 if s >= 1 else 0.0)
            return sbp, 0.6 * sbp
        pat, cuff = make(model, sessions=4, days=[0, 2, 4, 6])
        d = drift(pair_readings(pat, cuff, 120.0), "inv", "systolic")
        for row in d["anchored"]:
            self.assertAlmostEqual(row["bias_mmhg"], -10.0, places=6)

    def test_within_session_r_ignores_between_session_offsets(self):
        offsets = [0.0, 25.0, -20.0, 15.0]

        def model(pat, s, i):
            sbp = truth(pat) + offsets[s]
            return sbp, 0.6 * sbp
        pat, cuff = make(model, sessions=4)
        r = within_session_r(pair_readings(pat, cuff, 120.0), "inv", "systolic")
        self.assertGreater(r, 0.999)


class ModelTests(unittest.TestCase):
    def test_fit_model_summarizes_calibration(self):
        m = fit_model(CAL_PAT, CAL_SBP, CAL_T)
        self.assertEqual(m.n, 5)
        self.assertEqual(m.pat_min, 185.0)
        self.assertEqual(m.pat_max, 300.0)
        self.assertAlmostEqual(m.bp_span, 38.0, places=9)
        # Recovers the physiological sign: higher 1000/PAT (faster wave) -> higher systolic.
        self.assertGreater(m.b, 0.0)

    def test_estimate_matches_closed_form_and_confidence(self):
        m = fit_model(CAL_PAT, CAL_SBP, CAL_T)
        r = estimate(m, 240.0, CAL_T + 3600)
        self.assertEqual(r["status"], "ok")
        x = 1000.0 / 240.0
        self.assertEqual(r["systolic"], int(patbp._round_half_up(m.a + m.b * x)))
        self.assertGreaterEqual(r["confidence"], 0.0)
        self.assertLessEqual(r["confidence"], 1.0)

    def test_estimate_refuses_small_narrow_stale_or_extrapolated(self):
        m = fit_model(CAL_PAT, CAL_SBP, CAL_T)
        self.assertEqual(estimate(m, 400.0, CAL_T + 3600)["reason"],
                         "pat_out_of_calibrated_range")
        self.assertEqual(estimate(m, 240.0, CAL_T + 8 * DAY_S)["reason"], "calibration_stale")
        few = fit_model(CAL_PAT[:3], CAL_SBP[:3], CAL_T)
        self.assertEqual(estimate(few, 240.0, CAL_T + 3600)["reason"],
                         "too_few_calibration_pairs")
        flat = fit_model(CAL_PAT, [120.0, 121.0, 120.0, 122.0, 121.0], CAL_T)
        self.assertEqual(estimate(flat, 240.0, CAL_T + 3600)["reason"],
                         "calibration_range_too_narrow")


class ReferenceTests(unittest.TestCase):
    def test_combines_passing_runs_weighted_by_matched_beats(self):
        report = {"runs": [ref_run(200.0, 40), ref_run(212.0, 20), ref_run(260.0, 50, sens=0.5)]}
        result = pat_from_reference(report)
        self.assertEqual(result["status"], "ok")
        self.assertAlmostEqual(result["pat_ms"], (200.0 * 40 + 212.0 * 20) / 60, places=9)
        self.assertEqual(result["n_beats"], 60)
        self.assertEqual(result["runs_used"], 2)
        self.assertEqual([r["reason"] for r in result["runs_rejected"]],
                         ["optical detection quality below gate"])

    def test_refuses_when_no_run_passes_quality_gates(self):
        report = {"runs": [ref_run(200.0, 40, ecg_status="insufficient_beats"),
                           ref_run(205.0, 5),
                           {"ecg_filter_sensitivity_check": {"status": "ok", "sensitivity": 1.0},
                            "slots": {}}]}
        result = pat_from_reference(report)
        self.assertEqual(result["status"], "refused")
        self.assertEqual(len(result["runs_rejected"]), 3)


if __name__ == "__main__":
    unittest.main()
