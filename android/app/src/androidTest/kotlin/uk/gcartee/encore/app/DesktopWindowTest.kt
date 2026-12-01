package uk.gcartee.encore.app

import android.content.Intent
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.view.InputDevice
import android.view.KeyCharacterMap
import android.view.KeyEvent
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isFocused
import androidx.compose.ui.test.junit4.v2.createEmptyComposeRule
import androidx.compose.ui.test.onFirst

import androidx.compose.ui.test.performMouseInput
import androidx.compose.ui.test.performMultiModalInput
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.printToString
import androidx.compose.ui.test.rightClick
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.runner.lifecycle.ActivityLifecycleMonitorRegistry
import androidx.test.runner.lifecycle.Stage
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals

import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.DemoLibrary
import uk.gcartee.encore.app.playback.PlaybackHub
import uk.gcartee.encore.app.ui.library.Shelf
import uk.gcartee.encore.app.ui.library.showLibraryShelf
import uk.gcartee.encore.app.ui.player.LyricSize
import uk.gcartee.encore.app.ui.player.LyricsPrefs
import uk.gcartee.encore.core.SongSort
import uk.gcartee.encore.core.StartedFrom

/**
 * Desktop windows (ADR android-0019) on a device, with the demo library: a window dragged
 * to many sizes (the display is resized, which the activity meets as a window resize),
 * everything reached by keyboard, a mouse's hover, wheel, right click and Back button, and
 * a request for another window. Takes pictures of the app at desktop sizes for the review.
 */
@OptIn(ExperimentalTestApi::class)
@RunWith(AndroidJUnit4::class)
class DesktopWindowTest {
    @get:Rule
    val rule = createEmptyComposeRule()

    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context get() = instrumentation.targetContext
    private lateinit var host: CoreHost

    /** The demo albums: one plays, another is browsed. */
    private val played = DemoLibrary.albums[1]
    private val browsed = DemoLibrary.albums[0]
    private val mini = hasTestTag("mini-player")
    private val nowPlaying = hasTestTag("now-playing")
    private val bar = hasTestTag("nav-bar") or hasTestTag("nav-rail")

    @Before
    fun demoLibrary() {
        host = CoreHost.get(context)
        if (!host.profileOpen.value || !DemoLibrary.isDemo(host)) {
            val signed = runBlocking { DemoLibrary.create(host) }.getOrThrow()
            instrumentation.runOnMainSync { host.signedIn(signed) }
        }
        showLibraryShelf(context, host, Shelf.Albums)
    }

    @After
    fun theDisplayAsItWas() {
        shell("wm size reset")
        shell("wm density reset")
    }

    @Test
    fun aWindowDraggedToAnySizeKeepsItsPlaceAndItsMusic() {
        window(1280, 800)
        ActivityScenario.launch(MainActivity::class.java).use { screen ->
            await("the app", hasText("Library") and hasAnyAncestor(bar))
            play(screen)
            var first: MainActivity? = null
            screen.onActivity { first = it }

            tab("Library")
            click(hasText(browsed.title))
            await("two panes", hasTestTag("library-detail-pane"))
            await("the list beside it", hasTestTag("library-list-pane"))
            shot("1280x800-library")

            // Short, so the album's page scrolls; then across the two-pane width and back.
            window(1280, 420, screen)
            val last = browsed.tracks.last()
            rule.onNode(hasScrollToNodeAction() and hasAnyAncestor(hasTestTag("library-detail-pane"))).performScrollToNode(hasText(last))
            rule.waitForIdle()
            assertTrue("the page scrolled", scrolled(hasAnyAncestor(hasTestTag("library-detail-pane"))) > 0f)
            window(700, 420, screen)
            await("one pane", hasText(last))
            gone("the list pane", hasTestTag("library-list-pane"))
            assertTrue("the page kept its place when narrowed", scrolled(null) > 0f)
            window(1280, 420, screen)
            await("two panes again", hasTestTag("library-detail-pane"))
            assertTrue("and when widened", scrolled(hasAnyAncestor(hasTestTag("library-detail-pane"))) > 0f)

            // The rail and the bar change places; the page stays.
            window(380, 700, screen)
            await("the navigation bar", hasTestTag("nav-bar"))
            gone("the rail", hasTestTag("nav-rail"))
            await("the same album", hasText(browsed.title))
            shot("380x700-album")
            window(900, 700, screen)
            await("the rail", hasTestTag("nav-rail"))
            gone("the bar", hasTestTag("nav-bar"))
            await("two panes", hasTestTag("library-detail-pane"))
            shot("900x700-library")
            window(600, 900, screen)
            shot("600x900-album")
            window(1920, 1080, screen)
            await("the docked pane", hasTestTag("supporting-pane"))
            shot("1920x1080-library")
            tab("Home")
            shot("1920x1080-home")

            // Now Playing at several shapes, opened once and carried through them.
            click(mini.inside())
            await("Now Playing", nowPlaying)
            for ((w, h) in listOf(1920 to 1080, 1280 to 800, 900 to 700, 600 to 900, 700 to 420, 380 to 460)) {
                window(w, h, screen)
                await("Now Playing at $w by $h", nowPlaying)
                await("its controls at $w by $h", hasTestTag("now-playing-controls"))
                shot("${w}x$h-now-playing")
                rule.onAllNodes(hasContentDescription("Pause") and hasAnyAncestor(nowPlaying)).onFirst().assertIsDisplayed()
            }
            // The queue stays chosen across a change of layout.
            window(1280, 800, screen)
            click(hasText("Queue") and hasAnyAncestor(nowPlaying))
            await("the queue", hasText("Up Next", substring = true, ignoreCase = true) and hasAnyAncestor(nowPlaying))
            window(500, 800, screen)
            await("the queue, narrow", hasText("Up Next", substring = true, ignoreCase = true) and hasAnyAncestor(nowPlaying))
            shot("500x800-queue")

            screen.onActivity { assertSame("the activity was never restarted", first, it) }
            assertTrue("the music plays on", playing())
            screen.onActivity { PlaybackHub.togglePlay(it) }
        }
    }

