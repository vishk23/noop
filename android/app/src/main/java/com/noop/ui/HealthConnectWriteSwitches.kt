package com.noop.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.noop.R
import com.noop.core.CoreHealthWrite

/**
 * One switch per kind of data NOOP writes to Health Connect, under the master switch, with the plain warning under
 * steps. The same list and the same starting positions as on the iPhone's Apple Health page.
 */
@Composable
internal fun HealthConnectWriteSwitches(kinds: List<CoreHealthWrite.Kind>, on: Set<String>, onSwitch: (String, Boolean) -> Unit) {
    Column(
        modifier = Modifier.fillMaxWidth().padding(start = 16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        kinds.forEach { kind ->
            val title = kind.titleRes() ?: return@forEach
            Column {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Text(
                        uiString(title), style = NoopType.subhead, color = Palette.textPrimary,
                        modifier = Modifier.weight(1f),
                    )
                    SelectorSwitch(checked = kind.id in on) { onSwitch(kind.id, it) }
                }
                kind.noteRes()?.let { Text(uiString(it), style = NoopType.footnote, color = Palette.textTertiary) }
            }
        }
        Text(uiString(R.string.health_connect_write_stays), style = NoopType.footnote, color = Palette.textTertiary)
    }
}

private fun CoreHealthWrite.Kind.titleRes(): Int? = when (id) {
    CoreHealthWrite.SLEEP -> R.string.health_connect_type_sleep
    CoreHealthWrite.HEART_RATE -> R.string.health_connect_type_heart_rate
    CoreHealthWrite.VITALS -> R.string.health_connect_write_vitals
    CoreHealthWrite.WORKOUTS -> R.string.health_connect_type_workouts
    CoreHealthWrite.WEIGHT -> R.string.health_connect_type_weight
    CoreHealthWrite.STEPS -> R.string.health_connect_type_steps
    else -> null
}

private fun CoreHealthWrite.Kind.noteRes(): Int? = when (id) {
    CoreHealthWrite.VITALS -> R.string.health_connect_write_vitals_detail
    CoreHealthWrite.STEPS -> R.string.health_connect_write_steps_note
    else -> null
}
