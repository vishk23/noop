package com.noop.ui.forge.studio

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.noop.core.CoreStudio
import com.noop.core.CoreStudio.dbl
import com.noop.core.CoreStudio.int
import com.noop.core.CoreStudio.objects
import com.noop.core.CoreStudio.str
import com.noop.core.StudioText
import com.noop.ui.forge.Forge
import com.noop.ui.forge.ForgeMetrics
import com.noop.ui.rememberReduceMotion
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

/*
 * Fork (DX23876), Training Studio on Android: iOS `StudioCompletionView.swift` (StudioCompletionView,
 * StudioEffortPicker). The screen after a session: the minutes large on the session's photo, what it did for this
 * week's goals, what comes next, how hard it was and how it felt, and "Tell me more". Saving hands the answers back;
 * "Not now" hands back none. Nothing is required. The words come from the core (`studio.session.completion`) and the
 * catalogue; the recap is the core's (`studio.session.recap` / `guidedRecap`). Analysis migration required: no.
 */

/**
 * [recap] is the core's recap JSON (null while it loads, or without a plan); [onSave] gets the answers as
 * `{effort, feeling, length, sore: [part], liked: {exerciseId: Bool}}`.
 */
@Composable
fun StudioCompletionView(session: JSONObject, seconds: Int, recap: JSONObject?, tint: Color,
                         onSave: (JSONObject) -> Unit, onNotNow: () -> Unit, asksEffort: Boolean = true,
                         bestSet: String? = null) {
    val context = LocalContext.current
    val view = LocalView.current
    val reduceMotion = rememberReduceMotion()
    var page by remember { mutableStateOf<JSONObject?>(null) }
    LaunchedEffect(session.toString(), seconds, recap?.toString()) {
        page = withContext(Dispatchers.IO) {
            CoreStudio.call(context, "studio.session.completion",
                            JSONObject().put("session", session).put("seconds", seconds).put("recap", recap ?: JSONObject.NULL))
        }
    }
    var effort by remember { mutableStateOf<Int?>(null) }
    var feeling by remember { mutableStateOf<Int?>(null) }
    var length by remember { mutableStateOf<Int?>(null) }
    val sore = remember { mutableStateMapOf<String, Boolean>() }
    val liked = remember { mutableStateMapOf<String, Boolean>() }
    var tellingMore by remember { mutableStateOf(false) }
    var shown by remember { mutableStateOf(reduceMotion) }
    LaunchedEffect(Unit) {
        if (!reduceMotion) { kotlinx.coroutines.delay(150); shown = true }
        sessionHaptic(view, SessionHaptic.Success)
    }
    val grow by animateFloatAsState(if (shown) 1f else 0f, tween(if (reduceMotion) 0 else 600), label = "shown")

    Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(vertical = 8.dp),
               verticalArrangement = Arrangement.spacedBy(24.dp)) {
            val p = page
            // The moment of the finish on the session's own photo: its name, "Well done." and the minutes, big.
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                StudioPhotoHeader(photo = p?.str("photo").orEmpty(), title = StudioText.t("Well done."),
                                  eyebrow = p?.str("eyebrow"),
                                  figures = p?.str("duration")?.let { listOf(it to StudioText.t("studio.hero.length")) }.orEmpty(),
                                  height = 240.dp,
                                  modifier = Modifier.clip(RoundedCornerShape(ForgeMetrics.cardRadius))
                                      .scale(0.96f + 0.04f * grow).alpha(grow))
                factsLine(recap)?.let { Text(it, style = Forge.type.body, color = Forge.colors.textSecondary) }
                bestSet?.let {
                    Text(it, style = Forge.type.body.copy(fontWeight = FontWeight.SemiBold), color = Forge.colors.text)
                }
                if (recap?.optBoolean("isFirst") == true) {
                    Text(StudioText.t("Your first session in this plan."), style = Forge.type.body, color = Forge.colors.text)
                }
            }
            val goals = recap?.optJSONArray("goals").objects()
            if (goals.isNotEmpty()) {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    goals.forEach { line ->
                        Column(Modifier.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text(StudioText.t("%lld of %lld sessions for %@ this week", line.optInt("done"),
                                              line.optInt("planned"), line.optString("goal")),
                                 style = Forge.type.body, color = Forge.colors.text)
                            // The week's share for one goal, grown once when the screen appears.
                            Box(Modifier.fillMaxWidth().height(8.dp).clip(CircleShape).background(Forge.colors.divider)
                                    .clearAndSetSemantics {}) {
                                Box(Modifier.fillMaxHeight()
                                        .fillMaxWidth(((line.dbl("fraction") ?: 0.0).toFloat() * grow).coerceIn(0f, 1f))
                                        .background(tint, CircleShape))
                            }
                        }
                    }
                }
            }
            recap?.optJSONObject("next")?.let { next ->
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(studioSymbol("arrow.forward.circle"), contentDescription = null,
                         tint = Forge.colors.textSecondary, modifier = Modifier.size(18.dp))
                    Text(StudioText.t("Next: %@, %@", next.optString("weekday"), next.optString("title")),
                         style = Forge.type.body, color = Forge.colors.textSecondary)
                }
            }
            if (asksEffort) StudioEffortPicker(value = effort, tint = tint, onChange = { effort = it })
            // How did it feel?
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(StudioText.t("How did it feel?"), style = Forge.type.headline, color = Forge.colors.text)
                val words = mapOf(-2 to StudioText.t("studio.feeling.rough"), -1 to StudioText.t("studio.feeling.meh"),
                                  0 to StudioText.t("studio.feeling.okay"), 1 to StudioText.t("studio.feeling.good"),
                                  2 to StudioText.t("studio.feeling.great"))
                val values = (0 until (p?.optJSONArray("feelings")?.length() ?: 0)).map { p!!.optJSONArray("feelings")!!.optInt(it) }
                SessionAdaptiveGrid(values, minimum = 96.dp) { value, m ->
                    CompletionChip(words[value].orEmpty(), feeling == value, tint, m) {
                        feeling = if (feeling == value) null else value
                        sessionHaptic(view, SessionHaptic.Selection)
                    }
                }
            }
            // "Tell me more": the length and a sore spot, folded away until asked for.
            AnimatedVisibility(tellingMore, enter = fadeIn(), exit = fadeOut()) {
                Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
                    val exercises = p?.optJSONArray("exercises").objects()
                    if (exercises.isNotEmpty()) {
                        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                            Text(StudioText.t("The exercises"), style = Forge.type.headline, color = Forge.colors.text)
                            exercises.forEach { ex ->
                                val id = ex.optString("id")
                                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Text(ex.optString("name"), style = Forge.type.body, color = Forge.colors.text)
                                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                        CompletionChip(StudioText.t("Like it"), liked[id] == true, tint, Modifier.weight(1f)) {
                                            if (liked[id] == true) liked.remove(id) else liked[id] = true
                                        }
                                        CompletionChip(StudioText.t("Don't like it"), liked[id] == false, tint, Modifier.weight(1f)) {
                                            if (liked[id] == false) liked.remove(id) else liked[id] = false
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        Text(StudioText.t("Length"), style = Forge.type.headline, color = Forge.colors.text)
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            CompletionChip(StudioText.t("Too short"), length == -1, tint, Modifier.weight(1f)) {
                                length = if (length == -1) null else -1
                                sessionHaptic(view, SessionHaptic.Selection)
                            }
                            CompletionChip(StudioText.t("Too long"), length == 1, tint, Modifier.weight(1f)) {
                                length = if (length == 1) null else 1
                                sessionHaptic(view, SessionHaptic.Selection)
                            }
                        }
                    }
                    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        Text(StudioText.t("Something hurt?"), style = Forge.type.headline, color = Forge.colors.text)
                        SessionAdaptiveGrid(p?.optJSONArray("parts").objects(), minimum = 96.dp) { part, m ->
                            val raw = part.optString("raw")
                            CompletionChip(part.optString("name"), sore[raw] == true, tint, m) {
                                if (sore[raw] == true) sore.remove(raw) else sore[raw] = true
                            }
                        }
                        if (sore.isNotEmpty()) {
                            Text(StudioText.t("The plan spares it for two weeks and asks again after."),
                                 style = Forge.type.caption, color = Forge.colors.textSecondary)
                        }
                    }
                }
            }
            if (!tellingMore) {
                Row(Modifier.heightIn(min = 44.dp).clickable(role = Role.Button) { tellingMore = true },
                    horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(studioSymbol("plus.circle"), contentDescription = null, tint = tint, modifier = Modifier.size(18.dp))
                    Text(StudioText.t("Tell me more"), style = Forge.type.subhead.copy(fontWeight = FontWeight.SemiBold),
                         color = tint)
                }
            }
        }
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            SessionCapsuleButton(StudioText.t("Save session"), prominent = true, minHeight = 52.dp,
                                 modifier = Modifier.fillMaxWidth()) {
                val answers = JSONObject()
                effort?.let { answers.put("effort", it) }
                feeling?.let { answers.put("feeling", it) }
                length?.let { answers.put("length", it) }
                answers.put("sore", JSONArray(sore.keys.sorted()))
                answers.put("liked", JSONObject(liked.toMap()))
                onSave(answers)
            }
            Text(StudioText.t("Not now"), style = Forge.type.subhead, color = Forge.colors.textSecondary,
                 modifier = Modifier.fillMaxWidth().heightIn(min = 44.dp).clickable(role = Role.Button, onClick = onNotNow)
                     .padding(vertical = 12.dp),
                 textAlign = androidx.compose.ui.text.style.TextAlign.Center)
        }
    }
}

