package com.noop.core

import android.content.Context
import com.noop.ui.NoopPrefs
import org.json.JSONObject

/**
 * Fork (DX23876), Training Load plan Q35, Q36, Q40, Q78: the running times and the fitness test through the core
 * (`CoreFitness` there). The test rule, the result and every word come from the core; this keeps the stored list
 * under the iPhone's key (`fitness.fieldTests`) and parses what the screens show.
 */
object CoreFitness {
    const val KEY = "fitness.fieldTests"
    /** The test kinds as the core names them (`FitnessFieldTests.Kind`). */
    const val WALK_MILE = "walkMile"
    const val COOPER_12 = "cooper12"

    data class Progress(val state: String, val vo2max: Double?, val line: String)
    data class Texts(val title: String, val walkName: String, val runName: String, val walkHow: String,
                     val runHow: String, val strapNeeded: String, val start: String, val warning: String,
                     val paused: String)

    /** The stored list, for the core calls that read the measured VO2max. */
    fun stored(context: Context): String? = NoopPrefs.of(context).getString(KEY, null)

    /** One tick of a test workout (`fitness.progress`). */
    fun progress(kind: String, elapsedSeconds: Double, meters: Double, pulse: Int?, weightKg: Double, age: Int,
                 male: Boolean): Progress? {
        if (!SwiftCore.available) return null
        val args = JSONObject().put("kind", kind).put("elapsedSeconds", elapsedSeconds).put("meters", meters)
            .put("weightKg", weightKg).put("age", age).put("male", male).apply { if (pulse != null) put("pulse", pulse) }
        val o = SwiftCore.call("fitness.progress", args.toString())?.let { runCatching { JSONObject(it) }.getOrNull() }
            ?: return null
        return Progress(o.optString("state"), if (o.has("vo2max") && !o.isNull("vo2max")) o.optDouble("vo2max") else null,
                        o.optString("line"))
    }

    /** Stores a result through the core (`fitness.record`) and keeps the list it returns. */
    fun record(context: Context, kind: String, vo2max: Double) {
        if (!SwiftCore.available) return
        val prefs = NoopPrefs.of(context)
        val args = JSONObject().put("kind", kind).put("vo2max", vo2max)
            .apply { prefs.getString(KEY, null)?.let { put(KEY, it) }; prefs.getString(SELF_KEY, null)?.let { put(SELF_KEY, it) } }
        val list = SwiftCore.call("fitness.record", args.toString()) ?: return
        prefs.edit().putString(KEY, list).apply()
        // The six-minute walk lands with the self tests in the core (`recordFinished`); keep that list too.
        SwiftCore.call("fitness.selfRecord", JSONObject().toString())?.let { prefs.edit().putString(SELF_KEY, it).apply() }
    }

    /** The sport a test is recorded as, from the core (`FitnessFieldTests.Kind.sport`). */
    fun sport(kind: String): String =
        SwiftCore.call("fitness.sport", JSONObject().put("kind", kind).toString()) ?: "Running"

    const val SELF_KEY = "fitness.selfTests"
    data class SelfRow(val kind: String, val name: String, val how: String, val value: String?, val line: String,
                       val offer: Boolean, val logger: Boolean)
    data class SelfTestsView(val title: String, val note: String, val warning: String, val start: String,
                             val enter: String, val save: String, val finishWorkoutFirst: String, val rows: List<SelfRow>)

    /** The self tests (Q30, Q74) from the core: the three rows with the last result and how it compares. */
    fun selfTests(context: Context): SelfTestsView? {
        if (!SwiftCore.available) return null
        val prefs = NoopPrefs.of(context)
        val args = JSONObject().put("age", com.noop.ui.ProfileStore.from(context).age)
            .apply { prefs.getString(SELF_KEY, null)?.let { put(SELF_KEY, it) } }
        val o = SwiftCore.call("fitness.selfTests", args.toString())?.let { runCatching { JSONObject(it) }.getOrNull() } ?: return null
        val a = o.optJSONArray("rows") ?: return null
        val rows = (0 until a.length()).map { a.getJSONObject(it) }.map {
            SelfRow(it.optString("kind"), it.optString("name"), it.optString("how"),
                    it.optString("value").takeIf { v -> it.has("value") && !it.isNull("value") && v.isNotEmpty() },
                    it.optString("line"), it.optBoolean("offer"), it.optBoolean("logger"))
        }
        return SelfTestsView(o.optString("title"), o.optString("note"), o.optString("warning"), o.optString("start"),
                             o.optString("enter"), o.optString("save"), o.optString("finishWorkoutFirst"), rows)
    }

