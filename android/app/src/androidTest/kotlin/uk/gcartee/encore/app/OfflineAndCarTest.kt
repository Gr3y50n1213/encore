package uk.gcartee.encore.app

import android.app.Notification
import android.app.NotificationManager
import android.app.UiAutomation
import android.content.ComponentName
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.printToString
import androidx.media3.common.MediaItem
import androidx.media3.session.MediaBrowser
import androidx.media3.session.SessionToken
import androidx.test.espresso.Espresso
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.downloads.DownloadNotifications
import uk.gcartee.encore.app.notifications.LiveUpdates
import uk.gcartee.encore.app.playback.PlaybackHub
import uk.gcartee.encore.app.playback.PlaybackService
import uk.gcartee.encore.core.AlbumSort
import uk.gcartee.encore.core.DownloadState
import uk.gcartee.encore.core.EncoreException
import uk.gcartee.encore.core.StartedFrom

/**
 * Phase 8's "done when", as far as an emulator shows it: a downloaded album plays with
 * no network, and the car's library (Android Auto's browse tree) plays through the core.
 * Runs after SignInAndBrowseTest, signed in to the Jellyfin replay, which serves made-up
 * audio (tools/ci/replay_jellyfin.py). The network is turned off with `svc` and always
 * turned back on. The car itself and a real airplane mode are for the owner's phone.
 */
@OptIn(ExperimentalTestApi::class)
@RunWith(AndroidJUnit4::class)
class OfflineAndCarTest {
    @get:Rule
    val rule = createAndroidComposeRule<MainActivity>()

    private val replayUrl: String? = InstrumentationRegistry.getArguments().getString("replayUrl")
    private val automation: UiAutomation get() = InstrumentationRegistry.getInstrumentation().uiAutomation

    @Test
    fun aDownloadedAlbumPlaysOfflineAndTheCarBrowsesAndPlays() {
        assumeTrue("needs the Jellyfin replay (replayUrl)", replayUrl != null)
        val host = CoreHost.get(rule.activity)
        step("the profile from the sign-in test is open", TIMEOUT) { host.profileOpen.value }
        // The emulator's network may be metered: allow downloads on it for the test.
        host.core.setDownloadSettings(host.core.downloadSettings().copy(wifiOnly = false))

        // An album with two songs or more, downloaded from its page (board 08).
        val album = host.core.albums(AlbumSort.TITLE, 0u, 200u).first { it.songCount >= 2u }
        val songs = host.core.album(album.id).songs
        rule.onNodeWithText("Library").performClick()
        rule.waitUntilAtLeastOneExists(hasText("Downloaded"), TIMEOUT)
        tap("Albums")
        openAlbum(album.title)
        // Phase 9: watch for the download's notification while the job runs; it may be gone
        // quickly in CI, so the poller keeps the first one it sees.
        val seen = AtomicReference<Notification?>(null)
        val watching = AtomicBoolean(true)
        val watcher = Thread {
            val nm = InstrumentationRegistry.getInstrumentation().targetContext.getSystemService(NotificationManager::class.java)
            while (watching.get()) {
                nm.activeNotifications.firstOrNull { it.id == DownloadNotifications.PROGRESS_ID }?.let { seen.compareAndSet(null, it.notification) }
                Thread.sleep(100)
            }
        }.apply { isDaemon = true; start() }
        rule.onNodeWithContentDescription("Download").performClick()
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.TIRAMISU) {
            // Board 25: the first download asks, in the app's own words, before Android does.
            rule.waitUntilAtLeastOneExists(hasText("Show download progress?"), TIMEOUT)
            shot("11-notification-primer")
            rule.onNodeWithText("Not now").performClick()
            rule.waitUntilDoesNotExist(hasText("Show download progress?"), TIMEOUT)
            // "Not now" leaves notifications off, so nothing would post: grant it from the
            // shell so the notification can be read (the next progress update posts it).
            shell("pm grant ${rule.activity.packageName} android.permission.POST_NOTIFICATIONS")
        }
        step("every song of the album downloaded (the job ran)", DOWNLOAD_TIMEOUT) {
            host.core.downloadMarks().items.any { it.target.id == album.id && it.state == DownloadState.SAVED }
        }
        watching.set(false)
        watcher.join(2_000)
        assertDownloadNotification(seen.get())
        val saved = host.core.downloadMarks().savedSongIds.toSet()
        assertTrue("the album's songs are saved", songs.all { it.id in saved })
        assertTrue("a saved song plays from its file", host.core.streamFor(songs[0].id, host.network()).local)
        rule.waitUntilAtLeastOneExists(hasContentDescription("Downloaded. Remove download"), TIMEOUT)
        shot("12-album-downloaded")

        // Library's Downloaded chip lists it (on a phone the chip row scrolls sideways).
        Espresso.pressBack()
        tap("Downloaded")
        rule.waitUntilAtLeastOneExists(hasText(album.title), TIMEOUT)
        shot("13-library-downloaded")

