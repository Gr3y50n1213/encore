package uk.gcartee.encore.app

import android.appwidget.AppWidgetHost
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.pm.PackageManager
import android.os.ParcelFileDescriptor
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createEmptyComposeRule
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.DemoLibrary
import uk.gcartee.encore.app.recap.RecapSnippets
import uk.gcartee.encore.app.recap.RecapStore
import uk.gcartee.encore.app.recap.RecapSwitch
import uk.gcartee.encore.app.recap.SnippetAsk
import uk.gcartee.encore.app.recap.SnippetState
import uk.gcartee.encore.app.recap.SongKey
import uk.gcartee.encore.app.widgets.RecapWidget
import uk.gcartee.encore.app.widgets.RecapWidgetReceiver
import uk.gcartee.encore.app.widgets.SnapshotRead
import uk.gcartee.encore.app.widgets.SnapshotReader
import uk.gcartee.encore.app.widgets.WidgetRefresh
import uk.gcartee.encore.core.SongSort

/**
 * On an emulator, with no server: the demo library is made and read by the core (board 21,
 * item 7), a recap snippet plays one of its songs, the card position and Recap off round
 * trip, and the Recap widget draws. Leaves a "Demo library" profile behind.
 */
@OptIn(ExperimentalTestApi::class)
@RunWith(AndroidJUnit4::class)
class DemoAndRecapTest {
    @get:Rule
    val rule = createEmptyComposeRule()

    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context get() = instrumentation.targetContext

    @Test
    fun theDemoLibraryPlaysAndTheRecapKeepsItsPlace() {
        val host = CoreHost.get(context)
        val signed = runBlocking { DemoLibrary.create(host) }.getOrThrow()
        instrumentation.runOnMainSync { host.signedIn(signed) }
        assertTrue("the profile is the demo", DemoLibrary.isDemo(host))

        val songs = host.core.songs(SongSort.TITLE, 0u, 100u)
        assertEquals(songs.joinToString { it.title }, 12, songs.size)
        val song = songs.first { it.title == "Low Water" }
        assertEquals("The Tin Lanterns", song.artist)
        assertEquals("Paper Harbour", song.albumTitle)
        assertNotNull("synced lyrics", runBlocking { host.core.lyrics(song.id) })

        // A recap snippet streams the file through the core's own song key.
        val key = SongKey.t1(song.artist, song.title, song.durationMs)
        val found = host.core.recapSongs(listOf(key)).single()
        assertEquals(song.id, found.song?.id)
        assertTrue(found.playableNow)
        var snippets: RecapSnippets? = null
        instrumentation.runOnMainSync { snippets = RecapSnippets(host).also { it.show(SnippetAsk(key, 3_000L)) } }
        try {
            waitFor("the snippet plays") { snippets!!.state.value == SnippetState.PLAYING }
        } finally {
            instrumentation.runOnMainSync { snippets!!.close() }
        }

        // The card position is the core's, and the finish stays.
        RecapStore.saveProgress(host, YEAR, 3, false)
        waitFor("card 3 is kept") { runBlocking { RecapStore.progress(host, YEAR) }?.card == 3 }
        RecapStore.saveProgress(host, YEAR, 5, true)
        RecapStore.saveProgress(host, YEAR, 1, false)
        waitFor("the later card wins, still finished") {
            runBlocking { RecapStore.progress(host, YEAR) }?.let { it.card == 1 && it.finished } == true
        }

        // Recap off: nothing is built.
        val profile = host.core.currentProfile()!!
        RecapSwitch.set(host, false).getOrThrow()
        assertEquals(false, host.core.recapEnabled())
        assertEquals("off", runBlocking { RecapStore.load(host, YEAR) }.getOrThrow().noneReason)
        assertTrue(runBlocking { RecapStore.pastYears(host) }.isEmpty())
        RecapSwitch.set(host, true).getOrThrow()

        // Made for you is the core's too.
        assertEquals(false, host.core.setMixSettings(false, 21u).enabled)
        assertEquals(21u, host.core.mixSettings().refreshHour)
        host.core.setMixSettings(true, 6u)

        // The widget's data is the core's: this year, in the profile's snapshot file.
        waitFor("the snapshot file carries the recap") {
            (SnapshotReader.read(SnapshotReader.widgetsDir(context.filesDir), profile) as? SnapshotRead.Ok)?.snapshot?.recap != null
        }

        drawTheWidget()

        ActivityScenario.launch(MainActivity::class.java).use {
            rule.waitUntil(TIMEOUT) { rule.onAllNodes(hasText("Connect a server")).fetchSemanticsNodes().isNotEmpty() }
        }
    }

    private fun drawTheWidget() {
        if (!context.packageManager.hasSystemFeature(PackageManager.FEATURE_APP_WIDGETS)) return
        shell("appwidget grantbind --package ${context.packageName}")
        val host = AppWidgetHost(context, HOST_ID)
        val id = host.allocateAppWidgetId()
        try {
            assertTrue(AppWidgetManager.getInstance(context).bindAppWidgetIdIfAllowed(id, ComponentName(context, RecapWidgetReceiver::class.java)))
            runBlocking { WidgetRefresh.draw(context, RecapWidget(), id) }
        } finally {
            host.deleteAppWidgetId(id)
        }
    }

    private fun shell(command: String) {
        val pfd = instrumentation.uiAutomation.executeShellCommand(command)
        ParcelFileDescriptor.AutoCloseInputStream(pfd).use { it.readBytes() }
    }

    private fun waitFor(what: String, done: () -> Boolean) {
        val end = System.currentTimeMillis() + TIMEOUT
        while (System.currentTimeMillis() < end) {
            if (done()) return
            Thread.sleep(100)
        }
        throw AssertionError("Not reached: $what")
    }

    private companion object {
        const val YEAR = 2026
        const val TIMEOUT = 30_000L
        const val HOST_ID = 0x5159
    }
}
