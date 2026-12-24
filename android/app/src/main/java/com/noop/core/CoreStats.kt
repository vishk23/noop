package com.noop.core

import org.json.JSONArray
import org.json.JSONObject

/**
 * Fork (DX23876), Training Load plan Q53 and Q76: every correlation a screen shows, and whether it is called clear,
 * from the core's one engine and one significance rule (`stats.correlate`: `CorrelationEngine` and
 * `SignificanceRule`, Benjamini–Hochberg at q 0.10 over the screen's family). No Pearson and no threshold of its own
 * is left on this phone, so the comparison, Insights, the Mind section and the lab book say what the iPhone says.
 */
object CoreStats {
    /** One correlation: its r, the paired days it rests on, and whether the rule calls it clear. */
    data class Result(val r: Double, val n: Int, val clear: Boolean)

    sealed interface Item {
        /** Two day series, [b] read [lag] days after [a]. */
        data class Series(val a: List<Pair<String, Double>>, val b: List<Pair<String, Double>>, val lag: Int = 0) : Item
        /** Ready pairs. */
        data class Pairs(val xy: List<Pair<Double, Double>>) : Item
    }

    /** One family: one answer per item, null where no correlation can be formed (or the core is not there). */
    fun correlate(items: List<Item>): List<Result?> {
        if (items.isEmpty() || !SwiftCore.available) return items.map { null }
        fun series(s: List<Pair<String, Double>>) = JSONArray(s.map { JSONArray().put(it.first).put(it.second) })
        val arr = JSONArray(items.map { item ->
            when (item) {
                is Item.Series -> JSONObject().put("a", series(item.a)).put("b", series(item.b)).put("lag", item.lag)
                is Item.Pairs -> JSONObject().put("xy", JSONArray(item.xy.map { JSONArray().put(it.first).put(it.second) }))
            }
        })
        val json = SwiftCore.call("stats.correlate", JSONObject().put("items", arr).toString()) ?: return items.map { null }
        return runCatching {
            val out = JSONArray(json)
            (0 until out.length()).map { i ->
                out.optJSONObject(i)?.let { Result(it.optDouble("r"), it.optInt("n"), it.optBoolean("clear")) }
            }
        }.getOrElse { items.map { null } }
    }
}
