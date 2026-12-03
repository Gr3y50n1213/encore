package uk.gcartee.encore.app

import android.graphics.Bitmap
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.input.InputMode
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalInputModeManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import uk.gcartee.encore.app.ui.player.PlayPauseButton
import uk.gcartee.encore.app.ui.player.SkipButton
import uk.gcartee.encore.app.ui.theme.EncoreTheme

/**
 * Plan section 24, the control states of section 22: Play and pause and Previous and Next at
 * rest, pressed, selected (playing), loading, disabled and focused. Each state is drawn and
 * compared with rest, and its words for TalkBack are checked.
 */
@OptIn(ExperimentalTestApi::class)
@RunWith(AndroidJUnit4::class)
class ControlStatesTest {
    @get:Rule
    val rule = createComposeRule()

    private var playing by mutableStateOf(false)
    private var loading by mutableStateOf(false)
    private var enabled by mutableStateOf(true)

    private fun show(control: @Composable () -> Unit) {
        rule.setContent {
            val input = LocalInputModeManager.current
            // Focus rings show for a keyboard or a remote, not for touch.
            androidx.compose.runtime.SideEffect { input.requestInputMode(InputMode.Keyboard) }
            EncoreTheme(dark = true) {
                CompositionLocalProvider(LocalDensity provides Density(2f, 1f)) {
                    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                        Box(Modifier.testTag(FRAME).background(MaterialTheme.colorScheme.surface).padding(16.dp)) { control() }
                    }
                }
            }
        }
    }

    private fun picture(name: String): Bitmap {
        rule.waitForIdle()
        val bitmap = rule.onNodeWithTag(FRAME).captureToImage().asAndroidBitmap()
        val files = InstrumentationRegistry.getInstrumentation().targetContext.filesDir
        File(files, "sheet-control-$name.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        return bitmap
    }

    private fun button() = rule.onNode(hasClickAction())

    private fun words(): Pair<String?, String?> {
        val config = button().fetchSemanticsNode().config
        return config.getOrNull(SemanticsProperties.ContentDescription)?.joinToString() to config.getOrNull(SemanticsProperties.StateDescription)
    }

    private fun differs(a: Bitmap, b: Bitmap, what: String) = assertFalse("$what looks like rest", a.sameAs(b))

    /** Pressed: held down long enough for the shape to settle, then let go outside. */
    private fun pressed(name: String): Bitmap {
        button().performTouchInput { down(center) }
        rule.mainClock.advanceTimeBy(SETTLE_MS)
        val shot = picture("$name-pressed")
        button().performTouchInput { cancel() }
        rule.waitForIdle()
        return shot
    }

    @Test
    fun playAndPause() {
        show { PlayPauseButton(playing, loading, onToggle = {}, enabled = enabled) }
        val rest = picture("play-rest")
        assertEquals("Play" to "Paused", words())
        button().assertIsEnabled()

        differs(pressed("play"), rest, "pressed")

        playing = true
        val selected = picture("play-selected")
        differs(selected, rest, "playing")
        assertEquals("Pause" to "Playing", words())
        playing = false
        loading = true
        val busy = picture("play-loading")
        differs(busy, rest, "loading")
        assertEquals("Pause" to "Loading", words())

        loading = false
        enabled = false
        differs(picture("play-disabled"), rest, "disabled")
        button().assertIsNotEnabled()

        enabled = true
        rule.waitForIdle()
        button().performSemanticsAction(SemanticsActions.RequestFocus)
        button().assertIsFocused()
        picture("play-focused")
    }

    @Test
    fun next() {
        show { SkipButton(next = true, onClick = {}, enabled = enabled) }
        val rest = picture("next-rest")
        assertEquals("Next", rule.onNode(hasClickAction()).fetchSemanticsNode().config.getOrNull(SemanticsProperties.ContentDescription)?.joinToString())
        differs(pressed("next"), rest, "pressed")
        enabled = false
        differs(picture("next-disabled"), rest, "disabled")
        button().assertIsNotEnabled()
        enabled = true
        rule.waitForIdle()
        button().performSemanticsAction(SemanticsActions.RequestFocus)
        button().assertIsFocused()
        picture("next-focused")
    }

    /** Board 09, item 6: held, the skip buttons scan; neither way of letting go skips. */
    @Test
    fun holdingScansAndTheNextPressIsASkipAgain() {
        var skips = 0
        val scans = mutableListOf<Boolean>()
        show { SkipButton(next = true, onClick = { skips++ }, onScan = { scans.add(it) }) }
        // Held, then the finger slides off: the scan stops and nothing is skipped.
        button().performTouchInput { down(center) }
        rule.mainClock.advanceTimeBy(HOLD_MS)
        button().performTouchInput { cancel() }
        rule.waitForIdle()
        assertEquals(listOf(true, false), scans)
        button().performClick()
        rule.waitForIdle()
        assertEquals("the press after a slid-off hold is a skip", 1, skips)
        // Held and let go: the scan stops, and that release is no skip. (The pause is for
        // the 200 ms transport debounce, which runs on the real clock.)
        Thread.sleep(DEBOUNCE_PAUSE_MS)
        scans.clear()
        button().performTouchInput { down(center) }
        rule.mainClock.advanceTimeBy(HOLD_MS)
        button().performTouchInput { up() }
        rule.waitForIdle()
        assertEquals(listOf(true, false), scans)
        assertEquals(1, skips)
    }

    private companion object {
        const val FRAME = "frame"
        const val SETTLE_MS = 600L
        const val HOLD_MS = 1_500L
        const val DEBOUNCE_PAUSE_MS = 400L
    }
}
