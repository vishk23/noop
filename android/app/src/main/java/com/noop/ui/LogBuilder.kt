package com.noop.ui

import android.content.Context
import android.system.ErrnoException
import android.system.OsConstants
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import com.noop.R
import com.noop.core.CoreStorage
import com.noop.testcentre.AndroidDiagnostics
import com.noop.testcentre.ReportReviewGate
import com.noop.testcentre.TestBundleAssembler
import com.noop.testcentre.TestBundleMeta
import com.noop.testcentre.TestCentre
import com.noop.testcentre.TestDomain
import com.noop.testcentre.TestMode
import com.noop.ui.forge.Forge
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/** Why a log did not come out. The twin of the core's `LogBuildFailure`. */
internal enum class LogBuildFailure(val sentence: Int) {
    NoSpace(R.string.log_build_no_space),
    NotWritten(R.string.log_build_not_written),
    Empty(R.string.log_build_empty);

    companion object {
        fun of(error: Throwable): LogBuildFailure {
            var cause: Throwable? = error
            while (cause != null) {
                if (cause is ErrnoException && cause.errno == OsConstants.ENOSPC) return NoSpace
                if (cause.message?.contains("ENOSPC") == true) return NoSpace
                cause = cause.cause
            }
            return NotWritten
        }
    }
}

/**
 * Runs [work] and stops WAITING for it after [millis]; null then. `withTimeoutOrNull` around a blocking read does
 * not do this: it waits for the read to come back, because the read ignores cancellation. Here the read runs on
 * in its own scope and its late answer is dropped.
 */
internal suspend fun <T> withinMillis(millis: Long, work: suspend () -> T): T? {
    val job = CoroutineScope(SupervisorJob() + Dispatchers.IO).async { work() }
    try {
        return withTimeoutOrNull(millis) { job.await() }
    } finally {
        job.cancel()
    }
}

/**
 * Puts a strap log or a report bundle together and says how far it is, why it failed and when it was stopped.
 * The Apple twin is `LogBuilder.swift`; the percentages are the core's (`log.percent`).
 */
class LogBuilder(private val scope: CoroutineScope) {
    /** Percent done while something is being built, null otherwise. */
    var percent by mutableStateOf<Int?>(null)
        private set
    internal var failure by mutableStateOf<LogBuildFailure?>(null)
        private set
    /** The log came out, but without the part the data store did not answer for. */
    var isPartial by mutableStateOf(false)
        private set

    val isBuilding: Boolean get() = percent != null

    private var job: Job? = null

    /** Counts builds, so one that was stopped cannot report into the next. Main thread only. */
    private var run = 0

    fun cancel() {
        run += 1
        job?.cancel()
        job = null
        percent = null
    }

    /** Clears what the last build said. */
    fun reset() {
        cancel()
        failure = null
        isPartial = false
    }

    /** The strap log with its diagnostic header, offered through the share sheet. */
    fun shareLog(context: Context, logText: () -> String) = start { id ->
        val lines = withinMillis(LINES_MILLIS) {
            AndroidDiagnostics.dynamicLines(context) { step, part ->
                val done = percentOf("share", step, part)
                scope.launch { move(done, id) }
            }
        }
        isPartial = lines == null
        move(withContext(Dispatchers.IO) { percentOf("share", "text", 0.0) }, id)
        val file = withContext(Dispatchers.IO) {
            LogExport.writeStrapLogFile(context, logText(),
                lines ?: listOf("(diagnostics left out: the data store did not answer in time)"))
        }
        LogExport.openShareSheet(context, file)
    }

    /** The report bundle for [mode], handed to [ready] when it is whole. Nothing is handed over after a cancel. */
    internal fun buildReport(context: Context, mode: TestMode, logText: () -> String,
                             ready: (PendingReport) -> Unit) = start { id ->
        val storage = storage(context, id)
        move(withContext(Dispatchers.IO) { percentOf("report", "text", 0.0) }, id)
        // The screenshot draws the window, so it is taken here; everything else is off the main thread.
        val shot = TestBundleAssembler.screenshot(context, mode.domain)
        val strapModel = NoopPrefs.of(context).getString("noop.selectedWhoopModel", null)
            ?.let { name -> runCatching { com.noop.ble.WhoopModel.valueOf(name).displayName }.getOrNull() }
        val pending = withContext(Dispatchers.IO) {
            val entries = TestBundleAssembler.assemble(context, mode.domain, logText(), storage, strapModel, shot)
            val inactive = mode.domain != TestDomain.MASTER && !TestCentre.from(context).active(mode.domain)
            PendingReport(mode.domain, mode.title, entries, ReportReviewGate(entries), inactive)
        }
        if (pending.entries.isEmpty()) failure = LogBuildFailure.Empty else ready(pending)
    }

