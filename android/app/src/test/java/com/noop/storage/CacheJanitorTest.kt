package com.noop.storage

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class CacheJanitorTest {
    private val gb = 1024L * 1024 * 1024
    private val now = 1_800_000_000_000L
    private val old = now - 2 * CacheJanitor.IDLE_MS

    @Test fun withinBudgetNothingIsRemoved() {
        val entries = listOf(CacheJanitor.Entry("logs", gb / 2, old), CacheJanitor.Entry("food", gb / 4, old))
        assertTrue(CacheJanitor.toRemove(entries, now).isEmpty())
    }

    @Test fun overBudgetRemovesIdleEntriesLargestFirstAndKeepsBusyOnes() {
        val entries = listOf(
            CacheJanitor.Entry("small", 10, old),
            CacheJanitor.Entry("busy", 2 * gb, now - 1000),
            CacheJanitor.Entry("big", 3 * gb, old),
        )
        assertEquals(listOf("big", "small"), CacheJanitor.toRemove(entries, now).map { it.name })
    }

    @Test fun summaryNamesTheLargest() {
        val line = CacheJanitor.summary(listOf(CacheJanitor.Entry("big", 3 * gb, old)), now)
        assertTrue(line, line.startsWith("3072 MB removed at ") && line.endsWith("(big 3072 MB)"))
    }
}
