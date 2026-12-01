package uk.gcartee.encore.app

import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasAnyAncestor
import android.app.UiAutomation
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.printToString
import androidx.test.espresso.Espresso
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.core.AlbumSort

/**
 * Library's newer pages as a person reaches them: Liked Songs, the Genres shelf, Shuffle
 * held for Smart shuffle, and a playlist's reorder screen. Runs after the sign-in test,
 * against the Jellyfin replay (tools/ci/replay_jellyfin.py).
 */
@OptIn(ExperimentalTestApi::class)
@RunWith(AndroidJUnit4::class)
class LibraryFeaturesTest {
    @get:Rule
    val rule = createAndroidComposeRule<MainActivity>()

    private val replayUrl: String? = InstrumentationRegistry.getArguments().getString("replayUrl")
    private val automation: UiAutomation get() = InstrumentationRegistry.getInstrumentation().uiAutomation

    /** CORE-API 16 against the replay's library: new orders, the artist page, Remove from Library. */
    @Test
    fun sortsArtistListsAndRemoveFromLibrary() {
        assumeTrue("needs the Jellyfin replay (replayUrl)", replayUrl != null)
        val host = CoreHost.get(rule.activity)
        rule.waitUntil(TIMEOUT) { host.profileOpen.value }
        val all = host.core.albums(AlbumSort.TITLE, 0u, 200u)
        assertEquals(all.size, host.core.albums(AlbumSort.MOST_PLAYED, 0u, 200u).size)
        assertEquals(all.size, host.core.albums(AlbumSort.FEWEST_SKIPS, 0u, 200u).size)
        val artist = host.core.artists(0u, 1u).first()
        assertTrue(host.core.artistTopSongs(artist.id, 5u).isNotEmpty())
        host.core.similarArtists(artist.id, 5u)

        val song = host.core.album(all.first { it.songCount >= 2u }.id).songs.last()
        assertEquals(1u, host.core.removeFromLibrary(listOf(song.id)))
        try {
            assertTrue(host.core.removedFromLibrary().any { it.title == song.title })
        } finally {
            host.core.restoreToLibrary(host.core.removedFromLibrary().map { it.songKey })
        }
        assertTrue(host.core.removedFromLibrary().isEmpty())
    }

