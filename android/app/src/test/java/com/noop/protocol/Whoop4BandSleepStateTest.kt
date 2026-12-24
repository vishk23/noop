package com.noop.protocol

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

/**
 * WHOOP 4.0 v24 band sleep_state at @84 bits 4-5 (0 wake / 1 still / 2 asleep / 3 up), the same codes and
 * bit position as the 5/MG v18 @81 byte. Version 24 only: v12 and the unmapped-version fallback emit none.
 * Twin of Swift Whoop4HistoricalV24HardwareTests (band sleep_state section).
 */
class Whoop4BandSleepStateTest {

    // Real on-wrist WHOOP 4.0 v24 record (HR 109, awake): the frame the other WHOOP 4.0 tests use. @84 = 0x00.
    private val realV24Hex =
        "aa6400a12f18054c1c0a023ed0266a5037805418016d022b0234020000000000006b07ff00" +
        "85593c1f65cebed7b3e63eb85a5f3f000080401f65cebed7b3e63eb85a5f3f500264025d03" +
        "640229014009010c020c00000000000f0001c4020000000000008fdeb278"

    private fun bytes(s: String): ByteArray =
        ByteArray(s.length / 2) { ((s[it * 2].digitToInt(16) shl 4) or s[it * 2 + 1].digitToInt(16)).toByte() }

    private fun repairCrc32(frame: ByteArray) {
        val length = (frame[1].toInt() and 0xFF) or ((frame[2].toInt() and 0xFF) shl 8)
        val crc = Crc.crc32(frame.copyOfRange(4, length))
        for (i in 0 until 4) frame[length + i] = ((crc shr (8 * i)) and 0xFF).toByte()
    }

    @Test
    fun realRecordIsWake() {
        val p = decodeHistorical(bytes(realV24Hex), DeviceFamily.WHOOP4)
        assertNotNull(p)
        assertEquals(0, p!!["sleep_state"])
        assertEquals(0, p["sleep_state_byte"])
    }

    @Test
    fun everyStateCodeDecodesFromBits4And5() {
        for ((byte, state) in listOf(0x00 to 0, 0x1C to 1, 0x20 to 2, 0x30 to 3, 0x2D to 2)) {
            val frame = bytes(realV24Hex)
            frame[84] = byte.toByte()
            repairCrc32(frame)
            val p = decodeHistorical(frame, DeviceFamily.WHOOP4)
            assertNotNull(p)
            assertEquals("byte 0x${byte.toString(16)}", state, p!!["sleep_state"])
            assertEquals(byte, p["sleep_state_byte"])
        }
    }

    @Test
    fun onlyVersion24EmitsIt() {
        for (version in listOf(12, 99)) {
            val frame = bytes(realV24Hex)
            frame[5] = version.toByte()
            frame[84] = 0x20
            repairCrc32(frame)
            val p = decodeHistorical(frame, DeviceFamily.WHOOP4)
            assertNotNull("v$version still decodes", p)
            assertEquals(109, p!!["heart_rate"])
            assertNull("v$version", p["sleep_state"])
            assertNull("v$version", p["sleep_state_byte"])
        }
    }
}