/** "6 of 6 steps · 82 % in your pulse range", each half only when it is known. */
@Composable
private fun factsLine(recap: JSONObject?): String? {
    recap ?: return null
    val parts = mutableListOf<String>()
    val done = recap.int("stepsDone")
    val total = recap.int("stepsTotal")
    if (done != null && total != null) parts += StudioText.t("%lld of %lld steps", done, total)
    recap.int("inBandPercent")?.let { parts += StudioText.t("%lld %% in your pulse range", it) }
    return parts.takeIf { it.isNotEmpty() }?.joinToString(" · ")
}

@Composable
private fun CompletionChip(title: String, selected: Boolean, tint: Color, modifier: Modifier, onClick: () -> Unit) {
    Box(modifier.heightIn(min = 44.dp).clip(CircleShape).background(if (selected) tint else Forge.colors.inset)
            .clickable(role = Role.Button, onClick = onClick).semantics { this.selected = selected },
        contentAlignment = Alignment.Center) {
        Text(title, style = Forge.type.subhead.copy(fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal),
             color = if (selected) Forge.colors.onAccent else Forge.colors.text,
             modifier = Modifier.padding(horizontal = 8.dp, vertical = 10.dp))
    }
}

/**
 * How hard a whole session was, on the session-RPE scale (1 to 10, Foster 2001): two rows of five circles, the ends
 * named. Tapping the chosen value again clears it.
 */
