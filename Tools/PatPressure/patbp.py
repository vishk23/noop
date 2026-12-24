"""Offline PAT -> blood-pressure feasibility and validation (pure standard library).

Research instrumentation. NOT a medical measurement, a shipped estimator or a diagnostic
classifier. Turns per-segment pulse-arrival-time (PAT) values plus reference cuff readings into an
honest answer on whether PAT tracks YOUR blood pressure, before anyone writes app code.

Where the PAT values come from
------------------------------
`Tools/EcgPpgReference/reference.py` reports, per contiguous segment, the median ECG-R-peak ->
optical-pulse offset as ``slots.<A|B>.<50|25>.<fiducial>.lag_median_ms``. Its JSON carries no
timestamp per run, so run it once per measurement window (``--start``/``--end`` bracketing that
window) and convert each result with ``reference_to_pat.py``, which applies quality gates and
attaches the window's timestamp.

That offset is pulse ARRIVAL time plus whatever offset separates the R16 and R20 sampling clocks:
reference.py documents that the within-record electrical sampling phase of the two streams is not
independently calibrated. A constant offset is absorbed by the calibration intercept; an offset
that changes between captures is noise this tool cannot remove. PAT also folds in the pre-ejection
period, which a single wrist sensor cannot separate.

What the report measures (the #194 rule, made mechanical)
---------------------------------------------------------
* Leave-one-session-out: fit on every other session, predict the held-out one. Beats and segments
  inside one sitting are autocorrelated, so a within-session random split would flatter the error.
* Discrimination (``tracking_r``) and calibration (``calibration_slope``: observed regressed on
  predicted, ~1 when predictions are neither too extreme nor too timid). Predicted regressed on
  observed is deliberately NOT reported: for least-squares predictions it equals r^2, so any honest
  noisy estimator reads as "attenuated".
* A permutation test: shuffle the PAT<->BP correspondence many times and ask how often chance alone
  reaches the observed held-out correlation. One shuffle is not a control: at a dozen pairs a single
  permutation crosses a fixed threshold by luck about one time in six.
* ``within_session_r``: PAT against BP after removing each session's mean, i.e. whether PAT follows
  BP when BP moves inside a sitting. Immune to session-level confounds (arm height, temperature,
  strap fit) that can make between-day "tracking" look real.
* A range guard: a reference BP that barely moved validates nothing.
* Drift: calibrate on the first session, and on all earlier sessions, then predict each later
  session and report the error against the days elapsed. This is the known weak point of cuffless
  PAT estimation and the evidence any staleness limit has to come from.

The verdict thresholds are project heuristics for "worth pursuing as Experimental instrumentation".
They are NOT ISO 81060-2 (or any) clinical validation, which needs a defined multi-subject protocol.

Inputs (CSV, header row required)
---------------------------------
pat.csv  : t_unix, pat_ms [, session, n_beats, ...]
cuff.csv : t_unix, systolic, diastolic [, session]

``t_unix`` is the Unix second at the centre of the capture window / cuff reading. ``session``
groups one sitting; the default is the UTC calendar day, which can split a late-evening local
session, so pass ``session`` explicitly when that matters.

Privacy: real pat.csv / cuff.csv and any report are private health data. Keep them OUTSIDE git.
This file ships no fixtures; the tests build synthetic data only.
"""
from __future__ import annotations

import argparse
import csv
import datetime as _dt
import json
import math
import random
from dataclasses import dataclass


# --------------------------------------------------------------------------- feature

def feature(pat_ms: float, mode: str) -> float:
    """Map a PAT in milliseconds to the regression feature.

    'inv' (default): 1000/PAT. Blood pressure rises as the wave speeds up (PAT shortens), so the
    inverse is the near-linear physiological feature. 'linear': PAT itself, for comparison.
    """
    if pat_ms <= 0:
        raise ValueError("PAT must be positive")
    if mode == "inv":
        return 1000.0 / pat_ms
    if mode == "linear":
        return pat_ms
    raise ValueError(f"unknown feature mode {mode!r}")


# --------------------------------------------------------------------------- IO

