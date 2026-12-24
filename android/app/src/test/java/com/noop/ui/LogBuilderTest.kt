package com.noop.ui

import com.noop.core.CoreStorage
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LogBuilderTest {
    /** The deadline this replaces waited for the blocked read; this one must come back while it still blocks. */
    @Test fun `a read that cannot be stopped does not hold the deadline open`() = runBlocking {
        val started = System.nanoTime()
        assertNull(withinMillis(100) { Thread.sleep(3_000); 1 })
        assertTrue((System.nanoTime() - started) / 1_000_000 < 2_000)
        assertEquals(1, withinMillis(2_000) { 1 })
    }

    @Test fun `a table that did not answer keeps its place in the count`() {
        val silent = CoreStorage.parseTable(JSONObject("""{"count":14,"key":null,"rows":null,"bytes":null}"""))
        assertEquals(CoreStorage.Table(14, null, 0, 0), silent)
        assertEquals(CoreStorage.Table(14, "hr", 5, 40),
                     CoreStorage.parseTable(JSONObject("""{"count":14,"key":"hr","rows":5,"bytes":40}""")))
        assertNull(CoreStorage.parseTable(JSONObject("""{"error":"noStore"}""")))
    }
}
