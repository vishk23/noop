package com.noop.core

/**
 * Fork (DX23876), training plan phase 3 (Q54): the cycle phase as the shared core reads it (`CoreCycle.phase` over
 * `CyclePhaseEngine` and `CycleCurrentPhase` in NoopCore). Types only: the Kotlin classifier that used to stand in
 * when the core was missing is gone, so without the core's answer the phase is [Phase.UNAVAILABLE], never a second
 * method's guess. [Result.resolved] is the one phase every reader names (logged period first, then the measured
 * rise, then the engine): "period", "follicular", "shift" or "luteal".
 */
object CycleTypes {
    /** Standing awareness-only line shown on every cycle surface (legal/ethical framing). */
    const val awarenessLine =
        "For awareness only. Not a medical device, not contraception, not a substitute for professional care."

    enum class Phase(val raw: String) {
        FOLLICULAR("follicular"),
        PERI_OVULATORY("periOvulatory"),
        LUTEAL("luteal"),
        UNKNOWN("unknown"),
        LEARNING("learning"),
        /** Tracking is on but the core gave no phase. */
        UNAVAILABLE("unavailable"),
    }

    enum class Confidence(val raw: String) {
        LEARNING("learning"),
        BUILDING("building"),
        SOLID("solid"),
    }

    data class ShiftMarker(val day: String)

    data class NextPeriodWindow(val earliestDay: String, val latestDay: String)

    data class Result(
        val phase: Phase,
        val confidence: Confidence,
        val cycleDayLow: Int?,
        val cycleDayHigh: Int?,
        val cycleLengthDays: Int?,
        val nextPeriodWindow: NextPeriodWindow?,
        val shiftMarkers: List<ShiftMarker>,
        val note: String,
        /** The one resolved phase ("period", "follicular", "shift", "luteal"), null when nothing says one. */
        val resolved: String? = null,
        /** The cycle day counted from a logged start, when the resolved phase rests on one. */
        val resolvedCycleDay: Int? = null,
    )

    /** What tracking on with no core answer shows: no phase, no day, no window. */
    val unavailable = Result(Phase.UNAVAILABLE, Confidence.LEARNING, null, null, null, null, emptyList(), "")
}
