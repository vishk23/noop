package com.noop.core

import org.json.JSONArray
import org.json.JSONObject

/**
 * Fork (DX23876): the Forge pages' shared display figures from the core (`CoreForgeDisplay`), as iOS reads them:
 * pulse colour levels (`HeartRateColorScale`), the "Your day" heart summary (`DayHeartSummary`) and the metric
 * detail's normal range, 7-day mean and 30-day direction (`MetricDetailTrend`). Blocking; call off the main thread.
 */
object CoreForgeDisplay {
    /** The colour level 0..5 of each bpm, anchored at [restingHr] and the five zone lower edges [zoneLowerBpm]. */
    fun pulseLevels(bpm: List<Double>, zoneLowerBpm: List<Double>, restingHr: Double?): List<Double>? {
        if (!SwiftCore.available) return null
        val args = JSONObject().put("bpm", JSONArray(bpm)).put("zoneLowerBpm", JSONArray(zoneLowerBpm))
        if (restingHr != null) args.put("restingHR", restingHr)
        val json = SwiftCore.call("forge.pulseLevels", args.toString()) ?: return null
        return runCatching {
            val a = JSONObject(json).getJSONArray("levels")
            (0 until a.length()).map { a.getDouble(it) }
        }.getOrNull()
    }

    data class DaySummary(val restingBpm: Double?, val asleepLowBpm: Double?, val peakBpm: Double?, val peakTs: Long?,
                          val stressNow: Double?, val highStressMinutes: Int)

    /** [samples] as (unix seconds, bpm); [stress] as (bucket start, level 0..3 or null); one clock [now]. */
    fun daySummary(samples: List<Pair<Long, Double>>, sleepStart: Long?, sleepEnd: Long?, restingBpm: Double?,
                   stress: List<Pair<Long, Double?>>, now: Long): DaySummary? {
        if (!SwiftCore.available) return null
        val args = JSONObject()
            .put("samples", JSONArray().apply { samples.forEach { (t, b) -> put(JSONArray().put(t).put(b)) } })
            .put("stress", JSONArray().apply { stress.forEach { (t, l) -> put(JSONArray().put(t).put(l ?: JSONObject.NULL)) } })
            .put("now", now)
        if (sleepStart != null && sleepEnd != null) args.put("sleepStart", sleepStart).put("sleepEnd", sleepEnd)
        if (restingBpm != null) args.put("restingBpm", restingBpm)
        val json = SwiftCore.call("forge.daySummary", args.toString()) ?: return null
        return runCatching {
            val o = JSONObject(json)
            fun opt(n: String) = if (o.has(n) && !o.isNull(n)) o.getDouble(n) else null
            DaySummary(opt("restingBpm"), opt("asleepLowBpm"), opt("peakBpm"),
                       if (o.has("peakTs") && !o.isNull("peakTs")) o.getLong("peakTs") else null,
                       opt("stressNow"), o.optInt("highStressMinutes"))
        }.getOrNull()
    }

    /** [direction] is "rose", "fell", "steady" or null; [mean] as (unix seconds, value). */
    data class DetailTrend(val normalLow: Double?, val normalHigh: Double?, val mean: List<Pair<Long, Double>>,
                           val direction: String?)

    /** [metricKey] "hrv" or "rhr" gets a normal range; [points] as (unix seconds, value), the measure's whole history. */
    fun detailTrend(metricKey: String, points: List<Pair<Long, Double>>, now: Long): DetailTrend? {
        if (!SwiftCore.available) return null
        val args = JSONObject().put("key", metricKey).put("now", now)
            .put("points", JSONArray().apply { points.forEach { (t, v) -> put(JSONArray().put(t).put(v)) } })
        val json = SwiftCore.call("forge.detailTrend", args.toString()) ?: return null
        return runCatching {
            val o = JSONObject(json)
            fun opt(n: String) = if (o.has(n) && !o.isNull(n)) o.getDouble(n) else null
            val m = o.optJSONArray("mean") ?: JSONArray()
            DetailTrend(opt("normalLow"), opt("normalHigh"),
                        (0 until m.length()).map { m.getJSONArray(it).let { p -> p.getLong(0) to p.getDouble(1) } },
                        if (o.has("direction") && !o.isNull("direction")) o.getString("direction") else null)
        }.getOrNull()
    }

