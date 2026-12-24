# Bug hunt: StrandImport and NoopCoreJNI (2026-12-08)

Read-only audit, reasoned from source (no Swift toolchain in this session). This report leaves out what
`docs/fork/code-health/`, the recent `git log` and `docs/fork/STATE.md` already cover:
- Apple Health kJ is fixed in `AppleHealthAggregator.energyKcal`.
- Bridge integers above 2^53 are fixed in a0894cc.
- Already-misread import rows are not repaired, per the open decision in STATE.

Every finding names a concrete input and the wrong result it produces. The analysis recipe on `main` is
AI-40, which has not shipped yet, so any analysis change below rides on it.

---

## 1. Oura/Fitbit/Garmin and Xiaomi imports store sleep efficiency as 0-100 in a 0-1 column (CONFIRMED)

**Where**
- `Packages/NoopCoreJNI/Sources/NoopCore/Shared/WearableImporter.swift`
  - line 33 (`d.efficiencyPct ?? sleepEfficiency(...)`)
  - line 67 (`s.efficiencyPct ?? efficiency(segs:...)`)
  - lines 122-139: both helpers return `min(100, ... * 100)`
- `Packages/NoopCoreJNI/Sources/NoopCore/Shared/XiaomiImporter.swift`
  - line 30 and line 62
  - lines 124-141, the same helpers

**Scenario.** An Oura export day with `efficiency: 92` is written as `dailyMetric.efficiency = 92` and
`sleepSession.efficiency = 92`. The same happens for:
- a Fitbit `efficiency` of 92 (the parser tests assert 92);
- a Garmin day computed by the fallback, for example 420 min asleep and 30 min awake, giving 93.3;
- every Xiaomi day and session.

The column holds a fraction, though:
- `WhoopImporter` and `OuraApiParser.swift:58` divide by 100.
- The v26 migration healed rows above 1.5 once and only once.
- `DailyAnalysis.swift:4966` discards any value outside (0, 1] and substitutes 0.9.
- `MetricResolver.swift:350` tolerates values above 1.5 on one read path only.

So for every imported night of these brands, NOOP's sleep analysis uses a constant 0.9 instead of the
real efficiency, and any reader without the tolerance shows 9200 %. New imports keep producing rows that
v26 would have healed. Since Android imports go through `CoreImport` kind "wearable" / "xiaomi", it shares
the bug.

**Fix**
- At the write boundary, store `pct / 100`, and make the helpers return a fraction (`min(1, ...)`).
- Add an idempotent repair of the stored inputs to `AnalysisRecipe.legacyRepairs`:
  `efficiency > 1.5 → efficiency / 100` on `dailyMetric` and `sleepSession`, for deviceId in
  `oura-import`, `fitbit-import`, `garmin-import` and `xiaomi-band`.
- Add a regression test that imports the Oura/Fitbit/Xiaomi fixtures and asserts a value ≤ 1.

**Analysis migration required: yes.** It rides on the unshipped AI-40; the repair is a legacyRepairs entry.

**Platforms:** iOS, macOS, watchOS (reads), Android.

---

## 2. Swift nutrition CSV keeps only the last meal of a day and stores pounds as kg (CONFIRMED, diverges from Kotlin)

**Where**
- `Packages/StrandImport/Sources/StrandImport/NutritionCsvImport.swift:160-171` (duplicate day:
  "later non-nil fields overwrite earlier ones")
- `Packages/StrandImport/Sources/StrandImport/NutritionCsvImport.swift:140` (weight column with no unit
  handling)
- Kotlin twin, which does it right: `android/app/src/main/java/com/noop/ingest/NutritionCsvImporter.kt`
  lines 199-224 (sums intake, converts lb at line 221)

**Scenario**
- A MyFitnessPal export has one row per meal:

  ```
  Date,Meal,Calories,...
  2026-06-01,Breakfast,450
  2026-06-01,Lunch,800
  2026-06-01,Dinner,770
  2026-06-01,Snacks,180
  ```

  iOS/macOS store `calories_in = 180` for 2026-06-01. Android stores 2200, and so should iOS.
- A file with a `Weight (lbs)` column holding 180 is stored by iOS as `weight = 180` (kg); Android stores
  81.6.

The same file therefore gives two different histories, and the Swift one is wrong. The Swift resolver also
lacks Kotlin's `goal` exclusion: a "Calories Goal" column that sits before "Calories" can bind.

**Fix**
- Mirror Kotlin: sum the intake fields per day, keep the last weight, convert headers ending in
  `_lb`/`_lbs` or containing `pound`, and exclude `goal`.
- Better still, per the fork rule "logic lives in the core", move one implementation into `StrandImport`
  and call it from both platforms.

**Analysis migration required: no.** Stored inputs are corrected only by re-import; nothing derived is
rescored.

**Platforms:** iOS and macOS (wrong values); Android correct.

---

## 3. "Energy (kJ)" nutrition column is stored as kcal (PLAUSIBLE)

