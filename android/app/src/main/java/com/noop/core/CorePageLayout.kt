package com.noop.core

import android.content.Context
import com.noop.ui.NoopPrefs
import org.json.JSONArray
import org.json.JSONObject

/**
 * The arrangement of Sleep, Training and Health (package 9; Training since #96), as iOS's `ForgePageLayoutStore`: the
 * order and the hidden sections are kept in this phone's preferences under the page's keys, and every rule (a new
 * section lands after its default neighbour, unknown names are dropped, moving, one step, hiding) is the core's
 * `PageSectionLayout`, reached through `page.layout.*`.
 */
object CorePageLayout {
    const val SLEEP = "sleep"
    const val TRAINING = "training"
    const val HEALTH = "health"

    /** Training's six sections, in the core's spelling. */
    const val ADVICE = "advice"
    const val PLANS = "plans"
    const val LIBRARY = "library"
    const val MUSCLES = "muscles"
    const val BODY = "body"
    const val WEEK = "week"

    /** Set once the hint that cards can be held has been seen or used (`ArrangeablePage.hintSeenKey`). */
    const val HINT_SEEN_KEY = "pages.arrange.hintSeen"

    data class Layout(val page: String, val order: List<String>, val hidden: Set<String>, val visible: List<String>,
                      val isDefault: Boolean) {
        val hiddenInOrder: List<String> get() = order.filter { it in hidden }
        fun isVisible(section: String) = section !in hidden
    }

    /** Each page's sections in their default order, as `ArrangeablePage.sections`; used only while the core cannot answer. */
    private fun sections(page: String): List<String> = when (page) {
        SLEEP -> listOf("night", "details", "tonight", "history")
        TRAINING -> listOf(ADVICE, PLANS, LIBRARY, MUSCLES, BODY, WEEK)
        else -> listOf("vitals", "cycle", "longTerm", "areas")
    }

    /** The layout before the core answers, and when it cannot: every section, in the default order. */
    fun standard(page: String): Layout = sections(page).let { Layout(page, it, emptySet(), it, true) }

    /** The keys the core names (`ArrangeablePage.orderKey`); Training keeps the ones it had since #96. */
    private fun orderKey(page: String) = "forge.$page.sectionOrder"
    private fun hiddenKey(page: String) = if (page == TRAINING) "forge.training.hiddenSections" else "forge.$page.hiddenSections"

    fun load(context: Context, page: String): Layout = call(context, page, "page.layout.resolve", JSONObject())

    /** [section] dropped on [onto], taking its place. */
    fun move(context: Context, page: String, section: String, onto: String): Layout =
        call(context, page, "page.layout.move", JSONObject().put("section", section).put("onto", onto))

    /** [section] one place earlier or later among the shown sections. */
    fun step(context: Context, page: String, section: String, earlier: Boolean): Layout =
        call(context, page, "page.layout.step", JSONObject().put("section", section).put("earlier", earlier))

    fun setHidden(context: Context, page: String, section: String, hidden: Boolean): Layout =
        call(context, page, "page.layout.hide", JSONObject().put("section", section).put("hidden_", hidden))

    fun reset(context: Context, page: String): Layout {
        NoopPrefs.of(context).edit().remove(orderKey(page)).remove(hiddenKey(page)).apply()
        return load(context, page)
    }

    private fun call(context: Context, page: String, op: String, args: JSONObject): Layout {
        if (!SwiftCore.available) return standard(page)
        val prefs = NoopPrefs.of(context)
        args.put("page", page)
        prefs.getString(orderKey(page), null)?.let { runCatching { args.put("order", JSONArray(it)) } }
        prefs.getString(hiddenKey(page), null)?.let { runCatching { args.put("hidden", JSONArray(it)) } }
        val o = SwiftCore.call(op, args.toString())?.let { runCatching { JSONObject(it) }.getOrNull() }
            ?.takeIf { !it.has("error") } ?: return standard(page)
        fun list(k: String) = o.optJSONArray(k)?.let { a -> (0 until a.length()).map { a.optString(it) } }.orEmpty()
        val layout = Layout(page, list("order"), list("hidden").toSet(), list("visible"), o.optBoolean("isDefault", true))
        // As iOS: a layout that is the default keeps nothing, so a later default change reaches it.
        val order = o.optString("orderKey", orderKey(page))
        val hidden = o.optString("hiddenKey", hiddenKey(page))
        val edit = prefs.edit()
        if (layout.isDefault) edit.remove(order).remove(hidden)
        else edit.putString(order, JSONArray(layout.order).toString()).putString(hidden, JSONArray(layout.hiddenInOrder).toString())
        edit.apply()
        return layout
    }
}
