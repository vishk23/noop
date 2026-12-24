package com.noop.ui.forge

import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp

/**
 * Fork (DX23876): the pulse colours every Forge heart curve is drawn in, the twin of iOS `StrandPalette.pulseColor`
 * and `pulseGradient`. The six steps are design tokens (`pulse0`..`pulse5`); the level of a bpm (0..5) comes from the
 * core (`CoreForgeDisplay.pulseLevels`), or from the night's own range on the Sleep tab. Presentation only.
 */
object ForgePulseColors {
    @Composable
    fun steps(): List<Color> = with(ForgeTokens.StrandPalette) {
        listOf(pulse0, pulse1, pulse2, pulse3, pulse4, pulse5).map { it.resolve() }
    }

    /** The colour at a fractional level 0..5, blended between its two neighbouring steps. */
    fun color(level: Double, steps: List<Color>): Color {
        if (steps.isEmpty()) return Color.Unspecified
        val top = steps.size - 1
        val l = level.coerceIn(0.0, top.toDouble())
        val i = l.toInt().coerceAtMost(top - 1).coerceAtLeast(0)
        return lerp(steps[i], steps[(i + 1).coerceAtMost(top)], (l - i).toFloat().coerceIn(0f, 1f))
    }

    /**
     * A bottom-to-top brush for a curve drawn between [startY] (the low value's pixel row) and [endY] (the high
     * value's): [levels] are the colour levels of evenly spaced bpm from the low end to the high end.
     */
    fun verticalBrush(levels: List<Double>, steps: List<Color>, startY: Float, endY: Float): Brush {
        val colors = if (levels.size < 2) List(2) { color(levels.firstOrNull() ?: 0.0, steps) }
                     else levels.map { color(it, steps) }
        return Brush.verticalGradient(colors.reversed(), startY = endY, endY = startY)
    }
}
