package com.noop.core

import android.content.Context
import org.json.JSONObject

/**
 * Fork (DX23876), Training Load plan Q76: the one training week (`training.week` in the core), as the load calendar
 * shows it: each day's strength and cardio bar measured against the wearer's usual day, the line of that usual day,
 * the sentence for an empty week and the words, all from the core (`LoadCalendarLayout`). Nothing here computes.
 */
object CoreTrainingWeekReader {
    data class Session(val id: String, val lane: String, val sport: String, val startTs: Long, val minutes: Int, val load: Double?)
    data class Day(val day: String, val isToday: Boolean, val isFuture: Boolean, val strength: Double?, val cardio: Double?,
                   val done: List<Session> = emptyList(), val plannedTitle: String? = null)
    /** One day as the calendar draws it (`LoadCalendarLayout`): bar heights as a share of the chart, and its words. */
    data class Drawn(val strength: Double?, val cardio: Double?, val spoken: String)
    data class Texts(val title: String, val previous: String, val next: String, val strength: String, val cardio: String,
                     val usual: String)
    data class Week(val days: List<Day>, val drawn: List<Drawn>, val usualLine: Double?, val empty: String?,
                    val learning: List<String>, val texts: Texts, val strengthUsual: Boolean = false, val cardioUsual: Boolean = false)

    fun read(context: Context, weekOffset: Int): Week? {
        if (!SwiftCore.available) return null
        val args = CoreTrainingGuidance.hostArgs(context).put("weekOffset", weekOffset)
        val json = SwiftCore.call("training.week", args.toString()) ?: return null
        return parse(json)
    }

    internal fun parse(json: String): Week? = runCatching {
            val o = JSONObject(json)
            fun d(x: JSONObject, k: String): Double? = if (x.has(k) && !x.isNull(k)) x.optDouble(k) else null
            val days = o.getJSONArray("days").let { a ->
                (0 until a.length()).map { i ->
                    val x = a.getJSONObject(i)
                    val done = x.optJSONArray("done")?.let { sessions ->
                        (0 until sessions.length()).map { j ->
                            val session = sessions.getJSONObject(j)
                            Session(session.getString("id"), session.getString("lane"), session.getString("sport"),
                                    session.getLong("startTs"), session.getInt("minutes"), d(session, "load"))
                        }
                    }.orEmpty()
                    val planned = x.optJSONArray("planned")?.let { entries ->
                        (0 until entries.length()).map { entries.getJSONObject(it) }
                            .firstOrNull { it.optString("id") == x.optString("primaryId") }?.optString("title")
                    }
                    Day(x.optString("day"), x.optBoolean("isToday"), x.optBoolean("isFuture"), d(x, "strengthLoad"),
                        d(x, "cardioLoad"), done, planned)
                }
            }
            val cal = o.getJSONObject("calendar")
            val drawn = cal.optJSONArray("days")?.let { a ->
                (0 until a.length()).map { i ->
                    val x = a.getJSONObject(i)
                    Drawn(d(x, "strength"), d(x, "cardio"), x.optString("spoken"))
                }
            }.orEmpty()
            val learning = cal.optJSONArray("learning")?.let { a -> (0 until a.length()).map { a.optString(it) } }.orEmpty()
            Week(days, drawn, d(cal, "usualLine"), cal.optString("empty").takeIf { cal.has("empty") && !cal.isNull("empty") },
                 learning,
                 Texts(cal.optString("title"), cal.optString("previous"), cal.optString("next"), cal.optString("strength"),
                       cal.optString("cardio"), cal.optString("usual")),
                 o.optJSONObject("strength")?.let { d(it, "usualHighPerDay") != null } == true,
                 o.optJSONObject("cardio")?.let { d(it, "usualHighPerDay") != null } == true)
        }.getOrNull()
}