    @Test
    fun everythingByKeyboard() {
        window(1280, 800)
        ActivityScenario.launch(MainActivity::class.java).use { screen ->
            await("the app", hasText("Library") and hasAnyAncestor(bar))
            play(screen)
            // The first key only leaves touch mode; then Tab walks the controls.
            repeat(4) { press(KeyEvent.KEYCODE_TAB) }
            await("something has the focus", isFocused())

            press(KeyEvent.KEYCODE_3, ctrl = true)
            await("Library", hasText("Songs"))
            rule.onNode(hasText("Library") and hasAnyAncestor(bar)).assertIsSelected()
            repeat(3) { press(KeyEvent.KEYCODE_TAB) }
            shot("1280x800-focus-ring")

            // Enter opens the focused album; Escape goes back.
            focus(hasText(browsed.title) and hasClickAction())
            press(KeyEvent.KEYCODE_ENTER)
            await("the album", hasTestTag("library-detail-pane"))
            press(KeyEvent.KEYCODE_ESCAPE)
            gone("Escape closes the album", hasTestTag("library-detail-pane"))
            // Escape with nowhere left to go does nothing: the app stays.
            press(KeyEvent.KEYCODE_ESCAPE)
            press(KeyEvent.KEYCODE_1, ctrl = true)
            press(KeyEvent.KEYCODE_ESCAPE)
            await("still here", hasText("Library") and hasAnyAncestor(bar))

            // Shift+F10 opens the focused item's menu, and Escape closes it.
            press(KeyEvent.KEYCODE_3, ctrl = true)
            focus(hasText(browsed.title) and hasClickAction())
            press(KeyEvent.KEYCODE_F10, shift = true)
            await("the album's menu", hasText("Play next"))
            shot("1280x800-menu")
            press(KeyEvent.KEYCODE_ESCAPE)
            gone("Escape closes the menu", hasText("Play next"))

            // Ctrl+F searches; Escape clears the words.
            press(KeyEvent.KEYCODE_F, ctrl = true)
            await("the search field", hasSetTextAction() and isFocused())
            rule.onNode(hasSetTextAction()).performTextInput("fern")
            await("results", hasText("Fern Light"))
            press(KeyEvent.KEYCODE_ESCAPE)
            await("Escape clears the search") { text(hasSetTextAction()).isEmpty() }
            press(KeyEvent.KEYCODE_ESCAPE)
            gone("Escape leaves the field", hasSetTextAction() and isFocused())

            // Shift and the arrows move in the song.
            press(KeyEvent.KEYCODE_SPACE)
            await("Space pauses") { !playing() }
            screen.onActivity { PlaybackHub.seekTo(it, 5_000) }
            await("at 5 s") { position() in 4_000..7_000 }
            press(KeyEvent.KEYCODE_DPAD_RIGHT, shift = true)
            await("10 s on") { position() in 14_000..17_000 }
            press(KeyEvent.KEYCODE_DPAD_LEFT, shift = true)
            await("10 s back") { position() in 4_000..7_000 }

            // Now Playing keeps the keyboard to itself while it covers the pages.
            click(mini.inside())
            await("Now Playing", nowPlaying)
            press(KeyEvent.KEYCODE_TAB)
            await("the focus is in Now Playing", isFocused() and hasAnyAncestor(nowPlaying))
            repeat(24) {
                press(KeyEvent.KEYCODE_TAB)
                await("Tab $it stays in Now Playing", isFocused() and hasAnyAncestor(nowPlaying))
            }
            // The scrub bar takes the arrows.
            focus(hasContentDescription("Song position") and hasAnyAncestor(nowPlaying))
            press(KeyEvent.KEYCODE_DPAD_RIGHT)
            await("an arrow moves 5 s on") { position() in 9_000..12_000 }
            shot("1280x800-now-playing-focus")
            press(KeyEvent.KEYCODE_ESCAPE)
            gone("Escape closes Now Playing", nowPlaying)

            press(KeyEvent.KEYCODE_COMMA, ctrl = true)
            await("Settings", hasText("Playback and quality"))
            press(KeyEvent.KEYCODE_DPAD_LEFT, alt = true)
            gone("Alt+Left goes back", hasText("Playback and quality"))
        }
    }

