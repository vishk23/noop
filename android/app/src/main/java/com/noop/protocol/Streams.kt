package com.noop.protocol

/** Sensor-contact state carried by the standard BLE Heart Rate Measurement flags. */
enum class StandardHrContact(val storageValue: String) {
    UNSUPPORTED("unsupported"),
    SUPPORTED_NOT_DETECTED("supported_not_detected"),
    SUPPORTED_DETECTED("supported_detected"),

    ;

    companion object {
        fun fromMeasurementFlags(flags: Int): StandardHrContact = when {
            flags and 0x04 == 0 -> UNSUPPORTED
            flags and 0x02 == 0 -> SUPPORTED_NOT_DETECTED
            else -> SUPPORTED_DETECTED
        }

        fun fromStorageValue(value: String): StandardHrContact? = entries.firstOrNull {
            it.storageValue == value
        }
    }
}

/**
 * Decoded stream rows — the durable, compact local record produced from parsed frames.
 *
 * Ported from the Swift reference (Streams.swift). `ts` is wall-clock unix seconds throughout.
 * These are pure data carriers with no Android/Room dependency; the data layer maps them onto
 * Room entities (HrSample, RrInterval, EventRow, BatterySample) as needed.
 */

/** A heart-rate sample at wall-clock unix seconds [ts]. */
data class HrSample(val ts: Int, val bpm: Int)

/**
 * The sensor channel or transport that produced an R-R interval.
 *
 * WHOOP 5 exposes one beat train over several labelled transports. WHOOP 4 type-47 history uses code 8;
 * its standard BLE and legacy rows keep null.
 * An Oura ring has more than one optical channel: the green-quality tag (0x80) and the SpO2 tag (0x6E) both
 * decode to R-R and both were stored, so the table held roughly TWO complete copies of every night —
 * not duplicate rows to de-duplicate, but the SAME heartbeats measured twice. Labelling the channel is
 * what lets scoring read one copy while both stay on disk as each other's cross-check.
 *
 * [code] is the DURABLE, cross-platform storage value for `rrInterval.srcChannel` and must stay in
 * lockstep with Swift `RRSourceChannel` — it is written to SQLite and crosses the `.noopbak` boundary,
 * so it is a wire format, not an implementation detail. Never renumber a case; only append.
 */
enum class RrSourceChannel(val code: Int) {
    /**
     * Oura 0x80 `green_ibi_quality_event` — the green-LED beat train, gated on the ring's own
     * `quality == 1` flag and a 300-2000 ms physiological window, running the whole night.
     */
    GREEN_QUALITY(1),

    /**
     * Oura 0x6E `spo2_ibi_and_amplitude_event` — the SpO2/red-channel beat train, on an 8 ms
     * quantisation grid with no quality gate, and present ONLY while SpO2 measurement is running.
     */
    SPO2_IBI(2),

    /** Oura 0x60 `ibi_and_amplitude_event` — the bit-packed IBI+amplitude family. */
    IBI_AMPLITUDE(3),

    /**
     * Oura 0x44 `ibi_event` — the SAME bit-packed layout family as 0x60, decoded by the same routine,
     * but a DIFFERENT tag on the wire.
     *
     * Split out (#1071 follow-up) because both tags used to stamp [IBI_AMPLITUDE], which made them
     * indistinguishable once stored: a capture showing that channel over-covering its own wall-clock
     * could not say whether one tag repeats beats or two tags report the same beats to each other. That
     * is the question the channel choice for scoring rests on, and no stored night could answer it.
     * Labelling only — both are read exactly as before.
     */
    IBI_BARE(4),
    /** WHOOP 5 v18 history, converted from wire ticks to milliseconds. */
    WHOOP5_HISTORICAL(5),
    /** WHOOP 5 type-40 live transport, converted from wire ticks to milliseconds. */
    WHOOP5_REALTIME(6),
    /** WHOOP 5 standard BLE 0x2A37, already converted to milliseconds. */
    WHOOP5_STANDARD(7),
    /** WHOOP 4.0 type-47 historical stream, distinguished from its unlabelled live BLE feed. */
    WHOOP4_HISTORICAL(8),
    /** WHOOP 4.0 type-40 realtime RR, timestamped from its record clock. */
    WHOOP4_REALTIME(9),
    /** WHOOP 4.0 standard BLE 0x2A37 RR, timestamped on notification receipt. */
    WHOOP4_STANDARD(10),
    ;

