"""Evaluate stress scorers on PhysioNet MMASH (Rossi et al. 2020): 22 healthy men, ~24 h each, chest-strap R-R,
1 Hz ActiGraph counts/steps/HR, activity diary, sleep log, PANAS at 10/14/18/22 h and next morning, STAI,
Daily Stress Inventory, saliva cortisol.

Questions asked of each scorer:
  1. Confounds: how often is a diary activity that is NOT psychological stress (eating, light movement,
     caffeine, screen use, lying down) labelled high?
  2. Momentary validity: within-person, does the score over the hour before a PANAS rating track that
     rating's negative affect (and inversely positive affect)?
  3. Coverage and resolution.
"""
import os, sys, warnings, math
import numpy as np
import pandas as pd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import stress_proto as sp

warnings.filterwarnings('ignore')
DATA = os.environ.get('STRESSBENCH_DATA', os.path.join(os.path.dirname(os.path.abspath(__file__)), 'data'))
D = os.path.join(DATA, 'mmash', 'DataPaper') + '/'
CATS = {1: 'sleeping', 2: 'lying down', 3: 'sitting', 4: 'light movement', 5: 'medium activity',
        6: 'heavy activity', 7: 'eating', 8: 'small screen', 9: 'large screen', 10: 'caffeine', 11: 'smoking',
        12: 'alcohol'}


def tsec(day, hhmmss):
    parts = [int(float(x)) for x in str(hhmmss).split(':')]
    while len(parts) < 3:
        parts.append(0)
    h, m, s = parts
    return (int(day) - 1) * 86400 + h * 3600 + m * 60 + s


