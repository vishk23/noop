package com.noop.protocol

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * WHOOP MG ECG ("Labrador") decode + command construction — the Kotlin twin of
 * WhoopProtocolTests/Whoop5EcgTests.swift. Same synthetic fixtures, same expected outputs, so the two
 * decoders cannot drift.
 *
 * Every fixture is SYNTHETIC: no WHOOP MG ECG capture exists in this repo, and inventing one would be
 * worse than having none. What is pinned here is the structural contract a capture cannot change — field
 * order and widths, the length agreement between numberOfECGSamples and the sample array, fail-closed
 * behaviour on truncation and bad CRC, and the exact command bytes.
 */
class Whoop5EcgTest {

    private fun header(
        signalQuality: Int = 2,
        statusFlags: Int = 0x05,
        started: Int = 1,
        running: Int = 1,
        stoppedAndComplete: Int = 0,
        leadsOn: Int = 1,
        arrhythmiaResult: Int = 0,
        arrhythmiaStatus: Int = 1,
        progress: Int = 42,
        unreadableReason: Int = 0,
        averageHR: Int = 61,
        hr: Int = 63,
        hrv: Int = 812,
        stress: Int = 17,
        samples: Int,
    ): List<Int> = listOf(
        signalQuality, statusFlags, started, running, stoppedAndComplete, leadsOn,
        arrhythmiaResult, arrhythmiaStatus, progress, unreadableReason, averageHR, hr,
        hrv and 0xFF, (hrv shr 8) and 0xFF, stress,
        samples and 0xFF, (samples shr 8) and 0xFF,
    )

    /**
     * A revision-17 INNER record, in wire order: `inner[0]` type, `inner[1]` revision, fixed fields
     * through `inner[25]`, then the samples.
     *
     * Note what `inner[1]` and `inner[2]` are NOT. On a COMMAND frame those offsets are the sequence and
     * the opcode, which is what the `[8]type [9]seq [10]cmd` comment in the decoder describes. A DATA
     * record reuses the same two bytes for the data revision and a context marker — which is why a
     * decoder that started reading fields at `frame[11]` was six bytes off.
     */
    private fun r17Inner(
        type: Int = 43,
        revision: Int = 17,
        headerSecondary: Int = 0,
        sequence: Long = 7,
        strapSeconds: Long = 1_700_000_000,
        subseconds: Int = 16_384,
        quality: Int = 2,
        flags: Int = 0x0A,
        result: Int = 0,
        state: Int = 1,
        progress: Int = 42,
        unreadable: Int = 0,
        averageHR: Int = 61,
        liveHR: Int = 63,
        variability: Int = 812,
        reserved: Int = 17,
        samples: Int,
    ): List<Int> = buildList {
        add(type); add(revision); add(headerSecondary)
        for (i in 0 until 4) add(((sequence shr (8 * i)) and 0xFF).toInt())
        for (i in 0 until 4) add(((strapSeconds shr (8 * i)) and 0xFF).toInt())
        add(subseconds and 0xFF); add((subseconds shr 8) and 0xFF)
        add(quality); add(flags); add(result); add(state); add(progress); add(unreadable)
        add(averageHR); add(liveHR)
        add(variability and 0xFF); add((variability shr 8) and 0xFF)
        add(reserved)
        add(samples and 0xFF); add((samples shr 8) and 0xFF)
    }

    /**
     * "Does this frame decode as an R17?" — a TEST-local predicate over the product entry point.
     *
     * Deliberately not a shipped helper: the probe calls [Whoop5Ecg.r17FromFrame] and uses the packet,
     * so a separate boolean wrapper in the protocol object would be a declaration nothing runs.
     */
    private fun r17IsRecognised(frame: ByteArray, allowStored: Boolean = false): Boolean =
        Whoop5Ecg.r17FromFrame(frame, allowStored) != null

    /**
     * Wrap an inner record in a valid puffin envelope. The inner record starts at `frame[8]`, so the
     * builder takes everything from the type byte onwards.
     */
    private fun r17Frame(inner: List<Int>): ByteArray =
        Framing.puffinCommandFrame(
            cmd = if (inner.size > 2) inner[2] else 0,
            seq = if (inner.size > 1) inner[1] else 0,
            payload = inner.drop(3).map { it.toByte() }.toByteArray(),
            type = inner[0],
        )

    private fun i16le(values: List<Int>): List<Int> =
        values.flatMap { listOf(it and 0xFF, (it shr 8) and 0xFF) }

    private fun u16le(values: List<Int>): List<Int> =
        values.flatMap { listOf(it and 0xFF, (it shr 8) and 0xFF) }

    /**
     * The raw record's leads-off tail: the count byte, then [Whoop5Ecg.LEADS_OFF_SLOT_COUNT] i16 I slots,
     * then the same again for Q. The block is FIXED-SIZE on real hardware (see the Swift
     * `Whoop5EcgRawHardwareTests`), so these fixtures zero-fill the slots the count does not reach instead
     * of packing the arrays to the count.
     */
    private fun leadsOffBlock(i: List<Int>, q: List<Int>): List<Int> {
        require(i.size == q.size && i.size <= Whoop5Ecg.LEADS_OFF_SLOT_COUNT)
        val pad = List(Whoop5Ecg.LEADS_OFF_SLOT_COUNT - i.size) { 0 }
        return listOf(i.size) + u16le(i + pad) + u16le(q + pad)
    }

    private fun puffinFrame(type: Int, payload: List<Int>): ByteArray =
        Framing.puffinCommandFrame(
            cmd = 0x00, seq = 0x01,
            payload = payload.map { it.toByte() }.toByteArray(),
            type = type,
        )

    // MARK: - Revision-17 packet

