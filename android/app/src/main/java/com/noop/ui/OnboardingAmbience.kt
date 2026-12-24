package com.noop.ui

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

/**
 * Fork (DX23876), onboarding round 7: the calm sound bed of the onboarding, as iOS's `OnboardingAmbience`. A soft
 * chord made on the device, breathing slowly and moving with the day the steps tell, ending on a warm chord. On
 * from the start, switching it off is remembered under iOS's key; quiet when the phone is on silent or vibrate, or
 * when music is already playing.
 */
object OnboardingAmbience {
    private const val KEY = "onboarding.sound"
    private const val RATE = 44_100

    var enabled by mutableStateOf(true)
        private set

    private val chords = listOf(
        doubleArrayOf(220.00, 329.63, 440.00, 554.37),
        doubleArrayOf(196.00, 293.66, 392.00, 493.88),
        doubleArrayOf(174.61, 261.63, 349.23, 440.00),
        doubleArrayOf(164.81, 246.94, 329.63, 415.30),
        doubleArrayOf(146.83, 220.00, 293.66, 369.99),
        doubleArrayOf(130.81, 196.00, 261.63, 329.63),
    )

    @Volatile private var targets = chords[0].copyOf()
    @Volatile private var levelTarget = 0.0
    @Volatile private var fadeSeconds = 3.0

    /** One player thread's own flag. Each thread clears only its own, so an old thread winding down never stops
     *  the one a quick "on" just started; [lock] makes "faded out, so stop" and "start again" one decision. */
    private class Player { @Volatile var alive = true }
    private val lock = Any()
    private var player: Player? = null

    fun load(context: Context) { enabled = NoopPrefs.of(context).getBoolean(KEY, true) }

    fun toggle(context: Context) = setEnabled(context, !enabled)

    fun setEnabled(context: Context, on: Boolean) {
        enabled = on
        NoopPrefs.of(context).edit().putBoolean(KEY, on).apply()
        if (on) start(context) else fade(0.0, 1.2)
    }

    fun resumeIfWanted(context: Context) { load(context); if (enabled) start(context) }

    /** Moves the chord to the part of the day [progress] (0 to 1) stands for. */
    fun follow(progress: Float) {
        val i = (progress * (chords.size - 1)).roundToInt().coerceIn(0, chords.size - 1)
        targets = chords[i].copyOf()
    }

    /** The end: the evening chord, then a slow fade. */
    fun finish() {
        targets = chords.last().copyOf()
        fade(0.0, 4.0)
    }

    /** Quiet while the onboarding is not on screen (the app went to the background); [resumeIfWanted] brings it back. */
    fun pause() = fade(0.0, 0.6)

    private fun fade(target: Double, seconds: Double) { fadeSeconds = seconds; levelTarget = target }

    private fun start(context: Context) {
        val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        // Silent or vibrate keeps it silent; music already playing keeps its music.
        if (audio.ringerMode != AudioManager.RINGER_MODE_NORMAL || audio.isMusicActive) return
        synchronized(lock) {
            fade(1.0, 3.0)
            if (player?.alive == true) return
            val next = Player()
            player = next
            Thread({ play(next) }, "onboarding-ambience").apply { isDaemon = true; start() }
        }
    }

    private fun play(me: Player) {
        val frames = 1024
        val track = AudioTrack.Builder()
            .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
            .setAudioFormat(AudioFormat.Builder().setSampleRate(RATE).setEncoding(AudioFormat.ENCODING_PCM_FLOAT)
                .setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build())
            .setBufferSizeInBytes(max(AudioTrack.getMinBufferSize(RATE, AudioFormat.CHANNEL_OUT_MONO,
                AudioFormat.ENCODING_PCM_FLOAT), frames * 4 * 2))
            .build()
        val freqs = targets.copyOf()
        val phases = DoubleArray(4)
        var swell = 0.0
        var level = 0.0
        val buffer = FloatArray(frames)
        runCatching { track.play() }
        try {
            while (me.alive) {
                val goal = levelTarget
                val step = 1.0 / max(1.0, fadeSeconds * RATE)
                val t = targets
                for (n in 0 until frames) {
                    level = if (level < goal) min(goal, level + step) else max(goal, level - step)
                    swell += 2 * PI * 0.08 / RATE
                    if (swell > 2 * PI) swell -= 2 * PI
                    var sum = 0.0
                    for (i in 0 until 4) {
                        freqs[i] += (t[i] - freqs[i]) * 0.00002
                        phases[i] += 2 * PI * freqs[i] / RATE
                        if (phases[i] > 2 * PI) phases[i] -= 2 * PI
                        val breath = 0.65 + 0.35 * sin(swell + i * 1.3)
                        sum += sin(phases[i]) * (1.0 / (i + 1)) * breath
                    }
                    buffer[n] = (sum * 0.05 * level).toFloat()
                }
                track.write(buffer, 0, frames, AudioTrack.WRITE_BLOCKING)
                if (goal == 0.0 && abs(level) < 0.0001) {
                    // Faded out: stop, unless a start asked for sound again meanwhile.
                    synchronized(lock) { if (levelTarget == 0.0) me.alive = false }
                }
            }
        } finally {
            me.alive = false
            runCatching { track.stop() }
            track.release()
        }
    }
}