@Composable
fun StudioEffortPicker(value: Int?, tint: Color, onChange: (Int?) -> Unit) {
    val view = LocalView.current
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(StudioText.t("How hard was it?"), style = Forge.type.headline, color = Forge.colors.text,
             modifier = Modifier.semantics { heading() })
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            listOf(1, 6).forEach { start ->
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    (start until start + 5).forEach { n ->
                        val selected = value == n
                        val label = StudioText.t("Effort %lld of 10", n)
                        Box(Modifier.weight(1f).heightIn(min = 44.dp)
                                .clickable(role = Role.Button) {
                                    onChange(if (selected) null else n)
                                    sessionHaptic(view, SessionHaptic.Selection)
                                }
                                .semantics { contentDescription = label; this.selected = selected },
                            contentAlignment = Alignment.Center) {
                            Box(Modifier.size(44.dp).background(if (selected) tint else Forge.colors.inset, CircleShape),
                                contentAlignment = Alignment.Center) {
                                Text(StudioText.t("%lld", n),
                                     style = Forge.type.bodyNumber.copy(fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium),
                                     color = if (selected) Forge.colors.onAccent else Forge.colors.text)
                            }
                        }
                    }
                }
            }
        }
        Row(Modifier.fillMaxWidth().clearAndSetSemantics {}) {
            Text(StudioText.t("Easy"), style = Forge.type.caption, color = Forge.colors.textSecondary)
            Box(Modifier.weight(1f))
            Text(StudioText.t("All out"), style = Forge.type.caption, color = Forge.colors.textSecondary)
        }
    }
}
