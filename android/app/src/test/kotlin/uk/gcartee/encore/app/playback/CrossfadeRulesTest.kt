package uk.gcartee.encore.app.playback

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import uk.gcartee.encore.app.playback.CrossfadeRules.Facts
import uk.gcartee.encore.app.playback.CrossfadeRules.Song
import uk.gcartee.encore.app.playback.audio.AudioEffects
import uk.gcartee.encore.app.playback.audio.CrossfadeChoice
import uk.gcartee.encore.app.playback.audio.EqChoice
import uk.gcartee.encore.app.playback.audio.EqPreset

/** ADR android-0011 and plan section 8: when a song crossfades into the next, and for how long. */
class CrossfadeRulesTest {
    private val on = CrossfadeChoice(on = true, seconds = 6)

    private fun song(album: Long? = 1, disc: Int? = 1, track: Int? = 1, ms: Long = 200_000) = Song(album, disc, track, ms)

    private fun facts(
        current: Song = song(album = 1, track = 3),
        next: Song? = song(album = 2, track = 1),
        choice: CrossfadeChoice = on,
        position: Long = 180_000,
    ) = Facts(choice, onThisDevice = true, repeatOne = false, current = current, next = next, durationMs = current.durationMs, positionMs = position)

    @Test
    fun offByDefaultAndWhenTurnedOff() {
        assertFalse(CrossfadeChoice().on)
        assertEquals(0, CrossfadeRules.fadeMs(facts(choice = CrossfadeChoice(on = false, seconds = 6))))
    }

    @Test
    fun betweenSongsOfDifferentAlbumsItIsTheChosenLength() {
        assertEquals(6_000, CrossfadeRules.fadeMs(facts()))
        assertEquals(12_000, CrossfadeRules.fadeMs(facts(choice = CrossfadeChoice(true, 12))))
        assertEquals(1_000, CrossfadeRules.fadeMs(facts(choice = CrossfadeChoice(true, 1))))
    }

    @Test
    fun theNextTrackOfTheSameAlbumStaysGapless() {
        assertEquals(0, CrossfadeRules.fadeMs(facts(song(album = 7, track = 4), song(album = 7, track = 5))))
        // The first track of the next disc follows the last of this one.
        assertEquals(0, CrossfadeRules.fadeMs(facts(song(album = 7, disc = 1, track = 12), song(album = 7, disc = 2, track = 1))))
        // Numbers unknown: the same album counts as in order.
        assertEquals(0, CrossfadeRules.fadeMs(facts(song(album = 7, track = null), song(album = 7, track = null))))
    }

    @Test
    fun theSameAlbumOutOfOrderCrossfades() {
        // Shuffle, or a playlist with two songs of one album: not meant to run together.
        assertEquals(6_000, CrossfadeRules.fadeMs(facts(song(album = 7, track = 2), song(album = 7, track = 9))))
        assertEquals(6_000, CrossfadeRules.fadeMs(facts(song(album = 7, track = 5), song(album = 7, track = 4))))
        // No album on either: nothing ties them.
        assertEquals(6_000, CrossfadeRules.fadeMs(facts(song(album = null), song(album = null))))
    }

    @Test
    fun repeatOneTheEndOfTheQueueAndATvMeanNoCrossfade() {
        assertEquals(0, CrossfadeRules.fadeMs(facts().copy(repeatOne = true)))
        assertEquals(0, CrossfadeRules.fadeMs(facts(next = null)))
        assertEquals(0, CrossfadeRules.fadeMs(facts().copy(onThisDevice = false)))
    }

    @Test
    fun theSleepTimerComesFirst() {
        assertEquals(0, CrossfadeRules.fadeMs(facts().copy(sleepStopsHere = true)))
        // Ends 20 s from now, the song in 20 s: it would end inside the next song's fade.
        assertEquals(0, CrossfadeRules.fadeMs(facts().copy(sleepEndsInMs = 20_000)))
        // An hour away: no effect.
        assertEquals(6_000, CrossfadeRules.fadeMs(facts().copy(sleepEndsInMs = 3_600_000)))
    }

