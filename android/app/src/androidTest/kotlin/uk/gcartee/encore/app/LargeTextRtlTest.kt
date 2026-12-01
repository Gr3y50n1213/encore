package uk.gcartee.encore.app

import androidx.compose.ui.text.style.TextOverflow
import android.content.res.Configuration
import android.os.ParcelFileDescriptor
import android.view.View
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createEmptyComposeRule
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.text.TextLayoutResult
import androidx.test.core.app.ActivityScenario
import androidx.test.espresso.Espresso
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.DemoLibrary
import uk.gcartee.encore.app.playback.PlaybackHub
import uk.gcartee.encore.core.AlbumSort
import uk.gcartee.encore.core.StartedFrom

/**
 * Plan section 24: 200% text and right to left on the main screens, together, with
 * animations off (the emulators run that way, so this is Reduce Motion too). Run by
 * android/ci/device-check.sh, which sets the system's font size. Right to left is set on the
 * window, which every screen and sheet follows: forcing it on the whole system takes effect
 * only after a locale change or a restart.
 *
 * On each screen: no text is cut off at its bottom edge, and everything that can be tapped
 * has words for a screen reader. Every problem on every screen is reported together, and each
 * screen is photographed.
 */
@OptIn(ExperimentalTestApi::class)
@RunWith(AndroidJUnit4::class)
class LargeTextRtlTest {
    @get:Rule
    val rule = createEmptyComposeRule()

    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context get() = instrumentation.targetContext
    private val problems = sortedSetOf<String>()

