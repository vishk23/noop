# NOOP's night math beside Oura's (2026-12-10)

open_oura (MIT, `ef5d6c3ac`) ports several of the Oura app's on-device algorithms to Rust
(`crates/oura-analysis/src/ported/`). Those that need no Oura model were run beside NOOP's own code on the
same inputs: the owner's strap nights from the standing data copy (2026-11-28), WHOOP 5.0 and MG, 58 main
nights from 2026-09-18 to 2026-11-28 where the store holds exactly one R-R path per night (earlier nights
carry two interleaved paths and were left out rather than untangled a second way). The harnesses ran
outside the repository; per-night values stay with the data copy, only differences are recorded here.

## Method

- **R-R cleaning.** Oura: `correct_ibis` (7-beat median and variance test, 30 to 150 bpm, interpolation of
  rejected runs). NOOP: `HRVAnalyzer.cleanRRGapAware` (300 to 2000 ms range, Malik 20 % ectopic test over
  two neighbours each side). Both see the same beats with the same reconstructed beat times, cut into the
  same 5-minute windows; RMSSD per window (at least 30 successive pairs, never across a dropped beat), the
  night is the mean of its windows.
- **Nightly skin temperature.** Oura: `nightly_temperature` (7-sample median, 30-sample windows with less
  than 2.5 °C range, the second-highest window maximum) over 30-second means of the strap's samples inside
  the night. NOOP: the stored `dailyMetric.skinTempC` (mean of worn samples in the night).
- **Temperature deviation.** Oura: the nightly value minus its ported asymmetric baseline EMA
  (`Baseline::update`, seeded with the first night). NOOP: the stored `skinTempDevC`.

## Results (Oura minus NOOP)

| Measure | Nights | Median | Bland-Altman 95 % | Rank correlation |
|---|---|---|---|---|
| Beats rejected | 58 | Oura 0.5 % (plus 0.6 % interpolated), NOOP 1.0 % | | |
| HRV, same windows, cleaner only | 58 | +0.9 ms | ±1.7 ms | 0.99 |
| HRV, NOOP's stored nightly value | 57 | +1.6 ms | ±4.5 ms | 0.96 |
| Skin temperature, absolute | 57 | +1.6 °C | ±1.0 °C | 0.08 |
| Skin temperature, deviation | 56 | −0.07 °C | ±1.1 °C | 0.08 |

## Reading

- **HRV agrees.** The two cleaners differ by about 1 ms on a night, in Oura's direction because it keeps or
  interpolates beats NOOP drops. NOOP's stored nightly value moves further on a few nights (up to 5 ms),
  which comes from NOOP's per-segment path selection and aggregation (AI-12), not from the cleaning. No
  change to NOOP's cleaner follows from this; Oura's corrector is not more correct, only gentler.
- **Skin temperature does not agree, and nothing here says which is right.** The absolute offset is
  expected (a high window maximum against a mean). The near-zero rank correlation of the night-to-night
  deviation is not: the two methods do not see the same nights as warm or cool. Oura's method was built for a
  finger, where the night plateau is stable; on a wrist, short warm stretches can win the second-highest
  window. Settling it needs a reference (a fever night, a cycle with a known ovulation, or a thermometer
  series). Until then NOOP keeps its mean; this stays an open question for the temperature input of Charge
  and the illness and cycle cards.
