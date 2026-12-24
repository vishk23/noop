package com.noop.buildlogic;

import java.util.LinkedHashMap;
import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Android's accented pseudo-locale (en-XA) for the text the shared core writes itself, so that the core's table
 * (`core-l10n/xa.l10n`, built by `buildCoreLocalization` for debug builds) reads like the app's own resources do
 * in en-XA (docs/fork/I18N_CI_PLAN.md §3.2). Text that still reads as plain English on an en-XA screen then comes
 * from neither the resources nor the core's table: it is hard-coded or assembled at run time.
 *
 * The shape is AAPT2's pseudo-localizer: every letter swapped for an accented look-alike, the whole text in
 * brackets, and padding words inside the brackets so a layout that only fits English shows it. AAPT2 leaves q, v
 * and F plain; here they get look-alikes as well, so no plain ASCII letter of the source survives. Format
 * placeholders of an Apple catalogue (`%@`, `%lld`, `%2$@`, `%.1f`, `%%`, `%#@name@`) are copied as they are,
 * because the core fills them in. A text without letters (`%lld`, `·`) stays as it is: it is not English.
 *
 * Plain Java with no dependencies, because two builds compile it: buildSrc, for the Gradle task, and the app's
 * JVM unit tests (`com.noop.core.CorePseudoLocaleTest`), which add this folder to their sources.
 */
public final class PseudoLocale {
    private PseudoLocale() {}

    /** Padding as a share of the source's length outside placeholders; Android's en-XA aims at about 30 %. */
    public static final double EXPANSION = 0.3;

    /** AAPT2's padding words. */
    private static final String[] PADDING = (
        "one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen "
            + "seventeen eighteen nineteen twenty").split(" ");

    /** One placeholder of an Apple catalogue format, the forms `CoreLocalization.format` fills in and a few more. */
    public static final Pattern PLACEHOLDER = Pattern.compile(
        "%(?:%|#@[A-Za-z0-9_]+@|(?:[0-9]+\\$)?[-+ #0']*[0-9]*(?:\\.[0-9]+)?(?:hh|h|ll|l|q|z|t|j|L)?[@dDiuUxXoOfFeEgGcCsSaAp])");

    private static final String LOWER = "abcdefghijklmnopqrstuvwxyz";
    private static final String[] LOWER_ACCENTED = {
        "å", "ɓ", "ç", "ð", "é", "ƒ", "ĝ", "ĥ", "î", "ĵ",
        "ķ", "ļ", "ḿ", "ñ", "ö", "þ", "ʠ", "ŕ", "š", "ţ",
        "û", "ṽ", "ŵ", "х", "ý", "ž",
    };
    private static final String[] UPPER_ACCENTED = {
        "Å", "β", "Ç", "Ð", "É", "Ƒ", "Ĝ", "Ĥ", "Î", "Ĵ",
        "Ķ", "Ļ", "Ḿ", "Ñ", "Ö", "Þ", "Ǫ", "Ŕ", "Š", "Ţ",
        "Û", "Ṽ", "Ŵ", "×", "Ý", "Ž",
    };

    /** The accented look-alike of one character, or the character itself. */
    static String accent(char c) {
        int lower = LOWER.indexOf(c);
        if (lower >= 0) return LOWER_ACCENTED[lower];
        int upper = LOWER.indexOf(Character.toLowerCase(c));
        if (upper >= 0 && c >= 'A' && c <= 'Z') return UPPER_ACCENTED[upper];
        if (c == '!') return "¡";
        if (c == '?') return "¿";
        return String.valueOf(c);
    }

    /** The en-XA form of one text: accented, padded by about [EXPANSION] of its length, in brackets. */
    public static String accented(String text) {
        StringBuilder out = new StringBuilder(text.length() * 2 + 8);
        int visible = 0;
        boolean letters = false;
        Matcher m = PLACEHOLDER.matcher(text);
        int at = 0;
        boolean barePercent = false;
        while (at < text.length()) {
            if (text.charAt(at) == '%' && m.find(at) && m.start() == at) {
                out.append(m.group());
                at = m.end();
                barePercent = false;
                continue;
            }
            char c = text.charAt(at++);
            if (Character.isLetter(c)) letters = true;
            out.append(accent(c));
            barePercent = c == '%';
            visible++;
        }
        if (!letters) return text;
        out.insert(0, '[');
        // A text ending in a bare percent sign ("Battery 14%") takes the padding after a no-break space: after a
        // plain space, "% one" would read as a placeholder (flag ' ', conversion 'o') that the source never had.
        out.append(barePercent ? '\u00A0' : ' ').append(padding((int) Math.ceil(visible * EXPANSION))).append(']');
        return out.toString();
    }

    /** Whole padding words, at least one, together at least [length] characters long. */
    static String padding(int length) {
        StringBuilder out = new StringBuilder();
        for (int i = 0; out.length() == 0 || out.length() < length; i++) {
            if (out.length() > 0) out.append(' ');
            out.append(PADDING[i % PADDING.length]);
        }
        return out.toString();
    }

    /**
     * One entry of a core table: a text, or a plural's forms by CLDR category (`{"one": "…", "other": "…"}`), the
     * two shapes `CoreLocalization.Entry` reads. Anything else is returned as it is.
     */
    public static Object entry(Object value) {
        if (value instanceof String) return accented((String) value);
        if (value instanceof Map) {
            Map<String, Object> forms = new LinkedHashMap<>();
            for (Map.Entry<?, ?> form : ((Map<?, ?>) value).entrySet()) {
                Object text = form.getValue();
                forms.put(String.valueOf(form.getKey()), text instanceof String ? accented((String) text) : text);
            }
            return forms;
        }
        return value;
    }
}