    @Test
    fun settingsKeepAReadableWidthInAWideWindow() {
        window(1920, 1080)
        ActivityScenario.launch(MainActivity::class.java).use {
            await("the app", hasText("Library") and hasAnyAncestor(bar))
            press(KeyEvent.KEYCODE_COMMA, ctrl = true)
            val row = hasText("Playback and quality") and hasClickAction()
            await("Settings", row)
            val page = rule.onNode(hasTestTag("page:Settings")).fetchSemanticsNode().boundsInRoot
            val at = rule.onAllNodes(row).onFirst().fetchSemanticsNode().boundsInRoot
            // At 160 dpi a dp is a pixel. The page is wider than a row may grow.
            assertTrue("the page is wide: ${page.width}", page.width > 900f)
            assertTrue("a row is at most 720 dp wide: ${at.width}", at.width <= 720f)
            assertTrue("and still wide: ${at.width}", at.width >= 640f)
            assertTrue("in the middle: $at in $page", kotlin.math.abs((at.left - page.left) - (page.right - at.right)) <= 2f)
            shot("1920x1080-settings")
            window(380, 700)
            await("Settings, narrow", row)
            val narrow = rule.onAllNodes(row).onFirst().fetchSemanticsNode().boundsInRoot
            assertTrue("a narrow window's row fills it: ${narrow.width}", narrow.width >= 340f)
        }
    }

    @Test
    fun aMouseAndItsButtons() {
        window(1280, 800)
        ActivityScenario.launch(MainActivity::class.java).use { screen ->
            await("the app", hasText("Library") and hasAnyAncestor(bar))
            play(screen)

            // Right click: the album's menu, and the playing song's on the mini player.
            tab("Library")
            await("the album", hasText(browsed.title))
            rule.onAllNodes(hasText(browsed.title)).onFirst().performMouseInput { rightClick() }
            await("the album's menu", hasText("Play next"))
            press(KeyEvent.KEYCODE_ESCAPE)
            gone("the menu closes", hasText("Play next"))
            rule.onNode(mini).performMouseInput { rightClick() }
            await("the song's menu", hasText("Play next"))
            press(KeyEvent.KEYCODE_ESCAPE)
            gone("the menu closes", hasText("Play next"))

            // A mouse's Back button.
            rule.onAllNodes(hasText(browsed.title)).onFirst().performMouseInput { click() }
            await("the album", hasTestTag("library-detail-pane"))
            mouseBack()
            gone("the mouse's Back closes it", hasTestTag("library-detail-pane"))

            // Resting on a button names it.
            click(mini.inside())
            await("Now Playing", nowPlaying)
            rule.onAllNodes(hasContentDescription("Next") and hasAnyAncestor(nowPlaying)).onFirst()
                .performMouseInput { moveTo(center) }
            rule.mainClock.advanceTimeBy(1_000)
            await("the tooltip", hasText("Next (Ctrl+Right)"))
            shot("1280x800-tooltip")
            rule.onAllNodes(hasContentDescription("Next") and hasAnyAncestor(nowPlaying)).onFirst()
                .performMouseInput { exit() }
            gone("the tooltip leaves with the pointer", hasTestTag("hover-tip"))

            // Ctrl and the wheel size the lyrics.
            LyricsPrefs.load(context)
            val before = LyricsPrefs.choice.value
            try {
                instrumentation.runOnMainSync { LyricsPrefs.set(context, before.copy(size = LyricSize.STANDARD)) }
                click(hasText("Lyrics") and hasAnyAncestor(nowPlaying))
                await("the lyrics", hasTestTag("lyrics-panel"))
                rule.onNode(hasTestTag("lyrics-panel")).performMultiModalInput {
                    key { keyDown(Key.CtrlLeft) }
                    mouse {
                        moveTo(center)
                        scroll(-1f)
                    }
                    key { keyUp(Key.CtrlLeft) }
                }
                await("bigger words") { LyricsPrefs.choice.value.size == LyricSize.LARGE }
                shot("1280x800-lyrics-large")
            } finally {
                instrumentation.runOnMainSync { LyricsPrefs.set(context, before) }
            }
            screen.onActivity { PlaybackHub.togglePlay(it) }
        }
    }

