package com.noop.ui.forge.studio

import com.noop.ui.forge.ForgeDisplaySize
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.noop.core.CoreStudio
import com.noop.core.CoreStudio.objects
import com.noop.core.CoreStudio.str
import com.noop.core.CoreStudio.strings
import com.noop.core.StudioText
import com.noop.ui.forge.Forge
import com.noop.ui.forge.ForgeTokens
import com.noop.ui.forge.resolve
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.roundToInt

/*
 * Fork (DX23876), Training Studio on Android: iOS `StudioSeasonBand.swift` and `StudioWeekBoard.swift`. The band's
 * words come from the core (`studio.plan.bandWords`), the board's days from `studio.plan.page` (`CoreStudioPlan`);
 * see docs/fork/android/studio-parity/plan.md.
 */

/**
 * The season band (ui-brief.md, focal moment 1): weeks left to right as the season curve, the phases as soft bands
 * over the columns, the event as a flag on its week and today as a marker. It scrolls by week and a tap selects the
 * week the board below shows. [weeks] are `CoreStudioKit.seasonWeeks` entries (`id`, `total`, `lighter`, `phase`,
 * `parts`), optionally with `phaseName`.
 */
@Composable
fun StudioSeasonBand(weeks: List<JSONObject>, currentWeek: Int?, eventWeek: Int?, selected: Int,
                     onSelectedChange: (Int) -> Unit, compact: Boolean = false) {
    val context = LocalContext.current
    val density = LocalDensity.current
    val haptics = LocalHapticFeedback.current
    // iOS `@ScaledMetric(relativeTo: .caption) minimumSlot = 24`.
    val minimumSlot = 24.dp * density.fontScale
    val maxMinutes = maxOf(weeks.maxOfOrNull { it.optInt("total") } ?: 0, 60)
    val curveHeight = if (compact) 40.dp else 120.dp
    var stripHeight by remember { mutableStateOf(0.dp) }
    // The scale's durations and the phases' names, in the wearer's language, from the core.
    var words by remember { mutableStateOf<JSONObject?>(null) }
    val phases = weeks.mapNotNull { it.str("phase") }.distinct()
    LaunchedEffect(maxMinutes, phases) {
        words = withContext(Dispatchers.IO) {
            CoreStudio.call(context, "studio.plan.bandWords", JSONObject()
                .put("minutes", JSONArray(listOf(maxMinutes, maxMinutes / 2))).put("phases", JSONArray(phases)))
        }
    }
    fun phaseName(week: JSONObject): String? =
        week.str("phaseName") ?: week.str("phase")?.let { words?.optJSONObject("phases")?.str(it) }

    BoxWithConstraints(Modifier.fillMaxWidth().semantics(mergeDescendants = false) {}) {
        val available = maxWidth
        // One week's width in the band: the band's width shared out, never narrower than a readable week number.
        val slot = if (weeks.isEmpty()) minimumSlot else maxOf(minimumSlot, available / weeks.size)
        val scroll = rememberScrollState()
        val slotPx = with(density) { slot.toPx() }
        val availablePx = with(density) { available.toPx() }
        fun target(index: Int) = (index * slotPx - (availablePx - slotPx) / 2).roundToInt().coerceAtLeast(0)
        LaunchedEffect(Unit) {
            val start = weeks.indexOfFirst { it.optInt("id") == (currentWeek ?: selected) }
            if (start >= 0) scroll.scrollTo(target(start))
        }
        var first by remember { mutableStateOf(true) }
        LaunchedEffect(selected) {
            if (first) { first = false; return@LaunchedEffect }
            haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
            val index = weeks.indexOfFirst { it.optInt("id") == selected }
            if (index >= 0) scroll.animateScrollTo(target(index))
        }
        Box(Modifier.horizontalScroll(scroll)) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                if (!compact) {
                    Box(Modifier.onSizeChanged { stripHeight = with(density) { it.height.toDp() } }) {
                        PhaseStrip(weeks, selected, slot, ::phaseName)
                    }
                }
                Box {
                    StudioSeasonCurve(weeks = weeks, selected = selected, eventWeek = eventWeek, slot = slot,
                        maxMinutes = maxMinutes, labelled = !compact,
                        modifier = Modifier.width(slot * weeks.size).height(curveHeight))
                    Row {
                        for (week in weeks) {
                            SeasonColumn(week, selected, currentWeek, eventWeek, slot, curveHeight, phaseName(week)) {
                                onSelectedChange(week.optInt("id"))
                            }
                        }
                    }
                }
            }
        }
        // The scale's words at the band's visible right edge, outside the scrolling season, so a long season at a
        // large text size still shows what its lines mean.
        if (!compact) {
            val durations = words?.optJSONArray("durations").strings()
            Box(Modifier.align(Alignment.TopEnd).padding(end = 4.dp).clearAndSetSemantics {}) {
                listOf(maxMinutes, maxMinutes / 2).forEachIndexed { i, level ->
                    val text = durations.getOrNull(i) ?: return@forEachIndexed
                    val y = stripHeight + 8.dp +
                        with(density) { studioSeasonLevelY(level, maxMinutes, curveHeight.toPx()).toDp() } + 4.dp
                    StudioSeasonScaleLabel(text, Modifier.offset(y = y))
                }
            }
        }
    }
}