    @Test
    fun r17DecodesEveryFieldInWireOrder() {
        val samples = listOf(0, 1, -1, 32_767, -32_768, 250, -250)
        val packet = Whoop5Ecg.parseR17(r17Inner(samples = samples.size) + i16le(samples))
        assertNotNull(packet)
        packet!!

        assertEquals(43, packet.packetType)
        assertEquals(0, packet.headerSecondary)
        assertEquals(7L, packet.sequence)
        assertEquals(1_700_000_000L, packet.strapSeconds)
        assertEquals(16_384, packet.subseconds)
        assertEquals(EcgSignalQuality.MEDIUM, packet.signalQuality)
        assertEquals(2, packet.signalQualityRaw)
        assertEquals(0x0A, packet.flags.raw)
        assertEquals(EcgArrhythmiaCheckResult.NOT_COMPLETE, packet.arrhythmiaCheckResult)
        assertEquals(0, packet.arrhythmiaCheckResultRaw)
        assertEquals(1, packet.classifierState)
        assertEquals(42, packet.progress.percentValue)
        assertEquals(0, packet.unreadable.raw)
        assertEquals(61, packet.averageHR)
        assertEquals(63, packet.liveHR)
        assertEquals(812, packet.variabilityRaw)              // u16 LE, not two u8s
        assertEquals(17, packet.reserved)
        assertEquals(7, packet.sampleCount)
        assertEquals(samples, packet.samples)                 // signed, LE
        assertTrue(packet.tail.isEmpty())
    }

    /**
     * The offset that says the source-closed layout and the layout OBSERVED on hardware are the same
     * record. RAW_WAVEFORM_START was measured on an MG before any of this was decoded; it has to equal
     * where the R17 sample block begins, or one of the two readings is wrong.
     */
    @Test
    fun theObservedWaveformOffsetEqualsTheR17SampleStart() {
        assertEquals(Whoop5Ecg.RAW_WAVEFORM_START, Whoop5Ecg.RAW_TYPE_OFFSET + Whoop5Ecg.R17_SAMPLE_START)
    }

    @Test
    fun r17FlagsDecodeBitByBit() {
        assertTrue(EcgLabradorFlags(0x01).enteringStateOne)
        assertTrue(EcgLabradorFlags(0x02).currentStateOne)
        assertTrue(EcgLabradorFlags(0x04).stateTransitionOneToTwo)
        assertTrue(EcgLabradorFlags(0x08).presence)
        assertFalse(EcgLabradorFlags(0x07).presence)
        // 0x0c is the terminal frame's physically observed value: transition set, presence set.
        val terminal = EcgLabradorFlags(0x0C)
        assertTrue(terminal.stateTransitionOneToTwo)
        assertTrue(terminal.presence)
        assertFalse(terminal.currentStateOne)
    }

    /**
     * The bug the whole layout correction is about, pinned as a value.
     *
     * The superseded triage required `payload[4] <= 1 && payload[5] <= 1`. Those two bytes are this
     * record's quality (0..3) and flags. A packet reporting electrode contact has `0x08` set in flags, so
     * it could never satisfy that check — every packet carrying a real reading was discarded.
     */
    @Test
    fun aPresencePositivePacketIsAcceptedNow() {
        val packet = Whoop5Ecg.parseR17(r17Inner(quality = 3, flags = 0x0A, samples = 2) + i16le(listOf(1, 2)))
        assertNotNull("a contact-positive packet must decode", packet)
        assertTrue(packet!!.presence)
        assertTrue("precondition: the old triage capped this at 1", packet.flags.raw > 1)
        assertTrue("precondition: same for quality", packet.signalQualityRaw > 1)
    }

    @Test
    fun r17UnreadableMaskNamesItsBits() {
        assertEquals(emptyList<String>(), EcgUnreadableMask(0x00).reasons)
        assertEquals(listOf("low_amplitude"), EcgUnreadableMask(0x01).reasons)
        assertEquals(
            listOf("low_amplitude", "significant_noise", "unstable_signal", "not_enough_data"),
            EcgUnreadableMask(0x0F).reasons,
        )
        // An unmapped bit is reported as unknown, never folded onto a named reason.
        assertEquals(listOf("unknown_bits_0x10"), EcgUnreadableMask(0x10).reasons)
    }

    @Test
    fun r17TerminalAndInvalidPredicates() {
        val running = Whoop5Ecg.parseR17(r17Inner(state = 1, progress = 42, samples = 0))
        assertEquals(false, running?.isTerminal)
        assertEquals(false, running?.isInvalid)
        // Either condition alone is terminal.
        assertEquals(true, Whoop5Ecg.parseR17(r17Inner(state = 1, progress = 100, samples = 0))?.isTerminal)
        assertEquals(true, Whoop5Ecg.parseR17(r17Inner(state = 2, progress = 42, samples = 0))?.isTerminal)
        // 255 is the abort sentinel, and it is NOT a completion.
        val invalid = Whoop5Ecg.parseR17(r17Inner(state = 1, progress = 255, samples = 0))
        assertEquals(true, invalid?.isInvalid)
        assertEquals(false, invalid?.isTerminal)
    }

    @Test
    fun r17VariabilitySentinelBecomesNull() {
        assertNull(Whoop5Ecg.parseR17(r17Inner(variability = 0xFFFF, samples = 0))?.variabilityRaw)
        assertEquals(0xFFFE, Whoop5Ecg.parseR17(r17Inner(variability = 0xFFFE, samples = 0))?.variabilityRaw)
    }

    @Test
    fun r17CarriesTrailingBytesAsTail() {
        val packet = Whoop5Ecg.parseR17(r17Inner(samples = 2) + i16le(listOf(5, -5)) + listOf(0, 0, 0))
        assertEquals(listOf(5, -5), packet?.samples)
        assertEquals(listOf(0, 0, 0), packet?.tail)
    }

