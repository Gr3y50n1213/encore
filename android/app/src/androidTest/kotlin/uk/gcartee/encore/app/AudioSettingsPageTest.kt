package uk.gcartee.encore.app

import android.app.UiAutomation
import android.content.Context
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.printToString
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.playback.PlaybackPrefs
import uk.gcartee.encore.app.playback.audio.AudioEffects
import uk.gcartee.encore.app.playback.audio.EqPreset

/**
 * ADR android-0011: Settings > Playback and quality, its Crossfade switch and length, and the
 * Equalizer page: the switch, a preset, a band moved (which makes it Custom), all saved on the
 * device and read back from its preferences, then put back. Runs signed in to the Jellyfin
 * replay (a profile has to be open to reach Settings), after the Lock screen and widgets test.
 */
@OptIn(ExperimentalTestApi::class)
@RunWith(AndroidJUnit4::class)
class AudioSettingsPageTest {
    @get:Rule
    val rule = createAndroidComposeRule<MainActivity>()

    private val replayUrl: String? = InstrumentationRegistry.getArguments().getString("replayUrl")
    private val automation: UiAutomation get() = InstrumentationRegistry.getInstrumentation().uiAutomation

    @Test
    fun crossfadeAndTheEqualizerChangeAndAreSavedOnTheDevice() {
        assumeTrue("needs the Jellyfin replay (replayUrl)", replayUrl != null)
        val host = CoreHost.get(rule.activity)
        step("the profile from the sign-in test is open", TIMEOUT) { host.profileOpen.value }
        val context = rule.activity
        val eqWas = AudioEffects.eq.value
        val crossfadeWas = AudioEffects.crossfade.value
        try {
            rule.onNodeWithContentDescription("Profiles and settings").performClick()
            step("the profile sheet shows Settings", TIMEOUT) { has("Settings") }
            rule.onNodeWithText("Settings").performClick()
            step("the Settings root shows Playback and quality", TIMEOUT) { has("Playback and quality") }
            rule.onNodeWithText("Playback and quality").performClick()
            step("the page opens", TIMEOUT) { has("Sleep timer") && has("Equalizer") }

            // Crossfade: off by default here (a fresh install), on with its length shown.
            reach(PLAYBACK, "Crossfade")
            if (!AudioEffects.crossfade.value.on) toggleNamed(PLAYBACK, "Crossfade")
            step("crossfade is on", TIMEOUT) { AudioEffects.crossfade.value.on }
            reach(PLAYBACK, "Length")
            rule.onNodeWithTag(PLAYBACK_PAGE).performScrollToNode(hasTestTag("crossfade-length"))
            step("the length shows", TIMEOUT) { has("${AudioEffects.crossfade.value.seconds} s") }
            assertTrue("saved on the device", prefs(context).getBoolean("crossfade-on", false))
            shot("20-playback-crossfade")

            // The line that says what happened to the last song's crossfade (CrossfadeRules.whyNot's own words).
            rule.runOnUiThread { AudioEffects.noteCrossfade("No crossfade: the next song follows on the same album, so it stays gapless.") }
            rule.onNodeWithTag(PLAYBACK_PAGE).performScrollToNode(hasTestTag("crossfade-note"))
            // Then to the middle of the page, so that on a phone its heading and the switch above show too.
            val noteTop = rule.onNodeWithTag("crossfade-note").fetchSemanticsNode().positionInRoot.y
            val pageMiddle = rule.onNodeWithTag(PLAYBACK_PAGE).fetchSemanticsNode().boundsInRoot.center.y
            rule.onNodeWithTag(PLAYBACK_PAGE).performSemanticsAction(SemanticsActions.ScrollBy) { it(0f, noteTop - pageMiddle) }
            // Whatever it says by now: a song still playing from an earlier test may have spoken since.
            step("the last crossfade is told", TIMEOUT) { has("Last crossfade") && has(AudioEffects.crossfadeNote.value.orEmpty()) }
            shot("20c-playback-last-crossfade")

            // ADR android-0012: the rest of board 17's playback settings, saved on the device.
            val playbackWas = PlaybackPrefs.choice.value
            for (title in listOf("Loudness normalization", "Pause when headphones unplug", "Resume after interruptions")) {
                reach(PLAYBACK, title)
                val before = PlaybackPrefs.choice.value
                toggleNamed(PLAYBACK, title)
                step("$title changes", TIMEOUT) { PlaybackPrefs.choice.value != before }
            }
            val now = PlaybackPrefs.choice.value
            assertEquals(!playbackWas.normalise, now.normalise)
            assertEquals(!playbackWas.pauseOnUnplug, now.pauseOnUnplug)
            assertEquals(!playbackWas.resumeAfterInterruption, now.resumeAfterInterruption)
            val saved = context.getSharedPreferences("playback", Context.MODE_PRIVATE)
            assertEquals(now.normalise, saved.getBoolean("normalise", false))
            rule.runOnUiThread { PlaybackPrefs.set(context, playbackWas) }
            shot("20b-playback-more")

            // The equalizer page.
            rule.onNodeWithTag(PLAYBACK_PAGE).performScrollToNode(hasText("Equalizer"))
            rule.onNode(hasText("Equalizer") and hasAnyAncestor(hasTestTag(PLAYBACK))).performSemanticsAction(SemanticsActions.OnClick)
            step("the equalizer page opens", TIMEOUT) { has("Presets") }
            if (!AudioEffects.eq.value.on) toggleNamed(EQ_PAGE, "Equalizer")
            step("the equalizer is on", TIMEOUT) { AudioEffects.eq.value.on }
            rule.onNodeWithTag(EQ_PAGE).performScrollToNode(hasText("Rock"))
            rule.onNodeWithText("Rock").performSemanticsAction(SemanticsActions.OnClick)
            step("Rock is chosen", TIMEOUT) { AudioEffects.eq.value.preset == EqPreset.ROCK }
            assertEquals(EqPreset.ROCK.gainsDb, AudioEffects.eqNow.gainsDb)
            shot("21-equalizer")

            // Moving a band makes the curve Custom, from Rock's bands.
            rule.onNodeWithTag(EQ_PAGE).performScrollToNode(hasTestTag("eq-band-5"))
            rule.onNode(hasContentDescription("1 kilohertz"))
                .performSemanticsAction(SemanticsActions.SetProgress) { it(6f) }
            step("a moved band is Custom", TIMEOUT) { AudioEffects.eq.value.preset == EqPreset.CUSTOM }
            assertEquals(6f, AudioEffects.eq.value.custom[5], 0.01f)
            assertEquals("the other bands are Rock's", EqPreset.ROCK.gainsDb!![0], AudioEffects.eq.value.custom[0], 0.01f)
            assertEquals("custom", prefs(context).getString("eq-preset", null))
            rule.onNodeWithTag(EQ_PAGE).performScrollToNode(hasTestTag("eq-preamp"))
            reach(EQ_PAGE, "Reset to flat")
            shot("22-equalizer-bands")
        } finally {
            rule.runOnUiThread {
                AudioEffects.setEq(context, eqWas)
                AudioEffects.setCrossfade(context, crossfadeWas)
                AudioEffects.noteCrossfade(null)
            }
        }
    }

