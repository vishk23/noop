package com.noop.ui.forge.studio

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.noop.core.CoreStudio
import com.noop.core.CoreStudio.int
import com.noop.core.CoreStudio.objects
import com.noop.core.CoreStudio.str
import com.noop.core.StudioText
import com.noop.ui.forge.Forge
import com.noop.ui.forge.ForgeCard
import com.noop.ui.forge.LongTermSetupPage
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

/*
 * Fork (DX23876), Training Studio on Android: iOS `StudioAddDoseSheet.swift` (ForgeAgeLessPlanButton,
 * StudioAddDoseSheet, StudioAgeLessAnswersSheet, StudioWeightCard). An AgeLess lever "Into my plan": the followed
 * plan with the lever's step added from next week, checked by the validator, shown as next week's sessions and stored
 * only on "Add to my plan"; without a followed plan "Plan it in the Studio" opens the builder with a health goal. A new
 * wearer's two AgeLess answers. A weight-loss plan's weight card. Rules in the shared core (`StudioAddDoseLogic`,
 * `StudioWeightCardLogic`, `StudioController`). Analysis migration required: no.
 */

/** The wash of a Charge-tinted capsule (iOS `ForgeOpacity.wash`). */
private const val WASH = 0.16f

/** iOS `ForgeAgeLessPlanButton`: beside a lever, for the three training levers. [lever] is the component's raw value. */
@Composable
fun ForgeAgeLessPlanButton(lever: String) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var state by remember { mutableStateOf<JSONObject?>(null) }
    var open by remember { mutableStateOf(false) }
    var building by remember { mutableStateOf(false) }
    var revision by remember { mutableIntStateOf(0) }
    LaunchedEffect(lever, revision) {
        state = withContext(Dispatchers.IO) {
            CoreStudio.call(context, "studio.session.planButton", JSONObject().put("lever", lever))
        }
    }
    val s = state ?: return
    val component = s.str("component") ?: return
    if (s.optBoolean("active")) {
        AgeLessCapsule(StudioText.t("Into my plan")) { open = true }
    } else {
        AgeLessCapsule(StudioText.t("Plan it in the Studio")) {
            // The builder reads the athlete profile and the Studio's state, so the controller loads first.
            scope.launch {
                withContext(Dispatchers.IO) { CoreStudio.load(context) }
                building = true
            }
        }
    }
    if (open) StudioAddDoseSheet(component = component, onClose = { open = false; revision++ })
    if (building) {
        val close: () -> Unit = { building = false; revision++ }
        Dialog(onDismissRequest = close, properties = DialogProperties(usePlatformDefaultWidth = false)) {
            Box(Modifier.fillMaxSize().background(Forge.colors.canvas)) {
                StudioBuilderView(onFinished = close, onClose = close, fromAgeLess = true)
            }
        }
    }
}

@Composable
private fun AgeLessCapsule(text: String, onClick: () -> Unit) {
    Row(Modifier.heightIn(min = 30.dp).background(Forge.colors.charge.copy(alpha = WASH), CircleShape)
            .clickable(role = Role.Button, onClick = onClick).padding(horizontal = 10.dp, vertical = 4.dp),
        horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(studioSymbol("calendar.badge.plus"), contentDescription = null, tint = Forge.colors.chargeInk,
             modifier = Modifier.size(14.dp))
        Text(text, style = Forge.type.footnote.copy(fontWeight = FontWeight.SemiBold), color = Forge.colors.chargeInk)
    }
}

/** iOS `StudioAddDoseSheet`: [component] is `StudioAddDose.Component.rawValue` (strength, zone13, zone45). */
@Composable
fun StudioAddDoseSheet(component: String, onClose: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var page by remember { mutableStateOf<JSONObject?>(null) }
    var saving by remember { mutableStateOf(false) }
    LaunchedEffect(component) {
        page = withContext(Dispatchers.IO) {
            CoreStudio.call(context, "studio.session.addDose", JSONObject().put("component", component))
        }
    }
    SessionSheet(title = StudioText.t("Into my plan"), onDismiss = onClose, leading = StudioText.t("Cancel") to onClose) {
        Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
            val p = page
            val added = p?.optJSONObject("added")
            when {
                p == null || !p.optBoolean("loaded") -> Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator(color = sessionAccent())
                }
                added != null -> {
                    val sentence = when (component) {
                        "strength" -> StudioText.t("Adds 20 minutes of strength a week from next week.")
                        "zone13" -> StudioText.t("Adds about 30 easy minutes a week from next week.")
                        else -> StudioText.t("Adds 10 hard minutes a week from next week, as short intervals in one easy session.")
                    }
                    Text(sentence, style = Forge.type.body, color = Forge.colors.text)
                    Text(StudioText.t("Next week"), style = Forge.type.title2, color = Forge.colors.text)
                    added.optJSONArray("cards").objects().forEach { StudioSessionCard(it, compact = true) }
                    SessionCapsuleButton(StudioText.t("Add to my plan"), prominent = true, icon = studioSymbol("checkmark"),
                                         enabled = !saving, modifier = Modifier.fillMaxWidth()) {
                        if (saving) return@SessionCapsuleButton
                        saving = true
                        scope.launch {
                            withContext(Dispatchers.IO) {
                                CoreStudio.call(context, "studio.session.addDoseSave",
                                                JSONObject().put("plan", added.optJSONObject("plan")))
                            }
                            StudioReminderScheduler.replanIfChanged(context)
                            onClose()
                        }
                    }
                }
                else -> Text(StudioText.t("No free day for it this week."), style = Forge.type.body,
                             color = Forge.colors.textSecondary)
            }
        }
    }
}

