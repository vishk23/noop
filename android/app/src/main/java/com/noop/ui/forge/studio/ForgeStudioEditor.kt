package com.noop.ui.forge.studio

import com.noop.ui.forge.ForgePhoto
import android.content.Context
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.AddLink
import androidx.compose.material.icons.rounded.Link
import androidx.compose.material.icons.rounded.Remove
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.Text
import androidx.compose.material3.rememberSwipeToDismissBoxState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.noop.core.CoreStudio
import com.noop.core.CoreStudio.objects
import com.noop.core.CoreStudio.str
import com.noop.core.StudioText
import com.noop.ui.forge.ExerciseMusclePicture
import com.noop.ui.forge.Forge
import com.noop.ui.forge.ForgeExerciseLibrary
import com.noop.ui.forge.ForgeMetrics
import com.noop.ui.forge.ForgeTokens
import com.noop.ui.forge.resolve
import com.noop.ui.forge.roundedFamily
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONObject

/*
 * Fork (DX23876), Training Studio on Android: iOS `StudioStrengthEditor.swift` (the strength editor and one set's
 * row). Every edit is a core op (`studio.editor.strength`, `studio.editor.setRow` in `CoreStudioEditor.swift`) that
 * applies the change through the shared rules (`Strand/Screens/StudioEditorLogic.swift`) and answers the edited
 * session with the page's words, so Kotlin draws and never edits a session itself.
 */

internal val editorRounded = TextStyle(fontFamily = roundedFamily)

/**
 * One editor's round trip through the core: the Codable it edits under [key], its view model, and every change sent
 * as an `edit` to [op], one at a time, the answer handed to `onChange`.
 */
internal class StudioEditorState(private val context: Context, private val scope: CoroutineScope,
                                 private val op: String, private val key: String) {
    var view by mutableStateOf<JSONObject?>(null)
        private set
    var onChange: (JSONObject) -> Unit = {}
    var extra: JSONObject = JSONObject()
    private var value: JSONObject? = null
    private var produced: String? = null
    private val mutex = Mutex()

    /** The value from the caller: drawn again unless it is the one this editor just produced. */
    suspend fun sync(given: JSONObject, readyView: JSONObject?) = mutex.withLock {
        val stamp = given.toString() + "\u0000" + extra.toString()
        value = given
        if (readyView != null) { view = readyView; produced = stamp; return@withLock }
        if (stamp == produced && view != null) return@withLock
        run(null)
        produced = stamp
    }

    /** Sends one change; the edited value goes to `onChange`. */
    fun edit(change: JSONObject) {
        scope.launch {
            mutex.withLock {
                val next = run(change) ?: return@withLock
                produced = next.toString() + "\u0000" + extra.toString()
                onChange(next)
            }
        }
    }

    private suspend fun run(change: JSONObject?): JSONObject? {
        val current = value ?: return null
        val args = JSONObject(extra.toString()).put(key, current)
        if (change != null) args.put("edit", change)
        val out = withContext(Dispatchers.IO) { CoreStudio.call(context, op, args) } ?: return null
        out.optJSONObject("view")?.let { view = it }
        val next = out.optJSONObject(key) ?: return null
        value = next
        return next
    }
}

/** The editor ops [rememberStudioEditor] may send, written out so the op-name census can check each one. */
internal val studioEditorOps = setOf("studio.editor.strength", "studio.editor.setRow", "studio.editor.prefs",
                                     "studio.editor.endurance", "studio.editor.step")

@Composable
internal fun rememberStudioEditor(op: String, key: String, value: JSONObject, extra: JSONObject,
                                  onChange: (JSONObject) -> Unit, readyView: JSONObject? = null): StudioEditorState {
    require(op in studioEditorOps) { "unknown Studio editor op $op" }
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val state = remember(op, key) { StudioEditorState(context.applicationContext, scope, op, key) }
    state.onChange = onChange
    state.extra = extra
    LaunchedEffect(value.toString(), extra.toString(), readyView?.toString()) { state.sync(value, readyView) }
    return state
}

