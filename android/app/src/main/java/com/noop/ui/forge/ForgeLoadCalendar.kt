package com.noop.ui.forge

import android.icu.text.DateIntervalFormat
import android.icu.util.DateInterval
import android.icu.util.TimeZone
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ChevronLeft
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import com.noop.R
import com.noop.core.CoreTrainingWeekReader
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.time.format.TextStyle
import java.util.Locale

/** Selectable calendar, using the core's existing week, sessions and normalized lane heights. */
@Composable
internal fun ForgeLoadCalendar(revision: Int) {
    val context = LocalContext.current
    var offset by remember { mutableIntStateOf(0) }
    var selectedDay by remember { mutableStateOf<String?>(null) }
    var loading by remember { mutableStateOf(true) }
    val week by produceState<CoreTrainingWeekReader.Week?>(null, offset, revision) {
        loading = true
        value = withContext(Dispatchers.IO) { CoreTrainingWeekReader.read(context, offset) }
        val days = value?.days.orEmpty()
        if (days.none { it.day == selectedDay }) {
            selectedDay = days.firstOrNull { it.isToday }?.day
                ?: days.lastOrNull { it.done.isNotEmpty() }?.day ?: days.firstOrNull()?.day
        }
        loading = false
    }
    val colors = Forge.colors
    val strength = ForgeTokens.StrandPalette.forgeTrainingAccent.resolve()
    val cardio = ForgeTokens.StrandPalette.metricCyan.resolve()
    val laneHeight = ForgeMetrics.space8 + ForgeMetrics.space6
    val dateHeight = ForgeMetrics.space8
    ForgeCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(ForgeMetrics.space3)) {
            val w = week
            Row(verticalAlignment = Alignment.CenterVertically) {
                val current = w?.days?.any { it.isToday } ?: true
                val interval = w?.let { loadedWeek ->
                    val first = loadedWeek.days.firstOrNull()
                    val last = loadedWeek.days.lastOrNull()
                    if (first != null && last != null) calendarInterval(first.day, last.day) else null
                }
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(ForgeMetrics.space1)) {
                    val title = if (current) w?.texts?.title else interval ?: w?.texts?.title
                    Text(title ?: stringResource(R.string.forge_tl_this_week), style = Forge.type.headline, color = colors.text)
                    if (current && interval != null) {
                        Text(interval, style = Forge.type.footnote, color = colors.textSecondary)
                    }
                }
                IconButton(onClick = { loading = true; selectedDay = null; offset-- }) {
                    Icon(Icons.Rounded.ChevronLeft, contentDescription = w?.texts?.previous, tint = colors.textSecondary)
                }
                IconButton(enabled = offset < 1, onClick = { loading = true; selectedDay = null; offset++ }) {
                    Icon(Icons.Rounded.ChevronRight, contentDescription = w?.texts?.next,
                         tint = if (offset < 1) colors.textSecondary else colors.textTertiary)
                }
            }
            if (loading) {
                Box(Modifier.fillMaxWidth().height(laneHeight * 2), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator(color = colors.textSecondary)
                }
            } else if (w == null) {
                Text(stringResource(R.string.forge_load_unavailable), style = Forge.type.body, color = colors.textSecondary)
            } else {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(ForgeMetrics.space1)) {
                    Column(Modifier.width(ForgeMetrics.space8 * 2).padding(vertical = ForgeMetrics.space1), verticalArrangement = Arrangement.spacedBy(ForgeMetrics.space2)) {
                        Spacer(Modifier.height(dateHeight))
                        Box(Modifier.height(laneHeight), contentAlignment = Alignment.CenterStart) {
                            Text(w.texts.strength, style = Forge.type.footnote, color = colors.text)
                        }
                        Box(Modifier.height(laneHeight), contentAlignment = Alignment.CenterStart) {
                            Text(w.texts.cardio, style = Forge.type.footnote, color = colors.text)
                        }
                    }
                    w.days.zip(w.drawn).forEach { (day, drawn) ->
                        val isSelected = selectedDay == day.day
                        val date = LocalDate.parse(day.day)
                        val shape = RoundedCornerShape(ForgeMetrics.space2)
                        Column(Modifier.weight(1f)
                            .background(if (isSelected) colors.text.copy(alpha = 0.08f) else Color.Transparent, shape)
                            .clickable(role = Role.Button) { selectedDay = day.day }
                            .semantics { selected = isSelected; contentDescription = day.day + ". " + drawn.spoken }
                            .padding(vertical = ForgeMetrics.space1),
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(ForgeMetrics.space2)) {
                            Column(Modifier.height(dateHeight), horizontalAlignment = Alignment.CenterHorizontally,
                                   verticalArrangement = Arrangement.Center) {
                                Text(date.dayOfWeek.getDisplayName(TextStyle.SHORT, Locale.getDefault()).take(2),
                                     style = Forge.type.caption, color = colors.textSecondary)
                                Text(date.dayOfMonth.toString(), style = Forge.type.caption.copy(
                                    fontWeight = if (day.isToday || isSelected) FontWeight.SemiBold else FontWeight.Normal,
                                    fontFeatureSettings = "tnum"), color = colors.text)
                            }
                            CalendarBar(laneHeight, drawn.strength, !day.isFuture && day.strength == null, if (w.strengthUsual) w.usualLine else null, strength)
                            CalendarBar(laneHeight, drawn.cardio, !day.isFuture && day.cardio == null, if (w.cardioUsual) w.usualLine else null, cardio)
                        }
                    }
                }
                if (w.usualLine != null) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(ForgeMetrics.space2)) {
                        val ink = colors.textSecondary
                        val dash = ForgeMetrics.space1
                        val stroke = ForgeMetrics.hairline
                        Canvas(Modifier.width(ForgeMetrics.space5).height(ForgeMetrics.space2)) {
                            drawLine(ink.copy(alpha = 0.5f),
                                     Offset(0f, size.height / 2), Offset(size.width, size.height / 2), stroke.toPx(),
                                     pathEffect = PathEffect.dashPathEffect(floatArrayOf(dash.toPx(), dash.toPx())))
                        }
                        Text(w.texts.usual, style = Forge.type.footnote, color = colors.textSecondary)
                    }
                }
                w.days.firstOrNull { it.day == selectedDay }?.let { day ->
                    Box(Modifier.fillMaxWidth().height(ForgeMetrics.hairline).background(colors.divider))
                    val locale = Locale.getDefault()
                    val pattern = android.text.format.DateFormat.getBestDateTimePattern(locale, "EEEEdMMMM")
                    val date = LocalDate.parse(day.day).format(DateTimeFormatter.ofPattern(pattern, locale))
                    Text(date,
                         style = Forge.type.headline, color = colors.text)
                    if (day.done.isEmpty()) {
                        Text(stringResource(if (day.isFuture) R.string.forge_load_no_recorded else R.string.forge_load_empty_day),
                             style = Forge.type.subhead, color = colors.textSecondary)
                    }
                    day.done.forEach { session ->
                        Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(ForgeMetrics.space3)) {
                            Box(Modifier.width(ForgeMetrics.space1).fillMaxHeight().background(
                                if (session.lane == "strength") strength else cardio, RoundedCornerShape(ForgeMetrics.space1)))
                            Column(verticalArrangement = Arrangement.spacedBy(ForgeMetrics.space1)) {
                                Text(session.sport, style = Forge.type.subhead, color = colors.text)
                                val time = Instant.ofEpochSecond(session.startTs).atZone(ZoneId.systemDefault())
                                    .format(DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT))
                                val duration = stringResource(R.string.forge_load_minutes, session.minutes)
                                val amount = session.load?.let { String.format(locale, if (session.lane == "strength") "%.1f" else "%.0f", it) }
                                val load = if (amount == null) stringResource(R.string.forge_load_unmeasured)
                                    else stringResource(if (session.lane == "strength") R.string.forge_tl_weighted_sets else R.string.forge_load_cardio_amount, amount)
                                Text(listOf(time, duration, load).joinToString(" · "),
                                     style = Forge.type.footnote.copy(fontFeatureSettings = "tnum"), color = colors.textSecondary)
                            }
                        }
                    }
                    if (day.isFuture || day.done.isEmpty()) day.plannedTitle?.let {
                        Text(stringResource(R.string.forge_roadmap_status_planned) + " · " + it,
                             style = Forge.type.subhead, color = colors.textSecondary)
                    }
                }
                if (w.learning.isNotEmpty()) LoadDisclosure(stringResource(R.string.forge_load_comparison_history)) {
                    w.learning.forEach { Text(it, style = Forge.type.footnote, color = colors.textSecondary) }
                }
            }
        }
    }
}

