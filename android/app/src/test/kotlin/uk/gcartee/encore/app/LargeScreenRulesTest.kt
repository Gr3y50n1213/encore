package uk.gcartee.encore.app

import android.view.KeyEvent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.unit.IntRect
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import uk.gcartee.encore.app.ui.drag.DropPlace
import uk.gcartee.encore.app.ui.drag.dragText
import uk.gcartee.encore.app.ui.drag.dropMessage
import uk.gcartee.encore.app.ui.drag.edgeScroll
import uk.gcartee.encore.app.ui.drag.insertionIndex
import uk.gcartee.encore.app.ui.drag.moveTarget
import uk.gcartee.encore.app.ui.drag.zonesAt
import uk.gcartee.encore.app.ui.fold.Posture
import uk.gcartee.encore.app.ui.fold.postureOf
import uk.gcartee.encore.app.ui.fold.splitAreas
import uk.gcartee.encore.app.ui.input.Shortcut
import uk.gcartee.encore.app.ui.input.WakeTouchGuard
import uk.gcartee.encore.app.ui.input.shortcutFor
import uk.gcartee.encore.app.wear.WatchSend

/** Boards 03, 29, 36 and 43: the rules behind large screens, input and drag and drop. */
class LargeScreenRulesTest {
    @Test
    fun keyboardShortcuts() {
        fun key(code: Int, ctrl: Boolean = false, alt: Boolean = false, shift: Boolean = false, repeat: Int = 0) =
            shortcutFor(code, ctrl, alt, shift, repeat)
        assertEquals(Shortcut.PlayPause, key(KeyEvent.KEYCODE_SPACE))
        assertEquals(Shortcut.Search, key(KeyEvent.KEYCODE_F, ctrl = true))
        assertEquals(Shortcut.Next, key(KeyEvent.KEYCODE_DPAD_RIGHT, ctrl = true))
        assertEquals(Shortcut.Previous, key(KeyEvent.KEYCODE_DPAD_LEFT, ctrl = true))
        assertEquals(Shortcut.SelectAll, key(KeyEvent.KEYCODE_A, ctrl = true))
        assertEquals(Shortcut.Undo, key(KeyEvent.KEYCODE_Z, ctrl = true))
        assertEquals(Shortcut.SeekForward, key(KeyEvent.KEYCODE_DPAD_RIGHT, shift = true))
        assertEquals(Shortcut.SeekBack, key(KeyEvent.KEYCODE_DPAD_LEFT, shift = true))
        assertEquals(Shortcut.Back, key(KeyEvent.KEYCODE_DPAD_LEFT, alt = true))
        assertEquals(Shortcut.Library, key(KeyEvent.KEYCODE_3, ctrl = true))
        assertEquals(Shortcut.Settings, key(KeyEvent.KEYCODE_COMMA, ctrl = true))
        assertEquals(Shortcut.Copy, key(KeyEvent.KEYCODE_C, ctrl = true))
        assertEquals(Shortcut.Refresh, key(KeyEvent.KEYCODE_F5))
        assertNull(key(KeyEvent.KEYCODE_ESCAPE))
        assertNull(key(KeyEvent.KEYCODE_DPAD_RIGHT, alt = true))
        // Plain letters and arrows are the focused control's; a held key acts once.
        assertNull(key(KeyEvent.KEYCODE_F))
        assertNull(key(KeyEvent.KEYCODE_DPAD_RIGHT))
        assertNull(key(KeyEvent.KEYCODE_SPACE, repeat = 1))
        assertNull(key(KeyEvent.KEYCODE_F, ctrl = true, alt = true))
        assertNull(key(KeyEvent.KEYCODE_Z, ctrl = true, shift = true))
    }

    @Test
    fun aTouchAsTheScreenWakesDoesNothing() {
        val guard = WakeTouchGuard()
        // Nothing woke yet.
        assertFalse(guard.swallow(starts = true, ends = false, downTimeMs = 10))
        guard.woke(1_000)
        // Landed 100 ms after waking: the whole gesture goes, however long it lasts.
        assertTrue(guard.swallow(starts = true, ends = false, downTimeMs = 1_100))
        assertTrue(guard.swallow(starts = false, ends = false, downTimeMs = 1_100))
        assertTrue(guard.swallow(starts = false, ends = true, downTimeMs = 1_100))
        // The next one acts.
        assertFalse(guard.swallow(starts = true, ends = false, downTimeMs = 1_150))
        assertFalse(guard.swallow(starts = false, ends = true, downTimeMs = 1_150))
        // One reported just before the screen did is part of the waking; one well before isn't.
        assertTrue(guard.swallow(starts = true, ends = true, downTimeMs = 980))
        assertFalse(guard.swallow(starts = true, ends = true, downTimeMs = 900))
    }