    @Test
    fun theMainScreensReadAtDoubleSizeRightToLeft() {
        assumeTrue("run with -e largeTextRtl true", InstrumentationRegistry.getArguments().getString("largeTextRtl") == "true")
        val host = CoreHost.get(context)
        if (!host.profileOpen.value || !DemoLibrary.isDemo(host)) {
            val signed = runBlocking { DemoLibrary.create(host) }.getOrThrow()
            instrumentation.runOnMainSync { host.signedIn(signed) }
        }
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            scenario.onActivity {
                val config: Configuration = it.resources.configuration
                assertEquals("the font size was not applied", 2f, config.fontScale, 0.01f)
                it.window.decorView.layoutDirection = View.LAYOUT_DIRECTION_RTL
            }
            await("Home", hasContentDescription("Profiles and settings"))
            // The profile button sits at the end of Home's top row: the left, mirrored.
            val profile = rule.onAllNodes(hasContentDescription("Profiles and settings")).fetchSemanticsNodes().first()
            var width = 0
            scenario.onActivity { width = it.window.decorView.width }
            assertTrue("right to left was not applied: ${profile.boundsInWindow}", profile.boundsInWindow.center.x < width / 2)
            screen("home")

            // Library first: Search has a "Library" button of its own.
            tap(hasText("Library") and hasClickAction())
            screen("library")
            val albums = host.core.albums(AlbumSort.TITLE, 0u, 50u).filter { it.songCount >= 2u }
            val album = albums.first()
            // The grid shows only what fits: open whichever album is on screen.
            val anyAlbum = albums.map { hasText(it.title) }.reduce { a, b -> a or b } and hasClickAction()
            if (tap(anyAlbum)) {
                screen("album")
                back()
            }

            tap(hasText("Search") and hasClickAction())
            screen("search")

            val songs = host.core.album(album.id).songs
            host.core.play(songs.map { it.id }, 0u, StartedFrom.ALBUM, null)
            scenario.onActivity { PlaybackHub.playCurrent(it) }
            val open = SemanticsMatcher("opens Now Playing") { it.config.getOrNull(SemanticsActions.OnClick)?.label == "Open Now Playing" }
            if (await("the mini player", open)) {
                screen("mini-player")
                tap(open)
                await("Now Playing", hasContentDescription("Pause") or hasContentDescription("Play"))
                screen("now-playing")
                if (tap((hasText("Lyrics") or hasContentDescription("Lyrics")) and hasClickAction())) {
                    screen("lyrics")
                    back()
                }
                val queue = (hasText("Queue") or hasContentDescription("Queue")) and hasClickAction()
                // From the lyrics, Back may have left the player: open it again.
                if (rule.onAllNodes(queue).fetchSemanticsNodes().isEmpty() && await("the mini player", open)) tap(open)
                if (tap(queue)) {
                    screen("queue")
                    back()
                }
                back()
            }
            instrumentation.runOnMainSync { PlaybackHub.togglePlay(context) }

            tap(hasText("Home") and hasClickAction())
            if (tap(hasContentDescription("Profiles and settings"))) {
                screen("profiles")
                if (tap(hasText("Settings") and hasClickAction())) {
                    screen("settings")
                    back()
                }
            }
        }
        assertEquals(problems.joinToString("\n"), 0, problems.size)
    }

    private fun await(what: String, matcher: SemanticsMatcher): Boolean = try {
        rule.waitUntil(TIMEOUT) { rule.onAllNodes(matcher).fetchSemanticsNodes().isNotEmpty() }
        true
    } catch (e: androidx.compose.ui.test.ComposeTimeoutException) {
        problems += "$what: never appeared"
        shot("a11y-missing-${what.replace(' ', '-')}")
        false
    }

    /** Taps by the screen reader's action, so a node need not be scrolled into view first. */
    private fun tap(matcher: SemanticsMatcher): Boolean {
        if (!await(matcher.description, matcher)) return false
        rule.onAllNodes(matcher).onFirst().performSemanticsAction(SemanticsActions.OnClick)
        rule.waitForIdle()
        return true
    }

    private fun back() {
        Espresso.pressBack()
        rule.waitForIdle()
    }

    private fun screen(name: String) {
        rule.mainClock.advanceTimeBy(SETTLE_MS)
        rule.waitForIdle()
        shot("a11y-$name")
        val texts = rule.onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsActions.GetTextLayoutResult), useUnmergedTree = true)
            .fetchSemanticsNodes()
        instrumentation.runOnMainSync {
            for (node in texts) {
                val results = mutableListOf<TextLayoutResult>()
                node.config[SemanticsActions.GetTextLayoutResult].action?.invoke(results)
                val layout = results.firstOrNull() ?: continue
                if (layout.lineCount == 0 || node.size.height == 0) continue
                val text = layout.layoutInput.text.text
                // A word broken across two lines.
                for (line in 0 until layout.lineCount - 1) {
                    val end = layout.getLineEnd(line)
                    if (end in 1 until text.length && text[end - 1].isLetterOrDigit() && text[end].isLetterOrDigit()) {
                        problems += "$name: a word is broken: \"${text.take(60)}\""
                    }
                }
                // Words dropped with no ellipsis to say so.
                if (layout.layoutInput.overflow == TextOverflow.Clip && layout.getLineEnd(layout.lineCount - 1) < text.trimEnd().length) {
                    problems += "$name: text dropped: \"${text.take(60)}\""
                }
                // Judged by the room the text really got: the last line it shows must end inside it.
                val needed = layout.getLineBottom(layout.lineCount - 1)
                if (needed > node.size.height + SLACK_PX) {
                    problems += "$name: text cut off: \"${text.take(60)}\" needs ${needed.toInt()} px, has ${node.size.height}"
                }
            }
        }
        for (node in rule.onAllNodes(hasClickAction()).fetchSemanticsNodes()) {
            if (node.boundsInRoot.width > 0f && !spoken(node)) problems += "$name: a button without words at ${node.boundsInRoot}"
        }
    }

    private fun spoken(node: SemanticsNode): Boolean {
        val c = node.config
        return !c.getOrNull(SemanticsProperties.ContentDescription).isNullOrEmpty() ||
            !c.getOrNull(SemanticsProperties.Text).isNullOrEmpty() ||
            c.getOrNull(SemanticsProperties.EditableText) != null ||
            c.getOrNull(SemanticsActions.OnClick)?.label != null ||
            node.children.any(::spoken)
    }

    /** A screenshot for the review; android/ci/device-check.sh pulls them. */
    private fun shot(what: String) {
        // As after a finger tap: no keyboard focus ring in the picture.
        androidx.test.platform.app.InstrumentationRegistry.getInstrumentation().setInTouchMode(true)
        // Quotes and bars would break the shell, and CI's upload refuses them in file names.
        val name = what.replace(Regex("[^A-Za-z0-9-]+"), "-").take(60)
        Thread.sleep(SHOT_MS)
        val pfd = instrumentation.uiAutomation.executeShellCommand("screencap -p /data/local/tmp/encore-shot-$name.png")
        ParcelFileDescriptor.AutoCloseInputStream(pfd).use { it.readBytes() }
    }

    private companion object {
        const val TIMEOUT = 20_000L
        const val SHOT_MS = 400L
        const val SETTLE_MS = 800L
        const val SLACK_PX = 2f
    }
}