    /**
     * Flips the switch on the row named [title] (its switch is named by the row, board 17), on
     * the page tagged [pageTag]: on a tablet the Settings root, with its own Crossfade switch, is beside it.
     */
    private fun toggleNamed(pageTag: String, title: String) {
        // By its click action, not a tap: the row can sit under the player bar or the screen's edge.
        // The switch is its own node inside the row's named box.
        val named = hasContentDescription(title) or hasAnyAncestor(hasContentDescription(title))
        rule.onNode(isToggleable() and named and hasAnyAncestor(hasTestTag(pageTag)))
            .performSemanticsAction(SemanticsActions.OnClick)
    }

    private fun prefs(context: Context) = context.getSharedPreferences("audio-effects", Context.MODE_PRIVATE)

    private fun has(text: String): Boolean = rule.onAllNodes(hasText(text)).fetchSemanticsNodes().isNotEmpty()

    private fun reach(pageTag: String, text: String) {
        rule.onNodeWithTag(pageTag).performScrollToNode(hasText(text))
        step("\"$text\" is on the page", TIMEOUT) { has(text) }
    }

    /** A screenshot for the review, taken by the shell (device-check.sh pulls them). */
    private fun shot(name: String) {
        // As after a finger tap: no keyboard focus ring in the picture.
        androidx.test.platform.app.InstrumentationRegistry.getInstrumentation().setInTouchMode(true)
        rule.waitForIdle()
        Thread.sleep(SETTLE_MS)
        val pfd = automation.executeShellCommand("screencap -p /data/local/tmp/encore-shot-$name.png")
        android.os.ParcelFileDescriptor.AutoCloseInputStream(pfd).use { it.readBytes() }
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
        const val SETTLE_MS = 800L
        const val PLAYBACK = "page:Playback and quality"
        const val PLAYBACK_PAGE = PLAYBACK
        const val EQ_PAGE = "page:Equalizer"
    }
}
