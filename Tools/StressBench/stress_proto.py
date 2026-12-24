"""StressBench: prototype re-implementations of NOOP's current stress scorers and candidate replacements.

Pure numpy. Inputs are per-second series aligned on an integer second axis:
  hr[t]      bpm (nan when missing)
  act[t]     motion intensity, WHOOP-like units (|delta gravity| in g between 1 Hz samples), nan missing
  beats      list of (t_seconds, rr_ms)
All scorers return per-epoch dicts so evaluation can align them with labels.
"""
from __future__ import annotations

import math
import numpy as np

# ---------------------------------------------------------------- shared helpers (twins of the Swift code)
RR_MIN, RR_MAX, ECT = 300.0, 2000.0, 0.20
MOTION_THRESHOLD = 0.20          # WorkoutDetector.motionThreshold
ACTIVITY_MASK_FRACTION = 0.30    # DaytimeStress.activityMaskFraction
SHADOW_BPM = 8.0                 # DaytimeStress.postActivityShadowBPM
MARGIN_BPM = 15.0                # DaytimeStress.baselineRelativeHighMarginBPM


def clean_rr(rr: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Range filter + Malik-style rejection vs median of +-2 neighbours (HRVAnalyzer.cleanRR).
    Returns (clean values, contiguous flag) so successive differences skip splices."""
    rr = np.asarray(rr, float)
    idx = np.where((rr >= RR_MIN) & (rr <= RR_MAX))[0]
    nn = rr[idx]
    keep = np.ones(len(nn), bool)
    for i in range(len(nn)):
        lo, hi = max(0, i - 2), min(len(nn), i + 3)
        nb = np.concatenate([nn[lo:i], nn[i + 1:hi]])
        if len(nb) < 2:
            continue
        med = np.median(nb)
        if med > 0 and abs(nn[i] - med) / med > ECT:
            keep[i] = False
    kept_idx = idx[keep]
    vals = nn[keep]
    contig = np.zeros(len(vals), bool)
    if len(vals) > 1:
        contig[1:] = np.diff(kept_idx) == 1
    return vals, contig


def rmssd(rr_ms: np.ndarray, min_beats: int = 20, max_reject: float = 1.0, gap_aware: bool = True):
    if len(rr_ms) == 0:
        return None, 0.0
    vals, contig = clean_rr(rr_ms)
    if len(vals) < min_beats:
        return None, len(vals) / len(rr_ms)
    frac = len(vals) / len(rr_ms)
    if 1 - frac > max_reject:
        return None, frac
    d = np.diff(vals)
    if gap_aware:
        d = d[contig[1:]]
    if len(d) < min_beats - 1:
        return None, frac
    return float(np.sqrt(np.mean(d * d))), frac


def squash(raw: float) -> float:
    return min(max(3.0 / (1.0 + math.exp(-raw)), 0.0), 3.0)


def margin_to_sigma(margin: float, band: float = 2.0) -> float:
    return margin / (-math.log(3.0 / band - 1.0))


def q(xs, p):
    xs = np.sort(np.asarray(xs, float))
    if len(xs) == 0:
        return float('nan')
    if len(xs) == 1:
        return float(xs[0])
    pos = p * (len(xs) - 1)
    lo = int(pos)
    hi = min(lo + 1, len(xs) - 1)
    return float(xs[lo] + (pos - lo) * (xs[hi] - xs[lo]))


def beats_in(beats_t: np.ndarray, beats_rr: np.ndarray, t0: int, t1: int) -> np.ndarray:
    a = np.searchsorted(beats_t, t0, 'left')
    b = np.searchsorted(beats_t, t1, 'left')
    return beats_rr[a:b]


# ---------------------------------------------------------------- CURRENT: hourly DaytimeStress
def current_hourly(hr, act, beats_t, beats_rr, t_start: int, mode: str = 'day', hr_floor: float | None = None,
                   waking=(6, 22), use_rmssd: bool = True):
    """Re-implementation of DaytimeStress.analyzeUncached on the local-time axis (t=0 is local midnight of
    day 1). mode 'day' = .dayRelative; mode 'base' = .baselineRelative HR-only with hr_floor."""
    n = len(hr)
    hours = []
    for b in range(0, n, 3600):
        hod = ((t_start + b) // 3600) % 24
        seg = hr[b:b + 3600]
        valid = seg[~np.isnan(seg)]
        m = float(valid.mean()) if len(valid) >= 300 else None
        r, _ = rmssd(beats_in(beats_t, beats_rr, t_start + b, t_start + b + 3600)) if use_rmssd else (None, 0)
        a = act[b:b + 3600]
        a = a[~np.isnan(a)]
        frac = float((a > MOTION_THRESHOLD).mean()) if len(a) else 0.0
        hours.append(dict(b=b, hod=hod, meanHR=m, rmssd=r, actfrac=frac, nhr=len(valid)))
    waking_h = [h for h in hours if waking[0] <= h['hod'] < waking[1]]
    amb = {h['b']: h['actfrac'] >= ACTIVITY_MASK_FRACTION for h in hours}
    if mode == 'day':
        ref = [h for h in waking_h if not amb[h['b']]]
        hrs = [h['meanHR'] for h in ref if h['meanHR'] is not None]
        rms = [h['rmssd'] for h in ref if h['rmssd'] is not None]
        refHR = (q(hrs, .25) if len(hrs) >= 4 else (np.mean(hrs) if hrs else None))
        refR = (q(rms, .75) if len(rms) >= 4 else (np.mean(rms) if rms else None))
        sdHR = float(np.std(hrs)) if len(hrs) > 1 else 0.0
        sdR = float(np.std(rms)) if len(rms) > 1 else 0.0
    else:
        refHR, sdHR = hr_floor, margin_to_sigma(MARGIN_BPM)
        refR, sdR = None, 0.0
    out = []
    for h in waking_h:
        shadow = amb.get(h['b'] - 3600, False) and h['meanHR'] is not None and refHR is not None \
            and h['meanHR'] > refHR + SHADOW_BPM
        masked = h['meanHR'] is not None and (amb[h['b']] or shadow)
        level = None
        if h['meanHR'] is not None and not masked:
            raw = 0.0
            if refHR is not None and sdHR > 1e-4:
                raw += (h['meanHR'] - refHR) / sdHR
            if use_rmssd and h['rmssd'] is not None and refR is not None and sdR > 1e-4:
                raw += (refR - h['rmssd']) / sdR
            level = squash(raw)
        out.append(dict(t0=h['b'], t1=h['b'] + 3600, level=level, masked=masked, meanHR=h['meanHR']))
    return out


def hourly_floor(hr, t_start, waking=(6, 22)):
    """P10 of waking-hour means: the daytime-HR aggregate DaytimeBaselines folds."""
    ms = []
    for b in range(0, len(hr), 3600):
        hod = ((t_start + b) // 3600) % 24
        seg = hr[b:b + 3600]
        v = seg[~np.isnan(seg)]
        if waking[0] <= hod < waking[1] and len(v) >= 300:
            ms.append(v.mean())
    return q(ms, 0.10) if ms else None


# ---------------------------------------------------------------- CANDIDATE: epoch scorer
def epoch_features(hr, act, beats_t, beats_rr, t_start, epoch=300, step=None):
    """Per-epoch features. Activity carried as: fraction of active seconds in the epoch, plus an exponentially
    weighted 'activity load' with a 4-minute time constant that models HR's lag after movement."""
    step = step or epoch
    n = len(hr)
    a = np.nan_to_num(act, nan=0.0)
    active = (a > MOTION_THRESHOLD).astype(float)
    # Exponentially weighted recent activity (tau 240 s): HR recovery after light activity takes minutes.
    tau = 240.0
    k = math.exp(-1.0 / tau)
    ew = np.zeros(n)
    acc = 0.0
    for i in range(n):
        acc = acc * k + active[i] * (1 - k)
        ew[i] = acc
    feats = []
    for b in range(0, n - epoch + 1, step):
        seg = hr[b:b + epoch]
        v = seg[~np.isnan(seg)]
        mhr = float(v.mean()) if len(v) >= epoch * 0.6 else None
        rr = beats_in(beats_t, beats_rr, t_start + b, t_start + b + epoch)
        r, frac = rmssd(rr, min_beats=max(20, int(epoch / 5)))
        feats.append(dict(t0=b, t1=b + epoch, hod=((t_start + b) // 3600) % 24, meanHR=mhr, rmssd=r,
                          clean=frac, nbeats=len(rr), actfrac=float(active[b:b + epoch].mean()),
                          ewact=float(ew[b + epoch - 1]), ewact_start=float(ew[b])))
    return feats


EW_DEADBAND = 0.05     # recent-activity load below this (hand gestures, fidgeting) does not lower the expected HR
# State cut points on the combined robust z. When heart rate decides alone, SD_FLOOR puts 'high' at 15 bpm or more over
# the expected heart rate, the margin the app's existing Oura comparison found (baselineRelativeHighMarginBPM). On MMASH
# (awake, still, not sleeping) they split 13 % recovery, 56 % calm, 23 % elevated, 8 % high; the first cut tried
# (1.0 / 2.0) read 19 % of an ordinary day as high, which is the over-reading this rework is meant to remove.
RECOVERY_BELOW = -0.5
ELEVATED_FROM = 1.5
HIGH_FROM = 3.0
SD_FLOOR = 5.0         # bpm: a robust spread below this is clamped, so 'high' always means >= ~10 bpm above expected


def candidate(feats, calib=None, still_frac=0.10, mask_frac=0.30, ew_mask=0.35, use_vagal=True,
              asleep=None, w_hr=0.6, w_vag=0.4):
    """Additional-HR + quality-gated vagal scorer.

    calib: dict with restHR, sdAdd, lnR_ref, sdLnR, slope (bpm per unit ewact). If None it is fitted on `feats`
    (the eventual app fits it on the trailing 14-30 days instead).

    Returns per-epoch dicts with state in {'active','nodata','recovery','calm','elevated','high'} and score 0-100.
    """
    asleep = asleep or (lambda t0: False)
    if calib is None:
        calib = calibrate(feats, still_frac, asleep)
    out = []
    for f in feats:
        sleeping = asleep(f['t0'])
        if f['meanHR'] is None:
            out.append(dict(f, state='nodata', score=None, raw=None, addHR=None))
            continue
        moving = f['actfrac'] >= mask_frac or f['ewact'] >= ew_mask
        if moving and not sleeping:
            out.append(dict(f, state='active', score=None, raw=None, addHR=None))
            continue
        expected = calib['restHR'] + calib['slope'] * max(0.0, f['ewact'] - EW_DEADBAND)
        add = f['meanHR'] - expected
        z_hr = add / calib['sdAdd']
        z_v = None
        if use_vagal and f['rmssd'] and f['clean'] >= 0.8 and f['actfrac'] <= still_frac and calib.get('lnR_ref'):
            z_v = (calib['lnR_ref'] - math.log(f['rmssd'])) / calib['sdLnR']
        raw = z_hr if z_v is None else (w_hr * z_hr + w_vag * z_v) / math.sqrt(w_hr ** 2 + w_vag ** 2)
        score = 100.0 / (1.0 + math.exp(-(raw - ELEVATED_FROM) * 1.4))   # 50 where 'elevated' begins
        if sleeping:
            state = 'sleep'
        elif raw <= RECOVERY_BELOW:
            state = 'recovery'
        elif raw < ELEVATED_FROM:
            state = 'calm'
        elif raw < HIGH_FROM:
            state = 'elevated'
        else:
            state = 'high'
        out.append(dict(f, state=state, score=score, raw=raw, addHR=add, z_hr=z_hr, z_v=z_v))
    return out


def mad(x):
    x = np.asarray(x, float)
    return float(np.median(np.abs(x - np.median(x))) * 1.4826)


def calibrate(feats, still_frac=0.10, asleep=None):
    asleep = asleep or (lambda t0: False)
    awake = [f for f in feats if f['meanHR'] is not None and not asleep(f['t0'])]
    still = [f for f in awake if f['actfrac'] <= still_frac and f['ewact'] < 0.10]
    if len(still) < 6:
        still = awake
    hrs = np.array([f['meanHR'] for f in still])
    restHR = q(hrs, 0.20)                    # calm-awake floor: P20 of still awake epochs
    # slope: how many bpm one unit of recent activity adds, fitted robustly on non-masked awake epochs
    X = np.array([max(0.0, f['ewact'] - EW_DEADBAND) for f in awake])
    Y = np.array([f['meanHR'] for f in awake]) - restHR
    slope = 0.0
    if len(X) > 10 and np.ptp(X) > 0.02:
        # median-regression via iteratively reweighted least squares
        w = np.ones_like(X)
        for _ in range(20):
            A = np.vstack([np.ones_like(X), X]).T * np.sqrt(w)[:, None]
            coef, *_ = np.linalg.lstsq(A, Y * np.sqrt(w), rcond=None)
            res = Y - (coef[0] + coef[1] * X)
            w = 1.0 / np.maximum(np.abs(res), 1.0)
        slope = max(0.0, float(coef[1]))
    adds = hrs - restHR
    sdAdd = max(mad(adds), SD_FLOOR)
    lnr = [math.log(f['rmssd']) for f in still if f['rmssd'] and f['clean'] >= 0.8]
    lnR_ref = float(np.median(lnr)) if len(lnr) >= 6 else None
    sdLnR = max(mad(lnr), 0.15) if lnR_ref is not None else None
    return dict(restHR=restHR, slope=slope, sdAdd=sdAdd, lnR_ref=lnR_ref, sdLnR=sdLnR, nStill=len(still))
