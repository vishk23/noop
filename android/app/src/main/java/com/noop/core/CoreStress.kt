package com.noop.core

import com.noop.analytics.DaytimeStress
import com.noop.data.DailyMetric
import org.json.JSONArray
import org.json.JSONObject

/**
 * Fork (DX23876), Android parity plan 1.3: today's daytime stress from the shared core (`CoreStress` in NoopCore),
 * which reads the core's union store and scores it as Apple's `StressDayCurve` does (`DaytimeStressDay`). The answer
 * maps onto the existing [DaytimeStress.Result], so the Stress screen and the widget draw it unchanged. Null when the
 * core is not available; the caller then keeps its Room path. Blocking; call off the main thread.
 */
object CoreStress {
    data class Day(val result: DaytimeStress.Result, val usesPersonalBaseline: Boolean,
                   /** How much of the scored day was calm, 0 to 1, null before any hour scores. Carried
                    *  from the core (`DaytimeStress.calmShare`) rather than counted here, so the two phones
                    *  say one share. */
                   val calmShare: Double? = null)

    fun day(personalBaseline: Boolean): Day? {
        if (!SwiftCore.available) return null
        return SwiftCore.call("stress.day", JSONObject().put("personal", personalBaseline).toString())?.let(::parse)
    }

    /** Today's union heart-rate fingerprint so far, or null when the core cannot tell. */
    fun fingerprint(): String? {
        if (!SwiftCore.available) return null
        val json = SwiftCore.call("stress.fingerprint", "{}") ?: return null
        return runCatching { JSONObject(json).getString("fingerprint") }.getOrNull()?.takeIf { it.isNotEmpty() }
    }

    internal fun parse(json: String): Day? {
        if (json == "null" || json.contains("\"error\"")) return null
        val o = JSONObject(json)
        fun hours(a: JSONArray?) = if (a == null) emptyList() else (0 until a.length()).map { hour(a.getJSONObject(it)) }
        val hours = hours(o.optJSONArray("hours"))
        return Day(
            DaytimeStress.Result(
                hours = hours, sustainedHigh = o.optBoolean("sustainedHigh"), sustainedRun = o.optInt("sustainedRun"),
                dayMean = o.dbl("dayMean"), peak = o.optJSONObject("peak")?.let(::hour),
                activityMaskedHours = o.optInt("activityMaskedHours"), highStressMinutes = o.optInt("highStressMinutes"),
                hrOnlyFallback = o.optBoolean("hrOnlyFallback"),
                timeline = o.optJSONArray("timeline")?.let { hours(it) } ?: hours,
            ),
            usesPersonalBaseline = o.optBoolean("usesPersonalBaseline"),
            calmShare = o.dbl("calmShare"),
        )
    }

    // MARK: - The daily score

    /** The Stress screen's daily reading from the core (`stress.daily`, `StressMath.daily`), the one Apple's screen
     *  computes: the scored day, its score, the deltas against its window and the daily trend. */
    data class Daily(val day: String, val score: Double, val usingStored: Boolean, val rhrToday: Int?,
                     val hrvToday: Double?, val rhrDelta: Double?, val hrvDelta: Double?,
                     val trend: List<Pair<String, Double>>)

    /**
     * Scores [days] (oldest first) with their [stored] stress rows and the two recalibration epochs (seconds, 0 when
     * never recalibrated). Null when the core is not available or there is no usable signal. Blocking; call off the
     * main thread.
     */
    fun daily(days: List<DailyMetric>, stored: Map<String, Double>, hrvEpochSeconds: Long,
              recoveryEpochSeconds: Long): Daily? {
        if (!SwiftCore.available) return null
        return SwiftCore.call("stress.daily", dailyArgs(days, stored, hrvEpochSeconds, recoveryEpochSeconds))
            ?.let(::parseDaily)
    }

    internal fun dailyArgs(days: List<DailyMetric>, stored: Map<String, Double>, hrvEpochSeconds: Long,
                           recoveryEpochSeconds: Long): String {
        val wire = JSONArray()
        for (d in days) {
            wire.put(JSONObject().put("day", d.day).apply {
                d.restingHr?.let { put("restingHr", it) }
                d.avgHrv?.let { put("avgHrv", it) }
            })
        }
        val rows = JSONObject()
        for ((day, value) in stored) rows.put(day, value)
        return JSONObject().put("days", wire).put("stored", rows)
            .put("hrvBaselineEpoch", hrvEpochSeconds.toDouble())
            .put("recoveryBaselineEpoch", recoveryEpochSeconds.toDouble()).toString()
    }

    internal fun parseDaily(json: String): Daily? {
        val o = runCatching { JSONObject(json) }.getOrNull() ?: return null
        if (o.has("error") || !o.has("score")) return null
        val trend = o.optJSONArray("trend")?.let { a ->
            (0 until a.length()).map { a.getJSONObject(it).let { p -> p.getString("day") to p.getDouble("value") } }
        }.orEmpty()
        return Daily(
            day = o.getString("day"), score = o.getDouble("score"), usingStored = o.optBoolean("usingStored"),
            rhrToday = if (o.has("rhrToday") && !o.isNull("rhrToday")) o.getInt("rhrToday") else null,
            hrvToday = o.dbl("hrvToday"), rhrDelta = o.dbl("rhrDelta"), hrvDelta = o.dbl("hrvDelta"), trend = trend,
        )
    }

    private fun hour(h: JSONObject) = DaytimeStress.HourPoint(
        hour = h.getInt("hour"), startTs = h.getLong("startTs"), level = h.dbl("level"), meanHr = h.dbl("meanHR"),
        rmssd = h.dbl("rmssd"), maskedForActivity = h.optBoolean("masked"),
    )

    private fun JSONObject.dbl(key: String): Double? = if (has(key) && !isNull(key)) getDouble(key) else null
}
