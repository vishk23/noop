package com.noop.ui.forge.studio

import android.Manifest
import android.content.ContentUris
import android.content.Context
import android.content.pm.PackageManager
import android.provider.CalendarContract
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.ContextCompat
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.temporal.ChronoUnit

/*
 * Fork (DX23876), Training Studio on Android: iOS `StudioCalendar.swift` (decision S7). The device calendar is read
 * for busy times only, never a title, a place or anyone's name, and nothing is written. The busy times go into the
 * solver's request (`StudioRequest.busy`), so a session lands where the day is free; they are never stored and never
 * sent to the coach as anything but times.
 *
 * Analysis migration required: no.
 */

/** The device calendar's busy times for the Studio's builder, through `CalendarContract` with READ_CALENDAR. */
object StudioCalendar {
    /** Whether the wearer allowed calendar access. */
    fun allowed(context: Context): Boolean =
        ContextCompat.checkSelfPermission(context, Manifest.permission.READ_CALENDAR) == PackageManager.PERMISSION_GRANTED

    /**
     * Busy intervals by day (yyyy-MM-dd, minutes from midnight) for [days] days from [fromDay], in the wearer's own
     * time zone. All-day and free events do not block time; an event across midnight blocks the end of one day and
     * the start of the next. Empty when access was not allowed ([allowed] tells the two apart, as iOS's nil does).
     * Blocking; call off the main thread.
     */
    fun busy(context: Context, fromDay: String, days: Int): Map<String, List<IntRange>> {
        if (!allowed(context)) return emptyMap()
        val zone = ZoneId.systemDefault()
        val startDate = runCatching { LocalDate.parse(fromDay) }.getOrNull() ?: return emptyMap()
        val start = startDate.atStartOfDay(zone)
        val end = startDate.plusDays(days.toLong()).atStartOfDay(zone)
        val uri = CalendarContract.Instances.CONTENT_URI.buildUpon().also {
            ContentUris.appendId(it, start.toInstant().toEpochMilli())
            ContentUris.appendId(it, end.toInstant().toEpochMilli())
        }.build()
        // Only times and the two flags that decide whether an event blocks time; no title, place or attendee.
        val columns = arrayOf(CalendarContract.Instances.BEGIN, CalendarContract.Instances.END,
                              CalendarContract.Instances.ALL_DAY, CalendarContract.Instances.AVAILABILITY)
        val out = LinkedHashMap<String, MutableList<IntRange>>()
        val cursor = runCatching { context.contentResolver.query(uri, columns, null, null, null) }.getOrNull()
            ?: return emptyMap()
        cursor.use { c ->
            while (c.moveToNext()) {
                if (c.getInt(2) != 0) continue
                if (c.getInt(3) == CalendarContract.Instances.AVAILABILITY_FREE) continue
                val eventStart = Instant.ofEpochMilli(c.getLong(0)).atZone(zone)
                val eventEnd = Instant.ofEpochMilli(c.getLong(1)).atZone(zone)
                var cursorTime = if (eventStart.isAfter(start)) eventStart else start
                val last = if (eventEnd.isBefore(end)) eventEnd else end
                while (cursorTime.isBefore(last)) {
                    val dayStart = cursorTime.toLocalDate().atStartOfDay(zone)
                    val next = dayStart.toLocalDate().plusDays(1).atStartOfDay(zone)
                    val from = minutes(dayStart, cursorTime)
                    val to = minutes(dayStart, if (last.isBefore(next)) last else next)
                    if (to > from) out.getOrPut(dayStart.toLocalDate().toString()) { mutableListOf() }.add(from..to)
                    cursorTime = next
                }
            }
        }
        return out
    }

    /** Whole minutes from [dayStart] to [time], as iOS's `Int(timeIntervalSince / 60)`. */
    private fun minutes(dayStart: ZonedDateTime, time: ZonedDateTime): Int =
        (ChronoUnit.SECONDS.between(dayStart, time) / 60).toInt()
}

/**
 * Asks for calendar access, as iOS's `requestFullAccessToEvents`: the returned function asks (or answers at once when
 * access is already there), and [onResult] gets whether the wearer allowed it.
 */
@Composable
fun rememberStudioCalendarAccess(onResult: (Boolean) -> Unit): () -> Unit {
    val context = LocalContext.current
    val result by rememberUpdatedState(onResult)
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted -> result(granted) }
    return remember(launcher) {
        {
            if (StudioCalendar.allowed(context)) result(true) else launcher.launch(Manifest.permission.READ_CALENDAR)
        }
    }
}