@Composable
private fun SeasonColumn(week: JSONObject, selected: Int, currentWeek: Int?, eventWeek: Int?,
                         slot: androidx.compose.ui.unit.Dp, curveHeight: androidx.compose.ui.unit.Dp,
                         phase: String?, onSelect: () -> Unit) {
    val id = week.optInt("id")
    val isSelected = id == selected
    val label = accessibilityText(week, phase, currentWeek, eventWeek)
    Column(Modifier.width(slot).padding(bottom = 4.dp)
        .clickable(onClick = onSelect)
        .semantics(mergeDescendants = true) {
            contentDescription = label
            this.selected = isSelected
            role = Role.Tab
        },
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Spacer(Modifier.height(curveHeight))
        Text(StudioText.t("%lld", id + 1), maxLines = 1,
            color = if (isSelected) Forge.colors.text else Forge.colors.textTertiary,
            style = Forge.type.captionNumber.copy(fontFamily = FontFamily.Default, fontSize = ForgeDisplaySize.caption2,
                fontWeight = if (isSelected) FontWeight.Bold else FontWeight.Medium),
            modifier = Modifier.clearAndSetSemantics {})
        Box(Modifier.size(4.dp).background(if (id == currentWeek) Forge.colors.text else androidx.compose.ui.graphics.Color.Transparent,
            CircleShape))
    }
}

/** The phases as names over thin lines under their weeks; the phase of the selected week is drawn darker. */
@Composable
private fun PhaseStrip(weeks: List<JSONObject>, selected: Int, slot: androidx.compose.ui.unit.Dp,
                       name: (JSONObject) -> String?) {
    // Each run sits over its own weeks: placed by its first week, so a week without a phase leaves a gap instead of
    // shifting every later band.
    data class Run(val kind: String, val start: Int, var count: Int, val week: JSONObject)
    val runs = mutableListOf<Run>()
    for (week in weeks) {
        val kind = week.str("phase") ?: continue
        val id = week.optInt("id")
        val last = runs.lastOrNull()
        if (last != null && last.kind == kind && last.start + last.count == id) last.count += 1
        else runs += Run(kind, id, 1, week)
    }
    Box(Modifier.width(slot * weeks.size).heightIn(min = 22.dp).clearAndSetSemantics {}) {
        for (run in runs) {
            val width = slot * run.count - 6.dp
            val current = selected in run.start until run.start + run.count
            val index = weeks.indexOfFirst { it.optInt("id") == run.start }.coerceAtLeast(0)
            Column(Modifier.offset(x = slot * index + 3.dp).width(width), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(if (width >= 48.dp) name(run.week) ?: " " else " ", maxLines = 1, overflow = TextOverflow.Ellipsis,
                    color = if (current) Forge.colors.text else Forge.colors.textTertiary,
                    style = Forge.type.caption.copy(fontSize = ForgeDisplaySize.caption2, fontWeight = FontWeight.SemiBold))
                Box(Modifier.fillMaxWidth().height(3.dp)
                    .background(if (current) Forge.colors.text else Forge.colors.divider, CircleShape))
            }
        }
    }
}

