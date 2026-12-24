# Bug hunt: Packages/WhoopStore (2026-12-08)

Read-only audit of `Packages/WhoopStore` on the 13.1 branch (head `8e2b66c82`, migrations through v99). Swift is
not installed in this session, so every finding comes from reading the code and following the path end to end.
Nothing in the package was edited and nothing was committed.

Duplicate check: `git log --oneline -300 -- Packages/WhoopStore` (shallow, 141 commits) and the merge bodies of
the 2026-11-30 fix rounds (`29f0d5c` core-fix-b, `b22eb38` core-fix-c, `4119d05`, `a0894cc`). The following
were already fixed and are not repeated here:
- the v99 workoutRecording FK cascade
- activation of an unknown strap id
- sibling-adoption units, servings and optional columns
- raw outbox chunking
- NaN gravity
- 2^53 integers
- manual nap rescore
- secondary muscles
- HR fill deletion
- removed-import marks deleted together with the import

Four findings follow. None of them loses raw strap samples. Finding 3 drops at most one day of derived history
per strap, once, during the one-time Android Room-to-core conversion. The others write wrong values or bring
back data the wearer removed.

---

## 1. Sibling-store adoption dates rows with the device calendar, not the Gregorian calendar

- **Where:** `Packages/WhoopStore/Sources/WhoopStore/SiblingStoreAdoption.swift:157-163` (`noon(of:)`).
  - Callers: line 219 (food `loggedAt`) and line 292 (weigh-in `takenAt`).
- **Status:** confirmed (by reading).
- **Code:** `Calendar.current.date(from: components)` with `year/month/day` taken from a `yyyy-MM-dd` key.
  `Calendar.current` is whatever calendar the wearer's region uses.
  - Thailand defaults to the Buddhist calendar, and Japanese can be set as the calendar.
  - On those devices the year 2026 is read as a year of that calendar:
    - Buddhist 2026 is 1483 CE.
    - Japanese (current era, Reiwa) 2026 is 4043 CE.
  - The helper right below it, `localDay(_:)` (line 166), pins `Calendar(identifier: .gregorian)`. The two
    helpers in one file disagree.
- **Failure scenario:** an iPhone with region Thailand (Buddhist calendar) opens a sibling-app store.
  - A food row whose `logEntry.start` is NULL is stored with `day = "2026-03-01"` but
    `loggedAt` about -15.6e9 (year 1483).
  - A day-log weigh-in with no `start` gets the same treatment in `bodyWeightEntry.takenAt`.
  - Effects:
    - The `day` column is right, so the day's food totals are correct.
    - Every reader that orders or windows by `loggedAt` or `takenAt` is wrong.
    - `reprojectWeightCells` picks the latest weigh-in of a day by `takenAt DESC`. An adopted weigh-in dated
      1483 therefore always loses to any other weigh-in that day. One dated 4043 (Japanese calendar) always
      wins, even over a later real weigh-in.
    - A takenAt in the year 4043 also falls outside every "from..to" read window.
    - Food entries sort and time-of-day classify (late meal) from the wrong instant.
- **Fix:** in `noon(of:)`, use `var cal = Calendar(identifier: .gregorian); cal.timeZone = .current`. This is the
  same construction the store uses for day keys (`gregorianForDayKeys`).
- **Migration or rebuild:** stores already adopted keep the bad instants. This is a repair of stored inputs, not
  a derivation, so it goes in `AnalysisRecipe.legacyRepairs` (or behind its own cursor) with a regression test.
  The repair:
  - It is idempotent.
  - For `foodLogEntry` and `bodyWeightEntry` rows with `id LIKE 'sibling-%'` whose instant is not within ±14 h
    of the local Gregorian noon of their own `day`, it rewrites the instant to that noon.
  - Then it re-banks and re-projects the touched days (`rebankFoodLogDay`, `reprojectWeightCells`).

  No recipe bump is needed beyond that.
- **Android impact:** none in practice. Only stores written by the sibling Apple app match `isSiblingStore`. The
  code is shared, so the fix applies to both platforms anyway.

## 2. A sibling adoption that stops part way overwrites the wearer's edits on the next open

- **Where:** `SiblingStoreAdoption.swift:190-371`, called as `_ = try? await adoptSiblingStoreDataIfNeeded()`
  from `WhoopStore.swift:141`.
  - The writers it uses:
    - `saveFoodLogEntries`, `INSERT OR REPLACE` (`FoodLogStore.swift:265`)
    - `saveCustomFood`, `INSERT OR REPLACE` (`FoodLogStore.swift:428`)
    - `setFoodFavourite`, `INSERT OR REPLACE` (`FoodLogStore.swift:536`)
    - `upsertBodyWeights`, `ON CONFLICT ... DO UPDATE SET weightKg = excluded.weightKg ...`
      (`BodyWeightStore.swift:210-221`)
