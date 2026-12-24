# Bug hunt: Packages/StrandAnalytics (2026-12-08)

Read-only audit by an agent; no file other than this one was changed and nothing was committed. Swift is not
installed in the audit container, so every finding is reasoned from the code and its callers, not run.

Deduplication: the 2026-11-30 findings list is not in this checkout (shallow history, 141 commits on the
package), so each finding below was checked to be still present in the current tree rather than against that
list.

Severity: **confirmed** = the code path and a concrete input producing a wrong value were traced end to end;
**plausible** = the code does what is described, but whether real data reaches the bad case (or how much it
matters) is not proven.

Analysis migration: a finding that changes a stored derived value rides the unreleased recipe AI-40
(`Analysis migration required: yes`); it adds no bump of its own.

---

## 1. JournalEffectEngine weekend covariate marks Sunday and Monday for every wearer west of UTC (confirmed)

- **Where:** `Packages/StrandAnalytics/Sources/StrandAnalytics/JournalEffectEngine.swift:330-334`
  (`weekday(_:)`), used at `:261` in `fitWithCovariates`.
- **What:** `weekday` documents "ISO weekday, Monday 1 to Sunday 7" and the covariate flags ISO 6 and 7
  (Saturday, Sunday) of the behaviour day as "a weekend evening". The day key is parsed by a formatter
  pinned to UTC (`:340`), so `"2026-12-05"` becomes 2026-12-05T00:00Z. The weekday is then read with
  `Calendar(identifier: .gregorian)`, whose `timeZone` defaults to `TimeZone.current`. At UTC or east of it
  that instant is still the same local date and the result is right. West of UTC (all of the Americas) the
  instant is the previous local evening, so every key reads one weekday early:

  | key (New York, UTC-5) | local time of 00:00Z | ISO weekday returned | flagged weekend |
  |---|---|---|---|
  | Fri 2026-12-04 | Thu 19:00 | 4 | no |
  | Sat 2026-12-05 | Fri 19:00 | 5 | **no** (should be yes) |
  | Sun 2026-12-06 | Sat 19:00 | 6 | yes |
  | Mon 2026-12-07 | Sun 19:00 | 7 | **yes** (should be no) |

- **Failure scenario:** a wearer in New York logs alcohol mostly on Saturday nights. The weekend column
  marks Sunday and Monday instead of Saturday and Sunday, so the control does not absorb the Saturday
  pattern it exists for and instead treats Monday as a weekend evening. The adjusted effect, its p-value,
  q-value and stage differ from what the same journal yields for a wearer in Berlin, and change if the
  wearer's device moves across UTC.
- **Fix:** read the weekday from a static `Calendar` whose `timeZone` is UTC (or compute it from the day
  number, as `WhatWorksFeed.weekday` does). Test: with the calendar's zone forced west of UTC (inject it, or
  test the day-number arithmetic), `"2026-12-05"` gives 6 and `"2026-12-07"` gives 1.
- **Stored values:** yes. `behaviourEffect` rows (adjustedDelta, p, q, stage) are written by
  `JournalEffectsPass` in StrandCore and rebuilt by `AnalysisRecipe.RebuildStep.journalEffects`.
  `Analysis migration required: yes` (rides AI-40).
- **Android:** affected. Android reads journal effects from the shared core through NoopCoreJNI (since
  48151bd), so an Android device west of UTC stores the same wrong rows.

## 2. HRZones.timeInZone undercounts mixed-cadence sessions and over-credits duplicate timestamps (confirmed)

- **Where:** `Packages/StrandAnalytics/Sources/StrandAnalytics/HRZones.swift:327-358` (`timeInZone`),
  `:361-372` (`medianInterval`); the credit is `dur = (gap > 0) ? min(gap, tailDuration) : tailDuration`
  at `:345`.
- **What:** every gap is capped at the session's **median** sample interval. When a session mixes live
  1 Hz samples with banked ~30 s samples (WHOOP 5/MG offload, the case StrainScorer fixed in #950 with a
  fixed `maxSampleGapMin` of 2 min), the median is the short cadence and every long gap is cut to it.
  A gap of 0 s (two samples with the same second) is credited a full median each instead of nothing.
