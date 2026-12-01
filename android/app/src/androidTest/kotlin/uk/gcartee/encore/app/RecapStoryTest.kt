package uk.gcartee.encore.app

import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.click
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.recap.parseRecap
import uk.gcartee.encore.app.ui.components.AppActions
import uk.gcartee.encore.app.ui.components.LocalAppActions
import uk.gcartee.encore.app.ui.components.LocalToaster
import uk.gcartee.encore.app.ui.components.Toaster
import uk.gcartee.encore.app.ui.recap.RecapPlayer
import uk.gcartee.encore.app.ui.theme.EncoreTheme

/**
 * The recap played through, on the core's heaviest golden history and no server: Play my
 * year, a screen that moves on by itself, the buttons, a tap back and a tap forward, the
 * playlist, Watch again and Close. The clock is driven by hand.
 */
@OptIn(ExperimentalTestApi::class)
@RunWith(AndroidJUnit4::class)
class RecapStoryTest {
    @get:Rule
    val rule = createComposeRule()

    private val instrumentation = InstrumentationRegistry.getInstrumentation()

    @Test
    fun theStoryPlaysThroughAndCloses() {
        val context = instrumentation.targetContext
        val host = CoreHost.get(context)
        val recap = parseRecap(instrumentation.context.assets.open("recap/heavy.expected.json").bufferedReader().use { it.readText() })
        var closed = false
        rule.mainClock.autoAdvance = false
        rule.setContent {
            EncoreTheme(dark = true) {
                val scope = rememberCoroutineScope()
                val toaster = remember { Toaster(SnackbarHostState(), scope) }
                val actions = remember { AppActions(host, toaster, context, open = {}, openNowPlaying = {}) }
                CompositionLocalProvider(LocalToaster provides toaster, LocalAppActions provides actions) {
                    RecapPlayer(host, recap, place = null, onClose = { closed = true })
                }
            }
        }
        // The welcome waits for the listener.
        settle(12_000)
        press("Play my year")
        there("Your top artist")
        // A timed screen moves on by itself (6 to 9 seconds each).
        settle(9_200)
        there("Your songs")
        press("Next")
        there("Your top album")
        press("Next")
        there("minutes of music")
        tap(0.1f)
        there("Your top album")
        press("Next")
        there("minutes of music")
        tap(0.9f)
        there("Share your year")
        press("Your ’26 playlist")
        there("Your Top Songs 2026")
        press("Watch again")
        there("Your year in music")
        rule.onNodeWithContentDescription("Close your 2026").performClick()
        settle()
        assertTrue("Close closes", closed)
    }

    private fun settle(ms: Long = 1_000) {
        rule.mainClock.advanceTimeBy(ms)
        rule.waitForIdle()
    }

    private fun there(text: String) {
        rule.onNodeWithText(text).assertExists()
    }

    private fun press(text: String) {
        rule.onNodeWithText(text).performClick()
        settle()
    }

    /** A tap on the picture, [across] of the way over. The story ignores one right after a screen appears. */
    private fun tap(across: Float) {
        Thread.sleep(500)
        rule.onRoot().performTouchInput { click(Offset(width * across, height * 0.22f)) }
        settle()
    }
}
