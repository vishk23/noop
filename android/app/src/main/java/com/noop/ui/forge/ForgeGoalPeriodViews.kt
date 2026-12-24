package com.noop.ui.forge

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.KeyboardArrowUp
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.noop.R
import com.noop.core.CoreGoals
import com.noop.ui.sportIcon
import java.time.LocalDate
import java.time.format.TextStyle
import java.util.Locale
import kotlin.math.max
import kotlin.math.min

// Parity with the iOS period goal's detail page (`PeriodGoalDetailView`, `GoalSeriesTiles`, `GoalWeekColumns`): the
// stage card with the week's columns, the figures under it, the series as tiles, the folded "What counted" list
// and the plan to the end of the period. Every figure is the core's (`CoreGoals.Period`); nothing is recomputed here
// beyond picking what to draw.

private val tileHeight get() = ForgeMetrics.space8
private val halfSpace get() = ForgeTokens.NoopMetrics.spaceHalf.dp
private const val TILES_PER_ROW = 6
/// The history the tiles show besides the running period, as iOS.
private const val SERIES_TILES = 11
/// A session whose length the core does not hand over is drawn as half an hour, as iOS does for the same case.
private const val DEFAULT_SESSION_MINUTES = 30.0

// MARK: - Series tiles

/** One period of the series: the amount it reached, how it ended and how far it got against its own target. */
internal data class SeriesTile(
    val id: String, val value: String, val outcome: String?, val fraction: Double? = null,
    val isCurrent: Boolean = false, val spoken: String = "",
)

/**
 * The last weeks or months as a grid of tiles, oldest first: reached periods filled in the goal's colour, "almost"
 * and missed ones filled from the bottom as far as they got, paused ones dashed, the running one outlined.
 */
