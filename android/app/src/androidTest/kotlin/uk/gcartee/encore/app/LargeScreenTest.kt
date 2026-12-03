package uk.gcartee.encore.app

import android.os.SystemClock
import android.view.KeyEvent
import androidx.compose.material3.SnackbarHostState
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isFocused
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performMouseInput
import androidx.compose.ui.test.printToString
import androidx.compose.ui.test.rightClick
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.playback.PlaybackHub
import uk.gcartee.encore.app.ui.components.AppActions
import uk.gcartee.encore.app.ui.components.Toaster
import uk.gcartee.encore.app.ui.drag.DragPayload
import uk.gcartee.encore.app.ui.drag.DropPlace
import uk.gcartee.encore.app.ui.drag.DropRunner
import uk.gcartee.encore.core.AlbumSort
import uk.gcartee.encore.core.SongSort
import uk.gcartee.encore.core.StartedFrom

/**
 * Boards 29 and 43 on a device: the keyboard's shortcuts, a mouse's right click, and what a
 * drop does through the core. Runs after the sign-in test, against the Jellyfin replay.
 */
@OptIn(ExperimentalTestApi::class)
@RunWith(AndroidJUnit4::class)
class LargeScreenTest {
    @get:Rule
    val rule = createAndroidComposeRule<MainActivity>()

    private val replayUrl: String? = InstrumentationRegistry.getArguments().getString("replayUrl")

    @Test
    fun keyboardShortcutsAndRightClick() {
        assumeTrue("needs the Jellyfin replay (replayUrl)", replayUrl != null)
        val host = CoreHost.get(rule.activity)
        step("the profile is open") { host.profileOpen.value }
        val album = host.core.albums(AlbumSort.TITLE, 0u, 200u).first { it.songCount >= 2u }
        val songs = host.core.album(album.id).songs
        host.core.play(songs.map { it.id }, 0u, StartedFrom.ALBUM, null)
        rule.runOnUiThread { PlaybackHub.playCurrent(rule.activity) }
        step("the first song plays") { playing() }
        try {
            // A first key after touching only leaves touch mode (Android's own rule).
            // Tab is that key here: it moves the focus and is nobody's shortcut.
            press(KeyEvent.KEYCODE_TAB)
            // Space pauses and plays.
            press(KeyEvent.KEYCODE_SPACE)
            step("Space pauses") { !playing() }
            press(KeyEvent.KEYCODE_SPACE)
            step("Space plays") { playing() }

            // Ctrl+F: Search, with the field focused.
            press(KeyEvent.KEYCODE_F, ctrl = true)
            step("Ctrl+F focuses the search field") {
                rule.onAllNodes(hasSetTextAction() and isFocused()).fetchSemanticsNodes().isNotEmpty()
            }
            rule.runOnUiThread { rule.activity.currentFocus?.clearFocus() }

            // A right click on a song opens the menu a long press opens.
            val bar = hasTestTag("nav-bar") or hasTestTag("nav-rail")
            rule.onNode(hasText("Library") and hasAnyAncestor(bar)).performClick()
            step("Library shows its shelves") { has("Songs") }
            rule.onAllNodes(hasText("Songs")).onFirst().performClick()
            // Whichever order the shelf is in, any of the library's songs that is on screen.
            val titles = host.core.songs(SongSort.TITLE, 0u, 500u).map { it.title }.distinct()
            var title = ""
            step("the songs are listed") {
                title = titles.firstOrNull { has(it) }.orEmpty()
                title.isNotEmpty()
            }
            rule.onAllNodes(hasText(title)).onFirst().performMouseInput { rightClick() }
            step("the song menu opens") { has("Play next") && has("Add to queue") }
        } finally {
            if (runCatching { playing() }.getOrDefault(false)) rule.runOnUiThread { PlaybackHub.togglePlay(rule.activity) }
        }
    }

