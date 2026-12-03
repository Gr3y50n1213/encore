package uk.gcartee.encore.app

import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.view.KeyEvent
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createEmptyComposeRule
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.test.core.app.ActivityScenario
import androidx.test.espresso.Espresso
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.runBlocking
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.DemoLibrary
import uk.gcartee.encore.app.playback.PlaybackHub
import uk.gcartee.encore.app.ui.tv.isTv
import uk.gcartee.encore.core.DropTarget
import uk.gcartee.encore.core.DropTargetKind
import uk.gcartee.encore.core.SongSort
import uk.gcartee.encore.core.StartedFrom

/**
 * Pictures of the app on the demo library (invented music, ADR android-0015), for the
 * review: a phone, a tablet and a TV. Only runs when asked (`-e showcase 1`), on a fresh
 * install, by android/ci/showcase.sh. Buttons are pressed through their click actions;
 * on a TV a remote key before each picture shows the focus ring.
 */
@OptIn(ExperimentalTestApi::class)
@RunWith(AndroidJUnit4::class)
class ShowcaseTest {
    @get:Rule
    val rule = createEmptyComposeRule()

    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context get() = instrumentation.targetContext
    private val tv get() = isTv(context)

    @Test
    fun theDemoLibraryOnEveryMainScreen() {
        assumeTrue("only for the screenshot run", InstrumentationRegistry.getArguments().getString("showcase") != null)
        val host = CoreHost.get(context)
        val signed = runBlocking { DemoLibrary.create(host) }.getOrThrow()
        instrumentation.runOnMainSync { host.signedIn(signed) }
        val songs = host.core.songs(SongSort.TITLE, 0u, 100u)
        val demo = DemoLibrary.albums.first()
        // The demo album's songs, in its own order.
        val ids = demo.tracks.map { title -> songs.first { it.title == title }.id }
        val mini = hasContentDescription("${demo.tracks.first()}, ${demo.artist}")

        ActivityScenario.launch(MainActivity::class.java).use { activity ->
            await(hasText("Library"))
            // Something played, so Home and the mini player have it.
            play(activity, host, ids)
            await(mini)
            // The sound-analysis offer (phones and tablets) would fill Home: put it away.
            rule.waitForIdle()
            if (rule.onAllNodes(hasText("Not now")).fetchSemanticsNodes().isNotEmpty()) press("Not now")
            shot("01-home")
            // Scrolled: the status bar is backed by the page's colour, and nothing runs under the clock.
            if (!tv) {
                scrollUp()
                shot("01b-home-scrolled")
            }

            press("Library")
            await(hasText(demo.title))
            shot("02-library")
            press(demo.title)
            await(hasText("Shuffle"))
            shot("03-album")
            if (!tv) {
                scrollUp()
                shot("03b-album-scrolled")
            }

            // Back to the first song, a few lines into its words.
            fromTheTop(activity, host, ids)
            click(mini)
            await(hasContentDescription("Close Now Playing"))
            shot("04-now-playing")
            if (!tv) {
                fromTheTop(activity, host, ids)
                press("Lyrics")
                shot("05-lyrics")
                // Back to Now Playing's first view, whose controls are all there.
                reopen(mini)
            }
            fromTheTop(activity, host, ids)
            press("Queue")
            shot("06-queue")
            // The one shuffle button: off, shuffle, Smart shuffle with its own symbol, off.
            val shuffle = hasContentDescription("Shuffle") and androidx.compose.ui.test.hasClickAction()
            click(shuffle)
            rule.waitUntil(TIMEOUT) { host.core.queue().shuffle }
            shot("06b-queue-shuffle")
            click(shuffle)
            rule.waitUntil(TIMEOUT) { host.core.queue().smartShuffle }
            shot("06c-queue-smart-shuffle")
            click(shuffle)
            rule.waitUntil(TIMEOUT) { !host.core.queue().shuffle }

            fromTheTop(activity, host, ids)
            if (tv) {
                press("Sleep mode")
            } else {
                reopen(mini)
                click(androidx.compose.ui.test.hasTestTag("now-playing-more"))
                await(hasText("Sleep mode"))
                rule.onAllNodes(hasText("Sleep mode")).onFirst().performScrollTo()
                press("Sleep mode")
            }
            await(hasContentDescription("Sleep mode.", substring = true))
            // Into the words again, now that it shows.
            fromTheTop(activity, host, ids)
            shot("07-sleep-mode", key = false)
            // One press shows Sleep mode's controls.
            instrumentation.sendKeyDownUpSync(KeyEvent.KEYCODE_DPAD_DOWN)
            shot("08-sleep-controls", key = false)
            activity.onActivity { PlaybackHub.togglePlay(it) }
        }

        // Playlists of three albums, two and one: their covers mix the albums.
        val made = listOf(3, 2, 1).all { albums ->
            val picked = DemoLibrary.albums.take(albums).flatMap { a -> a.tracks.take(2).map { title -> songs.first { it.title == title }.id } }
            runCatching { host.core.addTo(DropTarget(DropTargetKind.NEW_PLAYLIST, null), picked, null, false) }.isSuccess
        }
        if (made) {
            ActivityScenario.launch(MainActivity::class.java).use {
                await(hasText("Library"))
                press("Library")
                await(hasText("Playlists"))
                // A wide screen also has "Playlists" as a heading, which takes no press.
                click(hasText("Playlists") and hasClickAction())
                shot("09-playlists")
            }
        }
    }

