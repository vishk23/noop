package com.noop.core

import org.json.JSONArray
import org.json.JSONObject

/**
 * Fork (DX23876), onboarding round 7: what matters to the wearer and the tiles it proposes, from the shared core
 * (`OnboardingPackage`, ops `onboarding.packages` and `onboarding.tiles`), in the wearer's language, with the
 * pages' own words. Blocking; call off the main thread.
 */
object CoreOnboarding {
    data class Package(val id: String, val title: String, val blurb: String, val symbol: String, val color: String)
    data class Tile(val id: String, val title: String, val sentence: String, val kind: String, val key: String?,
                    val symbol: String = "", val color: String = "")
    data class Packages(val packages: List<Package>, val maxPicked: Int, val labels: Map<String, String>)

    fun packages(): Packages {
        val empty = Packages(emptyList(), 3, emptyMap())
        if (!SwiftCore.available) return empty
        val o = SwiftCore.call("onboarding.packages", "{}")?.let { runCatching { JSONObject(it) }.getOrNull() } ?: return empty
        val a = o.optJSONArray("packages") ?: JSONArray()
        val labels = o.optJSONObject("labels")?.let { l -> l.keys().asSequence().associateWith { l.getString(it) } } ?: emptyMap()
        return Packages((0 until a.length()).map { a.getJSONObject(it).let { p ->
            Package(p.getString("id"), p.getString("title"), p.getString("blurb"), p.optString("symbol"), p.optString("color")) } },
            o.optInt("maxPicked", 3), labels)
    }

    /** The tiles the ranked picks propose; [save] keeps the picks for whatever reads them later. */
    fun tiles(picked: List<String>, save: Boolean): List<Tile> {
        if (!SwiftCore.available) return emptyList()
        val args = JSONObject().put("picked", JSONArray(picked)).put("save", save).toString()
        val o = SwiftCore.call("onboarding.tiles", args)?.let { runCatching { JSONObject(it) }.getOrNull() } ?: return emptyList()
        val a = o.optJSONArray("tiles") ?: return emptyList()
        return (0 until a.length()).map { a.getJSONObject(it).let { t ->
            Tile(t.getString("id"), t.getString("title"), t.getString("sentence"), t.getString("kind"),
                 if (t.isNull("key")) null else t.optString("key").takeIf { k -> k.isNotEmpty() },
                 t.optString("symbol"), t.optString("color")) } }
    }

    fun heartLine(bpm: Int): String =
        SwiftCore.call("onboarding.heartLine", JSONObject().put("bpm", bpm).toString())
            ?.let { runCatching { JSONObject(it).optString("text") }.getOrNull() }.orEmpty()
}

/**
 * The four looks (`ForgeLook` in the core, op `looks.list`): each writes the same appearance keys iOS writes, into
 * this app's settings, and the open screens redraw from the stores that hold them.
 */
object CoreLooks {
    data class Setting(val key: String, val string: String?, val bool: Boolean?, val int: Int?)
    data class Look(val id: String, val title: String, val blurb: String, val settings: List<Setting>,
                    val symbol: String = "", val color: String = "")

    fun list(): List<Look> {
        if (!SwiftCore.available) return emptyList()
        val o = SwiftCore.call("looks.list", "{}")?.let { runCatching { JSONObject(it) }.getOrNull() } ?: return emptyList()
        val a = o.optJSONArray("looks") ?: return emptyList()
        return (0 until a.length()).map { i ->
            val l = a.getJSONObject(i)
            val s = l.getJSONArray("settings")
            Look(l.getString("id"), l.getString("title"), l.getString("blurb"), (0 until s.length()).map { j ->
                val x = s.getJSONObject(j)
                Setting(x.getString("key"), if (x.has("string")) x.getString("string") else null,
                        if (x.has("bool")) x.getBoolean("bool") else null, if (x.has("int")) x.getInt("int") else null)
            }, l.optString("symbol"), l.optString("color"))
        }
    }

    /** Writes [look] into the app's settings and reloads the appearance stores so every open screen repaints. */
    fun apply(context: android.content.Context, look: Look) {
        val e = context.getSharedPreferences(com.noop.ui.NoopPrefs.NAME, android.content.Context.MODE_PRIVATE).edit()
        look.settings.forEach { s ->
            s.string?.let { e.putString(s.key, it) }
            s.bool?.let { e.putBoolean(s.key, it) }
            s.int?.let { e.putInt(s.key, it) }
        }
        e.apply()
        com.noop.ui.forge.ForgeColorProfile.load(context)
        com.noop.ui.forge.ScoreRingStyle.load(context)
        com.noop.ui.forge.ForgeBackground.load(context)
    }

    /** The look whose settings are all in place, or null. */
    fun current(context: android.content.Context, looks: List<Look>): String? {
        val p = context.getSharedPreferences(com.noop.ui.NoopPrefs.NAME, android.content.Context.MODE_PRIVATE)
        return looks.firstOrNull { look -> look.settings.all { s ->
            when {
                s.string != null -> p.getString(s.key, null) == s.string
                s.bool != null -> p.contains(s.key) && p.getBoolean(s.key, false) == s.bool
                s.int != null -> p.contains(s.key) && p.getInt(s.key, -1) == s.int
                else -> true
            }
        } }?.id
    }
}