    /** One stage run: [stage] as the core names it ("wake", "light", "deep", "rem"), [start]/[end] in seconds. */
    data class StageRun(val stage: String, val start: Double, val end: Double)

    /** The night's stage runs smoothed for display (`StageRunSmoothing`, 90 s by default), as the iOS lanes draw them. */
    fun smoothStages(runs: List<StageRun>, minDuration: Double = 90.0): List<StageRun>? {
        if (!SwiftCore.available) return null
        val args = JSONObject()
            .put("runs", JSONArray().apply { runs.forEach { put(JSONArray().put(it.stage).put(it.start).put(it.end)) } })
            .put("minDuration", minDuration)
        val json = SwiftCore.call("forge.smoothStages", args.toString()) ?: return null
        return runCatching {
            val a = JSONObject(json).getJSONArray("runs")
            (0 until a.length()).map {
                val r = a.getJSONArray(it)
                StageRun(r.getString(0), r.getString(1).toDouble(), r.getString(2).toDouble())
            }
        }.getOrNull()
    }

    /** The detail page's verdict word (`MetricDetailTrend.rangeVerdict`): "above", "below", "in", or null. */
    fun rangeVerdict(latest: Double, window: List<Double>): String? {
        if (!SwiftCore.available) return null
        val args = JSONObject().put("latest", latest).put("window", JSONArray(window))
        val json = SwiftCore.call("forge.rangeVerdict", args.toString()) ?: return null
        return runCatching { JSONObject(json).let { if (it.isNull("verdict")) null else it.getString("verdict") } }.getOrNull()
    }

    /** A nightly vital on the wearer's usual band and the heart page's track (`VitalReadout.usualBand(key:)`). */
    data class UsualBand(val inside: Boolean, val personal: Boolean, val low: Double, val high: Double, val usual: Double?,
                         val position: Double, val bandLow: Double, val bandHigh: Double, val usualPosition: Double?)

    /** The usual band for [value] of the vital [key] ("hrv", "rhr", "resp", "spo2", "skin"), from its calendar
     *  [history] before the shown night (null = a missing night). Null for a key without a band. */
    fun usualBand(key: String, value: Double, history: List<Double?>): UsualBand? {
        if (!SwiftCore.available) return null
        val args = JSONObject().put("key", key).put("value", value)
            .put("history", JSONArray(history.map { it ?: JSONObject.NULL }))
        val json = SwiftCore.call("forge.usualBand", args.toString()) ?: return null
        return runCatching {
            val o = JSONObject(json)
            fun opt(k: String) = if (o.isNull(k)) null else o.getDouble(k)
            UsualBand(o.getString("band") == "inRange", o.getString("basis") == "personal", o.getDouble("low"),
                      o.getDouble("high"), opt("usual"), o.getDouble("position"), o.getDouble("bandLow"),
                      o.getDouble("bandHigh"), opt("usualPosition"))
        }.getOrNull()
    }

    /** The night against its need (`SleepNeedGap`): signed minutes (0 on the need), or null when there is no gap to say. */
    fun needGap(asleepMin: Double, needMin: Double): Int? {
        if (!SwiftCore.available) return null
        val args = JSONObject().put("asleepMin", asleepMin).put("needMin", needMin)
        val json = SwiftCore.call("forge.needGap", args.toString()) ?: return null
        return runCatching { JSONObject(json).let { if (it.isNull("signedMinutes")) null else it.getInt("signedMinutes") } }.getOrNull()
    }
}
