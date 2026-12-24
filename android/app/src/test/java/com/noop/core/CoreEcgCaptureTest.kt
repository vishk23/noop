package com.noop.core

import com.noop.ble.EcgReadingSession
import com.noop.protocol.CommandNumber
import com.noop.protocol.EcgResearchAllowList
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CoreEcgCaptureTest {
    private val base = """"phase":"active","running":true,"title":"Recording","hint":"Keep still","progress":40,"elapsed":12,""" +
        """"quality":3,"interruptions":0,"unreadable":[],"savedRevision":0,"cleanupIncomplete":false,"mayBeRunning":true,"logs":["a"]"""

    @Test
    fun anAnswerCarriesTheNextCommand() {
        val u = CoreEcg.parseCapture("""{$base,"live":[1,-2],"remaining":18,"send":{"token":3,"opcode":124,"payload":[1,255],"cleanup":true}}""",
                                     CoreEcg.Capture())!!
        assertEquals(listOf(1, -2), u.state.live)
        assertEquals(18, u.state.remaining)
        assertNull(u.state.failure)
        assertArrayEquals(byteArrayOf(1, -1), u.send!!.payload)
        assertTrue(u.send!!.cleanup)
    }

    @Test
    fun theTraceStaysWhenAnAnswerHasNone() {
        assertEquals(listOf(7), CoreEcg.parseCapture("{$base}", CoreEcg.Capture(live = listOf(7)))!!.state.live)
    }

    @Test
    fun anErrorIsNoAnswer() = assertNull(CoreEcg.parseCapture("""{"error":"noStore"}""", CoreEcg.Capture()))

    @Test
    fun aReadingCanOnlyFormItsFiveReversibleCommands() {
        assertEquals(setOf(123, 139, 125, 20, 124), EcgReadingSession.OPCODES)
        EcgReadingSession.OPCODES.forEach {
            assertNotNull(CommandNumber.fromRaw(it))
            assertTrue(!EcgResearchAllowList.isForbidden(it))
        }
    }
}
