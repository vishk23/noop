package com.noop.core

import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.metadata.Metadata
import com.noop.ingest.HealthConnectWriter
import com.noop.ingest.HealthExportLedger
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/** What Android makes of the core's write kinds and step days; the core's own side is `CoreHealthExportTests`. */
class CoreHealthWriteTest {
    @Test fun theKindsComeFromTheCoreAndWithoutItThereAreNone() {
        val kinds = CoreHealthWrite.parseKinds(
            """{"kinds":[{"id":"sleep","onByDefault":true},{"id":"steps","onByDefault":false}]}""")
        assertEquals(listOf(CoreHealthWrite.Kind("sleep", true), CoreHealthWrite.Kind("steps", false)), kinds)
        assertTrue(CoreHealthWrite.parseKinds(null).isEmpty())
        assertTrue(CoreHealthWrite.parseKinds("""{"error":"store"}""").isEmpty())
    }

    @Test fun aRefusedStepPlanIsNotADayWithoutSteps() {
        assertNull(CoreHealthWrite.parseStepDays("""{"error":"store"}"""))
        assertNull(CoreHealthWrite.parseStepDays(null))
        val days = CoreHealthWrite.parseStepDays(
            """{"days":[{"day":"2026-12-01","witness":"w","slots":[{"id":"noop-steps-300","startTs":300,
                "endTs":600,"steps":42}],"retired":["noop-steps-900"]}]}""")!!
        assertEquals(CoreHealthWrite.StepSlot("noop-steps-300", 300, 600, 42), days.single().slots.single())
        assertEquals(listOf("noop-steps-900"), days.single().retired)
    }

    @Test fun onlyTheStepsSwitchAsksForTheStepsPermission() {
        val steps = HealthConnectWriter.STEPS_PERMISSIONS
        assertEquals(1, steps.size)
        val rest = HealthConnectWriter.permissions(setOf("vitals", "heartRate", "sleep", "workouts", "weight"))
        assertEquals(6, rest.size)
        assertFalse(rest.containsAll(steps))
    }

    @Test fun aChangedStepCountIsADifferentRecord() {
        fun record(count: Long) = StepsRecord(
            startTime = Instant.ofEpochSecond(300), startZoneOffset = null, endTime = Instant.ofEpochSecond(600),
            endZoneOffset = null, count = count, metadata = Metadata(clientRecordId = "noop-steps-300"),
        )
        assertEquals(HealthExportLedger.fingerprint(record(42)), HealthExportLedger.fingerprint(record(42)))
        assertNotEquals(HealthExportLedger.fingerprint(record(42)), HealthExportLedger.fingerprint(record(43)))
    }
}
