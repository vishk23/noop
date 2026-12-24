# PAT → blood-pressure feasibility (offline, pure standard library)

Research instrumentation, not an app detector, a medical measurement or a diagnostic classifier.
**Analysis migration required: no** — no production formula, stored value or source selection changes.

This tool answers one question before anyone writes app code: **does pulse arrival time (PAT) track
*your* blood pressure**, measured against a cuff you own? It does not compute PAT from raw frames.
`Tools/EcgPpgReference/reference.py` already emits, per contiguous segment, the median
ECG-R-peak → optical-pulse offset as `slots.<A|B>.<50|25>.<fiducial>.lag_median_ms`; this tool
validates those values against cuff readings.

Three limits apply to every number it produces:

- **PAT is arrival, not transit.** It folds in the pre-ejection period, which one wrist sensor cannot
  separate from vascular timing.
- **The offset includes an uncalibrated inter-stream term.** reference.py documents that the
  within-record sampling phase of R16 (ECG) and R20 (optical) is not independently calibrated. A
  constant term disappears into the calibration intercept; one that changes between captures is
  noise. Check `within_session_r` and the drift table before believing between-day results.
- **Resolution is coarse.** The optical stream is 50 Hz (20 ms per sample); the tangent-foot timing
  is interpolated, and BP-related PAT changes are small next to that. Use windows with many matched
  beats; a median over a handful of beats is not a measurement.

## Run locally

Python 3.12+, standard library only (no numpy/scipy):

```sh
python3 Tools/PatPressure/run_tests.py     # gated synthetic suite, 24 tests
```

### 1. One reference.py run per measurement window

reference.py's JSON has **no timestamp per run**, so run it once per window, with `--start`/`--end`
(strap Unix seconds) bracketing that window, then convert the result. The converter keeps only runs
whose detection passed quality gates (optical sensitivity and precision ≥ 0.8, ≥ 20 matched beats,
ECG beats stable across reference.py's two filter settings) and refuses a window where none passed:

```sh
python3 Tools/EcgPpgReference/reference.py archive.jsonl --start S --end E > /outside/w1.json
python3 Tools/PatPressure/reference_to_pat.py /outside/w1.json --t-unix C --header > /outside/pat.csv
python3 Tools/PatPressure/reference_to_pat.py /outside/w2.json --t-unix C2 >> /outside/pat.csv
```

`C` is the window's centre time. Keep `--slot`, `--rate` and `--fiducial` identical across one
analysis; to compare fiducials, build one `pat.csv` per fiducial and analyse each.

The R16/R20 frames come from the reject archive, which has a 5 MiB soft cap and evicts old records
(see `docs/fork/research/ecg-ppg-reference.md`). Until the durable reference store described there
exists, run reference.py right after each session, before the frames are evicted.

### 2. Analyse against the cuff

```sh
python3 Tools/PatPressure/patbp.py /outside/pat.csv /outside/cuff.csv --target systolic > /outside/report.json
```

| file | columns |
|---|---|
| `pat.csv`  | `t_unix, pat_ms` ( `, session, n_beats` optional ) |
| `cuff.csv` | `t_unix, systolic, diastolic` ( `, session` optional ) |

`session` groups one sitting; the default is the UTC calendar day, which can split a late-evening
local session, so pass it explicitly when that matters.

**Privacy:** real captures, CSVs and reports are private health data. Keep them **outside git**. This
directory ships no fixtures; the tests build synthetic data only.

## What the report tells you

- **`validation`**, leave-one-session-out (never a within-session random split; segments in one
  sitting are autocorrelated and would flatter the error):
  - `tracking_r`: correlation of held-out predictions with the cuff. This is the "does it track"
    number.
  - `calibration_slope`: cuff regressed on prediction; near 1 when predictions are neither too
    extreme nor too timid. Prediction regressed on cuff is deliberately not reported: for
    least-squares predictions it equals r², so an honest estimator with 8 mmHg of noise reads ~0.6.
  - `mae_mmhg`, `rmse_mmhg`, `binned_mae` across BP bins (an estimator that only works near the
    calibration point cannot hide in one number), and `bland_altman` (bias, limits, proportional bias).
- **`permutation_test`**: the BP values are shuffled 500 times and the full pipeline rerun;
  `p_value` says how often chance alone reached the observed correlation. (A single shuffle is not a
  control: at 12 pairs it crossed a fixed threshold by luck for 17% of seeds.)
- **`within_session_r`**: PAT against BP after removing each session's mean. Shows whether PAT
  follows BP when BP moves inside one sitting, immune to whole-session confounds (arm height,
  temperature, strap fit, a changing inter-stream offset).
- **`drift`**: calibrated on the first session (`anchored`) and on all earlier sessions
  (`expanding`, nothing from the future), each later session predicted, with `days_since_calibration`,
  MAE and bias. This is the evidence any staleness limit must come from.
- **`range_guard`**: warns when the cuff BP barely moved; no error number from a stable range means
  anything (the #194 trap).
- **`verdict`**, deliberately conservative: `inconclusive` whenever validation or the permutation test
  did not complete (a control that did not run is not a pass), then `range_too_narrow_recapture`,
  `does_not_track` (r < 0.5 or p ≥ 0.05), `tracks_but_poorly_calibrated`, or
  `tracks_on_this_user_experimental_only` (calibration slope 0.7–1.3, MAE ≤ 8 mmHg). These thresholds
  are project heuristics, **not** ISO 81060-2 or any clinical validation.

## The estimation model

`patbp.py` also exposes the single-shot calibration model (`fit_model` / `estimate`): a per-user
affine fit `systolic = a + b·(1000/PAT)` that **refuses rather than fabricates** when the calibration
is too small, too flat, stale, or the live PAT is outside the calibrated range. Its `confidence` is a
heuristic quality index, **not a probability and not an error bound**; never display it as one. The
7-day staleness default is a placeholder until a drift table from real captures supports a window.

## Swift twin

`swift/PatPressureModel.swift` is the pure, Foundation-only twin of the estimation model, compiled
**standalone** (not part of any shipped app or package target):

```sh
Tools/PatPressure/swift/build.sh        # swiftc -O … && ./patbp_oracle  (needs a Swift toolchain)
```

The oracle literals in `main.swift` were generated from `patbp.py` and re-derived independently. The
Swift side is **unverified until a toolchain has compiled and run it**; no CI job does that yet, and
none runs `run_tests.py` either (the active jobs discover only top-level `Tools/test_*.py`,
`Tools/linux-capture` and `Tools/EcgPpgReference`).

## Not in scope here

The signal processing that extracts PAT from raw frames stays in `Tools/EcgPpgReference/` until
hardware validation; porting it to Swift is a later, validation-gated step. See
[`docs/fork/research/pat-bp-feasibility.md`](../../docs/fork/research/pat-bp-feasibility.md) for the
capture protocol, the architecture, and the scope boundary.