/**
 * iOS `StudioAgeLessAnswersSheet`: a new wearer's two AgeLess questions, how much they train in a usual week and how
 * much of it leaves them out of breath. The plan's AgeLess line then starts from these instead of the typical start.
 */
@Composable
fun StudioAgeLessAnswersSheet(onClose: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var minutes by remember { mutableIntStateOf(90) }
    var breathless by remember { mutableStateOf("some") }
    LaunchedEffect(Unit) {
        withContext(Dispatchers.IO) { CoreStudio.call(context, "studio.session.ageLessAnswers") }?.let {
            minutes = it.optInt("minutes", 90)
            breathless = it.optString("breathless", "some")
        }
    }
    fun save() {
        scope.launch {
            withContext(Dispatchers.IO) {
                CoreStudio.call(context, "studio.session.saveAgeLessAnswers",
                                JSONObject().put("minutes", minutes).put("breathless", breathless))
            }
            onClose()
        }
    }
    SessionSheet(title = StudioText.t("Your usual week"), onDismiss = onClose, leading = StudioText.t("Cancel") to onClose,
                 trailing = StudioText.t("Save") to ::save) {
        Column(verticalArrangement = Arrangement.spacedBy(24.dp)) {
            FormSection(StudioText.t("How much do you train in a usual week?")) {
                // iOS `Stepper(in: 0...900, step: 15)`.
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(StudioText.t("%lld min a week", minutes), style = Forge.type.bodyNumber, color = Forge.colors.text,
                         modifier = Modifier.weight(1f))
                    StepperHalf("–", minutes > 0) { minutes = (minutes - 15).coerceAtLeast(0) }
                    Box(Modifier.size(1.dp, 20.dp).background(Forge.colors.divider))
                    StepperHalf("+", minutes < 900) { minutes = (minutes + 15).coerceAtMost(900) }
                }
            }
            FormSection(StudioText.t("How much of it leaves you out of breath?")) {
                val label = StudioText.t("Out of breath")
                Row(Modifier.fillMaxWidth().background(studioFill(), RoundedCornerShape(9.dp)).padding(2.dp)
                        .semantics { contentDescription = label }) {
                    listOf("none" to StudioText.t("Hardly any"), "some" to StudioText.t("Some"),
                           "much" to StudioText.t("Much of it")).forEach { (raw, word) ->
                        val chosen = breathless == raw
                        Box(Modifier.weight(1f).heightIn(min = 32.dp)
                                .background(if (chosen) Forge.colors.surface else androidx.compose.ui.graphics.Color.Transparent,
                                            RoundedCornerShape(7.dp))
                                .clickable(role = Role.Tab) { breathless = raw }.semantics { selected = chosen },
                            contentAlignment = Alignment.Center) {
                            Text(word, style = Forge.type.subhead.copy(fontWeight = if (chosen) FontWeight.SemiBold else FontWeight.Normal),
                                 color = Forge.colors.text, textAlign = TextAlign.Center)
                        }
                    }
                }
            }
            ForgeCard(Modifier.fillMaxWidth()) {
                Text(StudioText.t("Your answers stay on this phone. Your own AgeLess replaces them once it has enough nights."),
                     style = Forge.type.caption, color = Forge.colors.textSecondary)
            }
        }
    }
}

@Composable
private fun FormSection(header: String, content: @Composable () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(header, style = Forge.type.footnote, color = Forge.colors.textSecondary, modifier = Modifier.padding(horizontal = 16.dp))
        ForgeCard(Modifier.fillMaxWidth()) { content() }
    }
}

