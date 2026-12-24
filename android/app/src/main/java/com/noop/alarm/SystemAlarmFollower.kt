package com.noop.alarm

import android.app.AlarmManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.noop.core.CoreAlarm
import com.noop.ui.NoopPrefs
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Reads the phone's own next alarm for the "use the phone's alarm" strap setting.
 *
 * Android names the next alarm any app set (`AlarmManager.getNextAlarmClock`) and broadcasts
 * `ACTION_NEXT_ALARM_CLOCK_CHANGED` on every change. NOOP's own phone wake (`SmartAlarmScheduler`) is set with
 * `setAlarmClock` too, so it shows up there as well; it is recognised by its show intent, which NOOP created, and the
 * core (`PhoneAlarmFollow.remember`) decides what to keep then, so the strap never follows NOOP's own alarm. Kotlin
 * only reads the system and stores the answer; [revision] tells the open app to re-arm the strap.
 */
object SystemAlarmFollower {
    private val _revision = MutableStateFlow(0L)
    /** Bumped after every readout that changed the remembered phone alarm. */
    val revision: StateFlow<Long> = _revision.asStateFlow()

    /** The phone's next alarm (epoch seconds) and whether NOOP set it, or null when no app has one. */
    private fun systemNext(context: Context): Pair<Long, Boolean>? {
        val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return null
        val info = runCatching { am.nextAlarmClock }.getOrNull() ?: return null
        val own = info.showIntent?.creatorPackage == context.packageName
        return info.triggerTime / 1000 to own
    }

    /**
     * Read the system's next alarm and store what the core keeps from it. Blocking (one core call); call off the
     * main thread. Returns the phone alarm now remembered (epoch seconds) or null.
     */
    fun refresh(context: Context): Long? {
        val app = context.applicationContext
        val before = NoopPrefs.followedPhoneAlarmEpochSec(app)
        // Without the core nothing is decided here: the stored value stays as it was.
        if (!CoreAlarm.available) return before
        val next = systemNext(app)
        val kept = CoreAlarm.remember(next?.first, next?.second ?: false, before)
        if (kept != before) {
            NoopPrefs.setFollowedPhoneAlarmEpochSec(app, kept)
            _revision.value = _revision.value + 1
        }
        return kept
    }
}

/** `ACTION_NEXT_ALARM_CLOCK_CHANGED`: a phone alarm was set, changed or removed. Reads it again off the main thread. */
class SystemAlarmChangedReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != AlarmManager.ACTION_NEXT_ALARM_CLOCK_CHANGED) return
        // Only worth a core call while the setting is on.
        if (!NoopPrefs.smartAlarmFollowsPhone(context)) return
        val pending = goAsync()
        Thread {
            try {
                SystemAlarmFollower.refresh(context)
            } finally {
                pending.finish()
            }
        }.start()
    }
}