@Composable
internal fun GoalSeriesTiles(
    tiles: List<SeriesTile>, tint: Color, selection: String?, isWeek: Boolean, startLabel: String?,
    onSelect: (String?) -> Unit,
) {
    val colors = Forge.colors
    Column(verticalArrangement = Arrangement.spacedBy(ForgeMetrics.space2)) {
        tiles.chunked(TILES_PER_ROW).forEach { row ->
            Row(horizontalArrangement = Arrangement.spacedBy(ForgeMetrics.space2)) {
                row.forEach { tile ->
                    Box(Modifier.weight(1f)) {
                        SeriesTileFace(tile, tint, selection == tile.id) {
                            if (!tile.isCurrent) onSelect(if (selection == tile.id) null else tile.id)
                        }
                    }
                }
                repeat(TILES_PER_ROW - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
        // The grid's time anchor: where it starts and that the outlined tile is now.
        Row(Modifier.fillMaxWidth().clearAndSetSemantics {}) {
            if (startLabel != null) Text(startLabel, style = Forge.type.caption, color = colors.textTertiary)
            Spacer(Modifier.weight(1f))
            Text(stringResource(if (isWeek) R.string.forge_goals_this_week else R.string.forge_goals_this_month),
                 style = Forge.type.caption, color = colors.textTertiary)
        }
    }
}

@Composable
private fun SeriesTileFace(tile: SeriesTile, tint: Color, selected: Boolean, onClick: () -> Unit) {
    val colors = Forge.colors
    val shape = RoundedCornerShape(ForgeMetrics.space2)
    val achieved = tile.outcome == "achieved"
    val partial = !tile.isCurrent && (tile.outcome == "almost" || tile.outcome == "missed")
    val dashed = !tile.isCurrent && (tile.outcome == "protected" || tile.outcome == "noData")
    val base = when {
        tile.isCurrent -> tint.copy(alpha = 0.1f)
        achieved -> tint
        partial -> colors.textTertiary.copy(alpha = 0.12f)
        else -> Color.Transparent
    }
    val ink = when {
        tile.isCurrent -> tint
        achieved -> colors.onDark
        partial -> colors.text
        else -> colors.textSecondary
    }
    Box(
        Modifier.fillMaxWidth().height(tileHeight).clip(shape).background(base)
            .clickable(role = Role.Button, onClick = onClick)
            .semantics { contentDescription = tile.spoken.ifEmpty { tile.value }; this.selected = selected }
            .drawWithContent {
                drawContent()
                val inset = 0.75.dp.toPx()
                val radius = CornerRadius(ForgeMetrics.space2.toPx())
                fun outline(color: Color, width: Float, dash: Boolean = false) = drawRoundRect(
                    color, topLeft = Offset(inset, inset), size = Size(size.width - 2 * inset, size.height - 2 * inset),
                    cornerRadius = radius,
                    style = Stroke(width.dp.toPx(), pathEffect = if (dash) PathEffect.dashPathEffect(floatArrayOf(3.dp.toPx(), 3.dp.toPx())) else null))
                if (tile.isCurrent) outline(tint, 1.5f) else if (dashed) outline(colors.divider, 1f, dash = true)
                if (selected) outline(colors.text, 2f)
            },
        contentAlignment = Alignment.Center,
    ) {
        if (partial) {
            Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth()
                    .fillMaxHeight((tile.fraction ?: 0.0).coerceIn(0.0, 1.0).toFloat())
                    .background(tint.copy(alpha = 0.4f)))
        }
        Text(tile.value, style = Forge.type.subhead.copy(fontWeight = if (achieved) FontWeight.SemiBold else FontWeight.Normal),
             color = ink, maxLines = 1, overflow = TextOverflow.Clip,
             modifier = Modifier.padding(horizontal = halfSpace))
    }
}

// MARK: - Week columns

internal enum class GoalDayState { Today, TodayMet, Met, Missed, Rest, Future, NoData }

/** One session of a workout day; [kind] is "strength", "cardio" or "other", as the Training Load page colours it. */
internal data class WeekSegment(val id: String, val icon: ImageVector, val minutes: Double, val kind: String = "other")

/** The kinds in a fixed order, as iOS `GoalWeekColumns.Kind.allCases`. */
private val SEGMENT_KINDS = listOf("strength", "cardio", "other")

internal data class WeekColumn(
    val id: String, val state: GoalDayState, val label: String, val segments: List<WeekSegment> = emptyList(),
    val reading: Double? = null, val readingText: String? = null, val spoken: String = "",
)

internal sealed interface WeekScale {
    /** Stacked workouts against the longest training day (at least an hour). */
    data class Minutes(val top: Double) : WeekScale
    /** A day's reading against the goal's threshold line. */
    data class Threshold(val line: Double, val top: Double) : WeekScale
    /** An amount against the busiest day. */
    data class Amount(val top: Double) : WeekScale
}

/** The state of one day of a period, from the core's per-day values (`PeriodGoalSnapshot.dayDots`). */
private fun dayState(goal: CoreGoals.Period, index: Int): GoalDayState {
    val day = goal.periodDays[index]
    val value = goal.dayValues.getOrNull(index)
    val met = (value ?: 0.0) > 0
    return when {
        index == goal.todayIndex -> if (met) GoalDayState.TodayMet else GoalDayState.Today
        index > goal.todayIndex -> if (day in goal.restDays) GoalDayState.Rest else GoalDayState.Future
        value == null -> GoalDayState.NoData
        met -> GoalDayState.Met
        else -> if (day in goal.restDays) GoalDayState.Rest else GoalDayState.Missed
    }
}

/** The week as columns (`PeriodGoalSnapshot.weekColumns`): stacked sessions for a workouts goal, amounts otherwise. */
internal fun buildWeekColumns(context: Context, goal: CoreGoals.Period): Pair<List<WeekColumn>, WeekScale> {
    fun spoken(day: String, state: GoalDayState, content: String?): String {
        if (state == GoalDayState.Future) return ""
        val name = goalParseDay(day)?.dayOfWeek?.getDisplayName(TextStyle.FULL, Locale.getDefault()) ?: return ""
        return "$name: ${content ?: "–"}"
    }
    if (goal.metric == "workouts") {
        val byDay = goal.counted.groupBy { it.day }
        val columns = goal.periodDays.mapIndexed { i, day ->
            val state = dayState(goal, i)
            val sessions = byDay[day].orEmpty().sortedBy { it.startTs ?: 0L }
            WeekColumn(day, state, goalWeekdayInitial(day),
                segments = sessions.map { WeekSegment(it.id, sportIcon(it.title), it.minutes ?: DEFAULT_SESSION_MINUTES, it.kind) },
                spoken = spoken(day, state, if (sessions.isEmpty()) null else goalAmount(context, sessions.size.toDouble(), goal.metric)))
        }
        val longest = columns.maxOfOrNull { c -> c.segments.sumOf { it.minutes } } ?: 0.0
        return columns to WeekScale.Minutes(max(60.0, longest))
    }
    val line = goal.weekLine
    if (goal.aggregation == "hitDays" && line != null && goal.dayReadings.any { it != null }) {
        // A days goal over a threshold: the day's own reading against the dashed line, so a missed day shows how close it came.
        val columns = goal.periodDays.mapIndexed { i, day ->
            val state = dayState(goal, i)
            val reading = goal.dayReadings.getOrNull(i)
            val text = reading?.let { readingText(context, goal.metric, it) }
            WeekColumn(day, state, goalWeekdayInitial(day), reading = reading, readingText = text,
                       spoken = spoken(day, state, text))
        }
        val top = max(goal.dayReadings.filterNotNull().maxOrNull() ?: 0.0, line) * 1.08
        return columns to WeekScale.Threshold(line, top)
    }
    val columns = goal.periodDays.mapIndexed { i, day ->
        val state = dayState(goal, i)
        val value = goal.dayValues.getOrNull(i)
        // A days goal stores 1 or 0 per day; the figure would only repeat "1" in every bar.
        val text = if (goal.aggregation == "hitDays") null else value?.takeIf { it > 0 }?.let { goalNumber(context, it, goal.metric) }
        WeekColumn(day, state, goalWeekdayInitial(day), reading = value, readingText = text,
                   spoken = spoken(day, state, value?.takeIf { it > 0 }?.let { goalAmount(context, it, goal.metric) }))
    }
    val top = goal.dayValues.filterNotNull().maxOrNull() ?: 0.0
    return columns to WeekScale.Amount(max(top, 1.0))
}

/** A reading as it sits in its column (`readingText`): hours with one decimal, steps in their short form. */
private fun readingText(context: Context, metric: String, value: Double): String {
    val locale = Locale.getDefault()
    return when (metric) {
        "sleepNights" -> {
            val number = android.icu.text.NumberFormat.getInstance(locale).apply {
                minimumFractionDigits = 1; maximumFractionDigits = 1
            }
            android.icu.text.MeasureFormat.getInstance(locale, android.icu.text.MeasureFormat.FormatWidth.NARROW, number)
                .format(android.icu.util.Measure(value, android.icu.util.MeasureUnit.HOUR))
        }
        "stepDays" -> android.icu.text.CompactDecimalFormat
            .getInstance(locale, android.icu.text.CompactDecimalFormat.CompactStyle.SHORT)
            .apply { maximumFractionDigits = 1 }.format(value.toLong())
        else -> goalNumber(context, value, metric)
    }
}

/** A week goal's seven days: what really happened on each, today outlined while nothing counted yet, days ahead dashed. */
@Composable
internal fun GoalWeekColumns(columns: List<WeekColumn>, scale: WeekScale, tint: Color, height: Dp = ForgeMetrics.space8 * 4) {
    val colors = Forge.colors
    val sentence = columns.map { it.spoken }.filter { it.isNotEmpty() }.joinToString(", ")
    // One element for the week: the columns are drawn, the sentence is what the screen reader reads.
    Column(Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = sentence },
           verticalArrangement = Arrangement.spacedBy(ForgeMetrics.space1)) {
        val lineColor = colors.textSecondary
        Row(Modifier.fillMaxWidth().height(height)
                // Behind the bars: a day that passed covers the line, one that fell short shows it.
                .drawWithContent {
                    if (scale is WeekScale.Threshold && scale.top > 0) {
                        val y = size.height * (1f - (scale.line / scale.top).toFloat())
                        drawLine(lineColor, Offset(0f, y), Offset(size.width, y), strokeWidth = 1.dp.toPx(),
                                 pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx())))
                    }
                    drawContent()
                },
            horizontalArrangement = Arrangement.spacedBy(ForgeMetrics.space2),
            verticalAlignment = Alignment.Bottom) {
            columns.forEach { column ->
                Box(Modifier.weight(1f).fillMaxHeight(), contentAlignment = Alignment.BottomCenter) {
                    WeekDay(column, scale, tint, height)
                }
            }
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(ForgeMetrics.space2)) {
            columns.forEach { column ->
                val now = column.state == GoalDayState.Today || column.state == GoalDayState.TodayMet
                Text(column.label, style = Forge.type.caption, color = if (now) colors.text else colors.textSecondary,
                     textAlign = TextAlign.Center, modifier = Modifier.weight(1f))
            }
        }
    }
    // A key only when the week holds more than one kind of session.
    val kinds = columns.flatMap { c -> c.segments.map { it.kind } }.toSet().let { present -> SEGMENT_KINDS.filter { it in present } }
    if (kinds.size > 1) {
        Row(Modifier.fillMaxWidth().padding(top = ForgeMetrics.space1),
            horizontalArrangement = Arrangement.spacedBy(ForgeMetrics.space4), verticalAlignment = Alignment.CenterVertically) {
            kinds.forEach { kind ->
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(ForgeMetrics.space1)) {
                    Box(Modifier.size(10.dp).clip(RoundedCornerShape(3.dp)).background(segmentColor(kind, tint)))
                    Text(stringResource(when (kind) {
                        "strength" -> R.string.forge_th_strength
                        "cardio" -> R.string.forge_tl_cardio
                        else -> R.string.forge_report_other
                    }), style = Forge.type.caption, color = colors.textSecondary)
                }
            }
        }
        if (scale is WeekScale.Minutes) {
            Text(stringResource(R.string.forge_goals_height_caption), style = Forge.type.caption, color = colors.textTertiary)
        }
    }
}

