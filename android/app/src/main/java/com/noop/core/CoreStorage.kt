package com.noop.core

import android.content.Context
import org.json.JSONObject

/**
 * Fork (DX23876), Settings parity package 5 (DB-09): the Storage page's numbers for the core's database
 * (`storage.report`, `storage.cleanUp`, the Swift `CoreStorage`). The import scratch folders in the app's cache are
 * plain files the page reads itself (`ForgeSettingsStorage`).
 */
object CoreStorage {
    /** The database with its write-ahead log in bytes, or null when the core is absent or has no file. */
    fun databaseBytes(context: Context): Long? = runCatching {
        if (!CoreShadow.openStore(context)) return@runCatching null
        parseBytes(JSONObject(SwiftCore.call("storage.report", "{}") ?: return@runCatching null))
    }.getOrNull()

    /** Folds the write-ahead log back into the database file. The database size afterwards, null when unknown. */
    fun cleanUp(context: Context): Long? = runCatching {
        if (!CoreShadow.openStore(context)) return@runCatching null
        parseBytes(JSONObject(SwiftCore.call("storage.cleanUp", "{}") ?: return@runCatching null))
    }.getOrNull()

    /** One table of the footprint; [count] says how many there are, [key] is null when it did not answer. */
    data class Table(val count: Int, val key: String?, val rows: Int, val bytes: Int)

    /** Table [index], rows estimated rather than counted (the Swift `tableFootprint`). Null when the core has no store. */
    fun table(context: Context, index: Int): Table? = runCatching {
        if (!CoreShadow.openStore(context)) return@runCatching null
        parseTable(JSONObject(SwiftCore.call("storage.table", JSONObject().put("index", index).toString())
            ?: return@runCatching null))
    }.getOrNull()

    /** All raw rows together, estimated; what could not be read counts as nothing. */
    fun estimatedRows(): Int = runCatching {
        var sum = 0
        var index = 0
        while (true) {
            val table = parseTable(JSONObject(SwiftCore.call("storage.table",
                JSONObject().put("index", index).toString()) ?: break)) ?: break
            sum += table.rows
            index += 1
            if (index >= table.count) break
        }
        sum
    }.getOrDefault(0)

    internal fun parseTable(answer: JSONObject): Table? {
        if (!answer.has("count")) return null
        val key = if (answer.isNull("key")) null else answer.optString("key").takeIf { it.isNotEmpty() }
        return Table(answer.optInt("count"), key, answer.optInt("rows"), answer.optInt("bytes"))
    }

    /** How far a log is, by the core's own steps (`LogBuildFlow`). */
    fun logPercent(flow: String, step: String, part: Double): Int = runCatching {
        JSONObject(SwiftCore.call("log.percent", JSONObject().put("flow", flow).put("step", step)
            .put("part", part).toString()) ?: "").optInt("percent")
    }.getOrDefault(0)

    internal fun parseBytes(answer: JSONObject): Long? = if (answer.has("db") && !answer.isNull("db")) answer.optLong("db") else null
}