/** An action as the editors send it to the core. */
internal fun editorEdit(action: String, vararg pairs: Pair<String, Any?>): JSONObject =
    JSONObject().put("do", action).also { o -> pairs.forEach { (k, v) -> o.put(k, v ?: JSONObject.NULL) } }

/** iOS `.listStyle(.insetGrouped)`: one section's rows on a rounded surface. */
@Composable
internal fun EditorSection(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) {
    Column(modifier.fillMaxWidth().clip(RoundedCornerShape(ForgeMetrics.groupedRadius))
               .background(Forge.colors.surface).animateContentSize(), content = content)
}

@Composable
internal fun EditorDivider(start: Dp = 16.dp) {
    HorizontalDivider(color = Forge.colors.divider.copy(alpha = 0.4f), thickness = ForgeMetrics.hairline,
                      modifier = Modifier.padding(start = start))
}

/** A title and its value on the right, as iOS's `row(_:_:)` and `labeled(_:_:)` inside a `Stepper`. */
@Composable
internal fun EditorStepperRow(title: String, value: String, stepper: JSONObject?, onStep: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min = 44.dp).padding(horizontal = 16.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Text(title, style = Forge.type.body, color = Forge.colors.text, modifier = Modifier.weight(1f))
        Text(value, style = Forge.type.bodyNumber, color = Forge.colors.textSecondary)
        Spacer(Modifier.width(10.dp))
        EditorStepperButtons(stepper, onStep)
    }
}

/** The minus and plus pair of a SwiftUI `Stepper`, each disabled at its bound. */
@Composable
internal fun EditorStepperButtons(stepper: JSONObject?, onStep: (Boolean) -> Unit) {
    val colors = Forge.colors
    val down = stepper?.optBoolean("down", true) ?: true
    val up = stepper?.optBoolean("up", true) ?: true
    Row(Modifier.clip(RoundedCornerShape(8.dp)).background(studioFill()), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(width = 46.dp, height = 32.dp).clickable(enabled = down, role = Role.Button) { onStep(false) },
            contentAlignment = Alignment.Center) {
            Icon(Icons.Rounded.Remove, null, tint = if (down) colors.text else colors.textTertiary, modifier = Modifier.size(18.dp))
        }
        Box(Modifier.width(ForgeMetrics.hairline).height(18.dp).background(colors.divider))
        Box(Modifier.size(width = 46.dp, height = 32.dp).clickable(enabled = up, role = Role.Button) { onStep(true) },
            contentAlignment = Alignment.Center) {
            Icon(Icons.Rounded.Add, null, tint = if (up) colors.text else colors.textTertiary, modifier = Modifier.size(18.dp))
        }
    }
}