/** A session's colour, as on the Training Load page: strength and cardio in their lanes, anything else in the goal's colour. */
@Composable
private fun segmentColor(kind: String, tint: Color): Color = when (kind) {
    "strength" -> TrainingLane.Strength.color
    "cardio" -> TrainingLane.Cardio.color
    else -> tint
}

@Composable
private fun WeekDay(column: WeekColumn, scale: WeekScale, tint: Color, height: Dp) {
    val colors = Forge.colors
    val shape = RoundedCornerShape(ForgeMetrics.space2)
    val stub = ForgeMetrics.space2
    val now = column.state == GoalDayState.Today || column.state == GoalDayState.TodayMet
    @Composable fun empty() {
        when {
            now -> Box(Modifier.fillMaxWidth().height(height * 0.35f).border(1.5.dp, tint, shape))
            column.state == GoalDayState.NoData -> Box(Modifier.fillMaxWidth().height(stub).clip(shape).background(colors.inset))
            else -> Box(Modifier.fillMaxWidth().height(stub).clip(shape).background(colors.textTertiary.copy(alpha = 0.35f)))
        }
    }
    when (column.state) {
        GoalDayState.Future -> Box(Modifier.fillMaxWidth().height(height * 0.35f).border(1.dp, colors.divider, shape))
        GoalDayState.Rest -> Box(Modifier.fillMaxWidth().height(stub).clip(shape).background(colors.inset))
        else -> when (scale) {
            is WeekScale.Minutes -> {
                if (column.segments.isEmpty()) empty()
                else {
                    val gap = halfSpace
                    val minSegment = ForgeMetrics.space6
                    val raw = column.segments.map { max(minSegment.value, height.value * (it.minutes / max(scale.top, 1.0)).toFloat()) }
                    val gaps = gap.value * (column.segments.size - 1)
                    val total = raw.sum() + gaps
                    Column(verticalArrangement = Arrangement.spacedBy(gap)) {
                        column.segments.asReversed().forEach { segment ->
                            val own = max(minSegment.value, height.value * (segment.minutes / max(scale.top, 1.0)).toFloat())
                            val h = if (total > height.value) max(minSegment.value * 0.8f, own * (height.value - gaps) / max(total - gaps, 1f)) else own
                            Box(Modifier.fillMaxWidth().height(h.dp).clip(shape).background(segmentColor(segment.kind, tint)),
                                contentAlignment = Alignment.Center) {
                                Icon(segment.icon, contentDescription = null, tint = colors.onDark, modifier = Modifier.size(ForgeMetrics.space4))
                            }
                        }
                    }
                }
            }
            is WeekScale.Amount, is WeekScale.Threshold -> {
                val reading = column.reading
                val top = if (scale is WeekScale.Threshold) scale.top else (scale as WeekScale.Amount).top
                if (reading != null && reading > 0 && top > 0) {
                    // Full colour once it passed the line, faint below it.
                    val passed = (scale as? WeekScale.Threshold)?.let { reading >= it.line } ?: true
                    val h = max(stub.value, height.value * min(1.0, reading / top).toFloat())
                    Box(Modifier.fillMaxWidth().height(h.dp).clip(shape).background(if (passed) tint else tint.copy(alpha = 0.28f))
                            .then(if (now) Modifier.border(1.5.dp, tint, shape) else Modifier),
                        contentAlignment = Alignment.TopCenter) {
                        column.readingText?.let {
                            Text(it, style = Forge.type.captionNumber.copy(fontWeight = FontWeight.SemiBold),
                                 color = if (passed) colors.onDark else colors.text,
                                 maxLines = 1, overflow = TextOverflow.Clip,
                                 modifier = Modifier.padding(horizontal = halfSpace).padding(top = ForgeMetrics.space2))
                        }
                    }
                } else empty()
            }
        }
    }
}

