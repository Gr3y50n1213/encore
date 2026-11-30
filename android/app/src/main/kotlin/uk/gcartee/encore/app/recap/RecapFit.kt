package uk.gcartee.encore.app.recap

/** How a card's big words are fitted: smaller, until no word is cut in two. Plain Kotlin, so it is tested. */
object RecapFit {
    /** Each try is this much of the last. */
    const val STEP = 0.94f

    /** As small as a name goes so a long word stays whole. */
    const val SMALLEST_FOR_A_WORD = 0.35f

    /** As small as a name goes to fit its lines, before it ends in an ellipsis. */
    const val SMALLEST_FOR_LINES = 0.75f

    /** Scripts that may break between any two characters. */
    private val BREAKS_ANYWHERE = setOf(
        Character.UnicodeScript.HAN,
        Character.UnicodeScript.HIRAGANA,
        Character.UnicodeScript.KATAKANA,
        Character.UnicodeScript.HANGUL,
        Character.UnicodeScript.THAI,
        Character.UnicodeScript.LAO,
        Character.UnicodeScript.KHMER,
        Character.UnicodeScript.MYANMAR,
    )

    /** Whether any line but the last, ending before one of [lineEnds], stops inside a word. */
    fun breaksAWord(text: String, lineEnds: List<Int>): Boolean = lineEnds.dropLast(1).any { end ->
        end > 0 && end < text.length && inWord(text.codePointBefore(end)) && inWord(text.codePointAt(end))
    }

    private fun inWord(c: Int): Boolean {
        val type = Character.getType(c)
        val mark = type == Character.NON_SPACING_MARK.toInt() || type == Character.COMBINING_SPACING_MARK.toInt()
        return (mark || Character.isLetterOrDigit(c)) && Character.UnicodeScript.of(c) !in BREAKS_ANYWHERE
    }
}