        // Settings › Downloads, in portrait and landscape.
        rule.onNodeWithContentDescription("Profiles and settings").performClick()
        rule.waitUntilAtLeastOneExists(hasText("Settings"), TIMEOUT)
        rule.onNodeWithText("Settings").performClick()
        rule.waitUntilAtLeastOneExists(hasText("Downloads"), TIMEOUT)
        rule.onNodeWithText("Downloads").performClick()
        rule.waitUntilAtLeastOneExists(hasText("Using", substring = true), TIMEOUT)
        shot("14-settings-downloads")
        automation.setRotation(UiAutomation.ROTATION_FREEZE_90)
        step("the window turned to landscape", TIMEOUT) {
            rule.activity.resources.configuration.orientation == android.content.res.Configuration.ORIENTATION_LANDSCAPE
        }
        // Board 26: layout follows the window's width. A phone on its side is past 600 dp,
        // so the navigation moves to a rail beside the page instead of a bar under it.
        rule.waitUntilAtLeastOneExists(hasTestTag("nav-rail"), TIMEOUT)
        rule.waitUntilDoesNotExist(hasTestTag("nav-bar"), TIMEOUT)
        shot("15-settings-downloads-landscape")
        automation.setRotation(UiAutomation.ROTATION_FREEZE_0)
        automation.setRotation(UiAutomation.ROTATION_UNFREEZE)
        rule.waitForIdle()
        Espresso.pressBack()
        Espresso.pressBack()

        try {
            // No network: the banner, the dimming, and the downloaded album still plays.
            shell("svc wifi disable")
            shell("svc data disable")
            val dropped = runCatching { rule.waitUntil(NETWORK_DROP_MS) { host.connectivity.offline.value } }.isSuccess
            if (!dropped) {
                // An emulator on Ethernet keeps its network: the rest is the same from here.
                android.util.Log.i("OfflineAndCarTest", "the network stayed up; offline simulated")
                rule.runOnUiThread { host.connectivity.simulatedOffline = true }
            }
            step("the app says it's offline (board 20: after 2 s)", TIMEOUT) { host.connectivity.offline.value }
            rule.waitUntilAtLeastOneExists(hasText("Offline · Showing downloaded music"), TIMEOUT)
            step("the core knows", TIMEOUT) { !host.core.downloadMarks().online }
            shot("16-offline-library")

            openAlbum(album.title)
            rule.onNodeWithText("Play").performScrollTo().performClick()
            step("the downloaded album plays with no network", TIMEOUT) {
                host.core.queue().current?.song?.id in saved && runBlocking { PlaybackHub.state.first().isPlaying }
            }
            shot("17-offline-playing")

            // A song that isn't downloaded is refused with the reason, and dims.
            val other = host.core.albums(AlbumSort.TITLE, 0u, 200u)
                .firstNotNullOfOrNull { a -> host.core.album(a.id).songs.firstOrNull { it.id !in saved } }
            if (other != null) {
                val refused = runCatching { host.core.play(listOf(other.id), 0u, StartedFrom.ALBUM, null) }.exceptionOrNull()
                assertTrue("a song that isn't downloaded is refused offline: $refused", refused is EncoreException.NotAllowed)
            }
            Espresso.pressBack()
        } finally {
            shell("svc wifi enable")
            shell("svc data enable")
            rule.runOnUiThread { host.connectivity.simulatedOffline = null }
        }
        step("back online", TIMEOUT) { !host.connectivity.offline.value }