// MARK: - Detail cards

/** The goal's colour on its own page: workouts take Training's accent, as iOS, every other measure its identity. */
@Composable
private fun goalTint(metric: String): Color =
    if (metric == "workouts") ForgeTokens.StrandPalette.forgeTrainingAccent.resolve() else goalMetricColor(metric)

@Composable
private fun GoalStatePill(text: String, tone: Color) {
    Text(text, style = Forge.type.caption.copy(fontWeight = FontWeight.SemiBold), color = tone,
         modifier = Modifier.background(tone.copy(alpha = 0.14f), CircleShape)
             .padding(horizontal = ForgeMetrics.space3, vertical = ForgeMetrics.space1))
}

/** The head of the page (`forgeStage`): name, the count against the target, what is left, the state and the week. */
@Composable
internal fun PeriodStageCard(goal: CoreGoals.Period) {
    val colors = Forge.colors
    val context = LocalContext.current
    val tint = goalTint(goal.metric)
    val average = goal.aggregation == "average"
    ForgeCard(Modifier.fillMaxWidth(), radius = ForgeMetrics.groupedRadius, contentPadding = ForgeMetrics.space4) {
        Row(verticalAlignment = Alignment.Top) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(halfSpace)) {
                Text(goalTitle(goal), style = Forge.type.footnote.copy(fontWeight = FontWeight.SemiBold), color = colors.textSecondary)
                Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(ForgeMetrics.space1)) {
                    Text(goalNumber(context, goal.current, goal.metric), style = Forge.type.heroNumber, color = colors.text)
                    Text(if (average) goalUnit(context, goal.metric)
                         else stringResource(R.string.forge_goals_of, goalAmount(context, goal.periodTarget, goal.metric)),
                         style = Forge.type.subhead, color = colors.textSecondary, modifier = Modifier.padding(bottom = ForgeMetrics.space1))
                }
                Text(goalRemainingLine(goal), style = Forge.type.footnote, color = colors.textSecondary)
            }
            Spacer(Modifier.width(ForgeMetrics.space2))
            GoalStatePill(stateWord(goal.state), stateColor(goal.state))
        }
        Spacer(Modifier.height(ForgeMetrics.space4))
        if (goal.period == "week" && (goal.aggregation == "count" || goal.aggregation == "hitDays")) {
            val (columns, scale) = remember(goal) { buildWeekColumns(context, goal) }
            GoalWeekColumns(columns, scale, tint)
        } else if (!average) {
            // The bar alone: "by today" has its own figure below.
            GoalProgressBar(goal.fraction.coerceIn(0.0, 1.0), tint)
        }
    }
}

