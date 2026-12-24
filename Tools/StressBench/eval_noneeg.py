"""Evaluate stress scorers on PhysioNet 'Non-EEG Dataset for Assessment of Neurological Status' (Birjandtalab
et al. 2016): 20 subjects, wrist accelerometer (8 Hz) + pulse-oximeter HR (1 Hz), protocol Relax / Physical
(walk-jog) / Relax / Emotional (anticipation) / Cognitive / Relax / Emotional (video) / Relax.
"""
import os, sys, warnings
import numpy as np
import wfdb
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import stress_proto as sp

warnings.filterwarnings('ignore')
DATA = os.environ.get('STRESSBENCH_DATA', os.path.join(os.path.dirname(os.path.abspath(__file__)), 'data'))
D = os.path.join(DATA, 'noneeg', 'non-eeg-dataset-for-assessment-of-neurological-status-1.0.0') + '/'


def auc(pos, neg):
    pos, neg = np.asarray(pos, float), np.asarray(neg, float)
    pos, neg = pos[~np.isnan(pos)], neg[~np.isnan(neg)]
    if len(pos) == 0 or len(neg) == 0:
        return float('nan')
    allv = np.concatenate([pos, neg])
    ranks = allv.argsort().argsort() + 1.0
    # average ties
    _, inv, cnt = np.unique(allv, return_inverse=True, return_counts=True)
    sums = np.bincount(inv, ranks)
    ranks = (sums / cnt)[inv]
    return float((ranks[:len(pos)].sum() - len(pos) * (len(pos) + 1) / 2) / (len(pos) * len(neg)))


def load(s):
    r = wfdb.rdrecord(D + f'Subject{s}_AccTempEDA')
    h = wfdb.rdrecord(D + f'Subject{s}_SpO2HR')
    a = wfdb.rdann(D + f'Subject{s}_AccTempEDA', 'atr')
    acc = r.p_signal[:, :3]
    n = min(int(len(acc) / 8), h.sig_len)
    g = acc[:n * 8].reshape(n, 8, 3).mean(axis=1)            # 1 Hz gravity estimate, as the strap banks it
    act = np.full(n, np.nan)
    act[1:] = np.linalg.norm(np.diff(g, axis=0), axis=1)      # |delta g| between consecutive seconds
    hr = h.p_signal[:n, 1].astype(float)
    hr[(hr < 30) | (hr > 220)] = np.nan
    lab = np.empty(n, dtype=object)
    starts = list((a.sample / 8).astype(int)) + [n]
    names = list(a.aux_note)
    seen_emotional = 0
    for i, nm in enumerate(names):
        tag = nm
        if nm == 'EmotionalStress':
            seen_emotional += 1
            tag = 'Anticipation' if seen_emotional == 1 else 'EmotionalVideo'
        if nm == 'Relax':
            tag = 'Relax' + str(sum(1 for x in names[:i] if x == 'Relax') + 1)
        lab[starts[i]:starts[i + 1]] = tag
    return hr, act, lab


