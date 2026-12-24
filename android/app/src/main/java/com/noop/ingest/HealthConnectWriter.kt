package com.noop.ingest

import kotlinx.coroutines.sync.withLock

import android.content.Context
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.DistanceRecord
import androidx.health.connect.client.records.ExerciseRoute
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.HeartRateVariabilityRmssdRecord
import androidx.health.connect.client.records.OxygenSaturationRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.RespiratoryRateRecord
import androidx.health.connect.client.records.RestingHeartRateRecord
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.Vo2MaxRecord
import androidx.health.connect.client.records.WeightRecord
import androidx.health.connect.client.units.Mass
import com.noop.core.CoreHealthWrite
import com.noop.data.MetricSeriesRow
import androidx.health.connect.client.records.metadata.Metadata
import androidx.health.connect.client.units.Length
import androidx.health.connect.client.units.Percentage
import com.noop.data.WhoopRepository
import com.noop.data.WorkoutRow
import com.noop.location.RoutePoint
import com.noop.location.RoutePointStore
import com.noop.ui.NoopPrefs
import com.noop.ui.ProfileStore
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import kotlin.reflect.KClass

/** PII-safe category of a Health Connect writeback failure — a coarse reason, never a raw message. */
enum class WritebackFailure { PERMISSION_DENIED, REMOTE_ERROR }

/**
 * Outcome of a writeback attempt (#660): how many records landed, plus any per-concern failure
 * categories. Lets callers/UI distinguish "wrote 0 because nothing to share" from "wrote 0 because
 * the write FAILED" — the silent-zero the previous `Int` return couldn't express.
 */
data class WritebackResult(
    val written: Int,
    val failures: List<WritebackFailure>,
    /** Every record was written again, by request or by the daily repair ([HealthExportLedger.fullWriteDue]). */
    val fullWrite: Boolean = false,
    /** The core gave no plan for at least one concern, so that concern wrote every record (the writer's fallback). */
    val planMissed: Boolean = false,
) {
    val ok: Boolean get() = failures.isEmpty()

    /** PII-safe status code persisted for the UI — a permission failure outranks a generic one, since it
     *  needs a distinct "re-grant" action. Pure/testable; must equal the `NoopPrefs.HC_WB_*` constants. */
    val statusCode: String get() = when {
        WritebackFailure.PERMISSION_DENIED in failures -> "PERMISSION_DENIED"
        failures.isNotEmpty() -> "REMOTE_ERROR"
        else -> "OK"
    }

    companion object {
        /** HC unavailable / nothing attempted — benign, not a failure. */
        val UNAVAILABLE = WritebackResult(0, emptyList())
    }
}

/** Map a thrown write error to a PII-safe category; rethrow coroutine cancellation (never a "failure"). */
private fun Throwable.writebackCategory(): WritebackFailure {
    if (this is kotlin.coroutines.cancellation.CancellationException) throw this
    return if (this is SecurityException) WritebackFailure.PERMISSION_DENIED else WritebackFailure.REMOTE_ERROR
}

/**
 * OPT-IN writeback: pushes NOOP's on-device computed nightly metrics (resting HR, HRV RMSSD, sleep
 * SpO2, respiratory rate) INTO Health Connect, so other apps can see what the strap measured.
 * Inverse of [HealthConnectImporter]; default OFF (NoopPrefs.hcWriteback), toggled in Data Sources.
 *
 * Two deliberate scope limits:
 *  - **Computed days only** (`repo.days(computedDeviceId)`) — never imported ones. Echoing imported
 *    WHOOP-export or Health-Connect-sourced rows back into HC would duplicate another app's data
 *    (or loop our own import). What NOOP computed from the strap is genuinely ours to contribute.
 *  - **Idempotent by clientRecordId** (`noop-<metric>-<day>`): Health Connect does NOT auto-dedupe
 *    on re-insert the way HealthKit does — without a client id every 15-min recompute would stack
 *    duplicates. With it, HC upserts: same id + higher [Metadata.clientRecordVersion] replaces.
 *  - **Only what changed** ([HealthExportLedger], since 2026-11-26): the shared core's ledger leaves a record
 *    alone whose content Health Connect already holds and hands a changed one a revision above every earlier
 *    one, as Apple's `HealthSampleWriter` does for Apple Health.
 */
object HealthConnectWriter {

    /** How far back to write. Recomputation only ever touches recent nights; 60 days is generous. */
    private const val WINDOW_DAYS = 60L