    @Test
    fun r17ZeroSamplesIsValid() {
        val packet = Whoop5Ecg.parseR17(r17Inner(flags = 0x00, samples = 0))
        assertNotNull(packet)
        assertEquals(emptyList<Int>(), packet?.samples)
        assertEquals(false, packet?.presence)
    }

    @Test
    fun r17RejectsShortRecord() {
        for (count in 0 until Whoop5Ecg.R17_FIXED_LENGTH) {
            val inner = MutableList(count) { 0 }
            if (count > 0) inner[0] = 43
            if (count > 1) inner[1] = 17
            assertNull("$count-byte record must not decode", Whoop5Ecg.parseR17(inner))
        }
    }

    @Test
    fun r17RejectsTheWrongTypeOrRevision() {
        assertNull("stored needs allowStored", Whoop5Ecg.parseR17(r17Inner(type = 47, samples = 0)))
        assertNotNull(Whoop5Ecg.parseR17(r17Inner(type = 47, samples = 0), allowStored = true))
        assertNull(Whoop5Ecg.parseR17(r17Inner(type = 40, samples = 0), allowStored = true))
        // Revision 16 is the RAW record and shares the type byte. Reading it as an R17 would invent
        // fields, so the revision check is what keeps the two apart.
        assertNull(Whoop5Ecg.parseR17(r17Inner(revision = 16, samples = 0)))
    }

    @Test
    fun r17RejectsSampleCountLongerThanBuffer() {
        assertNull(Whoop5Ecg.parseR17(r17Inner(samples = 10) + i16le(listOf(1, 2, 3))))
    }

    @Test
    fun r17RejectsSampleCountOffByOneByte() {
        assertNull(Whoop5Ecg.parseR17(r17Inner(samples = 4) + i16le(listOf(1, 2, 3)) + listOf(7)))
    }

    @Test
    fun r17RejectsMoreSamplesThanTheWireCanCarry() {
        // 100 is the physical capacity. A count above it is a corrupt or misread record, not a big packet.
        val over = Whoop5Ecg.R17_MAX_SAMPLES + 1
        assertNull(Whoop5Ecg.parseR17(r17Inner(samples = over) + List(over * 2) { 0 }))
        val atLimit = r17Inner(samples = Whoop5Ecg.R17_MAX_SAMPLES) + List(Whoop5Ecg.R17_MAX_SAMPLES * 2) { 0 }
        assertNotNull("exactly 100 is on the wire, not over it", Whoop5Ecg.parseR17(atLimit))
    }

    @Test
    fun r17ExtraSamplesBeyondTheCountBecomeTail() {
        val packet = Whoop5Ecg.parseR17(r17Inner(samples = 2) + i16le(listOf(9, 9, 9, 9)))
        assertEquals(2, packet?.samples?.size)
        assertEquals(4, packet?.tail?.size)
    }

    // MARK: - Enum coverage

    @Test
    fun everyArrhythmiaCheckResultCaseDecodes() {
        val expected = listOf(
            Triple(0, EcgArrhythmiaCheckResult.NOT_COMPLETE, "notComplete"),
            Triple(1, EcgArrhythmiaCheckResult.NORMAL_SINUS_RHYTHM, "normalSinusRhythm"),
            Triple(2, EcgArrhythmiaCheckResult.SIGNAL_UNREADABLE, "signalUnreadable"),
            Triple(3, EcgArrhythmiaCheckResult.BRADYCARDIA, "bradycardia"),
            Triple(4, EcgArrhythmiaCheckResult.AFIB_DETECTED, "afibDetected"),
            Triple(5, EcgArrhythmiaCheckResult.TACHYCARDIA, "tachycardia"),
            Triple(6, EcgArrhythmiaCheckResult.INCONCLUSIVE, "inconclusive"),
        )
        assertEquals(EcgArrhythmiaCheckResult.entries.size, expected.size)
        for ((raw, expectedCase, token) in expected) {
            val packet = Whoop5Ecg.parseR17(r17Inner(result = raw, samples = 1) + i16le(listOf(0)))
            assertEquals("raw $raw", expectedCase, packet?.arrhythmiaCheckResult)
            assertEquals(raw, packet?.arrhythmiaCheckResultRaw)
            assertEquals(token, expectedCase.token)
        }
    }

    @Test
    fun unknownArrhythmiaResultIsCarriedRawNotCoerced() {
        val packet = Whoop5Ecg.parseR17(r17Inner(result = 200, samples = 1) + i16le(listOf(0)))
        assertNull(packet?.arrhythmiaCheckResult)
        assertEquals(200, packet?.arrhythmiaCheckResultRaw)
    }

    @Test
    fun everySignalQualityCaseDecodes() {
        for (quality in EcgSignalQuality.entries) {
            assertEquals(quality, Whoop5Ecg.parseR17(r17Inner(quality = quality.raw, samples = 0))?.signalQuality)
        }
        val packet = Whoop5Ecg.parseR17(r17Inner(quality = 77, samples = 0))
        assertEquals(EcgSignalQuality.UNKNOWN, packet?.signalQuality)
        assertEquals(77, packet?.signalQualityRaw)
    }

    @Test
    fun progressPercentInRangeAndRawOutside() {
        for (value in listOf(0, 1, 50, 99, 100)) {
            assertEquals(value, Whoop5Ecg.parseR17(r17Inner(progress = value, samples = 0))?.progress?.percentValue)
        }
        // 101..255 is out of percentage range. 255 is the strap's abort sentinel; the rest have no
        // attested meaning, so the byte is carried raw rather than renamed into an unproven state.
        for (value in listOf(101, 200, 255)) {
            val progress = Whoop5Ecg.parseR17(r17Inner(progress = value, samples = 0))?.progress
            assertNull(progress?.percentValue)
            assertEquals(value, progress?.raw)
            assertEquals(false, progress?.isMapped)
        }
    }