    val isWhoop5Transport: Boolean get() = code in 5..7

    /** The ring's beat trains (0x80, 0x6E, 0x60, 0x44), as opposed to a WHOOP transport. */
    val isOura: Boolean get() = code in 1..4

    companion object {
        /** The channel with this durable storage [code], or null for an unknown/absent one. */
        fun fromCode(code: Int?): RrSourceChannel? = entries.firstOrNull { it.code == code }
    }
}

/**
 * A single beat-to-beat R-R interval (ms) at wall-clock unix seconds [ts].
 *
 * [srcChannel] is the sensor channel that measured this beat, or null when the source does not
 * distinguish one (every WHOOP row, and every row written before the column existed). See
 * [RrSourceChannel].
 */
data class RrInterval(val ts: Int, val rrMs: Int, val srcChannel: RrSourceChannel? = null)

/**
 * A raw-ADC SpO2 sample at wall-clock unix seconds [ts]. Mirrors the Room `Spo2Sample` (red/ir)
 * and the Swift `SpO2Sample(red:ir:unit:)` shape so [StreamPersistence.toBatch] is a 1:1 widen.
 * Historically only the type-47 historical-offload path produced these; the live carrier now also
 * carries them so a single-value optical source (the Oura ring exposes ONE combined SpO2 reading,
 * not separate red/ir channels) can flow live. Such a source puts its raw value in [red] and
 * leaves [ir] at 0 (an unread channel, never a fabricated second reading).
 *
 * [unit] preserves the decoder's own scale tag (e.g. "raw_adc"/"raw"/"dc_raw") so a downstream
 * reader never assumes a percentage. This mirrors the unit fidelity the Swift `SpO2Sample` carries,
 * so the unit is not silently dropped on the Kotlin side at the carrier level. (The Room `Spo2Sample`
 * entity has no unit column yet; the carrier-level tag documents the convention until a migration
 * adds one.)
 */
data class Spo2Sample(val ts: Int, val red: Int, val ir: Int, val unit: String = "raw_adc")

/**
 * A skin-temperature sample at wall-clock unix seconds [ts]. Mirrors the Room `SkinTempSample` and
 * the Swift `SkinTempSample(raw:unit:)` shape.
 *
 * UNIT CONVENTION: [raw] is a device-native register value whose °C scale is FAMILY-SPECIFIC (#938) —
 * the 5/MG v18 @73 field is CENTI-degrees C (°C = raw / 100), but the WHOOP 4.0 v24 @72 field is a RAW
 * ADC on a different scale. The analytics reader (AnalyticsEngine / wornNightlySkinTempC, both platforms)
 * converts via [skinTempCelsius], which branches on [DeviceFamily]; running the 4.0 raw through /100 read
 * every worn night ~8 °C, below the 28 °C worn gate (issue #938). The live Oura path stores celsius * 100
 * (the 5/MG centidegree convention), so its raw decodes identically on Android and macOS. [unit] carries a
 * scale tag ("raw_adc") so the scale is never silently assumed. (The Room entity has no unit column yet;
 * this carrier-level tag plus this comment document the convention until a migration adds one.)
 */
data class SkinTempSample(val ts: Int, val raw: Int, val unit: String = "raw_adc")

/**
 * A respiration sample at wall-clock unix seconds [ts]. Mirrors the Room `RespSample` and the Swift
 * `RespSample(ts:raw:unit:)` shape.
 *
 * UNIT CONVENTION, and it is not one convention: [raw] is a WHOOP 4.0's raw respiration ADC WAVEFORM
 * sample (`resp_rate_raw@47`, ~1 Hz, `raw_adc`) — the signal the stager runs a peak detector over — OR,
 * for an Oura ring, that ring's own already-computed per-window RATE in MILLI-breaths-per-minute
 * (`0x6A breath`, one value per ~296 s, `milli_bpm`). Two physical quantities in one table, told apart
 * by the row's OWNER: `com.noop.data.OuraRespScale` is the single place that conversion and the
 * accompanying scoring refusal live. [unit] carries the scale tag for fidelity; as with SkinTempSample
 * the Room entity has no unit column, so the deviceId is the durable discriminator.
 */