/** What VoiceOver (TalkBack) reads for a week: its number, phase, planned minutes and its marks. */
@Composable
private fun accessibilityText(week: JSONObject, phase: String?, currentWeek: Int?, eventWeek: Int?): String {
    val id = week.optInt("id")
    val parts = mutableListOf(StudioText.t("Week %lld", id + 1))
    if (phase != null) parts += phase
    parts += StudioText.t("%lld min planned", week.optInt("total"))
    if (week.optBoolean("lighter")) parts += StudioText.t("Lighter week")
    if (id == eventWeek) parts += StudioText.t("Event")
    if (id == currentWeek) parts += StudioText.t("This week")
    return parts.joinToString(", ")
}

/**
 * The week board (ui-brief.md §6, owner 2026-12-10: days as rows). Seven rows from the week's first day, each with its
 * sessions as cards side by side (stacked at large text sizes). Tap opens a session; long-press lifts it and a drop on
 * another day moves it. Days the plan would refuse dim while a session is lifted, and a drop there is refused. [days]
 * are `CoreStudioPlan.boardDays` entries: `day`, `weekday`, `numericDay`, `sessions` [{id, title, session, card}]; a
 * session given as a bare `CoreStudioKit.sessionCard` (and `date` for `numericDay`) draws the same.
 * A session's lambdas receive its entry from [days].
 */
