"""Turn one Tools/EcgPpgReference/reference.py result into a pat.csv row (pure standard library).

reference.py's JSON carries no timestamp per run, so run it once per measurement window, with
``--start``/``--end`` bracketing that window, and give this script the window's centre time:

    python3 Tools/EcgPpgReference/reference.py archive.jsonl --start S --end E > /outside/w1.json
    python3 Tools/PatPressure/reference_to_pat.py /outside/w1.json --t-unix C --header >> /outside/pat.csv

Only runs whose optical comparison passed the quality gates contribute: the optical detector must
find most ECG beats (sensitivity) without inventing many (precision), with enough matched beats,
and the ECG detector must agree with its own alternate filter setting (reference.py's
``ecg_filter_sensitivity_check``). Passing runs are combined as a matched-beat-weighted mean of
their median offsets. A window where nothing passes produces no row rather than a guessed one.

The offset is pulse arrival time plus the uncalibrated R16/R20 sampling-phase offset documented in
reference.py. Keep every window's settings (slot, rate, fiducial) identical within one analysis.

Privacy: the inputs and outputs are private health data. Keep them OUTSIDE git.
"""
from __future__ import annotations

import argparse
import csv
import json
import sys


def pat_from_reference(report: dict, slot: str = "A", rate: str = "50", fiducial: str = "foot",
                       min_sensitivity: float = 0.8, min_precision: float = 0.8,
                       min_matched: int = 20) -> dict:
    """Combine the quality-gated runs of one reference.py report into a single PAT value."""
    used: list[tuple[float, int]] = []
    rejected: list[dict] = []
    for index, run in enumerate(report.get("runs", [])):
        ecg = run.get("ecg_filter_sensitivity_check") or {}
        if ecg.get("status") != "ok" or ecg.get("sensitivity", 0.0) < min_sensitivity:
            rejected.append({"run": index, "reason": "ECG beats not stable across filter settings"})
            continue
        result = run.get("slots", {}).get(slot, {}).get(str(rate), {}).get(fiducial)
        if not result or result.get("status") != "ok" or result.get("lag_median_ms") is None:
            rejected.append({"run": index, "reason": "no usable optical comparison"})
            continue
        if result["sensitivity"] < min_sensitivity or result["precision"] < min_precision:
            rejected.append({"run": index, "reason": "optical detection quality below gate"})
            continue
        if result["matched"] < min_matched:
            rejected.append({"run": index, "reason": "too few matched beats"})
            continue
        used.append((float(result["lag_median_ms"]), int(result["matched"])))
    if not used:
        return {"status": "refused", "reason": "no run passed the quality gates",
                "runs_rejected": rejected}
    beats = sum(weight for _, weight in used)
    return {"status": "ok",
            "pat_ms": sum(value * weight for value, weight in used) / beats,
            "n_beats": beats,
            "runs_used": len(used),
            "runs_rejected": rejected}


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("reference_json")
    ap.add_argument("--t-unix", type=int, required=True,
                    help="Unix second at the centre of the measurement window")
    ap.add_argument("--session", default="", help="sitting id (default: UTC day in patbp.py)")
    ap.add_argument("--slot", choices=("A", "B"), default="A")
    ap.add_argument("--rate", choices=("50", "25"), default="50")
    ap.add_argument("--fiducial", default="foot")
    ap.add_argument("--header", action="store_true", help="print the CSV header row first")
    args = ap.parse_args(argv)
    with open(args.reference_json) as fh:
        report = json.load(fh)
    result = pat_from_reference(report, args.slot, args.rate, args.fiducial)
    if result["status"] != "ok":
        print(json.dumps(result, indent=2), file=sys.stderr)
        return 2
    writer = csv.writer(sys.stdout)
    if args.header:
        writer.writerow(["t_unix", "pat_ms", "session", "n_beats"])
    writer.writerow([args.t_unix, f"{result['pat_ms']:.3f}", args.session, result["n_beats"]])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