    @Test
    fun likedSongsGenresSmartShuffleAndReorder() {
        assumeTrue("needs the Jellyfin replay (replayUrl)", replayUrl != null)
        val host = CoreHost.get(rule.activity)
        rule.waitUntil(TIMEOUT) { host.profileOpen.value }
        val album = host.core.albums(AlbumSort.TITLE, 0u, 200u).first { it.songCount >= 2u }
        val song = host.core.album(album.id).songs.first()
        host.core.like(listOf(song.id))
        try {
            rule.waitUntilAtLeastOneExists(hasText("Library"), TIMEOUT)
            rule.onNodeWithText("Library").performClick()

            // Liked Songs: first among the playlists, listing what the core lists. The replay
            // keeps no favourites, so which songs those are is the core's to say.
            shelf("Playlists")
            rule.waitUntilAtLeastOneExists(hasText("Liked Songs"), TIMEOUT)
            tap("Liked Songs")
            step("Liked Songs lists the newest like") {
                val newest = host.core.likedSongs(0u, 1u).firstOrNull()?.title ?: "Nothing liked yet"
                rule.onAllNodesWithText(newest).fetchSemanticsNodes().isNotEmpty()
            }
            rule.waitUntilAtLeastOneExists(hasText("Shuffle"), TIMEOUT)
            shot("30-liked-songs")

            // Shuffle held: the choice of Smart shuffle.
            rule.onNodeWithText("Shuffle").performTouchInput { longClick() }
            rule.waitUntilAtLeastOneExists(hasText("Smart shuffle"), TIMEOUT)
            shot("31-shuffle-choice")
            Espresso.pressBack()
            // A Large window's docked queue has a Smart shuffle of its own (board 29).
            rule.waitUntilDoesNotExist(hasText("Smart shuffle") and !hasAnyAncestor(hasTestTag("supporting-pane")), TIMEOUT)
            Espresso.pressBack()

            // Genres.
            rule.waitUntilAtLeastOneExists(hasText("Genres"), TIMEOUT)
            shelf("Genres")
            val genre = host.core.genres().firstOrNull()
            if (genre != null) {
                rule.waitUntilAtLeastOneExists(hasText(genre.name), TIMEOUT)
                rule.onAllNodesWithText(genre.name).onFirst().performClick()
                rule.waitUntilAtLeastOneExists(hasText("Shuffle"), TIMEOUT)
                shot("32-genre")
                Espresso.pressBack()
            }

            // A playlist's reorder screen, opened from More.
            val playlist = host.core.playlists(0u, 50u).firstOrNull { it.songCount > 1u }
            if (playlist != null) {
                rule.waitUntilAtLeastOneExists(hasText("Playlists"), TIMEOUT)
                shelf("Playlists")
                rule.waitUntilAtLeastOneExists(hasText(playlist.name), TIMEOUT)
                rule.onAllNodesWithText(playlist.name).onFirst().performClick()
                rule.waitUntilAtLeastOneExists(hasContentDescription("More"), TIMEOUT)
                rule.onNodeWithContentDescription("More").performClick()
                rule.waitUntilAtLeastOneExists(hasText("Reorder songs"), TIMEOUT)
                rule.onNodeWithText("Reorder songs").performScrollTo().performSemanticsAction(SemanticsActions.OnClick)
                rule.waitUntilAtLeastOneExists(hasText("Done"), TIMEOUT)
                shot("33-reorder")
                rule.onNodeWithText("Done").performClick()
                rule.waitUntilAtLeastOneExists(hasText("Shuffle"), TIMEOUT)
            }
        } finally {
            host.core.unlike(listOf(song.id))
        }
    }

    /** Library's shelf button (a wide window's rail also says "Playlists", as a heading). */
    private fun shelf(name: String) {
        val button = rule.onNode(hasText(name) and SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Tab))
        // The group scrolls only where the five buttons do not fit.
        runCatching { button.performScrollTo() }
        button.performClick()
    }

    /** Click the first [text] that can be brought on screen (the shelves scroll sideways). */
    private fun tap(text: String) {
        val all = rule.onAllNodesWithText(text)
        val count = all.fetchSemanticsNodes().size
        val node = (0 until count).map { all[it] }
            .firstOrNull { n -> runCatching { n.performScrollTo() }; runCatching { n.assertIsDisplayed() }.isSuccess }
            ?: throw AssertionError("\"$text\" isn't on screen.\n" + rule.onRoot().printToString(maxDepth = 30))
        node.performClick()
    }

    /** Waits for [done]; fails with what the screen showed. */
    private fun step(what: String, done: () -> Boolean) {
        try {
            rule.waitUntil(TIMEOUT) { done() }
        } catch (e: androidx.compose.ui.test.ComposeTimeoutException) {
            val screen = runCatching { rule.onRoot().printToString(maxDepth = 30) }.getOrDefault("?")
            throw AssertionError("Not reached: $what.\n$screen", e)
        }
    }

    /** A screenshot for the review; android/ci/device-check.sh pulls them. */
    private fun shot(name: String) {
        // As after a finger tap: no keyboard focus ring in the picture.
        androidx.test.platform.app.InstrumentationRegistry.getInstrumentation().setInTouchMode(true)
        rule.mainClock.advanceTimeBy(SETTLE_MS)
        rule.waitForIdle()
        Thread.sleep(SHOT_MS)
        val pfd = automation.executeShellCommand("screencap -p /data/local/tmp/encore-shot-$name.png")
        android.os.ParcelFileDescriptor.AutoCloseInputStream(pfd).use { it.readBytes() }
    }

    private companion object {
        const val TIMEOUT = 20_000L
        const val SHOT_MS = 400L
        const val SETTLE_MS = 600L
    }
}
