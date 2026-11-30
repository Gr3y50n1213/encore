package uk.gcartee.encore.app

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.painter.ColorPainter
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.TouchInjectionScope
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import uk.gcartee.encore.app.ui.components.SwipeAction
import uk.gcartee.encore.app.ui.components.SwipeRow
import uk.gcartee.encore.app.ui.player.ScrubBar
import uk.gcartee.encore.app.ui.player.SkipSwipeArea
import uk.gcartee.encore.app.ui.theme.EncoreTheme
import uk.gcartee.encore.core.ChosenBy
import uk.gcartee.encore.core.QueueEntry
import uk.gcartee.encore.core.SkipTarget
import uk.gcartee.encore.core.Song

/**
 * Board 42 and plan section 24, "Swipes": row swipes, the player's skip swipe and the song
 * position bar, left to right and right to left, with real touches and no core or server.
 */
@OptIn(ExperimentalTestApi::class)
@RunWith(AndroidJUnit4::class)
class SwipeGesturesTest {
    @get:Rule
    val rule = createComposeRule()

    private val done = mutableListOf<String>()

    private fun show(direction: LayoutDirection, content: @Composable () -> Unit) {
        rule.setContent {
            EncoreTheme {
                CompositionLocalProvider(LocalLayoutDirection provides direction) {
                    Box(Modifier.fillMaxSize()) { content() }
                }
            }
        }
        rule.waitForIdle()
    }

    private fun row(direction: LayoutDirection) = show(direction) {
        Box(Modifier.width(WIDTH.dp).testTag(TAG)) {
            SwipeRow(
                toEnd = SwipeAction("Play next", false, { ColorPainter(Color.Black) }) { done += "next" },
                toStart = SwipeAction("Remove", true, { ColorPainter(Color.Black) }) { done += "remove" },
            ) { Box(Modifier.width(WIDTH.dp).height(HEIGHT.dp)) { Text("A song") } }
        }
    }

    /** A slow drag (never a flick) from [from] of the width, by [by] of the width, in steps. */
    private fun drag(from: Float, by: Float, down: Float = 0f) {
        rule.onNodeWithTag(TAG).performTouchInput { slow(Offset(width * from, height / 2f), Offset(width * by, down)) }
        rule.waitForIdle()
    }

    private fun TouchInjectionScope.slow(start: Offset, travel: Offset) {
        down(start)
        repeat(STEPS) { moveBy(travel / STEPS.toFloat(), delayMillis = STEP_MS) }
        advanceEventTime(STEP_MS)
        up()
    }

    private fun expect(vararg what: String) {
        rule.runOnIdle { assertEquals(what.toList(), done.toList()) }
        done.clear()
    }

    @Test
    fun aRowArmsAtAQuarterAndADestructiveOneAtThreeFifths() {
        row(LayoutDirection.Ltr)
        drag(from = 0.3f, by = 0.15f)
        expect()
        drag(from = 0.3f, by = 0.45f)
        expect("next")
        drag(from = 0.88f, by = -0.45f)
        expect()
        drag(from = 0.9f, by = -0.8f)
        expect("remove")
    }

    @Test
    fun aRowSwipeIsMirroredRightToLeft() {
        row(LayoutDirection.Rtl)
        drag(from = 0.7f, by = -0.45f)
        expect("next")
        drag(from = 0.3f, by = 0.45f)
        expect()
        drag(from = 0.1f, by = 0.8f)
        expect("remove")
    }

    @Test
    fun theEdgeAndAScrollNeverSwipeARow() {
        row(LayoutDirection.Ltr)
        drag(from = 0.02f, by = 0.6f)
        expect()
        drag(from = 0.3f, by = 0.4f, down = 600f)
        expect()
    }

    @Test
    fun aRowOffersItsActionsToTalkBack() {
        row(LayoutDirection.Ltr)
        val node = rule.onNode(SemanticsMatcher.keyIsDefined(SemanticsActions.CustomActions)).fetchSemanticsNode()
        assertEquals(listOf("Play next", "Remove"), node.config[SemanticsActions.CustomActions].map { it.label })
    }

    private fun player(direction: LayoutDirection, atEnd: Boolean = false) = show(direction) {
        SkipSwipeArea(
            target = { forward -> if (atEnd) SkipTarget(null, true) else SkipTarget(entry(if (forward) 2L else 3L), false) },
            current = entry(1L),
            onNext = { done += "next" },
            onPrevious = { done += "previous" },
            modifier = Modifier.width(WIDTH.dp).testTag(TAG),
            onSwipeUp = { done += "up" },
            onEndOfQueue = { if (it) done += "end" },
        ) { entry, _ -> Box(Modifier.width(WIDTH.dp).height(PLAYER_HEIGHT.dp)) { Text(entry?.song?.title.orEmpty()) } }
    }

    @Test
    fun thePlayerSkipsPastTheArmPointOnly() {
        player(LayoutDirection.Ltr)
        // 36 of 300 dp: under the 60 dp arm point.
        drag(from = 0.5f, by = -0.12f)
        expect()
        drag(from = 0.7f, by = -0.45f)
        expect("next")
        drag(from = 0.3f, by = 0.45f)
        expect("previous")
    }

    @Test
    fun thePlayerSwipeIsMirroredRightToLeft() {
        player(LayoutDirection.Rtl)
        drag(from = 0.7f, by = -0.45f)
        expect("previous")
        drag(from = 0.3f, by = 0.45f)
        expect("next")
    }

    @Test
    fun theEndOfTheQueueSpringsBackAndSaysSo() {
        player(LayoutDirection.Ltr, atEnd = true)
        drag(from = 0.7f, by = -0.5f)
        expect("end")
    }

    @Test
    fun anUpwardDragOpensThePlayerAndNeverSkips() {
        player(LayoutDirection.Ltr)
        drag(from = 0.5f, by = 0f, down = -200f)
        expect("up")
    }

    private fun bar(direction: LayoutDirection) = show(direction) {
        ScrubBar(
            positionMs = 0, durationMs = DURATION, playing = false, colour = Color.Black,
            onSeek = { done += "${(it * 100 + DURATION / 2) / DURATION}" }, onScrub = {},
            modifier = Modifier.width(WIDTH.dp).testTag(TAG),
        )
    }

    private fun tapQuarterFromTheLeft() {
        rule.onNodeWithTag(TAG).performTouchInput {
            down(Offset(width * 0.25f, height / 2f))
            up()
        }
        rule.waitForIdle()
    }

    @Test
    fun theSongBarReadsATouchFromTheLeft() {
        bar(LayoutDirection.Ltr)
        tapQuarterFromTheLeft()
        expect("25")
    }

    @Test
    fun theSongBarReadsATouchFromTheRightWhenRightToLeft() {
        bar(LayoutDirection.Rtl)
        tapQuarterFromTheLeft()
        expect("75")
        // Dragging towards the left moves forward.
        drag(from = 0.5f, by = -0.25f)
        expect("75")
    }

    private fun entry(uid: Long) = QueueEntry(
        uid,
        Song(uid, 1L, "Song $uid", "Artist", "Artist", null, null, null, null, 200_000L, null, null, false, null, null),
        ChosenBy.USER,
    )

    private companion object {
        const val TAG = "swiped"
        const val WIDTH = 300
        const val HEIGHT = 56
        const val PLAYER_HEIGHT = 120
        const val STEPS = 12
        const val STEP_MS = 60L
        const val DURATION = 100_000L
    }
}