    /** How far back strap steps are written: the same two weeks as on the iPhone. */
    private const val STEPS_WINDOW_DAYS = 14L

    private val RECORDS_BY_KIND: Map<String, List<KClass<out Record>>> = mapOf(
        CoreHealthWrite.VITALS to listOf(
            RestingHeartRateRecord::class, HeartRateVariabilityRmssdRecord::class,
            OxygenSaturationRecord::class, RespiratoryRateRecord::class,
        ),
        CoreHealthWrite.HEART_RATE to listOf(HeartRateRecord::class),
        CoreHealthWrite.SLEEP to listOf(SleepSessionRecord::class),
        CoreHealthWrite.STEPS to listOf(StepsRecord::class),
    )

    /** The write permissions [kinds] cannot do without. Workouts and weigh-ins ask for theirs on top and go
     *  without when declined; see [EXERCISE_PERMISSIONS] and [WEIGHT_PERMISSIONS]. */
    fun permissions(kinds: Set<String>): Set<String> =
        kinds.flatMap { RECORDS_BY_KIND[it].orEmpty() }.map { HealthPermission.getWritePermission(it) }.toSet()

    /** The one permission the steps switch asks for. */
    val STEPS_PERMISSIONS: Set<String> = permissions(setOf(CoreHealthWrite.STEPS))

    /**
     * #1677: exports are serialized. Three callers can start one - the post-sync hook in WhoopBleClient
     * and two in AppViewModel - with no uniqueness guard between them, so two could previously overlap on
     * the same external store. That is newly consequential now the writer keeps a ledger: both would read
     * the same `previous`, both would write their own result, and the loser's carried-forward retractions
     * would be forgotten, orphaning exactly the records this change exists to retract. Serializing also
     * stops two exports doing the same insert work twice.
     */
    private val exportMutex = kotlinx.coroutines.sync.Mutex()

    /**
     * Write the last [WINDOW_DAYS] of computed metrics. Returns a [WritebackResult] — the record
     * count PLUS any per-concern failure categories, so a revoked permission no longer looks like a
     * benign "wrote 0" (#660). Persists the outcome via [recordStatus] for the Data Sources UI.
     * Assumes [permissions] are granted (HC throws SecurityException otherwise — caught + categorized).
     *
     * [deviceId] must be the registry's ACTIVE strap id (SPINE / #814): a wizard-paired strap banks
     * rows under `whoop-<address>`, so a hardcoded legacy "my-whoop" id reads empty tables and
     * exports nothing.
     */
    suspend fun write(context: Context, repo: WhoopRepository, deviceId: String, everything: Boolean = false): WritebackResult =
        exportMutex.withLock { writeLocked(context, repo, deviceId, everything) }

    /** One export's choices and what came of them, shared by the concerns that consult the ledger. */
    private class ExportRun(val everything: Boolean) {
        var planMissed = false
    }