    private fun start(body: suspend (Int) -> Unit) {
        if (isBuilding) return
        run += 1
        val id = run
        failure = null
        isPartial = false
        percent = 0
        job = scope.launch {
            try {
                body(id)
            } catch (stop: CancellationException) {
                throw stop
            } catch (error: Throwable) {
                if (id == run) failure = LogBuildFailure.of(error)
            } finally {
                if (id == run) percent = null
            }
        }
    }

    private fun move(done: Int, id: Int) {
        val now = percent
        if (id == run && now != null) percent = maxOf(now, done)
    }

    /**
     * The storage block: file sizes always, the tables as far as they answered. Each table is asked on its own, so
     * one that is stuck behind a sync costs its own answer and the ones after it, not those already here.
     */
    private suspend fun storage(context: Context, id: Int): TestBundleMeta.Storage? {
        val dbBytes = withinMillis(ANSWER_MILLIS) { CoreStorage.databaseBytes(context) } ?: 0L
        val rawBytes = withContext(Dispatchers.IO) {
            listOf(com.noop.ble.WhoopBleClient.WHOOP5_CAPTURE_FILE,
                   com.noop.ble.WhoopBleClient.WHOOP5_CAPTURE_FILE + ".1")
                .sumOf { java.io.File(context.filesDir, it).length() }
        }
        val rows = mutableMapOf<String, Int>()
        val rowBytes = mutableMapOf<String, Int>()
        var index = 0
        var whole = true
        while (true) {
            val at = index
            val table = withinMillis(ANSWER_MILLIS) { CoreStorage.table(context, at) }
            if (table == null) { whole = false; break }
            table.key?.let { key ->
                rows[key] = table.rows
                if (table.bytes > 0) rowBytes[key] = table.bytes
            }
            index += 1
            val part = index.toDouble() / maxOf(1, table.count)
            move(withContext(Dispatchers.IO) { percentOf("report", "database", part) }, id)
            if (index >= table.count) break
        }
        isPartial = !whole
        if (dbBytes <= 0L && rows.isEmpty() && rawBytes <= 0L) return null
        return TestBundleMeta.Storage(
            dbBytes = dbBytes.coerceAtMost(Int.MAX_VALUE.toLong()).toInt(),
            rows = rows,
            rawCaptureBytes = rawBytes.coerceAtMost(Int.MAX_VALUE.toLong()).toInt(),
            rowBytes = rowBytes,
        )
    }

    private companion object {
        /** How long the store may take for one answer, and for all the lines of the strap log together. */
        const val ANSWER_MILLIS = 5_000L
        const val LINES_MILLIS = 60_000L

        fun percentOf(flow: String, step: String, part: Double): Int = CoreStorage.logPercent(flow, step, part)
    }
}

/** The bar, the way to stop it, and what went wrong. Draws nothing while there is nothing to say. */
@Composable
internal fun LogBuildStatus(builder: LogBuilder) {
    val percent = builder.percent
    val why = builder.failure
    when {
        percent != null -> Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(Metrics.space4)) {
            LinearProgressIndicator(progress = { percent / 100f }, modifier = Modifier.fillMaxWidth(),
                                    color = Forge.colors.accent, trackColor = Forge.colors.inset)
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(stringResource(R.string.log_build_percent, percent), style = Forge.type.caption,
                     color = Forge.colors.textSecondary, modifier = Modifier.weight(1f))
                TextButton(onClick = { builder.cancel() }) {
                    Text(stringResource(R.string.l10n_test_centre_screen_cancel_77dfd213),
                         style = Forge.type.caption, color = Forge.colors.accent)
                }
            }
        }
        why != null -> Text(stringResource(why.sentence), style = Forge.type.caption, color = Forge.colors.textSecondary)
        builder.isPartial -> Text(stringResource(R.string.log_build_partial), style = Forge.type.caption,
                                  color = Forge.colors.textSecondary)
    }
}