@dataclass(frozen=True)
class Pair:
    t: int
    pat_ms: float
    systolic: float
    diastolic: float
    session: str
    dt: float  # seconds between the cuff reading and its matched PAT segment


def _session_of(row: dict, t: int) -> str:
    s = (row.get("session") or "").strip()
    if s:
        return s
    # Default: the UTC calendar day, so each day is its own held-out fold.
    return _dt.datetime.fromtimestamp(t, _dt.timezone.utc).strftime("%Y-%m-%d")


def load_pat(path: str) -> list[dict]:
    out = []
    with open(path, newline="") as fh:
        for row in csv.DictReader(fh):
            out.append({
                "t": int(float(row["t_unix"])),
                "pat_ms": float(row["pat_ms"]),
                "session": (row.get("session") or "").strip(),
            })
    if not out:
        raise ValueError(f"{path}: no PAT rows")
    return out


def load_cuff(path: str) -> list[dict]:
    out = []
    with open(path, newline="") as fh:
        for row in csv.DictReader(fh):
            out.append({
                "t": int(float(row["t_unix"])),
                "systolic": float(row["systolic"]),
                "diastolic": float(row["diastolic"]),
                "session": (row.get("session") or "").strip(),
            })
    if not out:
        raise ValueError(f"{path}: no cuff rows")
    return out


def pair_readings(pat: list[dict], cuff: list[dict], max_dt: float) -> list[Pair]:
    """Match each cuff reading to the nearest PAT segment within ``max_dt`` seconds.

    A cuff reading with no PAT inside the window is dropped (reported in the summary). Two cuff
    readings bracketing one window legitimately point at the same segment; they then count as two
    pairs inside one session, which never crosses a fold boundary.
    """
    pairs: list[Pair] = []
    for c in cuff:
        best = None
        for p in pat:
            dt = abs(p["t"] - c["t"])
            if dt <= max_dt and (best is None or dt < best[0]):
                best = (dt, p)
        if best is None:
            continue
        dt, p = best
        session = c["session"] or p["session"] or _session_of(c, c["t"])
        pairs.append(Pair(t=c["t"], pat_ms=p["pat_ms"], systolic=c["systolic"],
                          diastolic=c["diastolic"], session=session, dt=float(dt)))
    return pairs


# --------------------------------------------------------------------------- stats (stdlib only)

def ols(xs: list[float], ys: list[float]) -> tuple[float, float, float, float]:
    """Ordinary least squares y = a + b*x. Returns (a, b, rmse, pearson_r).

    Raises on a degenerate (constant-x) design, which is exactly the "BP did not move" case the
    caller must be told about rather than handed a fitted slope for.
    """
    n = len(xs)
    if n < 2:
        raise ValueError("need >= 2 points to fit")
    mx = sum(xs) / n
    my = sum(ys) / n
    sxx = sum((x - mx) ** 2 for x in xs)
    syy = sum((y - my) ** 2 for y in ys)
    sxy = sum((x - mx) * (y - my) for x, y in zip(xs, ys))
    if sxx == 0:
        raise ValueError("feature has zero variance (target never moved?)")
    b = sxy / sxx
    a = my - b * mx
    resid = [y - (a + b * x) for x, y in zip(xs, ys)]
    rmse = math.sqrt(sum(r * r for r in resid) / n)
    r = sxy / math.sqrt(sxx * syy) if syy > 0 else 0.0
    return a, b, rmse, r


def pearson(xs: list[float], ys: list[float]) -> float | None:
    """Pearson correlation, or None when either side has no variance (nothing to correlate)."""
    n = len(xs)
    if n < 2:
        return None
    mx = sum(xs) / n
    my = sum(ys) / n
    sxx = sum((x - mx) ** 2 for x in xs)
    syy = sum((y - my) ** 2 for y in ys)
    if sxx == 0 or syy == 0:
        return None
    return sum((x - mx) * (y - my) for x, y in zip(xs, ys)) / math.sqrt(sxx * syy)


def _mae(true: list[float], pred: list[float]) -> float:
    return sum(abs(t - p) for t, p in zip(true, pred)) / len(true)


