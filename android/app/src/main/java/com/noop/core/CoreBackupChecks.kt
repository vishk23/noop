package com.noop.core

import android.content.Context
import android.net.Uri
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * Fork (DX23876): the Backup page's checked list through the core (`BackupChecks`, decision 2026-12-08), so a backup
 * reads "Checked" or "Damaged" by the same rule as on the iPhone. The folder is a SAF tree: a file the core reads is
 * copied into the cache first and removed again. Blocking; call off the main thread.
 */
object CoreBackupChecks {
    /** One backup as the list hands it to the core. */
    data class FileFacts(val name: String, val size: Long, val onDevice: Boolean)

    /** What the core knows about the folder's backups, in the order they were given. */
    data class Listing(val states: List<String>, val due: String?, val usable: String?, val failing: Boolean)

    /** What a test restore found: `passed`, `damaged`, `needsSpace` (with [neededBytes]) or `couldNotCheck`. */
    data class Thorough(val result: String, val neededBytes: Long?)

    private fun facts(f: FileFacts) = JSONObject().put("name", f.name).put("size", f.size).put("onDevice", f.onDevice)

    /** [prune] drops the records of files no longer listed: only after a backup run, never on a mere listing. */
    fun list(files: List<FileFacts>, prune: Boolean = false): Listing? {
        if (!SwiftCore.available) return null
        val json = SwiftCore.call("backup.checks.list",
            JSONObject().put("files", JSONArray(files.map(::facts))).put("prune", prune).toString()) ?: return null
        return runCatching {
            val o = JSONObject(json)
            val states = o.getJSONArray("states").let { a -> List(a.length()) { a.getString(it) } }
            fun text(key: String) = if (o.isNull(key)) null else o.getString(key)
            Listing(states, text("due"), text("usable"), o.optBoolean("failing"))
        }.getOrNull()
    }

    /**
     * The suffix a backup carries while it is written, and which of [names] (every file in the backup folder) are
     * unfinished backups a stopped run left behind (core `backup.partials`). Null when the core is not loaded.
     */
    fun partials(names: List<String>): Pair<String, List<String>>? {
        if (!SwiftCore.available) return null
        val json = SwiftCore.call("backup.partials", JSONObject().put("names", JSONArray(names)).toString()) ?: return null
        return runCatching {
            val o = JSONObject(json)
            val leftovers = o.getJSONArray("leftovers").let { a -> List(a.length()) { a.getString(it) } }
            o.getString("suffix") to leftovers
        }.getOrNull()
    }

    /** True while backups keep failing (the Settings row's line). */
    fun failing(): Boolean {
        if (!SwiftCore.available) return false
        val json = SwiftCore.call("backup.checks.failing", "{}") ?: return false
        return runCatching { JSONObject(json).getBoolean("failing") }.getOrDefault(false)
    }

    /** Counts a backup run (`succeeded`, `writeFailed`, `folderUnavailable`); true when the bell should speak. */
    fun noteRun(outcome: String): Boolean {
        if (!SwiftCore.available) return false
        val json = SwiftCore.call("backup.checks.noteRun", JSONObject().put("outcome", outcome).toString()) ?: return false
        return runCatching { JSONObject(json).getBoolean("ring") }.getOrDefault(false)
    }

    /** Reads the backup at [uri] back against its fingerprint and records it; its new state, or null. */
    fun verify(context: Context, uri: Uri, file: FileFacts): String? = withCopy(context, uri) { copy ->
        val json = SwiftCore.call("backup.checks.verify",
            facts(file).put("path", copy.path).toString()) ?: return@withCopy null
        runCatching { JSONObject(json).getString("state") }.getOrNull()
    }

    /**
     * Restores the backup at [uri] into a throwaway store and opens it. The copy into the cache counts against the free
     * space: when the copy itself does not fit, the answer is `needsSpace` with an estimate of the whole need.
     */
    fun thorough(context: Context, uri: Uri, file: FileFacts): Thorough {
        if (!SwiftCore.available) return Thorough("couldNotCheck", null)
        val scratch = File(context.cacheDir, "backup-check").apply { mkdirs() }
        if (scratch.usableSpace < file.size + MARGIN) return Thorough("needsSpace", file.size * 4 + MARGIN)
        return withCopy(context, uri) { copy ->
            val json = SwiftCore.call("backup.checks.thorough",
                facts(file).put("path", copy.path).put("scratch", scratch.path)
                    .put("available", scratch.usableSpace).toString()) ?: return@withCopy null
            runCatching {
                val o = JSONObject(json)
                val needed = if (o.isNull("needed")) null else o.optLong("needed") + file.size
                Thorough(o.getString("result"), needed)
            }.getOrNull()
        } ?: Thorough("couldNotCheck", null)
    }

    /** The page's words (core `backup.texts`); [neededText], [freeText] and [whenText] fill the sentences that carry them. */
    fun texts(neededText: String? = null, freeText: String? = null, whenText: String? = null): Map<String, String> {
        if (!SwiftCore.available) return emptyMap()
        val args = JSONObject()
        if (neededText != null && freeText != null) args.put("neededText", neededText).put("freeText", freeText)
        if (whenText != null) args.put("when", whenText)
        val json = SwiftCore.call("backup.texts", args.toString()) ?: return emptyMap()
        return runCatching {
            val o = JSONObject(json)
            o.keys().asSequence().associateWith { o.getString(it) }
        }.getOrDefault(emptyMap())
    }

    private fun <T> withCopy(context: Context, uri: Uri, body: (File) -> T?): T? {
        val dir = File(context.cacheDir, "backup-check").apply { mkdirs() }
        val copy = File(dir, "checking.noopbak")
        return try {
            val copied = runCatching {
                context.contentResolver.openInputStream(uri)?.use { input -> copy.outputStream().use { input.copyTo(it) } }
            }.getOrNull()
            if (copied == null) null else body(copy)
        } finally {
            copy.delete()
        }
    }

    private const val MARGIN = 64L * 1024 * 1024
}
