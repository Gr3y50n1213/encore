package uk.gcartee.encore.wearlink

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import uk.gcartee.encore.wear.KeptStore
import uk.gcartee.encore.wear.PlayClock
import uk.gcartee.encore.wear.PlayTracker
import uk.gcartee.encore.wear.keptProgress

/** ADR android-0018: plays made on the watch, and songs that leave with their profile. */
class WatchPlayTest {
    @get:Rule
    val folder = TemporaryFolder()

    private class Clock : PlayClock {
        var at = 0L
        override fun utcMs() = 1_700_000_000_000 + at
        override fun steadyMs() = at
        override fun offsetMinutes(atUtcMs: Long) = 60
    }

    @Test
    fun onlyTheTimeASongSoundsIsCounted() {
        val clock = Clock()
        val plays = ArrayList<WatchPlay>()
        val tracker = PlayTracker(clock) { plays += it }
        tracker.sounding("abc-1", true)
        clock.at = 5_000
        tracker.sounding("abc-1", false)
        clock.at = 60_000
        tracker.sounding("abc-1", true)
        clock.at = 63_000
        tracker.close(WatchPlay.Ending.SKIPPED)
        assertEquals(listOf(WatchPlay("abc-1", 1_700_000_000_000, 60, 8_000, WatchPlay.Ending.SKIPPED)), plays)
        // Closed twice, and a song that hardly sounded, leave nothing more.
        tracker.close(WatchPlay.Ending.STOPPED)
        tracker.sounding("abc-2", true)
        clock.at = 63_400
        tracker.close(WatchPlay.Ending.STOPPED)
        assertEquals(1, plays.size)
    }

    @Test
    fun playsAndForgottenProfilesRoundTrip() {
        val play = WatchPlay("0a1b2c-2a", 1_700_000_000_000, -300, 90_000, WatchPlay.Ending.FINISHED)
        assertEquals(play, WatchPlayCodec.decode(values(WatchPlayCodec.encode(play))))
        assertTrue(play.path.startsWith(Paths.PLAYS))
        assertNull(WatchPlayCodec.decode(values(WatchPlayCodec.encode(play) + ("key" to "../up"))))
        assertNull(WatchPlayCodec.decode(values(WatchPlayCodec.encode(play) + ("end" to "LOUD"))))
        assertEquals(42L, KeptSong.songOf("0a1b2c-2a"))
        assertNull(KeptSong.songOf("nothing"))
        assertEquals("0a1b2c", KeptSong.profileOf("0a1b2c-2a"))
        assertEquals(setOf("aa", "bb"), ForgetCodec.decode(values(ForgetCodec.encode(listOf("bb", "aa")))))
    }

    @Test
    fun aRemovedProfilesSongsGoAndOthersStay() {
        val dir = folder.newFolder("kept")
        listOf("aaa-1.meta", "aaa-1.audio", "bbb-2.meta", "bbb-2.audio").forEach { java.io.File(dir, it).writeText("x") }
        KeptStore.removeProfiles(dir, setOf("aaa"))
        assertEquals(listOf("bbb-2.audio", "bbb-2.meta"), dir.list()!!.sorted())
    }

    @Test
    fun theRingStaysOnTheDial() {
        assertEquals(0f, keptProgress(500, 0), 0f)
        assertEquals(0.5f, keptProgress(30_000, 60_000), 0f)
        assertEquals(1f, keptProgress(90_000, 60_000), 0f)
    }

    private fun values(map: Map<String, Any>) = object : WireValues {
        override fun string(key: String) = map[key] as? String
        override fun long(key: String) = map[key] as? Long
        override fun boolean(key: String) = map[key] as? Boolean
    }
}
