package com.noop.analytics


/**
 * V5HealthSignals — puts the Health hub's skin-temp suite together for one analytics pass. Since training plan phase 3
 * (Q54, Q70, Q76) the cycle phase and the illness heads-up are the shared core's (`CoreCycle.phase` and
 * `CoreIllness.read`, the readings the iPhone runs); the Kotlin cycle classifier and the Kotlin illness z-scores are
 * gone. What stays here is the body clock, which is fitted from the activity bins the caller pools.
 *
 * NON-CLINICAL: every output is an approximation about the user's own series — never a diagnosis. Cycle awareness is
 * OPT-IN: [Snapshot.cycle] is null while tracking is off, and [com.noop.core.CycleTypes.unavailable] when tracking
 * is on and the core has no phase.
 */
object V5HealthSignals {

    /** The published results for the Health hub's skin-temp suite, all already decided. */
    data class Snapshot(
        val cycle: com.noop.core.CycleTypes.Result?,
        val bodyClock: CircadianEngine.PhaseEstimate?,
        val illness: IllnessSignalEngine.Result,
        /**
         * Parallel Mahalanobis illness-distance read, on the SAME illness-ward z-vector as [illness] but NEVER
         * gating the alert. Null when the core gave no reading.
         */
        val illnessDistance: IllnessDistance.Result?,
        /** True once an HRV or resting-HR baseline can honestly gate an illness heads-up. */
        val baselineTrusted: Boolean,
        /** True when the heads-up is lower because the wearer's own cycle rise explains it (Q70). */
        val illnessCycleAdjusted: Boolean = false,
    )

    /** The heads-up while the core has no reading: quiet, still learning. */
    private val learningIllness = IllnessSignalEngine.Result(
        score = 0.0, level = IllnessSignalEngine.Level.QUIET, firedSignals = emptyList(), suppressedBy = emptyList(),
        signalCount = 0, copy = "Still learning your baseline - keeping an eye out.")

    /**
     * The snapshot from the core's [cycle] phase and [illness] reading, plus the body clock fitted here from
     * [activityBins] (the same activity proxy the iPhone pools).
     */
    fun evaluate(
        cycle: com.noop.core.CycleTypes.Result?,
        illness: com.noop.core.CoreIllness.Output?,
        habitualWakeHour: Double = 7.0,
        activityBins: List<CircadianEngine.ActivityBin> = emptyList(),
        daysObserved: Int = 0,
    ): Snapshot {
        // Body clock (#852): under six populated hours is too thin to fit, so it stays null.
        val bodyClock: CircadianEngine.PhaseEstimate? =
            if (activityBins.size >= MIN_CIRCADIAN_BINS) {
                CircadianEngine.estimatePhase(activityBins, daysObserved, habitualWakeHour)
            } else {
                null
            }
        return Snapshot(cycle = cycle, bodyClock = bodyClock, illness = illness?.result ?: learningIllness,
                        illnessDistance = illness?.distance, baselineTrusted = illness?.baselineTrusted ?: false,
                        illnessCycleAdjusted = illness?.cycleAdjusted ?: false)
    }

    /** Populated local hours needed before a cosinor fit is worth attempting. Mirrors the Swift
     *  twin's `guard bins.count >= 6` in AppModel.computeCircadianPhase. */
    internal const val MIN_CIRCADIAN_BINS = 6
}
