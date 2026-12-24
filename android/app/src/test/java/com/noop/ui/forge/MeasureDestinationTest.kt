package com.noop.ui.forge

import com.noop.ui.KeyMetric
import org.junit.Assert.assertEquals
import org.junit.Test

/** A measure's tile on Today leads to its own page (tester report, 2026-12-03). */
class MeasureDestinationTest {
    private fun of(m: KeyMetric) = measureDestination(m.catalogKey())

    @Test fun reportedTilesOpenTheirPage() {
        assertEquals(MeasureDestination.Stress, measureDestination("stress"))
        assertEquals(MeasureDestination.Energy, of(KeyMetric.CALORIES))
        assertEquals(MeasureDestination.Vital, of(KeyMetric.SKIN_TEMP))
        assertEquals("skin", vitalPageKey("skin_temp"))
        assertEquals(MeasureDestination.Vital, measureDestination("vitality"))
        assertEquals(MeasureDestination.Weight, of(KeyMetric.WEIGHT))
    }

    @Test fun vo2maxReadsTheSameAsItsPage() = assertEquals("vo2max_est", vitalPageKey("vo2max"))

    @Test fun measuresWithoutAPageOpenExplore() {
        listOf("calories_in", "protein_g", "mood", "body_fat", "lean_mass", "sleep_debt_min", "hr_zones13_min", "hr_zones45_min")
            .forEach { assertEquals(it, MeasureDestination.Explore, measureDestination(it)) }
    }
}
