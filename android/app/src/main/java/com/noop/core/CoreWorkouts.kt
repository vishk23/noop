package com.noop.core

import android.content.Context
import com.noop.data.HrSample
import com.noop.ui.ProfileStore
import org.json.JSONObject

/** A recorded workout's calories, and the changes to stored workouts the shared core makes. */
object CoreWorkouts {
    /**
     * Calories of a workout recorded here from its heart rate [samples], priced by the core as the iPhone prices its
     * own (`workout.energy`, `LiveSessionEnergy`). [restingHR] is today's shown resting heart rate, null before today
     * has one; [distanceM] only where it was measured. Null without a core or when nothing can price the session (no
     * body data): the workout is saved without a figure, as on the iPhone. Blocking; call off the main thread.
     */
    fun energy(context: Context, profile: ProfileStore, samples: List<HrSample>, sport: String, startTs: Long,
               restingHR: Double?, distanceM: Double?): Double? {
        val args = JSONObject().withGoalProfile(profile).put("sex", profile.sex)
            .put("formulaLog", CoreEnergyPlan.formulaLog(context))
            .put("measuredBasal", CoreEnergyPlan.measuredBasal(context))
            .put("hr", CoreMath.hr(samples, { it.ts }, { it.bpm })).put("sport", sport).put("startTs", startTs)
        restingHR?.let { args.put("restingHR", it) }
        distanceM?.let { args.put("distanceM", it) }
        return CoreMath.call("workout.energy", args)?.let { CoreMath.optDouble(it, "kcal") }
    }

    /** The sources a row can be removed from; the core refuses every other one. */
    fun canRemove(source: String): Boolean = namespace(source) != null

    /** A lifting session from a Hevy account or a Hevy or Liftosaur file. It has sets behind it, which an edited copy
     *  would not carry, so it is deleted or copied but never edited in place. */
    fun isStrengthImport(source: String): Boolean = isHevyAccount(source) || namespace(source) == LIFTING

    fun isHevyAccount(source: String): Boolean = namespace(source) == HEVY

    fun isHealthConnect(source: String): Boolean = namespace(source) == HEALTH_CONNECT

    /** An imported GPX, TCX or FIT file (`ActivityFileImporter`), which is not kept in a health store. */
    fun isActivityFile(source: String): Boolean = namespace(source) == ACTIVITY_FILE

    /** True when the import is gone from the store and marked so it stays away. */
    fun removeImported(source: String, startTs: Long): Boolean {
        val device = namespace(source) ?: return false
        if (!SwiftCore.available) return false
        val answer = SwiftCore.call("workout.removeImported",
            JSONObject().put("deviceId", device).put("startTs", startTs).toString()) ?: return false
        val done = runCatching { JSONObject(answer).optBoolean("ok") }.getOrDefault(false)
        if (done) CoreShadow.noteDataChanged()
        return done
    }

    private const val HEALTH_CONNECT = "health-connect"
    private const val ACTIVITY_FILE = "activity-file"
    private const val HEVY = "hevy"
    private const val LIFTING = "lifting"

    /**
     * Mirrors `WhoopStore.removableImportSources`: the core refuses any namespace outside it. An activity fetched
     * from intervals.icu (source `intervals`, `WorkoutSource.intervalsICUSource`) is an activity file stored in the
     * activity-file namespace.
     */
    private fun namespace(source: String): String? = when (source.lowercase()) {
        "apple-health", "apple_health" -> "apple-health"
        HEALTH_CONNECT -> HEALTH_CONNECT
        ACTIVITY_FILE, INTERVALS -> ACTIVITY_FILE
        HEVY -> HEVY
        LIFTING -> LIFTING
        else -> null
    }

    private const val INTERVALS = "intervals"
}
