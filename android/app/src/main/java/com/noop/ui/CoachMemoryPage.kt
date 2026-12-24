package com.noop.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.noop.R
import com.noop.core.CoreCoach
import com.noop.core.CoreCoachMemory
import com.noop.ai.CoachMemoryModel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * The coach's memory, as the iOS Memory page (`CoachSettingsView.memorySubpage`): every fact with its category and
 * where it came from, a way to add one, and per fact Edit, Expire today (or Remove expiry) and Delete; Forget
 * everything asks first. The facts live in the shared coach (`CoachMemory`).
 */
@Composable
fun CoachMemoryPage() {
    val scope = rememberCoroutineScope()
    var memory by remember { mutableStateOf<CoreCoach.Memory?>(null) }
    fun run(op: String? = null, id: String? = null, text: String? = null, category: String? = null) {
        scope.launch { withContext(Dispatchers.IO) { CoreCoach.memory(op, id, text, category) }?.let { memory = it } }
    }
    LaunchedEffect(Unit) { run() }
    var draft by remember { mutableStateOf("") }
    var category by remember { mutableStateOf("other") }
    var editing by remember { mutableStateOf<CoreCoach.Fact?>(null) }
    var editText by remember { mutableStateOf("") }
    var confirmForget by remember { mutableStateOf(false) }
    val m = memory

    ScreenScaffold(title = stringResource(R.string.coach_memory)) {
        Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
            NoopCard(padding = 14.dp, tint = Palette.chargeColor) {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Overline(stringResource(R.string.coach_memory_add))
                    OutlinedTextField(value = draft, onValueChange = { draft = it }, modifier = Modifier.fillMaxWidth(),
                                      colors = noopFieldColors(), shape = RoundedCornerShape(14.dp))
                    var menu by remember { mutableStateOf(false) }
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(m?.categories?.firstOrNull { it.id == category }?.label ?: category, style = NoopType.subhead,
                             color = Palette.accent,
                             modifier = Modifier.clip(RoundedCornerShape(50)).clickable { menu = true }.padding(vertical = 6.dp))
                        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                            m?.categories?.forEach { c ->
                                DropdownMenuItem(text = { Text(c.label) }, onClick = { category = c.id; menu = false })
                            }
                        }
                        androidx.compose.foundation.layout.Spacer(Modifier.weight(1f))
                        TextButton(enabled = draft.isNotBlank(), onClick = { run("add", text = draft, category = category); draft = "" }) {
                            Text(stringResource(R.string.coach_memory_add_action))
                        }
                    }
                }
            }
            if (m != null && m.facts.isEmpty()) {
                Text(stringResource(R.string.coach_memory_empty), style = NoopType.subhead, color = Palette.textSecondary)
            }
            m?.facts?.forEach { f -> FactRow(f, onEdit = { editing = f; editText = f.text },
                onExpire = { run(if (f.expires != null) "unexpire" else "expire", id = f.id) }, onDelete = { run("remove", id = f.id) }) }
            if (m != null && m.facts.isNotEmpty()) {
                TextButton(onClick = { confirmForget = true }) {
                    Text(stringResource(R.string.coach_memory_forget_all), color = Palette.statusCritical)
                }
            }
            SemanticMemoryCard()
            HiddenPatternsCard()
        }
    }
    editing?.let { f ->
        AlertDialog(
            onDismissRequest = { editing = null },
            title = { Text(stringResource(R.string.coach_memory_edit)) },
            text = { OutlinedTextField(value = editText, onValueChange = { editText = it }, colors = noopFieldColors()) },
            confirmButton = { TextButton(onClick = { run("update", id = f.id, text = editText); editing = null }) {
                Text(stringResource(R.string.coach_memory_save)) } },
            dismissButton = { TextButton(onClick = { editing = null }) { Text(stringResource(R.string.l10n_coach_screen_cancel_77dfd213)) } },
        )
    }
    if (confirmForget) {
        AlertDialog(
            onDismissRequest = { confirmForget = false },
            title = { Text(stringResource(R.string.coach_memory_forget_all_title)) },
            text = { Text(stringResource(R.string.coach_memory_forget_all_body)) },
            confirmButton = { TextButton(onClick = { run("clear"); confirmForget = false }) {
                Text(stringResource(R.string.coach_memory_forget_all), color = Palette.statusCritical) } },
            dismissButton = { TextButton(onClick = { confirmForget = false }) { Text(stringResource(R.string.l10n_coach_screen_cancel_77dfd213)) } },
        )
    }
}