private fun calendarInterval(firstDay: String, lastDay: String): String {
    val first = LocalDate.parse(firstDay)
    val last = LocalDate.parse(lastDay)
    val skeleton = if (first.year == last.year) "MMMd" else "yMMMd"
    val formatter = DateIntervalFormat.getInstance(skeleton, Locale.getDefault())
    formatter.timeZone = TimeZone.getTimeZone("UTC")
    return formatter.format(
        DateInterval(first.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli(),
                     last.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli()),
        StringBuffer(), java.text.FieldPosition(0),
    ).toString()
}

@Composable
private fun CalendarBar(height: androidx.compose.ui.unit.Dp, share: Double?, unknown: Boolean, usual: Double?, tint: Color) {
    val colors = Forge.colors
    val inset = ForgeMetrics.space3
    val small = ForgeMetrics.space1
    val hairline = ForgeMetrics.hairline
    Box(Modifier.fillMaxWidth().height(height), contentAlignment = Alignment.BottomCenter) {
        Canvas(Modifier.fillMaxSize()) {
            val baseline = size.height - hairline.toPx() / 2
            drawLine(colors.divider, Offset(0f, baseline), Offset(size.width, baseline), hairline.toPx())
            usual?.let {
                val y = size.height * (1 - it.toFloat())
                drawLine(colors.textSecondary.copy(alpha = 0.5f), Offset(0f, y), Offset(size.width, y), hairline.toPx(),
                         pathEffect = PathEffect.dashPathEffect(floatArrayOf(small.toPx(), small.toPx())))
            }
            share?.let {
                val h = maxOf(small.toPx(), size.height * it.coerceIn(0.0, 1.0).toFloat())
                val width = maxOf(small.toPx(), size.width - inset.toPx())
                drawRoundRect(tint, Offset((size.width - width) / 2, size.height - h), androidx.compose.ui.geometry.Size(width, h),
                              androidx.compose.ui.geometry.CornerRadius(small.toPx()))
            }
        }
        if (share == null && unknown) Text("—", style = Forge.type.caption, color = colors.textSecondary)
    }
}
