package uk.gcartee.encore.app

import android.graphics.Bitmap
import android.net.Uri
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import uk.gcartee.encore.app.core.Contacted
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.findCompanions
import uk.gcartee.encore.app.ui.components.ArtworkCache
import uk.gcartee.encore.app.ui.settings.setPicture

/**
 * The CORE-API 16 calls the app wraps in work of its own, with the real core and a profile
 * of music on the device: a chosen picture, the connections list, the companion search
 * under its multicast lock. It runs on a fresh install and removes its profile.
 */
@RunWith(AndroidJUnit4::class)
class Api16CallsTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private val host = CoreHost.get(context)

    @Test
    fun pictureConnectionsAndCompanionSearch() {
        assumeTrue("needs a fresh install", host.core.profiles().isEmpty())
        val signed = host.core.createDeviceProfile("Robin")
        val id = signed.profileId
        val source = File(context.cacheDir, "picture-source.png")
        try {
            instrumentation.runOnMainSync { host.signedIn(signed) }

            // A wide picture is cut square, kept by the core and read back from its file.
            source.outputStream().use { Bitmap.createBitmap(1200, 800, Bitmap.Config.ARGB_8888).compress(Bitmap.CompressFormat.PNG, 100, it) }
            setPicture(host, context, id, Uri.fromFile(source))
            val url = host.core.profiles().first { it.profileId == id }.avatarUrl
            assertNotNull(url)
            assertTrue(url!!.startsWith("file:"))
            val shown = runBlocking { ArtworkCache.loadUrl(url, 96) }
            assertNotNull(shown)
            assertEquals(shown!!.width, shown.height)
            host.core.setProfileAvatar(id, null)
            assertNull(host.core.profiles().first { it.profileId == id }.avatarUrl)

            // The app's own requests are listed, by origin only.
            Contacted.note("https://music.example/songs/1?token=not-kept")
            assertTrue(host.core.connections().any { it.address == "https://music.example" })

            // The switch is kept by the core.
            host.core.setSyncListening(false)
            assertFalse(host.core.syncListening())
            host.core.setSyncListening(true)

            // The search runs with its lock; an emulator's network has no companion on it.
            runBlocking {
                findCompanions(host)
                assertFalse(host.core.householdLearning().available)
            }
            assertTrue(host.core.timeCapsules(false).isEmpty())
            assertTrue(host.core.removedFromLibrary().isEmpty())
        } finally {
            source.delete()
            instrumentation.runOnMainSync {
                host.core.removeProfileFromDevice(id)
                host.profileClosed()
            }
        }
    }
}