    private fun play(activity: ActivityScenario<MainActivity>, host: CoreHost, ids: List<Long>) {
        host.core.play(ids, 0u, StartedFrom.ALBUM, null)
        activity.onActivity { PlaybackHub.playCurrent(it) }
        rule.waitUntil(TIMEOUT) { host.core.queue().current?.song?.id == ids[0] }
        SystemClock.sleep(1_500)
    }

    private fun fromTheTop(activity: ActivityScenario<MainActivity>, host: CoreHost, ids: List<Long>) {
        if (host.core.queue().current?.song?.id != ids[0]) play(activity, host, ids)
        activity.onActivity { PlaybackHub.seekTo(it, SEEK_MS) }
    }

    /** A slow finger swipe up the middle of the screen. */
    private fun scrollUp() {
        val screen = context.resources.displayMetrics
        val x = screen.widthPixels / 2
        val swipe = "input swipe $x ${screen.heightPixels * 7 / 10} $x ${screen.heightPixels * 3 / 10} 600"
        ParcelFileDescriptor.AutoCloseInputStream(instrumentation.uiAutomation.executeShellCommand(swipe)).use { it.readBytes() }
    }

    private fun reopen(mini: SemanticsMatcher) {
        Espresso.pressBack()
        rule.waitUntil(TIMEOUT) { rule.onAllNodes(hasContentDescription("Close Now Playing")).fetchSemanticsNodes().isEmpty() }
        click(mini)
        await(hasContentDescription("Close Now Playing"))
    }

    private fun await(matcher: SemanticsMatcher) =
        rule.waitUntil(TIMEOUT) { rule.onAllNodes(matcher).fetchSemanticsNodes().isNotEmpty() }

    private fun click(matcher: SemanticsMatcher) {
        await(matcher)
        rule.onAllNodes(matcher).onFirst().performSemanticsAction(SemanticsActions.OnClick)
    }

    private fun press(text: String) = click(hasText(text))

    private fun shot(name: String, key: Boolean = true) {
        // As after a finger tap: no keyboard focus ring in the picture (a TV keeps its ring).
        if (!tv) instrumentation.setInTouchMode(true)
        rule.mainClock.advanceTimeBy(SETTLE_MS)
        rule.waitForIdle()
        if (tv && key) {
            // Down and up again: the remote's focus ring shows where it is.
            instrumentation.sendKeyDownUpSync(KeyEvent.KEYCODE_DPAD_DOWN)
            instrumentation.sendKeyDownUpSync(KeyEvent.KEYCODE_DPAD_UP)
            rule.mainClock.advanceTimeBy(SETTLE_MS)
            rule.waitForIdle()
        }
        // Covers load off the main thread.
        SystemClock.sleep(1_500)
        rule.mainClock.advanceTimeBy(SETTLE_MS)
        rule.waitForIdle()
        val pfd = instrumentation.uiAutomation.executeShellCommand("screencap -p /data/local/tmp/encore-shot-demo-$name.png")
        ParcelFileDescriptor.AutoCloseInputStream(pfd).use { it.readBytes() }
    }

    private companion object {
        const val TIMEOUT = 30_000L
        const val SETTLE_MS = 1_000L
        const val SEEK_MS = 14_500L
    }
}