@Composable
private fun FactRow(f: CoreCoach.Fact, onEdit: () -> Unit, onExpire: () -> Unit, onDelete: () -> Unit) {
    var menu by remember { mutableStateOf(false) }
    NoopCard(padding = 14.dp, tint = Palette.chargeColor) {
        Column(Modifier.fillMaxWidth().clickable { menu = true }, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(f.text, style = NoopType.body, color = if (f.active) Palette.textPrimary else Palette.textTertiary)
            Text("${f.categoryLabel} · ${f.source}", style = NoopType.caption, color = Palette.textTertiary)
            if (!f.active) {
                Text(stringResource(R.string.coach_memory_expired), style = NoopType.caption, color = Palette.textTertiary,
                     modifier = Modifier.clip(RoundedCornerShape(50)).background(Palette.surfaceInset).padding(horizontal = 8.dp, vertical = 2.dp))
            }
            DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                DropdownMenuItem(text = { Text(stringResource(R.string.coach_memory_edit)) }, onClick = { menu = false; onEdit() })
                DropdownMenuItem(
                    text = { Text(stringResource(if (f.expires != null) R.string.coach_memory_unexpire else R.string.coach_memory_expire)) },
                    onClick = { menu = false; onExpire() })
                DropdownMenuItem(text = { Text(stringResource(R.string.coach_memory_delete), color = Palette.statusCritical) },
                                 onClick = { menu = false; onDelete() })
            }
        }
    }
}

/**
 * The semantic memory, as the iOS Memory page's `semanticMemoryBar` and `semanticContentsBar` (2026-12-12): on or off,
 * the one-time model download, how far the memory is built and why it pauses, "Memory always ready", what it holds per
 * kind and when it last ran at night. The work itself runs in the shared core.
 */
