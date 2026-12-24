package com.noop.ui

import com.noop.analytics.BaselineState
import com.noop.analytics.BaselineStatus
import com.noop.analytics.DaytimeBaselines
import com.noop.analytics.DaytimeStress
import com.noop.data.WhoopRepository
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.time.LocalDate
import java.time.ZoneId

/**
 * Process-level reuse of the resolved daytime-stress lens, keyed on the inputs that can change it.
 *
 * The resolver folds the THIRTY DAYS BEFORE today, so its answer is fixed for the whole local day unless a
 * backfill lands rows inside that past window. Today's own heart rate, which arrives all day, is outside it
 * and cannot move the key. Without this memo every surface paid the full fold independently: Today's
 * fifteen-minute loop, Stress detail on open, and the widget pass, each reading up to thirty days of HR.
 *
 * The drain it closes (#2535): a wearer with the personal lens on saw Today showing 09:30 at 22:20 while
 * detail showed the current curve fifteen seconds after opening. Both are the same latency. Today's loop is
 * gated on STARTED so it suspends while backgrounded, then scores on resume, and "on resume" took those
 * fifteen seconds; the card holds its previous curve meanwhile, by design, so the morning's curve stayed on
 * screen looking current. Warm from the same process, the resume is now immediate.
 *
 * In memory, backed by ONE persisted slot ([disk], the app's SharedPreferences): the periodic widget worker
 * usually runs in a fresh process after the OS killed the app, and with a memory-only memo every
 * sync-then-kill cycle paid the full fold on its next wake (review 2026-12-08). The slot holds the last key
 * and its lens; a different key (another day, a backfill inside the window) ignores it and folds. It never
 * crosses the backup boundary, and a miss is byte-for-byte the full path. Nothing is banked from here, so
 * there is no data-loss surface.
 *
 * ONE slot rather than a map, deliberately. Every caller resolves for the same active device and the same
 * local day, so a second slot would only ever hold a key nothing asks for again, and a map would grow for
 * the life of the process with no eviction rule worth defending.
 *
 * The key carries the device, the day, the zone and the history fingerprint, but NOT `personalBaseline`,
 * because the resolver returns before reaching here when the lens is off. That early return is what makes
 * the omission safe; move it and the key has to gain the flag.
 */
internal object StressLensCache {
    /** The one persisted slot: the last key and its encoded lens. */
    interface Disk {
        fun load(): Pair<String, String>?
        fun save(key: String, encoded: String)
    }

    /** Installed by the application; null in tests that do not exercise it. */
    @Volatile var disk: Disk? = null

    private val gate = Mutex()
    private var key: String? = null
    private var mode: DaytimeStress.ScoringMode? = null

    @Synchronized
    private fun cached(candidate: String): DaytimeStress.ScoringMode? {
        mode?.takeIf { key == candidate }?.let { return it }
        val (storedKey, encoded) = runCatching { disk?.load() }.getOrNull() ?: return null
        if (storedKey != candidate) return null
        val read = decode(encoded) ?: return null
        key = candidate
        mode = read
        return read
    }

    @Synchronized
    private fun store(candidate: String, resolved: DaytimeStress.ScoringMode) {
        key = candidate
        mode = resolved
        runCatching { disk?.save(candidate, encode(resolved)) }
    }

    /** The persisted form: `day`, or `base|` and the HR state, then the RMSSD state or `-`. */
    fun encode(mode: DaytimeStress.ScoringMode): String = when (mode) {
        DaytimeStress.ScoringMode.DayRelative -> "day"
        is DaytimeStress.ScoringMode.BaselineRelative ->
            "base|" + encodeState(mode.hr) + "|" + (mode.rmssd?.let(::encodeState) ?: "-")
    }

    /** Null for anything that is not exactly what [encode] writes. */
    fun decode(text: String): DaytimeStress.ScoringMode? {
        if (text == "day") return DaytimeStress.ScoringMode.DayRelative
        val parts = text.split("|")
        if (parts.size != 3 || parts[0] != "base") return null
        val hr = decodeState(parts[1]) ?: return null
        val rmssd = if (parts[2] == "-") null else (decodeState(parts[2]) ?: return null)
        return DaytimeStress.ScoringMode.BaselineRelative(hr, rmssd)
    }

    private fun encodeState(s: BaselineState): String =
        listOf(s.baseline, s.spread, s.nValid, s.nightsSinceUpdate, s.status.raw).joinToString(",")

    private fun decodeState(text: String): BaselineState? {
        val f = text.split(",")
        if (f.size != 5) return null
        return BaselineState(
            baseline = f[0].toDoubleOrNull() ?: return null,
            spread = f[1].toDoubleOrNull() ?: return null,
            nValid = f[2].toIntOrNull() ?: return null,
            nightsSinceUpdate = f[3].toIntOrNull() ?: return null,
            status = BaselineStatus.values().firstOrNull { it.raw == f[4] } ?: return null,
        )
    }

