package com.noop.ui

import com.noop.R
import com.noop.testcentre.TestDomain

/**
 * The Test Centre's words in the reader's language (DX23876/noop#68). The registry, the readouts and the report stay
 * canonical English, because the report is read by whoever fixes the fault; only the screen translates, by looking the
 * canonical text up here. Text with no entry (a measured value, a technical token) is shown as it is.
 */
internal object TestCentreText {
    data class Words(val res: Int, val arg: String? = null)

    val titles: Map<TestDomain, Int> = mapOf(
        TestDomain.SLEEP to R.string.tc_title_sleep,
        TestDomain.CONNECTION to R.string.tc_title_connection,
        TestDomain.WORKOUTS to R.string.tc_title_workouts,
        TestDomain.DISPLAY to R.string.tc_title_display,
        TestDomain.IMPORT to R.string.tc_title_import,
        TestDomain.STEPS to R.string.tc_title_steps,
        TestDomain.BATTERY to R.string.tc_title_battery,
        TestDomain.RECOVERY to R.string.tc_title_recovery,
        TestDomain.HRV to R.string.tc_title_hrv,
    )
    val blurbs: Map<TestDomain, Int> = mapOf(
        TestDomain.SLEEP to R.string.tc_blurb_sleep,
        TestDomain.CONNECTION to R.string.tc_blurb_connection,
        TestDomain.WORKOUTS to R.string.tc_blurb_workouts,
        TestDomain.DISPLAY to R.string.tc_blurb_display,
        TestDomain.IMPORT to R.string.tc_blurb_import,
        TestDomain.STEPS to R.string.tc_blurb_steps,
        TestDomain.BATTERY to R.string.tc_blurb_battery,
        TestDomain.RECOVERY to R.string.tc_blurb_recovery,
        TestDomain.HRV to R.string.tc_blurb_hrv,
    )
    val labels: Map<String, Int> = mapOf(
        "hrDensityNow" to R.string.tc_label_hr_density,
        "gravityCoverageNow" to R.string.tc_label_gravity,
        "lastNightGateFired" to R.string.tc_label_gate,
        "connectionUptime" to R.string.tc_label_uptime,
        "reconnectCount" to R.string.tc_label_reconnects,
        "lastOffloadResult" to R.string.tc_label_offload,
        "lastSessionSummary" to R.string.tc_label_session,
        "deviceMetricsNow" to R.string.tc_label_device,
        "lastImportSummary" to R.string.tc_label_import,
        "stepsToday" to R.string.tc_label_steps,
        "calibrationState" to R.string.tc_label_calibration,
        "currentSoc" to R.string.tc_label_soc,
        "estimateDaysLeft" to R.string.tc_label_days_left,
        "slopeSource" to R.string.tc_label_slope,
        "lastChargeBreakdown" to R.string.tc_label_charge,
        "lastHrvComputation" to R.string.tc_label_hrv,
    )
    val placeholders: Map<String, Int> = mapOf(
        "no live HR yet" to R.string.tc_none_hr,
        "no live gravity yet" to R.string.tc_none_gravity,
        "no night yet" to R.string.tc_none_night,
        "not connected" to R.string.tc_none_connected,
        "no offload yet" to R.string.tc_none_offload,
        "no session yet" to R.string.tc_none_session,
        "no import yet" to R.string.tc_none_import,
        "no estimate yet" to R.string.tc_none_estimate,
        "no calibration yet" to R.string.tc_none_calibration,
        "no night scored yet" to R.string.tc_none_scored,
        "no reading yet" to R.string.tc_none_reading,
        "reading..." to R.string.tc_none_device,
    )

    private val capturing = Regex("Capturing (\\d+) of (\\d+) (nights|days)")

    /** The row's status line: the state, or how many nights or days are captured. Null for anything else. */
    fun status(canonical: String): Triple<Int, Int?, Int?>? = when (canonical) {
        "Off" -> Triple(R.string.tc_status_off, null, null)
        "On" -> Triple(R.string.tc_status_on, null, null)
        else -> capturing.matchEntire(canonical)?.destructured?.let { (k, n, unit) ->
            Triple(if (unit == "nights") R.string.tc_status_nights else R.string.tc_status_days, k.toInt(), n.toInt())
        }
    }

    private val imuExact = mapOf(
        "Not started" to R.string.tc_imu_not_started,
        "Band not connected / command channel not ready" to R.string.tc_imu_no_strap,
        "IMU requested; waiting for packets" to R.string.tc_imu_requested,
        "Stopped; accepting history repair" to R.string.tc_imu_stopped,
    )
    private val imuPrefixed = listOf(
        "Realtime IMU unsupported for connected family: " to R.string.tc_imu_unsupported,
        "Receiving IMU packet type " to R.string.tc_imu_receiving,
        "Write failed: " to R.string.tc_imu_write_failed,
    )

    /** The collector's note about live IMU data, from the client's canonical note. Null when it is not one of them. */
    fun imuNote(note: String): Words? = imuExact[note]?.let { Words(it) }
        ?: imuPrefixed.firstOrNull { note.startsWith(it.first) }?.let { Words(it.second, note.removePrefix(it.first)) }
}
