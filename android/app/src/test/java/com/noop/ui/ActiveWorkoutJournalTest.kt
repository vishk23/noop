package com.noop.ui

import com.noop.data.HrSample
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.Executors

/**
 * The running non-GPS workout (#529) goes to the core's journal (`workout.journal.*`, `CoreWorkoutJournal`) instead
 * of a SharedPreferences string rewritten on every sample: at most one store every ten seconds, carrying only the
 * samples the core does not hold yet, and the latest state at once on start, pause and leaving the app. The core's
 * side of the wire is pinned by `CoreWorkoutJournalTests` with the same request and answer files.
 */
class ActiveWorkoutJournalTest {

    /** Answers like the core: holds the samples per workout, refuses a store it cannot join. */
    private class FakeCore {
        val calls = mutableListOf<Pair<String, JSONObject>>()
        var held = 0
        var heldStart = 0L
        var forceResend = false
        var loadAnswer = """{"removeLegacy":false}"""

        fun call(op: String, args: String): String? {
            val o = JSONObject(args)
            calls += op to o
            return when (op) {
                "workout.journal.store" -> {
                    val from = o.getInt("from")
                    if (forceResend || (from != 0 && (from != held || heldStart != o.getLong("startMs")))) {
                        forceResend = false
                        """{"resend":true}"""
                    } else {
                        held = from + o.getJSONArray("samples").length(); heldStart = o.getLong("startMs")
                        """{"stored":$held}"""
                    }
                }
                "workout.journal.clear" -> { held = 0; heldStart = 0; """{"ok":true}""" }
                "workout.journal.load" -> loadAnswer
                else -> null
            }
        }

        fun stores() = calls.filter { it.first == "workout.journal.store" }.map { it.second }
    }

    private var now = 1_700_000_100_000L
    private val core = FakeCore()
    private val journal = ActiveWorkoutJournal("/data/workout", core::call, Executors.newSingleThreadExecutor()) { now }

    private fun sample(i: Int) = HrSample(deviceId = "my-whoop", ts = 1_700_000_001L + i, bpm = 120 + i)

    private fun snapshot(count: Int, pausedAtMs: Long? = null, startMs: Long = 1_700_000_000_123L,
                         samples: List<HrSample> = (0 until count).map(::sample)) =
        ActiveWorkoutStore.Snapshot(startMs = startMs, sportName = "Tennis", deviceId = "my-whoop",
                                    samples = samples, avgHr = 132, peakHr = 145,
                                    liveStrain = 8.4, pausedAtMs = pausedAtMs, pausedDurationMs = 45_000L)

    private fun samplesOf(o: JSONObject): List<Long> {
        val a = o.getJSONArray("samples")
        return (0 until a.length()).map { a.getJSONArray(it).getLong(0) }
    }

    @Test
    fun theRequestIsTheOneTheCoreIsPinnedOn() {
        val pinned = JSONObject(javaClass.getResource("/workout_journal/store-request.json")!!.readText())
        journal.save(snapshot(2, pausedAtMs = 1_700_000_090_456L,
                              samples = listOf(HrSample("my-whoop", 1_700_000_001L, 120),
                                               HrSample("my-whoop", 1_700_000_002L, 145))))
        journal.awaitIdle()
        val sent = core.stores().single()
        for (key in pinned.keys()) {
            if (key == "samples") assertEquals(pinned.getJSONArray(key).toString(), sent.getJSONArray(key).toString())
            else assertEquals(key, pinned.get(key).toString(), sent.get(key).toString())
        }
        assertEquals(pinned.length(), sent.length())
    }

    @Test
    fun samplesAreBatchedAndOnlyTheNewOnesCross() {
        journal.save(snapshot(0))
        for (i in 1..9) { now += 1_000; journal.offer(snapshot(i)) }
        journal.awaitIdle()
        assertEquals("nothing within ten seconds of the last store", 1, core.stores().size)
        now += 1_000
        journal.offer(snapshot(10))
        journal.awaitIdle()
        val second = core.stores().last()
        assertEquals(0, second.getInt("from"))
        assertEquals(10, samplesOf(second).size)
        for (i in 11..20) { now += 1_000; journal.offer(snapshot(i)) }
        journal.awaitIdle()
        val third = core.stores().last()
        assertEquals(10, third.getInt("from"))
        assertEquals((10 until 20).map { 1_700_000_001L + it }, samplesOf(third))
        assertEquals(20, core.held)
    }

