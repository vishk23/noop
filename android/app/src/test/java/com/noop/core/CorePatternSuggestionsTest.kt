package com.noop.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** How Android reads the core's suggestions card (`coach.suggestions`, memory coach package 8). */
class CorePatternSuggestionsTest {
    private val card = """{"title":"Suggestions and experiments","intro":"I","empty":"E","tryIt":"Try it",""" +
        """"notNow":"Not now","notForMe":"Not for me","reasonPrompt":"Why?","reasonPlaceholder":"Optional",""" +
        """"send":"Done","stop":"Stop","keep":"Keep","drop":"Let it go","footnote":"F","items":[""" +
        """{"id":"alcohol|recovery|1|","state":"offered","label":"Suggestion","finding":"F1","proposal":"P1",""" +
        """"progress":null,"result":null,"reason":null,"actions":["try","notNow","notForMe"]},""" +
        """{"id":"x","state":"finished","label":"Result","finding":"F2","proposal":"P2","result":"R",""" +
        """"reason":"Because","actions":["keep","drop"]}]}"""

    @Test fun readsTheCardWithItsItemsAndAnswers() {
        val w = CorePatternSuggestions.parse(card)!!
        assertEquals("Suggestions and experiments", w.title)
        assertEquals(2, w.items.size)
        assertEquals(listOf("try", "notNow", "notForMe"), w.items[0].actions)
        assertNull(w.items[0].progress)
        assertNull(w.items[0].reason)
        assertEquals("R", w.items[1].result)
        assertEquals("Because", w.items[1].reason)
        assertNull(w.items[1].progress)
    }

    @Test fun eachAnswerHasItsTitle() {
        val w = CorePatternSuggestions.parse(card)!!
        assertEquals(listOf("Try it", "Not now", "Not for me", "Stop", "Keep", "Let it go"),
                     listOf("try", "notNow", "notForMe", "stop", "keep", "drop").map(w::title))
        assertEquals("unknown", w.title("unknown"))
    }

    @Test fun aBrokenAnswerIsNoCard() {
        assertNull(CorePatternSuggestions.parse(null))
        assertNull(CorePatternSuggestions.parse("not json"))
        assertNull(CorePatternSuggestions.parse("""{"title":"T"}"""))
    }
}