data class RespSample(val ts: Int, val raw: Int, val unit: String = "raw_adc")

/**
 * WHOOP 4.0 (v24) skin-temp constants (#938). Kept in lockstep with the Swift `Whoop4SkinTemp`.
 */
object Whoop4SkinTemp {
    /** The `@76` decidegree value of a typical worn nocturnal wrist (33.0 °C). Kept as the default
     *  `anchorRaw` of [skinTempCelsius], which no longer uses it for the 4.0 (see there). */
    const val ANCHOR_RAW: Double = 330.0

    /** The temperature [ANCHOR_RAW] stands for (°C). */
    const val ANCHOR_CELSIUS: Double = 33.0

    // ── Plausible band of the `@76` register ────────────────────────────────────────────────────────
    // Samples outside it never enter a nightly mean or the anchor median. The band also keeps samples
    // banked under the OLD mapping out of every computation: those were `@72` counts (no-contact floor
    // ~509, worn 760–1600, saturation 2047), all above [WORN_MAX_RAW], so a store holding both kinds never
    // averages them.

    /** Lower bound of the plausible `@76` band (20.0 °C). Off-wrist room readings near it are removed by
     *  the worn (valid-HR) match and the 28 °C worn gate downstream, not by this bound. */
    const val WORN_MIN_RAW: Int = 200

    /** Upper bound of the plausible `@76` band (45.0 °C). Every `@72` count banked before this change
     *  (≥ ~509) lies above it. */
    const val WORN_MAX_RAW: Int = 450

    /** Minimum in-band samples before [deviceAnchorRaw] reports a median. */
    const val MIN_ANCHOR_SAMPLES: Int = 100

    /** Median of the in-band raws across the caller's scan window, or null when fewer than
     *  [MIN_ANCHOR_SAMPLES] in-band samples exist. With the decidegree register this is the device's worn
     *  median temperature ×10. It no longer changes the conversion ([skinTempCelsius] ignores `anchorRaw`
     *  for the 4.0); callers still log it as a diagnostic. (#938) */
    fun deviceAnchorRaw(raws: List<Int>): Double? {
        val inBand = raws.filter { it in WORN_MIN_RAW..WORN_MAX_RAW }.sorted()
        if (inBand.size < MIN_ANCHOR_SAMPLES) return null
        val n = inBand.size
        return if (n % 2 == 1) inBand[n / 2].toDouble()
        else (inBand[n / 2 - 1] + inBand[n / 2]) / 2.0
    }
}

/**
 * Convert a raw `skin_temp_raw` register value to °C, DEVICE-FAMILY-AWARE (#938).
 *
 * The two families bank skin temp on DIFFERENT scales: a CENTIDEGREE register on the 5/MG (v18 @73), a
 * DECIDEGREE register on the WHOOP 4.0 (v24 @76).
 *
 * - [DeviceFamily.WHOOP5]: `raw / 100`. PROVEN on real 5/MG captures (Whoop5HistoricalTests: worn 3057 =
 *   30.6 °C, off-wrist 2247 = 22.5 °C). Unchanged.
 *
 * - [DeviceFamily.WHOOP4]: `raw / 10`, read from v24 @76. The 4.0 path used to read @72 through a
 *   per-device anchor with a provisional slope; @72 is not a temperature (most volatile value in the
 *   record block, saturates at 2047, two straps ~500 counts apart while worn, #938). @76 reads ~335–343
 *   worn overnight, ~230 off the body in a ~21.5 °C room, and tracks the strap's whole-degree temperature
 *   at @19 (r 0.97–0.98). Absolute accuracy is not checked against a thermometer: APPROXIMATE.
 *
 *   [anchorRaw] is accepted for source compatibility and IGNORED for the 4.0, as it always was for the
 *   5/MG. Kept in lockstep with the Swift `skinTempCelsius(raw:family:anchorRaw:)`.
 */