    /** For tests: what a fresh process sees, the persisted slot kept. */
    @Synchronized
    fun forgetProcessMemory() {
        key = null
        mode = null
    }

    /**
     * The lens for [candidate], folding through [fold] only if nothing has it yet.
     *
     * The lock is the half a plain memo misses. Today's loop and Stress detail resolve independently, so
     * the reported sequence (resume Today, then open detail a few seconds later) had the second caller
     * miss a cache the first was still warming and start its own thirty-day fold. It now waits for the
     * first and reads the answer, which is the difference between one fold and two on exactly the path
     * #2535 describes.
     *
     * Checked before AND after taking the lock: the first check keeps a warm hit off the lock entirely,
     * and the second is what makes the waiter reuse rather than re-fold.
     */
    suspend fun resolve(
        candidate: String,
        fold: suspend () -> DaytimeStress.ScoringMode,
    ): DaytimeStress.ScoringMode {
        cached(candidate)?.let { return it }
        return gate.withLock {
            cached(candidate) ?: fold().also { store(candidate, it) }
        }
    }

    /** For tests, and for any future caller that needs to force the fold: the persisted slot goes too. */
    @Synchronized
    fun clear() {
        key = null
        mode = null
        runCatching { disk?.save("", "") }
    }

    /**
     * The persisted slot in the app's preferences: one key, one lens, overwritten on each fold. Stamped with the
     * build, so an update installed during the day folds with its own code instead of serving the old build's lens.
     */
    class PrefsDisk(context: android.content.Context, private val build: Int = com.noop.BuildConfig.VERSION_CODE) : Disk {
        private val prefs = context.applicationContext.getSharedPreferences("stress_lens", android.content.Context.MODE_PRIVATE)
        override fun load(): Pair<String, String>? {
            if (prefs.getInt("build", -1) != build) return null
            val k = prefs.getString("key", null) ?: return null
            val m = prefs.getString("mode", null) ?: return null
            return if (k.isEmpty()) null else k to m
        }
        override fun save(key: String, encoded: String) {
            prefs.edit().putInt("build", build).putString("key", key).putString("mode", encoded).apply()
        }
    }
}

/**
 * The one foreground-surface resolver for daytime-stress scoring.
 *
 * Stress detail, Today's hosted Stress card and the background widget pass call this funnel. When the
 * personal lens is off, it returns immediately without touching trailing history. When it is on, today's
 * local day is excluded and the previous 30 days are reduced one at a time into the same personal baseline,
 * at most once per local day and history: [StressLensCache] keeps the answer across processes, so a widget
 * tick after the app was killed reads it instead of folding again.
 */
internal suspend fun selectedDaytimeStressMode(
    repo: WhoopRepository,
    deviceId: String,
    todayLocalDay: LocalDate,
    zone: ZoneId,
    personalBaseline: Boolean,
): DaytimeStress.ScoringMode {
    if (!personalBaseline) return DaytimeStress.ScoringMode.DayRelative

    val baselineHistoryDays = 30
    // One cheap fingerprint over the whole past-30-day span, then the memo. The span ENDS yesterday, so
    // today's incoming heart rate cannot invalidate it and the lens stays warm for the day. See
    // [StressLensCache].
    val spanFrom = stressLocalDayWindow(todayLocalDay.minusDays(baselineHistoryDays.toLong()), zone).fromEpochSecond
    val spanTo = stressLocalDayWindow(todayLocalDay.minusDays(1L), zone).toEpochSecondInclusive
    val cacheKey = "$deviceId|$todayLocalDay|$zone|" +
        repo.hrUnionFingerprint(deviceId, spanFrom, spanTo)
    return StressLensCache.resolve(cacheKey) {
        val aggregates = ArrayList<DaytimeBaselines.DayAggregate>(baselineHistoryDays)
        // Oldest -> newest so the EWMA fold replays history in order. Reduce each day immediately: the
        // fold needs two Doubles per day, not 30 days of raw HR and R-R held in memory at once (#2107).
        for (back in baselineHistoryDays downTo 1) {
            val window = stressLocalDayWindow(todayLocalDay.minusDays(back.toLong()), zone)
            val dayHr = repo.hrSamplesUnion(
                deviceId,
                window.fromEpochSecond,
                window.toEpochSecondInclusive,
                limit = 200_000,
            )
            if (dayHr.isEmpty()) continue
            // The live baseline scores HR only while the RMSSD term is disabled. Reading up to
            // 200k R-R rows for each of 30 days cannot change its result and delays the card.
            val dayRr = if (DaytimeStress.daytimeRMSSDScoringEnabled) {
                repo.rrIntervalsUnion(
                    deviceId,
                    window.fromEpochSecond,
                    window.toEpochSecondInclusive,
                    limit = 200_000,
                )
            } else emptyList()
            aggregates.add(
                DaytimeBaselines.dayDaytimeAggregate(dayHr, dayRr, window.offsetSeconds.toLong()),
            )
    }
    DaytimeBaselines.scoringModeFromAggregates(aggregates)
    }
}
