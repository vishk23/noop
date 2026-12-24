package com.noop.core

import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Build
import android.os.PowerManager
import org.json.JSONObject

/**
 * The coach memory in the Swift core (`CoreCoachMemory.swift`, the Apple app's `CoachSemanticMemory`): Android reports
 * the device state, installs the embedding model once its file is on the device and starts the runs. Blocking JNI
 * calls; run them off the main thread.
 */
object CoreCoachMemory {
    data class Kind(val label: String, val indexed: Int, val pending: Int)
    data class Status(
        val enabled: Boolean, val keepReady: Boolean, val hasModel: Boolean, val modelLoaded: Boolean,
        val indexing: Boolean, val indexed: Int, val pending: Int, val percent: Int,
        val pausedText: String?, val chatLine: String?, val lastNightRunMs: Long?, val kinds: List<Kind>,
    )

    fun status(): Status? = call("coach.semantic.status", JSONObject())?.let(::parse)

    fun installModel(path: String): Boolean =
        call("coach.semantic.installModel", JSONObject().put("path", path))?.optBoolean("ok") ?: false

    /** The model file was deleted: the memory stops using it and answers with keywords. */
    fun removeModel(): Boolean = call("coach.semantic.removeModel", JSONObject())?.optBoolean("ok") ?: false

    fun setEnabled(on: Boolean): Status? = call("coach.semantic.setEnabled", JSONObject().put("on", on))?.let(::parse)

    fun setKeepReady(on: Boolean): Status? = call("coach.semantic.setKeepReady", JSONObject().put("on", on))?.let(::parse)

    /** Works the backlog until it is empty, the pace rule stops it or [stop] cancels it. The device state is reported
     *  again whenever it changes while the run lasts, so unplugging, power saver or warmth stop it as on iOS. */
    fun run(context: Context, kind: String): Status? {
        startWatching(context)
        try {
            return call("coach.semantic.run", conditions(context).put("context", kind))?.let(::parse)
        } finally {
            stopWatching(context)
        }
    }

    private var watchers = 0
    private var receiver: android.content.BroadcastReceiver? = null
    private var thermalListener: PowerManager.OnThermalStatusChangedListener? = null

    /** Reports charger, battery, power saver and warmth to the core each time one changes, until [stopWatching]
     *  (counted, so the app in front and a night run can both watch). The pace rule reads them on every pass. */
    @Synchronized
    fun startWatching(context: Context) {
        if (watchers++ > 0) return
        val app = context.applicationContext
        val report = { Thread { runCatching { call("coach.semantic.conditions", conditions(app)) } }.start() }
        val r = object : android.content.BroadcastReceiver() {
            override fun onReceive(c: Context?, intent: Intent?) { report() }
        }
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_BATTERY_CHANGED)
            addAction(Intent.ACTION_POWER_CONNECTED)
            addAction(Intent.ACTION_POWER_DISCONNECTED)
            addAction(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED)
        }
        runCatching { app.registerReceiver(r, filter) }.onSuccess { receiver = r }
        val power = app.getSystemService(Context.POWER_SERVICE) as? PowerManager
        if (Build.VERSION.SDK_INT >= 29 && power != null) {
            val listener = PowerManager.OnThermalStatusChangedListener { report() }
            runCatching { power.addThermalStatusListener(listener) }.onSuccess { thermalListener = listener }
        }
    }

    @Synchronized
    fun stopWatching(context: Context) {
        if (watchers == 0 || --watchers > 0) return
        val app = context.applicationContext
        receiver?.let { runCatching { app.unregisterReceiver(it) } }
        receiver = null
        val power = app.getSystemService(Context.POWER_SERVICE) as? PowerManager
        if (Build.VERSION.SDK_INT >= 29) thermalListener?.let { runCatching { power?.removeThermalStatusListener(it) } }
        thermalListener = null
    }

    fun stop() { call("coach.semantic.stop", JSONObject()) }

    private val lifecycleSeq = java.util.concurrent.atomic.AtomicInteger(0)

    /** Numbers a front or back transition where it happens (the main thread), before the call goes to a thread. */
    fun nextLifecycleSeq(): Int = lifecycleSeq.incrementAndGet()

    fun appBecameActive(context: Context, seq: Int) { call("coach.semantic.active", conditions(context).put("seq", seq)) }

    fun appWentToBackground(seq: Int) { call("coach.semantic.background", JSONObject().put("seq", seq)) }

    /** Charger, battery, power saver and warmth, as the core's pace rule (`IndexingPace`) reads them. */
    fun conditions(context: Context): JSONObject {
        val battery = context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val status = battery?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
        val level = battery?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = battery?.getIntExtra(BatteryManager.EXTRA_SCALE, -1) ?: -1
        val power = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
        val args = JSONObject()
            .put("charging", status == BatteryManager.BATTERY_STATUS_CHARGING || status == BatteryManager.BATTERY_STATUS_FULL)
            .put("lowPower", power?.isPowerSaveMode == true)
        if (level >= 0 && scale > 0) args.put("battery", level.toDouble() / scale)
        if (Build.VERSION.SDK_INT >= 29 && power != null) args.put("thermal", power.currentThermalStatus)
        return args
    }

    private fun parse(o: JSONObject): Status {
        val kinds = o.optJSONArray("kinds")
        return Status(
            enabled = o.optBoolean("enabled"), keepReady = o.optBoolean("keepReady"), hasModel = o.optBoolean("hasModel"),
            modelLoaded = o.optBoolean("modelLoaded"), indexing = o.optBoolean("indexing"),
            indexed = o.optInt("indexed"), pending = o.optInt("pending"), percent = o.optInt("percent"),
            pausedText = o.optString("pausedText").takeIf { o.has("pausedText") && !o.isNull("pausedText") && it.isNotEmpty() },
            chatLine = o.optString("chatLine").takeIf { o.has("chatLine") && !o.isNull("chatLine") && it.isNotEmpty() },
            lastNightRunMs = if (o.has("lastNightRun") && !o.isNull("lastNightRun")) (o.optDouble("lastNightRun") * 1000).toLong() else null,
            kinds = (0 until (kinds?.length() ?: 0)).mapNotNull { i ->
                kinds?.optJSONObject(i)?.let { Kind(it.optString("label"), it.optInt("indexed"), it.optInt("pending")) }
            },
        )
    }

    private fun call(op: String, args: JSONObject): JSONObject? {
        if (!SwiftCore.available) return null
        return SwiftCore.call(op, args.toString())?.let { runCatching { JSONObject(it) }.getOrNull() }
    }
}