@Composable
private fun SemanticMemoryCard() {
    val context = androidx.compose.ui.platform.LocalContext.current
    val scope = rememberCoroutineScope()
    var status by remember { mutableStateOf<CoreCoachMemory.Status?>(null) }
    val present by CoachMemoryModel.present.collectAsState()
    val downloaded = present ?: CoachMemoryModel.isDownloaded(context)
    var building by remember { mutableStateOf(false) }
    fun refresh() { scope.launch { status = withContext(Dispatchers.IO) { CoreCoachMemory.status() } } }
    LaunchedEffect(Unit) {
        while (true) {
            status = withContext(Dispatchers.IO) { CoreCoachMemory.status() }
            kotlinx.coroutines.delay(if (status?.indexing == true || building) 2_000 else 10_000)
        }
    }
    val st = status ?: return
    NoopCard(padding = 14.dp, tint = Palette.chargeColor) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(stringResource(R.string.coach_semantic_memory), style = NoopType.body, color = Palette.textPrimary)
                    Text(stringResource(R.string.coach_semantic_memory_body), style = NoopType.caption, color = Palette.textSecondary)
                }
                androidx.compose.material3.Switch(st.enabled, { on ->
                    scope.launch { withContext(Dispatchers.IO) { CoreCoachMemory.setEnabled(on) }?.let { status = it } }
                })
            }
            if (!st.enabled) return@Column
            // The model is a download of its own (2026-12-12), as iOS: offered here, deletable once it is here.
            CoachMemoryModelRow(allowsDelete = downloaded, onChanged = ::refresh)
            if (!downloaded) return@Column
            Row {
                Text(stringResource(if (st.indexing) R.string.coach_semantic_building else R.string.coach_semantic_progress),
                     style = NoopType.caption, color = Palette.textSecondary, modifier = Modifier.weight(1f))
                Text(java.text.NumberFormat.getPercentInstance().format(st.percent / 100.0), style = NoopType.caption,
                     color = Palette.textSecondary)
            }
            androidx.compose.material3.LinearProgressIndicator(progress = { st.percent / 100f }, modifier = Modifier.fillMaxWidth())
            when {
                st.pausedText != null -> Text(st.pausedText, style = NoopType.caption, color = Palette.textSecondary)
                st.pending > 0 && !st.indexing -> Text(stringResource(R.string.coach_semantic_rest_at_night),
                                                       style = NoopType.caption, color = Palette.textSecondary)
            }
            if (st.pending > 0) {
                TextButton(enabled = !building, onClick = {
                    building = true
                    scope.launch {
                        withContext(Dispatchers.IO) { CoreCoachMemory.run(context, "user") }?.let { status = it }
                        building = false
                    }
                }) { Text(stringResource(R.string.coach_semantic_build_now)) }
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(stringResource(R.string.coach_semantic_keep_ready), style = NoopType.body, color = Palette.textPrimary)
                    Text(stringResource(R.string.coach_semantic_keep_ready_body), style = NoopType.caption, color = Palette.textSecondary)
                }
                androidx.compose.material3.Switch(st.keepReady, { on ->
                    scope.launch { withContext(Dispatchers.IO) { CoreCoachMemory.setKeepReady(on) }?.let { status = it } }
                })
            }
            if (st.kinds.isNotEmpty()) {
                Overline(stringResource(R.string.coach_semantic_holds))
                st.kinds.forEach { k ->
                    Row {
                        Text(k.label, style = NoopType.caption, color = Palette.textPrimary, modifier = Modifier.weight(1f))
                        Text(if (k.pending > 0) stringResource(R.string.coach_semantic_of, k.indexed, k.indexed + k.pending)
                             else java.text.NumberFormat.getIntegerInstance().format(k.indexed), style = NoopType.caption, color = Palette.textSecondary)
                    }
                }
            }
            val night = st.lastNightRunMs
            Text(if (night != null) stringResource(R.string.coach_semantic_last_night,
                     java.text.DateFormat.getDateTimeInstance(java.text.DateFormat.MEDIUM, java.text.DateFormat.SHORT)
                         .format(java.util.Date(night)))
                 else stringResource(R.string.coach_semantic_no_night), style = NoopType.caption, color = Palette.textSecondary)
            Text(stringResource(R.string.coach_semantic_remove_where), style = NoopType.caption, color = Palette.textTertiary)
        }
    }
}

/**
 * The download of the coach memory's model (2026-12-12), as iOS `CoachMemoryModelRow`: its size and a button, the
 * progress while it runs (it goes on when the page closes), why it stopped, then a way to delete it. Used by the setup
 * and the memory card.
 */
@Composable
internal fun CoachMemoryModelRow(allowsDelete: Boolean = true, onChanged: () -> Unit = {}) {
    val context = androidx.compose.ui.platform.LocalContext.current
    val scope = rememberCoroutineScope()
    val progress by CoachMemoryModel.progress.collectAsState()
    val failure by CoachMemoryModel.failure.collectAsState()
    val present by CoachMemoryModel.present.collectAsState()
    val downloaded = present ?: CoachMemoryModel.isDownloaded(context)
    LaunchedEffect(downloaded) { onChanged() }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        val p = progress
        when {
            downloaded -> {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(R.string.coach_semantic_model_ready), style = NoopType.subhead, color = Palette.textPrimary,
                         modifier = Modifier.weight(1f))
                    if (allowsDelete) TextButton(onClick = {
                        scope.launch(Dispatchers.IO) { CoachMemoryModel.delete(context) }
                    }) { Text(stringResource(R.string.coach_semantic_model_delete), color = Palette.statusCritical) }
                }
                // The file is here, but this build's core could not take it: said, instead of a button that does nothing.
                if (failure == "install") Text(stringResource(R.string.coach_semantic_model_install_failed),
                                               style = NoopType.caption, color = Palette.statusCritical)
            }
            p != null -> {
                androidx.compose.material3.LinearProgressIndicator(progress = { p }, modifier = Modifier.fillMaxWidth())
                Text(stringResource(R.string.coach_semantic_model_loading, (p * 100).toInt()), style = NoopType.caption,
                     color = Palette.textSecondary)
                TextButton(onClick = { CoachMemoryModel.cancel() }) {
                    Text(stringResource(R.string.l10n_coach_screen_cancel_77dfd213))
                }
            }
            else -> {
                Text(stringResource(R.string.coach_semantic_model_needed), style = NoopType.caption, color = Palette.textSecondary)
                if (failure != null) Text(stringResource(R.string.coach_semantic_model_failed), style = NoopType.caption,
                                          color = Palette.statusCritical)
                TextButton(onClick = { CoachMemoryModel.start(context) }) {
                    Text(stringResource(R.string.coach_semantic_model_download))
                }
            }
        }
    }
}

