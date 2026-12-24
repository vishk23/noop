package com.noop.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import com.noop.R

/**
 * Fork (DX23876), Android without Room: shown once while the core adopts an earlier build's Room store
 * (`CoreRoomAdoption`); the app restarts when it is done.
 */
@Composable
fun DataUpdateScreen(startupOnly: Boolean = false) {
    Column(
        modifier = Modifier.fillMaxSize().background(Palette.surfaceBase).padding(Metrics.screenPadding),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        CircularProgressIndicator(color = Palette.accent)
        Spacer(Modifier.height(Metrics.screenPadding))
        // An ordinary slow start says only that the app is opening: the history move's words ("this happens once")
        // belong to the one start that moves it.
        if (startupOnly) {
            Text(stringResource(R.string.forge_startup_opening), style = NoopType.subhead,
                 color = Palette.textSecondary, textAlign = TextAlign.Center)
        } else {
            Text(stringResource(R.string.forge_data_update_title), style = NoopType.headline,
                 color = Palette.textPrimary, textAlign = TextAlign.Center)
            Spacer(Modifier.height(Metrics.gap))
            Text(stringResource(R.string.forge_data_update_body), style = NoopType.subhead,
                 color = Palette.textSecondary, textAlign = TextAlign.Center)
        }
    }
}

/**
 * The screen over the app while the core's store migrates a long way (the first launch after an update that copies
 * the raw streams, about ten minutes on a phone), as iOS's `StoreMigrationOverlay`: the percent the core reports
 * (`storage.migration`), that it happens once, and the display kept awake meanwhile. Asks twice a second until the
 * first store open of this process has finished, then stops asking. A short migration never shows.
 */
@Composable
fun StoreMigrationOverlay() {
    var state by remember { mutableStateOf<MigrationState?>(null) }
    LaunchedEffect(Unit) {
        while (true) {
            val next = withContext(Dispatchers.IO) { MigrationState.read() }
            state = next
            if (next == null || next.settled) break
            delay(500)
        }
    }
    val shown = state?.takeIf { it.showing } ?: return
    val view = LocalView.current
    DisposableEffect(Unit) {
        view.keepScreenOn = true
        onDispose { view.keepScreenOn = false }
    }
    Column(
        modifier = Modifier.fillMaxSize().background(Palette.surfaceBase)
            .pointerInput(Unit) { awaitPointerEventScope { while (true) awaitPointerEvent() } }
            .padding(horizontal = 32.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        val label = stringResource(R.string.forge_data_update_title)
        val percent = stringResource(R.string.forge_migration_percent, shown.percent)
        Box(Modifier.size(150.dp).semantics(mergeDescendants = true) { contentDescription = label; stateDescription = percent },
            contentAlignment = Alignment.Center) {
            CircularProgressIndicator(progress = { shown.fraction.toFloat() }, modifier = Modifier.fillMaxSize(),
                                      color = Palette.accent, trackColor = Palette.surfaceRaised, strokeWidth = 10.dp,
                                      strokeCap = StrokeCap.Round)
            Text(percent, style = NoopType.title1, color = Palette.textPrimary)
        }
        Spacer(Modifier.height(20.dp))
        Text(label, style = NoopType.headline, color = Palette.textPrimary, textAlign = TextAlign.Center)
        Spacer(Modifier.height(10.dp))
        Text(stringResource(R.string.forge_migration_body), style = NoopType.subhead,
             color = Palette.textSecondary, textAlign = TextAlign.Center)
        Spacer(Modifier.height(8.dp))
        Text(stringResource(R.string.forge_migration_keep_open), style = NoopType.subhead,
             color = Palette.textSecondary, textAlign = TextAlign.Center)
        Spacer(Modifier.height(16.dp))
        Text(stringResource(R.string.forge_migration_safe), style = NoopType.caption,
             color = Palette.textTertiary, textAlign = TextAlign.Center)
    }
}

/** One answer of `storage.migration`. */
private data class MigrationState(val showing: Boolean, val percent: Int, val fraction: Double, val settled: Boolean) {
    companion object {
        /** Null when the core is not there or answers nothing readable: then there is nothing to wait for. */
        fun read(): MigrationState? = runCatching {
            val json = org.json.JSONObject(com.noop.core.SwiftCore.call("storage.migration", "{}") ?: return null)
            if (json.has("error")) return null
            MigrationState(json.optBoolean("showing"), json.optInt("percent"), json.optDouble("fraction", 0.0),
                           json.optBoolean("settled", true))
        }.getOrNull()
    }
}