@Suppress("UNUSED_PARAMETER")
fun skinTempCelsius(
    raw: Int,
    family: DeviceFamily,
    anchorRaw: Double = Whoop4SkinTemp.ANCHOR_RAW,
): Double = when (family) {
    DeviceFamily.WHOOP5 -> raw / 100.0
    DeviceFamily.WHOOP4 -> raw / 10.0
}

/**
 * A device event. [ts] is real RTC unix seconds (already wall-clock, never offset). [kind] is the
 * event label (e.g. "BATTERY_LEVEL(3)", "WRIST_OFF(10)"); [payload] carries any extra decoded
 * fields with `event`/`event_timestamp` removed.
 */
data class WhoopEvent(val ts: Int, val kind: String, val payload: Map<String, Any?>)

/**
 * #324 diagnostic record: a strap RTC-STATE event (RTC_LOST / BOOT / SET_RTC) that the #547 plausibility
 * gate dropped for an implausible own-timestamp. [rawTs] is the event's OWN dated value (unix seconds) - on
 * a future-dated strap this is the bad epoch the RTC jumped to, the single most useful signal for #324.
 * Mirrors the Swift `DroppedRtcEvent`.
 */
data class DroppedRtcEvent(val kind: String, val rawTs: Long) {
    companion object {
        /**
         * The RTC-state event kinds worth capturing when dropped. Kinds are formatted "NAME(n)" (e.g.
         * "RTC_LOST(13)"), matched by prefix - "BOOT" covers both BOOT and BOOT_REPORT.
         */
        fun isRtcStateKind(kind: String): Boolean =
            kind.startsWith("RTC_LOST") || kind.startsWith("SET_RTC") || kind.startsWith("BOOT")
    }
}

/**
 * A battery reading. [ts] is event RTC for BATTERY_LEVEL events, else the wall-clock reference.
 * [charging] is a real Boolean only when the frame reported it (BATTERY_LEVEL events); `null`
 * otherwise (command responses).
 */
data class BatterySample(
    val ts: Int,
    val soc: Double?,
    val mv: Int?,
    val charging: Boolean? = null,
)

/** The bundle of decoded series extracted from a batch of parsed frames. */
data class Streams(
    val hr: MutableList<HrSample> = mutableListOf(),
    val rr: MutableList<RrInterval> = mutableListOf(),
    val events: MutableList<WhoopEvent> = mutableListOf(),
    val battery: MutableList<BatterySample> = mutableListOf(),
    // spo2/skinTemp default empty so every existing WHOOP-path constructor/extractStreams call site is
    // unchanged; only a source that decodes these biometric signals live (the Oura ring) populates them.
    val spo2: MutableList<Spo2Sample> = mutableListOf(),
    val skinTemp: MutableList<SkinTempSample> = mutableListOf(),
    // Same reasoning as spo2/skinTemp above: empty for every WHOOP live batch (a WHOOP's respiration
    // rows arrive on the historical-offload path, which builds a StreamBatch directly), populated only
    // by a live source that decodes a respiration value itself — today the Oura ring's 0x6A `breath`
    // (see `OuraStreamMapping`, and `OuraRespScale` for the scale it is stored at).
    val resp: MutableList<RespSample> = mutableListOf(),
) {
    companion object {
        val EMPTY: Streams get() = Streams()
    }
}

/**
 * Map a device-epoch timestamp to wall-clock unix seconds via a pure linear offset.
 * Assumes strap clock and wall clock tick at the same rate (no skew/drift). Port of `_to_wall`.
 */
private fun toWall(deviceTs: Int?, deviceClockRef: Int, wallClockRef: Int): Int? {
    if (deviceTs == null) return null
    return wallClockRef + (deviceTs - deviceClockRef)
}

/**
 * Turn parsed frames into datastore rows. Port of `interpreter.extract_streams`.
 *
 * HR/R-R are taken ONLY from REALTIME_DATA (type 40). REALTIME_RAW_DATA (type 43) also carries an
 * HR byte but streams alongside type-40 during raw collection, so routing both would double-count
 * HR for the same instants. Frames whose full integrity verdict is negative are skipped — that is
 * the header checksum, the payload CRC32 and the structural length together, not the payload CRC
 * alone.
 *
 * Swift twin: `extractStreams`. Adding `family` changed the arity on both sides at once, which
 * unpaired them in the ledger even though they moved together.
 */
