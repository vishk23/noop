package com.noop.ble

import android.content.Context
import android.os.SystemClock
import com.noop.core.CoreEcg
import com.noop.core.CoreRead
import com.noop.core.SwiftCore
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import org.json.JSONObject
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

/**
 * Fork (DX23876): the Bluetooth host of one ECG reading, after Apple's `EcgReadingController`. The shared core
 * (`CoreEcgCapture`) decides everything; this sends the command it asks for and forwards the strap's frames.
 *
 * Everything runs on one thread, in order, so a command's sequence always reaches the core before the reply to it.
 */
class EcgReadingSession(private val context: Context, private val link: Link) {
    /** What the reading needs from [WhoopBleClient]. */
    interface Link {
        val ready: Boolean
        val connected: Boolean
        val deviceId: String
        val identity: String
        fun mayBeRunning(deviceId: String): Boolean
        fun setMayBeRunning(deviceId: String, value: Boolean)
        /** The sequence the command went out with, or null when the link or a gate refused it. */
        fun send(deviceId: String, opcode: Int, payload: ByteArray, cleanup: Boolean): Int?
        /** Takes the link for the reading: a history sync in flight is stopped, new ones wait. */
        fun prepare()
        /** The reading is over; [stopConfirmed] releases a sync that waited. */
        fun finished(stopConfirmed: Boolean)
        fun log(line: String)
    }

    private val worker = Executors.newSingleThreadScheduledExecutor { Thread(it, "ecg-reading").apply { isDaemon = true } }
    private var ticker: ScheduledFuture<*>? = null
    private val _state = MutableStateFlow(CoreEcg.Capture())
    val state: StateFlow<CoreEcg.Capture> = _state.asStateFlow()

    /** From the moment a reading is asked for until its stop has settled. */
    @Volatile var active = false
        private set
    private var deviceId = ""

    val isReady: Boolean get() = link.ready && !active

    fun begin(wrist: String) = start(JSONObject().put("event", "begin").put("wrist", wrist))
    fun retry() = start(JSONObject().put("event", "retry"))
    fun cancel() = post("cancel")
    fun disconnected() { if (active) post("disconnected") }

    /** A finished reading back to its start screen. */
    fun reset() { if (!active) post("reset") }

    /** Every verified live frame while a reading runs; only replies and ECG packets matter. */
    fun offer(frame: ByteArray) {
        if (!active || frame.size < 13) return
        val type = frame[8].toInt() and 0xFF
        if (type != REPLY && type != PUFFIN_REPLY && type != REALTIME_RAW) return
        worker.execute {
            if (active) apply(JSONObject().put("event", "frame")
                .put("frame", android.util.Base64.encodeToString(frame, android.util.Base64.NO_WRAP)))
        }
    }

    private fun start(event: JSONObject) {
        worker.execute {
            if (active) return@execute
            deviceId = link.deviceId
            active = true
            CoreRead.open(context)
            val ready = link.ready
            if (ready) link.prepare()
            apply(event.put("ready", ready).put("deviceId", deviceId).put("identity", link.identity)
                .put("mayBeRunning", link.mayBeRunning(deviceId)))
            if (active) ticker = worker.scheduleWithFixedDelay({
                runCatching { if (active) apply(JSONObject().put("event", "tick").put("connected", link.connected)) }
            }, 250, 250, TimeUnit.MILLISECONDS)
        }
    }

    private fun post(event: String) = worker.execute { apply(JSONObject().put("event", event)) }

    /** One event into the core, then whatever it wants sent, until it waits for something. */
    private fun apply(event: JSONObject) {
        var next: JSONObject? = event
        while (next != null) {
            next.put("now", SystemClock.elapsedRealtime() / 1000.0).put("wall", System.currentTimeMillis() / 1000.0)
            val answer = if (SwiftCore.available) SwiftCore.call("ecg.capture", next.toString()) else null
            val update = answer?.let { CoreEcg.parseCapture(it, _state.value) }
            if (update == null) {
                link.log("the core did not answer (${answer?.take(60) ?: "unavailable"})")
                if (active) finish(false)
                // Nothing is left running on screen. The strap's own latch keeps offering the stop.
                _state.value = CoreEcg.Capture(phase = "failed", cleanupIncomplete = link.mayBeRunning(deviceId))
                return
            }
            update.logs.forEach(link::log)
            // Never cleared for a drop: only a confirmed stop clears it.
            if (active &&
                update.state.mayBeRunning != link.mayBeRunning(deviceId)) {
                link.setMayBeRunning(deviceId, update.state.mayBeRunning)
            }
            _state.value = update.state
            next = update.send?.let { send ->
                val sequence = link.send(deviceId, send.opcode, send.payload, send.cleanup)
                JSONObject().put("event", "sent").put("token", send.token).put("sequence", sequence ?: -1)
            }
        }
        if (active && !_state.value.running) finish(!_state.value.mayBeRunning)
    }

    private fun finish(stopConfirmed: Boolean) {
        ticker?.cancel(false)
        ticker = null
        active = false
        link.finished(stopConfirmed)
    }

    companion object {
        private const val REPLY = 36
        private const val PUFFIN_REPLY = 38
        private const val REALTIME_RAW = 43
        /** The only opcodes a reading may send: wrist, filtered stream, raw save, history abort, generation. */
        val OPCODES = setOf(123, 139, 125, 20, 124)
    }
}