    @Test
    fun askingForAnotherWindowKeepsOneAndItsMusic() {
        window(1280, 800)
        val open = Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        val one = start(open)
        try {
            await("the app", hasText("Library"))
            host.core.play(songs(), 0u, StartedFrom.ALBUM, null)
            instrumentation.runOnMainSync { PlaybackHub.playCurrent(one) }
            await("it plays") { playing() }
            // Android hands such a request to the window already in front (singleTop).
            context.startActivity(Intent(open).addFlags(Intent.FLAG_ACTIVITY_MULTIPLE_TASK))
            SystemClock.sleep(2_500)
            assertEquals("one window", listOf(one), windows())
            assertTrue("still connected", PlaybackHub.isConnected.value != null)
            assertTrue("still playing", playing())
            press(KeyEvent.KEYCODE_TAB)
            press(KeyEvent.KEYCODE_SPACE)
            await("Space still pauses") { !playing() }
        } finally {
            instrumentation.runOnMainSync {
                if (playing()) PlaybackHub.togglePlay(one)
                one.finishAndRemoveTask()
            }
        }
    }

    // --- Helpers ---

    /** The app's windows that are alive. */
    private fun windows(): List<MainActivity> {
        val found = LinkedHashSet<MainActivity>()
        instrumentation.runOnMainSync {
            val monitor = ActivityLifecycleMonitorRegistry.getInstance()
            Stage.values().filter { it != Stage.DESTROYED }.forEach { stage ->
                found.addAll(monitor.getActivitiesInStage(stage).filterIsInstance<MainActivity>())
            }
        }
        return found.toList()
    }

    /**
     * Starts a window and hands it back. Not `startActivitySync`: it waits for the main
     * thread to rest, which it never does while music plays and the bars move.
     */
    private fun start(intent: Intent): MainActivity {
        val monitor = instrumentation.addMonitor(MainActivity::class.java.name, null, false)
        try {
            context.startActivity(intent)
            val activity = instrumentation.waitForMonitorWithTimeout(monitor, TIMEOUT)
            return checkNotNull(activity as? MainActivity) { "the window never opened" }
        } finally {
            instrumentation.removeMonitor(monitor)
        }
    }

    private fun songs(): List<Long> {
        val all = host.core.songs(SongSort.TITLE, 0u, 100u)
        return played.tracks.map { title -> all.first { it.title == title }.id }
    }

    /** Plays one demo album, over and over, so it never runs out during a test. */
    private fun play(screen: ActivityScenario<MainActivity>) {
        val ids = songs()
        host.core.play(ids + ids + ids, 0u, StartedFrom.ALBUM, null)
        screen.onActivity { PlaybackHub.playCurrent(it) }
        await("it plays") { playing() }
        await("the mini player", mini)
    }

    private fun playing(): Boolean = runBlocking { PlaybackHub.state.first().isPlaying }

    private fun position(): Long = runBlocking { PlaybackHub.state.first().positionMs }

    /**
     * The window at [w] by [h] dp: the display resized at 160 dpi, which the activity gets
     * as a window resize (a configuration change it handles).
     */
    private fun window(w: Int, h: Int, screen: ActivityScenario<MainActivity>? = null) {
        shell("wm density 160")
        shell("wm size ${w}x$h")
        if (screen == null) {
            SystemClock.sleep(2_500)
            return
        }
        val until = SystemClock.uptimeMillis() + TIMEOUT
        var seen = ""
        while (true) {
            var fits = false
            screen.onActivity {
                val c = it.resources.configuration
                seen = "${c.screenWidthDp} by ${c.screenHeightDp}"
                // The system's own bars may take a strip of it.
                fits = c.screenWidthDp in (w - SYSTEM_STRIP)..w && c.screenHeightDp in (h - SYSTEM_STRIP)..h
            }
            if (fits) break
            assertTrue("the window never became $w by $h: it is $seen", SystemClock.uptimeMillis() < until)
            SystemClock.sleep(200)
        }
        rule.waitForIdle()
        SystemClock.sleep(700)
    }