/**
 * The owner's hidden pattern list, as iOS `HiddenPatternsCard` (memory coach package 5): off until switched on; each
 * find in the core's words with how the days since judged it, and "Did you know that already?".
 */
@Composable
private fun HiddenPatternsCard() {
    val context = androidx.compose.ui.platform.LocalContext.current
    val scope = rememberCoroutineScope()
    val prefs = remember { context.getSharedPreferences("noop_coach_patterns", android.content.Context.MODE_PRIVATE) }
    var show by remember { mutableStateOf(prefs.getBoolean("coach.patterns.show", false)) }
    var words by remember { mutableStateOf<com.noop.core.CoreHiddenPatterns.Words?>(null) }
    fun reload() { scope.launch { words = withContext(Dispatchers.IO) { com.noop.core.CoreHiddenPatterns.words(context) } } }
    LaunchedEffect(Unit) { reload() }
    val w = words ?: return
    NoopCard(padding = 14.dp, tint = Palette.chargeColor) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(w.toggle, style = NoopType.body, color = Palette.textPrimary)
                    Text(w.toggleCaption, style = NoopType.caption, color = Palette.textSecondary)
                }
                androidx.compose.material3.Switch(show, { on ->
                    show = on
                    prefs.edit().putBoolean("coach.patterns.show", on).apply()
                })
            }
            if (!show) return@Column
            Text(w.intro, style = NoopType.caption, color = Palette.textSecondary)
            if (w.rows.isEmpty()) Text(w.empty, style = NoopType.subhead, color = Palette.textSecondary)
            w.rows.forEach { row ->
                HiddenPatternRow(row, w) { knew ->
                    scope.launch {
                        withContext(Dispatchers.IO) { com.noop.core.CoreHiddenPatterns.react(row.id, knew) }
                        reload()
                    }
                }
            }
            Text(w.footnote, style = NoopType.caption, color = Palette.textSecondary)
        }
    }
    // Package 8: suggestions and experiments grown from those patterns, under the same switch.
    if (show) PatternSuggestionsCard()
}

/**
 * Suggestions and experiments, as iOS `PatternSuggestionsCard` (memory coach package 8): an offer with try it, not now
 * and not for me (with an optional reason the coach remembers), a running experiment with its days so far, a result
 * with keep as a habit or let it go, and what was decided before.
 */
