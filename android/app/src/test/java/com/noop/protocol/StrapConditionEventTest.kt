package com.noop.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Event 29, STRAP_CONDITION_REPORT (#87). A synthetic frame built to the layout measured on a WHOOP 4.0
 * (firmware 41.17.6.0), both checksums computed, body length 12 at @14: 4096 pages waiting (3.1 %), battery 81.2 %, charging, not
 * worn. Twin of Swift StrapConditionEventTests.
 */
class StrapConditionEventTest {
    private val event29 = "aa1c00ab30011d0080e14e6800000c00001000001f002c030b01000099e67c59"
    private val declaresZero = "aa1c00ab30011d0080e14e6800000000001000001f002c030b010000b4778973"   // body length 0 at @14
    private val event285 = "aa1c00ab30011d0180e14e6800000c00001000001f002c030b0100000765a6c6"   // u16 event 0x011D
    private val shortBody = "aa1800ff30011d0080e14e6800000c00001000001f002c03935ac81d"   // declares 12, carries 8

    private fun bytes(s: String): ByteArray =
        ByteArray(s.length / 2) { ((s[it * 2].digitToInt(16) shl 4) or s[it * 2 + 1].digitToInt(16)).toByte() }

    @Test
    fun event29DecodesItsBody() {
        val f = Framing.parseFrame(bytes(event29), DeviceFamily.WHOOP4)
        assertTrue(f.ok)
        assertEquals(4096, f.parsed["pending_pages"])
        assertEquals(31, f.parsed["pending_permille"])
        assertEquals(81.2, f.parsed["battery_pct"] as Double, 1e-9)
        assertEquals(1, f.parsed["battery_charging"])
        assertEquals(0, f.parsed["wrist_on"])
    }

    @Test
    fun aWrongLengthAShortBodyOrEvent285DecodesNoField() {
        for (hex in listOf(declaresZero, shortBody, event285)) {
            val f = Framing.parseFrame(bytes(hex), DeviceFamily.WHOOP4)
            assertTrue(f.ok)
            for (k in listOf("pending_pages", "pending_permille", "battery_pct", "battery_charging", "wrist_on")) {
                assertNull(k, f.parsed[k])
            }
        }
    }
}
