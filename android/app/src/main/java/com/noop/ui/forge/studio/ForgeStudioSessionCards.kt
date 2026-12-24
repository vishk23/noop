package com.noop.ui.forge.studio

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.blur
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.noop.core.CoreStudio
import com.noop.core.CoreStudio.str
import com.noop.core.StudioText
import com.noop.ui.forge.Forge
import com.noop.ui.forge.ForgeCard
import com.noop.ui.forge.ForgeMetrics
import com.noop.ui.rememberReduceMotion
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject

/*
 * Fork (DX23876), Training Studio on Android: iOS `StudioOfferCard.swift` (the living plan's offer) and
 * `StudioYourWeekCard.swift` ("Your week" and its ring). Offers, never commands: nothing changes until "Take it"; no
 * streaks, no red, no "you missed". Words from the core (`studio.session.offerCard`, `studio.session.yourWeek`) and the
 * catalogue. Analysis migration required: no.
 */

/** [offer] is the `StudioOffer` Codable; [before] today's session as planned (`StudioSession`), for the preview. */
@Composable
fun StudioOfferCard(offer: JSONObject, before: JSONObject?, onTake: () -> Unit, onKeep: () -> Unit) {
    val context = LocalContext.current
    val view = LocalView.current
    var page by remember { mutableStateOf<JSONObject?>(null) }
    LaunchedEffect(offer.toString(), before?.toString()) {
        page = withContext(Dispatchers.IO) {
            CoreStudio.call(context, "studio.session.offerCard",
                            JSONObject().put("offer", offer).put("before", before ?: JSONObject.NULL))
        }
    }
    LaunchedEffect(offer.optString("id")) { sessionHaptic(view, SessionHaptic.Success) }
    val p = page ?: return
    ForgeCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(studioSymbol(p.str("symbol")), contentDescription = null, tint = sessionAccent(),
                     modifier = Modifier.size(20.dp))
                Text(p.optString("title"), style = Forge.type.headline, color = Forge.colors.text)
            }
            Text(p.optString("because"), style = Forge.type.body, color = Forge.colors.textSecondary)
            val b = p.optJSONObject("before")
            val a = p.optJSONObject("after")
            if (b != null && a != null) {
                // Before over after: two session cards side by side leave each too narrow for its minutes.
                Column(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {},
                       horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    StudioSessionCard(b, Modifier.alpha(0.6f), compact = true)
                    Icon(studioSymbol("arrow.down"), contentDescription = null, tint = Forge.colors.textTertiary,
                         modifier = Modifier.size(16.dp).clearAndSetSemantics {})
                    StudioSessionCard(a, compact = true)
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                SessionCapsuleButton(StudioText.t("Take it"), prominent = true, modifier = Modifier.weight(1f), onClick = onTake)
                SessionCapsuleButton(StudioText.t("Keep my plan"), prominent = false, modifier = Modifier.weight(1f),
                                     onClick = onKeep)
            }
        }
    }
}

/**
 * "Your week": a card beside the followed plan's card from Sunday evening through the first days of the next week.
 * [week] is the core's `studio.session.yourWeek` answer; [onAnswer] gets `PlanFeedback.WeekAnswer.rawValue`
 * (1 too much, 0 about right, -1 too little); the offers handed back are `StudioOffer` Codables.
 */