def _rmse(true: list[float], pred: list[float]) -> float:
    return math.sqrt(sum((t - p) ** 2 for t, p in zip(true, pred)) / len(true))


def binned_mae(true: list[float], pred: list[float], width: float = 10.0) -> list[dict]:
    """MAE grouped by true-BP bin, so an estimator that only works near the calibration point is
    visible instead of hidden inside one overall number."""
    bins: dict[int, list[tuple[float, float]]] = {}
    for t, p in zip(true, pred):
        key = int(math.floor(t / width))
        bins.setdefault(key, []).append((t, p))
    out = []
    for key in sorted(bins):
        rows = bins[key]
        out.append({
            "bin_mmhg": [key * width, (key + 1) * width],
            "n": len(rows),
            "mae": _mae([t for t, _ in rows], [p for _, p in rows]),
        })
    return out


def bland_altman(true: list[float], pred: list[float]) -> dict:
    diffs = [p - t for t, p in zip(true, pred)]
    means = [(p + t) / 2 for t, p in zip(true, pred)]
    n = len(diffs)
    bias = sum(diffs) / n
    sd = math.sqrt(sum((d - bias) ** 2 for d in diffs) / (n - 1)) if n > 1 else 0.0
    try:
        _, prop, _, _ = ols(means, diffs)  # non-zero => error depends on BP level
    except ValueError:
        prop = None
    return {
        "bias_mmhg": bias,
        "loa_low_mmhg": bias - 1.96 * sd,
        "loa_high_mmhg": bias + 1.96 * sd,
        "sd_mmhg": sd,
        "proportional_bias_slope": prop,
    }


# --------------------------------------------------------------------------- estimation model

DAY_S = 86_400


def _clamp(v: float, lo: float, hi: float) -> float:
    return lo if v < lo else hi if v > hi else v


def _round_half_up(x: float) -> float:
    """Round half away from zero, matching Swift's Double.rounded(); x is non-negative here.

    Python's built-in round() is banker's rounding, which would diverge from the Swift twin on a
    .5 boundary, so the oracle uses this instead.
    """
    return math.floor(x + 0.5)


@dataclass(frozen=True)
class PatModel:
    """A per-user affine PAT -> systolic calibration, plus the summary a refusal decision needs.

    This is the twin reference for Tools/PatPressure/swift/PatPressureModel.swift; keep the formula
    (feature, OLS, confidence, rounding) byte-identical so the Swift oracle test matches.
    """
    a: float
    b: float
    rmse: float
    n: int
    pat_min: float
    pat_max: float
    bp_span: float
    last_calib_unix: int


def fit_model(pat_ms: list[float], systolic: list[float], last_calib_unix: int) -> PatModel:
    xs = [feature(p, "inv") for p in pat_ms]
    a, b, rmse, _ = ols(xs, systolic)
    return PatModel(a=a, b=b, rmse=rmse, n=len(pat_ms),
                    pat_min=min(pat_ms), pat_max=max(pat_ms),
                    bp_span=max(systolic) - min(systolic), last_calib_unix=last_calib_unix)


