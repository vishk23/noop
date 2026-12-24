package com.noop.ui.forge

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** How Android reads the core's "Nights like this one" answer and words the "like on Tuesday" day (iOS `likeDay`). */
class SimilarNightsAndLikeBeforeTest {

    @Test fun readsTheCoresWords() {
        val raw = """{"day":"2026-12-10","count":10,"words":{"title":"Nights like this one","summary":"S",""" +
            """"evening":"E","footnote":"F"}}"""
        assertEquals(SimilarNightsWords("Nights like this one", "S", "E", "F"), parseSimilarNights(raw))
    }

    @Test fun aMissingEveningStaysMissing() {
        val raw = """{"day":"d","count":8,"words":{"title":"T","summary":"S","evening":null,"footnote":"F"}}"""
        assertNull(parseSimilarNights(raw)!!.evening)
        val absent = """{"day":"d","count":8,"words":{"title":"T","summary":"S","footnote":"F"}}"""
        assertNull(parseSimilarNights(absent)!!.evening)
    }

    @Test fun nothingToShowReadsAsNoCard() {
        assertNull(parseSimilarNights(null))
        assertNull(parseSimilarNights("null"))
        assertNull(parseSimilarNights("not json"))
        assertNull(parseSimilarNights("""{"day":"d"}"""))
        assertNull(parseSimilarNights("""{"words":{"title":""}}"""))
    }

    @Test fun aSessionWithinTheWeekIsNamedByItsWeekday() {
        val now = 1_767_225_600_000L + 10 * 86_400_000L
        val start = now / 1000 - 2 * 86_400
        val expected = SimpleDateFormat("EEEE", Locale.getDefault()).format(Date(start * 1000))
        assertEquals(expected, likeDay(start, now))
    }

    @Test fun theLikeOnLineFillsBothPlaces() {
        assertEquals("Like on Tuesday: Cycling?", fill("Like on %@: %@?", listOf("Tuesday", "Cycling"), 0))
        assertEquals("Wie am Dienstag: Radfahren?", fill("Wie am %@: %@?", listOf("Dienstag", "Radfahren"), 0))
    }
}
