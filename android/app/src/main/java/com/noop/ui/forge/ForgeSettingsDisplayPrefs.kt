package com.noop.ui.forge

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import com.noop.ui.NoopPrefs

/**
 * The first day of the week, iOS's `TrainingPreferences.weekStartKey` (`training.weekStartsOn`, "monday" or "sunday").
 * Training, the weekly review and the week strips read it; the core takes it as an argument of the calls that need
 * it, so no core key is involved. [sundayFirst] reads a counter first, so a screen that is open redraws as soon as
 * Settings changes the day.
 */
object WeekStartPrefs {
    const val KEY = "training.weekStartsOn"
    private const val SUNDAY = "sunday"
    private const val MONDAY = "monday"
    private var version by mutableIntStateOf(0)

    fun sundayFirst(context: Context): Boolean {
        version
        return NoopPrefs.of(context).getString(KEY, null) == SUNDAY
    }

    fun set(context: Context, sunday: Boolean) {
        NoopPrefs.of(context).edit().putString(KEY, if (sunday) SUNDAY else MONDAY).apply()
        version++
    }
}

/**
 * Today's own transparency until 2026-12-12 (`forge.today.surfacePercent`), as iOS's `ForgeDesignPrefs.todaySurfaceKey`.
 * Today now follows Card transparency like every other page (owner 2026-12-12, one slider); this is only read once.
 */
object TodaySurfacePrefs {
    private const val KEY = "forge.today.surfacePercent"

    /**
     * iOS's `mergeTodaySurfaceOnce`: a wearer who moved only Today's slider keeps that look, since its value becomes
     * Card transparency; where Card transparency was set too it stands. Either way Today's own key goes.
     */
    fun mergeOnce(context: Context) {
        val prefs = NoopPrefs.of(context)
        if (!prefs.contains(KEY)) return
        if (!NoopPrefs.cardOpacityChosen(context)) {
            NoopPrefs.setCardOpacityPercent(context, prefs.getInt(KEY, 75).coerceIn(0, 100))
        }
        prefs.edit().remove(KEY).apply()
    }
}

/**
 * The coach button's slow pulse, iOS's `CoachTilePrefs.breathingKey` (`noop.coachTileBreathing`, on by default).
 * The system's and the app's own Reduce motion settings still hold it still whatever this says.
 */
object CoachBreathPrefs {
    const val KEY = "noop.coachTileBreathing"
    private var version by mutableIntStateOf(0)

    fun enabled(context: Context): Boolean {
        version
        return NoopPrefs.of(context).getBoolean(KEY, true)
    }

    fun set(context: Context, on: Boolean) {
        NoopPrefs.of(context).edit().putBoolean(KEY, on).apply()
        version++
    }
}
