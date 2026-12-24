package com.noop.ble

import java.io.File
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * A drain interrupted by a drop or a stop banks its progress before the anchor goes (#2443).
 *
 * The resume cursor is committed only when a drain ENDS, so an interrupted drain used to throw its
 * progress away: the next connect refetched from the old cursor, the ring re-served what had already
 * been stored, and those copies resolved under the NEXT session's SyncTime anchor. Landing a second or
 * two off, they missed `rrInterval`'s (deviceId, ts, rrMs, seq) key instead of colliding with it, so the
 * beats were stored twice and the night's HRV was refused. One reported night had 1,753 of 4,346
 * records served twice.
 *
 * A BLE source has no unit-testable surface, so the wiring is pinned against the source the way
 * `StressPersonalBaselineSurfaceTest` pins its own. What actually needs pinning is the ORDER: the commit
 * has to run after the hypnogram flush, so a burst still assembling banks against the cursor it belongs
 * to, and before the driver is torn down, because the commit asks the driver to resolve the candidate
 * ring time and a stopped driver has no anchor left.
 */
class OuraInterruptedDrainCursorTest {

    /** Offsets of real CALL sites, excluding the declaration and any mention in a doc comment. */
    private fun callSites(src: String): List<Int> =
        Regex("\\bcommitInterruptedDrainCursor\\(\\)").findAll(src).map { it.range.first }
            .filter { at ->
                val lineStart = src.lastIndexOf('\n', at).let { if (it < 0) 0 else it + 1 }
                val line = src.substring(lineStart, at).trim()
                !line.startsWith("private fun") && !line.startsWith("private func") &&
                    !line.startsWith("*") && !line.startsWith("//") && !line.startsWith("///")
            }.toList()

    /** The repository root, found from an Android path so the Kotlin halves run wherever the Swift side moves. */
    private fun repoRoot(): File {
        val userDir = File(System.getProperty("user.dir") ?: ".")
        val candidates = listOf(userDir, File(userDir, ".."), File(userDir, "../.."))
        return candidates.firstOrNull { File(it, KOTLIN_SOURCE).isFile }
            ?: error("could not locate the repo root from ${userDir.absolutePath}")
    }

    private fun source(path: String): String = File(repoRoot(), path).readText()

    private val kotlinSource by lazy { source(KOTLIN_SOURCE) }
    private val swiftSource by lazy { source("Strand/BLE/OuraLiveSource.swift") }

    // Each platform has its own methods: the Swift ones are excluded from this suite with the other retired parity
    // checks (`forkRetiredParityTests` in app/build.gradle.kts), and the Kotlin ones must keep running.

    @Test
    fun `kotlin commits an interrupted drain cursor at both teardowns`() {
        // Two teardowns each: the deliberate stop() and the involuntary disconnect. The report named
        // only the disconnect; a stop() mid-drain loses the cursor by exactly the same route.
        assertEquals2(
            "Kotlin must bank an interrupted drain at BOTH teardowns",
            2,
            callSites(kotlinSource).size,
        )
    }

    @Test
    fun `swift commits an interrupted drain cursor at both teardowns`() {
        assertEquals2(
            "Swift must bank an interrupted drain at BOTH teardowns",
            2,
            callSites(swiftSource).size,
        )
    }

    @Test
    fun `kotlin commits after the hypnogram flush, never before it`() = assertCommitsFollowTheFlush("Kotlin", kotlinSource)

    @Test
    fun `swift commits after the hypnogram flush, never before it`() = assertCommitsFollowTheFlush("Swift", swiftSource)

    private fun assertCommitsFollowTheFlush(label: String, src: String) {
        val drops = Regex("dropUnanchoredHypnogramBursts\\(\\)").findAll(src)
            .map { it.range.first }.toList()
        val commits = callSites(src)
        assertTrue("$label: no wired commit found", commits.isNotEmpty())
        for (commit in commits) {
            val precedingDrop = drops.lastOrNull { it < commit }
            assertTrue(
                "$label: a commit at $commit has no hypnogram flush before it; a burst still " +
                    "assembling would bank against the wrong cursor",
                precedingDrop != null && commit - precedingDrop < 400,
            )
        }
    }

    @Test
    fun `swift commits before the driver is torn down`() {
        // Swift tears the driver down at both teardowns; Kotlin only in stop(). Where the teardown
        // exists, the commit must precede it, or there is no anchor left to resolve the candidate.
        val swiftStops = Regex("driver\\?\\.stop\\(\\)").findAll(swiftSource).map { it.range.first }.toList()
        val swiftCommits = callSites(swiftSource)
        assertTrue("Swift: expected two wired commits, found ${swiftCommits.size}", swiftCommits.size == 2)
        for (commit in swiftCommits) {
            val nextStop = swiftStops.firstOrNull { it > commit }
            assertTrue(
                "Swift: the commit at $commit is not immediately before a driver teardown",
                nextStop != null && nextStop - commit < 200,
            )
        }
    }

    @Test
    fun `kotlin helper commits only mid-drain and only with banked progress`() {
        // Committing on every teardown would write a "stopped early" line for a link that dropped while
        // merely streaming, and would ask the cursor rules to judge a drain that banked nothing.
        val kotlinHelper = kotlinSource.substringAfter("private fun commitInterruptedDrainCursor()")
            .substringBefore("private fun commitResumeCursor")
        assertTrue(
            "Kotlin: the helper must gate on the drain phase",
            kotlinHelper.contains("OuraDriverPhase.FetchingHistory"),
        )
        assertTrue(
            "Kotlin: the helper must gate on banked progress",
            kotlinHelper.contains("drain.maxStoredRingTime"),
        )
        assertTrue(
            "Kotlin: the helper must reuse the existing stopped-early rules, not new cursor logic",
            kotlinHelper.contains("commitResumeCursor(drainCompleted = false)"),
        )
        // An interrupted drain must NOT make the #2097 reboot judgement. That judgement wipes the cursor
        // to 0 and re-pulls the ring's whole history, and it declines when this session never adopted an
        // anchor, which is the ordinary state of a drain cut short early. Answering "no evidence" with a
        // full re-pull would double-store everything re-served, which is the defect being fixed.
        assertTrue(
            "Kotlin: an interrupted drain must defer the reboot judgement",
            kotlinHelper.contains("drain.sawPreResumeData"),
        )
    }

    @Test
    fun `swift helper commits only mid-drain and only with banked progress`() {
        val swiftHelper = swiftSource.substringAfter("private func commitInterruptedDrainCursor()")
            .substringBefore("private func commitResumeCursor")
        assertTrue(
            "Swift: the helper must gate on the drain phase",
            swiftHelper.contains("driver.phase == .fetchingHistory"),
        )
        assertTrue(
            "Swift: the helper must gate on banked progress",
            swiftHelper.contains("drain.maxStoredRingTime"),
        )
        assertTrue(
            "Swift: the helper must reuse the existing stopped-early rules, not new cursor logic",
            swiftHelper.contains("commitResumeCursor(drainCompleted: false)"),
        )
        assertTrue(
            "Swift: an interrupted drain must defer the reboot judgement",
            swiftHelper.contains("!drain.sawPreResumeData"),
        )
    }

    private fun assertEquals2(message: String, expected: Int, actual: Int) {
        assertTrue("$message (expected $expected, found $actual)", expected == actual)
    }

    private companion object {
        const val KOTLIN_SOURCE = "android/app/src/main/java/com/noop/ble/OuraLiveSource.kt"
    }
}
