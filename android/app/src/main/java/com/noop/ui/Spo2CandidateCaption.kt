package com.noop.ui

import com.noop.R

/**
 * The caption under a blood oxygen value that came from the strap's own nightly candidate rather than an
 * import: a 5.0/MG reports real saturation ("from the strap"), a WHOOP 4.0's candidate (#2945, Lab only)
 * is "unconfirmed". Twin of iOS `PuffinExperiment.spo2CandidateCaption`. [activeIsWhoop4] follows the
 * registry's active strap (set by `AppViewModel`).
 */
internal object Spo2CandidateCaption {
    @Volatile var activeIsWhoop4: Boolean = false

    val res: Int get() = if (activeIsWhoop4) R.string.spo2_whoop4_unconfirmed_caption else R.string.spo2_strap_estimate_caption
}
