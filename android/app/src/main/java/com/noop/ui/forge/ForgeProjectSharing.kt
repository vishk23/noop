package com.noop.ui.forge

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import com.noop.R
import com.noop.core.SwiftCore
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject

/**
 * The switch over everything this app sends, as every screen reads it. One object, so a switch thrown on one page
 * is thrown on all of them. The value itself is the core's (`project.sharing`). The Apple twin has the same name.
 */
internal object ProjectSharingState {
    /** Until the core has answered this is on, which is also its default, so nobody sees a warning that is untrue. */
    var isOn by mutableStateOf(true)
        private set

    /** The pop-up comes once per start of the app. The card stays for as long as the switch is off. */
    var hasAsked = false

    suspend fun read() {
        isOn = answer("{}")
    }

    suspend fun set(on: Boolean) {
        isOn = on
        isOn = answer(JSONObject().put("on", on).toString())
    }

    private suspend fun answer(args: String): Boolean = runCatching {
        JSONObject(withContext(Dispatchers.IO) { SwiftCore.call("project.sharing", args) } ?: "").optBoolean("on", true)
    }.getOrDefault(true)
}

/** On every page that sends: what is off, why, and the way to turn it on right there. Draws nothing while it is on. */
@Composable
internal fun ProjectSharingOffCard() {
    val scope = rememberCoroutineScope()
    LaunchedEffect(Unit) { ProjectSharingState.read() }
    if (ProjectSharingState.isOn) return
    SectionHeader(stringResource(R.string.project_report_switched_off_title))
    ForgeCard(Modifier.fillMaxWidth(), radius = ForgeMetrics.groupedRadius) {
        Text(stringResource(R.string.project_report_switched_off_body), style = Forge.type.body,
             color = Forge.colors.textSecondary)
        Row(
            Modifier.fillMaxWidth().heightIn(min = ForgeMetrics.minHitTarget)
                .clickable(role = Role.Button) { scope.launch { ProjectSharingState.set(true) } },
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(stringResource(R.string.food_reminder_turn_on), style = Forge.type.body, color = Forge.colors.accent)
        }
    }
}

/** Says once, on the way in, that sending is off, so nobody looks for a button that cannot work. */
@Composable
internal fun ProjectSharingAsk() {
    val scope = rememberCoroutineScope()
    var asking by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        ProjectSharingState.read()
        if (!ProjectSharingState.isOn && !ProjectSharingState.hasAsked) {
            ProjectSharingState.hasAsked = true
            asking = true
        }
    }
    if (!asking) return
    AlertDialog(
        onDismissRequest = { asking = false },
        title = { Text(stringResource(R.string.project_report_switched_off_title)) },
        text = { Text(stringResource(R.string.project_report_switched_off_body)) },
        confirmButton = {
            TextButton(onClick = { asking = false; scope.launch { ProjectSharingState.set(true) } }) {
                Text(stringResource(R.string.food_reminder_turn_on))
            }
        },
        dismissButton = {
            TextButton(onClick = { asking = false }) { Text(stringResource(R.string.forge_ecg_not_now)) }
        },
    )
}
