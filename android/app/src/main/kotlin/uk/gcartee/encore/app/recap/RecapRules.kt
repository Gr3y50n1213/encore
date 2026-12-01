package uk.gcartee.encore.app.recap

import java.text.NumberFormat
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.Locale
import uk.gcartee.encore.tokens.EncoreTokens.Recap.Story
import uk.gcartee.encore.tokens.EncoreTokens.Recap.Taps
import uk.gcartee.encore.tokens.EncoreTokens.Recap.Timeline

/**
 * The story's rules (board 39, items 4 and 6; plan section 25, "Story rules"), as plain
 * Kotlin so they are tested on the JVM. The numbers come from design/tokens.json `recap`.
 */
object RecapRules {
    enum class Tap { BACK, FORWARD }

    /** Item 6: the left 35 % goes back, the right 65 % forward. */
    fun tapZone(x: Float, width: Float, rtl: Boolean = false): Tap {
        // Right to left, "back" is on the right: measure from the side the story starts on.
        val fromStart = if (rtl) width - x else x
        return if (width > 0f && fromStart < width * Taps.backZonePercent / 100f) Tap.BACK else Tap.FORWARD
    }

    /** Item 6, GUARD: the first tap within 300 ms of a card appearing is ignored. */
    fun tapCounts(sinceCardShownMs: Long): Boolean = sinceCardShownMs >= Taps.firstTapIgnoredMs

    /** How long a card stays: the beat's own seconds (6 to 8, a list card 9), kept in that range. */
    fun cardMillis(seconds: Int): Long =
        seconds.coerceIn(Story.CardSeconds.min, maxOf(Story.listCardSeconds, Story.CardSeconds.max)).toLong() * 1000L

    private const val DAY_MS = 24L * 60L * 60L * 1000L

    /**
     * Item 6: swipe down closes, and the story resumes where it left off for 30 days. A
     * finished story, or one left longer ago, starts again at the first card.
     */
    fun resumeIndex(saved: Int, savedAtMs: Long, nowMs: Long, finished: Boolean, count: Int): Int {
        if (count <= 0 || finished || saved <= 0) return 0
        val age = nowMs - savedAtMs
        if (age < 0 || age > Taps.resumeWithinDays * DAY_MS) return 0
        return saved.coerceIn(0, count - 1)
    }

    private fun monthDay(token: String): Pair<Int, Int> {
        val parts = token.split('-')
        return (parts.getOrNull(0)?.toIntOrNull() ?: 1) to (parts.getOrNull(1)?.toIntOrNull() ?: 1)
    }

    /**
     * Board 41, "When it is ready": which year's story Home offers on [day]. From 1 December
     * this year's ("so far"), and until 8 January last year's (the final run); else none.
     */
    fun seasonYear(day: LocalDate): Int? {
        val (fromMonth, fromDay) = monthDay(Timeline.soFarFrom)
        val (lockMonth, lockDay) = monthDay(Timeline.lockedFrom)
        return when {
            day.monthValue == fromMonth && day.dayOfMonth >= fromDay -> day.year
            day.monthValue == lockMonth && day.dayOfMonth <= lockDay -> day.year - 1
            else -> null
        }
    }

    /** Whether [day] is in the final run (1 to 8 January), when late plays may still arrive. */
    fun inFinalRun(day: LocalDate): Boolean {
        val (lockMonth, lockDay) = monthDay(Timeline.lockedFrom)
        return day.monthValue == lockMonth && day.dayOfMonth <= lockDay
    }

    /**
     * The seasons turn round south of the equator. The device's region is enough: countries
     * wholly or mostly in the southern hemisphere, plus a southern time zone.
     */
    fun southern(country: String, timeZoneId: String): Boolean =
        country.uppercase(Locale.ROOT) in SOUTHERN ||
            timeZoneId.startsWith("Australia/") || timeZoneId.startsWith("Antarctica/") ||
            timeZoneId == "Pacific/Auckland" || timeZoneId == "Pacific/Chatham"

    private val SOUTHERN = setOf(
        "AR", "AU", "BO", "BR", "BW", "CL", "FJ", "LS", "MG", "MU", "MW", "MZ", "NA", "NC", "NZ",
        "PE", "PY", "SZ", "TO", "UY", "VU", "WS", "ZA", "ZM", "ZW", "AO", "PF", "CK", "FK", "RE",
    )
}

/** Numbers and dates as the screens write them. */
object RecapFormat {
    private val MONTHS = listOf("Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec")

    fun count(n: Long): String = NumberFormat.getIntegerInstance(Locale.getDefault()).format(n)

    fun hour(h: Int): String = when {
        h <= 0 || h >= 24 -> "12 am"
        h < 12 -> "$h am"
        h == 12 -> "12 pm"
        else -> "${h - 12} pm"
    }

    fun month(m: Int): String = MONTHS.getOrElse(m - 1) { "" }

    /** "2026-03-02" as "Mar 2"; anything else as it is. */
    fun day(iso: String): String = runCatching {
        val d = LocalDate.parse(iso)
        "${month(d.monthValue)} ${d.dayOfMonth}"
    }.getOrDefault(iso)

    /** Milliseconds as whole hours, rounded. */
    fun hours(ms: Long): Long = (ms + 30L * 60_000L) / 3_600_000L

    /** The local day the counting reached, never past 31 December of the recap year. */
    fun countedThrough(recap: Recap, zone: ZoneId): String {
        val end = LocalDate.of(recap.year, 12, 31)
        val reached = runCatching { Instant.ofEpochMilli(recap.countedThroughUtcMs).atZone(zone).toLocalDate() }.getOrDefault(end)
        val d = if (reached.isAfter(end)) end else reached
        return "${month(d.monthValue)} ${d.dayOfMonth}"
    }
}
