package com.noop.ui

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import com.noop.ui.forge.OrganicMotionInput
import kotlin.math.exp
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

/**
 * Fork (DX23876), 2026-11-30: the phone's movement for the living score rings, as iOS's `LiquidMotion.organicMotion`
 * fed through `OrganicScoreMotionFilter`. Gravity tilts the ring's echoes and particles, a hand movement squashes the
 * contour against it. Ref-counted, so the sensors run only while a moving ring is on screen and the wearer left
 * "Motion effect" on; the values are a plain volatile read for the draw, never observable state, and never stored,
 * logged or exported.
 *
 * Android's gravity sensor reads the reaction (upright is +y), CoreMotion's gravity the pull (upright is -y), and
 * both hand the screen's y upward; the ring wants screen x right and y down, so gravity becomes (-x, +y) here where
 * iOS passes (x, -y), and the hand's acceleration (x, -y) on both.
 */
object OrganicMotion : SensorEventListener {
    /** iOS `OrganicScoreMotionPrefs.reactsToMovementKey`: the Today rings lean and ripple as the phone moves. */
    const val REACTS_KEY = "noop.liquidHeroReactsToMovement"

    fun reactsToMovement(context: Context): Boolean = NoopPrefs.of(context).getBoolean(REACTS_KEY, true)
    fun setReactsToMovement(context: Context, on: Boolean) {
        NoopPrefs.of(context).edit().putBoolean(REACTS_KEY, on).apply()
        if (!on) reset()
    }

    @Volatile private var gx = 0.0
    @Volatile private var gy = 0.0
    @Volatile private var ix = 0.0
    @Volatile private var iy = 0.0
    private var rawGx = 0.0
    private var rawGy = 0.0
    private var rawAx = 0.0
    private var rawAy = 0.0
    private var lastNanos = 0L
    private var manager: SensorManager? = null
    private var refCount = 0

    val input: OrganicMotionInput get() = OrganicMotionInput(gx, gy, ix, iy)

    @Synchronized
    fun acquire(context: Context) {
        refCount += 1
        if (manager != null) return
        val sm = context.applicationContext.getSystemService(Context.SENSOR_SERVICE) as? SensorManager ?: return
        val gravity = sm.getDefaultSensor(Sensor.TYPE_GRAVITY) ?: return
        manager = sm
        sm.registerListener(this, gravity, SensorManager.SENSOR_DELAY_GAME)
        sm.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION)?.let { sm.registerListener(this, it, SensorManager.SENSOR_DELAY_GAME) }
    }

    @Synchronized
    fun release() {
        refCount = max(0, refCount - 1)
        if (refCount != 0) return
        manager?.unregisterListener(this)
        manager = null
        reset()
    }

    private fun reset() { gx = 0.0; gy = 0.0; ix = 0.0; iy = 0.0; lastNanos = 0L }

    override fun onSensorChanged(event: SensorEvent) {
        val g = SensorManager.GRAVITY_EARTH.toDouble()
        when (event.sensor.type) {
            Sensor.TYPE_GRAVITY -> { rawGx = -event.values[0] / g; rawGy = event.values[1] / g }
            Sensor.TYPE_LINEAR_ACCELERATION -> { rawAx = event.values[0] / g; rawAy = -event.values[1] / g }
            else -> return
        }
        val dt = if (lastNanos == 0L) 1.0 / 60.0 else (event.timestamp - lastNanos) / 1e9
        lastNanos = event.timestamp
        update(dt)
    }

    /** iOS `OrganicScoreMotionFilter.update`: gravity eased over 0.18 s, the counter-push over 0.06 s. */
    private fun update(rawDelta: Double) {
        val dt = min(max(rawDelta, 0.0), 0.1)
        if (dt <= 0) return
        val (tx, ty) = clamp(rawGx, rawGy)
        val gb = 1 - exp(-dt / 0.18)
        clamp(gx + (tx - gx) * gb, gy + (ty - gy) * gb).let { (x, y) -> gx = x; gy = y }
        // A hand movement is a few tenths of a g; the gain makes that a visible counter-push.
        val (cx, cy) = clamp(-rawAx * 1.6, -rawAy * 1.6)
        val ib = 1 - exp(-dt / 0.06)
        clamp(ix + (cx - ix) * ib, iy + (cy - iy) * ib).let { (x, y) -> ix = x; iy = y }
    }

    private fun clamp(x: Double, y: Double): Pair<Double, Double> {
        val length = hypot(x, y)
        if (length <= 1 || length == 0.0) return x to y
        return x / length to y / length
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
}