def main():
    epoch = 60
    rows = {k: [] for k in ['S1', 'S2', 'S3']}
    labs_all = []
    mask_stats = {}
    per_subject = []
    for s in range(1, 21):
        try:
            hr, act, lab = load(s)
        except Exception as e:
            print('skip', s, e)
            continue
        empty = np.array([]), np.array([])
        feats = sp.epoch_features(hr, act, *empty, t_start=10 * 3600, epoch=epoch, step=epoch)
        # label each epoch by majority
        elab = []
        for f in feats:
            seg = lab[f['t0']:f['t1']]
            vals, cnt = np.unique(seg.astype(str), return_counts=True)
            elab.append(vals[cnt.argmax()] if cnt.max() >= 0.8 * epoch else 'mixed')
        hrs = np.array([f['meanHR'] if f['meanHR'] is not None else np.nan for f in feats])
        p20 = np.nanpercentile(hrs, 20)
        madv = max(sp.mad(hrs[~np.isnan(hrs)] - p20), 3.0)
        # S1: epoch HR z, no motion gate at all
        s1 = (hrs - p20) / madv
        # S2: epoch HR z with today's rule (>=30% active seconds -> masked), no lag handling
        s2 = s1.copy()
        m2 = np.array([f['actfrac'] >= sp.ACTIVITY_MASK_FRACTION for f in feats])
        s2[m2] = np.nan
        # S3: candidate (mask on active fraction OR recent-activity load; activity-adjusted expected HR)
        c = sp.candidate(feats, use_vagal=False)
        s3 = np.array([x['raw'] if x['raw'] is not None else np.nan for x in c])
        m3 = np.array([x['state'] == 'active' for x in c])
        rows['S1'].append(s1); rows['S2'].append(s2); rows['S3'].append(s3)
        labs_all.append(np.array(elab))
        for name, m in [('S2', m2), ('S3', m3)]:
            for L in set(elab):
                d = mask_stats.setdefault((name, L), [0, 0])
                sel = np.array(elab) == L
                d[0] += int(m[sel].sum()); d[1] += int(sel.sum())
        # per-subject AUC cognitive vs relax(1,3,4) for S3
        el = np.array(elab)
        relax = np.isin(el, ['Relax1', 'Relax3', 'Relax4'])
        per_subject.append((s, auc(s3[el == 'CognitiveStress'], s3[relax]), auc(s3[el == 'EmotionalVideo'], s3[relax])))

    L = np.concatenate(labs_all)
    print(f'epochs={len(L)}  epoch={epoch}s  subjects={len(labs_all)}')
    print('\nAUC of epoch score, stress segment vs calm relax (Relax1 = start, Relax3/4 = after cognitive/video):')
    print('   comparison                         S1 no gate   S2 today\'s 30% mask   S3 candidate')
    relax_clean = np.isin(L, ['Relax1', 'Relax3', 'Relax4'])
    for pos in ['CognitiveStress', 'EmotionalVideo', 'Anticipation', 'PhysicalStress', 'Relax2']:
        vals = []
        for k in ['S1', 'S2', 'S3']:
            v = np.concatenate(rows[k])
            vals.append(auc(v[L == pos], v[relax_clean]))
        print(f'   {pos:16s} vs relax          ' + '   '.join(f'{x:10.3f}' for x in vals))
    print('\nShare of epochs MASKED as activity (S2 today\'s rule / S3 candidate):')
    for Lb in ['Relax1', 'PhysicalStress', 'Relax2', 'Anticipation', 'CognitiveStress', 'Relax3', 'EmotionalVideo', 'Relax4']:
        a2 = mask_stats.get(('S2', Lb), [0, 1]); a3 = mask_stats.get(('S3', Lb), [0, 1])
        print(f'   {Lb:16s}  S2 {a2[0] / max(a2[1], 1):5.0%}   S3 {a3[0] / max(a3[1], 1):5.0%}   (n={a2[1]})')
    print('\nShare of SCORED epochs reading high (z >= HIGH_FROM) per segment:')
    for k in ['S1', 'S2', 'S3']:
        v = np.concatenate(rows[k])
        parts = []
        for Lb in ['Relax1', 'PhysicalStress', 'Relax2', 'CognitiveStress', 'Relax3', 'EmotionalVideo', 'Relax4']:
            sel = (L == Lb) & ~np.isnan(v)
            parts.append(f'{Lb[:9]} {np.mean(v[sel] >= sp.HIGH_FROM) if sel.any() else float("nan"):4.0%}')
        print('   ', k, ' | '.join(parts))
    hrsl = np.concatenate(rows['S1'])
    print('\nper-subject S3 AUC (cognitive, video) vs relax:')
    print('   ', ' '.join(f'{s}:{a:.2f}/{b:.2f}' for s, a, b in per_subject))
    ac = [a for _, a, _ in per_subject if not np.isnan(a)]
    print(f'    median cognitive AUC {np.median(ac):.2f}; subjects with AUC>0.7: {sum(a > 0.7 for a in ac)}/{len(ac)}')
    print('\nHourly scorer: the whole 38-minute protocol falls into ONE hourly bucket, so it cannot separate any'
          ' segment from another (AUC 0.5 by construction).')


if __name__ == '__main__':
    main()
