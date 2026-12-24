package com.noop.ui.forge.studio

import com.noop.ui.forge.resolve
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.noop.ui.forge.Forge
import com.noop.ui.forge.ForgeMetrics
import com.noop.ui.forge.ForgeTokens

/*
 * Fork (DX23876), Training Studio on Android: the controls the session group's pages share (iOS `.borderedProminent`
 * and `.bordered` capsules in Training's orange, `StudioPressStyle`, a NavigationStack sheet with its bar). Analysis
 * migration required: no.
 */

/** Training's orange, the Studio's button colour (iOS `ForgeColor.trainingAccent`). */
@Composable
internal fun sessionAccent(): Color = ForgeTokens.StrandPalette.forgeTrainingAccent.resolve()

/**
 * A capsule button: [prominent] is iOS `.borderedProminent` tinted Training's orange (text in its own ink), otherwise
 * `.bordered` (a quiet fill with the tint as text). [tint] replaces the orange for `.bordered` on a dark stage.
 */
@Composable
internal fun SessionCapsuleButton(text: String, prominent: Boolean, modifier: Modifier = Modifier,
                                  icon: ImageVector? = null, minHeight: Dp = 44.dp, tint: Color? = null,
                                  bold: Boolean = prominent, enabled: Boolean = true, onClick: () -> Unit) {
    val accent = tint ?: sessionAccent()
    val fill = if (prominent) accent else if (tint != null) tint.copy(alpha = 0.18f) else studioFill()
    val ink = if (prominent) studioOnAccent() else accent
    val source = remember { MutableInteractionSource() }
    val pressed by source.collectIsPressedAsState()
    Row(modifier.scale(if (pressed) 0.97f else 1f).alpha(if (enabled) 1f else 0.5f)
            .heightIn(min = minHeight).background(fill, CircleShape)
            .clickable(interactionSource = source, indication = null, enabled = enabled, role = Role.Button,
                       onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
        if (icon != null) {
            Icon(icon, contentDescription = null, tint = ink, modifier = Modifier.size(18.dp))
            Box(Modifier.size(6.dp))
        }
        Text(text, style = Forge.type.subhead.copy(fontWeight = if (bold) FontWeight.SemiBold else FontWeight.Normal),
             color = ink, textAlign = TextAlign.Center)
    }
}

/**
 * The iPhone's sheet in a NavigationStack: a bar with an optional leading and trailing text button around the inline
 * title, then the page scrolling on the canvas.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun SessionSheet(title: String, onDismiss: () -> Unit, leading: Pair<String, () -> Unit>? = null,
                          trailing: Pair<String, () -> Unit>? = null, scrolls: Boolean = true,
                          content: @Composable () -> Unit) {
    ModalBottomSheet(onDismissRequest = onDismiss,
                     sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
                     containerColor = Forge.colors.canvas) {
        Column(Modifier.fillMaxWidth()) {
            Box(Modifier.fillMaxWidth().padding(horizontal = 16.dp).heightIn(min = 44.dp)) {
                leading?.let { (label, action) ->
                    Text(label, style = Forge.type.body, color = sessionAccent(),
                         modifier = Modifier.align(Alignment.CenterStart).clickable(role = Role.Button, onClick = action)
                             .padding(vertical = 10.dp))
                }
                Text(title, style = Forge.type.headline, color = Forge.colors.text,
                     modifier = Modifier.align(Alignment.Center))
                trailing?.let { (label, action) ->
                    Text(label, style = Forge.type.body.copy(fontWeight = FontWeight.SemiBold), color = sessionAccent(),
                         modifier = Modifier.align(Alignment.CenterEnd).clickable(role = Role.Button, onClick = action)
                             .padding(vertical = 10.dp))
                }
            }
            Column(Modifier.fillMaxWidth().let { if (scrolls) it.verticalScroll(rememberScrollState()) else it }
                       .padding(16.dp).padding(bottom = ForgeMetrics.space8)) { content() }
        }
    }
}

/** iOS `sensoryFeedback` kinds the session pages use. */
internal enum class SessionHaptic { Selection, Success }

internal fun sessionHaptic(view: android.view.View, kind: SessionHaptic) {
    val constant = when (kind) {
        SessionHaptic.Selection -> android.view.HapticFeedbackConstants.CLOCK_TICK
        SessionHaptic.Success -> if (android.os.Build.VERSION.SDK_INT >= 30) android.view.HapticFeedbackConstants.CONFIRM
                                 else android.view.HapticFeedbackConstants.LONG_PRESS
    }
    view.performHapticFeedback(constant)
}

/** iOS `LazyVGrid(columns: [GridItem(.adaptive(minimum:))])`: as many equal columns as fit, rows in order. */
@Composable
internal fun <T> SessionAdaptiveGrid(items: List<T>, minimum: Dp, spacing: Dp = 8.dp,
                                     cell: @Composable (T, Modifier) -> Unit) {
    androidx.compose.foundation.layout.BoxWithConstraints(Modifier.fillMaxWidth()) {
        val columns = ((maxWidth + spacing) / (minimum + spacing)).toInt().coerceAtLeast(1)
        Column(verticalArrangement = Arrangement.spacedBy(spacing)) {
            items.chunked(columns).forEach { row ->
                Row(horizontalArrangement = Arrangement.spacedBy(spacing)) {
                    row.forEach { item -> cell(item, Modifier.weight(1f)) }
                    repeat(columns - row.size) { Box(Modifier.weight(1f)) }
                }
            }
        }
    }
}
