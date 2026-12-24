"""Which wrist-motion rule finds walking? Compares the app's motion gate with three alternatives on the PhysioNet
Non-EEG protocol (seated relax, treadmill walk/jog, seated cognitive and emotional tasks), per 1-minute epoch.

The strap banks a 1 Hz gravity vector; whether that is an instantaneous sample or a one-second average is not known
here, so both are shown. `dyn` approximates the WHOOP 5.0 `dynAccel` field (gravity-removed magnitude, full rate).
"""
import os, sys, warnings
import numpy as np
import wfdb
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import eval_noneeg as ev

warnings.filterwarnings('ignore')
SEGS = ['Relax1', 'PhysicalStress', 'Relax2', 'CognitiveStress', 'Relax3', 'EmotionalVideo', 'Relax4']
RULES = [
    ("today: >=30% of s |dg|>0.2, 1 s mean gravity", lambda m, i, y: (m > 0.2).mean() >= 0.3),
    ("A: >=30% of s |dg|>0.2, instantaneous 1 Hz", lambda m, i, y: (i > 0.2).mean() >= 0.3),
    ("B: median |dg| > 0.05 g, instantaneous 1 Hz", lambda m, i, y: np.median(i) > 0.05),
    ("C: median dyn > 0.06 g (dynAccel-like)", lambda m, i, y: np.median(y) > 0.06),
]


def main():
    tab = {name: {s: [0, 0] for s in SEGS} for name, _ in RULES}
    for s in range(1, 21):
        r = wfdb.rdrecord(ev.D + f'Subject{s}_AccTempEDA')
        _, _, lab = ev.load(s)
        acc = r.p_signal[:, :3]
        n = len(lab)
        blk = acc[:n * 8].reshape(n, 8, 3)
        mean1 = blk.mean(axis=1)
        dm = np.r_[0, np.linalg.norm(np.diff(mean1, axis=0), axis=1)]
        inst = acc[:n * 8:8]
        di = np.r_[0, np.linalg.norm(np.diff(inst, axis=0), axis=1)]
        dyn = np.linalg.norm(blk - blk.mean(axis=1, keepdims=True), axis=2).mean(axis=1)
        for m0 in range(0, n - 59, 60):
            sl = slice(m0, m0 + 60)
            vals, cnt = np.unique(lab[sl].astype(str), return_counts=True)
            seg = vals[cnt.argmax()]
            if seg not in SEGS or cnt.max() < 48:
                continue
            for name, rule in RULES:
                tab[name][seg][0] += int(rule(dm[sl], di[sl], dyn[sl]))
                tab[name][seg][1] += 1
    print('Share of 1-minute epochs flagged MOVING (PhysicalStress = treadmill walk/jog, includes ~1 min standing):')
    print(' ' * 48 + ''.join(f'{x[:9]:>10s}' for x in SEGS))
    for name, _ in RULES:
        print(f'{name:48s}' + ''.join(f'{tab[name][x][0] / max(tab[name][x][1], 1):10.0%}' for x in SEGS))


if __name__ == '__main__':
    main()
