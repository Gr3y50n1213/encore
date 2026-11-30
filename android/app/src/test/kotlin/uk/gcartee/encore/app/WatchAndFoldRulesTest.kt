package uk.gcartee.encore.app

import androidx.compose.ui.unit.IntSize
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import uk.gcartee.encore.app.core.DownloadView
import uk.gcartee.encore.app.core.NOT_DOWNLOADED
import uk.gcartee.encore.app.core.SERVER_AWAY
import uk.gcartee.encore.app.ui.components.PanePlace
import uk.gcartee.encore.app.ui.components.paneFor
import uk.gcartee.encore.app.ui.drag.DropPlace
import uk.gcartee.encore.app.ui.drag.dropTip
import uk.gcartee.encore.app.ui.drag.guestRefuses
import uk.gcartee.encore.app.ui.fold.Posture
import uk.gcartee.encore.app.ui.input.WakeTouchGuard
import uk.gcartee.encore.app.wear.PendingPlays
import uk.gcartee.encore.app.wear.Unrecorded
import uk.gcartee.encore.app.wear.Waiting
import uk.gcartee.encore.app.wear.WatchForget
import uk.gcartee.encore.wearlink.WatchPlay

/** ADR android-0018's rules that need no device. */
class WatchAndFoldRulesTest {
    @Test
    fun songsOfAServerThatIsAwayDimUnlessDownloaded() {
        val view = DownloadView(online = true, outOfReach = setOf(1L, 2L), playableOffline = setOf(2L))
        assertFalse(view.canPlay(1))
        assertTrue(view.canPlay(2))
        assertTrue(view.canPlay(3))
        assertEquals(SERVER_AWAY, view.whyNot())
        assertEquals(NOT_DOWNLOADED, view.copy(online = false).whyNot())
    }

    @Test
    fun refusalsSayWhyAndGuestSavesNothing() {
        assertEquals("No", dropTip(DropPlace.Refused("No")))
        assertTrue(guestRefuses(DropPlace.Liked))
        assertTrue(guestRefuses(DropPlace.Playlist(1, "Road Trip")))
        assertFalse(guestRefuses(DropPlace.PlayNext))
        assertFalse(guestRefuses(DropPlace.UpNext()))
    }

    @Test
    fun sheetsAndDialogsKeepToOneSideOfTheFold() {
        val window = IntSize(2000, 1800)
        assertNull(paneFor(Posture.Flat, window))
        // Below a tabletop hinge: centred on the lower half.
        assertEquals(PanePlace(0, 475, 2000, 850), paneFor(Posture.Tabletop(900, 950), window))
        // Left of a book hinge.
        assertEquals(PanePlace(-520, 0, 960, 1800), paneFor(Posture.Book(960, 1040), window))
    }

    @Test
    fun anotherWindowsGuardWakesWithTheScreen() {
        val waking = WakeTouchGuard.Waking()
        val main = WakeTouchGuard(waking)
        val sheet = WakeTouchGuard(waking)
        main.woke(1_000)
        assertTrue(sheet.swallow(starts = true, ends = true, downTimeMs = 1_050))
        assertFalse(sheet.swallow(starts = true, ends = true, downTimeMs = 2_000))
    }

    @Test
    fun playsFromTimesNothingWasRecordedAreKnown() {
        var saved = Unrecorded.note("", recording = false, now = 100)
        saved = Unrecorded.note(saved, recording = false, now = 150)
        assertTrue(Unrecorded.overlaps(saved, 500, 600))
        saved = Unrecorded.note(saved, recording = true, now = 200)
        assertTrue(Unrecorded.overlaps(saved, 150, 160))
        assertTrue(Unrecorded.overlaps(saved, 50, 120))
        assertFalse(Unrecorded.overlaps(saved, 201, 300))
        assertFalse(Unrecorded.overlaps(saved, 10, 99))
    }

    @Test
    fun linesOnDiskRoundTripAndRemovedProfilesAreForgotten() {
        val play = WatchPlay("0a1b2c-2a", 5, -60, 7, WatchPlay.Ending.STOPPED)
        assertEquals(play, PendingPlays.parse(PendingPlays.line(play)))
        assertNull(PendingPlays.parse("rubbish"))
        val song = Waiting("p", 1, 2, 0, 3, "A\ttitle", "Marigold Ave", "")
        assertEquals(song.copy(title = "A title"), Waiting.parse(song.line()))
        assertEquals(setOf("b") to setOf("a"), WatchForget.step(setOf("a", "b"), emptySet(), setOf("b")))
        assertEquals(setOf("a", "b") to emptySet<String>(), WatchForget.step(setOf("b"), setOf("a"), setOf("a", "b")))
    }
}
