package com.noop.ui.forge

import com.noop.ui.UnitFormatter
import com.noop.ui.UnitSystem
import org.junit.Assert.assertEquals
import org.junit.Test

/** The diet pages show body weight in the wearer's unit, as iOS `DietText.weight` and `DietText.snappedGoalKg`. */
class DietWeightUnitTest {
    @Test
    fun imperialGoalLandsOnWholePoundsAndReadsInPounds() {
        val goalKg = dietSnappedGoalKg(80.0, UnitSystem.IMPERIAL)
        assertEquals(176.0, UnitFormatter.kgToPounds(goalKg), 1e-9)
        assertEquals("176 lb", dietWeight(goalKg, UnitSystem.IMPERIAL))
    }

    @Test
    fun metricGoalKeepsHalfKilograms() {
        assertEquals(80.5, dietSnappedGoalKg(80.4, UnitSystem.METRIC), 1e-9)
        assertEquals("80 kg", dietWeight(80.0, UnitSystem.METRIC))
    }

    @Test
    fun aTinyTrendNeverReadsAsMinusZero() {
        assertEquals("0 lb", dietWeight(-0.01, UnitSystem.IMPERIAL))
        assertEquals("0 kg", dietWeight(-0.04, UnitSystem.METRIC))
    }
}