private class Figure(val value: String, val unit: String, val label: String)

/** The figures under the head, side by side in one card; the count and target already stand in the head. */
@Composable
internal fun PeriodFiguresCard(goal: CoreGoals.Period) {
    val context = LocalContext.current
    val colors = Forge.colors
    val figures = mutableListOf<Figure>()
    val pace = goal.paceFraction
    if (pace != null && pace < 0.999 && goal.state != "achieved" && goal.current < goal.periodTarget) {
        val value = pace * goal.periodTarget
        figures += Figure(goalNumber(context, value, goal.metric), goalUnit(context, goal.metric),
                          stringResource(R.string.forge_goals_t_target_by_today))
    } else if (goal.aggregation == "average") {
        figures += Figure(goalNumber(context, goal.periodTarget, goal.metric), goalUnit(context, goal.metric),
                          stringResource(R.string.forge_goals_target))
    }
    // A projection only says something while days are left to change it.
    val projected = goal.projected
    if (projected != null && goal.daysLeft > 1 && goal.aggregation != "average" &&
        goal.state !in setOf("achieved", "outOfReach", "protected", "noData")) {
        figures += Figure("≈ " + goalNumber(context, projected, goal.metric), goalUnit(context, goal.metric),
                          stringResource(R.string.forge_goals_projected))
    }
    val best = goal.history.maxOfOrNull { it.value }
    val needed = goal.requiredPerDay
    if (best != null && goal.aggregation != "average" && best > goal.current) {
        val periods = goal.history.size + 1
        figures += Figure(goalNumber(context, best, goal.metric), goalUnit(context, goal.metric),
                          pluralStringResource(if (goal.period == "week") R.plurals.forge_goals_best_of_weeks else R.plurals.forge_goals_best_of_months,
                                               periods, periods))
    } else if (needed != null) {
        figures += Figure(goalNumber(context, needed, goal.metric), goalUnit(context, goal.metric),
                          stringResource(R.string.forge_goals_t_needed))
    }
    if (figures.isEmpty()) return
    ForgeCard(Modifier.fillMaxWidth(), radius = ForgeMetrics.groupedRadius, contentPadding = ForgeMetrics.space4) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(ForgeMetrics.space3)) {
            figures.forEachIndexed { i, figure ->
                if (i > 0) Box(Modifier.width(ForgeMetrics.hairline).height(ForgeMetrics.space8 + ForgeMetrics.space2).background(colors.divider))
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(halfSpace)) {
                    Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(halfSpace)) {
                        Text(figure.value, style = Forge.type.title2.copy(fontWeight = FontWeight.Light), color = colors.text, maxLines = 1)
                        Text(figure.unit, style = Forge.type.caption, color = colors.textSecondary, maxLines = 1)
                    }
                    Text(figure.label, style = Forge.type.caption, color = colors.textSecondary, maxLines = 2)
                }
            }
        }
    }
}

