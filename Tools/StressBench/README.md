# StressBench

Measures NOOP's stress scoring against two public PhysioNet datasets, and measures a candidate replacement the same way.
It is a Python re-implementation, not the app's code. `stress_proto.py` restates `DaytimeStress.analyze` (both lenses)
line by line, so a result here says what the Swift scorer would do with the same inputs. The candidate in the same file
is the design proposed in [`docs/fork/STRESS_PLAN.md`](../../docs/fork/STRESS_PLAN.md).

```sh
pip install numpy scipy pandas wfdb
Tools/StressBench/fetch.sh          # downloads both datasets into Tools/StressBench/data (git-ignored)
python3 Tools/StressBench/eval_noneeg.py
python3 Tools/StressBench/eval_motion.py
python3 Tools/StressBench/eval_mmash.py
```

The data stays outside git. `STRESSBENCH_DATA` points the scripts at another folder.

## Datasets

- **Non-EEG** ([Birjandtalab et al. 2016](https://physionet.org/content/noneeg/1.0.0/), ODC Attribution):
  - 20 adults, about 38 minutes each.
  - Wrist accelerometer at 8 Hz; pulse-oximeter heart rate at 1 Hz; no R-R.
  - Protocol: relax, treadmill walk and jog, relax, a 40 s anticipation, mental arithmetic, relax, a horror film clip, relax.
- **MMASH** ([Rossi et al. 2020](https://physionet.org/content/mmash/1.0.0/), ODbL):
  - 22 healthy young men, about 24 hours each.
  - Chest-strap R-R; 1 Hz ActiGraph counts, steps and heart rate.
  - An activity diary, a sleep log, PANAS ratings at 10, 14, 18, 22 h and next morning, STAI and the Daily Stress Inventory.

Neither dataset is a WHOOP. Both have limits for this question:
- MMASH R-R comes from a chest strap and is far cleaner than wrist PPG, so the vagal (RMSSD) results are a best case.
- The Non-EEG gravity is not the strap's banked 1 Hz vector. `eval_motion.py` therefore shows both plausible readings of it.

## Results (2026-12-08)

### 1. Resolution: does the score see a short stressor?

From `eval_noneeg.py`, scored in 1-minute epochs and pooled over 20 subjects. AUC compares each epoch's score in a
segment with the calm relax segments.

| segment vs relax | HR z, no motion gate | HR z, today's 30 % mask | candidate |
|---|---|---|---|
| mental arithmetic | 0.94 | 0.94 | 0.93 (median per subject 0.95, 20 of 20 above 0.7) |
| horror film clip | 0.54 | 0.51 | 0.47 |
| treadmill walk/jog | 0.99 | 0.99 | 0.97 |

- Heart rate separates an active mental stressor well once the scored unit is minutes.
- It does not separate a passive emotional film. Heart rate tends to slow while watching.
- The app's hourly scorer puts the whole 38-minute protocol into one bucket, so it cannot separate anything (AUC 0.5 by construction).

### 2. Motion gate: does it find walking?

From `eval_motion.py`: the share of 1-minute epochs called moving.

| rule | relax | walk/jog | arithmetic | film |
|---|---|---|---|---|
| today: ≥ 30 % of seconds with \|Δg\| > 0.2 g (1 s mean gravity) | 0 % | **2 %** | 2 % | 14 % |
| same, instantaneous 1 Hz gravity | 0 % | 51 % | 4 % | 15 % |
| median \|Δg\| > 0.05 g per minute, instantaneous | 0 % | 85 % | 8 % | 13 % |
| median gravity-removed magnitude > 0.06 g (like WHOOP 5.0 `dynAccel`) | 0 % | 70 % | 2 % | 12 % |

- The 0.2 g threshold was calibrated for brisk walking.
- Slow treadmill walking stays under it, so those minutes are scored as stress. The walk/jog segment reads high in 60 % of its scored epochs.
- WHOOP 5.0 already banks `dynAccel` and a step counter with a still/walk/run class (`StepSample.activityClass`). Nothing in stress reads either.

### 3. An ordinary day: how much of it reads high?

From `eval_mmash.py`. The table gives the share of windows overlapping a diary entry that read high, out of the scored ones.

| diary activity | hourly, day-relative (default) | hourly, personal lens | 5-min, personal | candidate |
|---|---|---|---|---|
| sitting | 73 % | 31 % | 35 % | 11 % (14 % with vagal term) |
| eating | 52 % | 15 % | 13 % | 5 % |
| small screen | 50 % | 17 % | 12 % | 4 % (7 %) |
| lying down | 71 % | 22 % | 16 % | 4 % (5 %) |
| light movement | 100 % | 0 % | 100 % | 0 % |

Overall:
- **The default hourly lens reads 144 of 253 scored waking hours as high (57 %)** on an ordinary day of 22 healthy men. The day is its own reference, so a third to half of every day sits above its own lower quartile by construction.
- The candidate splits awake, still, scored time into 13 % recovery, 56 % calm, 23 % elevated and 8 % high.
- The candidate scores 76 % of awake, non-moving windows.
- With a chest strap, 78 % of those scored windows have a usable vagal term. Expect far less from wrist PPG.

Caveat on the cut points:
- The cut points (`ELEVATED_FROM = 1.5`, `HIGH_FROM = 3.0`) were chosen on MMASH. That is in-sample.
- The first cut tried (1.0 / 2.0) read 19 % as high.
- Treat the split as a target to re-check on real strap data, not as a validated result.

### 4. Does any score follow how people say they feel?

No:
- **Within person**, the correlation between the score over the hour before a PANAS rating and that rating's negative affect is between −0.16 and +0.04 for every scorer, n = 76 to 100. The 95 % interval is about ±0.25.
- **Between people** (n = 22), no correlation with the Daily Stress Inventory or STAI is distinguishable from chance across the 21 tested.

This matches the literature: wearable arousal and self-reported stress agree weakly in daily life. The product has to say "your body's activation", not "your mood", and let the wearer label moments.

## What this does not show

- That the candidate works on WHOOP data. It needs the replay of real stores described in the plan.
- Anything about the overnight (daily) stress proxy.
- Anything about the live check-in detector.
