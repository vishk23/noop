package com.noop.core

import com.noop.buildlogic.PseudoLocale
import java.io.File
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * The core's table for Android's pseudo-locale en-XA (`core-l10n/xa.l10n`, docs/fork/I18N_CI_PLAN.md §3.2).
 * `buildCoreLocalization` writes it with [PseudoLocale] (buildSrc, added to these test sources), and a debug build
 * reads it when the phone is set to en-XA ([CoreShadow.tableCode]).
 *
 * What has to hold: every letter of the source is accented, so plain English on an en-XA screen means "from no
 * table"; the text is bracketed and padded by about 30 %, so a clipped label shows; and the placeholders the core
 * fills in are untouched, or the core's formatter would print garbage or drop a value.
 */
class CorePseudoLocaleTest {

    private val placeholder = PseudoLocale.PLACEHOLDER.toRegex()

    @Test
    fun aWordIsAccentedBracketedAndPadded() {
        assertEquals("[Šéţţîñĝš one]", PseudoLocale.accented("Settings"))
    }

    @Test
    fun noPlainLetterOfTheSourceSurvives() {
        val alphabet = "abcdefghijklmnopqrstuvwxyz ABCDEFGHIJKLMNOPQRSTUVWXYZ"
        val pseudo = PseudoLocale.accented(alphabet)
        assertTrue("bracketed: $pseudo", pseudo.startsWith("[") && pseudo.endsWith("]"))
        // One look-alike per letter, then a space before the padding words.
        val body = pseudo.substring(1, 1 + alphabet.length)
        assertEquals(' ', pseudo[1 + alphabet.length])
        assertTrue("an ASCII letter is left in $body", body.none { it in 'a'..'z' || it in 'A'..'Z' })
        assertEquals("a letter was mapped to itself", 0, body.zip(alphabet).count { (a, b) -> a == b && b != ' ' })
    }

    @Test
    fun placeholdersStayAsTheyAreAndInOrder() {
        val source = "%1\$@ of %2\$lld nights · %.1f%% · %@ · %lld · %#@beats@"
        val pseudo = PseudoLocale.accented(source)
        assertEquals(
            listOf("%1\$@", "%2\$lld", "%.1f", "%%", "%@", "%lld", "%#@beats@"),
            placeholder.findAll(pseudo).map { it.value }.toList(),
        )
        assertTrue(pseudo, pseudo.startsWith("[%1\$@ öƒ %2\$lld ñîĝĥţš"))
    }

    @Test
    fun paddingAddsAboutAThirdInWholeWords() {
        val source = "Your recovery is calculated from last night's heart rate variability."
        val pseudo = PseudoLocale.accented(source)
        val padding = pseudo.removeSuffix("]").substring(source.length + 2)
        assertTrue("padding '$padding' is shorter than 30 % of ${source.length}", padding.length >= source.length * 0.3)
        assertTrue("padding '$padding' is far more than a third", padding.length < source.length * 0.3 + 10)
        assertTrue("padding '$padding' is not whole words", padding.split(' ').all { it.isNotEmpty() && it.all(Char::isLetter) })
    }

    @Test
    fun aTrailingPercentSignDoesNotTurnThePaddingIntoAPlaceholder() {
        // "% one" would read as flag ' ' and conversion 'o'; the catalogue has such a key ("Battery 14%").
        val pseudo = PseudoLocale.accented("Battery 14%")
        assertTrue(pseudo, pseudo.endsWith("14% one two]"))
        assertEquals(emptyList<String>(), placeholder.findAll(pseudo).map { it.value }.toList())
        // A percent sign inside the text is followed by an accented letter, which no conversion is.
        assertEquals(emptyList<String>(), placeholder.findAll(PseudoLocale.accented("50% more")).map { it.value }.toList())
        // Where the source itself reads as a placeholder ("% o" in "50% of it"), it is copied as it is, like any other.
        assertEquals(listOf("% o"), placeholder.findAll(PseudoLocale.accented("50% of it")).map { it.value }.toList())
    }

    @Test
    fun aTextWithoutLettersIsNotEnglishAndStaysAsItIs() {
        for (text in listOf("", "%lld", "%@ · %@", "—", "%lld%%", "12:00")) {
            assertEquals(text, PseudoLocale.accented(text))
        }
    }

    @Test
    fun aPluralKeepsItsCategories() {
        @Suppress("UNCHECKED_CAST")
        val forms = PseudoLocale.entry(linkedMapOf("one" to "%lld night", "other" to "%lld nights")) as Map<String, String>
        assertEquals(listOf("one", "other"), forms.keys.toList())
        assertEquals(PseudoLocale.accented("%lld night"), forms["one"])
        assertEquals(PseudoLocale.accented("%lld nights"), forms["other"])
    }

    /** Over the real input of the table: the Apple catalogue the build reads. No key may lose or gain a placeholder. */
    @Test
    fun everyCatalogueKeyKeepsItsPlaceholders() {
        val userDir = File(System.getProperty("user.dir") ?: ".")
        val catalogue = listOf(userDir, File(userDir, ".."), File(userDir, "../.."))
            .map { File(it, "Strand/Resources/Localizable.xcstrings") }
            .firstOrNull { it.isFile } ?: error("the catalogue the build reads is not found from ${userDir.absolutePath}")
        val keys = JSONObject(catalogue.readText()).getJSONObject("strings").keys().asSequence().toList()
        assertTrue("the catalogue has no keys", keys.size > 1000)
        val broken = keys.filter { key ->
            placeholder.findAll(PseudoLocale.accented(key)).map { it.value }.toList() !=
                placeholder.findAll(key).map { it.value }.toList()
        }
        assertEquals("keys whose placeholders the transform changed", emptyList<String>(), broken)
    }

    @Test
    fun onlyADebugBuildReadsThePseudoTable() {
        assertEquals("xa", CoreShadow.tableCode("en-XA", debug = true))
        assertEquals("en", CoreShadow.tableCode("en-XA", debug = false))
        assertEquals("en", CoreShadow.tableCode("en-US", debug = true))
        assertEquals("de", CoreShadow.tableCode("de-AT", debug = true))
        assertEquals("pt", CoreShadow.tableCode("pt-PT", debug = true))
        // The mirrored pseudo-locale has no core table: the core's text stays English there, as for any language
        // without one.
        assertEquals("ar", CoreShadow.tableCode("ar-XB", debug = true))
    }
}