/** The days a past period covers, as day keys: a week from its first day, a month by its calendar. */
private fun entryDays(goal: CoreGoals.Period, periodStart: String): List<String> {
    val first = goalParseDay(periodStart) ?: return listOf(periodStart)
    val count = if (goal.period == "week") 7 else first.lengthOfMonth() - first.dayOfMonth + 1
    return (0 until count).map { first.plusDays(it.toLong()).toString() }
}

/** The number inside its line, drawn large: "3 weeks in a row" with the 3 as the figure. */
@Composable
private fun EmphasizedLine(number: String, line: String) {
    val colors = Forge.colors
    val big = Forge.type.heroNumber.toSpanStyle()
    val i = line.indexOf(number)
    val text = buildAnnotatedString {
        if (i < 0) append(line) else {
            append(line.substring(0, i))
            withStyle(big.merge(SpanStyle(color = colors.text))) { append(number) }
            append(line.substring(i + number.length))
        }
    }
    Text(text, style = Forge.type.subhead, color = colors.text)
}

/** The series (`historyCard`): the running series or tally as one large number, the rule behind the info symbol, the tiles. */
@Composable
internal fun PeriodHistoryCard(goal: CoreGoals.Period) {
    if (goal.history.isEmpty()) return
    val colors = Forge.colors
    val context = LocalContext.current
    val tint = goalTint(goal.metric)
    val week = goal.period == "week"
    var selected by rememberSaveable(goal.id) { mutableStateOf<String?>(null) }
    var showRule by rememberSaveable(goal.id) { mutableStateOf(false) }
    val shown = goal.history.takeLast(SERIES_TILES)
    val judged = shown.filter { it.outcome != "protected" && it.outcome != "noData" }
    val streak = goalStreakLine(goal)
    ForgeCard(Modifier.fillMaxWidth(), radius = ForgeMetrics.groupedRadius, contentPadding = ForgeMetrics.space4) {
        Row(verticalAlignment = Alignment.Top) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(halfSpace)) {
                if (goal.currentStreak > 0 && streak != null) {
                    EmphasizedLine(goal.currentStreak.toString(), streak)
                } else if (judged.size >= 2) {
                    // No running series: how often the goal was met reads better than a row of grey tiles.
                    val reached = judged.count { it.outcome == "achieved" }
                    val line = pluralStringResource(if (week) R.plurals.forge_goals_tally_weeks else R.plurals.forge_goals_tally_months,
                                                    judged.size, reached, judged.size)
                    EmphasizedLine(reached.toString(), line)
                    if (goal.bestStreak > 1 && streak != null) Text(streak, style = Forge.type.footnote, color = colors.textSecondary)
                } else {
                    Text(stringResource(if (week) R.string.forge_goals_last_weeks else R.string.forge_goals_last_months),
                         style = Forge.type.overline, color = colors.textSecondary)
                    if (goal.bestStreak > 1 && streak != null) Text(streak, style = Forge.type.footnote, color = colors.textSecondary)
                }
            }
            IconButton(onClick = { showRule = !showRule }, modifier = Modifier.size(ForgeMetrics.minHitTarget)) {
                Icon(if (showRule) Icons.Filled.Info else Icons.Outlined.Info,
                     contentDescription = stringResource(R.string.forge_goals_series_info), tint = colors.textTertiary)
            }
        }
        Spacer(Modifier.height(ForgeMetrics.space2))
        val tiles = shown.map { entry ->
            val days = entryDays(goal, entry.periodStart)
            SeriesTile(entry.periodStart, goalNumber(context, entry.value, goal.metric), entry.outcome,
                       fraction = if (entry.target > 0) entry.value / entry.target else 0.0,
                       spoken = stringResource(R.string.forge_goals_sel_detail, goalRange(days),
                                               goalAmount(context, entry.value, goal.metric),
                                               goalAmount(context, entry.target, goal.metric), goalOutcomeWord(entry.outcome)))
        } + SeriesTile(goal.periodStart, goalNumber(context, goal.current, goal.metric), null, isCurrent = true,
                       spoken = stringResource(if (week) R.string.forge_goals_this_week else R.string.forge_goals_this_month) +
                           ": " + goalProgressText(goal))
        GoalSeriesTiles(tiles, tint, selected, week, startLabel = shown.firstOrNull()?.let { goalDayLabel(it.periodStart) }) { selected = it }
        val entry = selected?.let { id -> shown.firstOrNull { it.periodStart == id } }
        if (entry != null) {
            Spacer(Modifier.height(ForgeMetrics.space2))
            Text(stringResource(R.string.forge_goals_sel_detail, goalRange(entryDays(goal, entry.periodStart)),
                                goalAmount(context, entry.value, goal.metric), goalAmount(context, entry.target, goal.metric),
                                goalOutcomeWord(entry.outcome)),
                 style = Forge.type.footnote, color = colors.text)
        } else if (showRule) {
            Spacer(Modifier.height(ForgeMetrics.space2))
            Text(stringResource(R.string.forge_goals_series_rule), style = Forge.type.caption, color = colors.textTertiary)
        }
    }
}

