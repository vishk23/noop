package com.noop.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Device-family-aware skin-temp raw→°C conversion (#938). Mirrors the macOS `SkinTempConversionTests`.
 *
 * The historical `skin_temp_raw` register is on DIFFERENT scales per family: CENTIDEGREES on the 5/MG v18
 * (@73) and DECIDEGREES on the WHOOP 4.0 v24 (@76). The 4.0 path used to read @72, which is not a
 * temperature, through a per-device anchor; these tests pin the decidegree scale and the band that keeps
 * any @72 count banked before the change out of the computation.
 */
class SkinTempConversionTest {

    // ── WHOOP 5/MG (unchanged: raw/100 centidegrees) ────────────────────────

    @Test
    fun whoop5IsUnchangedCentidegrees() {
        assertEquals(30.57, skinTempCelsius(3057, DeviceFamily.WHOOP5), 1e-9)
        assertEquals(22.47, skinTempCelsius(2247, DeviceFamily.WHOOP5), 1e-9)
        assertEquals(34.0, skinTempCelsius(3400, DeviceFamily.WHOOP5), 1e-9)
    }

    // ── WHOOP 4.0 v24 (@76, decidegrees) ────────────────────────────────────

    /** raw/10, independent of any anchor. Mirrors Swift testWhoop4IsDecidegrees. */
    @Test
    fun whoop4IsDecidegrees() {
        assertEquals(29.7, skinTempCelsius(297, DeviceFamily.WHOOP4), 1e-9)
        assertEquals(33.5, skinTempCelsius(335, DeviceFamily.WHOOP4), 1e-9)
        assertEquals(23.0, skinTempCelsius(230, DeviceFamily.WHOOP4), 1e-9)
    }

    /** Mirrors Swift testWhoop4WornValuesClearTheWornGateAndRoomDoesNot. */
    @Test
    fun whoop4WornValuesClearTheWornGateAndRoomDoesNot() {
        for (raw in listOf(325, 335, 338, 343, 344)) {
            val c = skinTempCelsius(raw, DeviceFamily.WHOOP4)
            assertTrue("worn 4.0 raw $raw → $c °C", c >= 28.0)
            assertTrue("worn 4.0 raw $raw → $c °C", c <= 42.0)
        }
        assertTrue(skinTempCelsius(230, DeviceFamily.WHOOP4) < 28.0)
    }

    /** Mirrors Swift testWhoop4IgnoresAnchor. */
    @Test
    fun whoop4IgnoresAnchor() {
        assertEquals(33.5, skinTempCelsius(335, DeviceFamily.WHOOP4, 826.0), 1e-9)
        assertEquals(33.5, skinTempCelsius(335, DeviceFamily.WHOOP4, 1290.0), 1e-9)
        assertEquals(
            skinTempCelsius(335, DeviceFamily.WHOOP4),
            skinTempCelsius(335, DeviceFamily.WHOOP4, Whoop4SkinTemp.ANCHOR_RAW),
            1e-12,
        )
        assertEquals(Whoop4SkinTemp.ANCHOR_CELSIUS,
            skinTempCelsius(Whoop4SkinTemp.ANCHOR_RAW.toInt(), DeviceFamily.WHOOP4), 1e-9)
    }

    @Test
    fun whoop4AndWhoop5DifferForTheSameRaw() {
        assertNotEquals(
            skinTempCelsius(335, DeviceFamily.WHOOP4),
            skinTempCelsius(335, DeviceFamily.WHOOP5),
            1e-6,
        )
    }

    // ── plausible band (keeps old @72 counts out) ──────────────────────────

    @Test
    fun whoop4BandBounds() {
        assertEquals(200, Whoop4SkinTemp.WORN_MIN_RAW)
        assertEquals(450, Whoop4SkinTemp.WORN_MAX_RAW)
    }

    /** Mirrors Swift testOldFrame72CountsAreOutsideTheBand. */
    @Test
    fun oldFrame72CountsAreOutsideTheBand() {
        for (raw in listOf(506, 509, 520, 760, 826, 865, 900, 1100, 1290, 1600, 2040, 2047)) {
            assertTrue("old @72 count $raw must fall outside the band", raw > Whoop4SkinTemp.WORN_MAX_RAW)
        }
        assertNull(Whoop4SkinTemp.deviceAnchorRaw(List(200) { 826 } + List(200) { 1290 }))
    }

    // ── deviceAnchorRaw (now a diagnostic: the device's worn median ×10) ───

    @Test
    fun deviceAnchorRawIsMedianOfInBandRaws() {
        val raws = (290..390).toList() // 101 in-band values, median 340
        assertEquals(101, raws.size)
        assertEquals(340.0, Whoop4SkinTemp.deviceAnchorRaw(raws)!!, 1e-9)
    }

    @Test
    fun deviceAnchorRawExcludesOutOfBand() {
        val contaminated = List(100) { 338 } + List(40) { 150 } + List(40) { 826 } + List(40) { 2047 }
        assertEquals(338.0, Whoop4SkinTemp.deviceAnchorRaw(contaminated)!!, 1e-9)
    }

    @Test
    fun deviceAnchorRawNullBelowMinSamples() {
        assertEquals(100, Whoop4SkinTemp.MIN_ANCHOR_SAMPLES)
        assertNull(Whoop4SkinTemp.deviceAnchorRaw(List(99) { 338 }))
        assertEquals(338.0, Whoop4SkinTemp.deviceAnchorRaw(List(100) { 338 })!!, 1e-9)
    }

    @Test
    fun deviceAnchorRawEvenCountAveragesMiddleTwo() {
        val raws = (301..400).toList() // 100 values, middle two are 350 and 351
        assertEquals(350.5, Whoop4SkinTemp.deviceAnchorRaw(raws)!!, 1e-9)
    }
}
