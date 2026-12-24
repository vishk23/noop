package com.noop.ui

import android.content.Context
import android.content.SharedPreferences
import com.noop.core.CoreForeground
import com.noop.core.SwiftCore
import com.noop.data.HrSample
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Durable persistence for an in-flight MANUALLY-STARTED workout that is NOT GPS-tracked (#529).
 *
 * The GPS path already survives the screen turning off because the route lives in the process-level
 * [com.noop.location.GpsSession] fed by the foreground service, and the ViewModel rebuilds the active
 * card from it on relaunch ([AppViewModel.rehydrateActiveGpsWorkout]). A non-GPS session, by contrast,
 * lives only in the ViewModel's in-memory `_activeWorkout`, so if Android kills the process mid-session
 * it has to be read back from disk to be ended and saved.
 *
 * The snapshot (start time, sport, the accumulated HR samples and running stats) lives in the shared core's
 * journal ([ActiveWorkoutJournal], `ActiveWorkoutJournal` in StrandCore, the files iOS uses): a small header
 * replaced atomically and an append-only sample log, written on start, on pause, when the app leaves the
 * foreground and at most every ten seconds in between. Older builds rewrote the whole snapshot into
 * SharedPreferences on every sample; a snapshot still under that key is moved into the journal on the first
 * load and the key removed once the core says the journal holds it.
 *
 * The target zone stays in SharedPreferences: GPS sessions keep it too, and they do not use the journal.
 */
class ActiveWorkoutStore(private val prefs: SharedPreferences, private val journal: ActiveWorkoutJournal? = null) {

    /** The minimal durable shape of an in-flight non-GPS workout. Distinct from [AppViewModel.ActiveWorkout]
     *  (which also carries GPS-only fields); the ViewModel maps between the two. */
    data class Snapshot(
        val startMs: Long,
        val sportName: String,
        val deviceId: String,
        val samples: List<HrSample>,
        val avgHr: Int,
        val peakHr: Int,
        val liveStrain: Double,
        val pausedAtMs: Long? = null,
        val pausedDurationMs: Long = 0L,
    )

    /** Stores the workout now: on start, on pause and on resume. */
    fun save(snapshot: Snapshot) { journal?.save(snapshot) }

    /** Hands over the latest state on each sample; stored at most every ten seconds, and when the app leaves. */
    fun offer(snapshot: Snapshot) { journal?.offer(snapshot) }

    /** Reads the running workout back, moving an older build's SharedPreferences snapshot into the journal. */
    fun load(): Snapshot? {
        val journal = journal ?: return null
        val loaded = journal.load(prefs.getString(KEY_SNAPSHOT, null))
        if (loaded.removeLegacy) prefs.edit().remove(KEY_SNAPSHOT).apply()
        return loaded.snapshot
    }

    /**
     * The running workout's target zone (1 to 5, or null), kept for GPS and non-GPS sessions alike so a restore
     * keeps zone coaching, as iOS's `ActiveWorkoutPersistence` carries `targetZone`.
     */
    fun saveTargetZone(zone: Int?) {
        prefs.edit().apply { if (zone in 1..5) putInt(KEY_TARGET_ZONE, zone!!) else remove(KEY_TARGET_ZONE) }.apply()
    }

    fun targetZone(): Int? = prefs.getInt(KEY_TARGET_ZONE, 0).takeIf { it in 1..5 }

    /** Clear the snapshot — called the instant a session ends (saved or discarded). */
    fun clear() {
        journal?.clear()
        prefs.edit().remove(KEY_SNAPSHOT).remove(KEY_TARGET_ZONE).apply()
    }

    companion object {
        private const val PREFS = "noop_active_workout"
        /** Where older builds kept the whole snapshot; only read to move it into the journal, then removed. */
        internal const val KEY_SNAPSHOT = "activeWorkout.snapshot"
        private const val KEY_TARGET_ZONE = "activeWorkout.targetZone"

        fun from(context: Context): ActiveWorkoutStore =
            ActiveWorkoutStore(context.getSharedPreferences(PREFS, Context.MODE_PRIVATE),
                               ActiveWorkoutJournal.shared(context))
    }
}

/**
 * The door to the core's workout journal (`workout.journal.*`, `CoreWorkoutJournal`). Transport only: it decides
 * when to write (every ten seconds, or now) and sends the samples the core does not hold yet; how they are stored,
 * joined and read back, and when the old key may go, is the core's.
 *
 * Writes run in order on one background thread, so a sample never waits on the disk; [load] waits for the writes
 * queued before it.
 */
class ActiveWorkoutJournal(
    private val dir: String,
    private val call: (String, String) -> String?,
    private val executor: ExecutorService,
    private val clock: () -> Long,
) {
    data class Loaded(val snapshot: ActiveWorkoutStore.Snapshot?, val removeLegacy: Boolean)

    /** The latest state handed over, and the one last queued for writing. */
    @Volatile private var latest: ActiveWorkoutStore.Snapshot? = null
    @Volatile private var queued: ActiveWorkoutStore.Snapshot? = null
    @Volatile private var lastQueuedMs = Long.MIN_VALUE / 2
    /** What the core holds for the workout, as its last answer said. Read and written on the executor only. */
    private var heldStartMs = 0L
    private var held = 0

    /** Writes [snapshot] now. */
    fun save(snapshot: ActiveWorkoutStore.Snapshot) {
        latest = snapshot
        enqueue(snapshot)
    }

    /** Keeps [snapshot] and writes it when the last write is [INTERVAL_MS] old. */
    fun offer(snapshot: ActiveWorkoutStore.Snapshot) {
        latest = snapshot
        if (clock() - lastQueuedMs >= INTERVAL_MS) enqueue(snapshot)
    }

    /** Writes the latest state if it was not written yet, e.g. when the app leaves the foreground. */
    fun flush() {
        val s = latest ?: return
        if (s !== queued) enqueue(s)
    }

    fun clear() {
        latest = null
        queued = null
        lastQueuedMs = Long.MIN_VALUE / 2
        executor.execute {
            runCatching { call("workout.journal.clear", JSONObject().put("dir", dir).toString()) }
            held = 0; heldStartMs = 0L
        }
    }

    /** Reads the workout back; [legacy] is the snapshot an older build kept in SharedPreferences. */
    fun load(legacy: String?): Loaded = runCatching {
        executor.submit<Loaded> {
            val args = JSONObject().put("dir", dir).apply { if (legacy != null) put("legacy", legacy) }
            val answer = call("workout.journal.load", args.toString())?.let { runCatching { JSONObject(it) }.getOrNull() }
                ?: return@submit Loaded(null, false)
            if (answer.has("error")) return@submit Loaded(null, false)
            held = 0; heldStartMs = 0L
            Loaded(answer.optJSONObject("snapshot")?.let(::parseSnapshot), answer.optBoolean("removeLegacy"))
        }.get()
    }.getOrDefault(Loaded(null, false))

    /** Waits until every write queued so far ran. */
    fun awaitIdle() { executor.submit {}.get() }

    private fun enqueue(snapshot: ActiveWorkoutStore.Snapshot) {
        queued = snapshot
        lastQueuedMs = clock()
        executor.execute { runCatching { write(snapshot) } }
    }

    private fun write(s: ActiveWorkoutStore.Snapshot) {
        val from = if (heldStartMs == s.startMs && held <= s.samples.size) held else 0
        var answer = store(s, from)
        if (answer?.optBoolean("resend") == true && from != 0) answer = store(s, 0)
        if (answer != null && answer.has("stored")) {
            held = answer.getInt("stored"); heldStartMs = s.startMs
        } else {
            held = 0; heldStartMs = 0L
        }
    }

    private fun store(s: ActiveWorkoutStore.Snapshot, from: Int): JSONObject? =
        call("workout.journal.store", storeArgs(dir, s, from).toString())?.let { runCatching { JSONObject(it) }.getOrNull() }

    companion object {
        /** Seconds between stores while samples arrive, as iOS's `workoutPersistIntervalSeconds`. */
        const val INTERVAL_MS = 10_000L

        @Volatile private var instance: ActiveWorkoutJournal? = null

        /** The one journal of the process, written when the app leaves the foreground. */
        fun shared(context: Context): ActiveWorkoutJournal = instance ?: synchronized(this) {
            instance ?: ActiveWorkoutJournal(
                File(context.noBackupFilesDir, "active-session/workout").path,
                { op, args -> if (SwiftCore.available) SwiftCore.call(op, args) else null },
                Executors.newSingleThreadExecutor { r -> Thread(r, "workout-journal").apply { isDaemon = true } },
                System::currentTimeMillis,
            ).also { journal ->
                instance = journal
                CoreForeground.addBackgroundListener { journal.flush() }
            }
        }

        internal fun storeArgs(dir: String, s: ActiveWorkoutStore.Snapshot, from: Int): JSONObject {
            val samples = JSONArray()
            for (i in from until s.samples.size) samples.put(JSONArray().put(s.samples[i].ts).put(s.samples[i].bpm))
            return JSONObject().put("dir", dir).put("from", from).put("startMs", s.startMs).put("sport", s.sportName)
                .put("deviceId", s.deviceId).put("avgHr", s.avgHr).put("peakHr", s.peakHr).put("liveStrain", s.liveStrain)
                .apply { s.pausedAtMs?.let { put("pausedAtMs", it) } }
                .put("pausedDurationMs", s.pausedDurationMs).put("samples", samples)
        }

        private fun parseSnapshot(o: JSONObject): ActiveWorkoutStore.Snapshot? {
            val startMs = o.optLong("startMs")
            if (startMs <= 0L) return null
            val deviceId = o.optString("deviceId").takeIf { o.has("deviceId") && it.isNotBlank() } ?: return null
            val a = o.optJSONArray("samples") ?: JSONArray()
            val samples = (0 until a.length()).mapNotNull { i ->
                a.optJSONArray(i)?.takeIf { it.length() == 2 }
                    ?.let { HrSample(deviceId = deviceId, ts = it.getLong(0), bpm = it.getInt(1)) }
            }
            return ActiveWorkoutStore.Snapshot(
                startMs = startMs, sportName = o.optString("sport"), deviceId = deviceId, samples = samples,
                avgHr = o.optInt("avgHr"), peakHr = o.optInt("peakHr"), liveStrain = o.optDouble("liveStrain", 0.0),
                pausedAtMs = if (o.has("pausedAtMs") && !o.isNull("pausedAtMs")) o.getLong("pausedAtMs") else null,
                pausedDurationMs = o.optLong("pausedDurationMs"),
            )
        }
    }
}