    @Test
    fun dropsOnTheQueueInsertMoveAndUndo() {
        assumeTrue("needs the Jellyfin replay (replayUrl)", replayUrl != null)
        val host = CoreHost.get(rule.activity)
        step("the profile is open") { host.profileOpen.value }
        // Three different songs; the queue is this device's own, so nothing waits on a server.
        val songs = host.core.songs(SongSort.TITLE, 0u, 200u).distinctBy { it.title }.take(3)
        assertEquals(3, songs.size)
        val actions = AppActions(host, Toaster(SnackbarHostState(), MainScope()), rule.activity, open = {}, openNowPlaying = {})
        val runner = DropRunner(actions)
        // An album dropped anywhere stands for its songs, in order.
        val album = host.core.albums(AlbumSort.TITLE, 0u, 200u).first { it.songCount >= 2u }
        assertEquals(
            host.core.album(album.id).songs.map { it.id },
            runner.songsOf(DragPayload.Album(album.id, album.title, album.artist)).map { it.id },
        )
        host.core.play(songs.map { it.id }, 0u, StartedFrom.ALBUM, null)
        host.core.setShuffle(false)
        fun upNext() = host.core.queue().upNext
        fun shown() {
            rule.runOnUiThread { host.refreshQueue() }
            step("the app shows the queue") { host.queue.value?.upNext?.map { it.uid } == upNext().map { it.uid } }
        }
        shown()
        val was = upNext().map { it.uid }
        assertEquals(2, was.size)
        // A queue row dragged above the first moves there.
        rule.runOnUiThread { runner.drop(DragPayload.Songs(listOf(upNext()[1].song), queueUid = was[1]), DropPlace.UpNext(0)) }
        step("the second row is first") { upNext().map { it.uid } == listOf(was[1], was[0]) }
        // Ctrl+Z undoes it.
        rule.runOnUiThread { assertTrue(runner.undoLast()) }
        step("the order is back") { upNext().map { it.uid } == was }
        shown()
        // A song dropped between rows lands there.
        rule.runOnUiThread { runner.drop(DragPayload.Songs(listOf(songs[0])), DropPlace.UpNext(1)) }
        step("it is second in Up Next") { upNext().size == 3 && upNext()[1].song.id == songs[0].id }
        // Dropped on the player it plays next, and the playing song stays.
        val current = host.core.queue().current?.uid
        rule.runOnUiThread { runner.drop(DragPayload.Songs(listOf(songs[2])), DropPlace.PlayNext) }
        step("it plays next") { upNext().size == 4 && upNext()[0].song.id == songs[2].id }
        assertEquals(current, host.core.queue().current?.uid)
    }

    /** Board 43: a song already in the playlist is said so, and "Add anyway" adds it again. */
    @Test
    fun aSongAlreadyInAPlaylistCanBeAddedAnyway() {
        assumeTrue("needs the Jellyfin replay (replayUrl)", replayUrl != null)
        val host = CoreHost.get(rule.activity)
        step("the profile is open") { host.profileOpen.value }
        val playlist = host.core.playlists(0u, 50u).first { it.songCount > 0u }
        fun size() = host.core.playlist(playlist.id).entries.size
        val song = host.core.playlist(playlist.id).entries.firstNotNullOf { it.song }
        val snacks = SnackbarHostState()
        val runner = DropRunner(AppActions(host, Toaster(snacks, MainScope()), rule.activity, open = {}, openNowPlaying = {}))
        val before = size()
        rule.runOnUiThread { runner.drop(DragPayload.Songs(listOf(song)), DropPlace.Playlist(playlist.id, playlist.name)) }
        step("it offers to add it anyway") { snacks.currentSnackbarData?.visuals?.actionLabel == "Add anyway" }
        assertEquals("nothing added yet", before, size())
        rule.runOnUiThread { snacks.currentSnackbarData?.performAction() }
        step("it is in the playlist twice") { size() == before + 1 }
        // And back, so the tests after this one find the playlist as it was.
        step("Undo is offered") { snacks.currentSnackbarData?.visuals?.actionLabel == "Undo" }
        rule.runOnUiThread { snacks.currentSnackbarData?.performAction() }
        step("the playlist is as it was") { size() == before }
    }

    private fun press(key: Int, ctrl: Boolean = false) {
        rule.waitForIdle()
        val meta = if (ctrl) KeyEvent.META_CTRL_ON or KeyEvent.META_CTRL_LEFT_ON else 0
        val at = SystemClock.uptimeMillis()
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        instrumentation.sendKeySync(KeyEvent(at, at, KeyEvent.ACTION_DOWN, key, 0, meta))
        instrumentation.sendKeySync(KeyEvent(at, SystemClock.uptimeMillis(), KeyEvent.ACTION_UP, key, 0, meta))
    }

    private fun has(text: String): Boolean = rule.onAllNodes(hasText(text)).fetchSemanticsNodes().isNotEmpty()

    private fun playing(): Boolean = runBlocking { PlaybackHub.state.first().isPlaying }

    private fun step(what: String, done: () -> Boolean) {
        try {
            rule.waitUntil(TIMEOUT) { runCatching(done).getOrDefault(false) }
        } catch (e: androidx.compose.ui.test.ComposeTimeoutException) {
            val screen = runCatching { rule.onRoot().printToString(maxDepth = 30) }.getOrDefault("?")
            throw AssertionError("Not reached: $what.\n$screen", e)
        }
    }

    private companion object {
        const val TIMEOUT = 20_000L
    }
}
