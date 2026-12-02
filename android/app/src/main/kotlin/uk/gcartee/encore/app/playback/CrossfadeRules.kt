package uk.gcartee.encore.app.playback

import uk.gcartee.encore.app.playback.audio.CrossfadeChoice

/**
 * Whether this song crossfades into the next, and for how long (plan section 8: optional, 1 to
 * 12 seconds, automatically off inside gapless albums; ADR android-0011). Pure, unit-tested;
 * CorePlayback gathers the facts.
 */
object CrossfadeRules {
    /** What decides for one song. Disc and track numbers as the library has them (null: unknown). */
    data class Song(val albumId: Long?, val disc: Int?, val track: Int?, val durationMs: Long)

    data class Facts(
        val choice: CrossfadeChoice,
        /** The music plays on this device (not a TV, not Cast). */
        val onThisDevice: Boolean,
        val repeatOne: Boolean,
        val current: Song,
        /** What plays when this song ends by itself; null at the end of the queue. */
        val next: Song?,
        /** The player's own length for the current song (the library's when unknown) and where it is. */
        val durationMs: Long,
        val positionMs: Long,
        /** The sleep timer stops after this song, or is fading now. */
        val sleepStopsHere: Boolean = false,
        /** A Minutes sleep timer ends this many ms from now; null: none. */
        val sleepEndsInMs: Long? = null,
    )

    /** Every crossfade starts this long before the fade at the earliest (the helper player's lead). */
    const val LEAD_MS = 8_000L

    /** Shorter than this, it isn't worth it: no crossfade. */
    const val MIN_FADE_MS = 1_000L

    /** A sleep timer ending within this of the song's end (plus the fade) turns crossfade off. */
    const val SLEEP_MARGIN_MS = 15_000L

    /** What lining the two players up does next ([align]). */
    enum class Align { RESEEK, COMMIT, GIVE_UP }

    /** A join this far off still counts as meeting in time, when nothing better can be had. */
    const val MAX_DELTA_MS = 250L

    /** The most re-seeks of the helper player. */
    const val MAX_TRIES = 3

    /** How close the players must be to commit after 0, 1 and 2 re-seeks. */
    private val GOOD_ENOUGH_MS = longArrayOf(25, 50, 100)

    /**
     * The helper player is [deltaMs] off after [tries] re-seeks. A re-seek costs a different time
     * every attempt on a busy device, so the next one can well land further off than this one:
     * the closeness asked for widens with each attempt, and a good alignment is not thrown away
     * for a gamble (ADR android-0012). [timeForAnother]: a re-seek could still settle in time.
     */
    fun align(deltaMs: Long, tries: Int, timeForAnother: Boolean): Align {
        val off = kotlin.math.abs(deltaMs)
        val good = GOOD_ENOUGH_MS.getOrElse(tries) { MAX_DELTA_MS }
        return when {
            off <= good -> Align.COMMIT
            tries < MAX_TRIES && timeForAnother -> Align.RESEEK
            off <= MAX_DELTA_MS -> Align.COMMIT
            else -> Align.GIVE_UP
        }
    }

    /**
     * How far ahead to seek the helper: the median of what its start and seeks have cost so far,
     * so one slow or quick seek doesn't send the next one wide.
     */
    fun leadMs(costsMs: List<Long>): Long {
        if (costsMs.isEmpty()) return 0
        val sorted = costsMs.sorted()
        return (sorted[(sorted.size - 1) / 2] + sorted[sorted.size / 2]) / 2
    }

    /** The fade in ms; 0 means this song plays to its end and the next follows gaplessly, as with crossfade off. */
    fun fadeMs(f: Facts): Long {
        if (!f.choice.on || !f.onThisDevice || f.repeatOne) return 0
        val next = f.next ?: return 0
        if (gapless(f.current, next)) return 0
        if (f.sleepStopsHere) return 0
        val duration = if (f.durationMs > 0) f.durationMs else f.current.durationMs
        if (duration <= 0) return 0
        val wanted = f.choice.seconds.coerceIn(CrossfadeChoice.MIN_SECONDS, CrossfadeChoice.MAX_SECONDS) * 1_000L
        // The sleep timer's own fade and stop come first: no crossfade into a song it would end.
        val left = duration - f.positionMs
        if (f.sleepEndsInMs != null && f.sleepEndsInMs < left + wanted + SLEEP_MARGIN_MS) return 0
        var fade = minOf(wanted, duration - LEAD_MS)
        if (next.durationMs > 0) fade = minOf(fade, next.durationMs / 2)
        return if (fade >= MIN_FADE_MS) fade else 0
    }

    /**
     * Why [fadeMs] is 0, in a sentence for Settings; null when crossfade is off or the song does
     * fade. The same checks in the same order as [fadeMs].
     */
    fun whyNot(f: Facts): String? {
        if (!f.choice.on) return null
        if (!f.onThisDevice) return "No crossfade: the music is playing on another device."
        if (f.repeatOne) return "No crossfade: Repeat One is on."
        val next = f.next ?: return "No crossfade: it was the last song in the queue."
        if (gapless(f.current, next)) return "No crossfade: the next song follows on the same album, so it stays gapless."
        if (f.sleepStopsHere) return "No crossfade: the sleep timer ends here."
        val duration = if (f.durationMs > 0) f.durationMs else f.current.durationMs
        if (duration <= 0) return "No crossfade: the song's length isn't known."
        val wanted = f.choice.seconds.coerceIn(CrossfadeChoice.MIN_SECONDS, CrossfadeChoice.MAX_SECONDS) * 1_000L
        val left = duration - f.positionMs
        if (f.sleepEndsInMs != null && f.sleepEndsInMs < left + wanted + SLEEP_MARGIN_MS) return "No crossfade: the sleep timer ends soon."
        return if (fadeMs(f) <= 0) "No crossfade: the song or the next one is too short." else null
    }

    /**
     * Two songs meant to run into each other: the next track of the same album (or the first
     * track of its next disc). Live albums, classical works and DJ mixes are albums played in
     * order; the library can't say which albums are gapless, so every album played in order is
     * treated as one. With the numbers unknown, the same album counts as in order.
     */
    fun gapless(a: Song, b: Song): Boolean {
        if (a.albumId == null || a.albumId != b.albumId) return false
        val at = a.track ?: return true
        val bt = b.track ?: return true
        val ad = a.disc ?: 1
        val bd = b.disc ?: 1
        return (bd == ad && bt == at + 1) || (bd == ad + 1 && bt <= 1)
    }
}
