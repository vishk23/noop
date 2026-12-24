package com.noop.ui

import android.content.Context
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.noop.R
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/**
 * The guided-workout plan on Android (Training Load plan §9.3 Paket 3), as iOS's `WorkoutGuidancePreferences` and
 * `WorkoutPhaseEditorRow`: a list of phases (warm-up, work, recovery, cool-down), each by time or distance, with an
 * optional heart-rate zone and pace range. Only the editing lives here; running the plan, deciding when a phase
 * ends and every word spoken come from the core (`workout.guide`), the same `WorkoutGuidance` the iPhone runs.
 */
data class GuidedPhase(
    val id: String = UUID.randomUUID().toString().uppercase(),
    val kind: String = "work",
    val seconds: Double? = 60.0,
    val meters: Double? = null,
    val targetZone: Int? = null,
    /** Middle of the pace range in seconds per kilometre; the range reaches 10 seconds either way, as on iOS. */
    val paceMiddle: Double? = null,
    /** A phase that ends when the pulse falls to this, with `seconds` as its longest time (interval templates). */
    val untilBpm: Int? = null,
) {
    fun json(): JSONObject = JSONObject().put("id", id).put("kind", kind).apply {
        untilBpm?.let { put("untilBpm", it) }
        seconds?.let { put("seconds", it) }
        meters?.let { put("meters", it) }
        targetZone?.let { put("targetZone", it) }
        paceMiddle?.let { put("targetPace", JSONObject().put("fastSecPerKm", it - 10).put("slowSecPerKm", it + 10)) }
    }

    companion object {
        val kinds = listOf("warmup", "work", "recovery", "cooldown")
        fun from(o: JSONObject) = GuidedPhase(
            o.optString("id", UUID.randomUUID().toString().uppercase()), o.optString("kind", "work"),
            if (o.has("seconds")) o.optDouble("seconds") else null, if (o.has("meters")) o.optDouble("meters") else null,
            if (o.has("targetZone")) o.optInt("targetZone") else null,
            o.optJSONObject("targetPace")?.let { (it.optDouble("fastSecPerKm") + it.optDouble("slowSecPerKm")) / 2 },
            if (o.has("untilBpm") && !o.isNull("untilBpm")) o.optInt("untilBpm") else null)
    }
}

object GuidedPlanPrefs {
    const val ENABLED = "workout.guidance.enabled"
    const val PHASES = "workout.guidance.phases"
    /** The pacer: a goal time for a distance, the same keys as iOS's `WorkoutGuidancePreferences`. */
    const val PACER = "workout.pacer.enabled"
    const val PACER_METERS = "workout.pacer.meters"
    const val PACER_SECONDS = "workout.pacer.seconds"

    fun pacerOn(c: Context) = NoopPrefs.of(c).getBoolean(PACER, false)
    fun pacerMeters(c: Context) = NoopPrefs.of(c).getFloat(PACER_METERS, 5000f).toDouble()
    fun pacerSeconds(c: Context) = NoopPrefs.of(c).getFloat(PACER_SECONDS, 1800f).toDouble()
    fun setPacer(c: Context, on: Boolean? = null, meters: Double? = null, seconds: Double? = null) =
        NoopPrefs.of(c).edit().apply {
            on?.let { putBoolean(PACER, it) }; meters?.let { putFloat(PACER_METERS, it.toFloat()) }
            seconds?.let { putFloat(PACER_SECONDS, it.toFloat()) }
        }.apply()
    /** The pacer for a workout that records GPS, as (meters, seconds); null when off or without GPS. */
    fun pacer(c: Context, gpsEnabled: Boolean): Pair<Double, Double>? =
        if (gpsEnabled && pacerOn(c)) pacerMeters(c) to pacerSeconds(c) else null

    fun enabled(c: Context) = NoopPrefs.of(c).getBoolean(ENABLED, false)
    fun setEnabled(c: Context, on: Boolean) = NoopPrefs.of(c).edit().putBoolean(ENABLED, on).apply()

    fun phases(c: Context): List<GuidedPhase> = runCatching {
        val a = JSONArray(NoopPrefs.of(c).getString(PHASES, "[]"))
        (0 until a.length()).map { GuidedPhase.from(a.getJSONObject(it)) }
    }.getOrDefault(emptyList())

