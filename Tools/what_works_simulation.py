"""Simulation for Training Load plan §9.6 before Paket 5 ("Was wirkt bei dir"): how often the one significance rule
(Welch t-test per pair, Benjamini-Hochberg at q 0.10 over the family, at least 8 sessions per side) reports an effect
that is not there, and how often it finds one that is, at 20 and 40 sessions; and with the plan's 'holds four weeks'
condition (clear at 40 and at the three following weekly checks, about three sessions a week)."""
import math, random

def betacf(a, b, x):
    qab, qap, qam = a + b, a + 1, a - 1
    c, d = 1.0, 1 - qab * x / qap
    d = 1 / (d if abs(d) > 1e-30 else 1e-30); h = d
    for m in range(1, 200):
        m2 = 2 * m
        aa = m * (b - m) * x / ((qam + m2) * (a + m2))
        d = 1 + aa * d; d = 1 / (d if abs(d) > 1e-30 else 1e-30)
        c = 1 + aa / c if abs(c) > 1e-30 else 1e30
        h *= d * c
        aa = -(a + m) * (qab + m) * x / ((a + m2) * (qap + m2))
        d = 1 + aa * d; d = 1 / (d if abs(d) > 1e-30 else 1e-30)
        c = 1 + aa / c if abs(c) > 1e-30 else 1e30
        de = d * c; h *= de
        if abs(de - 1) < 1e-10: break
    return h

def ibeta(a, b, x):
    if x <= 0: return 0.0
    if x >= 1: return 1.0
    lb = math.lgamma(a + b) - math.lgamma(a) - math.lgamma(b) + a * math.log(x) + b * math.log(1 - x)
    if x < (a + 1) / (a + b + 2): return math.exp(lb) * betacf(a, b, x) / a
    return 1 - math.exp(lb) * betacf(b, a, 1 - x) / b

def welch_p(x, y):
    nx, ny = len(x), len(y)
    mx, my = sum(x) / nx, sum(y) / ny
    vx = sum((v - mx) ** 2 for v in x) / (nx - 1); vy = sum((v - my) ** 2 for v in y) / (ny - 1)
    se2 = vx / nx + vy / ny
    if se2 <= 0: return 1.0
    t = (mx - my) / math.sqrt(se2)
    df = se2 ** 2 / ((vx / nx) ** 2 / (nx - 1) + (vy / ny) ** 2 / (ny - 1))
    return ibeta(df / 2, 0.5, df / (df + t * t))

def bh(ps, q=0.10):
    m = len(ps); order = sorted(range(m), key=lambda i: ps[i]); cut = -1
    for pos, i in enumerate(order):
        if ps[i] <= (pos + 1) / m * q: cut = pos
    if cut < 0: return [False] * m
    cp = ps[order[cut]]
    return [p <= cp for p in ps]

def family(sessions, effects, rng):
    """One wearer: 6 factor-outcome pairs; factor present in ~40 % of sessions; effect in SD units."""
    data = []
    for d in effects:
        rows = []
        for _ in range(sessions):
            f = rng.random() < 0.4
            rows.append((f, rng.gauss(0, 1) + (d if f else 0)))
        data.append(rows)
    return data

def clear_at(data, n):
    ps, ok = [], []
    for rows in data:
        with_ = [v for f, v in rows[:n] if f]; without = [v for f, v in rows[:n] if not f]
        if len(with_) >= 8 and len(without) >= 8:
            ps.append(welch_p(with_, without)); ok.append(True)
        else:
            ps.append(1.0); ok.append(False)
    eligible = [i for i in range(len(ps)) if ok[i]]
    dec = bh([ps[i] for i in eligible]) if eligible else []
    out = [False] * len(ps)
    for k, i in enumerate(eligible): out[i] = dec[k]
    return out

def run(trials=4000, seed=7):
    rng = random.Random(seed)
    res = {}
    for label, effects in [("null", [0] * 6), ("one d=0.5", [0.5] + [0] * 5), ("one d=0.8", [0.8] + [0] * 5)]:
        fp20 = fp40 = fphold = tp20 = tp40 = tphold = 0
        for _ in range(trials):
            data = family(49, effects, rng)
            c20, c40 = clear_at(data, 20), clear_at(data, 40)
            holds = [all(x) for x in zip(c40, clear_at(data, 43), clear_at(data, 46), clear_at(data, 49))]
            fp20 += any(c20[1:]) or (effects[0] == 0 and c20[0])
            fp40 += any(c40[1:]) or (effects[0] == 0 and c40[0])
            fphold += any(holds[1:]) or (effects[0] == 0 and holds[0])
            tp20 += effects[0] > 0 and c20[0]; tp40 += effects[0] > 0 and c40[0]; tphold += effects[0] > 0 and holds[0]
        res[label] = dict(false_any_20=fp20 / trials, false_any_40=fp40 / trials, false_any_hold=fphold / trials,
                          found_20=tp20 / trials, found_40=tp40 / trials, found_hold=tphold / trials)
    return res

if __name__ == "__main__":
    for k, v in run().items():
        print(k, {a: round(b, 3) for a, b in v.items()})