    // MARK: - Raw packet

    @Test
    fun rawDecodesWithExplicitSampleWidth() {
        val rawBlob = (0 until 12).toList()                  // 4 samples × 3 bytes
        val leadsOffI = listOf(1, 2)
        val leadsOffQ = listOf(3, 4)
        val payload = header(samples = 4) + rawBlob + leadsOffBlock(leadsOffI, leadsOffQ)

        val packet = Whoop5Ecg.decodeRaw(payload, bytesPerSample = 3)
        assertNotNull(packet)
        assertEquals(rawBlob, packet?.rawECGDataRaw)
        assertEquals(2, packet?.numberOfLeadsOffSamples)
        assertEquals(leadsOffI, packet?.leadsOffIRaw)
        assertEquals(leadsOffQ, packet?.leadsOffQRaw)
        assertEquals(emptyList<Int>(), packet?.padding)
        assertEquals(3, packet?.bytesPerSample)              // count ÷ numberOfECGSamples
    }

    /**
     * The SAMPLE region is fixed-size too: numberOfECGSamples says how many of its slots are valid, and
     * the rest is zero-filled capacity that still has to be stepped over to reach the leads-off block.
     * Only the valid bytes are carried; the unused ones are counted. Twin of the Swift
     * rawPartlyFilledSampleRegionIsSteppedOverNotCarried.
     */
    @Test
    fun rawPartlyFilledSampleRegionIsSteppedOverNotCarried() {
        val samples = listOf(1, 2, 3, 4, 5, 6)               // 3 valid samples × 2 bytes
        val unused = List(8) { 0 }                           // 4 more slots the record did not fill
        val payload = header(samples = 3) + samples + unused + leadsOffBlock(listOf(5), listOf(6))

        val packet = Whoop5Ecg.decodeRaw(payload, bytesPerSample = 2)
        assertEquals(samples, packet?.rawECGDataRaw)
        assertEquals(8, packet?.unusedSampleBytes)
        assertEquals(14, packet?.sampleRegionBytes)
        assertEquals(2, packet?.bytesPerSample)
        assertEquals(1, packet?.numberOfLeadsOffSamples)
        assertEquals(listOf(5), packet?.leadsOffIRaw)
        assertEquals(listOf(6), packet?.leadsOffQRaw)
        assertEquals(emptyList<Int>(), packet?.padding)
    }

    /**
     * The zero-fill is what makes the step-over safe: a non-zero byte between the declared samples and
     * the block means the block is not where this width says it is, so the decode fails closed rather
     * than skipping over bytes that might be data. The stray byte LEADS the unused span so it stays
     * inside that span at every end position the padding budget allows.
     */
    @Test
    fun rawRejectsNonZeroBytesInTheUnusedSampleRegion() {
        val region = listOf(1, 2, 3, 4, 5, 6) + listOf(0x09) + List(7) { 0 }
        val payload = header(samples = 3) + region + leadsOffBlock(listOf(5), listOf(6))
        assertNull(Whoop5Ecg.decodeRaw(payload, bytesPerSample = 2))
        // With the same bytes declared as samples the record is fine — it is the SKIPPING that is gated.
        val full = header(samples = 7) + region + leadsOffBlock(listOf(5), listOf(6))
        assertEquals(region, Whoop5Ecg.decodeRaw(full, bytesPerSample = 2)?.rawECGDataRaw)
    }

    /** A zero count still carries the full fixed block — the slots are simply all unused. */
    @Test
    fun rawWithNoLeadsOffSamples() {
        val payload = header(samples = 2) + listOf(0xAA, 0xBB, 0xCC, 0xDD) + leadsOffBlock(emptyList(), emptyList())
        val packet = Whoop5Ecg.decodeRaw(payload, bytesPerSample = 2)
        assertEquals(0, packet?.numberOfLeadsOffSamples)
        assertEquals(emptyList<Int>(), packet?.leadsOffIRaw)
        assertEquals(emptyList<Int>(), packet?.leadsOffQRaw)
        assertEquals(listOf(0xAA, 0xBB, 0xCC, 0xDD), packet?.rawECGDataRaw)
        assertEquals(emptyList<Int>(), packet?.padding)
    }

    /**
     * The valid values come off the FRONT of each fixed array, and the unused slots are dropped rather
     * than shifting Q or leaking into the padding — the defect the real capture exposed.
     */
    @Test
    fun rawPartiallyFilledLeadsOffBlockKeepsQAligned() {
        val payload = header(samples = 2) + listOf(0, 0, 0, 0) +
            leadsOffBlock(listOf(11, 12, 13), listOf(21, 22, 23))
        val packet = Whoop5Ecg.decodeRaw(payload, bytesPerSample = 2)
        assertEquals(3, packet?.numberOfLeadsOffSamples)
        assertEquals(listOf(11, 12, 13), packet?.leadsOffIRaw)
        assertEquals(listOf(21, 22, 23), packet?.leadsOffQRaw)
        assertEquals(emptyList<Int>(), packet?.padding)
    }

    @Test
    fun rawRejectsTruncatedLeadsOffArrays() {
        val payload = header(samples = 2) + listOf(0, 0, 0, 0) + listOf(3) + u16le(listOf(1, 2, 3))
        assertNull(Whoop5Ecg.decodeRaw(payload, bytesPerSample = 2))
    }