@Composable
private fun PatternSuggestionsCard() {
    val context = androidx.compose.ui.platform.LocalContext.current
    val scope = rememberCoroutineScope()
    var words by remember { mutableStateOf<com.noop.core.CorePatternSuggestions.Words?>(null) }
    var asking by remember { mutableStateOf<String?>(null) }
    var reason by remember { mutableStateOf("") }
    fun reload() { scope.launch { words = withContext(Dispatchers.IO) { com.noop.core.CorePatternSuggestions.words(context) } } }
    fun answer(id: String, action: String, why: String? = null) {
        scope.launch {
            withContext(Dispatchers.IO) {
                if (com.noop.core.CorePatternSuggestions.answer(id, action, why)) {
                    // Only the answered letter goes; every other letter keeps its read and popped marks.
                    com.noop.ui.UpdateStore.from(context).removeAnsweredLetter(id, action)
                }
            }
            asking = null
            reload()
        }
    }
    LaunchedEffect(Unit) { reload() }
    val w = words ?: return
    NoopCard(padding = 14.dp, tint = Palette.chargeColor) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(w.title, style = NoopType.body, color = Palette.textPrimary)
            Text(w.intro, style = NoopType.caption, color = Palette.textSecondary)
            if (w.items.isEmpty()) Text(w.empty, style = NoopType.subhead, color = Palette.textSecondary)
            w.items.forEach { item ->
                val stateColor = when (item.state) {
                    "running", "offered" -> Palette.accent
                    "finished", "kept" -> Palette.statusPositive
                    else -> Palette.textTertiary
                }
                Column(verticalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.padding(vertical = 4.dp)) {
                    Text(item.label.uppercase(), style = NoopType.overline, color = stateColor)
                    Text(item.proposal, style = NoopType.subhead, color = Palette.textPrimary)
                    Text(item.finding, style = NoopType.caption, color = Palette.textSecondary)
                    item.progress?.let { Text(it, style = NoopType.caption, color = Palette.textSecondary) }
                    item.result?.let { Text(it, style = NoopType.subhead, color = Palette.textPrimary) }
                    item.reason?.let { Text(it, style = NoopType.caption, color = Palette.textSecondary) }
                    if (asking == item.id) {
                        Text(w.reasonPrompt, style = NoopType.caption, color = Palette.textSecondary)
                        OutlinedTextField(value = reason, onValueChange = { reason = it },
                                          placeholder = { Text(w.reasonPlaceholder) },
                                          modifier = Modifier.fillMaxWidth())
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                            SuggestionChoice(w.send, primary = true) { answer(item.id, "notForMe", reason) }
                        }
                    } else if (item.actions.isNotEmpty()) {
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            item.actions.forEachIndexed { index, action ->
                                SuggestionChoice(w.title(action), primary = index == 0) {
                                    if (action == "notForMe") { reason = ""; asking = item.id } else answer(item.id, action)
                                }
                            }
                        }
                    }
                }
            }
            Text(w.footnote, style = NoopType.caption, color = Palette.textSecondary)
        }
    }
}

@Composable
private fun SuggestionChoice(title: String, primary: Boolean, onClick: () -> Unit) {
    Text(title, style = NoopType.caption, color = if (primary) Palette.surfaceBase else Palette.accent,
         modifier = Modifier.clip(RoundedCornerShape(50))
             .background(if (primary) Palette.accent else Palette.accent.copy(alpha = 0.12f))
             .clickable(onClick = onClick)
             .padding(horizontal = 10.dp, vertical = 6.dp))
}

@Composable
private fun HiddenPatternRow(row: com.noop.core.CoreHiddenPatterns.Row, w: com.noop.core.CoreHiddenPatterns.Words,
                             answer: (Boolean) -> Unit) {
    val stateColor = when (row.state) {
        "confirmed" -> Palette.statusPositive
        "rejected" -> Palette.textTertiary
        else -> Palette.accent
    }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.padding(vertical = 4.dp)) {
        Text(row.stateLabel.uppercase(), style = NoopType.overline, color = stateColor)
        Text(row.sentence, style = NoopType.subhead, color = Palette.textPrimary)
        Text(row.detail, style = NoopType.caption, color = Palette.textSecondary)
        row.note?.let { Text(it, style = NoopType.caption, color = Palette.textSecondary) }
        if (row.state != "rejected") {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(w.question, style = NoopType.caption, color = Palette.textSecondary, modifier = Modifier.weight(1f))
                PatternChoice(w.knew, row.reaction == "knew") { answer(true) }
                PatternChoice(w.new, row.reaction == "new") { answer(false) }
            }
        }
    }
}

@Composable
private fun PatternChoice(title: String, selected: Boolean, onClick: () -> Unit) {
    Text(title, style = NoopType.caption, color = if (selected) Palette.surfaceBase else Palette.accent,
         modifier = Modifier.clip(RoundedCornerShape(50))
             .background(if (selected) Palette.accent else Palette.accent.copy(alpha = 0.12f))
             .clickable(onClick = onClick)
             .padding(horizontal = 10.dp, vertical = 5.dp))
}