**Where**
- `Packages/StrandImport/Sources/StrandImport/NutritionCsvImport.swift:128-131`
- `android/app/src/main/java/com/noop/ingest/NutritionCsvImporter.kt:149-154`

**Scenario.** A Cronometer or MyFitnessPal export set to kilojoules has the header `Energy (kJ)`, which
normalizes to `energy_kj`. It binds through `contains "energy"`, so a value of 8400 kJ is stored as
`calories_in = 8400` kcal, 4.184 times too high. No "kj" check exists on either side.

**Fix**
- Detect `kj` / `kilojoule` in the bound header and divide by 4.184, the way the weight column handles lb.
- Add a test with a `Energy (kJ)` fixture on both platforms.

**Analysis migration required: no.**

**Platforms:** iOS, macOS, Android.

---

## 4. Slash dates in a day-first file are read month-first row by row (CONFIRMED misread)

**Where**
- `Packages/StrandImport/Sources/StrandImport/LabMarkerCsvImport.swift:464-478` (`canonicalDay`:
  `a > 12 ? (b, a) : (a, b)`)
- Kotlin twins:
  - `android/app/src/main/java/com/noop/ingest/LabMarkerCsvImport.kt:588`
  - `android/app/src/main/java/com/noop/ingest/NutritionCsvImporter.kt:265-266`

**Scenario.** A UK lab or nutrition CSV holds the rows `15/04/2026` and `03/04/2026`:
- The first row proves the file is day-first and is stored as 2026-04-15.
- The second is still stored as 2026-03-04, a month earlier than the real 2026-04-03.

Every row with a day ≤ 12 lands on the wrong date, and nothing is rejected.

The month-first default for a single ambiguous file is a documented choice. Deciding per row, against
evidence elsewhere in the same file, is the bug.

**Fix**
- Make one pass over the date column first. If any row has a first component > 12 and no row has a second
  component > 12, the file is day-first. If both happen, the file is mixed: fail loudly.
- Then parse every row with that one order.
- Share the helper between the lab and nutrition importers, and put the twin into the core.

**Analysis migration required: no.**

**Platforms:** iOS, macOS, Android.

---

## 5. Unbounded `Int(x.rounded())` on imported heart rates can trap (PLAUSIBLE crash)

**Where**
- `Strand/Data/WhoopImporter.swift:80, 228-229` (also compiled into NoopCoreJNI through `Shared/`)
- `Packages/NoopCoreJNI/Sources/NoopCore/Shared/AppleHealthImport.swift:46-48, 61, 83-84`
- `AppleHealthImporter.handleRecord` parses with `Double(String)`, which accepts `nan`, `inf` and `1e400`.

**Scenario**
- A WHOOP `workouts.csv` row with `Average HR (bpm)` = `1e20` passes `double()`, which only checks that
  the value is finite. `Int(1e20.rounded())` is then a Swift runtime trap.
- On Android that trap kills the whole process from inside JNI, with no Kotlin exception to catch.
- The same holds for an Apple Health record with `value="nan"` reaching `restingHr`/`avgHr`.

Real exports rarely contain these values, but a corrupted or hand-edited file is enough, and the import then
fails as a crash rather than as a skipped row. `importInt` (`CSVParsing.swift:442-444`) already exists for
exactly this.

**Fix**
- Route these conversions through `importInt` (finite, within range) or a bounded HR clamp (for example
  20-260, else nil).
- In `handleRecord`, reject non-finite values.

**Analysis migration required: no.**

**Platforms:** iOS, macOS, Android (where it is a process crash).

---

## 6. Apple Health body mass in stone is stored as kg (PLAUSIBLE)

**Where:** `Packages/StrandImport/Sources/StrandImport/AppleHealthAggregator.swift:140-143`
(`unitLooksLikePounds` only knows lb).

**Scenario.** A UK user's `HKQuantityTypeIdentifierBodyMass` record with `unit="st"` and `value="12.5"` is
stored as 12.5 kg instead of 79.4 kg. The same applies to `LeanBodyMass`.

**Fix**
- Handle `st` (× 6.35029318).
- Preferably whitelist the known units (`kg`, `g`, `lb`, `st`) and drop records with any other unit rather
  than guessing kg.

**Analysis migration required: no** (an input repair by re-import only).

**Platforms:** iOS, macOS, Android (shared core).

---

## 7. Fitbit day rollup can take a nap instead of the main sleep (PLAUSIBLE)

**Where:** `Packages/StrandImport/Sources/StrandImport/FitbitExportParser.swift:30-42`. The first log for a
`dateOfSleep` wins, and `isMainSleep` is ignored.

**Scenario.** In a Takeout `sleep-*.json`, a 40-minute nap log (`isMainSleep: false`) appears before the
7-hour main log for the same `dateOfSleep`. The day then gets:
- `totalSleepMin = 40`;
- the nap's stage minutes;
- the nap's efficiency.

The main night is only kept as a session. Ordering in Takeout files is not guaranteed.

