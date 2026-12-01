package uk.gcartee.encore.app.ui

import org.junit.Assert.assertEquals
import org.junit.Test
import uk.gcartee.encore.app.playback.tv.tvMode
import uk.gcartee.encore.app.ui.library.coverCells
import uk.gcartee.encore.app.ui.player.ShuffleMode
import uk.gcartee.encore.app.ui.player.nextShuffle
import uk.gcartee.encore.app.ui.player.shuffleMode

class ShuffleAndCoverTest {
    @Test
    fun theShuffleButtonGoesOffShuffleSmartOff() {
        assertEquals(ShuffleMode.ON, nextShuffle(ShuffleMode.OFF, anyUpNext = true))
        assertEquals(ShuffleMode.SMART, nextShuffle(ShuffleMode.ON, anyUpNext = true))
        assertEquals(ShuffleMode.OFF, nextShuffle(ShuffleMode.SMART, anyUpNext = true))
        assertEquals(ShuffleMode.OFF, nextShuffle(ShuffleMode.ON, anyUpNext = false))
        assertEquals(ShuffleMode.OFF, shuffleMode(shuffle = false, smart = true))
        assertEquals(ShuffleMode.SMART, shuffleMode(shuffle = true, smart = true))
        assertEquals("smart", tvMode(repeatOne = false, shuffle = true, autoplay = true, smart = true))
    }

    @Test
    fun aCoverMixesItsAlbums() {
        assertEquals(emptyList<Long>(), coverCells(emptyList()))
        assertEquals(listOf(1L), coverCells(listOf(1L)))
        assertEquals(listOf(1L, 2L, 2L, 1L), coverCells(listOf(1L, 2L)))
        assertEquals(listOf(1L, 2L, 3L, 1L), coverCells(listOf(1L, 2L, 3L)))
        assertEquals(listOf(1L, 2L, 3L, 4L), coverCells(listOf(1L, 2L, 3L, 4L, 5L)))
    }
}