def estimate(model: PatModel, pat_ms: float, now_unix: int,
             min_pairs: int = 4, min_span: float = 15.0, max_age_s: int = 7 * DAY_S) -> dict:
    """Single-shot systolic estimate with an explicit refusal path.

    Refuses (never fabricates) when the calibration is too small, too flat (the #194 trap), stale,
    or the live PAT falls outside the calibrated range.

    ``confidence`` is a heuristic quality index in [0,1] built from calibration size, BP span,
    in-sample fit residual and distance from the calibrated PAT range. It is NOT a probability and
    NOT an error bound; never display it as one. The 7-day ``max_age_s`` default is a placeholder
    until the drift table of real captures supports a window.
    """
    if model.n < min_pairs:
        return {"status": "refused", "reason": "too_few_calibration_pairs"}
    if model.bp_span < min_span:
        return {"status": "refused", "reason": "calibration_range_too_narrow"}
    if pat_ms < model.pat_min * 0.9 or pat_ms > model.pat_max * 1.1:
        return {"status": "refused", "reason": "pat_out_of_calibrated_range"}
    if now_unix - model.last_calib_unix > max_age_s:
        return {"status": "refused", "reason": "calibration_stale"}
    x = feature(pat_ms, "inv")
    sbp = model.a + model.b * x
    if pat_ms < model.pat_min:
        range_factor = _clamp(1.0 - (model.pat_min - pat_ms) / (model.pat_min * 0.1), 0.0, 1.0)
    elif pat_ms > model.pat_max:
        range_factor = _clamp(1.0 - (pat_ms - model.pat_max) / (model.pat_max * 0.1), 0.0, 1.0)
    else:
        range_factor = 1.0
    span_factor = _clamp(model.bp_span / 40.0, 0.0, 1.0)
    n_factor = _clamp(model.n / 12.0, 0.0, 1.0)
    fit_factor = _clamp(1.0 - model.rmse / 10.0, 0.0, 1.0)
    conf = span_factor * n_factor * range_factor * fit_factor
    return {"status": "ok",
            "systolic": int(_round_half_up(sbp)),
            "confidence": _round_half_up(conf * 1000.0) / 1000.0}


# --------------------------------------------------------------------------- validation

def _target(pair: Pair, which: str) -> float:
    return pair.systolic if which == "systolic" else pair.diastolic


def _with_target(pair: Pair, which: str, value: float) -> Pair:
    return Pair(t=pair.t, pat_ms=pair.pat_ms,
                systolic=value if which == "systolic" else pair.systolic,
                diastolic=value if which == "diastolic" else pair.diastolic,
                session=pair.session, dt=pair.dt)


def _fit_predict(train: list[Pair], test: list[Pair], feature_mode: str, target: str):
    """Fit on ``train`` only and predict ``test``. Raises ValueError on a degenerate fit."""
    xs = [feature(p.pat_ms, feature_mode) for p in train]
    ys = [_target(p, target) for p in train]
    a, b, rmse, _ = ols(xs, ys)
    return a, b, rmse, [a + b * feature(p.pat_ms, feature_mode) for p in test]


def _held_out(pairs: list[Pair], feature_mode: str, target: str):
    """Leave-one-session-out core: (sessions, folds, held_true, held_pred)."""
    sessions = sorted({p.session for p in pairs})
    held_true: list[float] = []
    held_pred: list[float] = []
    folds = []
    for held in sessions:
        train = [p for p in pairs if p.session != held]
        test = [p for p in pairs if p.session == held]
        try:
            a, b, rmse, pred = _fit_predict(train, test, feature_mode, target)
        except ValueError as exc:
            folds.append({"session": held, "status": f"skip: {exc}"})
            continue
        true = [_target(p, target) for p in test]
        held_true.extend(true)
        held_pred.extend(pred)
        folds.append({"session": held, "n_test": len(test), "n_train": len(train),
                      "fit_a": a, "fit_b": b, "train_rmse": rmse, "test_mae": _mae(true, pred)})
    return sessions, folds, held_true, held_pred


def leave_one_session_out(pairs: list[Pair], feature_mode: str, target: str) -> dict:
    """Fit on every session but one, predict the held-out session, repeat, and score the pooled
    held-out predictions. This is the honest number; an in-sample fit is not."""
    sessions, folds, held_true, held_pred = _held_out(pairs, feature_mode, target)
    if len(sessions) < 2:
        return {"status": "insufficient_sessions",
                "sessions": len(sessions),
                "note": "Need >= 2 sessions for leave-one-session-out. Capture on more days."}
    if len(held_true) < 3:
        return {"status": "insufficient_matched", "sessions": len(sessions), "folds": folds}
    try:
        # Observed on predicted: ~1 for well-calibrated predictions, < 1 when they overshoot.
        _, calibration_slope, _, _ = ols(held_pred, held_true)
    except ValueError:
        calibration_slope = None  # constant predictions: the estimate does not move at all
    return {
        "status": "ok",
        "n": len(held_true),
        "sessions": len(sessions),
        "true_range_mmhg": [min(held_true), max(held_true)],
        "tracking_r": pearson(held_pred, held_true),
        "calibration_slope": calibration_slope,
        "mae_mmhg": _mae(held_true, held_pred),
        "rmse_mmhg": _rmse(held_true, held_pred),
        "binned_mae": binned_mae(held_true, held_pred),
        "bland_altman": bland_altman(held_true, held_pred),
        "folds": folds,
    }


