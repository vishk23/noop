package com.noop.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * The coverage and `@84` parts of the WHOOP 4.0 probe line. The expected strings are the ones
 * `Whoop4TailProbeTests.swift` pins, so both platforms print the same line for the same batch.
 */
class Whoop4TailProbeTest {

    @Test
    fun coverageSeparatesDenseFromSparse() {
        val dense = Whoop4TailProbe()
        for (t in 0L until 600L) dense.add(t, 255, emptyList(), 0, null, 0x20)
        assertEquals(100.0, dense.coveragePercent!!, 1e-9)
        assertEquals(0, dense.gaps)

        val sparse = Whoop4TailProbe()
        for (k in 0L until 20L) sparse.add(k * 30, 0, emptyList(), 0, null, 0x00)
        assertEquals(20.0 * 100 / 571, sparse.coveragePercent!!, 1e-9)
        assertEquals(19, sparse.gaps)
        assertEquals(570L, sparse.gapSeconds)
        assertEquals(30L, sparse.longestGap)
        val line = sparse.logLine()!!
        assertTrue(line, line.contains("coverage=3.5% over 0.2 h (gaps>5s=19 total=9 min longest=30 s)"))
        assertTrue(line, line.endsWith("flag@84 1 values: 0x00=100.0%"))
    }

    @Test
    fun mergeCountsTheBoundaryGapAndAddsFlagBytes() {
        val a = Whoop4TailProbe()
        val b = Whoop4TailProbe()
        a.add(0, null, emptyList(), null, null, 0x21)
        a.add(1, null, emptyList(), null, null, 0x20)
        b.add(41, null, emptyList(), null, null, 0x20)
        b.add(42, null, emptyList(), null, null, 0x01)
        b.add(43, null, emptyList(), null, null, 0x00)
        a.merge(b)
        assertEquals(1, a.gaps)
        assertEquals(40L, a.longestGap)
        assertEquals(mapOf(0x00 to 1, 0x01 to 1, 0x20 to 2, 0x21 to 1), a.flagBytes.toMap())
        assertEquals(listOf(0x20, 0x00, 0x01), a.topFlagBytes.map { it.first })
        assertTrue(a.logLine()!!.endsWith("flag@84 4 values: 0x20=40.0% 0x00=20.0% 0x01=20.0%"))
    }

    @Test
    fun outOfOrderIsNoGapAndNoFlagSaysDash() {
        val p = Whoop4TailProbe()
        p.add(100, null, emptyList(), null, null)
        p.add(50, null, emptyList(), null, null)
        assertEquals(0, p.gaps)
        assertNull(p.coveragePercent)
        assertTrue(p.logLine()!!.endsWith("coverage - · flag@84 -"))
    }
}
