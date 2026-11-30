package uk.gcartee.encore.app.playback

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.pow
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import uk.gcartee.encore.app.playback.CrossfadeRules.Align
import uk.gcartee.encore.app.playback.audio.AudioEngine
import uk.gcartee.encore.app.playback.audio.EqSettings
import uk.gcartee.encore.app.playback.audio.Loudness
import uk.gcartee.encore.app.playback.audio.PeakLimiter
import uk.gcartee.encore.app.ui.player.SHARE_LINES_MAX
import uk.gcartee.encore.app.ui.player.shareLyricText
import uk.gcartee.encore.app.ui.player.togglePicked

/** ADR android-0012: loudness normalisation, the crossfade's lining up and sharing a lyric. */
class PlaybackGapsTest {
    @Test
    fun aSongsOwnGainOutsideAnAlbumAndTheAlbumsInside() {
        assertEquals(-6.5f, Loudness.gainDb(-6.5, -4.0, albumRun = false), 0f)
        assertEquals(-4.0f, Loudness.gainDb(-6.5, -4.0, albumRun = true), 0f)
        assertEquals("only the album's is known", -4.0f, Loudness.gainDb(null, -4.0, albumRun = false), 0f)
        assertEquals("only the song's is known", -6.5f, Loudness.gainDb(-6.5, null, albumRun = true), 0f)
        assertEquals("nothing known: left alone", 0f, Loudness.gainDb(null, null, albumRun = false), 0f)
        assertEquals(0f, Loudness.gainDb(Double.NaN, null, albumRun = false), 0f)
        assertEquals(Loudness.MAX_GAIN_DB, Loudness.gainDb(90.0, null, albumRun = false), 0f)
        assertEquals(Loudness.MIN_GAIN_DB, Loudness.gainDb(-90.0, null, albumRun = false), 0f)
    }

    @Test
    fun theGainJoinsTheEqualizersPreamp() {
        val off = EqSettings(enabled = false, preampDb = 5f)
        assertEquals("no gain changes nothing", off, Loudness.with(off, 0f))
        // Off: the equalizer's own preamp stays out of it.
        assertEquals(EqSettings(enabled = true, preampDb = -6f), Loudness.with(off, -6f))
        assertEquals(-1f, Loudness.with(off.copy(enabled = true), -6f).preampDb, 0f)
    }

    @Test
    fun eachSongStartsAtItsOwnGainFromItsFirstSample() {
        val engine = AudioEngine(48_000, 1, true)
        for (db in listOf(-6f, -12f)) {
            engine.startStream(0)
            val out = run(engine, FloatArray(480) { 0.5f }, Loudness.with(EqSettings(), db))
            val wanted = 0.5f * 10.0.pow(db / 20.0).toFloat()
            assertEquals("first sample at $db dB", wanted, out.first(), 1e-4f)
            assertEquals(wanted, out.last(), 1e-4f)
        }
        // A song with no gain after one with it: bit for bit.
        engine.startStream(0)
        assertEquals(0.5f, run(engine, FloatArray(480) { 0.5f }, EqSettings()).first(), 0f)
    }

    @Test
    fun aBoostedSongNeverClips() {
        val out = run(AudioEngine(48_000, 1, true), FloatArray(4_800) { if (it % 2 == 0) 0.9f else -0.9f }, Loudness.with(EqSettings(), 12f))
        assertTrue(out.all { kotlin.math.abs(it) <= PeakLimiter.CEILING + 1e-6 })
    }

    private fun run(engine: AudioEngine, samples: FloatArray, eq: EqSettings): FloatArray {
        val input = ByteBuffer.allocate(samples.size * 4).order(ByteOrder.nativeOrder())
        samples.forEach { input.putFloat(it) }
        input.flip()
        val out = ByteBuffer.allocate(samples.size * 4).order(ByteOrder.nativeOrder())
        engine.process(input, out, eq, null, 0)
        out.flip()
        return FloatArray(samples.size) { out.getFloat() }
    }

    @Test
    fun theFirstAlignmentMustBeCloseAndLaterOnesMayBeLess() {
        assertEquals(Align.COMMIT, CrossfadeRules.align(25, 0, true))
        assertEquals(Align.RESEEK, CrossfadeRules.align(-26, 0, true))
        assertEquals(Align.COMMIT, CrossfadeRules.align(-50, 1, true))
        assertEquals(Align.RESEEK, CrossfadeRules.align(51, 1, true))
        assertEquals(Align.COMMIT, CrossfadeRules.align(100, 2, true))
        assertEquals(Align.RESEEK, CrossfadeRules.align(101, 2, true))
        // Out of tries or of time: anything within 250 ms still meets; further off doesn't.
        assertEquals(Align.COMMIT, CrossfadeRules.align(250, CrossfadeRules.MAX_TRIES, true))
        assertEquals(Align.COMMIT, CrossfadeRules.align(-200, 1, false))
        assertEquals(Align.GIVE_UP, CrossfadeRules.align(251, CrossfadeRules.MAX_TRIES, true))
        assertEquals(Align.GIVE_UP, CrossfadeRules.align(-278, 1, false))
    }

    /**
     * The two CI runs that failed on 30 November 2026 (API 28): the helper came within 45 ms and
     * 33 ms after one re-seek, was sent again for a closer one, and ended 296 and 278 ms away.
     */
    @Test
    fun theAlignmentsCiThrewAwayAreNowKept() {
        assertEquals(Align.RESEEK, CrossfadeRules.align(-143, 0, true))
        assertEquals(Align.COMMIT, CrossfadeRules.align(-45, 1, true))
        assertEquals(Align.RESEEK, CrossfadeRules.align(-156, 0, true))
        assertEquals(Align.COMMIT, CrossfadeRules.align(33, 1, true))
    }

    @Test
    fun theLeadIsTheUsualCostNotTheLastOne() {
        assertEquals(0L, CrossfadeRules.leadMs(emptyList()))
        assertEquals(169L, CrossfadeRules.leadMs(listOf(169)))
        assertEquals(278L, CrossfadeRules.leadMs(listOf(169, 387)))
        assertEquals("one slow seek doesn't set it", 169L, CrossfadeRules.leadMs(listOf(169, 700, 150)))
    }

    @Test
    fun upToFiveLinesArePickedInSongOrder() {
        var picked = emptyList<Int>()
        for (i in listOf(4, 1, 3, 0, 2)) picked = togglePicked(picked, i)
        assertEquals(listOf(0, 1, 2, 3, 4), picked)
        assertEquals("a sixth isn't added", picked, togglePicked(picked, 9))
        assertEquals(SHARE_LINES_MAX - 1, togglePicked(picked, 2).size)
        assertTrue(togglePicked(listOf(2), 2).isEmpty())
    }

    @Test
    fun aSharedLyricIsTheLinesAndTheSong() {
        assertEquals("First line\nSecond line\n\nA Song by Someone", shareLyricText(listOf("First line", "Second line"), "A Song", "Someone"))
    }
}
