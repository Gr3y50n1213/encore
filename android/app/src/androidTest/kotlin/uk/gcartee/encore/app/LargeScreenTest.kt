package uk.gcartee.encore.app

import android.os.SystemClock
import android.view.KeyEvent
import androidx.compose.material3.SnackbarHostState
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isFocused
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithText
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
            InstrumentationRegistry.getInstrumentation().setInTouchMode(false)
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
            rule.onNodeWithText("Library").performClick()
            step("Library shows its shelves") { has("Songs") }
            rule.onAllNodes(hasText("Songs")).onFirst().performClick()
            val title = host.core.songs(uk.gcartee.encore.core.SongSort.TITLE, 0u, 1u).first().title
            step("the songs are listed") { has(title) }
            rule.onAllNodes(hasText(title)).onFirst().performMouseInput { rightClick() }
            step("the song menu opens") { has("Play next") && has("Add to queue") }
        } finally {
            if (runCatching { playing() }.getOrDefault(false)) rule.runOnUiThread { PlaybackHub.togglePlay(rule.activity) }
        }
    }

    @Test
    fun aDropMakesAPlaylistAddsOnceAndUndoes() {
        assumeTrue("needs the Jellyfin replay (replayUrl)", replayUrl != null)
        val host = CoreHost.get(rule.activity)
        step("the profile is open") { host.profileOpen.value }
        // Three different songs: a drop counts a song once, however many files it has.
        val songs = host.core.songs(uk.gcartee.encore.core.SongSort.TITLE, 0u, 200u).distinctBy { it.title }.take(3)
        assertEquals(3, songs.size)
        val before = host.core.playlists(0u, 500u).map { it.id }.toSet()
        val actions = AppActions(host, Toaster(SnackbarHostState(), MainScope()), rule.activity, open = {}, openNowPlaying = {})
        val runner = DropRunner(actions)
        fun made() = host.core.playlists(0u, 500u).firstOrNull { it.id !in before }
        // An album dropped anywhere stands for its songs, in order.
        val album = host.core.albums(AlbumSort.TITLE, 0u, 200u).first { it.songCount >= 2u }
        assertEquals(
            host.core.album(album.id).songs.map { it.id },
            runner.songsOf(DragPayload.Album(album.id, album.title, album.artist)).map { it.id },
        )
        try {
            rule.runOnUiThread { runner.drop(DragPayload.Songs(songs), DropPlace.NewPlaylist) }
            step("a playlist is made") { made() != null }
            val id = made()!!.id
            fun entries() = host.core.playlist(id).entries
            rule.waitForIdle()
            val count = entries().size
            assertEquals("the new playlist's songs: ${entries()}", songs.size, count)
            // The same songs again: already there, nothing added.
            rule.runOnUiThread { runner.drop(DragPayload.Songs(songs), DropPlace.Playlist(id, "it")) }
            rule.waitForIdle()
            Thread.sleep(SETTLE_MS)
            assertEquals(count, entries().size)
            // A row dragged within its playlist moves.
            val firstSong = host.core.playlist(id).entries[0].song!!
            rule.runOnUiThread {
                runner.drop(DragPayload.Songs(listOf(firstSong), playlistId = id, position = 0), DropPlace.Playlist(id, "it", position = 2))
            }
            step("the first song is second") { host.core.playlist(id).entries[1].song?.id == firstSong.id }
            // Ctrl+Z undoes the last drop.
            rule.runOnUiThread { runner.undoLast() }
            step("it is first again") { host.core.playlist(id).entries[0].song?.id == firstSong.id }
        } finally {
            made()?.let { host.core.deletePlaylist(it.id) }
        }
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
        const val SETTLE_MS = 800L
    }
}
