package com.noop.ui.forge

import java.time.ZoneId
import java.time.ZonedDateTime
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** "Last night" over the journal's morning sheet shows only a night that ended this morning, within its fresh hours. */
class ForgeMorningSheetGateTest {
    private val zone = ZoneId.of("Europe/Berlin")
    private fun at(day: Int, hour: Int, minute: Int) = ZonedDateTime.of(2026, 12, day, hour, minute, 0, 0, zone).toEpochSecond()

    @Test
    fun aNightThatEndedThisMorningShows() {
        val night = ForgeMorningSheet.Night(start = at(6, 0, 10), end = at(6, 6, 52), asleepMinutes = 400.0)
        assertEquals(night, ForgeMorningSheet.fresh(night, at(6, 7, 10), zone))
        assertEquals("2026-12-06", ForgeMorningSheet.dayOf(night, zone))
    }

    @Test
    fun yesterdaysNightOrNoSleepShowsNothing() {
        val old = ForgeMorningSheet.Night(start = at(5, 0, 10), end = at(5, 6, 52), asleepMinutes = 400.0)
        assertNull(ForgeMorningSheet.fresh(old, at(6, 7, 10), zone))
        val empty = ForgeMorningSheet.Night(start = at(6, 0, 10), end = at(6, 6, 52), asleepMinutes = 0.0)
        assertNull(ForgeMorningSheet.fresh(empty, at(6, 7, 10), zone))
        assertNull(ForgeMorningSheet.fresh(null, at(6, 7, 10), zone))
    }
}