/** A row that a swipe acts on, as iOS's `.swipeActions`: the full swipe runs the action, the row springs back. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun EditorSwipeRow(leading: Pair<String, () -> Unit>?, trailing: Pair<String, () -> Unit>?,
                            leadingTint: Color, content: @Composable () -> Unit) {
    val state = rememberSwipeToDismissBoxState(confirmValueChange = { value ->
        when (value) {
            SwipeToDismissBoxValue.StartToEnd -> leading?.second?.invoke()
            SwipeToDismissBoxValue.EndToStart -> trailing?.second?.invoke()
            else -> {}
        }
        false
    })
    val red = ForgeTokens.Color.systemRed.resolve()
    SwipeToDismissBox(state = state, enableDismissFromStartToEnd = leading != null,
        enableDismissFromEndToStart = trailing != null,
        modifier = Modifier.semantics {
            customActions = listOfNotNull(leading, trailing).map { (label, run) -> CustomAccessibilityAction(label) { run(); true } }
        },
        backgroundContent = {
            val start = state.dismissDirection == SwipeToDismissBoxValue.StartToEnd
            val (label, tint) = if (start) (leading?.first ?: "") to leadingTint else (trailing?.first ?: "") to red
            Box(Modifier.fillMaxSize().background(tint).padding(horizontal = 20.dp),
                contentAlignment = if (start) Alignment.CenterStart else Alignment.CenterEnd) {
                Text(label, style = Forge.type.footnote.copy(fontWeight = FontWeight.SemiBold), color = ForgePhoto.ink)
            }
        }) {
        Box(Modifier.background(Forge.colors.surface)) { content() }
    }
}

// MARK: - StudioStrengthEditor

/**
 * iOS `StudioStrengthEditor`: exercise rows; a tap opens the exercise's sets as a compact table with its rest. Swipe
 * right swaps (with a setup), swipe left deletes, a long press offers like, don't like, move up and move down, and two
 * neighbours join as a superset by the link between them. [top] is the sheet's photo header, scrolled with the rows.
 * [onSwapWholePlan] gets the exercise and the choice as JSON text (`{"exerciseId", "scope", "neverAgain"}`).
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun StudioStrengthEditor(session: JSONObject, onChange: (JSONObject) -> Unit, detailed: Boolean,
                         setup: JSONObject? = null, onSwapWholePlan: ((JSONObject, String) -> Unit)? = null,
                         onRate: ((String, Boolean) -> Unit)? = null, top: (@Composable () -> Unit)? = null) {
    val editor = rememberStudioEditor("studio.editor.strength", "session", session,
                                      JSONObject().put("detailed", detailed), onChange)
    val view = editor.view
    val colors = Forge.colors
    var open by rememberSaveable { mutableStateOf<String?>(null) }
    var disliking by remember { mutableStateOf(false) }
    var why by remember { mutableStateOf<JSONObject?>(null) }
    var whyName by remember { mutableStateOf("") }
    var swapping by remember { mutableStateOf<JSONObject?>(null) }
    var adding by remember { mutableStateOf(false) }
    val tint = studioTint(view?.str("tint") ?: "sport:strength")
    val exercises = view?.optJSONArray("exercises").let { with(CoreStudio) { it.objects() } }

    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 24.dp),
               verticalArrangement = Arrangement.spacedBy(0.dp)) {
        if (top != null) item(key = "top") { Box(Modifier.padding(bottom = 16.dp)) { top() } }
        itemsIndexed(exercises, key = { _, row -> row.optString("id") }) { index, row ->
            val id = row.optString("id")
            val exercise = row.optJSONObject("exercise") ?: JSONObject()
            Column(Modifier.padding(bottom = if (row.optBoolean("hasNext")) 4.dp else 16.dp)) {
                EditorSection {
                    var menu by remember { mutableStateOf(false) }
                    val swap = if (setup != null) StudioText.t("Swap") to { disliking = false; swapping = exercise } else null
                    val delete = StudioText.t("Delete") to { editor.edit(editorEdit("delete", "index" to index)) }
                    EditorSwipeRow(swap, delete, tint) {
                        Box {
                            StrengthExerciseRow(row, open == id, tint,
                                onTap = { open = if (open == id) null else id },
                                onLongPress = { menu = true },
                                onWhy = { why = exercise; whyName = row.optString("name") })
                            DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                                if (onRate != null) {
                                    DropdownMenuItem(text = { Text(StudioText.t("Like it")) },
                                        leadingIcon = { Icon(studioSymbol("hand.thumbsup"), null) },
                                        onClick = { menu = false; onRate(row.optString("exerciseId"), true) })
                                    DropdownMenuItem(text = { Text(StudioText.t("Don't like it")) },
                                        leadingIcon = { Icon(studioSymbol("hand.thumbsdown"), null) },
                                        onClick = {
                                            menu = false
                                            onRate(row.optString("exerciseId"), false)
                                            if (setup != null) { disliking = true; swapping = exercise }
                                        })
                                }
                                if (index > 0) DropdownMenuItem(text = { Text(StudioText.t("Move up")) },
                                    leadingIcon = { Icon(studioSymbol("arrow.up"), null) },
                                    onClick = { menu = false; editor.edit(editorEdit("move", "index" to index, "by" to -1)) })
                                if (row.optBoolean("hasNext")) DropdownMenuItem(text = { Text(StudioText.t("Move down")) },
                                    leadingIcon = { Icon(studioSymbol("arrow.down"), null) },
                                    onClick = { menu = false; editor.edit(editorEdit("move", "index" to index, "by" to 1)) })
                            }
                        }
                    }
                    if (open == id) SetTable(row, index, detailed, tint, editor)
                }
                if (row.optBoolean("hasNext")) SupersetToggle(row.optBoolean("joined"), tint) {
                    editor.edit(editorEdit("superset", "index" to index))
                }
            }
        }
        item(key = "add") {
            EditorSection {
                Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable(role = Role.Button) { adding = true }
                        .padding(horizontal = 16.dp, vertical = 12.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Icon(studioSymbol("plus.circle.fill"), null, tint = studioTint("trainingAccent"), modifier = Modifier.size(20.dp))
                    Text(StudioText.t("Add exercise"), style = Forge.type.body.copy(fontWeight = FontWeight.SemiBold),
                         color = studioTint("trainingAccent"))
                }
            }
        }
    }

    why?.let { ex -> StudioWhySheet(exercise = ex, name = whyName, onClose = { why = null }) }
    swapping?.let { ex ->
        if (setup != null) {
            StudioSwapSheet(exercise = ex, session = session, setup = setup,
                            canChangeWholePlan = onSwapWholePlan != null, dislikes = disliking,
                            onPick = { choice ->
                                editor.edit(editorEdit("swap", "entryId" to ex.optString("id"),
                                                       "exerciseId" to choice.optString("exerciseId")))
                                if (choice.optString("scope") == "wholePlan") onSwapWholePlan?.invoke(ex, choice.toString())
                            },
                            onClose = { swapping = null })
        }
    }
    if (adding) {
        Dialog(onDismissRequest = { adding = false }, properties = DialogProperties(usePlatformDefaultWidth = false)) {
            Box(Modifier.fillMaxSize().background(colors.canvas)) {
                ForgeExerciseLibrary(onClose = { adding = false }, onPicked = { ids ->
                    adding = false
                    ids.firstOrNull()?.let { editor.edit(editorEdit("add", "exerciseId" to it)) }
                })
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun StrengthExerciseRow(row: JSONObject, open: Boolean, tint: Color, onTap: () -> Unit, onLongPress: () -> Unit,
                                onWhy: () -> Unit) {
    val colors = Forge.colors
    val hint = StudioText.t("Shows the sets")
    Row(Modifier.fillMaxWidth()
            .combinedClickable(role = Role.Button, onClickLabel = hint, onClick = onTap, onLongClick = onLongPress)
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        // The exercise's own picture, large, with its place in the session on it (design round 2026-12-11).
        Box {
            val picture = row.optJSONObject("picture")
            if (picture != null) {
                ExerciseMusclePicture(row.optString("exerciseId"),
                    with(CoreStudio) { picture.optJSONArray("primary").strings() },
                    with(CoreStudio) { picture.optJSONArray("secondary").strings() }, 64.dp, outlined = false)
            } else {
                StudioDeepSymbol("dumbbell.fill", tint, size = 64.dp)
            }
            Box(Modifier.offset(x = (-6).dp, y = (-6).dp).sizeIn(minWidth = 22.dp, minHeight = 22.dp),
                contentAlignment = Alignment.Center) {
                StudioTileBackground(tint, Modifier.matchParentSize(), radius = 11.dp)
                Text(StudioText.t("%lld", row.optInt("number")),
                     style = Forge.type.caption.merge(editorRounded).copy(fontWeight = FontWeight.Bold),
                     color = ForgePhoto.ink, modifier = Modifier.padding(horizontal = 6.dp))
            }
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(row.optString("name"), style = Forge.type.headline.merge(editorRounded).copy(fontWeight = FontWeight.Bold),
                 color = colors.text, maxLines = 2)
            Text(row.optString("summary"), style = Forge.type.footnote.copy(fontWeight = FontWeight.Medium),
                 color = colors.textSecondary)
            Box(Modifier.padding(top = 2.dp)) {
                StudioReasonChip(exercise = row.optJSONObject("exercise") ?: JSONObject(), action = onWhy,
                                 why = row.optJSONObject("why"))
            }
        }
        Icon(studioSymbol(if (open) "chevron.up" else "chevron.down"), null, tint = colors.textTertiary,
             modifier = Modifier.size(16.dp))
    }
}

/** The open exercise's sets, "Add set" and its rest (iOS `setTable`); a swipe left deletes a set. */
@Composable
private fun SetTable(row: JSONObject, index: Int, detailed: Boolean, tint: Color, editor: StudioEditorState) {
    val sets = with(CoreStudio) { row.optJSONArray("sets").objects() }
    sets.forEachIndexed { s, entry ->
        EditorDivider()
        EditorSwipeRow(null, StudioText.t("Delete") to { editor.edit(editorEdit("deleteSet", "index" to index, "set" to s)) }, tint) {
            StudioSetRow(set = entry.optJSONObject("set") ?: JSONObject(), onChange = { value ->
                editor.edit(editorEdit("set", "index" to index, "set" to s, "value" to value))
            }, number = s + 1, detailed = detailed, view = entry.optJSONObject("row"))
        }
    }
    EditorDivider()
    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        Row(Modifier.clickable(role = Role.Button) { editor.edit(editorEdit("addSet", "index" to index)) }.padding(vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Icon(studioSymbol("plus"), null, tint = studioTint("trainingAccent"), modifier = Modifier.size(18.dp))
            Text(StudioText.t("Add set"), style = Forge.type.body, color = studioTint("trainingAccent"))
        }
        Spacer(Modifier.weight(1f))
        Text(StudioText.t("Rest %@", row.optString("rest")), style = Forge.type.footnote, color = Forge.colors.text)
        Spacer(Modifier.width(8.dp))
        EditorStepperButtons(JSONObject().put("down", row.optBoolean("restDown")).put("up", row.optBoolean("restUp"))) { up ->
            editor.edit(editorEdit("rest", "index" to index, "up" to up))
        }
    }
}

