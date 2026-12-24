package com.noop.core

import com.noop.data.AppleDaily
import com.noop.data.SleepSession
import com.noop.data.WorkoutRow
import com.noop.ingest.HealthConnectImporter
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** What an import hands to the core, and what it counts (DX23876/noop#72). The comparing itself is the core's. */
class CoreHealthConnectTest {
    @Test
    fun aValueThatWasNotReadIsLeftOut() {
        val day = AppleDaily(deviceId = "health-connect", day = "2026-12-01", steps = 8000, weightKg = null)
        val sent = CoreHealthConnect.rows(listOf(day), emptyList(), emptyList(), emptyList(), emptyList())
            .getJSONArray("appleDaily").getJSONObject(0)
        assertEquals(8000, sent.getInt("steps"))
        assertFalse(sent.has("weightKg"))
    }

    @Test
    fun derivedColumnsAreNeverSent() {
        val run = WorkoutRow(deviceId = "health-connect", startTs = 1, endTs = 2, sport = "Running",
                             source = "health-connect", strain = 9.0, zonesJSON = "[]")
        val sent = CoreHealthConnect.rows(emptyList(), emptyList(), emptyList(), emptyList(), listOf(run))
            .getJSONArray("workout").getJSONObject(0)
        assertFalse(sent.has("strain"))
        assertFalse(sent.has("zonesJSON"))
    }

    @Test
    fun weightIsCountedWithItsDayOnly() {
        val changed = CoreHealthConnect.changed(JSONObject("""{"appleDaily":[{"day":"2026-12-01"}],
            "metricSeries":[{"key":"weight"},{"key":"bmi"},{"key":"body_fat"}],
            "workout":[{"startTs":5,"sport":"Running"}]}"""))
        assertEquals(setOf("2026-12-01"), changed.days)
        assertEquals(1, changed.measurements)
        assertTrue((5L to "Running") in changed.workouts)
    }

    @Test
    fun aNightReadAgainIsNoChangeAndAChangedOneKeepsWhatTheAppDerived() = runBlocking {
        val stored = SleepSession(deviceId = "my-whoop", startTs = 10, endTs = 20, restingHr = 52)
        val read = SleepSession(deviceId = "my-whoop", startTs = 10, endTs = 20)
        assertEquals(emptyList<SleepSession>(), HealthConnectImporter.changedSleep(listOf(read)) { stored })
        assertEquals(listOf(read), HealthConnectImporter.changedSleep(listOf(read)) { null })
        val longer = HealthConnectImporter.changedSleep(listOf(read.copy(endTs = 25))) { stored }.single()
        assertEquals(25L, longer.endTs)
        assertEquals(52, longer.restingHr)
    }
}