def permutation_test(pairs: list[Pair], feature_mode: str, target: str,
                     observed_r: float | None, n_perm: int = 500, seed: int = 0) -> dict:
    """How often does chance alone reach the observed held-out correlation?

    Each permutation shuffles the BP values across all pairs (destroying the PAT<->BP link) and
    reruns the full leave-one-session-out pipeline. Permutations whose pipeline degenerates are
    excluded rather than counted as "chance did not reach", which would bias toward significance.
    """
    if observed_r is None:
        return {"status": "not_run", "reason": "no observed held-out correlation"}
    rng = random.Random(seed)
    values = [_target(p, target) for p in pairs]
    reached = done = 0
    for _ in range(n_perm):
        perm = values[:]
        rng.shuffle(perm)
        shuffled = [_with_target(p, target, v) for p, v in zip(pairs, perm)]
        _, _, t, pr = _held_out(shuffled, feature_mode, target)
        r = pearson(pr, t) if len(t) >= 3 else None
        if r is None:
            continue
        done += 1
        if r >= observed_r:
            reached += 1
    if done == 0:
        return {"status": "not_run", "reason": "every permutation degenerated"}
    return {"status": "ok", "permutations": done, "observed_r": observed_r,
            "p_value": (reached + 1) / (done + 1)}


def within_session_r(pairs: list[Pair], feature_mode: str, target: str) -> float | None:
    """Correlation of PAT feature and BP after subtracting each session's mean from both.

    Answers "does PAT follow BP when BP moves inside one sitting", free of anything that shifts a
    whole session (arm height, temperature, strap fit, an inter-stream timing offset). Sessions
    with fewer than 3 pairs contribute nothing. The sign follows the feature: positive for 'inv'.
    """
    xs: list[float] = []
    ys: list[float] = []
    for s in sorted({p.session for p in pairs}):
        group = [p for p in pairs if p.session == s]
        if len(group) < 3:
            continue
        fx = [feature(p.pat_ms, feature_mode) for p in group]
        ty = [_target(p, target) for p in group]
        mx = sum(fx) / len(fx)
        my = sum(ty) / len(ty)
        xs.extend(x - mx for x in fx)
        ys.extend(y - my for y in ty)
    return pearson(xs, ys) if len(xs) >= 3 else None


def drift(pairs: list[Pair], feature_mode: str, target: str) -> dict:
    """Calibrate on earlier sessions, predict later ones, report error against elapsed days.

    ``anchored``: calibrated once on the first session (the "calibrate once, wear for days" case).
    ``expanding``: calibrated on every earlier session, never on a later one, so no information
    flows backwards in time (leave-one-session-out does train on later sessions).
    """
    first_t: dict[str, int] = {}
    for p in pairs:
        first_t[p.session] = min(first_t.get(p.session, p.t), p.t)
    order = sorted(first_t, key=lambda s: (first_t[s], s))
    if len(order) < 2:
        return {"status": "insufficient_sessions", "sessions": len(order)}
    by_session = {s: [p for p in pairs if p.session == s] for s in order}

    def row(train_sessions: list[str], test_session: str) -> dict:
        train = [p for s in train_sessions for p in by_session[s]]
        test = by_session[test_session]
        try:
            _, _, _, pred = _fit_predict(train, test, feature_mode, target)
        except ValueError as exc:
            return {"session": test_session, "status": f"skip: {exc}"}
        true = [_target(p, target) for p in test]
        last = max(first_t[s] for s in train_sessions)
        return {"session": test_session,
                "days_since_calibration": (first_t[test_session] - last) / DAY_S,
                "n_test": len(test),
                "mae_mmhg": _mae(true, pred),
                "bias_mmhg": sum(pp - tt for tt, pp in zip(true, pred)) / len(true)}

    return {"status": "ok",
            "anchored_on": order[0],
            "anchored": [row([order[0]], s) for s in order[1:]],
            "expanding": [row(order[:k], order[k]) for k in range(1, len(order))]}


