package uk.gcartee.encore.app

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import uk.gcartee.encore.app.ui.fold.FoldSplit
import uk.gcartee.encore.app.ui.fold.Posture

/** Boards 29 and 36: half open, nothing is drawn across the hinge. */
@RunWith(AndroidJUnit4::class)
class FoldSplitTest {
    @get:Rule
    val rule = createComposeRule()

    @Test
    fun tabletopPutsOneAboveTheHingeAndOneBelow() {
        var first = Rect.Zero
        var second = Rect.Zero
        rule.setContent {
            FoldSplit(
                Posture.Tabletop(600, 650),
                Modifier.fillMaxSize(),
                first = { Box(Modifier.fillMaxSize().onGloballyPositioned { first = it.boundsInWindow() }) },
                second = { Box(Modifier.fillMaxSize().onGloballyPositioned { second = it.boundsInWindow() }) },
            )
        }
        rule.waitForIdle()
        rule.waitUntil(5_000) { first.bottom <= 600f && second.top >= 650f }
        assertTrue("$first $second", first.height > 0 && second.height > 0)
    }

    @Test
    fun bookPutsOneEachSide() {
        var first = Rect.Zero
        var second = Rect.Zero
        rule.setContent {
            FoldSplit(
                Posture.Book(400, 440),
                Modifier.fillMaxSize(),
                first = { Box(Modifier.fillMaxSize().onGloballyPositioned { first = it.boundsInWindow() }) },
                second = { Box(Modifier.fillMaxSize().onGloballyPositioned { second = it.boundsInWindow() }) },
            )
        }
        rule.waitForIdle()
        rule.waitUntil(5_000) { first.right <= 400f && second.left >= 440f }
        assertTrue("$first $second", first.width > 0 && second.width > 0)
    }
}