        // Android Auto's side: the library session, browsed and played like a car does.
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val token = SessionToken(context, ComponentName(context, PlaybackService::class.java))
        val browser = onMain { MediaBrowser.Builder(context, token).buildAsync() }.get(TIMEOUT, TimeUnit.MILLISECONDS)
        try {
            val root = onMain { browser.getLibraryRoot(null) }.get(TIMEOUT, TimeUnit.MILLISECONDS).value!!
            val tabs = onMain { browser.getChildren(root.mediaId, 0, 10, null) }.get(TIMEOUT, TimeUnit.MILLISECONDS).value!!
            assertEquals("Home, Library and Downloads", listOf("Home", "Library", "Downloads"), tabs.map { it.mediaMetadata.title.toString() })
            val inAlbum = onMain { browser.getChildren("album:${album.id}", 0, 100, null) }.get(TIMEOUT, TimeUnit.MILLISECONDS).value!!
            assertEquals("the album's songs", songs.size, inAlbum.size)
            val downloads = onMain { browser.getChildren("downloads", 0, 100, null) }.get(TIMEOUT, TimeUnit.MILLISECONDS).value!!
            assertTrue("Downloads lists the album", downloads.any { it.mediaId == "album:${album.id}" })
            // The car draws a warning triangle on a grid tile without a picture: every
            // Library tile, artist and playlist has one that opens, even with no cover
            // on the server (the icon tile stands in).
            val library = onMain { browser.getChildren("library", 0, 10, null) }.get(TIMEOUT, TimeUnit.MILLISECONDS).value!!
            val artists = onMain { browser.getChildren("library/artists", 0, 5, null) }.get(TIMEOUT, TimeUnit.MILLISECONDS).value!!
            val playlists = onMain { browser.getChildren("library/playlists", 0, 5, null) }.get(TIMEOUT, TimeUnit.MILLISECONDS).value!!
            for (item in library + artists + playlists + downloads) {
                val art = item.mediaMetadata.artworkUri
                assertTrue("${item.mediaId} has a picture", art != null)
                val bitmap = context.contentResolver.openInputStream(art!!)!!.use(android.graphics.BitmapFactory::decodeStream)
                assertTrue("${item.mediaId}'s picture opens", bitmap != null && bitmap.width > 0)
            }
            // A tap in the car on the second song plays it with its album.
            val chosen: MediaItem = inAlbum[1]
            onMain {
                browser.setMediaItem(chosen)
                browser.prepare()
                browser.play()
            }
            step("the car's choice plays through the core", TIMEOUT) { host.core.queue().current?.song?.id == songs[1].id }
            assertEquals("its album follows it", songs.size - 2, host.core.queue().upNext.size)
        } finally {
            onMain { browser.release() }
        }
    }

    /**
     * Taps the copy of [text] that's on screen (a page behind may hold one too), after
     * scrolling it into view when it sits in a row that scrolls (Library's chips).
     */
    private fun tap(text: String) {
        val all = rule.onAllNodesWithText(text)
        val count = all.fetchSemanticsNodes().size
        val node = (0 until count).map { all[it] }
            .firstOrNull { n -> runCatching { n.performScrollTo() }; runCatching { n.assertIsDisplayed() }.isSuccess }
            ?: throw AssertionError("\"$text\" isn't on screen.\n" + rule.onRoot().printToString(maxDepth = 30))
        node.performClick()
    }

    private fun openAlbum(title: String) {
        rule.waitUntilAtLeastOneExists(hasText(title), TIMEOUT)
        tap(title)
        rule.waitUntilAtLeastOneExists(hasText("Play"), TIMEOUT)
    }

    /**
     * Phase 9: the download is an ongoing notification everywhere, and a promoted Live Update
     * only on Android 16 QPR1 and later (the person started it, so it may be). A fast CI
     * download can finish before the grant above lets anything post, so none seen is logged,
     * not failed.
     */
    @android.annotation.SuppressLint("NewApi")
    private fun assertDownloadNotification(n: Notification?) {
        if (n == null) {
            android.util.Log.i("OfflineAndCarTest", "no download notification was seen (the download was quick)")
            return
        }
        assertTrue("the download notification is ongoing", n.flags and Notification.FLAG_ONGOING_EVENT != 0)
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val promoted = android.os.Build.VERSION.SDK_INT >= 36 && n.flags and Notification.FLAG_PROMOTED_ONGOING != 0
        if (LiveUpdates.canPromote(context)) {
            assertTrue("a download the person started is promoted on Android 16 QPR1 and later", promoted)
        } else if (!LiveUpdates.apiAllows()) {
            assertTrue("older Android keeps the plain ongoing notification", !promoted)
        }
    }

    private fun shell(command: String) {
        val pfd = automation.executeShellCommand(command)
        android.os.ParcelFileDescriptor.AutoCloseInputStream(pfd).use { it.readBytes() }
    }

    private fun <T> onMain(block: () -> T): T {
        var out: T? = null
        InstrumentationRegistry.getInstrumentation().runOnMainSync { out = block() }
        @Suppress("UNCHECKED_CAST")
        return out as T
    }

    /** A screenshot for the review, taken by the shell (device-check.sh pulls them). */
    private fun shot(name: String) {
        // As after a finger tap: no keyboard focus ring in the picture.
        androidx.test.platform.app.InstrumentationRegistry.getInstrumentation().setInTouchMode(true)
        rule.mainClock.advanceTimeBy(SETTLE_MS)
        rule.waitForIdle()
        Thread.sleep(400)
        shell("screencap -p /data/local/tmp/encore-shot-$name.png")
    }

    private fun step(what: String, timeoutMs: Long, done: () -> Boolean) {
        try {
            rule.waitUntil(timeoutMs) { runCatching(done).getOrDefault(false) }
        } catch (e: androidx.compose.ui.test.ComposeTimeoutException) {
            val screen = runCatching { rule.onRoot().printToString(maxDepth = 30) }.getOrDefault("?")
            throw AssertionError("Not reached in ${timeoutMs / 1000} s: $what.\n$screen", e)
        }
    }

    private companion object {
        const val TIMEOUT = 20_000L
        const val DOWNLOAD_TIMEOUT = 90_000L
        const val SETTLE_MS = 1_500L
        const val NETWORK_DROP_MS = 10_000L
    }
}