def range_guard(pairs: list[Pair], target: str, min_span: float = 15.0) -> dict:
    """The #194 trap: a model that matches once on a stable range is not validated. Warn when the
    reference BP barely moved across the captures, because no error number from that set means
    anything."""
    vals = [_target(p, target) for p in pairs]
    span = (max(vals) - min(vals)) if vals else 0.0
    return {"span_mmhg": span, "min_span_mmhg": min_span,
            "adequate": span >= min_span,
            "note": None if span >= min_span else
            "Reference BP barely moved; move it across a wider range before trusting any error."}


# --------------------------------------------------------------------------- report

def verdict(report: dict) -> str:
    """Deliberately conservative one-line reading of a report.

    A control that did not run is not a pass: anything short of a completed validation AND a
    completed permutation test is ``inconclusive``.
    """
    v = report.get("validation") or {}
    perm = report.get("permutation_test") or {}
    if v.get("status") != "ok" or perm.get("status") != "ok":
        return "inconclusive"
    if not (report.get("range_guard") or {}).get("adequate"):
        return "range_too_narrow_recapture"
    r = v.get("tracking_r")
    if r is None or r < 0.5 or perm["p_value"] >= 0.05:
        return "does_not_track"
    calib = v.get("calibration_slope")
    if calib is not None and 0.7 <= calib <= 1.3 and v["mae_mmhg"] <= 8.0:
        return "tracks_on_this_user_experimental_only"
    return "tracks_but_poorly_calibrated"


def analyze(pat: list[dict], cuff: list[dict], feature_mode: str, target: str,
            max_dt: float, n_perm: int = 500, seed: int = 0) -> dict:
    pairs = pair_readings(pat, cuff, max_dt)
    report: dict = {
        "target": target,
        "feature": feature_mode,
        "max_dt_s": max_dt,
        "cuff_readings": len(cuff),
        "pat_segments": len(pat),
        "matched_pairs": len(pairs),
        "unmatched_cuff": len(cuff) - len(pairs),
    }
    if len(pairs) < 4:
        report["status"] = "insufficient_pairs"
        report["verdict"] = "inconclusive"
        report["note"] = "Need >= 4 matched (PAT, cuff) pairs; aim for >= 40 across several days."
        return report
    report["range_guard"] = range_guard(pairs, target)
    validation = leave_one_session_out(pairs, feature_mode, target)
    report["validation"] = validation
    observed = validation.get("tracking_r") if validation.get("status") == "ok" else None
    report["permutation_test"] = permutation_test(pairs, feature_mode, target, observed,
                                                  n_perm=n_perm, seed=seed)
    report["within_session_r"] = within_session_r(pairs, feature_mode, target)
    report["drift"] = drift(pairs, feature_mode, target)
    report["verdict"] = verdict(report)
    report["disclaimer"] = ("Per-user, non-diagnostic, Experimental. Not a cuff replacement and not "
                            "ISO 81060-2 validation; a single-user result is not clinical evidence.")
    return report


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("pat_csv")
    ap.add_argument("cuff_csv")
    ap.add_argument("--feature", choices=("inv", "linear"), default="inv")
    ap.add_argument("--target", choices=("systolic", "diastolic"), default="systolic")
    ap.add_argument("--max-dt", type=float, default=120.0,
                    help="max seconds between a cuff reading and its PAT segment (default 120)")
    ap.add_argument("--permutations", type=int, default=500)
    ap.add_argument("--seed", type=int, default=0)
    args = ap.parse_args(argv)
    report = analyze(load_pat(args.pat_csv), load_cuff(args.cuff_csv),
                     args.feature, args.target, args.max_dt,
                     n_perm=args.permutations, seed=args.seed)
    print(json.dumps(report, indent=2, allow_nan=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
