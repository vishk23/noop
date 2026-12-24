package com.noop.ui

import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Bolt
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.unit.Dp

/**
 * The charging bolt breathing slowly while the strap is on its charger, as iOS's `ChargingBoltPulse`. Posed still under
 * battery saver and "Remove animations". The caller's label says "charging"; the bolt itself is silent.
 */
@Composable
internal fun ChargingBolt(tint: Color, size: Dp) {
    val alpha = if (rememberPoseStill()) null else
        rememberInfiniteTransition(label = "charging").animateFloat(
            1f, 0.3f, infiniteRepeatable(tween(1100), RepeatMode.Reverse), label = "charging")
    Icon(Icons.Rounded.Bolt, contentDescription = null, tint = tint,
         modifier = Modifier.size(size).graphicsLayer { this.alpha = alpha?.value ?: 1f })
}