    @Test
    fun leavingTheAppWritesTheLatestStateAndNothingTwice() {
        journal.save(snapshot(3))
        now += 2_000
        journal.offer(snapshot(4))
        journal.flush()
        journal.awaitIdle()
        assertEquals(2, core.stores().size)
        assertEquals(listOf(1_700_000_004L), samplesOf(core.stores().last()))
        journal.flush()
        journal.awaitIdle()
        assertEquals("an unchanged workout is not stored again", 2, core.stores().size)
    }

    @Test
    fun aRefusedJoinSendsEverything() {
        journal.save(snapshot(5))
        journal.awaitIdle()
        core.forceResend = true
        journal.save(snapshot(8, pausedAtMs = now))
        journal.awaitIdle()
        val stores = core.stores()
        assertEquals(3, stores.size)
        assertEquals(5, stores[1].getInt("from"))
        assertEquals(0, stores[2].getInt("from"))
        assertEquals(8, samplesOf(stores[2]).size)
        assertEquals(8, core.held)
    }

    @Test
    fun clearEndsTheWorkoutAndTheNextOneStartsWhole() {
        journal.save(snapshot(5))
        journal.clear()
        journal.flush()
        journal.save(snapshot(2, startMs = 1_700_000_500_000L))
        journal.awaitIdle()
        assertEquals(listOf("workout.journal.store", "workout.journal.clear", "workout.journal.store"),
                     core.calls.map { it.first })
        assertEquals(0, core.stores().last().getInt("from"))
    }

    @Test
    fun loadReadsTheCoresAnswerAndPassesTheOldKey() {
        core.loadAnswer = javaClass.getResource("/workout_journal/load-answer.json")!!.readText()
        val loaded = journal.load(legacy = "v1-old-line")
        assertEquals("v1-old-line", core.calls.single().second.getString("legacy"))
        val snap = loaded.snapshot
        assertNotNull(snap)
        snap!!
        assertEquals(1_700_000_000_123L, snap.startMs)
        assertEquals("Tennis", snap.sportName)
        assertEquals("my-whoop", snap.deviceId)
        assertEquals(1_700_000_090_456L, snap.pausedAtMs)
        assertEquals(45_000L, snap.pausedDurationMs)
        assertEquals(listOf(HrSample("my-whoop", 1_700_000_001L, 120), HrSample("my-whoop", 1_700_000_002L, 145)),
                     snap.samples)
        assertEquals(8.4, snap.liveStrain, 0.0)
        assertFalse(loaded.removeLegacy)
    }

    @Test
    fun noWorkoutOrNoCoreLoadsNothing() {
        core.loadAnswer = """{"removeLegacy":true}"""
        val loaded = journal.load(legacy = null)
        assertNull(loaded.snapshot)
        assertTrue(loaded.removeLegacy)
        assertFalse(core.calls.single().second.has("legacy"))
        val noCore = ActiveWorkoutJournal("/data/workout", { _, _ -> null }, Executors.newSingleThreadExecutor()) { now }
        val none = noCore.load(legacy = "x")
        assertNull(none.snapshot)
        assertFalse("without the core the old key stays", none.removeLegacy)
    }

    @Test
    fun theStoreRemovesTheOldKeyOnlyWhenTheCoreSaysSo() {
        val prefs = ActiveWorkoutTargetZoneTest.FakeSharedPreferences()
        prefs.edit().putString(ActiveWorkoutStore.KEY_SNAPSHOT, "v1-old-line").apply()
        val store = ActiveWorkoutStore(prefs, journal)
        core.loadAnswer = """{"removeLegacy":false}"""
        store.load()
        assertEquals("v1-old-line", prefs.getString(ActiveWorkoutStore.KEY_SNAPSHOT, null))
        core.loadAnswer = javaClass.getResource("/workout_journal/load-answer.json")!!.readText()
            .replace("\"removeLegacy\":false", "\"removeLegacy\":true")
        assertEquals("Tennis", store.load()?.sportName)
        assertNull(prefs.getString(ActiveWorkoutStore.KEY_SNAPSHOT, null))
    }

    @Test
    fun aSnapshotSentAsJsonKeepsItsSamplesInOrder() {
        // The wire carries samples as [ts, bpm] pairs.
        val a = JSONArray(ActiveWorkoutJournal.storeArgs("/d", snapshot(3), 1).toString().let { JSONObject(it) }
            .getJSONArray("samples").toString())
        assertEquals(2, a.length())
        assertEquals(1_700_000_002L, a.getJSONArray(0).getLong(0))
        assertEquals(122, a.getJSONArray(1).getInt(1))
    }
}