@Composable
fun StudioYourWeekCard(week: JSONObject, onAnswer: (Int) -> Unit, onTakeAnswer: (JSONObject) -> Unit,
                       onKeepAnswer: (JSONObject) -> Unit, onTakeSmaller: () -> Unit, onClose: () -> Unit) {
    val behind = week.optJSONObject("behind") ?: return
    val answered = week.optJSONObject("answered")
    val large = LocalDensity.current.fontScale >= 1.5f
    val view = LocalView.current
    LaunchedEffect(answered?.optInt("answer")) { if (answered != null) sessionHaptic(view, SessionHaptic.Selection) }
    ForgeCard(Modifier.fillMaxWidth().animateContentSize(), radius = ForgeMetrics.cardRadius) {
        Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
            // The title with its kind sentence and the one figure; stacked when the text is large.
            val good = behind.optBoolean("good")
            val headingView = @Composable {
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(StudioText.t("Your week"), style = Forge.type.headline, color = Forge.colors.text,
                         modifier = Modifier.semantics { heading() })
                    Text(if (good) StudioText.t("A good week.") else StudioText.t("Every session counts. Next week starts fresh."),
                         style = Forge.type.body, color = if (good) Forge.colors.chargeInk else Forge.colors.textSecondary)
                }
            }
            val ring = @Composable { StudioWeekRing(done = behind.optInt("done"), planned = behind.optInt("planned"), good = good) }
            Box(Modifier.semantics(mergeDescendants = true) {}) {
                if (large) Column(verticalArrangement = Arrangement.spacedBy(8.dp)) { headingView(); ring() }
                else Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.weight(1f)) { headingView() }
                    Spacer(Modifier.width(16.dp))
                    ring()
                }
            }
            behind.str("reviewLine")?.let { Text(it, style = Forge.type.body, color = Forge.colors.text) }
            week.str("motive")?.let { Text(it, style = Forge.type.caption, color = Forge.colors.textSecondary) }
            week.optJSONObject("pace")?.let { pace ->
                val now = pace.optString("now")
                Text(if (pace.optBoolean("lower"))
                         StudioText.t("Weeks like this one: you age about %@ years per year by the numbers (now %@).",
                                      pace.optString("withWeek"), now)
                     else StudioText.t("This week held your pace of ageing at %@.", now),
                     style = Forge.type.caption, color = Forge.colors.textSecondary)
            }
            if (behind.optBoolean("asks")) {
                // The weekly question; an answer only ever becomes an offer the wearer takes or keeps.
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(StudioText.t("This week was …"), style = Forge.type.subhead.copy(fontWeight = FontWeight.SemiBold),
                         color = Forge.colors.text)
                    val choices = listOf(1 to StudioText.t("Too much"), 0 to StudioText.t("About right"),
                                         -1 to StudioText.t("Too little"))
                    val chip = @Composable { value: Int, word: String, m: Modifier ->
                        val chosen = answered?.optInt("answer", 99) == value
                        Box(m.heightIn(min = 44.dp).background(if (chosen) sessionAccent() else studioFill(), CircleShape)
                                .clickable(role = Role.Button) { onAnswer(value) }.semantics { selected = chosen }
                                .padding(horizontal = 12.dp), contentAlignment = Alignment.Center) {
                            Text(word, style = Forge.type.subhead.copy(fontWeight = if (chosen) FontWeight.SemiBold else FontWeight.Medium),
                                 color = if (chosen) studioOnAccent() else Forge.colors.text, maxLines = 1,
                                 overflow = TextOverflow.Ellipsis)
                        }
                    }
                    if (large) Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        choices.forEach { (v, w) -> chip(v, w, Modifier.fillMaxWidth()) }
                    } else Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        choices.forEach { (v, w) -> chip(v, w, Modifier.weight(1f)) }
                    }
                    AnimatedVisibility(answered != null, enter = fadeIn(), exit = fadeOut()) {
                        val a = answered ?: return@AnimatedVisibility
                        val text = when {
                            a.optJSONObject("offer") == null -> StudioText.t("Kept as planned.")
                            a.optInt("answer") == 1 -> StudioText.t("Because you said too much: next week about 10 % lighter.")
                            else -> StudioText.t("Because you said too little: a little more next week, within what your body is used to.")
                        }
                        Text(text, style = Forge.type.caption, color = Forge.colors.textSecondary)
                    }
                }
            }
            behind.optJSONObject("next")?.let { next ->
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.Top) {
                    Icon(studioSymbol(next.str("symbol")), contentDescription = null, tint = studioTint(next.str("tint")),
                         modifier = Modifier.size(18.dp))
                    val weekday = next.optString("weekday")
                    val title = next.optString("title")
                    Text(next.str("phase")?.let { StudioText.t("Next week: %@ · first up %@, %@", it, weekday, title) }
                             ?: StudioText.t("Next week: first up %@, %@", weekday, title),
                         style = Forge.type.caption, color = Forge.colors.textSecondary)
                }
            }
            val answerOffer = answered?.optJSONObject("offer")
            when {
                answerOffer != null -> WeekButtons(StudioText.t("Take it"), { onTakeAnswer(answerOffer) },
                                                   StudioText.t("Keep my plan"), { onKeepAnswer(answerOffer) })
                behind.optJSONObject("offer") != null -> WeekButtons(StudioText.t("Take the smaller week"), onTakeSmaller,
                                                                     StudioText.t("Keep my plan"), onClose)
                else -> SessionCapsuleButton(StudioText.t("Got it"), prominent = false, bold = true,
                                             modifier = Modifier.fillMaxWidth(), onClick = onClose)
            }
        }
    }
}

