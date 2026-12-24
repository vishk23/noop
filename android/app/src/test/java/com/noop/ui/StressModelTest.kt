package com.noop.ui

import com.noop.core.CoreStress
import com.noop.data.DailyMetric
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

/**
 * The Stress screen's daily score comes from the core (`stress.daily`, `StressMath.daily`), so a day without a
 * stored row reads the same number on both phones: the z-sum divided by sqrt(2 + 2ρ) and the recalibration cut.
 * The carry, the cut and the formula are pinned in the core (`StressDailyReadingTests`, `CoreStressTests`); these
 * pin what Android sends and how it reads the answer the core gave (`stress/daily.json`, written by `CoreStressTests`).
 */
class StressModelTest {

    private fun fixture(): String = javaClass.getResource("/stress/daily.json")!!.readText()

    @Test
    fun theModelShowsTheCoresScoreForADayWithoutAStoredRow() {
        val pinned = JSONObject(fixture())
        val daily = CoreStress.parseDaily(fixture())!!
        val model = StressModel.build(daily) { "text $it" }!!
        assertEquals(pinned.getDouble("score"), model.score, 0.0)
        assertEquals(StressBand.forScore(pinned.getDouble("score")), model.band)
        assertFalse(model.usingStored)
        assertEquals(pinned.getDouble("rhrDelta"), model.rhrDelta!!, 0.0)
        assertEquals(pinned.getDouble("hrvDelta"), model.hrvDelta!!, 0.0)
        assertEquals(58, model.rhrToday)
        assertEquals(pinned.getJSONArray("trend").length(), model.fullTrend.size)
        // A stored day keeps its stored value in the trend.
        assertEquals(2.5, model.fullTrend.first { it.day == "2026-03-04" }.value, 0.0)
        // Calm time: share of the last 30 charted days under 1.0.
        val recent = model.fullTrend.takeLast(30)
        val pct = Math.round(recent.count { it.value < 1.0 }.toDouble() / recent.size * 100)
        assertEquals("$pct%", model.calmTimeValue)
    }

    @Test
    fun noReadingFromTheCoreIsCalibrating() {
        assertNull(CoreStress.parseDaily("null"))
        assertNull(CoreStress.parseDaily("""{"error":"invalid"}"""))
        assertNull(StressModel.build(null))
    }

    @Test
    fun theRequestCarriesTheDaysTheStoredRowsAndBothRecalibrationEpochs() {
        val days = listOf(
            DailyMetric(deviceId = "my-whoop", day = "2026-07-01", restingHr = 55, avgHrv = 60.5),
            DailyMetric(deviceId = "my-whoop", day = "2026-07-02", restingHr = null, avgHrv = null),
        )
        val args = JSONObject(CoreStress.dailyArgs(days, mapOf("2026-07-02" to 2.5), 1_773_921_600L, 1_773_000_000L))
        val wire = args.getJSONArray("days")
        assertEquals(2, wire.length())
        assertEquals("2026-07-01", wire.getJSONObject(0).getString("day"))
        assertEquals(55, wire.getJSONObject(0).getInt("restingHr"))
        assertEquals(60.5, wire.getJSONObject(0).getDouble("avgHrv"), 0.0)
        assertFalse(wire.getJSONObject(1).has("restingHr"))
        assertFalse(wire.getJSONObject(1).has("avgHrv"))
        assertEquals(2.5, args.getJSONObject("stored").getDouble("2026-07-02"), 0.0)
        assertEquals(1_773_921_600.0, args.getDouble("hrvBaselineEpoch"), 0.0)
        assertEquals(1_773_000_000.0, args.getDouble("recoveryBaselineEpoch"), 0.0)
    }
}