    /**
     * The block holds a fixed number of slots, so a count above it cannot describe this layout and must
     * fail closed rather than read past the block.
     */
    @Test
    fun rawRejectsLeadsOffCountAboveTheBlockCapacity() {
        // The blob is exactly full, so the block can only be where the count byte is — this pins the
        // capacity check itself rather than letting the end-of-record search reject the buffer earlier.
        val payload = header(samples = 2) + listOf(0, 0, 0, 0) +
            listOf(Whoop5Ecg.LEADS_OFF_SLOT_COUNT + 1) + List(Whoop5Ecg.LEADS_OFF_SLOT_COUNT * 4) { 0 }
        assertNull(Whoop5Ecg.decodeRaw(payload, bytesPerSample = 2))
    }

    @Test
    fun rawRejectsMissingLeadsOffCountByte() {
        val payload = header(samples = 2) + listOf(0, 0, 0, 0)
        assertNull(Whoop5Ecg.decodeRaw(payload, bytesPerSample = 2))
    }

    @Test
    fun rawRejectsAWidthThatWouldOverflowTheOffsetMath() {
        // A Kotlin Int overflow wraps silently NEGATIVE, which would throw on the subscript. Twin of the
        // Swift testRawRejectsAWidthThatWouldOverflowTheOffsetMath.
        val payload = header(samples = 65_535) + List(8) { 0 }
        assertNull(Whoop5Ecg.decodeRaw(payload, bytesPerSample = Int.MAX_VALUE))
        assertNull(Whoop5Ecg.decodeRaw(payload, bytesPerSample = Int.MAX_VALUE / 2))
        assertNull(Whoop5Ecg.decodeRaw(payload, bytesPerSample = 1_000_000))
        val frame = puffinFrame(0x2F, payload)
        assertNull(Whoop5Ecg.decodeRawFrame(frame, bytesPerSample = Int.MAX_VALUE))
    }

    @Test
    fun rawRejectsShortHeaderAndZeroWidth() {
        assertNull(Whoop5Ecg.decodeRaw(listOf(1, 2, 3), bytesPerSample = 2))
        val payload = header(samples = 2) + listOf(0, 0, 0, 0) + leadsOffBlock(emptyList(), emptyList())
        assertNull(Whoop5Ecg.decodeRaw(payload, bytesPerSample = 0))
    }

    @Test
    fun rawSampleWidthCandidatesAreEnumeratedNotGuessed() {
        val payload = header(samples = 4) + List(8) { 0x11 } + leadsOffBlock(listOf(7), listOf(8))
        val candidates = Whoop5Ecg.rawBytesPerSampleCandidates(payload)
        assertTrue("width 2 must be structurally admissible", candidates.contains(2))
        if (candidates.size == 1) {
            assertEquals(candidates[0], Whoop5Ecg.decodeRaw(payload)?.bytesPerSample)
        } else {
            assertNull("ambiguous buffer ($candidates) must refuse to decode", Whoop5Ecg.decodeRaw(payload))
        }
    }

    @Test
    fun rawAmbiguousBufferRefusesToDecode() {
        // With a single sample, an all-zero tail long enough to hold the fixed leads-off block leaves
        // every width inside the padding tolerance.
        val payload = header(samples = 1) + List(49) { 0 }
        val candidates = Whoop5Ecg.rawBytesPerSampleCandidates(payload)
        assertEquals("fixture is meant to be ambiguous", listOf(1, 2, 3, 4), candidates)
        assertNull(Whoop5Ecg.decodeRaw(payload))
    }

    // MARK: - Frame level (CRC gating)

    @Test
    fun r17DecodesThroughAValidPuffinEnvelope() {
        val samples = listOf(10, -10, 300)
        val frame = r17Frame(r17Inner(samples = samples.size) + i16le(samples))
        val packet = Whoop5Ecg.r17FromFrame(frame)
        assertEquals(samples, packet?.samples)
        assertEquals(63, packet?.liveHR)
        // The record starts at frame[8], so the samples land at frame[34] — the offset observed on an MG.
        assertEquals(43, frame[Whoop5Ecg.RAW_TYPE_OFFSET].toInt() and 0xFF)
        assertEquals(17, frame[Whoop5Ecg.RAW_TYPE_OFFSET + 1].toInt() and 0xFF)
        // `tail` is record bytes only. Slicing the frame to its END instead of to the declared length
        // would put the four-byte CRC32 trailer in here and call it part of the record.
        assertTrue("the CRC32 trailer is envelope, not tail", packet?.tail?.isEmpty() == true)
    }

    /**
     * The same guarantee with a tail that genuinely exists, so an empty-tail assertion cannot pass for
     * the wrong reason.
     *
     * Two samples, not one: the inner record is padded to a 4-byte boundary, so an odd sample count puts
     * pad bytes in `tail` too and the exact-bytes assertion stops being about the CRC at all.
     * 26 fixed + 4 sample + 2 trailing = 32, already aligned.
     */
    @Test
    fun tailStopsAtTheCrcTrailer() {
        val frame = r17Frame(r17Inner(samples = 2) + i16le(listOf(1, 2)) + listOf(0xAB, 0xCD))
        val packet = Whoop5Ecg.r17FromFrame(frame)
        assertEquals(listOf(0xAB, 0xCD), packet?.tail)
        // Decisive: the four CRC32 bytes the envelope ends with are absent from the record's tail.
        val crc = frame.takeLast(4).map { it.toInt() and 0xFF }
        assertFalse(packet!!.tail.takeLast(4) == crc)
    }

    @Test
    fun r17FrameRejectsBadCrc32() {
        val frame = r17Frame(r17Inner(samples = 2) + i16le(listOf(1, 2)))
        frame[frame.size - 1] = (frame[frame.size - 1].toInt() xor 0xFF).toByte()
        assertNull("a bad CRC must never reach a field read", Whoop5Ecg.r17FromFrame(frame))
    }

