package uk.gcartee.encore.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import uk.gcartee.encore.app.core.Listening
import uk.gcartee.encore.app.core.ListeningMemory
import uk.gcartee.encore.core.ListeningMode

class ListeningTest {
    private class Memory : ListeningMemory {
        val learning = mutableSetOf<String>()
        val privately = mutableMapOf<String, Long>()
        override fun learningOff(profile: String) = profile in learning
        override fun setLearningOff(profile: String, off: Boolean) {
            if (off) learning.add(profile) else learning.remove(profile)
        }
        override fun privateSinceMs(profile: String) = privately[profile]
        override fun setPrivateSince(profile: String, ms: Long?) {
            if (ms == null) privately.remove(profile) else privately[profile] = ms
        }
    }

    private val memory = Memory()
    private var profile: String? = "a"
    private var guest = false
    private var now = 1_000_000L
    /** The core's mode, as the last accepted call left it. */
    private var mode = ListeningMode.NORMAL
    private var calls = 0

    private fun listening() = Listening(memory, { profile }, { guest }, { mode = it; calls++; true }, { now }, TWO_HOURS)

    /** What the core does on every open: back to Normal. */
    private fun coreOpens(id: String) {
        profile = id
        mode = ListeningMode.NORMAL
    }

    @Test
    fun learningOffComesBackAfterEveryProfileSwitch() {
        val l = listening()
        l.refresh()
        l.setLearningOff(true)
        coreOpens("b")
        l.refresh()
        assertEquals(ListeningMode.NORMAL, mode)
        coreOpens("a")
        l.refresh()
        assertEquals(ListeningMode.LEARNING_OFF, mode)
    }

    @Test
    fun turningPrivateOffKeepsLearningOff() {
        val l = listening()
        l.setLearningOff(true)
        assertTrue(l.setPrivate(true))
        assertEquals(ListeningMode.PRIVATE, mode)
        assertTrue(l.setPrivate(false))
        assertEquals(ListeningMode.LEARNING_OFF, mode)
    }

    @Test
    fun changingLearningLeavesPrivateOn() {
        val l = listening()
        l.setPrivate(true)
        l.setLearningOff(true)
        assertEquals(ListeningMode.PRIVATE, mode)
        l.setLearningOff(false)
        assertEquals(ListeningMode.PRIVATE, mode)
        assertTrue(l.privateOn.value)
    }

    @Test
    fun guestNeverChangesTheCoresMode() {
        val l = listening()
        l.refresh()
        guest = true
        mode = ListeningMode.GUEST
        calls = 0
        l.refresh()
        assertFalse(l.setPrivate(true))
        assertFalse(l.setPrivate(false))
        l.setLearningOff(true)
        l.beforePlay()
        l.check()
        assertEquals(0, calls)
        assertEquals(ListeningMode.GUEST, mode)
        assertTrue(l.guestOn.value)
        // Guest ends by itself: the profile's own choice applies at the next look.
        guest = false
        l.check()
        assertEquals(ListeningMode.LEARNING_OFF, mode)
        assertFalse(l.guestOn.value)
    }

    @Test
    fun guestStartedWhilePrivateShowsNoBadgeAndPrivateReturns() {
        val l = listening()
        l.setPrivate(true)
        guest = true
        l.refresh()
        assertFalse(l.privateOn.value)
        guest = false
        l.refresh()
        assertTrue(l.privateOn.value)
        assertEquals(ListeningMode.PRIVATE, mode)
    }

    @Test
    fun privateEndsAfterTwoSilentHoursAndTheBadgeFollows() {
        val l = listening()
        l.setPrivate(true)
        now += TWO_HOURS
        l.check()
        assertTrue(l.privateOn.value)
        now += 1
        l.check()
        assertFalse(l.privateOn.value)
        assertEquals(ListeningMode.NORMAL, mode)
    }

    @Test
    fun playingIsNotSilence() {
        val l = listening()
        l.setPrivate(true)
        repeat(5) {
            now += TWO_HOURS / 2
            l.playing()
            l.check()
        }
        assertTrue(l.privateOn.value)
        // The core is told again before the next song, so its own clock agrees.
        mode = ListeningMode.NORMAL
        l.beforePlay()
        assertEquals(ListeningMode.PRIVATE, mode)
    }

    @Test
    fun aSongStartedAfterTheSilenceIsRecordedAgain() {
        val l = listening()
        l.setPrivate(true)
        now += TWO_HOURS + 1
        l.beforePlay()
        assertEquals(ListeningMode.NORMAL, mode)
        assertFalse(l.privateOn.value)
    }

    @Test
    fun aRestartedProcessRemembersPrivate() {
        listening().setPrivate(true)
        coreOpens("a")
        now += 60_000
        val again = listening()
        again.refresh()
        assertTrue(again.privateOn.value)
        assertEquals(ListeningMode.PRIVATE, mode)
    }

    @Test
    fun aProfileTheAppNeverAppliedIsSetBeforeItsFirstPlay() {
        memory.setLearningOff("b", true)
        val l = listening()
        l.refresh()
        coreOpens("b")
        l.beforePlay()
        assertEquals(ListeningMode.LEARNING_OFF, mode)
    }

    @Test
    fun nothingChangesWithoutAProfileOrWhenTheCoreRefuses() {
        profile = null
        assertFalse(listening().setPrivate(true))
        profile = "a"
        val refusing = Listening(memory, { profile }, { false }, { false }, { now }, TWO_HOURS)
        assertFalse(refusing.setPrivate(true))
        assertFalse(refusing.privateOn.value)
        assertTrue(memory.privately.isEmpty())
    }

    private companion object {
        const val TWO_HOURS = 7_200_000L
    }
}