@Composable
private fun StepperHalf(symbol: String, enabled: Boolean, onClick: () -> Unit) {
    Box(Modifier.size(44.dp, 32.dp).clickable(enabled = enabled, role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center) {
        Text(symbol, style = Forge.type.headline,
             color = if (enabled) Forge.colors.text else Forge.colors.textTertiary)
    }
}

/**
 * iOS `StudioWeightCard`: a weight-loss plan's weight card, the plan from start to target, then the benefits in stages,
 * read from the weight page's own snapshot. Units follow the body unit, never kg only. [snapshot] is the encoded
 * `WeightTracker.Snapshot` and [picture] the core's `StudioWeightPicture` (both from `studio.session.weightData`);
 * [motives] the plan's `StudioMotive` raw values.
 */
@Composable
fun StudioWeightCard(snapshot: JSONObject, motives: JSONArray, picture: JSONObject? = null) {
    val context = LocalContext.current
    var card by remember { mutableStateOf<JSONObject?>(null) }
    var settingTarget by remember { mutableStateOf(false) }
    var revision by remember { mutableIntStateOf(0) }
    LaunchedEffect(snapshot.toString(), motives.toString(), picture?.toString(), revision) {
        card = withContext(Dispatchers.IO) {
            CoreStudio.call(context, "studio.session.weightCard", JSONObject().put("snapshot", snapshot)
                .put("motives", motives).put("picture", picture ?: JSONObject.NULL))
        }
    }
    val c = card ?: return
    val goal = c.optJSONObject("goal")
    ForgeCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.Top) {
                Icon(studioSymbol("scalemass"), contentDescription = null, tint = Forge.colors.chargeInk,
                     modifier = Modifier.size(20.dp))
                Text(goal?.let { StudioText.t("Your weight plan: %@ → %@.", it.optString("baseline"), it.optString("target")) }
                         ?: StudioText.t("Set a target weight on the weight page."),
                     style = Forge.type.body, color = Forge.colors.text)
            }
            if (goal == null) {
                Text(StudioText.t("Set a target weight"), style = Forge.type.subhead.copy(fontWeight = FontWeight.SemiBold),
                     color = Forge.colors.chargeInk,
                     modifier = Modifier.heightIn(min = 44.dp).clickable(role = Role.Button) { settingTarget = true }
                         .padding(vertical = 12.dp))
            }
            (pictureLines(c.optJSONObject("picture")) + benefitLines(c)).forEach {
                Text(it, style = Forge.type.caption, color = Forge.colors.textSecondary)
            }
            Text(StudioText.t("Two to three strength sessions a week protect muscle while you lose."),
                 style = Forge.type.caption, color = Forge.colors.textSecondary)
        }
    }
    if (settingTarget) {
        val close: () -> Unit = { settingTarget = false; revision++ }
        Dialog(onDismissRequest = close, properties = DialogProperties(usePlatformDefaultWidth = false)) {
            Box(Modifier.fillMaxSize().background(Forge.colors.canvas)) {
                LongTermSetupPage(onBack = close, onCreated = close)
            }
        }
    }
}

/** The benefits in stages (`StudioNutrition.benefits`), masses already in the body unit. */
private fun benefitLines(card: JSONObject): List<String> = card.optJSONArray("benefits").objects().map { b ->
    when (b.optString("kind")) {
        "fivePercentAt" -> StudioText.t("At %@ you reach 5 %% less.", b.optString("mass"))
        "fivePercentReached" -> StudioText.t("5 % less: blood pressure, blood sugar and blood fats usually improve measurably.")
        "knees" -> StudioText.t("%@ less: about %@ less load on your knees with each step.", b.optString("lost"),
                                b.optString("perStep"))
        else -> StudioText.t("In one long study, 10 % less weight went with about 26 % fewer breathing pauses at night. An observation, not a promise.")
    }
}

/** The forecast's lines: how long, the slowing, training's share, the hold. Weeks are a range of the band. */
private fun pictureLines(picture: JSONObject?): List<String> {
    picture ?: return emptyList()
    val out = mutableListOf<String>()
    val low = picture.int("weeksLow")
    val high = picture.int("weeksHigh")
    if (low != null && high != null) {
        out += if (low == high) StudioText.t("About %lld weeks at the pace you are going.", low)
               else StudioText.t("About %lld to %lld weeks at the pace you are going.", low, high)
    }
    val shareLow = picture.int("shareLow")
    val shareHigh = picture.int("shareHigh")
    if (shareLow != null && shareHigh != null) {
        out += StudioText.t("Training's part: about %lld to %lld %% of the weekly deficit, if you don't eat it back.",
                            shareLow, shareHigh)
    }
    out += StudioText.t("Training alone moves weight little. It helps most with keeping weight off and with keeping your muscle.")
    picture.int("plateauWeek")?.let {
        out += StudioText.t("Around week %lld the loss slows. That is expected: a lighter body burns less.", it)
    }
    if (picture.optBoolean("hold")) {
        out += StudioText.t("After the goal, the plan holds: lots of everyday movement and a weigh-in each week.")
    }
    return out
}