    private suspend fun writeLocked(
        context: Context,
        repo: WhoopRepository,
        deviceId: String,
        requestedEverything: Boolean,
    ): WritebackResult {
        if (HealthConnectClient.getSdkStatus(context) != HealthConnectClient.SDK_AVAILABLE) return WritebackResult.UNAVAILABLE

        // Guard the pre-insert work (client acquisition + the day read) the same way the concern inserts
        // below are guarded, so a provider race or DB error can't throw PAST recordStatus and leave the
        // UI showing a stale "OK" while sharing is actually broken (#660). Cancellation still propagates.
        val (client, days) = runCatching {
            val c = HealthConnectClient.getOrCreate(context)
            val cutoff = LocalDate.now().minusDays(WINDOW_DAYS).toString()
            c to repo.days(repo.computedDeviceId(deviceId)).filter { it.day >= cutoff }
        }.getOrElse { t ->
            val result = WritebackResult(0, listOf(t.writebackCategory()))
            recordStatus(context, result)
            return result
        }

        val zone = ZoneId.systemDefault()
        // Only the heart-rate series still carries this batch stamp (it writes new samples only). The daily
        // records, the nights and VO2 max take their version from the core's ledger, which leaves an unchanged
        // record alone; this stamp, in seconds like the ledger's revisions, is their fallback when the core
        // cannot answer. Once a day (or on request) every record is written again, which repairs a Health Connect
        // that lost what the ledger believes it holds.
        val version = System.currentTimeMillis() / 1000
        val nowMs = System.currentTimeMillis()
        val run = ExportRun(
            requestedEverything || HealthExportLedger.fullWriteDue(NoopPrefs.hcFullWriteAtMs(context), nowMs),
        )

        // The nightly vitals are stamped inside the night they describe: the midpoint of that day's longest bridged
        // night, from the same plan the sleep write exports. A day without a night keeps local noon. A failed read
        // only costs the in-night stamp.
        val nowSec = System.currentTimeMillis() / 1000
        val vitalsAt: Map<String, Long> = runCatching {
            val sessions = repo.sleepSessionsMerged(deviceId, from = nowSec - WINDOW_DAYS * 86_400, to = nowSec)
                .map { HealthExportPlan.SleepInput(it.startTs, it.effectiveStartTs, it.endTs, it.stagesJSON) }
            val offsetSec = (java.util.TimeZone.getDefault().getOffset(nowSec * 1000) / 1000).toLong()
            HealthExportPlan.vitalsInstantByDay(HealthExportPlan.sleepSessions(sessions, nowSec, offsetSec)) {
                Instant.ofEpochSecond(it).atZone(zone).toLocalDate().toString()
            }
        }.getOrDefault(emptyMap())

        val kinds = CoreHealthWrite.enabled(context)
        // Without the core there is no list, and an empty pass must not be recorded as a successful share.
        if (CoreHealthWrite.kinds().isEmpty()) return WritebackResult.UNAVAILABLE
        val entries = ArrayList<HealthExportLedger.Entry>()
        fun add(build: (Long) -> Record) { HealthExportLedger.entry(build)?.let(entries::add) }
        for (d in if (CoreHealthWrite.VITALS in kinds) days else emptyList()) {
            // Noon local on the metric's day when it has no night: an unambiguous, stable instant for a daily
            // summary (midnight would straddle the previous night across DST shifts).
            val date = runCatching { LocalDate.parse(d.day) }.getOrNull() ?: continue
            val noon = date.atTime(LocalTime.NOON).atZone(zone)
            val instant: Instant = vitalsAt[d.day]?.let { Instant.ofEpochSecond(it) } ?: noon.toInstant()
            val offset = zone.rules.getOffset(instant)

            d.restingHr?.let {
                add { v ->
                    RestingHeartRateRecord(
                        time = instant, zoneOffset = offset, beatsPerMinute = it.toLong(),
                        metadata = meta("rhr", d.day, v),
                    )
                }
            }
            d.avgHrv?.let {
                add { v ->
                    HeartRateVariabilityRmssdRecord(
                        time = instant, zoneOffset = offset, heartRateVariabilityMillis = it,
                        metadata = meta("hrv", d.day, v),
                    )
                }
            }
            d.spo2Pct?.let {
                add { v ->
                    OxygenSaturationRecord(
                        time = instant, zoneOffset = offset, percentage = Percentage(it),
                        metadata = meta("spo2", d.day, v),
                    )
                }
            }
            d.respRateBpm?.let {
                add { v ->
                    RespiratoryRateRecord(
                        time = instant, zoneOffset = offset, rate = it,
                        metadata = meta("resp", d.day, v),
                    )
                }
            }
        }

        // Active calories are deliberately NOT written: NOOP's figure is an estimate and a phone or watch already
        // feeds Health Connect. Steps are the same kind of estimate, so theirs is a switch of its own that starts
        // off and says so (`HealthWriteKind`; #528, #249).

        // Each export concern inserts independently so a failure in one — e.g. a revoked per-type WRITE
        // permission — can't suppress the others. Failures are CATEGORIZED (PII-safe, never raw messages)
        // and folded into the result instead of collapsing to a silent 0, so the UI can surface them (#660).
        var total = 0
        val failures = mutableListOf<WritebackFailure>()
        if (entries.isNotEmpty()) {
            runCatching { insertChanged(client, entries, version, run) }
                .fold({ total += it }, { failures += it.writebackCategory() })
        }
        suspend fun concern(kind: String, write: suspend () -> Int) {
            if (kind !in kinds) return
            runCatching { write() }.fold({ total += it }, { failures += it.writebackCategory() })
        }
        concern(CoreHealthWrite.HEART_RATE) { writeHeartRate(client, context, repo, deviceId, version) }
        concern(CoreHealthWrite.SLEEP) { writeSleep(client, context, repo, deviceId, version, run) }
        // VO2 max is no longer written (training plan phase 3, Q76): NOOP's figure is an estimate from resting
        // heart rate and activity, kept for the Lab, and Health Connect holds measurements.
        // Weigh-ins typed into NOOP (2026-11-26), as the iPhone writes them to Apple Health. Their own attempt and
        // their own permission, so a decline costs only them.
        concern(CoreHealthWrite.WEIGHT) { writeWeight(client, context, deviceId, version, run) }
        concern(CoreHealthWrite.STEPS) { writeSteps(client, context, deviceId, version, run) }
        val result = WritebackResult(total, failures.distinct(), fullWrite = run.everything, planMissed = run.planMissed)
        // The daily repair counts as done only when every concern landed; a failed one tries again next pass.
        if (run.everything && result.ok) NoopPrefs.setHcFullWriteAtMs(context, nowMs)
        recordStatus(context, result)
        return result
    }