- **Status:** plausible. The mechanism is certain; it needs an interrupted first run.
- **Code:** the copy is many separate write transactions:
  - one for all food entries
  - one per custom food
  - one per favourite
  - one for the weigh-ins
  - one for the journal
  - one per effort rating

  `noopai:siblingStoreAdoption` is written only at the very end (line 360-369). The header (line 23) promises
  "Nothing is ever deleted, an existing row always wins". The `idPrefix` comment (line 47) says a second run
  "meets its own rows". But three of the four writers it calls replace an existing row rather than skip it.
- **Failure scenario:**
  - The first open of a large sibling store copies the food entries, then stops. Examples:
    - the process is killed during a slow first launch
    - `SQLITE_BUSY` after the 5 s `busyMode` timeout while a widget or watch extension holds the write lock
    - any throw in a later section

    `try?` swallows the error and the store opens with the food entries already visible.
  - The wearer deletes a copied entry `sibling-123`, corrects its grams, edits a copied custom food,
    unfavourites a copied food, or deletes or corrects a copied weigh-in.
  - On the next open the adoption runs again from the top, and:
    - `INSERT OR REPLACE` restores the deleted entry and reverts the grams, then re-banks the day's totals
    - the custom food reverts
    - the favourite returns
    - the weigh-in comes back with its original `weightKg`

    If a later section fails on every open, this repeats on every launch.
- **Fix:** do any one of these:
  - make each section skip rows that already exist (`INSERT OR IGNORE`, or a `WHERE NOT EXISTS (SELECT 1 ... id = ?)`
    pre-filter on the `sibling-` ids before calling the shared writers)
  - write a per-section done cursor inside the same transaction as that section
  - run the whole copy in one `syncWrite`

  The first option also makes the header comment true.
- **Migration or rebuild:** none.
- **Android impact:** none in practice (sibling stores are Apple-side), and the code is shared.

## 3. Converting a Room store drops the computed day before the first raw sample east of UTC

- **Where:** `Packages/WhoopStore/Sources/WhoopStore/RoomStoreAdoption.swift:168-177` (`copyRoomTable`),
  together with `rawStartByStrap` (line 132).
- **Status:** confirmed mechanism. The data loss needs a Room computed row on that boundary day.
- **Code:** for the day-keyed computed tables (`dailyMetric`, `metricSeries`, `scoreInputProvenance` under
  `<strap>-noop`), a row is kept only when `r.day < date(<first raw hrSample second>, 'unixepoch')`.
  - That right-hand side is a UTC date.
  - `r.day` is a local `yyyy-MM-dd` key.
  - The epoch-keyed tables (`sleepSession`, `workout`, `liveSession`) compare seconds and are fine.
