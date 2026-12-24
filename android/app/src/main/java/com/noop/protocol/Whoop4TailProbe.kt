package com.noop.protocol

import java.util.Locale
import kotlin.math.sqrt

/**
 * One offload's worth of the WHOOP 4.0 v24 record-tail candidates (#2945), summarised for the strap log.
 * Instrumentation only; the line format is shared with Swift `Whoop4TailProbe` so logs from both platforms read
 * the same. Fed record by record in [extractHistoricalStreams], merged per session in the Backfiller.
 */
class Whoop4TailProbe {
    var records = 0; private set
    var confidenceLow = 0; private set
    var confidenceMid = 0; private set
    var confidenceTop = 0; private set
    private var ssdAll = 0.0
    private var pairsAll = 0
    private var ssdTop = 0.0
    private var pairsTop = 0
    private var lastRR: Int? = null
    private var lastRRTop = false
    var counterFirst: Long? = null; private set
    var counterLast: Long? = null; private set
    var counterDrops = 0; private set
    private var firstTs: Long? = null
    private var lastTs: Long? = null
    var spo2Values = 0; private set
    private var spo2Sum = 0
    var spo2Min: Int? = null; private set
    var spo2Max: Int? = null; private set
    var spo2Windows = 0; private set
    private var firstSpo2Ts: Long? = null
    private var lastSpo2Ts: Long? = null
    /** Gaps longer than [COVERAGE_GAP_SECONDS] between consecutive records; mirrors Swift. */
    var gaps = 0; private set
    var gapSeconds = 0L; private set
    var longestGap = 0L; private set
    /** How often each raw `@84` byte value occurred (bits 4-5 band state, the rest uninterpreted). */
    private val flagCounts: MutableMap<Int, Int> = mutableMapOf()
    val flagBytes: Map<Int, Int> get() = flagCounts

    fun add(ts: Long, confidence: Int?, rr: List<Int>, spo2Candidate: Int?, counter: Long?, flagByte: Int? = null) {
        records++
        if (firstTs == null) firstTs = ts
        lastTs?.let { noteGap(it, ts) }
        lastTs = ts
        if (flagByte != null) flagCounts[flagByte] = (flagCounts[flagByte] ?: 0) + 1
        val top = confidence != null && confidence >= TOP_CONFIDENCE
        if (confidence != null) {
            when {
                confidence >= TOP_CONFIDENCE -> confidenceTop++
                confidence < LOW_CONFIDENCE -> confidenceLow++
                else -> confidenceMid++
            }
        }
        for (interval in rr) {
            if (interval <= 0) continue
            lastRR?.let { prev ->
                val d = (interval - prev).toDouble()
                ssdAll += d * d; pairsAll++
                if (top && lastRRTop) { ssdTop += d * d; pairsTop++ }
            }
            lastRR = interval
            lastRRTop = top
        }
        if (spo2Candidate != null && spo2Candidate in 70..100) {
            val prev = lastSpo2Ts
            if (prev == null || ts - prev > WINDOW_GAP_SECONDS) spo2Windows++
            if (firstSpo2Ts == null) firstSpo2Ts = ts
            lastSpo2Ts = ts
            spo2Values++; spo2Sum += spo2Candidate
            spo2Min = minOf(spo2Min ?: spo2Candidate, spo2Candidate)
            spo2Max = maxOf(spo2Max ?: spo2Candidate, spo2Candidate)
        }
        if (counter != null) {
            if (counterFirst == null) counterFirst = counter
            counterLast?.let { if (counter < it) counterDrops++ }
            counterLast = counter
        }
    }

    /** Fold a later batch of the same session in; mirrors Swift `Whoop4TailProbe.merge`. */
    fun merge(other: Whoop4TailProbe) {
        if (other.records == 0) return
        records += other.records
        confidenceLow += other.confidenceLow; confidenceMid += other.confidenceMid; confidenceTop += other.confidenceTop
        ssdAll += other.ssdAll; pairsAll += other.pairsAll
        ssdTop += other.ssdTop; pairsTop += other.pairsTop
        lastRR = other.lastRR; lastRRTop = other.lastRRTop
        if (firstTs == null) firstTs = other.firstTs
        val mine = lastTs
        val theirs = other.firstTs
        if (mine != null && theirs != null) noteGap(mine, theirs)
        gaps += other.gaps; gapSeconds += other.gapSeconds; longestGap = maxOf(longestGap, other.longestGap)
        for ((b, n) in other.flagBytes) flagCounts[b] = (flagCounts[b] ?: 0) + n
        lastTs = other.lastTs ?: lastTs
        other.counterFirst?.let { b ->
            counterLast?.let { if (b < it) counterDrops++ }
            if (counterFirst == null) counterFirst = b
        }
        counterDrops += other.counterDrops
        counterLast = other.counterLast ?: counterLast
        if (other.spo2Values > 0) {
            var windows = other.spo2Windows
            val mineSpo2 = lastSpo2Ts
            val theirsSpo2 = other.firstSpo2Ts
            if (mineSpo2 != null && theirsSpo2 != null && theirsSpo2 - mineSpo2 <= WINDOW_GAP_SECONDS) windows--
            spo2Windows += windows
            spo2Values += other.spo2Values; spo2Sum += other.spo2Sum
            spo2Min = listOfNotNull(spo2Min, other.spo2Min).minOrNull()
            spo2Max = listOfNotNull(spo2Max, other.spo2Max).maxOrNull()
            if (firstSpo2Ts == null) firstSpo2Ts = other.firstSpo2Ts
            lastSpo2Ts = other.lastSpo2Ts
        }
    }