    /** Persist the last writeback outcome (PII-safe category + count + time) for the Data Sources UI (#660). */
    private fun recordStatus(context: Context, result: WritebackResult) {
        NoopPrefs.setHcWritebackStatus(context, result.statusCode, result.written, System.currentTimeMillis())
    }

    private fun meta(metric: String, day: String, version: Long) = Metadata(
        clientRecordId = "noop-$metric-$day",
        clientRecordVersion = version,
    )

    /**
     * Inserts only the [entries] whose content changed since the last export Health Connect accepted
     * ([HealthExportLedger]), at the revision the core hands out, and records them as written once they landed.
     * Apple's `HealthSampleWriter.save` does the same for Apple Health.
     */
    private suspend fun insertChanged(
        client: HealthConnectClient,
        entries: List<HealthExportLedger.Entry>,
        fallbackVersion: Long,
        run: ExportRun,
    ): Int {
        val plan = HealthExportLedger.plan(entries)
        if (plan == null) run.planMissed = true
        val (records, versions) = HealthExportLedger.changed(entries, fallbackVersion, plan, run.everything)
        if (records.isEmpty()) return 0
        val n = insertChunked(client, records)
        HealthExportLedger.commit(versions)
        return n
    }

    /** Health Connect caps records per insert call; insert in batches to stay well under it. */
    private suspend fun insertChunked(client: HealthConnectClient, records: List<Record>, batch: Int = 1000): Int {
        var n = 0
        records.chunked(batch).forEach { client.insertRecords(it); n += it.size }
        return n
    }

    /**
     * #528 — export NOOP's heart-rate samples (raw [deviceId], not computed) above the persisted
     * frontier. Inside workout/sleep windows the series is kept at full resolution; elsewhere it is
     * decimated to ~1 sample / 30 s so a continuous day doesn't flood Health Connect. The frontier
     * (a single epoch-second cursor in [NoopPrefs]) advances past every sample seen, so each 15-min
     * writeback only emits NEW samples and decimated-away points are never reconsidered.
     */
    private suspend fun writeHeartRate(client: HealthConnectClient, context: Context, repo: WhoopRepository, deviceId: String, version: Long): Int {
        val now = System.currentTimeMillis() / 1000
        val floor = now - WINDOW_DAYS * 86_400
        val frontier = maxOf(NoopPrefs.hcHrFrontier(context), floor)

        val samples = repo.hrSamplesForDevice(deviceId, from = frontier + 1, to = now, limit = 200_000)
            .map { HealthExportPlan.HrPoint(it.ts, it.bpm) }
        if (samples.isEmpty()) return 0

        // Workout + sleep windows where the full-resolution series matters; everything else decimates.
        val windows = buildList {
            repo.workouts(deviceId, frontier, now).forEach { add(HealthExportPlan.Window(it.startTs, it.endTs)) }
            repo.sleepSessionsForDevice(deviceId, frontier, now).forEach { add(HealthExportPlan.Window(it.startTs, it.endTs)) }
        }

        val plan = HealthExportPlan.heartRate(samples, windows, frontier)
        if (plan.chunks.isEmpty()) {
            if (plan.newFrontierSec > frontier) NoopPrefs.setHcHrFrontier(context, plan.newFrontierSec)
            return 0
        }

        val zone = ZoneId.systemDefault()
        val records = plan.chunks.map { c ->
            val startTs = c.startSec
            val endTs = if (c.endSec > c.startSec) c.endSec else c.startSec + 1 // HC needs end > start
            val start = Instant.ofEpochSecond(startTs)
            val end = Instant.ofEpochSecond(endTs)
            HeartRateRecord(
                startTime = start, startZoneOffset = zone.rules.getOffset(start),
                endTime = end, endZoneOffset = zone.rules.getOffset(end),
                samples = c.points.map {
                    HeartRateRecord.Sample(time = Instant.ofEpochSecond(it.tsSec), beatsPerMinute = it.bpm.toLong())
                },
                metadata = Metadata(clientRecordId = c.clientId, clientRecordVersion = version),
            )
        }
        val n = insertChunked(client, records)
        NoopPrefs.setHcHrFrontier(context, plan.newFrontierSec)
        return n
    }

