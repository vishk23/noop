package com.noop.ui.forge

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Bedtime
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.noop.core.CoreShadow
import com.noop.core.SwiftCore
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject

/** The card's words, as the core worded them (`SimilarNightsText`). */
internal data class SimilarNightsWords(val title: String, val summary: String, val evening: String?, val footnote: String)

/** "Nights like this one" for the night that ended on [day] (core op `sleep.similarNights`); null until there is
 *  enough history (sixty days, eight good neighbours). */
internal fun similarNights(context: android.content.Context, day: String): SimilarNightsWords? {
    val args = JSONObject().put("day", day).put("lang", CoreShadow.languageTag(context))
    return parseSimilarNights(SwiftCore.call("sleep.similarNights", args.toString()))
}

/** The core's answer as the card's words: null for "null", a broken answer or one without words. */
internal fun parseSimilarNights(raw: String?): SimilarNightsWords? {
    if (raw == null) return null
    val o = runCatching { JSONObject(raw) }.getOrNull() ?: return null
    val w = o.optJSONObject("words") ?: return null
    val title = w.optString("title").takeIf { it.isNotEmpty() } ?: return null
    return SimilarNightsWords(title, w.optString("summary"),
                              if (w.isNull("evening") || !w.has("evening")) null else w.optString("evening"),
                              w.optString("footnote"))
}

/**
 * "Nights like this one" on the sleep page (iOS `ForgeSimilarNightsCard`): the wearer's own most similar nights, the
 * Charge that followed and what the journal said the evening before. Draws nothing until the core has enough to count.
 */
@Composable
internal fun ForgeSimilarNightsCard(day: String) {
    val context = LocalContext.current
    // Read again after a rescore, an edited night or a journal answer, as iOS keys on `refreshSeq`.
    val revision by com.noop.core.CoreShadow.dataRevision.collectAsState()
    val words by produceState<SimilarNightsWords?>(null, day, revision) {
        value = withContext(Dispatchers.IO) { runCatching { similarNights(context, day) }.getOrNull() }
    }
    val w = words ?: return
    ForgeCard(modifier = Modifier.fillMaxWidth()) {
        androidx.compose.foundation.layout.Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Rounded.Bedtime, contentDescription = null, tint = Forge.colors.rest,
                     modifier = Modifier.size(20.dp))
                Spacer(Modifier.width(8.dp))
                Text(w.title, style = Forge.type.headline, color = Forge.colors.text,
                     modifier = Modifier.semantics { heading() })
            }
            Text(w.summary, style = Forge.type.body, color = Forge.colors.text)
            w.evening?.let { Text(it, style = Forge.type.body, color = Forge.colors.text) }
            Text(w.footnote, style = Forge.type.caption, color = Forge.colors.textSecondary)
        }
    }
}
