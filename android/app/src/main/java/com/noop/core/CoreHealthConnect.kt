package com.noop.core

import com.noop.data.AppleDaily
import com.noop.data.AppleStepHour
import com.noop.data.DailyMetric
import com.noop.data.MetricSeriesRow
import com.noop.data.WorkoutRow
import org.json.JSONArray
import org.json.JSONObject

/**
 * Files what a Health Connect import read (`HealthConnectRows` in the shared core): the core merges records of one
 * session, writes only what is new or changed, and names those rows. Values that were not read are left out, so they
 * never empty a stored one (DX23876/noop#72).
 */
object CoreHealthConnect {

    /** The rows of one import that were new or changed. */
    data class Changed(
        val days: Set<String>, val metricDays: Set<String>, val measurements: Int, val workouts: Set<Pair<Long, String>>,
    )

    fun store(days: List<AppleDaily>, hours: List<AppleStepHour>, series: List<MetricSeriesRow>,
              metrics: List<DailyMetric>, workouts: List<WorkoutRow>): Changed {
        val rows = rows(days, hours, series, metrics, workouts)
        val answer = JSONObject(SwiftCore.call("healthConnect.store", JSONObject().put("rows", rows).toString()))
        if (answer.has("error")) throw CoreDb.SqlException(answer.optString("detail", answer.optString("error")))
        CoreShadow.noteDataChanged()
        return changed(answer.optJSONObject("changed") ?: JSONObject())
    }

    internal fun rows(days: List<AppleDaily>, hours: List<AppleStepHour>, series: List<MetricSeriesRow>,
                      metrics: List<DailyMetric>, workouts: List<WorkoutRow>): JSONObject = JSONObject()
        .put("appleDaily", JSONArray(days.map { row("deviceId" to it.deviceId, "day" to it.day, "steps" to it.steps,
            "activeKcal" to it.activeKcal, "basalKcal" to it.basalKcal, "vo2max" to it.vo2max, "avgHr" to it.avgHr,
            "weightKg" to it.weightKg) }))
        .put("appleStepHour", JSONArray(hours.map { row("deviceId" to it.deviceId, "ts" to it.ts, "steps" to it.steps) }))
        .put("metricSeries", JSONArray(series.map { row("deviceId" to it.deviceId, "day" to it.day, "key" to it.key,
            "value" to it.value) }))
        .put("dailyMetric", JSONArray(metrics.map { row("deviceId" to it.deviceId, "day" to it.day,
            "totalSleepMin" to it.totalSleepMin, "restingHr" to it.restingHr, "avgHrv" to it.avgHrv,
            "spo2Pct" to it.spo2Pct, "respRateBpm" to it.respRateBpm, "exerciseCount" to it.exerciseCount) }))
        .put("workout", JSONArray(workouts.map { row("deviceId" to it.deviceId, "startTs" to it.startTs,
            "sport" to it.sport, "endTs" to it.endTs, "source" to it.source, "durationS" to it.durationS,
            "energyKcal" to it.energyKcal, "avgHr" to it.avgHr, "maxHr" to it.maxHr, "distanceM" to it.distanceM,
            "notes" to it.notes, "routePolyline" to it.routePolyline) }))

    internal fun changed(o: JSONObject): Changed {
        fun list(table: String): List<JSONObject> =
            o.optJSONArray(table)?.let { a -> List(a.length()) { a.getJSONObject(it) } }.orEmpty()
        return Changed(
            days = list("appleDaily").mapTo(HashSet()) { it.getString("day") },
            metricDays = list("dailyMetric").mapTo(HashSet()) { it.getString("day") },
            measurements = list("metricSeries").count { it.getString("key") !in setOf("weight", "bmi") },
            workouts = list("workout").mapTo(HashSet()) { it.getLong("startTs") to it.getString("sport") },
        )
    }

    private fun row(vararg values: Pair<String, Any?>): JSONObject = JSONObject().apply {
        for ((name, value) in values) if (value != null) put(name, value)
    }
}