- **Failure scenario:** a 60-minute session: 15 minutes of live samples at 1 s (900 samples) followed by
  45 minutes banked at 30 s (90 samples). Median interval = 1 s. The 1 Hz part counts ~15 min; each of the
  90 banked gaps counts 1 s, adding 1.5 min. Total zone time ~16.5 min for a 60-min session; the zones of
  the banked 45 minutes are almost invisible. Conversely, a session of 30 s samples with repeated
  timestamps credits 30 s per duplicate.
- **Callers:** StrandCore `CardioLoadPricing.swift:378`; StrandCore `WorkoutPhysiology.zoneMinutes`
  (`WorkoutPhysiology.swift:43`), reached by Android through NoopCoreJNI `CoreCoachData.swift:118` and
  `CoreTrainingSession.swift:91`; macOS/iOS `Strand/Screens/LiveWorkoutZonesPage.swift:23`.
- **Fix:** cap each gap at a fixed maximum (reuse `StrainScorer.maxSampleGapMin`, 2 min), credit 0 to a
  zero gap, and credit the last sample `min(median, cap)`. Test: the 15 min @1 s + 45 min @30 s session
  must give ~60 min total.
- **Stored values:** no. Both StrandCore paths are readouts: `CardioLoadPricing.sessionZoneMinutes`
  returns a `CardioZoneSplit` for the Cardio screen (`Strand/Screens/CardioModel.swift:76`, NoopCoreJNI
  `CoreTrainingReports.swift:189`) and `WorkoutPhysiology.zoneMinutes` feeds the workout pages; neither is
  written to the store. `Analysis migration required: no`.
- **Android:** affected through NoopCoreJNI (zone minutes in the coach, training-session and training-report screens).
  The Kotlin twin `android/app/src/main/java/com/noop/analytics/HrZones.kt:175` has the same median cap
  and should be fixed in the same change or removed if nothing reads it any more.

## 3. CyclePhaseEngine splits a luteal run at a missing night (confirmed in the engine; input plausible)

- **Where:** `Packages/StrandAnalytics/Sources/StrandAnalytics/CyclePhaseEngine.swift:159-169`.
- **What:** a night with no fused value is flagged `elevated = false` (`:161`), and an onset is any
  elevated night whose predecessor is not elevated (`:168`). One missing night in the middle of a luteal
  run therefore ends that run and starts a new one, so the night after the gap is recorded as a second
  temperature-shift onset.
- **Failure scenario:** `Strand/Data/CycleReading.swift:124-155` appends one `Night` per `DailyMetric`
  row, including rows with no temperature (strap off, charging). Three 28-day cycles, each with one
  missing night six days into the luteal phase: onsets fall at days 0, 6, 28, 34, 56, 62. Gaps are
  6, 22, 6, 22, 6; sorted 6, 6, 6, 22, 22, median 6 (`median`, `:303`), below `minCycleDays` (21), so
  `cycleLength` is nil (`:189`): confidence stays "building", no cycle-day band in temperature-only mode
  and no next-period window, after three clean cycles. The chart gets two shift markers per cycle. And
  the phase is measured from the split onset (`:233-237`): the first night after the gap is within
  `periOvulatoryHalfWidth` of the "new" onset and reads peri-ovulatory in the middle of the luteal phase.
- **Fix:** carry the last non-nil state across nil nights: compute onsets over the non-nil nights only
  (`elevated[i] && !previousNonNilElevated`), and treat a gap of more than N nights (e.g. 3) as a real
  break. Test: a luteal run with one nil night produces one onset.
- **Stored values:** no (computed for display at read time). `Analysis migration required: no`.
- **Android:** not verified. The audit did not find a NoopCoreJNI entry for the cycle engine; if Android
  has its own cycle screen, check whether it calls the core or a Kotlin copy.

## 4. JournalEffectEngine picks the best lag before the FDR family, so the multiple-lag search is uncorrected (plausible)

- **Where:** `Packages/StrandAnalytics/Sources/StrandAnalytics/JournalEffectEngine.swift:140-150`;
  `if best == nil || e.pApprox < best!.effect.pApprox { best = (lag, e) }` at `:143`.
- **What:** each behaviour/outcome pair is tested at several lags, the lag with the smallest p is kept, and
  only that one p enters the Benjamini-Hochberg family (`SignificanceRule.fdrQ = 0.10`). The minimum of k
  p-values is not uniform under the null; with k lags the chance of a "significant" minimum is roughly k
  times the nominal rate. `EffectRanker` puts every lag into its family, so the two engines apply
  different strictness to the same question.