    @Test
    fun r17FrameRejectsBadHeaderCrc16() {
        val frame = r17Frame(r17Inner(samples = 2) + i16le(listOf(1, 2)))
        frame[6] = (frame[6].toInt() xor 0xFF).toByte()
        assertNull(Whoop5Ecg.r17FromFrame(frame))
    }

    @Test
    fun r17FrameRejectsCorruptedBodyThatBreaksCrc() {
        val frame = r17Frame(r17Inner(samples = 2) + i16le(listOf(1, 2)))
        frame[12] = (frame[12].toInt() xor 0x01).toByte()
        assertNull(Whoop5Ecg.r17FromFrame(frame))
    }

    @Test
    fun frameRejectsGarbageAndShortInput() {
        assertNull(Whoop5Ecg.r17FromFrame(ByteArray(0)))
        assertNull(Whoop5Ecg.r17FromFrame(byteArrayOf(0xAA.toByte(), 0x01, 0x00)))
        assertNull(Whoop5Ecg.r17FromFrame(ByteArray(64) { 0xFF.toByte() }))
    }

    @Test
    fun rawFrameDecodesThroughAValidPuffinEnvelope() {
        val payload = header(samples = 2) + listOf(1, 2, 3, 4) + leadsOffBlock(listOf(5), listOf(6))
        val frame = puffinFrame(0x2F, payload)
        val packet = Whoop5Ecg.decodeRawFrame(frame, bytesPerSample = 2)
        assertEquals(listOf(1, 2, 3, 4), packet?.rawECGDataRaw)
        assertEquals(listOf(5), packet?.leadsOffIRaw)
        assertEquals(listOf(6), packet?.leadsOffQRaw)
    }

    @Test
    fun rawFrameRejectsBadCrc() {
        val payload = header(samples = 2) + listOf(1, 2, 3, 4) + leadsOffBlock(emptyList(), emptyList())
        val frame = puffinFrame(0x2F, payload)
        frame[frame.size - 2] = (frame[frame.size - 2].toInt() xor 0xFF).toByte()
        assertNull(Whoop5Ecg.decodeRawFrame(frame, bytesPerSample = 2))
    }

    // MARK: - Packet recognition

    @Test
    fun isLabradorR17FrameAcceptsAWellFormedRecord() {
        assertTrue(r17IsRecognised(r17Frame(r17Inner(samples = 3) + i16le(listOf(1, 2, 3)))))
    }

    /**
     * What the superseded heuristic got wrong, as a test rather than a comment.
     *
     * It read a status block from `frame[11]` and required four of those bytes to be 0 or 1. Two of them
     * are this record's quality and flags bytes. A packet with electrode contact carries `0x08` in flags,
     * so the triage rejected exactly the packets a reading is made of. The recogniser that replaced it
     * keys on the record's own type and revision instead.
     */
    @Test
    fun recognitionDoesNotDependOnTheBytesTheOldHeuristicCapped() {
        for (flags in listOf(0x00, 0x02, 0x08, 0x0A, 0x0C)) {
            for (quality in 0..3) {
                val frame = r17Frame(r17Inner(quality = quality, flags = flags, samples = 2) + i16le(listOf(1, 2)))
                assertTrue(
                    "flags=0x%02x quality=%d must be recognised".format(flags, quality),
                    r17IsRecognised(frame),
                )
            }
        }
    }

    @Test
    fun isLabradorR17FrameRejectsOtherRecords() {
        // Right type, wrong revision: the RAW (revision 16) record must not be read as filtered.
        assertFalse(r17IsRecognised(r17Frame(r17Inner(revision = 16, samples = 2) + i16le(listOf(1, 2)))))
        // Right revision, a type nothing in this family uses.
        assertFalse(r17IsRecognised(r17Frame(r17Inner(type = 40, samples = 2) + i16le(listOf(1, 2)))))
        // Type 51 is REALTIME_IMU_DATA_STREAM, the OTHER type the raw-IMU fail-safe acts on (#2846).
        // Recognition must not reach it, or the ECG exemption would disarm the fail-safe for the one
        // producer whose type says outright that it is the IMU.
        assertFalse(r17IsRecognised(r17Frame(r17Inner(type = 51, samples = 2) + i16le(listOf(1, 2)))))
        // Stored records need to be asked for.
        val stored = r17Frame(r17Inner(type = 47, samples = 2) + i16le(listOf(1, 2)))
        assertFalse(r17IsRecognised(stored))
        assertTrue(r17IsRecognised(stored, allowStored = true))
    }

    @Test
    fun isLabradorR17FrameRejectsEmptyAndGarbage() {
        assertFalse(r17IsRecognised(ByteArray(0)))
        assertFalse(r17IsRecognised(ByteArray(64) { 0 }))
    }

    // MARK: - Structural triage: sample width

    /**
     * THE DEFECT this widening fixes. The triage hardcoded `n * 2`, so a payload whose samples are 3 bytes
     * wide missed the length agreement, failed the padding budget, and was discarded without a trace —
     * while the probe truthfully reported that no frame passed. A populated raw flash record read off
     * hardware was 1500 bytes against numberOfECGSamples = 500, i.e. 3.
     */
    @Test
    fun triageAcceptsAThreeBytePerSampleBufferAndNamesTheWidth() {
        val payload = header(samples = 4) + List(12) { 0x11 }
        assertEquals(listOf(3), Whoop5Ecg.filteredBytesPerSampleCandidates(payload))
        assertTrue(Whoop5Ecg.plausibleFilteredPayload(payload))
    }