    /**
     * #528 — export finalized sleep sessions with the detailed stage timeline NOOP computed. Uses the
     * MERGED view (imported wins, on-device-computed gap-fills) so a
     * strap-only user's locally-computed nights (stored under the "-noop" computed id) are included.
     * #364 — fragments are grouped into BRIDGED NIGHTS (the same #561 bridge the daily totals score
     * with), so a night split by a brief mid-night wake exports as ONE record whose gap is an AWAKE
     * stage; the clientRecordId keys off the group's earliest fragment's immutable detected startTs,
     * and the absorbed fragments' old per-fragment records are DELETED (HC upserts by id but never
     * removes an id we stop writing).
     */
    private suspend fun writeSleep(
        client: HealthConnectClient,
        context: Context,
        repo: WhoopRepository,
        deviceId: String,
        fallbackVersion: Long,
        run: ExportRun,
    ): Int {
        val now = System.currentTimeMillis() / 1000
        val floor = now - WINDOW_DAYS * 86_400
        val sessions = repo.sleepSessionsMerged(deviceId, from = floor, to = now)
            .map { HealthExportPlan.SleepInput(it.startTs, it.effectiveStartTs, it.endTs, it.stagesJSON) }
        val offsetSec = (java.util.TimeZone.getDefault().getOffset(now * 1000) / 1000).toLong()
        val plans = HealthExportPlan.sleepSessions(sessions, now, offsetSec)
        // Deliberately BEFORE the ledger below. "No plans" is not the same statement as "the user has no
        // sleep": a read that came back empty for any reason would, with retraction enabled, delete every
        // night this window covers. Saying nothing is the recoverable failure; deleting is not.
        if (plans.isEmpty()) return 0
        // A night with no timed stage is not written (#88); leaving it out of `currentIds` below retracts a
        // copy an earlier version wrote.
        val timedPlans = plans.filter { it.timed }

        val zone = ZoneId.systemDefault()
        val entries = timedPlans.mapNotNull { p -> HealthExportLedger.entry { version ->
            val start = Instant.ofEpochSecond(p.startSec)
            val end = Instant.ofEpochSecond(p.endSec)
            SleepSessionRecord(
                startTime = start, startZoneOffset = zone.rules.getOffset(start),
                endTime = end, endZoneOffset = zone.rules.getOffset(end),
                title = null, notes = null,
                stages = p.stages.map { s ->
                    SleepSessionRecord.Stage(
                        startTime = Instant.ofEpochSecond(s.startSec),
                        endTime = Instant.ofEpochSecond(s.endSec),
                        stage = when (s.kind) {
                            HealthExportPlan.StageKind.AWAKE -> SleepSessionRecord.STAGE_TYPE_AWAKE
                            HealthExportPlan.StageKind.SLEEPING -> SleepSessionRecord.STAGE_TYPE_SLEEPING
                            HealthExportPlan.StageKind.LIGHT -> SleepSessionRecord.STAGE_TYPE_LIGHT
                            HealthExportPlan.StageKind.DEEP -> SleepSessionRecord.STAGE_TYPE_DEEP
                            HealthExportPlan.StageKind.REM -> SleepSessionRecord.STAGE_TYPE_REM
                        },
                    )
                },
                metadata = Metadata(clientRecordId = p.clientId, clientRecordVersion = version),
            )
        } }
        // Clear absorbed fragments' old records BEFORE the merged upsert, so a night previously
        // exported as two entries never lingers as one merged + one stale fragment. (#364)
        val absorbed = plans.flatMap { it.absorbedClientIds }
        // #1677: and the ids we wrote on a PREVIOUS export that this one no longer produces. `absorbed`
        // cannot cover those: it is derived from sleepSession rows still in the database, and the
        // #1248/#1284 heal deletes a stale row the moment a fuller copy of that night wins. A record
        // exported mid-sync under the partial night's start then had nothing left pointing at it, so no
        // later export could correct or remove it — the permanent wrong duration #1677 describes.
        // Scoped to this export's own window by `staleClientIds`, so a night that merely aged out is
        // never retracted.
        val currentIds = timedPlans.map { it.clientId }.toSet()
        val stale = HealthConnectLedger.staleClientIds(
            previous = HealthConnectLedger.previouslyWritten(
                context, deviceId, HealthConnectLedger.SLEEP_PREFIX),
            current = currentIds,
            prefix = HealthConnectLedger.SLEEP_PREFIX,
            windowStartSec = floor,
            nowSec = now,
        )
        val retract = (absorbed + stale).distinct()
        // Ids whose retraction did NOT land. They stay on the books so the next export tries again -
        // forgetting one would orphan its record permanently, which is the very failure this fixes.
        val unretracted = LinkedHashSet<String>()
        if (retract.isNotEmpty()) {
            // One call for the common case. If it throws, retry per id: the reporter of #1677 had already
            // deleted the bad record by hand, and an id that is no longer there must not take the rest of
            // the batch down with it. `retract` is a handful of entries at most, so the fallback is cheap.
            runCatching {
                client.deleteRecords(SleepSessionRecord::class,
                    recordIdsList = emptyList(), clientRecordIdsList = retract)
            }.onFailure {
                for (one in retract) {
                    runCatching {
                        client.deleteRecords(SleepSessionRecord::class,
                            recordIdsList = emptyList(), clientRecordIdsList = listOf(one))
                    }.onFailure { unretracted += one }
                }
            }
        }
        // An unchanged night is not written again. Its version used to be its end time, so a night whose stages
        // were recomputed with the same end never replaced the old record; the ledger's revision does.
        // A retracted id leaves the core's ledger too, or the same night coming back unchanged would never be
        // written again.
        HealthExportLedger.invalidate(retract.filterNot { it in unretracted })
        val written = insertChanged(client, entries, fallbackVersion, run)
        // Recorded only AFTER the write lands. Remembering ids we failed to write would make the NEXT
        // export retract records that never existed - harmless in itself, but it would also drop the ids
        // that do need retracting from the ledger, quietly restoring the bug this fixes.
        HealthConnectLedger.remember(
            context, deviceId, HealthConnectLedger.SLEEP_PREFIX,
            HealthConnectLedger.ledgerAfterExport(currentIds, unretracted),
        )
        return written
    }