- **Failure scenario:** a behaviour with no real effect, tested at 3 lags: the smallest of three null
  p-values falls under 0.05 about 14% of the time instead of 5%, so with dozens of journal tags the
  "What works" list gains false positives that the BH step was meant to keep out.
- **Fix:** either add every lag's p to the family (as `EffectRanker` does) and report the best surviving
  lag, or Bonferroni-adjust the chosen p by the number of lags tried (`min(1, p * lagCount)`) before BH.
  Test: a pure-noise fixture over many seeds keeps the false discovery rate near q.
- **Stored values:** yes (`behaviourEffect` p/q/stage). `Analysis migration required: yes` (rides AI-40).
- **Android:** affected through NoopCoreJNI, same as finding 1.

## 5. GoalMilestones projects an arrival date in the past after an overshoot (plausible)

- **Where:** `Packages/StrandAnalytics/Sources/StrandAnalytics/GoalMilestones.swift:186-197`.
- **What:** the guard checks that the rate points toward the goal and that `remaining != 0`, but not that
  `remaining` itself still points toward the goal. Once the current value has passed the target while the
  trend continues the same way, `remaining = target - current` has the opposite sign to `rate`, and
  `daysToTarget = remaining / rate` is negative.
- **Failure scenario:** weight-loss goal, target 75 kg, current 74 kg, rate -0.05 kg/day
  (`towardGoal = -1`, `movingTowardGoal = true`). `remaining = +1`, `daysToTarget = -20`, so
  `projectedDate` is 20 days ago and `daysLate` is negative (or a past date reads as "ahead"); the reader
  shows an arrival date that already passed instead of "reached".
- **Callers:** `Strand/AI/GoalTrackingEngine.swift:268`, `Strand/AI/LongTermGoalReader.swift:359`.
- **Fix:** before projecting, `if remaining * towardGoal <= 0` return the reached/ahead course with no
  projected date. Test: an overshoot case returns `projectedDate == nil` and verdict `.ahead`.
- **Stored values:** no (computed on read). `Analysis migration required: no`.
- **Android:** not through NoopCoreJNI as far as the audit found (the callers are app-target Swift);
  unverified whether Android has a Kotlin goal projection with the same guard.

## 6. HRVFreqDomain builds the tachogram time axis from cleaned intervals only (plausible, low)

- **Where:** `Packages/StrandAnalytics/Sources/StrandAnalytics/HRVFreqDomain.swift:103-115`.
- **What:** beat times are the running sum of the **cleaned** R-R series. When `HRVAnalyzer.cleanRR`
  drops an ectopic or artefact beat, its interval disappears from the time axis too, so every later beat
  is placed earlier than it occurred. The Lomb-Scargle periodogram exists to handle uneven sampling, so
  the correct input is the real beat times with the bad beats removed, not a compressed axis.
- **Failure scenario:** a 5-minute record where 10% of beats are rejected: the time axis is ~10% short,
  every spectral component is shifted up by ~10%, and power near the 0.15 Hz LF/HF border moves into HF,
  raising HF and lowering LF/HF.
- **Fix:** compute times from the cumulative sum of the **raw** intervals, then keep only the indices
  `cleanRR` accepted (needs `cleanRR` to return indices or a mask). Test: inject a pure 0.1 Hz modulation,
  drop 10% of beats, and assert the peak stays in LF.
- **Only caller:** `Strand/Screens/StressView.swift:246` (display).
- **Stored values:** no. `Analysis migration required: no`.
- **Android:** not via NoopCoreJNI as far as the audit found; unverified whether a Kotlin twin exists.

---

## Checked and found no concrete bug

RecoveryScorer, ChargeDrivers, Baselines, StrainScorer, AnalyticsMemo, TrainingLoad, WeightTracker,
BedtimeRegularity, SleepTimingConsistency, LocalDayWindows (24-hour day is the documented decision #2517),
EffortRestingHR, CorrelationEngine, EffectRanker, SignificanceRule, BehaviorInsights, StepsEstimateEngine,
WorkoutHeartRateFill, MetricDetailTrend, DayHeartSummary, HeartRateColorScale, WhatChanged, WhatWorksFeed,
ReadinessEngine, HeartRateRecovery, ActivityCandidates, SedentaryDetector, BatteryEstimator,
StrengthProgress, DayOwnerResolver, DayCycle (DayCycleResolver), and the AnalyticsEngine rest composite,
sleep need and `analyzeDay` windows.
