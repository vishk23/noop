package com.noop.ui

import com.noop.R
import com.noop.testcentre.TestCentreLayout
import com.noop.testcentre.TestModeRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Every canonical English text the Test Centre shows has a translated twin (DX23876/noop#68). */
class TestCentreTextTest {
    @Test fun everyModeAndReadoutHasItsWords() {
        for (mode in TestModeRegistry.all) {
            assertTrue(mode.id, mode.domain in TestCentreText.titles && mode.domain in TestCentreText.blurbs)
            for (active in listOf(true, false)) {
                assertNotNull(TestCentreText.status(TestCentreLayout.statusText(mode, active, 0.0, 1)))
            }
        }
        assertEquals(TestCentreLiveReadouts.mappedIds, TestCentreText.labels.keys)
    }

    /** With nothing measured, every row shows a placeholder; only figures and the bare dashes may pass through. */
    @Test fun everyEmptyReadoutIsTranslated() {
        for (mode in TestModeRegistry.all) {
            for (row in TestCentreLiveReadouts.rows(mode, true, TestCentreLiveSnapshot())) {
                assertTrue("${row.id}: ${row.value}", row.value in TestCentreText.placeholders || row.value in setOf("--", "0"))
            }
        }
    }

    @Test fun imuNotesKeepTheirTechnicalPart() {
        assertEquals(TestCentreText.Words(R.string.tc_imu_receiving, "43"), TestCentreText.imuNote("Receiving IMU packet type 43"))
        assertEquals(TestCentreText.Words(R.string.tc_imu_not_started), TestCentreText.imuNote("Not started"))
        assertNull(TestCentreText.imuNote("something else"))
    }
}
