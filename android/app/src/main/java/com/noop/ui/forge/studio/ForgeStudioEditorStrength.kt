package com.noop.ui.forge.studio

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.noop.core.CoreStudio
import com.noop.core.CoreStudio.objects
import com.noop.core.CoreStudio.str
import com.noop.core.StudioText
import com.noop.ui.forge.Forge
import com.noop.ui.forge.ForgeCard
import com.noop.ui.forge.ForgeExerciseLibrary
import com.noop.ui.forge.ForgeSegmented
import com.noop.ui.forge.PlanSymbolTile
import com.noop.ui.forge.forgeSwitchColors
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject

/*
 * Fork (DX23876), Training Studio on Android: iOS `StudioStrengthViews.swift` (the builder's "Your strength sessions"
 * card, the reason chip under an exercise with its "Why this exercise" sheet, and the swap sheet). Words and rules come
 * from the core (`studio.editor.prefs`, `studio.editor.why`, `studio.editor.swapOptions` in `CoreStudioEditor.swift`).
 */

// MARK: - StudioStrengthPrefsCard

/**
 * iOS `StudioStrengthPrefsCard`: how the wearer likes to train, session length, (Detailed) supersets and what changes
 * between blocks, extra work by region and (Detailed) how weights go up and a published programme. Every choice goes
 * through the core, which answers the edited `StudioStrengthPrefs` to [onChange].
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun StudioStrengthPrefsCard(prefs: JSONObject, onChange: (JSONObject) -> Unit, recommended: JSONObject, detailed: Boolean) {
    val editor = rememberStudioEditor("studio.editor.prefs", "prefs", prefs,
                                      JSONObject().put("recommended", recommended).put("detailed", detailed), onChange)
    val v = editor.view ?: return
    val colors = Forge.colors
    fun list(key: String) = with(CoreStudio) { v.optJSONArray(key).objects() }
    fun pick(action: String, raw: String?) = editor.edit(editorEdit(action, "value" to raw))
    ForgeCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
            // Header
            Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                PlanSymbolTile(studioSymbol("dumbbell.fill"), studioTint(v.str("tint")), 34.dp)
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(StudioText.t("Your strength sessions"), style = Forge.type.headline, color = colors.text)
                    Text(StudioText.t("The coach suggests these. Change anything you like."), style = Forge.type.caption,
                         color = colors.textSecondary)
                    if (!v.optBoolean("matches")) {
                        Text(StudioText.t("Recommended for you"),
                             style = Forge.type.footnote.copy(fontWeight = FontWeight.SemiBold),
                             color = studioTint("trainingAccent"),
                             modifier = Modifier.padding(top = 4.dp).clickable(role = Role.Button) {
                                 editor.edit(editorEdit("recommended"))
                             })
                    }
                }
            }
            PrefsGroup(StudioText.t("How you like to train"), v.str("styleCaption")) {
                ChipGrid(list("styles"), columns = 2) { pick("style", it) }
            }
            PrefsGroup(StudioText.t("Session length"), StudioText.t("About %lld minutes", v.optInt("minutes"))) {
                val lengths = list("lengths")
                ForgeSegmented(lengths.map { it.optString("text") }, lengths.indexOfFirst { it.optBoolean("picked") },
                               Modifier.fillMaxWidth()) { pick("length", lengths[it].optString("raw")) }
            }
            if (detailed) {
                PrefsGroup(StudioText.t("Supersets"),
                    StudioText.t("Two exercises that do not compete, done back to back. It saves time; the hard sets stay the same.")) {
                    ChipGrid(list("supersets"), columns = 3) { pick("supersets", it) }
                }
                PrefsGroup(StudioText.t("Exercises between blocks"), StudioText.t("Main lifts stay, so you can see them grow.")) {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        list("rotations").forEach { r ->
                            PrefsChip(r.optString("text"), r.optBoolean("picked")) { pick("rotation", r.optString("raw")) }
                        }
                    }
                }
            }
            PrefsGroup(StudioText.t("Extra work for"),
                       StudioText.t("Adds one exercise for each region on the days that train it.")) {
                ChipGrid(list("regions"), columns = 3) { pick("focus", it) }
            }
            if (detailed) {
                val progressions = listOf(null to StudioText.t("Automatic"), "linear" to StudioText.t("Add weight each session"),
                    "double_progression" to StudioText.t("More repetitions, then more weight"), "off" to StudioText.t("By hand"))
                PrefsGroup(StudioText.t("How weights go up"), null) {
                    MenuPicker(progressions, v.str("progression")) { pick("progression", it) }
                }
                val programmes = listOf<Pair<String?, String>>(null to StudioText.t("None")) +
                    list("programmes").map { it.optString("id") to it.optString("name") }
                PrefsGroup(StudioText.t("Run a published programme"),
                           v.str("attribution")?.let { StudioText.t("By %@. Its sessions take turns, as published.", it) }) {
                    MenuPicker(programmes, v.str("programme")) { pick("programme", it) }
                }
            }
        }
    }
}

@Composable
private fun PrefsGroup(title: String, caption: String?, content: @Composable () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(title, style = Forge.type.body.copy(fontWeight = FontWeight.SemiBold), color = Forge.colors.text)
        content()
        caption?.let { Text(it, style = Forge.type.caption, color = Forge.colors.textSecondary) }
    }
}

/** Chips in rows of [columns] equal widths (iOS's flexible and adaptive grids). */
@Composable
private fun ChipGrid(items: List<JSONObject>, columns: Int, onPick: (String) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        items.chunked(columns).forEach { line ->
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                line.forEach { item ->
                    Box(Modifier.weight(1f)) {
                        PrefsChip(item.optString("text"), item.optBoolean("picked")) { onPick(item.optString("raw")) }
                    }
                }
                repeat(columns - line.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

@Composable
private fun PrefsChip(title: String, picked: Boolean, onClick: () -> Unit) {
    Box(Modifier.fillMaxWidth().heightIn(min = 44.dp).clip(CircleShape)
            .background(if (picked) studioTint("trainingAccent") else studioFill())
            .semantics { selected = picked }
            .clickable(role = Role.Button, onClick = onClick).padding(horizontal = 8.dp),
        contentAlignment = Alignment.Center) {
        Text(title, style = Forge.type.footnote.copy(fontWeight = FontWeight.SemiBold), textAlign = TextAlign.Center,
             color = if (picked) studioOnAccent() else Forge.colors.text)
    }
}

/** iOS `.pickerStyle(.menu)`: the chosen value in the accent, a tap lists the choices. */
@Composable
private fun MenuPicker(choices: List<Pair<String?, String>>, selected: String?, onPick: (String?) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        Row(Modifier.clickable(role = Role.Button) { open = true }.padding(vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(choices.firstOrNull { it.first == selected }?.second ?: choices.first().second, style = Forge.type.body,
                 color = studioTint("trainingAccent"))
            Icon(studioSymbol("chevron.down"), null, tint = studioTint("trainingAccent"), modifier = Modifier.size(14.dp))
        }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            choices.forEach { (raw, text) ->
                DropdownMenuItem(text = { Text(text) }, onClick = { open = false; onPick(raw) },
                    trailingIcon = { if (raw == selected) Icon(studioSymbol("checkmark"), null) })
            }
        }
    }
}

// MARK: - Why

/** The "Why" view model for [exercise] (`studio.editor.why`), [given] when the caller has it already. */
@Composable
private fun rememberWhy(exercise: JSONObject, given: JSONObject?): JSONObject? {
    val context = LocalContext.current
    val loaded by produceState<JSONObject?>(given, exercise.toString(), given?.toString()) {
        if (given != null) { value = given; return@produceState }
        value = withContext(Dispatchers.IO) {
            CoreStudio.call(context, "studio.editor.why", JSONObject().put("exercise", exercise))
        }
    }
    return loaded
}

/**
 * iOS `StudioReasonChip`: the exercise's first reason (and "+N" more) in a capsule of the strength colour; a tap opens
 * the rest. [why] is the core's view model when the caller has it (the strength editor does).
 */
@Composable
fun StudioReasonChip(exercise: JSONObject, action: () -> Unit, why: JSONObject? = null) {
    val v = rememberWhy(exercise, why) ?: return
    val tint = studioTint(v.str("tint") ?: "sport:strength")
    val label = StudioText.t("Why this exercise")
    Row(Modifier.clip(CircleShape).background(tint.copy(alpha = 0.12f))
            .clickable(role = Role.Button, onClick = action)
            .semantics { contentDescription = label; stateDescription = v.optString("value") }
            .padding(horizontal = 8.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        Icon(studioSymbol("info.circle"), null, tint = tint, modifier = Modifier.size(12.dp))
        Text(v.optString("first"), style = Forge.type.caption.copy(fontWeight = FontWeight.SemiBold), color = tint)
        v.str("more")?.let { Text(it, style = Forge.type.caption.copy(fontWeight = FontWeight.SemiBold), color = tint) }
    }
}

/** iOS `StudioWhySheet`: the exercise's name and every reason it is there, with its harder variation. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun StudioWhySheet(exercise: JSONObject, name: String, onClose: () -> Unit) {
    val v = rememberWhy(exercise, null)
    val colors = Forge.colors
    ModalBottomSheet(onDismissRequest = onClose, containerColor = colors.canvas,
                     sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = false)) {
        Column(Modifier.fillMaxWidth().navigationBarsPadding().padding(bottom = 24.dp)) {
            SheetBar(StudioText.t("Why this exercise"), confirm = StudioText.t("Done") to onClose)
            Text(name, style = Forge.type.headline, color = colors.text,
                 modifier = Modifier.padding(horizontal = 20.dp).padding(top = 8.dp, bottom = 12.dp))
            if (v != null) {
                EditorSection(Modifier.padding(horizontal = 16.dp)) {
                    val rows = with(CoreStudio) { v.optJSONArray("reasons").objects() }.map { it.optString("symbol") to it.optString("text") } +
                        listOfNotNull(v.str("variant")?.let { "metronome" to it })
                    rows.forEachIndexed { i, (symbol, text) ->
                        if (i > 0) EditorDivider(52.dp)
                        Row(Modifier.fillMaxWidth().heightIn(min = 44.dp).padding(horizontal = 16.dp, vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                            Icon(studioSymbol(symbol), null, tint = studioTint("trainingAccent"), modifier = Modifier.size(20.dp))
                            Text(text, style = Forge.type.body, color = colors.text)
                        }
                    }
                }
            }
        }
    }
}

/** A sheet's top bar as iOS's inline navigation title with Cancel and a confirmation button. */
@Composable
internal fun SheetBar(title: String, cancel: Pair<String, () -> Unit>? = null, confirm: Pair<String, () -> Unit>? = null) {
    Box(Modifier.fillMaxWidth().heightIn(min = 44.dp).padding(horizontal = 16.dp)) {
        cancel?.let { (label, run) ->
            Text(label, style = Forge.type.body, color = studioTint("trainingAccent"),
                 modifier = Modifier.align(Alignment.CenterStart).clickable(role = Role.Button, onClick = run).padding(8.dp))
        }
        Text(title, style = Forge.type.headline, color = Forge.colors.text, maxLines = 1,
             modifier = Modifier.align(Alignment.Center).widthIn(max = 240.dp))
        confirm?.let { (label, run) ->
            Text(label, style = Forge.type.body.copy(fontWeight = FontWeight.SemiBold), color = studioTint("trainingAccent"),
                 modifier = Modifier.align(Alignment.CenterEnd).clickable(role = Role.Button, onClick = run).padding(8.dp))
        }
    }
}

// MARK: - Swap

/**
 * iOS `StudioSwapSheet`: where the swap applies (only this week or every week, and never again) when the whole plan
 * can change, the same movement's options best first, and the whole library. Opened from "Don't like it" ([dislikes])
 * it starts on every week and never again. [onPick] gets the choice as `{"exerciseId", "scope", "neverAgain"}`. The
 * exercises a joint report holds back are read by the core, as the iPhone's editor reads them.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun StudioSwapSheet(exercise: JSONObject, session: JSONObject, setup: JSONObject, canChangeWholePlan: Boolean,
                    dislikes: Boolean = false, onPick: (JSONObject) -> Unit, onClose: () -> Unit) {
    val context = LocalContext.current
    val colors = Forge.colors
    var wholePlan by remember { mutableStateOf(false) }
    var neverAgain by remember { mutableStateOf(false) }
    var browsing by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        if (dislikes) {
            neverAgain = true
            if (canChangeWholePlan) wholePlan = true
        }
    }
    val options by produceState<List<JSONObject>>(emptyList(), exercise.toString(), session.toString()) {
        value = withContext(Dispatchers.IO) {
            CoreStudio.call(context, "studio.editor.swapOptions",
                JSONObject().put("exercise", exercise).put("session", session).put("setup", setup))
        }?.optJSONArray("options").let { with(CoreStudio) { it.objects() } }
    }
    fun pick(id: String) {
        onPick(JSONObject().put("exerciseId", id)
            .put("scope", if (canChangeWholePlan && wholePlan) "wholePlan" else "thisWeek").put("neverAgain", neverAgain))
        onClose()
    }
    ModalBottomSheet(onDismissRequest = onClose, containerColor = colors.canvas,
                     sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).navigationBarsPadding()
                   .padding(bottom = 24.dp)) {
            SheetBar(StudioText.t("Swap exercise"), cancel = StudioText.t("Cancel") to onClose)
            if (canChangeWholePlan) {
                SectionTitle(StudioText.t("Change it where?"))
                EditorSection(Modifier.padding(horizontal = 16.dp)) {
                    ForgeSegmented(listOf(StudioText.t("Only this week"), StudioText.t("Every week of the plan")),
                                   if (wholePlan) 1 else 0, Modifier.fillMaxWidth().padding(12.dp)) { wholePlan = it == 1 }
                    EditorDivider()
                    Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(horizontal = 16.dp),
                        verticalAlignment = Alignment.CenterVertically) {
                        Text(StudioText.t("Never plan this exercise again"), style = Forge.type.body, color = colors.text,
                             modifier = Modifier.weight(1f))
                        Switch(neverAgain, { neverAgain = it }, colors = forgeSwitchColors())
                    }
                }
            }
            SectionTitle(StudioText.t("Same movement"))
            EditorSection(Modifier.padding(horizontal = 16.dp)) {
                options.forEach { e ->
                    Row(Modifier.fillMaxWidth().heightIn(min = 44.dp).clickable(role = Role.Button) { pick(e.optString("id")) }
                            .padding(horizontal = 16.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(e.optString("title"), style = Forge.type.body, color = colors.text, modifier = Modifier.weight(1f))
                        Icon(studioSymbol("arrow.left.arrow.right"), null, tint = studioTint("sport:strength"),
                             modifier = Modifier.size(18.dp))
                    }
                    EditorDivider()
                }
                Row(Modifier.fillMaxWidth().heightIn(min = 44.dp).clickable(role = Role.Button) { browsing = true }
                        .padding(horizontal = 16.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Icon(studioSymbol("books.vertical"), null, tint = studioTint("trainingAccent"), modifier = Modifier.size(18.dp))
                    Text(StudioText.t("Browse all exercises"), style = Forge.type.body, color = studioTint("trainingAccent"))
                }
            }
        }
    }
    if (browsing) {
        Dialog(onDismissRequest = { browsing = false }, properties = DialogProperties(usePlatformDefaultWidth = false)) {
            Box(Modifier.fillMaxSize().background(colors.canvas)) {
                ForgeExerciseLibrary(onClose = { browsing = false }, onPicked = { ids ->
                    browsing = false
                    ids.firstOrNull()?.let { pick(it) }
                })
            }
        }
    }
}

@Composable
private fun SectionTitle(text: String) {
    Text(text.uppercase(), style = Forge.type.footnote, color = Forge.colors.textSecondary,
         modifier = Modifier.padding(start = 32.dp, end = 32.dp, top = 20.dp, bottom = 6.dp))
}
