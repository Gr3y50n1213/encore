package uk.gcartee.encore.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import uk.gcartee.encore.app.core.EarlierLearningChoice
import uk.gcartee.encore.app.core.Listening
import uk.gcartee.encore.app.core.ListeningCore
import uk.gcartee.encore.core.ListeningMode
import uk.gcartee.encore.core.ListeningState

class ListeningTest {
    /** The core as CORE-API describes it: Guest refuses both switches. */
    private class Core : ListeningCore {
        var learning = true
        var privately = false
        var guest = false
        var calls = 0

        override fun state() = ListeningState(
            mode = if (guest) ListeningMode.GUEST else if (privately) ListeningMode.PRIVATE else if (learning) ListeningMode.NORMAL else ListeningMode.LEARNING_OFF,
            learning = learning,
            privateListening = privately && !guest,
            privateEndsIfIdleUtcMs = null,
            guest = guest,
        )

        override fun setLearning(on: Boolean): ListeningState? {
            if (guest) return null
            calls++
            learning = on
            return state()
        }

        override fun setPrivate(on: Boolean): ListeningState? {
            if (guest) return null
            calls++
            privately = on
            return state()
        }
    }

    private class Earlier(vararg off: String) : EarlierLearningChoice {
        val off = off.toMutableSet()
        override fun isOff(profile: String) = profile in off
        override fun forget(profile: String) {
            off.remove(profile)
        }
    }

    private val core = Core()
    private var profile: String? = "a"

    private fun listening(earlier: Earlier = Earlier()) = Listening(core, earlier, { profile })

    @Test
    fun anEarlierLearningOffIsCarriedOverOnce() {
        val earlier = Earlier("a")
        val l = listening(earlier)
        l.refresh()
        l.refresh()
        assertFalse(core.learning)
        assertFalse(l.learning.value)
        assertEquals(1, core.calls)
        assertTrue(earlier.off.isEmpty())
    }

    @Test
    fun inGuestTheEarlierChoiceWaits() {
        val earlier = Earlier("a")
        core.guest = true
        val l = listening(earlier)
        l.refresh()
        assertTrue(l.guestOn.value)
        assertEquals(setOf("a"), earlier.off)
        core.guest = false
        l.refresh()
        assertFalse(core.learning)
        assertTrue(earlier.off.isEmpty())
    }

    @Test
    fun guestRefusesPrivateListening() {
        core.guest = true
        val l = listening()
        assertFalse(l.setPrivate(true))
        assertFalse(l.setPrivate(false))
        assertFalse(l.setLearningOff(true))
        assertEquals(0, core.calls)
    }

    @Test
    fun theBadgeFollowsTheCore() {
        val l = listening()
        assertTrue(l.setPrivate(true))
        assertTrue(l.privateOn.value)
        // Private listening ran out: the core's event.
        core.privately = false
        l.changed(core.state())
        assertFalse(l.privateOn.value)
    }

    @Test
    fun theTwoSwitchesStayApart() {
        val l = listening()
        l.setLearningOff(true)
        l.setPrivate(true)
        l.setPrivate(false)
        assertTrue(l.learningOff())
        l.setPrivate(true)
        l.setLearningOff(false)
        assertTrue(l.privateOn.value)
    }

    @Test
    fun aClosedProfileShowsNothing() {
        val l = listening()
        l.setPrivate(true)
        l.closed()
        assertFalse(l.privateOn.value)
        assertTrue(l.learning.value)
    }
}
