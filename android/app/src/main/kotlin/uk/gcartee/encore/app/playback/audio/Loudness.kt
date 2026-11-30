package uk.gcartee.encore.app.playback.audio

import uk.gcartee.encore.app.playback.PlaybackPrefs

/**
 * Loudness normalisation (plan section 8; ADR android-0012): the gain the library gives for a
 * song (ReplayGain tags, or a server's own measurement, in dB) applied in the app's audio step.
 * Pure, unit-tested.
 */
object Loudness {
    /** A tag outside this is taken as a mistake and held here. */
    const val MIN_GAIN_DB = -24f
    const val MAX_GAIN_DB = 12f

    /**
     * The gain in dB for one song. Inside an album played in order ([albumRun]) the album's gain
     * keeps its quiet and loud songs as they were made; otherwise the song's own. Either stands
     * in for the other when only one is known; with neither the song is left alone.
     */
    fun gainDb(trackDb: Double?, albumDb: Double?, albumRun: Boolean): Float {
        val wanted = if (albumRun) albumDb ?: trackDb else trackDb ?: albumDb
        if (wanted == null || wanted.isNaN()) return 0f
        return wanted.toFloat().coerceIn(MIN_GAIN_DB, MAX_GAIN_DB)
    }

    /**
     * [eq] with [gainDb] added to its preamp, so one step does both and the limiter holds a
     * boosted song below full scale. With the equalizer off, only the gain is left.
     */
    fun with(eq: EqSettings, gainDb: Float): EqSettings = when {
        gainDb == 0f -> eq
        eq.enabled -> eq.copy(preampDb = eq.preampDb + gainDb)
        else -> EqSettings(enabled = true, preampDb = gainDb)
    }
}

/**
 * The gain of each song loaded on a player, by media id: CorePlayback writes it as it makes the
 * item, the audio steps (the crossfade helper's too) read it on the audio thread.
 */
object SongGains {
    private const val KEPT = 64

    @Volatile
    private var gains: Map<String, Float> = emptyMap()

    @Synchronized
    fun put(mediaId: String, gainDb: Float) {
        val next = LinkedHashMap(gains)
        next.remove(mediaId)
        next[mediaId] = gainDb
        while (next.size > KEPT) next.remove(next.keys.first())
        gains = next
    }

    /** The gain kept for [mediaId], whether or not normalisation is on (tests read it). */
    fun knownDb(mediaId: String): Float? = gains[mediaId]

    /** What to apply to [mediaId] now: 0 with normalisation off or nothing known. */
    fun dbFor(mediaId: String): Float = if (PlaybackPrefs.choice.value.normalise) gains[mediaId] ?: 0f else 0f
}
