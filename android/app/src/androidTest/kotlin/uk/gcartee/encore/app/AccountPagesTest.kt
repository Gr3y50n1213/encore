package uk.gcartee.encore.app

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createEmptyComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.core.EncoreException

/**
 * Manage profiles, the PIN, Guest and the launch picker, with the real core and a profile of
 * music on the device, so no server is needed. It runs on a fresh install and removes its
 * profile afterwards; with a profile already here it does nothing.
 */
@OptIn(ExperimentalTestApi::class)
@RunWith(AndroidJUnit4::class)
class AccountPagesTest {
    @get:Rule
    val rule = createEmptyComposeRule()

    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val host = CoreHost.get(instrumentation.targetContext)

    @Test
    fun privateGuestPinAndTheNewPages() {
        assumeTrue("needs a fresh install", host.core.profiles().isEmpty())
        val signed = host.core.createDeviceProfile("Robin")
        val id = signed.profileId
        try {
            onMain {
                host.signedIn(signed)
                // Learning off and Private listening don't undo each other.
                host.setLearningOff(true)
                assertTrue(host.listening.setPrivate(true))
                assertTrue(host.listening.setPrivate(false))
                assertTrue(host.learningOff())
                host.setLearningOff(false)

                // Guest: Private listening can't be touched.
                host.profileSwitched(host.core.startGuest())
                assertTrue(host.listening.guestOn.value)
                assertFalse(host.listening.setPrivate(true))
                assertFalse(host.listening.setPrivate(false))
                host.profileSwitched(host.core.endGuest())
                assertFalse(host.listening.guestOn.value)
            }

            ActivityScenario.launch(MainActivity::class.java).use {
                // The profile sheet leads to Manage profiles, and a row to its menu.
                waitFor(hasContentDescription("Profiles and settings"))
                rule.onNodeWithContentDescription("Profiles and settings").performClick()
                waitFor(hasText("Manage profiles"))
                rule.onNodeWithText("Manage profiles").performScrollTo().performClick()
                waitFor(hasText("Choose a profile", substring = true))
                // The row, not the profile's name on a tablet's rail.
                rule.onNode(hasText("Robin") and hasText("Active")).performClick()
                waitFor(hasText("Lock with PIN"))
                rule.onNodeWithText("Rename").assertExists()
                rule.onNodeWithText("Sign out").assertExists()
                rule.onNodeWithText("Remove from this device").assertExists()
                rule.onNodeWithText("Lock with PIN").performSemanticsAction(SemanticsActions.OnClick)
                waitFor(hasText("Save PIN"))
            }

            // The core keeps the PIN and refuses a wrong one.
            onMain {
                host.core.setProfilePin(id, PIN)
                assertTrue(host.core.profiles().first { it.profileId == id }.locked)
                assertThrows(EncoreException.NotAllowed::class.java) { host.core.unlockProfile(id, "0000") }
                // As at the next launch: closed, and locked.
                host.core.closeProfile()
                host.profileClosed()
                assertFalse(host.openLastProfile())
            }

            // The app asks who is listening, and for this profile's PIN.
            ActivityScenario.launch(MainActivity::class.java).use {
                waitFor(hasText("Who's listening?"))
                waitFor(hasText("Enter Robin's PIN"))
                rule.onNodeWithText("Unlock").assertExists()
            }

            onMain {
                host.core.unlockProfile(id, PIN)
                host.open(host.core.profiles().first { it.profileId == id })
                host.core.removeProfilePin(id)
                assertEquals(false, host.core.profiles().first { it.profileId == id }.locked)
            }
        } finally {
            onMain {
                host.core.removeProfileFromDevice(id)
                host.profileClosed()
            }
        }
    }

    private fun onMain(block: () -> Unit) {
        var thrown: Throwable? = null
        instrumentation.runOnMainSync { runCatching(block).onFailure { thrown = it } }
        thrown?.let { throw it }
    }

    private fun waitFor(matcher: androidx.compose.ui.test.SemanticsMatcher) = rule.waitUntilAtLeastOneExists(matcher, TIMEOUT)

    private companion object {
        const val PIN = "2468"
        const val TIMEOUT = 15_000L
    }
}