    /**
     * The strap's counted steps as five-minute records, from the plan the iPhone writes from (`StrapStepExport`):
     * only days whose strap data changed, and records a day no longer holds are taken back. A WHOOP 4.0 has no
     * step counter, so it plans no records.
     */
    private suspend fun writeSteps(
        client: HealthConnectClient,
        context: Context,
        deviceId: String,
        version: Long,
        run: ExportRun,
    ): Int {
        val now = System.currentTimeMillis() / 1000
        val zone = ZoneId.systemDefault()
        val from = now - STEPS_WINDOW_DAYS * 86_400
        val written = NoopPrefs.hcStepsWritten(context)
        val days = CoreHealthWrite.stepDays(
            deviceId, ProfileStore.from(context).stepTicksPerStep, from, now,
            if (run.everything) emptyMap() else written, zone.id,
        ) ?: error("step plan")
        val oldest = Instant.ofEpochSecond(from).atZone(zone).toLocalDate().toString()
        val record = written.filterKeys { it >= oldest }.toMutableMap()
        var total = 0
        for (day in days) {
            val entries = day.slots.mapNotNull { slot ->
                val start = Instant.ofEpochSecond(slot.startTs)
                val end = Instant.ofEpochSecond(slot.endTs)
                HealthExportLedger.entry { v ->
                    StepsRecord(
                        startTime = start, startZoneOffset = zone.rules.getOffset(start),
                        endTime = end, endZoneOffset = zone.rules.getOffset(end), count = slot.steps,
                        metadata = Metadata(clientRecordId = slot.id, clientRecordVersion = v),
                    )
                }
            }
            total += insertChanged(client, entries, version, run)
            if (day.retired.isNotEmpty()) {
                // One call for the common case; a record the wearer already deleted must not hold back the rest.
                val gone = runCatching {
                    client.deleteRecords(StepsRecord::class, recordIdsList = emptyList(), clientRecordIdsList = day.retired)
                    day.retired
                }.getOrElse {
                    day.retired.filter { one ->
                        runCatching {
                            client.deleteRecords(StepsRecord::class, recordIdsList = emptyList(), clientRecordIdsList = listOf(one))
                        }.isSuccess
                    }
                }
                HealthExportLedger.invalidate(gone)
            }
            record[day.day] = day.witness
            NoopPrefs.setHcStepsWritten(context, record)
        }
        return total
    }