    @Test
    fun triageStillAcceptsTwoBytesPerSampleAndReportsItFirst() {
        val payload = header(samples = 3) + i16le(listOf(1, 2, 3))
        assertEquals(listOf(2), Whoop5Ecg.filteredBytesPerSampleCandidates(payload))
        assertTrue(Whoop5Ecg.plausibleFilteredPayload(payload))
        assertEquals(2, Whoop5Ecg.FILTERED_WIDTH_CANDIDATES.first())
    }

    @Test
    fun triageAcceptsFourBytesPerSample() {
        assertEquals(
            listOf(4),
            Whoop5Ecg.filteredBytesPerSampleCandidates(header(samples = 5) + List(20) { 0x22 }),
        )
    }

    /** An ambiguous buffer REPORTS every width it admits rather than picking one. */
    @Test
    fun triageReportsEveryWidthAnAmbiguousBufferAdmits() {
        assertEquals(
            listOf(3, 4),
            Whoop5Ecg.filteredBytesPerSampleCandidates(header(samples = 2) + List(8) { 0x33 }),
        )
    }

    /** Only the WIDTH assumption moved: every other guard still rejects a length-perfect buffer. */
    @Test
    fun wideningTheWidthDoesNotLoosenAnyOtherGuard() {
        val body = List(12) { 0x11 }
        assertEquals(listOf(3), Whoop5Ecg.filteredBytesPerSampleCandidates(header(samples = 4) + body))
        assertTrue(Whoop5Ecg.filteredBytesPerSampleCandidates(header(started = 7, samples = 4) + body).isEmpty())
        assertTrue(Whoop5Ecg.filteredBytesPerSampleCandidates(header(running = 2, samples = 4) + body).isEmpty())
        assertTrue(
            Whoop5Ecg.filteredBytesPerSampleCandidates(header(stoppedAndComplete = 9, samples = 4) + body).isEmpty()
        )
        assertTrue(Whoop5Ecg.filteredBytesPerSampleCandidates(header(leadsOn = 3, samples = 4) + body).isEmpty())
        assertTrue(Whoop5Ecg.filteredBytesPerSampleCandidates(header(signalQuality = 9, samples = 4) + body).isEmpty())
        assertTrue(
            Whoop5Ecg.filteredBytesPerSampleCandidates(header(arrhythmiaResult = 9, samples = 4) + body).isEmpty()
        )
        assertTrue(
            Whoop5Ecg.filteredBytesPerSampleCandidates(header(arrhythmiaStatus = 9, samples = 4) + body).isEmpty()
        )
        assertTrue(Whoop5Ecg.filteredBytesPerSampleCandidates(header(samples = 0)).isEmpty())
    }

    @Test
    fun triageStillRejectsBuffersNoWidthExplains() {
        assertTrue(
            Whoop5Ecg.filteredBytesPerSampleCandidates(header(samples = 7) + i16le(listOf(1, 2, 3))).isEmpty()
        )
        assertTrue(Whoop5Ecg.filteredBytesPerSampleCandidates(header(samples = 40) + i16le(listOf(1, 2))).isEmpty())
        assertTrue(
            Whoop5Ecg.filteredBytesPerSampleCandidates(
                header(samples = 1) + i16le(listOf(1)) + List(40) { 0 }
            ).isEmpty()
        )
        assertTrue(Whoop5Ecg.filteredBytesPerSampleCandidates(emptyList()).isEmpty())
        assertFalse(Whoop5Ecg.plausibleFilteredPayload(header(samples = 7) + i16le(listOf(1, 2, 3))))
    }

    /** The offset math runs in Long: an Int overflow wraps NEGATIVE and would slip past the bounds test. */
    @Test
    fun triageWidthMathCannotOverflow() {
        val payload = header(samples = 65_535) + List(8) { 0 }
        assertTrue(
            Whoop5Ecg.filteredBytesPerSampleCandidates(payload, widths = listOf(Int.MAX_VALUE, 2, 3)).isEmpty()
        )
        assertTrue(Whoop5Ecg.filteredBytesPerSampleCandidates(payload, widths = listOf(0, -1)).isEmpty())
    }

    @Test
    fun triageWidthsAreReportedThroughACrcGatedFrameToo() {
        val frame = puffinFrame(0x28, header(samples = 4) + List(12) { 0x11 })
        assertEquals(listOf(3), Whoop5Ecg.filteredBytesPerSampleCandidates(frame))
        frame[frame.size - 1] = (frame[frame.size - 1].toInt() xor 0xFF).toByte()
        assertTrue(Whoop5Ecg.filteredBytesPerSampleCandidates(frame).isEmpty())
    }

    // MARK: - Commands

    @Test
    fun commandOpcodesMatchTheRepoProtocolTable() {
        // Checked against the READ-ONLY label table (#893), not the sender enum: Android sends none of
        // these four and they are deliberately absent from `CommandNumber`. `CommandNames` is built from
        // the shared schema, so this pins the same name<->code mapping without asserting sendability.
        assertEquals("SELECT_WRIST", CommandNames.byRaw[Whoop5Ecg.SELECT_WRIST_CMD])
        assertEquals(
            "TOGGLE_LABRADOR_DATA_GENERATION",
            CommandNames.byRaw[Whoop5Ecg.MAIN_CONTROL_ECG_DATA_GENERATION_CMD],
        )
        assertEquals("TOGGLE_LABRADOR_RAW_SAVE", CommandNames.byRaw[Whoop5Ecg.TOGGLE_SAVE_RAW_ECG_CMD])
        assertEquals(
            "TOGGLE_LABRADOR_FILTERED",
            CommandNames.byRaw[Whoop5Ecg.TOGGLE_REALTIME_FILTERED_ECG_CMD],
        )
        assertEquals(0x7B, Whoop5Ecg.SELECT_WRIST_CMD)
        assertEquals(0x7C, Whoop5Ecg.MAIN_CONTROL_ECG_DATA_GENERATION_CMD)
        assertEquals(0x7D, Whoop5Ecg.TOGGLE_SAVE_RAW_ECG_CMD)
        assertEquals(0x8B, Whoop5Ecg.TOGGLE_REALTIME_FILTERED_ECG_CMD)
    }