/** Joins this exercise with the next one (or parts them), shown between the two as a link glyph and a word. */
@Composable
private fun SupersetToggle(joined: Boolean, tint: Color, onToggle: () -> Unit) {
    val color = if (joined) tint else Forge.colors.textSecondary
    Box(Modifier.fillMaxWidth().padding(top = 2.dp, bottom = 12.dp), contentAlignment = Alignment.Center) {
        Row(Modifier.clickable(role = Role.Button, onClick = onToggle).padding(6.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
            Icon(if (joined) Icons.Rounded.Link else Icons.Rounded.AddLink, null, tint = color, modifier = Modifier.size(14.dp))
            Text(if (joined) StudioText.t("Superset with the next") else StudioText.t("Join as superset"),
                 style = Forge.type.caption.copy(fontWeight = if (joined) FontWeight.SemiBold else FontWeight.Normal), color = color)
        }
    }
}

// MARK: - StudioSetRow

/**
 * iOS `StudioSetRow`: one set as a compact row (number, kind, repetitions, reserve) that opens to its kind, reps from
 * and to, reserve and, in Detailed, the share of the max and the tempo. [view] is the row's view model when the caller
 * already has it (the strength editor does); without it the row asks the core.
 */
@Composable
fun StudioSetRow(set: JSONObject, onChange: (JSONObject) -> Unit, number: Int, detailed: Boolean,
                 view: JSONObject? = null) {
    val editor = rememberStudioEditor("studio.editor.setRow", "set", set, JSONObject().put("detailed", detailed),
                                      onChange, readyView = view)
    val v = editor.view ?: return
    val colors = Forge.colors
    var expanded by rememberSaveable { mutableStateOf(false) }
    var kindMenu by remember { mutableStateOf(false) }
    Column {
        Row(Modifier.fillMaxWidth().heightIn(min = 44.dp).clickable(role = Role.Button) { expanded = !expanded }
                .padding(horizontal = 16.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(StudioText.t("%@", number.toString()), style = Forge.type.footnote.copy(fontWeight = FontWeight.Bold),
                 color = colors.textSecondary, modifier = Modifier.width(20.dp))
            Text(v.optString("kindText"), style = Forge.type.footnote, color = colors.textSecondary)
            Spacer(Modifier.weight(1f))
            Text(v.optString("reps"), style = Forge.type.bodyNumber, color = colors.text)
            v.str("reserve")?.let { Text(it, style = Forge.type.footnote, color = colors.textSecondary) }
            Icon(studioSymbol(if (expanded) "chevron.down" else "chevron.right"), null, tint = studioTint("trainingAccent"),
                 modifier = Modifier.size(14.dp))
        }
        if (expanded) {
            // Kind, as iOS's menu picker inside the disclosure group.
            Box {
                Row(Modifier.fillMaxWidth().heightIn(min = 44.dp).clickable(role = Role.Button) { kindMenu = true }
                        .padding(horizontal = 16.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(StudioText.t("Kind"), style = Forge.type.body, color = colors.text, modifier = Modifier.weight(1f))
                    Text(v.optString("kindText"), style = Forge.type.body, color = colors.textSecondary)
                }
                DropdownMenu(expanded = kindMenu, onDismissRequest = { kindMenu = false }) {
                    with(CoreStudio) { v.optJSONArray("kinds").objects() }.forEach { k ->
                        DropdownMenuItem(text = { Text(k.optString("text")) }, onClick = {
                            kindMenu = false
                            editor.edit(editorEdit("kind", "kind" to k.optString("raw")))
                        })
                    }
                }
            }
            val repsMin = v.optJSONObject("repsMin")
            EditorStepperRow(StudioText.t("Reps from"), repsMin?.optString("value") ?: "", repsMin) {
                editor.edit(editorEdit("repsMin", "up" to it))
            }
            val repsMax = v.optJSONObject("repsMax")
            EditorStepperRow(StudioText.t("Reps to"), repsMax?.optString("value") ?: "", repsMax) {
                editor.edit(editorEdit("repsMax", "up" to it))
            }
            val rir = v.optJSONObject("rir")
            EditorStepperRow(if (detailed) StudioText.t("Reps in reserve") else StudioText.t("In the tank"),
                             rir?.optString("value") ?: "", rir) { editor.edit(editorEdit("rir", "up" to it)) }
            if (detailed) {
                val percent = v.optJSONObject("percent")
                EditorStepperRow(StudioText.t("Of your max"), percent?.optString("value") ?: "", percent) {
                    editor.edit(editorEdit("percent", "up" to it))
                }
                TempoField(v.optString("tempo")) { editor.edit(editorEdit("tempo", "text" to it)) }
            }
        }
    }
}

/** iOS's tempo `TextField`: no capitals, numbers and punctuation, every change written through. */
@Composable
private fun TempoField(tempo: String, onChange: (String) -> Unit) {
    var text by remember(tempo) { mutableStateOf(tempo) }
    val colors = Forge.colors
    Box(Modifier.fillMaxWidth().heightIn(min = 44.dp).padding(horizontal = 16.dp, vertical = 10.dp),
        contentAlignment = Alignment.CenterStart) {
        if (text.isEmpty()) Text(StudioText.t("Tempo, e.g. 3-1-1"), style = Forge.type.body, color = colors.textTertiary)
        BasicTextField(text, { text = it; onChange(it) }, singleLine = true,
            textStyle = Forge.type.body.copy(color = colors.text), cursorBrush = SolidColor(studioTint("trainingAccent")),
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Ascii,
                capitalization = androidx.compose.ui.text.input.KeyboardCapitalization.None, autoCorrect = false),
            modifier = Modifier.fillMaxWidth())
    }
}