    // --- Workout (ExerciseSession) writeback (GPS workouts, v1.71) ---

    /** Write permission for NOOP's weigh-ins, asked once and kept out of [PERMISSIONS] for the reason VO2 max is. */
    val WEIGHT_PERMISSIONS: Set<String> = setOf(HealthPermission.getWritePermission(WeightRecord::class))

    /**
     * NOOP's own weigh-ins of the window as weight records, only what changed ([HealthExportLedger]). A weigh-in
     * deleted or moved in NOOP is retracted by its old id, as the nights are. An empty read writes and retracts
     * nothing: "no weigh-ins" and "the read failed" must not look the same to a deletion.
     */
    private suspend fun writeWeight(
        client: HealthConnectClient,
        context: Context,
        deviceId: String,
        version: Long,
        run: ExportRun,
    ): Int {
        val granted = client.permissionController.getGrantedPermissions()
        if (!granted.containsAll(WEIGHT_PERMISSIONS)) return 0
        val now = System.currentTimeMillis() / 1000
        val floor = now - WINDOW_DAYS * 86_400
        val weighIns = com.noop.core.CoreBody.snapshot(context, days = WINDOW_DAYS.toInt())?.weighIns.orEmpty()
            .filter { val t = it.takenAt; t != null && t in floor..now }
        if (weighIns.isEmpty()) return 0
        val zone = ZoneId.systemDefault()
        val entries = weighIns.mapNotNull { w ->
            val at = Instant.ofEpochSecond(w.takenAt!!)
            HealthExportLedger.entry { v ->
                WeightRecord(time = at, zoneOffset = zone.rules.getOffset(at), weight = Mass.kilograms(w.value),
                             metadata = Metadata(clientRecordId = HealthConnectLedger.WEIGHT_PREFIX + w.takenAt,
                                                 clientRecordVersion = v))
            }
        }
        val currentIds = entries.map { it.id }.toSet()
        val stale = HealthConnectLedger.staleClientIds(
            previous = HealthConnectLedger.previouslyWritten(context, deviceId, HealthConnectLedger.WEIGHT_PREFIX),
            current = currentIds, prefix = HealthConnectLedger.WEIGHT_PREFIX, windowStartSec = floor, nowSec = now,
        )
        val unretracted = LinkedHashSet<String>()
        if (stale.isNotEmpty()) {
            runCatching {
                client.deleteRecords(WeightRecord::class, recordIdsList = emptyList(), clientRecordIdsList = stale)
            }.onFailure { unretracted += stale }
        }
        HealthExportLedger.invalidate(stale.filterNot { it in unretracted })
        val written = insertChanged(client, entries, version, run)
        HealthConnectLedger.remember(context, deviceId, HealthConnectLedger.WEIGHT_PREFIX,
                                     HealthConnectLedger.ledgerAfterExport(currentIds, unretracted))
        return written
    }

    /**
     * Write permission for VO2 max (#1525). Nothing is written with it since phase 3 (Q76): NOOP's figure is an
     * estimate and is not exported. Still requested in the batched first grant so installs that granted it keep
     * a consistent request; never asked for on its own any more.
     */
    val VO2MAX_PERMISSIONS: Set<String> = setOf(HealthPermission.getWritePermission(Vo2MaxRecord::class))

    /** Write-permission strings for exercise sessions + distance; union into the writeback request. */
    val EXERCISE_PERMISSIONS: Set<String> = setOf(
        HealthPermission.getWritePermission(ExerciseSessionRecord::class),
        HealthPermission.getWritePermission(DistanceRecord::class),
    )

    /**
     * Write permission for a session's GPS route. Kept out of [EXERCISE_PERMISSIONS] for the reason
     * [VO2MAX_PERMISSIONS] is: an install that granted the older set would fail the writeback gate. Asked
     * once beside VO2 max; without it a session is written without its route, never not at all.
     */
    val EXERCISE_ROUTE_PERMISSIONS: Set<String> = setOf(HealthPermission.PERMISSION_WRITE_EXERCISE_ROUTE)

