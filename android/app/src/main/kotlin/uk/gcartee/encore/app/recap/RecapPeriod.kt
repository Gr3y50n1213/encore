package uk.gcartee.encore.app.recap

import java.time.LocalDate
import java.time.Month
import java.time.format.TextStyle
import java.util.Locale

/**
 * What a story is of, as one number the app can hold and save: a year (2026), or a month
 * of one (202611).
 */
object RecapPeriod {
    fun month(year: Int, month: Int): Int = year * 100 + month

    fun yearOf(code: Int): Int = if (code > 9999) code / 100 else code

    fun monthOf(code: Int): Int? = if (code > 9999) (code % 100).takeIf { it in 1..12 } else null

    /** The app's words are English, so the month's name is too. */
    fun monthName(month: Int): String = Month.of(month).getDisplayName(TextStyle.FULL, Locale.ENGLISH)

    /** "2026" or "November". */
    fun label(code: Int): String = monthOf(code)?.let(::monthName) ?: code.toString()

    /** The months a monthly recap is offered for: the one running, then the one before. */
    fun recentMonths(today: LocalDate): List<Int> =
        listOf(today, today.minusMonths(1)).map { month(it.year, it.monthValue) }
}
