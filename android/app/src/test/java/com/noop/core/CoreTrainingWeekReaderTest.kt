package com.noop.core

import org.junit.Assert.*
import org.junit.Test

class CoreTrainingWeekReaderTest {
    private val wire = """{
      "days":[
        {"day":"2026-12-14","isToday":false,"isFuture":false,"strengthLoad":12.5,"cardioLoad":null,
         "primaryId":"plan-2","planned":[{"id":"plan-1","title":"Walk"},{"id":"plan-2","title":"Ride"}],
         "done":[{"id":"ride","lane":"cardio","sport":"Radfahren","startTs":1797238800,"minutes":48,"load":null},
                 {"id":"lift","lane":"strength","sport":"Krafttraining","startTs":1797242400,"minutes":35,"load":12.5}]},
        {"day":"2026-12-15","isToday":true,"isFuture":false,"strengthLoad":0,"cardioLoad":0,"done":[],"planned":[]},
        {"day":"2026-12-16","isToday":false,"isFuture":true,"done":[],"planned":[]}
      ],
      "strength":{"usualHighPerDay":8},"cardio":{},
      "calendar":{"title":"Diese Woche","previous":"Zurück","next":"Weiter","strength":"Kraft","cardio":"Cardio",
       "usual":"Dein üblicher Tag","usualLine":0.6,"days":[{"strength":0.9,"spoken":"Montag"}],"learning":[]}
    }"""

    @Test fun selectedDayPreservesSessionsAndUnknownLoad() {
        val week = CoreTrainingWeekReader.parse(wire)!!
        val day = week.days.first()
        assertEquals("Ride", day.plannedTitle)
        assertEquals(listOf("ride", "lift"), day.done.map { it.id })
        assertEquals("Radfahren", day.done.first().sport)
        assertEquals(48, day.done.first().minutes)
        assertEquals(1797238800L, day.done.first().startTs)
        assertNull(day.done.first().load)
        assertEquals(12.5, day.done.last().load!!, 0.0)
        assertNull(day.cardio)
        assertEquals(0.0, week.days[1].cardio!!, 0.0)
        assertNull(week.days[2].cardio)
        assertNull(week.days[2].plannedTitle)
        assertTrue(week.strengthUsual)
        assertFalse(week.cardioUsual)
    }

    @Test fun unavailableReadIsNotAnEmptyWeek() {
        listOf("null", "{}", "bad", "{\"error\":\"unavailable\"}").forEach {
            assertNull(CoreTrainingWeekReader.parse(it))
        }
    }
}