    /** Stores a counted result through the core and keeps the list it returns. */
    fun selfRecord(context: Context, kind: String, value: Int) {
        if (!SwiftCore.available) return
        val prefs = NoopPrefs.of(context)
        val args = JSONObject().put("kind", kind).put("value", value)
            .apply { prefs.getString(SELF_KEY, null)?.let { put(SELF_KEY, it) } }
        SwiftCore.call("fitness.selfRecord", args.toString())?.let { prefs.edit().putString(SELF_KEY, it).apply() }
    }

    fun texts(): Texts? {
        if (!SwiftCore.available) return null
        val o = SwiftCore.call("fitness.texts", "{}")?.let { runCatching { JSONObject(it) }.getOrNull() } ?: return null
        fun s(k: String) = o.optString(k)
        return Texts(s("title"), s("walkName"), s("runName"), s("walkHow"), s("runHow"), s("strapNeeded"), s("start"),
                     s("warning"), s("paused"))
    }

    data class ProfileRow(val dimension: String, val name: String, val direction: String, val text: String, val shortText: String)
    data class Profile(val title: String, val headline: String, val headlineDirection: String?, val comparedWith: String,
                       val rows: List<ProfileRow>)

    /** "Your fitness" (Q74) from the core (`fitness.profile`), the same readings and words as the iPhone. */
    fun profile(context: Context): Profile? {
        if (!SwiftCore.available) return null
        val p = com.noop.ui.ProfileStore.from(context)
        val args = JSONObject().apply {
            if (p.vo2maxManual > 0 && p.vo2maxManualDay.length == 10)
                put("manualVO2max", p.vo2maxManual).put("manualVO2maxDay", p.vo2maxManualDay)
            stored(context)?.let { put(KEY, it) }
        }
        val o = SwiftCore.call("fitness.profile", args.toString())?.let { runCatching { JSONObject(it) }.getOrNull() }
            ?: return null
        val rows = o.optJSONArray("rows")?.let { a ->
            (0 until a.length()).map { i -> a.getJSONObject(i).let { ProfileRow(it.optString("dimension"), it.optString("name"), it.optString("direction"),
                                                                    it.optString("text"), it.optString("shortText")) } }
        }.orEmpty()
        return Profile(o.optString("title"), o.optString("headline"),
                       o.optString("headlineDirection").takeIf { o.has("headlineDirection") && !o.isNull("headlineDirection") },
                       o.optString("comparedWith"), rows)
    }

    data class WhatWorksRow(val id: String, val factor: String, val outcome: String, val stage: String,
                            val stageText: String, val detail: String, val difference: Double?, val low: Double?,
                            val high: Double?, val counted: Int, val needed: Int)
    data class WhatWorks(val title: String, val intro: String, val worseEnd: String, val betterEnd: String,
                         val compactCount: Int, val showAll: String, val showFewer: String, val rows: List<WhatWorksRow>)

    /** "What works for you" (Q50 to Q52) from the core (`fitness.whatWorks`), the same findings and words as the iPhone. */
    fun whatWorks(): WhatWorks? {
        if (!SwiftCore.available) return null
        val o = SwiftCore.call("fitness.whatWorks", "{}")?.let { runCatching { JSONObject(it) }.getOrNull() } ?: return null
        val rows = o.optJSONArray("rows")?.let { a ->
            (0 until a.length()).map { i -> a.getJSONObject(i).let {
                fun num(k: String) = if (it.has(k) && !it.isNull(k)) it.optDouble(k) else null
                WhatWorksRow(it.optString("id"), it.optString("factor"), it.optString("outcome"), it.optString("stage"),
                             it.optString("stageText"), it.optString("detail"), num("difference"), num("low"), num("high"),
                             it.optInt("counted"), it.optInt("needed", 8))
            } }
        }.orEmpty()
        return WhatWorks(o.optString("title"), o.optString("intro"), o.optString("worseEnd"), o.optString("betterEnd"),
                         o.optInt("compactCount", 2), o.optString("showAll"), o.optString("showFewer"), rows)
    }
}