    @Test
    fun commandPayloadIsRevisionThenArg() {
        // LITERAL wire bytes, for the same reason the control-signal pin below spells them out: the old
        // RIGHT(0)/LEFT(1) reading of the client's declaration order was wrong, and a test written
        // through `.raw` would have moved with the enum and stayed green.
        assertEquals(listOf(0x01, 0x01), Whoop5Ecg.selectWristPayload(Whoop5Ecg.WristSelection.RIGHT))
        assertEquals(listOf(0x01, 0x02), Whoop5Ecg.selectWristPayload(Whoop5Ecg.WristSelection.LEFT))
        assertEquals(listOf(0x01, 0x01), Whoop5Ecg.togglePayload(on = true))
        assertEquals(listOf(0x01, 0x00), Whoop5Ecg.togglePayload(on = false))
        // LITERAL wire bytes, not `ControlSignal.X.raw`. Asserting through the symbol is what let the
        // previous mapping stay green through a renumber: the test moved with the enum.
        assertEquals(listOf(0x01, 0x01), Whoop5Ecg.controlPayload(Whoop5Ecg.ControlSignal.STOP))
        assertEquals(listOf(0x01, 0x02), Whoop5Ecg.controlPayload(Whoop5Ecg.ControlSignal.START))
    }

    @Test
    fun commandFramesMatchTheSwiftWireForm() {
        // Inner = [type=35][seq][cmd][revision][arg] = 5 bytes, pad4 → 8. Frame = 8 + 8 + 4 = 20.
        val frame = Whoop5Ecg.selectWristFrame(Whoop5Ecg.WristSelection.LEFT, seq = 9)
        assertEquals(20, frame.size)
        assertEquals(35, frame[8].toInt() and 0xFF)
        assertEquals(0x7B, frame[10].toInt() and 0xFF)
        assertEquals(Whoop5Ecg.COMMAND_REVISION, frame[11].toInt() and 0xFF)
        assertEquals(0x02, frame[12].toInt() and 0xFF)
        assertEquals(listOf(0, 0, 0), (13..15).map { frame[it].toInt() and 0xFF })
        // The builders must agree with the raw framing call the Swift twin is pinned against.
        assertArrayEquals(
            Framing.puffinCommandFrame(cmd = 0x7B, seq = 9, payload = byteArrayOf(0x01, 0x02)),
            frame,
        )
    }

    @Test
    fun everyCommandFrameBuilderMatchesItsOpcodeAndArg() {
        val cases = listOf(
            Whoop5Ecg.toggleRealtimeFilteredEcgFrame(on = true, seq = 9) to (0x8B to 1),
            Whoop5Ecg.toggleSaveRawEcgFrame(on = false, seq = 9) to (0x7D to 0),
            Whoop5Ecg.mainControlEcgDataGenerationFrame(Whoop5Ecg.ControlSignal.START, seq = 9) to (0x7C to 2),
            Whoop5Ecg.mainControlEcgDataGenerationFrame(Whoop5Ecg.ControlSignal.STOP, seq = 9) to (0x7C to 1),
            Whoop5Ecg.selectWristFrame(Whoop5Ecg.WristSelection.RIGHT, seq = 9) to (0x7B to 1),
        )
        for ((frame, expected) in cases) {
            val (cmd, arg) = expected
            assertEquals(cmd, frame[10].toInt() and 0xFF)
            assertEquals(arg, frame[12].toInt() and 0xFF)
            assertEquals(20, frame.size)
        }
    }

    @Test
    fun isLabradorR17FrameIsCrcGated() {
        val frame = r17Frame(r17Inner(samples = 3) + i16le(listOf(1, 2, 3)))
        assertTrue(r17IsRecognised(frame))
        frame[frame.size - 1] = (frame[frame.size - 1].toInt() xor 0xFF).toByte()
        assertFalse("a bad CRC must not pass recognition", r17IsRecognised(frame))
    }

    @Test
    fun outOfRangeListElementsAreRejectedRatherThanThrowing() {
        // Kotlin's List<Int> can express values Swift's [UInt8] cannot. Those inputs must fail the decode
        // rather than diverge from Swift or throw on a subscript.
        val negativeHeader = header(samples = 2).toMutableList().also { it[0] = -1 }
        assertNull(Whoop5Ecg.decodeHeader(negativeHeader))

        // The same hazard on the R17 path: a negative or oversized element anywhere in the fixed block
        // must fail the decode rather than diverge from Swift or throw on a subscript.
        val negativeR17 = r17Inner(samples = 2).toMutableList().also { it[13] = -1 }
        assertNull(Whoop5Ecg.parseR17(negativeR17 + i16le(listOf(1, 2))))
        val oversizedR17 = r17Inner(samples = 2).toMutableList().also { it[14] = 0x1_0000 }
        assertNull(Whoop5Ecg.parseR17(oversizedR17 + i16le(listOf(1, 2))))

        // A negative leads-off count would make qEnd negative and throw on subList without the guard.
        val payload = header(samples = 2) + listOf(0, 0, 0, 0) + listOf(-5) + List(8) { 0 }
        assertNull(Whoop5Ecg.decodeRaw(payload, bytesPerSample = 2))
    }
}