/** "What counted", folded: the count above already says how many; the list is for checking. */
@Composable
internal fun PeriodCountedCard(goal: CoreGoals.Period) {
    val colors = Forge.colors
    val context = LocalContext.current
    var open by rememberSaveable(goal.id) { mutableStateOf(false) }
    var showNot by rememberSaveable(goal.id) { mutableStateOf(false) }
    ForgeCard(Modifier.fillMaxWidth(), radius = ForgeMetrics.groupedRadius, contentPadding = ForgeMetrics.space4) {
        Row(Modifier.fillMaxWidth().clickable(role = Role.Button) { open = !open }, verticalAlignment = Alignment.CenterVertically) {
            Text(stringResource(R.string.forge_goals_counted), style = Forge.type.overline, color = colors.textSecondary,
                 modifier = Modifier.weight(1f))
            Text(goal.counted.size.toString(), style = Forge.type.bodyNumber, color = colors.textSecondary)
            Spacer(Modifier.width(ForgeMetrics.space1))
            Icon(if (open) Icons.Rounded.KeyboardArrowUp else Icons.Rounded.KeyboardArrowDown, contentDescription = null,
                 tint = colors.textTertiary, modifier = Modifier.size(ForgeMetrics.space4))
        }
        if (!open) return@ForgeCard
        Spacer(Modifier.height(ForgeMetrics.space2))
        if (goal.counted.isEmpty()) {
            Text(stringResource(if (goal.period == "week") R.string.forge_goals_nothing_week else R.string.forge_goals_nothing_month),
                 style = Forge.type.footnote, color = colors.textSecondary)
        }
        goal.counted.forEachIndexed { i, item ->
            Row(Modifier.fillMaxWidth().padding(vertical = ForgeMetrics.space1)) {
                Text(goalDayLabel(item.day) + " · " + item.title, style = Forge.type.footnote, color = colors.text,
                     modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(goalNumber(context, item.value, goal.metric), style = Forge.type.footnote, color = colors.textSecondary)
            }
            if (i < goal.counted.lastIndex) RowDivider()
        }
        if (goal.notCounted.isNotEmpty()) {
            RowDivider()
            Row(Modifier.fillMaxWidth().clickable(role = Role.Button) { showNot = !showNot }.padding(vertical = ForgeMetrics.space1),
                verticalAlignment = Alignment.CenterVertically) {
                Text(stringResource(R.string.forge_goals_not_counted, goal.notCounted.size), style = Forge.type.footnote,
                     color = colors.textSecondary, modifier = Modifier.weight(1f))
                Icon(if (showNot) Icons.Rounded.KeyboardArrowUp else Icons.Rounded.KeyboardArrowDown, contentDescription = null,
                     tint = colors.textTertiary, modifier = Modifier.size(ForgeMetrics.space4))
            }
            if (showNot) goal.notCounted.forEach { item ->
                Column(Modifier.fillMaxWidth().padding(vertical = ForgeMetrics.space1)) {
                    Text(goalDayLabel(item.day) + " · " + item.title, style = Forge.type.footnote, color = colors.text,
                         maxLines = 1, overflow = TextOverflow.Ellipsis)
                    item.reason?.let { Text(it, style = Forge.type.caption, color = colors.textTertiary) }
                }
            }
        }
    }
}

private fun dayNames(days: List<String>): String {
    val names = days.mapNotNull { goalParseDay(it)?.dayOfWeek?.getDisplayName(TextStyle.FULL, Locale.getDefault()) }
    return android.icu.text.ListFormatter.getInstance(Locale.getDefault()).format(names)
}

/** The plan to the end of the period: the days that still count and the rest days. Nothing once it is decided. */
@Composable
internal fun PeriodPlanCard(goal: CoreGoals.Period) {
    if ((goal.suggestedDays.isEmpty() && goal.restDays.isEmpty()) || goal.state == "achieved" || goal.state == "outOfReach") return
    val colors = Forge.colors
    val context = LocalContext.current
    // Planned days that can still add to the goal: from today, or from tomorrow once today is final.
    val first = max(0, goal.todayIndex) + if (goal.todayClosed) 1 else 0
    val openPlanned = goal.periodDays.indices.count { it >= first && goal.periodDays[it] !in goal.restDays }
    val restLeft = goal.restDays.filter { it >= (goal.periodDays.getOrNull(first) ?: "") }.sorted()
    ForgeCard(Modifier.fillMaxWidth(), radius = ForgeMetrics.groupedRadius, contentPadding = ForgeMetrics.space4) {
        Column(verticalArrangement = Arrangement.spacedBy(ForgeMetrics.space2)) {
            val word = stringResource(if (goal.period == "week") R.string.forge_goals_word_week else R.string.forge_goals_word_month)
            Text(stringResource(R.string.forge_goals_plan_title, word), style = Forge.type.overline, color = colors.textSecondary)
            if (goal.suggestedDays.isNotEmpty()) {
                // When the suggestion is every day that is left, "suggested" would be a pretence.
                Text(stringResource(if (goal.suggestedDays.size >= openPlanned) R.string.forge_goals_plan_every_day else R.string.forge_goals_plan_suggested,
                                    dayNames(goal.suggestedDays)), style = Forge.type.footnote, color = colors.text)
            }
            if (restLeft.isNotEmpty()) {
                Text(stringResource(R.string.forge_goals_plan_rest, dayNames(restLeft)), style = Forge.type.footnote, color = colors.textSecondary)
            }
            // For a days goal every planned day needs exactly one day: the line would say nothing.
            val needed = goal.requiredPerDay
            if ((goal.state == "close" || goal.state == "behind") && goal.aggregation != "hitDays" && needed != null) {
                Text(stringResource(R.string.forge_goals_plan_per_day, goalAmount(context, needed, goal.metric)),
                     style = Forge.type.footnote, color = colors.textSecondary)
            }
        }
    }
}

/** The plan's next step (`rampCard`): the long-term plan suggests a new target for this week, the wearer takes it or stays. */
@Composable
internal fun PeriodRampCard(goal: CoreGoals.Period, onTake: (Double) -> Unit, onStay: () -> Unit) {
    val suggested = goal.rampSuggestion ?: return
    val colors = Forge.colors
    val context = LocalContext.current
    ForgeCard(Modifier.fillMaxWidth(), radius = ForgeMetrics.groupedRadius, contentPadding = ForgeMetrics.space4) {
        Column(verticalArrangement = Arrangement.spacedBy(ForgeMetrics.space2)) {
            Text(stringResource(R.string.forge_goals_next_step), style = Forge.type.overline, color = colors.textSecondary)
            Text(stringResource(R.string.forge_goals_ramp_line, goalAmount(context, suggested, goal.metric),
                                goalAmount(context, goal.target, goal.metric)),
                 style = Forge.type.footnote, color = colors.text)
            Row(horizontalArrangement = Arrangement.spacedBy(ForgeMetrics.space4)) {
                Text(stringResource(R.string.forge_goals_ramp_take, goalNumber(context, suggested, goal.metric)),
                     style = Forge.type.footnote.copy(fontWeight = FontWeight.SemiBold), color = colors.accent,
                     modifier = Modifier.clickable(role = Role.Button) { onTake(suggested) }.padding(vertical = ForgeMetrics.space2))
                Text(stringResource(R.string.forge_goals_ramp_stay, goalNumber(context, goal.target, goal.metric)),
                     style = Forge.type.footnote.copy(fontWeight = FontWeight.SemiBold), color = colors.accent,
                     modifier = Modifier.clickable(role = Role.Button, onClick = onStay).padding(vertical = ForgeMetrics.space2))
            }
        }
    }
}