    /** A step back in time (a record sent out of order) is not a gap. */
    private fun noteGap(prev: Long, ts: Long) {
        val d = ts - prev
        if (d <= COVERAGE_GAP_SECONDS) return
        gaps++; gapSeconds += d; longestGap = maxOf(longestGap, d)
    }

    /** Share of the first-to-last span that holds a record, in percent; null for one record or a backwards span. */
    val coveragePercent: Double?
        get() {
            val a = firstTs ?: return null
            val b = lastTs ?: return null
            if (b <= a) return null
            return minOf(100.0, records * 100.0 / (b - a + 1))
        }

    /** The most common `@84` values, most frequent first, ties by the lower byte. */
    val topFlagBytes: List<Pair<Int, Int>>
        get() = flagBytes.entries.map { it.key to it.value }
            .sortedWith(compareByDescending<Pair<Int, Int>> { it.second }.thenBy { it.first })
            .take(FLAG_VALUES_SHOWN)

    val rmssdAll: Double? get() = if (pairsAll > 0) sqrt(ssdAll / pairsAll) else null
    val rmssdTop: Double? get() = if (pairsTop > 0) sqrt(ssdTop / pairsTop) else null

    /** The strap-log line, or null when the session held no v24 record. Same text as Swift. */
    fun logLine(): String? {
        if (records == 0) return null
        fun pct(n: Int) = String.format(Locale.ROOT, "%.1f", n * 100.0 / records)
        fun ms(v: Double?) = v?.let { String.format(Locale.ROOT, "%.1f", it) } ?: "-"
        val parts = mutableListOf(
            "WHOOP 4.0 tail probe (#2945): records=$records",
            "conf<$LOW_CONFIDENCE=${pct(confidenceLow)}% mid=${pct(confidenceMid)}% top=${pct(confidenceTop)}%",
            "rmssd all=${ms(rmssdAll)} ms ($pairsAll pairs) top-only=${ms(rmssdTop)} ms ($pairsTop pairs)",
        )
        val a = counterFirst
        val b = counterLast
        if (a != null && b != null) {
            val hours = if (firstTs != null && lastTs != null) (lastTs!! - firstTs!!) / 3600.0 else 0.0
            parts.add("counter $a->$b (+${b - a} over ${String.format(Locale.ROOT, "%.1f", hours)} h, drops=$counterDrops)")
        } else {
            parts.add("counter -")
        }
        val lo = spo2Min
        val hi = spo2Max
        if (spo2Values > 0 && lo != null && hi != null) {
            val mean = String.format(Locale.ROOT, "%.1f", spo2Sum.toDouble() / spo2Values)
            parts.add("spo2 candidate windows=$spo2Windows values=$spo2Values mean=$mean range=$lo-$hi")
        } else {
            parts.add("spo2 candidate none")
        }
        val cov = coveragePercent
        val fa = firstTs
        val fb = lastTs
        if (cov != null && fa != null && fb != null) {
            parts.add(
                "coverage=${String.format(Locale.ROOT, "%.1f", cov)}% over " +
                    "${String.format(Locale.ROOT, "%.1f", (fb - fa) / 3600.0)} h " +
                    "(gaps>${COVERAGE_GAP_SECONDS}s=$gaps total=${gapSeconds / 60} min longest=$longestGap s)",
            )
        } else {
            parts.add("coverage -")
        }
        val flagTotal = flagBytes.values.sum()
        if (flagTotal > 0) {
            val top = topFlagBytes.joinToString(" ") { (b, n) ->
                String.format(Locale.ROOT, "0x%02x=%.1f%%", b, n * 100.0 / flagTotal)
            }
            parts.add("flag@84 ${flagBytes.size} values: $top")
        } else {
            parts.add("flag@84 -")
        }
        return parts.joinToString(" · ")
    }

    companion object {
        const val TOP_CONFIDENCE = 255
        const val LOW_CONFIDENCE = 150
        const val WINDOW_GAP_SECONDS = 120L
        const val COVERAGE_GAP_SECONDS = 5L
        const val FLAG_VALUES_SHOWN = 3
    }
}