    /**
     * Pure: the route Health Connect accepts for a session, or null. Health Connect rejects a location
     * outside the session or out of time order, so those are dropped; fewer than two left is no route.
     */
    fun exerciseRoute(row: WorkoutRow, points: List<RoutePoint>): ExerciseRoute? {
        val startMs = row.startTs * 1000
        val endMs = row.endTs * 1000
        var lastMs = Long.MIN_VALUE
        val locations = points.sortedBy { it.tMs }.mapNotNull { p ->
            if (p.tMs < startMs || p.tMs >= endMs || p.tMs <= lastMs) return@mapNotNull null
            lastMs = p.tMs
            ExerciseRoute.Location(
                time = Instant.ofEpochMilli(p.tMs), latitude = p.lat, longitude = p.lon,
                altitude = p.altitudeM?.let { Length.meters(it) },
            )
        }
        return if (locations.size >= 2) ExerciseRoute(locations) else null
    }

    /** Pure: build the records for one workout (testable without a client). [route] rides on the session. */
    fun buildExerciseRecords(row: WorkoutRow, exerciseType: Int, route: ExerciseRoute? = null): List<Record> {
        val start = Instant.ofEpochSecond(row.startTs)
        val end = Instant.ofEpochSecond(row.endTs)
        val offset = ZoneId.systemDefault().rules.getOffset(start)
        val out = ArrayList<Record>()
        out.add(
            ExerciseSessionRecord(
                startTime = start, startZoneOffset = offset, endTime = end, endZoneOffset = offset,
                exerciseType = exerciseType, title = row.sport,
                metadata = Metadata(clientRecordId = "noop-workout-${row.startTs}", clientRecordVersion = row.endTs),
                exerciseRoute = route,
            ),
        )
        row.distanceM?.let {
            out.add(
                DistanceRecord(
                    startTime = start, startZoneOffset = offset, endTime = end, endZoneOffset = offset,
                    distance = Length.meters(it),
                    metadata = Metadata(clientRecordId = "noop-workout-dist-${row.startTs}", clientRecordVersion = row.endTs),
                ),
            )
        }
        return out
    }

    /** Insert one workout's records into Health Connect. Opt-in caller. Returns a [WritebackResult] so a
     *  failed exercise share is visible instead of silently swallowed, and records the outcome (#660). */
    suspend fun writeExercise(context: Context, row: WorkoutRow, exerciseType: Int): WritebackResult {
        if (CoreHealthWrite.WORKOUTS !in CoreHealthWrite.enabled(context)) return WritebackResult.UNAVAILABLE
        if (HealthConnectClient.getSdkStatus(context) != HealthConnectClient.SDK_AVAILABLE) return WritebackResult.UNAVAILABLE
        val client = HealthConnectClient.getOrCreate(context)
        // The measured route, only where the wearer granted route writing; a session without it still goes.
        val route = RoutePointStore.load(context, row.startTs, row.sport)?.let { points ->
            val granted = runCatching { client.permissionController.getGrantedPermissions() }.getOrDefault(emptySet())
            if (granted.containsAll(EXERCISE_ROUTE_PERMISSIONS)) exerciseRoute(row, points) else null
        }
        val recs = buildExerciseRecords(row, exerciseType, route)
        val result = runCatching { client.insertRecords(recs); recs.size }
            .fold({ WritebackResult(it, emptyList()) }, { WritebackResult(0, listOf(it.writebackCategory())) })
        recordStatus(context, result)
        return result
    }

    /** Remove a workout's session + distance records from Health Connect by client-record id (the same ids
     *  [buildExerciseRecords] assigns: "noop-workout-$startTs" + "-dist"). Used when an edit MOVES the start
     *  time so the old record doesn't orphan beside the new one — mirroring the iOS delete-before-write.
     *  Best-effort; a missing record is a no-op. (#1195) */
    suspend fun deleteExercise(context: Context, startTs: Long) {
        if (HealthConnectClient.getSdkStatus(context) != HealthConnectClient.SDK_AVAILABLE) return
        val client = HealthConnectClient.getOrCreate(context)
        runCatching {
            client.deleteRecords(ExerciseSessionRecord::class,
                recordIdsList = emptyList(), clientRecordIdsList = listOf("noop-workout-$startTs"))
        }
        runCatching {
            client.deleteRecords(DistanceRecord::class,
                recordIdsList = emptyList(), clientRecordIdsList = listOf("noop-workout-dist-$startTs"))
        }
    }
}