def load(u):
    p = D + f'user_{u}/'
    ag = pd.read_csv(p + 'Actigraph.csv')
    rr = pd.read_csv(p + 'RR.csv')
    ag['t'] = [tsec(d, t) for d, t in zip(ag['day'], ag['time'])]
    rr['t'] = [tsec(d, t) for d, t in zip(rr['day'], rr['time'])]
    ag = ag[(ag['t'] >= 0) & (ag['t'] < 2 * 86400)]
    t0 = int(ag['t'].min() // 3600 * 3600)
    t1 = int(ag['t'].max()) + 1
    n = t1 - t0
    hr = np.full(n, np.nan)
    act = np.full(n, np.nan)
    idx = ag['t'].values - t0
    h = ag['HR'].values.astype(float)
    h[(h < 30) | (h > 220)] = np.nan
    hr[idx] = h
    # WHOOP-like activity: a second counts as moving (0.3 > 0.2 threshold) when the ActiGraph registered a step or
    # moderate vector-magnitude counts (>= 45 counts/s, the Freedson-VM MVPA cut of ~2690 counts/min, per second).
    # Robust wrist rule: a MINUTE with >= 20 steps (above the sleep 99th percentile of 13/min) is moving, and every
    # second of it carries 0.3 (> the 0.2 threshold); everything else 0. Per-second VM on a wrist fires in sleep.
    mins = (ag['t'].values // 60)
    steps_per_min = pd.Series(ag['Steps'].values).groupby(mins).transform('sum').values
    act[idx] = np.where(steps_per_min >= 20, 0.3, 0.0)
    rr = rr[(rr['t'] >= t0) & (rr['t'] < t1)]
    bt = rr['t'].values.astype(float)
    brr = rr['ibi_s'].values.astype(float) * 1000.0
    try:
        act_log = pd.read_csv(p + 'Activity.csv')
    except Exception:
        act_log = pd.DataFrame()
    try:
        sl = pd.read_csv(p + 'sleep.csv')
    except Exception:
        sl = pd.DataFrame()
    qn = pd.read_csv(p + 'questionnaire.csv')
    return dict(t0=t0, hr=hr, act=act, bt=bt, brr=brr, act_log=act_log, sleep=sl, q=qn)


def sleep_spans(d):
    spans = []
    for _, r in d['sleep'].iterrows():
        try:
            a = tsec(r['In Bed Date'], r['In Bed Time']) - d['t0']
            b = tsec(r['Out Bed Date'], r['Out Bed Time']) - d['t0']
            if b > a:
                spans.append((a, b))
        except Exception:
            pass
    return spans


def run_user(u):
    d = load(u)
    spans = sleep_spans(d)
    asleep = lambda t: any(a <= t < b for a, b in spans)
    out = {}
    # current hourly, per calendar day on the local axis: t_start = t0 (absolute seconds since day-1 midnight)
    hourly_day = sp.current_hourly(d['hr'], d['act'], d['bt'], d['brr'], d['t0'], mode='day')
    floor = sp.hourly_floor(d['hr'], d['t0'])
    hourly_base = sp.current_hourly(d['hr'], d['act'], d['bt'], d['brr'], d['t0'], mode='base', hr_floor=floor,
                                    use_rmssd=False)
    out['hourly_day'] = hourly_day
    out['hourly_base'] = hourly_base
    feats = sp.epoch_features(d['hr'], d['act'], d['bt'], d['brr'], d['t0'], epoch=300, step=300)
    calib = sp.calibrate(feats, asleep=asleep)
    out['cand_hr'] = sp.candidate(feats, calib=calib, use_vagal=False, asleep=asleep)
    out['cand_full'] = sp.candidate(feats, calib=calib, use_vagal=True, asleep=asleep)
    # epoch HR-only with today's 30%-mask and fixed 15-bpm margin over the hourly P10 floor ("finer grain only")
    fine = []
    sig = sp.margin_to_sigma(sp.MARGIN_BPM)
    for f in feats:
        if f['meanHR'] is None or asleep(f['t0']):
            fine.append(dict(f, level=None, masked=False))
            continue
        masked = f['actfrac'] >= sp.ACTIVITY_MASK_FRACTION
        lvl = None if masked or floor is None else sp.squash((f['meanHR'] - floor) / sig)
        fine.append(dict(f, level=lvl, masked=masked))
    out['fine_base'] = fine
    return d, out, calib, spans


def level_at(points, t, key='level'):
    for p in points:
        if p['t0'] <= t < p['t1']:
            return p
    return None


def main():
    users = [u for u in range(1, 23)]
    cat_stats = {}
    split_counts = []
    hourly_hi = hourly_n = 0
    panas_rows = []
    between = []
    cov = {}
    for u in users:
        try:
            d, out, calib, spans = run_user(u)
        except Exception as e:
            print('skip user', u, repr(e)[:80])
            continue
        # ---------- 1. diary confounds
        for _, r in d['act_log'].iterrows():
            try:
                c = int(r['Activity'])
                a = tsec(r['Day'], r['Start']) - d['t0']
                e = r['End']
                b = tsec(r['Day'], e) - d['t0'] if isinstance(e, str) and e else a + 600
                if b <= a:
                    b += 86400
            except Exception:
                continue
            if c not in CATS or c == 1:
                continue
            for name in ['hourly_day', 'hourly_base', 'fine_base', 'cand_hr', 'cand_full']:
                pts = out[name]
                hit = [p for p in pts if p['t0'] < b and p['t1'] > a]
                st = cat_stats.setdefault((name, c), dict(n=0, high=0, masked=0, scored=0))
                for p in hit:
                    st['n'] += 1
                    if name.startswith('cand'):
                        if p['state'] in ('active',):
                            st['masked'] += 1
                        elif p['state'] in ('recovery', 'calm', 'elevated', 'high'):
                            st['scored'] += 1
                            st['high'] += p['state'] == 'high'
                    else:
                        if p.get('masked'):
                            st['masked'] += 1
                        elif p.get('level') is not None:
                            st['scored'] += 1
                            st['high'] += p['level'] >= 2.0
        # ---------- 2. PANAS (negative affect) within person
        q = d['q'].iloc[0]
        for label, hh, day in [('10', 10, 1), ('14', 14, 1), ('18', 18, 1), ('22', 22, 1), ('9+1', 9, 2)]:
            t = (day - 1) * 86400 + hh * 3600 - d['t0']
            row = dict(user=u, time=label, neg=q.get(f'panas_neg_{label}'), pos=q.get(f'panas_pos_{label}'))
            for name in ['hourly_day', 'hourly_base', 'fine_base']:
                pts = [p for p in out[name] if p['t1'] <= t + 1 and p['t0'] >= t - 3600 and p.get('level') is not None]
                row[name] = np.mean([p['level'] for p in pts]) if pts else np.nan
            for name in ['cand_hr', 'cand_full']:
                pts = [p for p in out[name] if p['t1'] <= t + 1 and p['t0'] >= t - 3600 and p.get('raw') is not None
                       and p['state'] != 'sleep']
                row[name] = np.mean([p['raw'] for p in pts]) if pts else np.nan
            panas_rows.append(row)
        states = [p['state'] for p in out['cand_full']]
        split_counts.append({k: states.count(k) for k in ['recovery', 'calm', 'elevated', 'high']})
        hl = [p['level'] for p in out['hourly_day'] if p['level'] is not None]
        hourly_hi += sum(1 for x in hl if x >= 2.0)
        hourly_n += len(hl)
        # ---------- 3. between-person + coverage
        awake_c = [p for p in out['cand_full'] if p['state'] not in ('sleep', 'nodata')]
        sc = [p for p in awake_c if p['state'] != 'active']
        hd = [p for p in out['hourly_day'] if p['level'] is not None]
        night = [p for p in out['cand_full'] if p['state'] == 'sleep' and p['rmssd']]
        between.append(dict(user=u, dsi=q.get('Daily_stress'), stai1=q.get('STAI1'), stai2=q.get('STAI2'),
                            high_share=np.mean([p['state'] == 'high' for p in sc]) if sc else np.nan,
                            rec_share=np.mean([p['state'] == 'recovery' for p in sc]) if sc else np.nan,
                            mean_raw=np.mean([p['raw'] for p in sc]) if sc else np.nan,
                            hourly_mean=np.mean([p['level'] for p in hd]) if hd else np.nan,
                            hourly_high=np.mean([p['level'] >= 2 for p in hd]) if hd else np.nan,
                            night_lnrmssd=np.median([math.log(p['rmssd']) for p in night]) if night else np.nan,
                            restHR=calib['restHR'], slope=calib['slope'], vag=calib['lnR_ref'] is not None))
        cov.setdefault('cand_scored', []).append(len(sc) / max(len(awake_c), 1))
        cov.setdefault('cand_vagal', []).append(np.mean([p.get('z_v') is not None for p in sc]) if sc else 0)

    # ---------------- state split, pooled
    pooled = dict(recovery=0, calm=0, elevated=0, high=0)
    for st in split_counts:
        for k in pooled:
            pooled[k] += st.get(k, 0)
    tot = max(sum(pooled.values()), 1)
    split = {k: v / tot for k, v in pooled.items()}
    # ---------------- report
    print('=== 1. Diary activities: share of overlapping windows read HIGH (of scored) / masked as activity')
    print(f"{'activity':18s}" + ''.join(f'{n:>22s}' for n in ['hourly day-rel', 'hourly personal', '5-min personal', 'cand HR-only', 'cand HR+vagal']))
    for c in [2, 3, 7, 8, 9, 10, 11, 12, 4, 5, 6]:
        cells = []
        for name in ['hourly_day', 'hourly_base', 'fine_base', 'cand_hr', 'cand_full']:
            st = cat_stats.get((name, c))
            if not st or st['n'] == 0:
                cells.append(f'{"-":>22s}')
                continue
            hi = st['high'] / st['scored'] if st['scored'] else float('nan')
            cells.append(f"{hi:6.0%} hi {st['masked'] / st['n']:4.0%} msk")
        n = cat_stats.get(('cand_full', c), {}).get('n', 0)
        print(f'{CATS[c] + f" ({n})":18s}' + ''.join(f'{x:>22s}' for x in cells))

    df = pd.DataFrame(panas_rows)
    print('\n=== 2. PANAS within-person: correlation of the score over the preceding hour with affect')
    print('    (person-mean-centred; repeated-measures style Pearson r, n ratings with a score)')
    for name in ['hourly_day', 'hourly_base', 'fine_base', 'cand_hr', 'cand_full']:
        sub = df[['user', 'neg', 'pos', name]].dropna()
        if len(sub) < 10:
            print(f'   {name:12s} too few ({len(sub)})')
            continue
        c = sub.groupby('user').transform(lambda x: x - x.mean())
        rn = np.corrcoef(c[name], c['neg'])[0, 1]
        rp = np.corrcoef(c[name], c['pos'])[0, 1]
        k = len(sub)
        se = 1 / math.sqrt(max(k - sub['user'].nunique() - 1, 1))
        print(f'   {name:12s} r(neg)={rn:+.2f}  r(pos)={rp:+.2f}   n={k}  (approx. 95% CI half-width ±{1.96 * se:.2f})')

    b = pd.DataFrame(between)
    print('\n=== 3. Between-person (n=%d): Spearman rho with Daily Stress Inventory / STAI-state / STAI-trait' % len(b))
    for col in ['high_share', 'rec_share', 'mean_raw', 'hourly_mean', 'hourly_high', 'night_lnrmssd', 'restHR']:
        rs = [b[[col, k]].dropna().corr(method='spearman').iloc[0, 1] for k in ['dsi', 'stai1', 'stai2']]
        print(f'   {col:14s} DSI {rs[0]:+.2f}  STAI-state {rs[1]:+.2f}  STAI-trait {rs[2]:+.2f}')
    print('\n=== 4. Candidate state split over awake, still, scored windows (all users):')
    print('    ' + '  '.join(f'{k} {v:.0%}' for k, v in split.items()))
    print('    current hourly day-relative: %d of %d scored waking hours read high (%.0f%%)' % (
        hourly_hi, hourly_n, 100.0 * hourly_hi / max(hourly_n, 1)))
    print('\n=== 5. Coverage (candidate): awake non-active epochs scored %.0f%%; with a usable vagal term %.0f%%' % (
        100 * np.mean(cov['cand_scored']), 100 * np.mean(cov['cand_vagal'])))
    print('    activity slope (bpm per unit of recent-activity load) median %.1f; rest HR median %.0f' % (
        b['slope'].median(), b['restHR'].median()))


if __name__ == '__main__':
    main()
