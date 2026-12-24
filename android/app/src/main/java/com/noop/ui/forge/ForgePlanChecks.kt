package com.noop.ui.forge

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Healing
import androidx.compose.material.icons.rounded.Scale
import androidx.compose.material.icons.rounded.TrendingDown
import androidx.compose.material3.Icon
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.noop.core.CorePlans
import com.noop.core.CoreTrainingFlagship
import com.noop.ui.NoopPrefs
import kotlinx.coroutines.launch

/**
 * The strength plan's questions that wait for an answer (strength planner, L2 and L3): "Lighter week?", "Did the
 * weights fit?" and "Does it still hurt?", the iPhone's `PlanChecks`. When each is due and what an answer changes are
 * the core's (`plans.lighterWeek`, `plans.testWeek`, `bodycare.toAsk`); this only asks.
 */
internal data class PlanChecks(val lighter: CorePlans.LighterWeek?, val test: CorePlans.TestWeek?,
                               val askParts: List<String>) {
    val isEmpty get() = lighter == null && test == null && askParts.isEmpty()

    companion object {
        /** Blocking; call off the main thread. */
        fun load(context: android.content.Context): PlanChecks {
            val prefs = NoopPrefs.of(context)
            return PlanChecks(CorePlans.lighterWeek(prefs.getString("food.plan", null)),
                              CorePlans.testWeek(TrainingStepPrefs.weightIncrementKg(context)),
                              CoreTrainingFlagship.bodyCareToAsk(context))
        }
    }
}

@Composable
internal fun PlanChecksCards(checks: PlanChecks, t: Map<String, String>, onAnswered: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var busy by remember { mutableStateOf(false) }
    var taken by remember(checks.test) { mutableStateOf(checks.test?.suggestions?.map { it.entryId }?.toSet().orEmpty()) }
    val units = strengthUnits()
    fun tx(key: String) = t[key] ?: ""
    fun run(work: () -> Unit) {
        if (busy) return
        busy = true
        scope.launch { core(context) { work() }; busy = false; onAnswered() }
    }
    Column(verticalArrangement = Arrangement.spacedBy(ForgeMetrics.gap)) {
        checks.lighter?.let { lighter ->
            val tint = ForgeTokens.StrandPalette.metricCyan.resolve()
            CheckCard(Icons.Rounded.TrendingDown, tint, tx("lighter_title")) {
                Text(tx("lighter_body").replace("{0}", lighter.names.joinToString(", ")), style = Forge.type.subhead,
                     color = Forge.colors.text)
                Row(horizontalArrangement = Arrangement.spacedBy(ForgeMetrics.space2)) {
                    CheckButton(tx("lighter_take"), tint, filled = true) {
                        run { CorePlans.answerLighterWeek(lighter.planId, lighter.throughDay, take = true) }
                    }
                    CheckButton(tx("not_now"), tint, filled = false) {
                        run { CorePlans.answerLighterWeek(lighter.planId, lighter.throughDay, take = false) }
                    }
                }
            }
        }
        checks.test?.let { test ->
            val tint = ForgeTokens.StrandPalette.metricAmber.resolve()
            CheckCard(Icons.Rounded.Scale, tint, tx("test_title")) {
                Text(tx("test_body"), style = Forge.type.subhead, color = Forge.colors.text)
                test.suggestions.forEach { s ->
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(s.name, style = Forge.type.subhead, color = Forge.colors.text)
                            Text(tx("test_change").replace("{0}", com.noop.ui.UnitFormatter.massFromKilograms(s.loggedKg, units))
                                     .replace("{1}", com.noop.ui.UnitFormatter.massFromKilograms(s.suggestedKg, units)),
                                 style = Forge.type.caption,
                                 color = if (s.suggestedKg > s.loggedKg) Forge.colors.charge else Forge.colors.textSecondary)
                        }
                        Switch(checked = s.entryId in taken,
                               onCheckedChange = { on -> taken = if (on) taken + s.entryId else taken - s.entryId })
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(ForgeMetrics.space2)) {
                    CheckButton(tx("test_take"), tint, filled = true, enabled = taken.isNotEmpty()) {
                        val chosen = taken.toList()
                        run { CorePlans.answerTestWeek(test.planId, chosen, TrainingStepPrefs.weightIncrementKg(context)) }
                    }
                    CheckButton(tx("test_keep"), tint, filled = false) {
                        run { CorePlans.answerTestWeek(test.planId, emptyList(), TrainingStepPrefs.weightIncrementKg(context)) }
                    }
                }
            }
        }
        checks.askParts.forEach { part ->
            val tint = ForgeTokens.StrandPalette.statusCritical.resolve()
            CheckCard(Icons.Rounded.Healing, tint, tx("still_hurts_title").replace("{0}", tx("part.$part"))) {
                Text(tx("still_hurts_body"), style = Forge.type.subhead, color = Forge.colors.text)
                Row(horizontalArrangement = Arrangement.spacedBy(ForgeMetrics.space2)) {
                    CheckButton(tx("still_hurts_yes"), tint, filled = false) {
                        run { CoreTrainingFlagship.answerBodyCare(context, part, stillHurts = true) }
                    }
                    CheckButton(tx("still_hurts_no"), Forge.colors.charge, filled = true) {
                        run { CoreTrainingFlagship.answerBodyCare(context, part, stillHurts = false) }
                    }
                }
            }
        }
    }
}

@Composable
private fun CheckCard(icon: ImageVector, tint: Color, title: String, content: @Composable () -> Unit) {
    ForgeCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(ForgeMetrics.space3)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(ForgeMetrics.space2)) {
                Icon(icon, contentDescription = null, tint = tint, modifier = Modifier.size(18.dp))
                Text(title, style = Forge.type.subhead, fontWeight = FontWeight.SemiBold, color = tint)
            }
            content()
        }
    }
}

@Composable
private fun CheckButton(label: String, tint: Color, filled: Boolean, enabled: Boolean = true, onClick: () -> Unit) {
    Row(Modifier.heightIn(min = 40.dp)
            .background(if (filled) tint.copy(alpha = if (enabled) 1f else 0.4f) else Forge.colors.surface, CircleShape)
            .clickable(enabled = enabled, onClick = onClick)
            .semantics { role = Role.Button }
            .padding(horizontal = ForgeMetrics.space4),
        verticalAlignment = Alignment.CenterVertically) {
        Text(label, style = Forge.type.subhead, fontWeight = FontWeight.SemiBold,
             color = if (filled) Forge.colors.onAccent else Forge.colors.text)
    }
}

/** The plan's waiting questions in the Updates inbox, as iOS lists them under "Waiting for you". */
@Composable
internal fun ForgePlanChecksInboxSection() {
    val context = LocalContext.current
    var checks by remember { mutableStateOf<PlanChecks?>(null) }
    var texts by remember { mutableStateOf<Map<String, String>>(emptyMap()) }
    var reload by remember { mutableStateOf(0) }
    androidx.compose.runtime.LaunchedEffect(reload) {
        if (texts.isEmpty()) texts = core(context) { CorePlans.boardTexts() }
        checks = core(context) { PlanChecks.load(context) }
    }
    val shown = checks?.takeIf { !it.isEmpty } ?: return
    PlanChecksCards(shown, texts) { reload++ }
}
