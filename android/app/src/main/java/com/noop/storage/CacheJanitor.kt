package com.noop.storage

import android.content.Context
import java.io.File

/**
 * Keeps the app's cache folder from growing without bound (DX23876/noop#91: 46.6 GB after three days of refreshes).
 *
 * Everything under `cacheDir` is disposable by Android's own contract, and a tester's clearing it changed nothing but
 * the size. Until the strap log's Storage line names what fills it, this does not guess at a cause: when the folder
 * passes [BUDGET_BYTES] it removes every top-level entry not touched for [IDLE_MS], so an import, backup or share in
 * progress is left alone, and records which entries went and how large they were. That record is printed beside the
 * Storage line in every strap log, which is what will name the writer to fix.
 */
object CacheJanitor {
    /** Above this the folder is trimmed. Far beyond anything the app stages on purpose (a backup, a food pack). */
    const val BUDGET_BYTES = 1L * 1024 * 1024 * 1024

    /** An entry written more recently may belong to work still running. */
    const val IDLE_MS = 60L * 60 * 1000

    private const val PREFS = "noop_cache_janitor"
    private const val KEY_LAST = "last"

    /** One top-level entry of the cache: its name, bytes and last change. */
    internal data class Entry(val name: String, val bytes: Long, val modifiedMs: Long)

    /** The entries to remove, or none while the folder is within budget. Pure for the test. */
    internal fun toRemove(entries: List<Entry>, nowMs: Long): List<Entry> {
        if (entries.sumOf { it.bytes } <= BUDGET_BYTES) return emptyList()
        return entries.filter { nowMs - it.modifiedMs > IDLE_MS }.sortedByDescending { it.bytes }
    }

    /** The line kept for the strap log: when, how much, and the three largest entries removed. Pure for the test. */
    internal fun summary(removed: List<Entry>, nowMs: Long): String {
        val mb = removed.sumOf { it.bytes } / (1024 * 1024)
        val top = removed.take(3).joinToString(", ") { "${it.name} ${it.bytes / (1024 * 1024)} MB" }
        val at = java.time.Instant.ofEpochMilli(nowMs).toString().take(16).replace('T', ' ')
        return "$mb MB removed at $at UTC ($top)"
    }

    /** Trims the cache when it is over budget. Blocking file work; call off the main thread. */
    fun run(context: Context, nowMs: Long = System.currentTimeMillis()) {
        val root = context.applicationContext.cacheDir ?: return
        val files = root.listFiles().orEmpty()
        val entries = files.map { Entry(it.name, sizeOf(it), newestChange(it)) }
        val removed = toRemove(entries, nowMs)
        if (removed.isEmpty()) return
        val names = removed.map { it.name }.toSet()
        files.filter { it.name in names }.forEach { it.deleteRecursively() }
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString(KEY_LAST, summary(removed, nowMs)).apply()
    }

    /** The last trim as [summary] wrote it, or null when the cache never needed one. */
    fun lastTrim(context: Context): String? =
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY_LAST, null)

    private fun sizeOf(file: File): Long = if (file.isDirectory) file.walkTopDown().filter { it.isFile }.sumOf { it.length() } else file.length()

    /** A folder counts as busy when anything inside it changed recently, not only the folder entry itself. */
    private fun newestChange(file: File): Long =
        if (file.isDirectory) file.walkTopDown().maxOfOrNull { it.lastModified() } ?: file.lastModified() else file.lastModified()
}