@Composable
fun StudioWeekBoard(days: List<JSONObject>, canMove: (JSONObject, String) -> Boolean = { _, _ -> true },
                    onOpen: (JSONObject) -> Unit = {}, onMove: (JSONObject, String) -> Unit = { _, _ -> },
                    today: String? = null) {
    val haptics = LocalHapticFeedback.current
    val density = LocalDensity.current
    var lifted by remember { mutableStateOf<JSONObject?>(null) }
    var target by remember { mutableStateOf<String?>(null) }
    var finger by remember { mutableStateOf(Offset.Zero) }
    var boardOrigin by remember { mutableStateOf(Offset.Zero) }
    val rows = remember { mutableStateMapOf<String, Rect>() }
    val cards = remember { mutableStateMapOf<String, Offset>() }
    val large = density.fontScale >= 1.3f

    LaunchedEffect(target) { if (target != null) haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove) }

    fun drop() {
        val session = lifted
        val day = target
        lifted = null
        target = null
        if (session == null || day == null) return
        val entry = days.firstOrNull { it.optString("day") == day } ?: return
        val holds = entry.optJSONArray("sessions").objects().any { it.optString("id") == session.optString("id") }
        if (holds || !canMove(session, day)) return
        onMove(session, day)
        haptics.performHapticFeedback(HapticFeedbackType.LongPress)
    }

    // No card around the week: the session tiles carry the colour, the free days stay quiet between them.
    Box(Modifier.fillMaxWidth().onGloballyPositioned { boardOrigin = it.positionInRoot() }) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            days.forEachIndexed { index, entry ->
                val day = entry.optString("day")
                val sessions = entry.optJSONArray("sessions").objects()
                val tomorrow = days.getOrNull(index + 1)?.optJSONArray("sessions").objects().firstOrNull()
                // Only while a lifted session is over the board: a drag cancelled elsewhere leaves no dimmed rows.
                val refused = target != null && (lifted?.let { l ->
                    !canMove(l, day) && sessions.none { it.optString("id") == l.optString("id") }
                } ?: false)
                val highlight = target == day && !refused
                val fill = studioFill()
                val radius = studioCardRadius
                Row(Modifier.fillMaxWidth()
                    .onGloballyPositioned { rows[day] = it.boundsInRoot() }
                    .drawBehind {
                        if (highlight) {
                            val inset = 4.dp.toPx()
                            drawRoundRect(fill, Offset(-inset, -inset), Size(size.width + 2 * inset, size.height + 2 * inset),
                                CornerRadius(radius.toPx()))
                        }
                    }
                    .alpha(if (refused) 0.4f else 1f)
                    .padding(vertical = 6.dp),
                    horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.Top) {
                    DayColumn(entry, isToday = day == today, empty = sessions.isEmpty())
                    if (sessions.isEmpty()) {
                        // A free day says what it is for and what comes next (round-2 plan B.4.5), not only that it is
                        // empty: a quiet line, not an empty box.
                        Row(Modifier.weight(1f).heightIn(min = 40.dp).padding(horizontal = 4.dp),
                            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Icon(studioSymbol("moon.zzz.fill"), null, tint = Forge.colors.rest, modifier = Modifier.size(14.dp))
                            Text(tomorrow?.let { StudioText.t("Recovery. Tomorrow: %@.", it.optString("title")) }
                                ?: StudioText.t("Rest day"),
                                style = Forge.type.subhead, color = Forge.colors.textTertiary)
                        }
                    } else {
                        val cardsOf: @Composable (Modifier) -> Unit = { m ->
                            for (s in sessions) {
                                val id = s.optString("id")
                                Box(m.onGloballyPositioned { cards[id] = it.positionInRoot() }
                                    .alpha(if (lifted?.optString("id") == id) 0.5f else 1f)
                                    .pointerInput(id, days) {
                                        detectDragGesturesAfterLongPress(
                                            onDragStart = { at ->
                                                lifted = s
                                                finger = (cards[id] ?: Offset.Zero) + at
                                                haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                                            },
                                            onDrag = { change, amount ->
                                                change.consume()
                                                finger += amount
                                                target = rows.entries.firstOrNull { it.value.contains(finger) }?.key
                                            },
                                            onDragEnd = { drop() },
                                            onDragCancel = { lifted = null; target = null },
                                        )
                                    }
                                    .clickable { onOpen(s) }) {
                                    StudioSessionCard(s.optJSONObject("card") ?: s)
                                }
                            }
                        }
                        if (large || sessions.size == 1) {
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                cardsOf(Modifier.fillMaxWidth())
                            }
                        } else {
                            Row(Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                cardsOf(Modifier.weight(1f))
                            }
                        }
                    }
                }
            }
        }
        // The lifted session follows the finger as a compact card.
        lifted?.let { s ->
            val at = finger - boardOrigin
            Box(Modifier.offset { IntOffset((at.x - 90.dp.toPx()).roundToInt(), (at.y - 30.dp.toPx()).roundToInt()) }
                .width(180.dp).clearAndSetSemantics {}) {
                StudioSessionCard(s.optJSONObject("card") ?: s, compact = true)
            }
        }
    }
}

/** The day's short name, and today's filled mark or the date in digits. */
@Composable
private fun DayColumn(entry: JSONObject, isToday: Boolean, empty: Boolean) {
    val accent = ForgeTokens.StrandPalette.forgeTrainingAccent.resolve()
    Column(Modifier.width(52.dp).padding(top = if (empty) 0.dp else 12.dp).semantics(mergeDescendants = true) {},
        verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(entry.optString("weekday"), maxLines = 1,
            color = when { isToday -> accent; empty -> Forge.colors.textTertiary; else -> Forge.colors.text },
            style = Forge.type.headline.copy(fontWeight = FontWeight.Bold))
        if (isToday) {
            // Today carries a small filled mark instead of its date: where the week stands, at a glance.
            Text(StudioText.t("Today"), maxLines = 1, color = studioOnAccent(),
                style = Forge.type.caption.copy(fontSize = ForgeDisplaySize.caption2, fontWeight = FontWeight.Bold),
                modifier = Modifier.background(accent, RoundedCornerShape(50)).padding(horizontal = 8.dp, vertical = 2.dp))
        } else {
            Text(entry.str("numericDay") ?: entry.optString("date"), maxLines = 1, color = Forge.colors.textTertiary,
                style = Forge.type.captionNumber.copy(fontWeight = FontWeight.Medium))
        }
    }
}
