package com.noop.analytics

import com.noop.core.CycleTypes
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

/**
 * Phase 3 (Q54, Q76): the cycle phase and the illness heads-up come from the shared core; without the core's answer
 * the snapshot is honest about it instead of falling back to a Kotlin method.
 */
class V5HealthSignalsTest {
    @Test
    fun `without the core the heads-up is quiet and untrusted`() {
        val s = V5HealthSignals.evaluate(cycle = null, illness = null)
        assertEquals(IllnessSignalEngine.Level.QUIET, s.illness.level)
        assertFalse(s.baselineTrusted)
        assertNull(s.illnessDistance)
        assertNull(s.cycle)
    }

    @Test
    fun `tracking on without a core phase reads unavailable`() {
        val s = V5HealthSignals.evaluate(cycle = CycleTypes.unavailable, illness = null)
        assertEquals(CycleTypes.Phase.UNAVAILABLE, s.cycle?.phase)
        assertNull(s.cycle?.cycleDayLow)
    }
}
