package uk.gcartee.encore.app

import org.junit.Assert.assertTrue
import org.junit.Test
import uk.gcartee.encore.app.ui.player.TransportSize
import uk.gcartee.encore.tokens.EncoreTokens.AndroidToggleShape

/**
 * Plan section 24: no pill-shaped pause button. Playing (the button shows Pause) is a rounded
 * square: its corners stay under half its height, and pressing tightens them further.
 */
class TransportShapeTest {
    @Test
    fun thePauseButtonIsNeverAPill() {
        for (size in TransportSize.entries) {
            assertTrue("$size: playing corners ${size.checkedRadius} of height ${size.playH}", size.checkedRadius * 2 < size.playH)
            assertTrue("$size: pressed ${size.pressedRadius} is no rounder than playing ${size.checkedRadius}", size.pressedRadius <= size.checkedRadius)
        }
    }

    @Test
    fun pausedIsFullyRound() {
        assertTrue(AndroidToggleShape.restRadiusPercent == 50)
    }
}