    @Test
    fun postures() {
        assertEquals(Posture.Tabletop(500, 520), postureOf(true, horizontal = true, separating = true, 0, 500, 800, 520))
        assertEquals(Posture.Flat, postureOf(false, horizontal = true, separating = false, 0, 500, 800, 500))
        assertEquals(Posture.Book(400, 400), postureOf(true, horizontal = false, separating = false, 400, 0, 400, 900))
        assertEquals(Posture.Book(400, 440), postureOf(false, horizontal = false, separating = true, 400, 0, 440, 900))
        assertEquals(Posture.Flat, postureOf(false, horizontal = false, separating = false, 400, 0, 400, 900))
    }

    @Test
    fun nothingIsPlacedOnTheHinge() {
        assertEquals(
            IntRect(0, 0, 800, 500) to IntRect(0, 520, 800, 1000),
            splitAreas(Posture.Tabletop(500, 520), 0, 0, 800, 1000),
        )
        // A container that starts beside a rail.
        assertEquals(
            IntRect(0, 0, 320, 900) to IntRect(360, 0, 720, 900),
            splitAreas(Posture.Book(400, 440), 80, 0, 720, 900),
        )
        assertNull(splitAreas(Posture.Book(400, 440), 500, 0, 300, 900))
        assertNull(splitAreas(Posture.Flat, 0, 0, 800, 1000))
    }

    @Test
    fun theTopmostSmallestZoneTakesTheDrop() {
        val zones = listOf(
            Triple("page", 0, Rect(0f, 0f, 1000f, 1000f)),
            Triple("row", 0, Rect(0f, 0f, 200f, 50f)),
            Triple("shelf", 1, Rect(0f, 0f, 300f, 1000f)),
        )
        assertEquals(listOf("shelf", "row", "page"), zonesAt(zones, Offset(10f, 10f), 0))
        assertEquals(listOf("page"), zonesAt(zones, Offset(500f, 500f), 0))
        // Now Playing covers the pages and the shelf.
        assertEquals(emptyList<String>(), zonesAt(zones, Offset(10f, 10f), 2))
    }

    @Test
    fun insertingAndMovingRows() {
        val rows = listOf(Triple(0, 100f, 50f), Triple(1, 150f, 50f))
        assertEquals(0, insertionIndex(rows, 110f))
        assertEquals(1, insertionIndex(rows, 140f))
        assertEquals(1, insertionIndex(rows, 160f))
        assertEquals(2, insertionIndex(rows, 500f))
        assertNull(insertionIndex(emptyList(), 10f))
        // Dropped before the row two below, a row ends one below; dragged up it takes the gap.
        assertEquals(1, moveTarget(0, 2))
        assertEquals(1, moveTarget(3, 1))
        assertEquals(2, moveTarget(2, 3))
    }

    @Test
    fun listsScrollNearTheirEdges() {
        assertEquals(0f, edgeScroll(200f, 400f, 20f), 0f)
        assertEquals(-20f, edgeScroll(0f, 400f, 20f), 0.01f)
        assertEquals(10f, edgeScroll(380f, 400f, 20f), 0.01f)
    }

    @Test
    fun whatTheDropSays() {
        val trip = DropPlace.Playlist(1, "Road Trip")
        assertEquals("Added 3 songs to Road Trip", dropMessage(trip, 3, 0))
        assertEquals("Added 2 songs to Road Trip · 1 already there", dropMessage(trip, 2, 1))
        assertEquals("Already in Road Trip", dropMessage(trip, 0, 2))
        assertEquals("Liked 1 song", dropMessage(DropPlace.Liked, 1, 0))
        assertEquals("Slow Burn Season · Marigold Ave", dragText("Slow Burn Season", "Marigold Ave"))
    }

    @Test
    fun sendingToTheWatch() {
        assertEquals("Sent 2 songs to your watch", WatchSend.summary(2, 0, 0))
        assertEquals("Download it to this phone first", WatchSend.summary(0, 1, 0))
        assertEquals("Sent 1 song to your watch. 3 songs not downloaded to this phone", WatchSend.summary(1, 3, 0))
        val key = WatchSend.key("a-profile", 42)
        assertTrue(uk.gcartee.encore.wearlink.KeptSong.isSafeKey(key))
        assertTrue(key.endsWith("-2a"))
        assertFalse(key.contains("profile"))
    }
}