**Fix:** prefer the `isMainSleep == true` log per day, falling back to the longest log; never take the first
one.

**Analysis migration required: no.** This is the import mapping, and re-import corrects it.

**Platforms:** iOS, macOS, Android.

---

## 8. Hevy CSV accepts only month-first slash dates (PLAUSIBLE)

**Where:** `Packages/StrandImport/Sources/StrandImport/LiftingImporter.swift:539` (`hevyPatterns` has
`MM/dd/yyyy HH:mm:ss` only).

**Scenario.** A Hevy export from a device set to a day-first locale writes `06/01/2024 17:39:00` for
6 January:
- It is stored as a workout on 1 June.
- Rows with a day of 13 or later fail to parse and are dropped silently, so roughly half the history goes
  missing.

**Fix:** apply the same per-file order inference as in finding 4 before choosing the pattern.

**Analysis migration required: no.**

**Platforms:** iOS, macOS, Android.

---

## 9. Shared mutable DateFormatters across concurrent bridge calls (PLAUSIBLE, low)

**Where**
- `Packages/StrandImport/Sources/StrandImport/CSVParsing.swift:565-571`: `WhoopTime.parse` sets
  `timeZone` on a static `plainFormatter`, then parses.
- `Packages/StrandImport/Sources/StrandImport/LiftingImporter.swift:528-549` (`hevyFormatter`).
- Fitbit's `altFormatter`.

All of them rely on the assumption that "imports run single-threaded".

**Scenario.** On Android, every `SwiftCore.call` runs its own `Task.detached`. Two imports at once (for
example a WHOOP CSV with `Timezone = UTC-05:00` and a GPX at offset 0) can interleave the `timeZone` set
with the `date(from:)` read. One file's timestamps then shift by the other file's offset, by hours.

**Fix:** use a formatter per call, or one per (pattern, offset) under a lock; or parse with an
`ISO8601FormatStyle` value type.

**Analysis migration required: no.**

**Platforms:** Android mostly; iOS when two imports overlap.

---

## 10. Xiaomi local-time addition can overflow (PLAUSIBLE, low)

**Where:** `Packages/StrandImport/Sources/StrandImport/XiaomiBandImporter.swift:291` (`time + zoneOffset`;
only the offset is bounded).

**Scenario.** A corrupted Gadgetbridge/Zepp DB row with `TIMESTAMP` near `Int.max` traps on the addition,
which aborts the process on Android.

**Fix:** use `addingReportingOverflow`, or reject timestamps outside a sane window (2010 to now + 1 day).

**Analysis migration required: no.**

**Platforms:** iOS, macOS, Android.

---

## Checked and dropped (no concrete failure)

**JNI layer**
- String conversions: ART's `GetStringUTFChars`/`NewStringUTF` round-trip supplementary characters (emoji)
  correctly.
- Null guards in `cjni.c`/`JNIExports.swift` are present.
- Bridge integers are correct after a0894cc.
- `CoreDefaults` is locked.

**Main-thread deadlock (semaphore bridge plus `@MainActor` CoreCall operations).** Every caller of
`CoreShadow.ensureStarted`/`openStore` that was checked runs on `Dispatchers.IO` or a worker:
- `AppViewModel` 3764/3793/3823
- `WhoopBleClient` 7885
- `CoreRead.kt:100`
- `CoreAnalysisMaintenance`

The KDoc says "call off the main thread". No concrete main-thread caller was found.

**`CoreRead.json` returning `"null"` for a non-finite Double:** no concrete NaN producer was found.

**`ShadowSession.start` check-then-open race:** callers serialize through `synchronized(CoreShadow)`.

**Other suspicions that did not hold**
- WHOOP re-import wiping the journal: the native journal deviceId differs.
- WHOOP-imported workouts colliding with manual ones: they are offset by 1 s.
- Momentum NaN arguments: guarded by `isFinite`.

---

Summary
1. CONFIRMED (iOS+Android): the Oura/Fitbit/Garmin and Xiaomi importers store sleep efficiency as 0-100 in the 0-1 column. Analysis then falls back to 0.9 for every imported night. Fix the scale and add a legacyRepairs entry riding on AI-40 (analysis migration yes).
2. CONFIRMED (iOS/macOS): the Swift nutrition CSV keeps only the last meal per day and stores lb as kg, while the Kotlin twin sums and converts. Move one implementation into the core.
3. CONFIRMED (both platforms): lab and nutrition slash dates are decided per row, so a day-first file stores every day ≤ 12 a month off. Infer the order once per file. A Hevy day-first export has the same problem (plausible).
4. PLAUSIBLE: kJ nutrition columns are read as kcal, Apple Health stone is stored as kg, and a Fitbit nap can win the day rollup over the main sleep.
5. PLAUSIBLE crashes and races: unbounded `Int(rounded())` on imported HR and a Xiaomi timestamp overflow can trap the process, which on Android happens inside JNI. Shared static DateFormatters can race across concurrent bridge imports. No JNI lifetime, width or null bug was found.