    @Test
    fun shortSongsGetAShorterFadeOrNone() {
        // The next song is 6 s long: at most half of it fades.
        assertEquals(3_000, CrossfadeRules.fadeMs(facts(next = song(album = 2, ms = 6_000))))
        // This song is 12 s: the helper needs 8 s of lead, so 4 s is left for the fade.
        assertEquals(4_000, CrossfadeRules.fadeMs(facts(current = song(album = 1, ms = 12_000), position = 0)))
        // Too short for any.
        assertEquals(0, CrossfadeRules.fadeMs(facts(current = song(album = 1, ms = 8_500), position = 0)))
        assertEquals(0, CrossfadeRules.fadeMs(facts(next = song(album = 2, ms = 1_500))))
    }

    @Test
    fun whenItDoesNotFadeTheAppSaysWhy_andSaysNothingWhenItDoes() {
        val cases = listOf(
            facts(),
            facts().copy(repeatOne = true),
            facts(next = null),
            facts().copy(onThisDevice = false),
            facts(song(album = 7, track = 4), song(album = 7, track = 5)),
            facts().copy(sleepStopsHere = true),
            facts().copy(sleepEndsInMs = 20_000),
            facts(next = song(album = 2, ms = 1_500)),
            facts(current = song(album = 1, ms = 8_500), position = 0),
            facts(choice = CrossfadeChoice(on = false, seconds = 6)),
        )
        for (f in cases) {
            val faded = CrossfadeRules.fadeMs(f) > 0
            val why = CrossfadeRules.whyNot(f)
            when {
                !f.choice.on -> assertEquals("off says nothing", null, why)
                faded -> assertEquals("a song that fades has no reason", null, why)
                else -> assertTrue("a song that doesn't fade says why: $f", why != null && why.startsWith("No crossfade:"))
            }
        }
        assertTrue(CrossfadeRules.whyNot(facts(song(album = 7, track = 4), song(album = 7, track = 5)))!!.contains("same album"))
    }

    @Test
    fun gaplessIsOnlyTheNextTrackOfTheSameAlbum() {
        assertTrue(CrossfadeRules.gapless(song(album = 3, track = 1), song(album = 3, track = 2)))
        assertFalse(CrossfadeRules.gapless(song(album = 3, track = 1), song(album = 4, track = 2)))
        assertFalse(CrossfadeRules.gapless(song(album = 3, disc = 1, track = 1), song(album = 3, disc = 2, track = 2)))
        assertTrue(CrossfadeRules.gapless(song(album = 3, disc = null, track = 1), song(album = 3, disc = 1, track = 2)))
    }

    @Test
    fun savedGainsAreReadBackSafely() {
        assertEquals(listOf(1f, -2f, 3f, 0f, 0f, 0f, 0f, 0f, 0f, 12f), AudioEffects.parseGains("1,-2,3,0,0,0,0,0,0,40"))
        assertEquals(List(10) { 0f }, AudioEffects.parseGains("1,2,3"))
        assertEquals(List(10) { 0f }, AudioEffects.parseGains(null))
        assertEquals(List(10) { 0f }, AudioEffects.parseGains("x,y"))
    }

    @Test
    fun aPresetsBandsAreItsOwnAndCustomKeepsTheListeners() {
        val custom = List(10) { it.toFloat() }
        assertEquals(EqPreset.ROCK.gainsDb, EqChoice(on = true, preset = EqPreset.ROCK, custom = custom).gainsDb)
        assertEquals(custom, EqChoice(on = true, preset = EqPreset.CUSTOM, custom = custom).gainsDb)
        assertEquals(EqPreset.FLAT, EqPreset.byId("nothing-like-it"))
        assertFalse("off by default", EqChoice().on)
        assertTrue(EqPreset.entries.all { p -> p.gainsDb == null || p.gainsDb.size == 10 })
    }
}
