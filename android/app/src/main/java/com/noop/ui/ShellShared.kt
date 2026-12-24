package com.noop.ui

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import com.noop.analytics.FusionSource
import androidx.lifecycle.viewmodel.compose.viewModel

// Fork (DX23876): what the retired classic shell (AppRoot, removed 2026-12-09) held that the Forge screens still
// use: the coach master switch and the loader of the fused-record page.

/**
 * The AI Coach master switch, snapshot-backed so every coach entry appears or vanishes the moment it flips.
 *
 * Fork (DX23876): it also held the classic shell's bottom-bar look (overlay, glass, size, auto-hide) under its
 * old name; that bar went with the classic shell on 2026-12-09 and only the coach switch is left.
 */
object BottomBarStyleStore {
    /**
     * Whether the AI Coach is offered at all, as [NoopPrefs.coachEnabled] stores it ([load] sets it at start).
     *
     * Lives here rather than being read straight from prefs at the call site because the bar has to
     * RECOMPOSE when it flips: a plain `NoopPrefs.coachEnabled(ctx)` read inside the bar would be a
     * snapshot taken once, and the tab would not appear or vanish until the next process start.
     */
    var coachEnabled by mutableStateOf(false)
        private set

    /**
     * Flip the Coach master switch.
     *
     * Cancels the daily brief here rather than leaving each surface to notice, because the brief is the
     * one Coach surface that runs with no UI attached: it is a separate default-off feature with its own
     * `enabled` flag that calls a provider from the background and posts a notification. Hiding the tab
     * alone would leave a wearer who had switched briefs on still getting AI output from a feature they
     * had just turned off.
     *
     * Called in BOTH directions. `reschedule` already reads the master switch first and the brief's own
     * flag second, so off cancels the work and clears the widget, and on re-arms it only if the wearer
     * had briefs switched on. Doing this on the flip rather than leaving it to the next app start (where
     * MainActivity reschedules anyway) keeps the brief's own settings row honest: it would otherwise read
     * ON while nothing was scheduled, until something happened to relaunch the app.
     */
    fun setCoachEnabled(ctx: Context, value: Boolean) {
        coachEnabled = value
        val app = ctx.applicationContext
        NoopPrefs.setCoachEnabled(app, value)
        // Routed through `reschedule` rather than `cancel`, because cancelling the work is only half of
        // switching the brief off: the widget keeps displaying the LAST generated brief, which is AI output
        // still on the wearer's home screen after they turned the AI off. `reschedule` sees the master
        // switch and does the right thing in both directions, so this is unconditional.
        CoachBriefScheduler.reschedule(app)
    }

    fun load(ctx: Context) {
        coachEnabled = NoopPrefs.coachEnabled(ctx.applicationContext)
    }
}


/**
 * Loader for the v5 "Your Data, Fused" screen: assembles today's [FusedRecord] off the repository via
 * [AppViewModel.fusedRecordForToday] (the pure FusionResolver per metric) and hands the pure
 * [FusedRecordScreen] its read-model. Keeps the screen itself I/O-free + previewable. Re-loads on entry.
 */
@Composable
internal fun FusedRecordRoute(viewModel: AppViewModel) {
    var record by remember {
        mutableStateOf(FusedRecord(rows = emptyList(), dayOwner = null as FusionSource?, contributingSourceCount = 0))
    }
    LaunchedEffect(Unit) {
        record = runCatching { viewModel.fusedRecordForToday() }.getOrDefault(record)
    }
    FusedRecordScreen(record = record)
}