    private fun press(key: Int, ctrl: Boolean = false, shift: Boolean = false, alt: Boolean = false) {
        rule.waitForIdle()
        var meta = 0
        if (ctrl) meta = meta or KeyEvent.META_CTRL_ON or KeyEvent.META_CTRL_LEFT_ON
        if (shift) meta = meta or KeyEvent.META_SHIFT_ON or KeyEvent.META_SHIFT_LEFT_ON
        if (alt) meta = meta or KeyEvent.META_ALT_ON or KeyEvent.META_ALT_LEFT_ON
        val at = SystemClock.uptimeMillis()
        instrumentation.sendKeySync(KeyEvent(at, at, KeyEvent.ACTION_DOWN, key, 0, meta))
        instrumentation.sendKeySync(KeyEvent(at, SystemClock.uptimeMillis(), KeyEvent.ACTION_UP, key, 0, meta))
        rule.waitForIdle()
    }

    /** What Android makes of a mouse's Back button: the Back key, from a mouse. */
    private fun mouseBack() {
        rule.waitForIdle()
        val at = SystemClock.uptimeMillis()
        for (action in listOf(KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP)) {
            instrumentation.sendKeySync(
                KeyEvent(at, SystemClock.uptimeMillis(), action, KeyEvent.KEYCODE_BACK, 0, 0, KeyCharacterMap.VIRTUAL_KEYBOARD, 0, 0, InputDevice.SOURCE_MOUSE),
            )
        }
        rule.waitForIdle()
    }

    private fun focus(matcher: SemanticsMatcher) {
        await("something to focus", matcher)
        rule.onAllNodes(matcher).onFirst().performSemanticsAction(SemanticsActions.RequestFocus)
        await("it has the focus", isFocused() and matcher)
    }

    private fun tab(name: String) = click(hasText(name) and hasAnyAncestor(bar))

    private fun click(matcher: SemanticsMatcher) {
        await("something to click", matcher)
        rule.onAllNodes(matcher).onFirst().performSemanticsAction(SemanticsActions.OnClick)
        rule.waitForIdle()
    }

    /** The mini player's own "open" action, on its cover and title. */
    private fun SemanticsMatcher.inside(): SemanticsMatcher = hasAnyAncestor(this) and hasClickAction() and
        hasContentDescription(", ${played.artist}", substring = true)


    /** How far the (one) vertical list matching [and] has scrolled. */
    private fun scrolled(and: SemanticsMatcher?): Float {
        val list = hasScrollToNodeAction() and SemanticsMatcher.keyIsDefined(SemanticsProperties.VerticalScrollAxisRange)
        val node = rule.onAllNodes(if (and == null) list else list and and).onFirst().fetchSemanticsNode()
        return node.config[SemanticsProperties.VerticalScrollAxisRange].value()
    }

    private fun text(matcher: SemanticsMatcher): String =
        rule.onNode(matcher).fetchSemanticsNode().config.getOrElse(SemanticsProperties.EditableText) { androidx.compose.ui.text.AnnotatedString("") }.text

    private fun await(what: String, matcher: SemanticsMatcher) =
        await(what) { rule.onAllNodes(matcher).fetchSemanticsNodes().isNotEmpty() }

    private fun gone(what: String, matcher: SemanticsMatcher) =
        await(what) { rule.onAllNodes(matcher).fetchSemanticsNodes().isEmpty() }

    private fun await(what: String, done: () -> Boolean) {
        try {
            rule.waitUntil(TIMEOUT) { runCatching(done).getOrDefault(false) }
        } catch (e: androidx.compose.ui.test.ComposeTimeoutException) {
            shot("failed-" + what.filter { it.isLetterOrDigit() }.take(40))
            val screen = runCatching { rule.onAllNodes(androidx.compose.ui.test.isRoot()).printToString(maxDepth = 40) }.getOrDefault("?")
            throw AssertionError("Not reached: $what.\n$screen", e)
        }
    }

    private fun shell(command: String) {
        val pfd = instrumentation.uiAutomation.executeShellCommand(command)
        ParcelFileDescriptor.AutoCloseInputStream(pfd).use { it.readBytes() }
    }

    private fun shot(name: String) {
        // Covers load off the main thread.
        SystemClock.sleep(1_000)
        shell("screencap -p /data/local/tmp/encore-shot-desk-$name.png")
    }

    private companion object {
        const val TIMEOUT = 20_000L
        const val SYSTEM_STRIP = 150
    }
}
