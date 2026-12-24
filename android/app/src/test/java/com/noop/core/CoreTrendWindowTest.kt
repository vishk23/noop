package com.noop.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** The wire shape of `trends.window.*` (the Swift side and its answers are pinned in `CoreTrendWindowTests`). */
class CoreTrendWindowTest {
    @Test fun parsesAMove() {
        val c = CoreTrendWindow.parse(
            """{"absolute":10,"beforeCount":4,"beforeMean":50,"nowCount":3,"nowMean":60,"relative":0.2}""")!!
        assertEquals(50.0, c.beforeMean, 0.0)
        assertEquals(60.0, c.nowMean, 0.0)
        assertEquals(4, c.beforeCount)
        assertEquals(3, c.nowCount)
        assertEquals(10.0, c.absolute, 0.0)
        assertEquals(0.2, c.relative!!, 0.0)
    }

    /** A start at zero has a move but no share; the encoder leaves the key out. */
    @Test fun aMissingShareIsNull() {
        assertNull(CoreTrendWindow.parse(
            """{"absolute":4,"beforeCount":5,"beforeMean":0,"nowCount":5,"nowMean":4}""")!!.relative)
    }

    @Test fun nothingToCompareAndRefusalsAreNull() {
        assertNull(CoreTrendWindow.parse("null"))
        assertNull(CoreTrendWindow.parse("""{"error":"unknownOp"}"""))
    }
}