- **Not compared:** SpO₂ (needs per-ring calibration from an Oura ring), sleep stages and readiness (need
  Oura's models, which NOOP does not take), sleep debt (NOOP stores no per-night need to feed it), and the
  basal rate and VO₂max formulas (published formulas, NOOP chose Mifflin-St Jeor on purpose).

## Follow-up: which temperature method is more reliable (2026-12-10)

The store holds no illness, alcohol or cycle marks for these months, so there is no outside reference.
Both methods were instead measured against themselves and against the heart, on all 122 nights with skin
temperature (2026-07-14 to 2026-11-28; R-R is not needed here). Each deviation is the night minus the
median of the previous 14 nights, the same baseline for both methods, so only the nightly measure differs.

| Check | NOOP mean | Oura window maximum |
|---|---|---|
| First half of the night against the second (deviation) | +0.21 | +0.23 |
| Against the resting-HR deviation (should be positive) | +0.24 | +0.16 |
| Against the HRV deviation (should be negative) | −0.21 | −0.18 |
| Night-to-night persistence | +0.22 | +0.21 |
| Spread of the deviation (SD) | 0.46 °C | 0.85 °C |

Rank correlations, 115 to 117 nights; the 95 % intervals are about ±0.18 wide. With the same baseline the
two methods agree moderately (rank correlation 0.49); the 0.08 above came from the shorter sample and
from comparing NOOP's own baseline against the ported EMA. NOOP's stored deviation (its worn gate, its
baseline) gives +0.17, −0.19 and +0.20 on the last three checks. The range-gated mean used for the halves
tracks NOOP's stored nightly value at a rank correlation of 0.77, not 1, because it lacks NOOP's
worn-by-heart-rate gate.

**Reading.** Neither method is more reliable than the other: both reach about 0.2 between the two halves
of one night and about 0.2 with the heart, and Oura's maximum swings almost twice as wide for no better fit.
NOOP keeps its mean. The larger finding is that a single wrist night is a weak temperature signal with either
method, so the deviation should count only when it persists over more than one night or agrees with the
heart. Whether Charge, the illness card and the cycle phase already treat it that way is a separate check.

## Follow-up: what reads a single temperature night (2026-12-10)

**In the repositories.** open_oura has no ported temperature contributor, but its reconstruction of Oura's
readiness inputs (`docs/algorithms/readiness-history-inputs.md`) shows the daily readiness call receiving the
last **three** temperature deviations and the highest temperature of up to 90 nights, not one night. How the
three are combined is not recovered. Its score-weight fit puts temperature at about 13 % of readiness.

**In NOOP.**

| Reader | Uses one night? | Verdict |
|---|---|---|
| Charge (`RecoveryScorer`) | yes, symmetric penalty `−|dev| / 1 °C` at weight 0.05 | small; a typical noise night (0.4 °C) costs about 2 % of the fused term |
| Body signal (`BodySignalRule`) | no, the last two nights both at or above +0.6 °C | fine |
| Illness reading (`IllnessSignalReading`) | no, smoothed over two nights and the newest must clear the bar | fine |
| Cycle rise (`CyclePhaseEngine` + `Strand/Data/CycleReading.swift`) | **yes**: every single night above the line opens a "rise", and the cycle's shift day is the first one after the period | weak, see below |

**Cycle test.** A known cycle was added to the owner's real nightly deviations (no cycle is logged in that
data, so they serve as realistic wrist noise): luteal nights raised by 0.2 to 0.4 °C, with or without
resting HR +2 to +3 bpm and HRV −3 to −5 ms, cycles of 26, 28 and 32 days, every start offset, z-scores
built exactly as `CycleReading` builds them. 65 to 71 whole cycles per setting.

| Rule for the shift day | Within ±2 days | More than 2 days early | No rise found | Rise found with **no** cycle added |
|---|---|---|---|---|
| Today: first single elevated night after the period | 15 to 35 % | 53 to 73 % | 0 % | 68 of 69 cycles |
| Three elevated nights in a row | 30 to 42 % | 11 to 21 % | 6 to 22 % | 60 of 69 |
| Three over six: three nights each above the highest of the six before | 19 to 56 % | 4 to 7 % | 21 to 59 % | 17 of 69 |
| Best step over the finished cycle (hindsight) | 18 to 50 % | 11 to 33 % | 0 % | |

The engine's own cycle length (median gap between onsets) was found in none of the runs: with a new onset on
almost every noisy night the gaps never reach 21 days.

**Reading.** The current rule reports a rise in nearly every cycle, also when there is none, and puts it
several days early in most cycles. "Three over six", the classic thermal-shift rule from fertility awareness,
is almost never early and finds a rise in a quarter of cycles without one, at the price of often saying "no
rise yet". For a screen that promises nothing it should not, that is the better failure. Limits: the noise is
one wearer's wrist and the luteal shifts are assumed, not measured; no real cycle with a known ovulation was
available. Changing the rule changes what the cycle page, the luteal comparison and the coach read, so it
is an analysis change; the rule also lives in the app target today (`CycleReading.swift`) and belongs in the
core so Android reads the same day.

**Built (2026-12-10, `CycleShiftRule`).** The core rule as committed matches the hand-written "three over six"
above exactly on these nights. It adds one thing to the classic rule: a night without a reading inside the
three rise nights is skipped (at most two within five nights). Checked by dropping 10 and 20 % of the nights at
random: with the skip the rise is found within ±2 days in 44 to 56 % instead of 40 to 52 % of 28-day cycles
(10 % missing) and 40 to 46 % instead of 34 to 40 % (20 % missing), never earlier and with no more false rises
(17 of 69 either way). The skip stays.
