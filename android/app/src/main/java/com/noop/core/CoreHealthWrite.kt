package com.noop.core

import android.content.Context
import com.noop.ui.NoopPrefs
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

/**
 * The kinds NOOP writes to Health Connect and the wearer's switch for each. The list and what an untouched switch
 * means come from the shared core (`HealthWriteKind`), as on the iPhone. Without the core nothing is written: it
 * also holds everything there would be to write.
 */
object CoreHealthWrite {
    const val SLEEP = "sleep"
    const val HEART_RATE = "heartRate"
    const val VITALS = "vitals"
    const val WORKOUTS = "workouts"
    const val WEIGHT = "weight"
    const val STEPS = "steps"

    data class Kind(val id: String, val onByDefault: Boolean)

    data class StepSlot(val id: String, val startTs: Long, val endTs: Long, val steps: Long)

    /** One day to write again: its slots, the records it no longer holds and what to remember once it landed. */
    data class StepDay(val day: String, val witness: String, val slots: List<StepSlot>, val retired: List<String>)

    @Volatile private var cached: List<Kind> = emptyList()

    /** Waits for the core the first time; call off the main thread. */
    fun kinds(): List<Kind> = cached.ifEmpty {
        parseKinds(runCatching { SwiftCore.call("health.writeKinds", "{}") }.getOrNull()).also { cached = it }
    }

    /** The kinds switched on. The first call waits for the core, so it never runs on the main thread. */
    suspend fun enabled(context: Context): Set<String> = withContext(Dispatchers.IO) { enabled(context, kinds()) }

    fun enabled(context: Context, kinds: List<Kind>): Set<String> =
        kinds.filter { NoopPrefs.hcWriteKind(context, it.id, it.onByDefault) }.map { it.id }.toSet()

    /** The strap's step days that changed since [written]; null when the core could not answer. */
    fun stepDays(deviceId: String, ticksPerStep: Double, fromTs: Long, nowTs: Long,
                 written: Map<String, String>, timeZone: String): List<StepDay>? {
        val args = JSONObject().put("deviceId", deviceId).put("ticksPerStep", ticksPerStep).put("fromTs", fromTs)
            .put("nowTs", nowTs).put("written", JSONObject(written)).put("timeZone", timeZone)
        return parseStepDays(SwiftCore.call("health.stepDays", args.toString()))
    }

    internal fun parseKinds(json: String?): List<Kind> = runCatching {
        JSONObject(json ?: return emptyList()).getJSONArray("kinds").objects()
            .map { Kind(it.getString("id"), it.getBoolean("onByDefault")) }
    }.getOrDefault(emptyList())

    internal fun parseStepDays(json: String?): List<StepDay>? = runCatching {
        JSONObject(json ?: return null).getJSONArray("days").objects().map { d ->
            StepDay(
                day = d.getString("day"), witness = d.getString("witness"),
                slots = d.getJSONArray("slots").objects().map {
                    StepSlot(it.getString("id"), it.getLong("startTs"), it.getLong("endTs"), it.getLong("steps"))
                },
                retired = d.getJSONArray("retired").let { a -> (0 until a.length()).map(a::getString) },
            )
        }
    }.getOrNull()

    private fun JSONArray.objects(): List<JSONObject> = (0 until length()).map(::getJSONObject)
}
