package com.noop.testcentre

import org.junit.Assert.assertEquals
import org.junit.Test

/** #91: the log names how large each storage folder is and what fills the cache. */
class StorageLineTest {
    private val mb = 1024L * 1024L

    @Test fun namesFoldersAndTheLargestCacheEntries() {
        val line = AndroidDiagnostics.storageLine(
            listOf("cache" to (46_600 * mb to false), "files" to (12 * mb to false), "databases" to (1_600 * mb to false)),
            listOf("a" to (10 * mb to false), "big" to (46_000 * mb to true), "b" to (500 * mb to false), "c" to (1 * mb to false)),
        )
        assertEquals("cache 46600 MB, files 12 MB, databases 1600 MB; largest in cache: big ≥46000 MB, b 500 MB, a 10 MB", line)
    }

    @Test fun anEmptyCacheNamesNoEntries() {
        assertEquals("cache 0 MB", AndroidDiagnostics.storageLine(listOf("cache" to (0L to false)),
                                                                listOf("empty" to (0L to false))))
    }
}
