package uk.gcartee.encore.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import uk.gcartee.encore.app.ui.tv.IdleSleep

/** Encore TV's "Sleep mode by itself". */
class IdleSleepTest {
    @Test
    fun dueOnlyWhenChosenPlayingAndUntouchedLongEnough() {
        assertFalse(IdleSleep.due(0, playing = true, idleMs = 3_600_000))
        assertFalse(IdleSleep.due(2, playing = false, idleMs = 3_600_000))
        assertFalse(IdleSleep.due(2, playing = true, idleMs = 119_999))
        assertTrue(IdleSleep.due(2, playing = true, idleMs = 120_000))
        assertFalse(IdleSleep.due(15, playing = true, idleMs = 120_000))
    }

    @Test
    fun aKeyStartsTheWaitAgain() {
        IdleSleep.touched(nowMs = 1_000)
        assertEquals(4_000, IdleSleep.idleMs(nowMs = 5_000))
        IdleSleep.touched(nowMs = 5_000)
        assertEquals(0, IdleSleep.idleMs(nowMs = 5_000))
    }
}