    fun save(c: Context, phases: List<GuidedPhase>) =
        NoopPrefs.of(c).edit().putString(PHASES, JSONArray(phases.map { it.json() }).toString()).apply()

    /** The interval template picked in the start sheet (iOS `selectedTemplateKey`); its phases are `PHASES`. */
    const val SELECTED = "workout.intervals.selected"
    fun selected(c: Context): String? = NoopPrefs.of(c).getString(SELECTED, null)

    /** Picks a template: its phases (the core's JSON array) become the next workout's plan. */
    fun pick(c: Context, id: String, phasesJson: String) {
        val a = runCatching { JSONArray(phasesJson) }.getOrNull() ?: return
        save(c, (0 until a.length()).map { GuidedPhase.from(a.getJSONObject(it)) })
        NoopPrefs.of(c).edit().putString(SELECTED, id).putBoolean(ENABLED, true).apply()
    }

    /** The plan to start a workout with: the saved phases as the core reads them, or null when off, empty, or
     *  needing GPS the workout does not record. */
    fun startJson(c: Context, gpsEnabled: Boolean): String? {
        if (!enabled(c)) return null
        val list = phases(c)
        if (list.isEmpty() || (!gpsEnabled && list.any { it.meters != null })) return null
        return JSONArray(list.map { it.json() }).toString()
    }
}

/** The pacer, as iOS's `WorkoutPacerView`: a goal time for a distance while a workout without intervals runs.
 *  Interval plans are picked in the start sheet since 2026-12-13 (`IntervalStartPicker`). */
@Composable
fun GuidedPlanDialog(gpsEnabled: Boolean, onDismiss: () -> Unit) {
    val c = LocalContext.current
    fun clock(s: Double) = "%d:%02d".format(s.toInt() / 60, s.toInt() % 60)
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.gp_pacer)) },
        text = {
            Column(Modifier.heightIn(max = 560.dp).verticalScroll(rememberScrollState()),
                   verticalArrangement = Arrangement.spacedBy(8.dp)) {
                var pacer by remember { mutableStateOf(GuidedPlanPrefs.pacerOn(c)) }
                var pm by remember { mutableStateOf(GuidedPlanPrefs.pacerMeters(c)) }
                var ps by remember { mutableStateOf(GuidedPlanPrefs.pacerSeconds(c)) }
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(R.string.gp_pacer), style = NoopType.body, color = Palette.textPrimary, modifier = Modifier.weight(1f))
                    Switch(checked = pacer, enabled = gpsEnabled, onCheckedChange = { pacer = it; GuidedPlanPrefs.setPacer(c, on = it) })
                }
                Text(stringResource(R.string.gp_pacer_note), style = NoopType.caption, color = Palette.textSecondary)
                if (pacer) {
                    StepLine(UnitFormatter.distanceFromMeters(pm, UnitPrefs.distanceSystem(c)),
                             { pm = (pm - 1000).coerceIn(1000.0, 100_000.0); GuidedPlanPrefs.setPacer(c, meters = pm) },
                             { pm = (pm + 1000).coerceIn(1000.0, 100_000.0); GuidedPlanPrefs.setPacer(c, meters = pm) })
                    StepLine(clock(ps).let { if (ps >= 3600) "%d:%02d:%02d".format(ps.toInt() / 3600, ps.toInt() % 3600 / 60, ps.toInt() % 60) else it },
                             { ps = (ps - 60).coerceIn(600.0, 21_600.0); GuidedPlanPrefs.setPacer(c, seconds = ps) },
                             { ps = (ps + 60).coerceIn(600.0, 21_600.0); GuidedPlanPrefs.setPacer(c, seconds = ps) })
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.forge_th_done)) } },
    )
}

@Composable
private fun StepLine(text: String, minus: () -> Unit, plus: () -> Unit) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(text, style = NoopType.body, color = Palette.textPrimary, modifier = Modifier.weight(1f))
        TextButton(onClick = minus) { Text(stringResource(R.string.gp_minus)) }
        TextButton(onClick = plus) { Text(stringResource(R.string.gp_plus)) }
    }
}