/** iOS `ViewThatFits`: the two buttons side by side, stacked when they do not fit. */
@Composable
private fun WeekButtons(primary: String, take: () -> Unit, secondary: String, keep: () -> Unit) {
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val fits = maxWidth >= 300.dp && LocalDensity.current.fontScale < 1.5f
        if (fits) Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            SessionCapsuleButton(primary, prominent = true, modifier = Modifier.weight(1f), onClick = take)
            SessionCapsuleButton(secondary, prominent = false, modifier = Modifier.weight(1f), onClick = keep)
        } else Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            SessionCapsuleButton(primary, prominent = true, modifier = Modifier.fillMaxWidth(), onClick = take)
            SessionCapsuleButton(secondary, prominent = false, modifier = Modifier.fillMaxWidth(), onClick = keep)
        }
    }
}

/**
 * Done of planned as a ring: the track in Charge's pale colour, the done share drawn in with a soft glow, the count in
 * the middle. It draws in once; with reduced motion it is simply there.
 */
@Composable
fun StudioWeekRing(done: Int, planned: Int, good: Boolean = false, size: Dp = 84.dp) {
    val reduceMotion = rememberReduceMotion()
    val charge = Forge.colors.charge
    val fraction = if (planned > 0) (done.toFloat() / planned).coerceAtMost(1f) else 0f
    var drawn by remember { mutableStateOf(reduceMotion) }
    LaunchedEffect(Unit) { if (!reduceMotion) { kotlinx.coroutines.delay(100); drawn = true } }
    val trim by animateFloatAsState(if (drawn) fraction.coerceAtLeast(0.001f) else 0f,
                                    if (reduceMotion) tween(0) else spring(dampingRatio = 0.9f, stiffness = Spring.StiffnessLow),
                                    label = "ring")
    Box(Modifier.size(size), contentAlignment = Alignment.Center) {
        Canvas(Modifier.fillMaxSize().padding(5.dp)) {
            val w = 10.dp.toPx()
            drawCircle(charge.copy(alpha = 0.16f), style = Stroke(w))
            if (fraction > 0f) rotate(-90f) {
                val brush = Brush.sweepGradient(listOf(charge.copy(alpha = 0.65f), charge))
                // The soft glow under the drawn share.
                drawArc(charge.copy(alpha = 0.25f), 0f, 360f * trim, false, style = Stroke(w * 1.8f, cap = StrokeCap.Round))
                drawArc(brush, 0f, 360f * trim, false, style = Stroke(w, cap = StrokeCap.Round))
            }
        }
        Column(Modifier.padding(16.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            if (good) Icon(studioSymbol("checkmark"), contentDescription = null, tint = charge,
                           modifier = Modifier.size(12.dp).clearAndSetSemantics {})
            Text(StudioText.t("%lld of %lld", done, planned), style = Forge.type.headline.copy(fontWeight = FontWeight.Bold),
                 color = Forge.colors.text, maxLines = 1)
        }
    }
}