fun extractStreams(parsed: List<ParsedFrame>, deviceClockRef: Int, wallClockRef: Int,
                   family: DeviceFamily? = null): Streams {
    val out = Streams()
    for (r in parsed) {
        if (!r.ok) continue
        val p = r.parsed
        when (r.typeName) {
            "REALTIME_DATA" -> {
                val ts = toWall(p.intOrNull("timestamp"), deviceClockRef, wallClockRef)
                if (ts != null) {
                    p.intOrNull("heart_rate")?.let { bpm -> out.hr.add(HrSample(ts, bpm)) }
                    // Drop RR rows when timestamp is absent (a ts-less RR row is unstorable).
                    p.intArrayOrNull("rr_intervals")?.let { rrs ->
                        val source = RrSourceChannel.fromCode(p.intOrNull("rr_source_channel"))
                            ?: if (family == DeviceFamily.WHOOP4) RrSourceChannel.WHOOP4_REALTIME else null
                        for (rr in rrs) out.rr.add(RrInterval(ts, rr, source))
                    }
                }
            }

            "EVENT" -> {
                // EVENT timestamps are real RTC unix seconds — already wall-clock, NOT offset.
                val ts = p.intOrNull("event_timestamp") ?: continue
                val kind = p.stringOrNull("event") ?: ""
                // BATTERY_LEVEL events (~every 8 min) carry SoC/mV/charging → the DENSE series.
                if (kind.startsWith("BATTERY_LEVEL")) appendBattery(out, ts, p)
                val payload = p.toMutableMap()
                payload.remove("event")
                payload.remove("event_timestamp")
                out.events.add(WhoopEvent(ts, kind, payload))
            }

            "COMMAND_RESPONSE" -> {
                // No device timestamp on COMMAND_RESPONSE → stamp battery at wallClockRef.
                appendBattery(out, wallClockRef, p)
            }

            else -> Unit
        }
    }
    return out
}

/**
 * Append a [BatterySample] from a parsed frame's `battery_pct`/`battery_mV`/`battery_charging`
 * fields (no-op when neither soc nor mv is present). `charging` is a real Boolean only when the
 * frame reported it (BATTERY_LEVEL events); command responses leave it null.
 */
internal fun appendBattery(out: Streams, ts: Int, p: Map<String, Any?>) {
    val soc = p.doubleOrNull("battery_pct")
    val mv = p.intOrNull("battery_mV")
    if (soc == null && mv == null) return
    val charging = p.intOrNull("battery_charging")?.let { it != 0 }
    out.battery.add(BatterySample(ts = ts, soc = soc, mv = mv, charging = charging))
}

// MARK: - Heterogeneous parsed-map accessors (mirror Swift's ParsedValue.intValue/etc.)

internal fun Map<String, Any?>.intOrNull(key: String): Int? = when (val v = this[key]) {
    is Int -> v
    is Long -> v.toInt()
    else -> null
}

/**
 * Read a parsed-map value in the LONG (unsigned-u32-safe) domain. Use this, never [intOrNull], for a
 * field the decoder read with an unsigned u32 reader: [intOrNull]'s `is Long -> v.toInt()` branch
 * narrows to Kotlin's 32-bit Int, which sends any value with bit 31 set negative and re-opens the
 * cross-platform split against Swift's 64-bit Int. Swift needs no analogue — its `intValue` is
 * already 64-bit, which is exactly why the divergence is Android-only.
 */
internal fun Map<String, Any?>.longOrNull(key: String): Long? = when (val v = this[key]) {
    is Long -> v
    is Int -> v.toLong()
    else -> null
}

internal fun Map<String, Any?>.doubleOrNull(key: String): Double? = when (val v = this[key]) {
    is Double -> v
    is Int -> v.toDouble()
    is Long -> v.toDouble()
    else -> null
}

internal fun Map<String, Any?>.stringOrNull(key: String): String? = this[key] as? String

@Suppress("UNCHECKED_CAST")
internal fun Map<String, Any?>.intArrayOrNull(key: String): List<Int>? = this[key] as? List<Int>
