package com.noop.analytics

import kotlin.math.abs

/*
 * The dose cards' figures (journal plan 2026-12-07). The fit itself runs in the shared core's daily analysis pass
 * (`JournalInsights.doseResponse` over the stored `behaviourEffect` rows) and reaches Android through
 * `CoreJournal.dose`; these are only the values the cards draw. Analysis migration required: no.
 */

/** A dosed behaviour with a documented population prior; the raw string is the core's key. */
enum class DosedBehavior(val raw: String) {
    /** Alcoholic drinks, one standard drink per unit. */
    ALCOHOL("alcohol"),

    /** Caffeine, 100 mg per unit. */
    CAFFEINE("caffeine"),
}

/** One point on the personal dose-response curve: a dose level and the modelled change from the 0-dose anchor. */
data class DoseCurvePoint(val dose: Int, val outcomeDelta: Double)

/** A personal, prior-shrunk dose-response estimate for one dosed behaviour on one outcome. */
data class DoseResponse(
    val behavior: DosedBehavior,
    val outcome: String,
    /** The shrunk, clamped effect per one extra unit (signed). */
    val perUnit: Double,
    /** The wearer's own slope (signed), or null when there weren't enough spread-out pairs. */
    val userSlope: Double?,
    /** The population prior's per-unit slope this estimate shrank toward. */
    val priorSlope: Double,
    /** The shrinkage weight in [0, 1]. */
    val weight: Double,
    /** Number of (dose, next-day outcome) pairs behind the personal fit. */
    val nUser: Int,
    /** True while mostly prior. */
    val priorDominated: Boolean,
    /** True when the wearer's slope disagrees in sign with the prior. */
    val contradictsPrior: Boolean,
    val confidence: ScoreConfidence,
    /** Curve points for dose 0 to [MAX_DOSE]. */
    val curve: List<DoseCurvePoint>,
) {
    /** The signed change for going from [fromDose] to [toDose] units. */
    fun delta(fromDose: Int, toDose: Int): Double = (toDose - fromDose) * perUnit

    /** Plain-English read, honest about prior against yours (the iPhone's `DoseResponse.sentence`). */
    fun sentence(): String {
        val mag = Math.floor(abs(perUnit) * 10.0 + 0.5) / 10.0
        val dir = if (perUnit <= 0) "lower" else "higher"
        return when {
            priorDominated ->
                "Each extra unit typically lines up with about $mag $outcome $dir " +
                    " - typical patterns, not yet yours (n=$nUser)."
            contradictsPrior ->
                "In your data so far, this doesn't move your $outcome the way it typically " +
                    "does (n=$nUser)."
            else ->
                "Each extra unit tends to line up with about $mag $outcome $dir for you " +
                    "(n=$nUser)."
        }
    }

    companion object {
        /** The highest dose level the curve enumerates. */
        const val MAX_DOSE: Int = 3
    }
}
