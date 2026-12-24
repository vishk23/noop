package com.noop.ui.forge

import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.DirectionsRun
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextAlign
import com.noop.R
import com.noop.core.CoreShadow
import com.noop.core.CoreTrainingFlagship
import com.noop.core.CoreTrainingGuidance
import com.noop.core.CoreTrainingSession
import com.noop.core.TrainingGuidanceHolder
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

// "How was yesterday?" as a sheet (iOS `YesterdayCheckSheetHost`), so the Training tab does not carry a card for a
// question answered once a day. It opens only while a session waits for its rating; the question and its answers are
// the Training advice card's own (`ForgeYesterdayCheckContent`). The words and the ratings come from the core.

/** Asks the app to show the sheet from wherever the wearer is (iOS `YesterdayCheckCenter`); a tap on the inbox row calls [open]. */
object YesterdayCheckCenter {
    private val count = MutableStateFlow(0)
    /** Counts up on every request, so asking twice in a row opens the sheet twice. */
    val requests: StateFlow<Int> = count
    fun open() { count.value += 1 }
}

/** The question: how hard the session felt and whether the muscles are sore, one tap each. Emits into the caller's column. */
@Composable
internal fun ForgeYesterdayCheckContent(ask: CoreTrainingGuidance.Rating, effortText: String?) {
    val colors = Forge.colors
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val texts by produceState<CoreTrainingFlagship.Texts?>(null) {
        value = withContext(Dispatchers.IO) { CoreTrainingFlagship.texts() }
    }
    var effort by remember(ask.sessionId) { mutableStateOf<String?>(null) }
    val t = texts ?: return
    Text(t.yesterdayTitle, style = Forge.type.subhead, color = colors.text)
    effortText?.let { Text(it, style = Forge.type.footnote, color = colors.textSecondary) }
    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(ForgeMetrics.space2)) {
        t.efforts.forEach { (key, label, rpe) ->
            ForgeCapsuleChip(label, prominent = effort == key) {
                effort = key
                scope.launch {
                    withContext(Dispatchers.IO) { CoreTrainingSession.rate(ask.sessionId, rpe, false, dismissedTrainingWorkouts(context)) }
                }
            }
        }
    }
    Text(t.sorenessQuestion, style = Forge.type.footnote, color = colors.textSecondary)
    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(ForgeMetrics.space2)) {
        t.soreness.forEach { (key, label) ->
            ForgeCapsuleChip(label) {
                scope.launch {
                    withContext(Dispatchers.IO) { CoreTrainingFlagship.answerSoreness(key) }
                    CoreShadow.noteDataChanged()
                }
            }
        }
    }
}

/**
 * The sheet host, placed once at the app's root. Opens on a request while a session waits for its rating and stays
 * on the session it opened with: answering the effort clears the ask in the guidance, and the sheet must stay.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ForgeYesterdayCheckHost() {
    val requests by YesterdayCheckCenter.requests.collectAsState()
    val guidance by TrainingGuidanceHolder.snapshot.collectAsState()
    var presented by remember { mutableStateOf<CoreTrainingGuidance.Rating?>(null) }
    var effortText by remember { mutableStateOf<String?>(null) }
    var handled by remember { mutableStateOf(requests) }
    // A request made before this host existed is not replayed; only a later one counts.
    androidx.compose.runtime.LaunchedEffect(requests) {
        if (requests == handled) return@LaunchedEffect
        handled = requests
        guidance?.askRating?.let { presented = it; effortText = guidance?.yesterdayEffortText }
    }
    val ask = presented ?: return
    ForgeYesterdayCheckSheet(ask, effortText) { presented = null }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ForgeYesterdayCheckSheet(ask: CoreTrainingGuidance.Rating, effortText: String?, onDismiss: () -> Unit) {
    val colors = Forge.colors
    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
                     containerColor = colors.canvas) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).navigationBarsPadding()
                   .padding(horizontal = ForgeMetrics.screenPadding).padding(bottom = ForgeMetrics.space4),
               verticalArrangement = Arrangement.spacedBy(ForgeMetrics.space3)) {
            Box(Modifier.fillMaxWidth()) {
                Text(stringResource(R.string.forge_th_done), style = Forge.type.body, color = colors.accent,
                     textAlign = TextAlign.End,
                     modifier = Modifier.align(Alignment.CenterEnd).clickable(role = Role.Button, onClick = onDismiss)
                         .padding(vertical = ForgeMetrics.space2))
            }
            ForgeCard(Modifier.fillMaxWidth()) {
                Column(verticalArrangement = Arrangement.spacedBy(ForgeMetrics.space3)) {
                    ForgeYesterdayCheckContent(ask, effortText)
                }
            }
        }
    }
}

/**
 * The inbox row for a session that waits for its rating: the same question, opened on the same sheet. Shown only while
 * the guidance asks for yesterday and holds a session to rate, so the inbox does not claim to be empty beside it.
 */
@Composable
internal fun ForgeYesterdayCheckInboxSection() {
    val guidance by TrainingGuidanceHolder.snapshot.collectAsState()
    val g = guidance ?: return
    if (!g.askYesterday || g.askRating == null) return
    val colors = Forge.colors
    val texts by produceState<CoreTrainingFlagship.Texts?>(null) {
        value = withContext(Dispatchers.IO) { CoreTrainingFlagship.texts() }
    }
    val title = texts?.yesterdayTitle ?: return
    ForgeCard(Modifier.fillMaxWidth().clickable(role = Role.Button) { YesterdayCheckCenter.open() }) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(ForgeMetrics.space3)) {
            Icon(Icons.Rounded.DirectionsRun, contentDescription = null, tint = colors.accent, modifier = Modifier.size(ForgeMetrics.space5))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(ForgeMetrics.space1 / 2)) {
                Text(title, style = Forge.type.headline, color = colors.text)
                g.yesterdayEffortText?.let { Text(it, style = Forge.type.subhead, color = colors.textSecondary) }
            }
            Icon(Icons.Rounded.ChevronRight, contentDescription = null, tint = colors.textTertiary, modifier = Modifier.size(ForgeMetrics.space4))
        }
    }
}