- **Failure scenario:** an Android wearer in Sydney (UTC+11).
  - Their Room store's first `hrSample` for the strap is 2025-03-02 07:00 local, which is 2025-03-01 20:00Z.
  - The cutoff is therefore `'2025-03-01'`. Kotlin's computed rows for local day `2025-03-01` fail
    `'2025-03-01' < '2025-03-01'` and are not copied.
  - Local 2025-03-01 has no raw samples, so the rebuild never recreates that day: it scores every day with raw
    strap data, and the Room adoption reset the recipe to 0.
  - That day's recovery, strain, sleep figures, metric series and provenance are gone from the converted store.
  - It happens whenever the first raw second falls before local midnight plus the offset. That is common, because
    a strap's first sync usually starts at night.
  - West of UTC the error goes the other way: one day too many is kept, and the rebuild overwrites it. That
    direction is harmless.
  - The code expects computed history to predate raw data ("A computed row whose strap has raw data is kept only
    before that data starts"), for example after Android trimmed raw samples. The boundary day is the one it gets
    wrong.
- **Fix:** compute the cutoff day key in Swift with the store's local Gregorian day-key formatter and bind it as an
  argument, for example `r.day < ?` with `dayKey(firstRawTs)`. Do not use SQLite `'localtime'`, which depends on
  the process time zone under JNI.
- **Migration or rebuild:** prospective fix only. For stores already converted, an optional idempotent repair can
  copy the missing boundary-day rows with `INSERT OR IGNORE` from the kept Room file while it still exists
  (`CoreRoomAdoption.kt` keeps it for a limited time). No recipe bump.
- **Android impact:** yes. This is the Android path. Both callers are Android-side:
  - `store.adoptRoom` (`NoopCoreJNI/.../CoreCall.swift:256`), the one-time Room-to-core move of a live install
  - `CoreBackup` (`.../CoreBackup.swift:80`), restore of an Android `.noopbak`

  iOS only meets it when restoring an Android backup.

## 4. A serial-identity adoption moves score provenance but leaves its `sourceId` on the retired id

- **Where:** `Packages/WhoopStore/Sources/WhoopStore/DeviceRegistryStore.swift:357-361`
  (`adoptSerialIdentity`) and `:375-385` (`reKeyDeviceData`).
- **Status:** plausible, low.
- **Code:**
  - Both loops move `scoreInputProvenance.deviceId` (it is in `deviceScopedTables`) for the id and its `-noop`
    sibling, then delete the old `pairedDevice` and `device` rows.
  - Neither moves `scoreInputProvenance.sourceId`, which names the physical source.
  - The fold path does: `WhoopRowFold.retire` (`WhoopRowFold.swift:220-224`) runs
    `UPDATE scoreInputProvenance SET sourceId = canonical WHERE sourceId = source`, with the comment "provenance
    names the source a computed day came from, so it must point at a live id".
  - `deleteAllData` (line 301) also deletes by `sourceId`.
- **Failure scenario:**
  - A provisional strap id `P` is re-pointed to its serial id `S` (`BLEManager.swift:6153`,
    `SourceCoordinator.swift:491`, Android `SourceCoordinator.kt:675` via `device.reKey`).
  - Provenance rows become `(S-noop, day, recovery, sourceId = P)`.
  - `markAnalysisDeviceChanged` rescores days that still have raw data. Days with no raw data left, or with
    imported inputs, keep `sourceId = P`.
  - `scoreInputSource` then returns an id with no registry row. Readers: `Repository.swift:2834`; Android
    `HealthScreen.kt:704/2826`, `AppViewModel.kt:174`, `IntelligencePersistence.kt:160`. The score's source
    reads as unknown.
  - A later `deleteAllData(deviceId: S)` misses those rows in its `sourceId` pass.
- **Fix:** in both loops, also run `UPDATE scoreInputProvenance SET sourceId = ? WHERE sourceId = ?` for each id
  shape, the same statement `retire` uses. Add a test beside the existing `deviceScopedTables` coverage test.
- **Migration or rebuild:** none needed. A one-off repair could re-point any `sourceId` that has no `pairedDevice`
  row and whose `deviceId` belongs to a live strap, but the value is display-only.
- **Android impact:** yes. Android reaches the same code through `device.reKey` and `adoptSerialIdentity`.

---

## Checked and not reported

- **Unscoped `DELETE FROM trainingSessionLoad WHERE startTs = ?`** (`RemovedImportStore.swift:26`,
  `HealthSyncStore.swift:191`). It also clears other sources' loads at the same second, but the table is a
  derived cache that is recomputed on the next read pass. No data loss.
- **Same-instant re-key in body-weight and lab upserts** (`BodyWeightStore.swift:216`, `LabMarkerStore.swift:133`,
  `day = excluded.day` without re-projecting the old day). It only triggers when the same `(deviceId, takenAt,
  source)` arrives with a different local day. The callers mint fresh instants (`logWeight`) or derive the instant
  from the day (`LabBookFormat.noonEpoch`), so it needs a 12-hour-plus time zone change between identical
  re-imports. Dropped as not concrete.
- **Android `CoreWhoopDao.upsertSleepSessions`** (`CoreWhoopDao.kt:34`) overwrites `userEdited` and the bounds
  unconditionally. Every import caller goes through `WhoopRepository.upsertSleepSessions`, which guards with
  `SleepSessionUpsertPolicy.merge` in one transaction. The raw DAO call is reached only by edit and undo, which
  intend to overwrite. Sound.
- **`RebuildStep.journalEffects`** was inserted before `publish` after `testing-latest` (Dec 4) shipped AI-40
  without it. Testers' stores are already at recipe 40, so the rebuild step will not run for them. However,
  `JournalEffectsPass` also runs from the daily pass over "all days" whenever its input fingerprint changes, so the
  table fills on its own. `firstOwedStep` handles a shifted position correctly for the same target. No action.
- **`removeImportedWorkout`** leaves `workoutEnergySource` and `workoutSourceMetadata` rows for the removed start.
  The `removedImport` trigger (v97) blocks the session from coming back, so those rows are orphaned. They are not
  read as a live workout.

Areas read and found sound:
- migrations v90-v99, including the v97 `RAISE(IGNORE)` trigger, the v98 journal tables and the v99 FK rebuild
- `MetricsCache.upsertSleepSessions`: userEdited preservation, the richness guard, and the `replacing:` argument
  used only by `SleepNightEdit.restore`
- `WhoopRowFold`: chunked folds and provenance retire
- `StreamStore`, `TimestampHeal`, `AnalysisInputRevision`, `DayScanFingerprint`, `Cursors`, `RawOutbox`
- `BackupSettings`, `BackupSnapshot`, `LiveDatabaseCopy`, `UpstreamMigrationBridge`
- `JournalEventStore` (externalId dedup)
- `FoodLogStore`, `MetricSeriesStore`, `ScoreInputProvenanceStore`, `ActivityCandidateStore`
- `SleepSessionDedup`, `WorkoutRecordingStore`, `HealthImportSnapshotStore`
- `EcgReadingStore`, `PlannedDayStore`, `NativeTrainingStore`, `TrainingProgramStore`, `HostInputLanes`
- `HealthSyncStore` deletion triggers: a UTC-midnight `strftime('%s', day)` still overlaps the local day

Analysis migration required, if the fixes land:
- Finding 1: no recipe bump; one stored-input repair in `legacyRepairs`.
- Findings 2 to 4: no.
