package uk.gcartee.encore.app

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import uk.gcartee.encore.app.widgets.CardKind
import uk.gcartee.encore.app.widgets.HeadlineState
import uk.gcartee.encore.app.widgets.RecapHeadline
import uk.gcartee.encore.app.widgets.RecapHeadlineFiles
import uk.gcartee.encore.app.widgets.RecapOpenRequest
import uk.gcartee.encore.app.widgets.RecapStates
import uk.gcartee.encore.app.widgets.RecapView
import uk.gcartee.encore.app.widgets.SnapshotRead
import uk.gcartee.encore.app.widgets.SnapshotReader
import uk.gcartee.encore.app.widgets.WidgetTarget

/** The Recap widget's files and rules (on a device, where org.json is real). No core. */
@RunWith(AndroidJUnit4::class)
class RecapWidgetStatesTest {
    private val headline = RecapHeadline("p1", 2026, HeadlineState.READY, 1206, "Mara Quill", -16_000_000, true, 1_000L)

    private fun file(privacy: String) = SnapshotReader.parse(
        """{"schema":1,"profileId":"p1","privacy":"$privacy","isPlaying":false,"positionMs":0,"positionAtUtcMs":0,
           "pinnedMixes":[],"recentAlbums":[],"reachable":true,"writtenAtUtcMs":1000,"recap":null}""",
        "p1",
    )

    @Test
    fun aHeadlineIsReadBackOnlyForItsOwnProfile() {
        val dir = File(InstrumentationRegistry.getInstrumentation().targetContext.cacheDir, "recap-widget-test")
        dir.deleteRecursively()
        RecapHeadlineFiles.write(dir, headline)
        assertEquals(headline, RecapHeadlineFiles.read(dir, "p1"))
        assertNull(RecapHeadlineFiles.read(dir, "p2"))
        assertNull(RecapHeadlineFiles.read(dir, "../p1"))
        RecapHeadlineFiles.keepOnly(dir, setOf("p2"))
        assertNull(RecapHeadlineFiles.read(dir, "p1"))
        assertNull(RecapHeadlineFiles.decode("not json"))
        dir.deleteRecursively()
    }

    @Test
    fun aPinOrGuestHidesTheNumbers() {
        val normal = file("normal")
        assertEquals(RecapView.Year(headline, false, null), RecapStates.view(normal, headline, true, 2_000L))
        assertEquals(RecapView.Card(CardKind.LOCKED, WidgetTarget.APP), RecapStates.view(file("locked"), headline, true, 2_000L))
        assertEquals(RecapView.Card(CardKind.OPEN_APP, WidgetTarget.APP), RecapStates.view(file("guest"), headline, true, 2_000L))
        assertEquals(RecapView.Card(CardKind.REMOVED, WidgetTarget.PROFILES), RecapStates.view(SnapshotRead.Missing, headline, true, 2_000L))
    }

    @Test
    fun wordsOldFilesAndOtherProfiles() {
        val normal = file("normal")
        assertEquals(RecapView.Message(RecapView.Words.OPEN_APP, WidgetTarget.APP), RecapStates.view(normal, null, true, 2_000L))
        assertEquals(
            RecapView.Message(RecapView.Words.OFF, WidgetTarget.APP),
            RecapStates.view(normal, headline.copy(state = HeadlineState.OFF), true, 2_000L),
        )
        assertEquals(
            RecapView.Message(RecapView.Words.NOT_YET, WidgetTarget.PROFILES),
            RecapStates.view(normal, headline.copy(state = HeadlineState.NOT_YET), false, 2_000L),
        )
        val old = RecapStates.view(normal, headline, true, 1_000L + 25L * 3_600_000L)
        assertEquals(RecapView.Year(headline, true, WidgetTarget.APP), old)
        assertEquals(RecapView.Year(headline, false, WidgetTarget.PROFILES), RecapStates.view(normal, headline, false, 2_000L))
    }

    @Test
    fun theOpenRequestRefusesWhatItDidNotWrite() {
        assertEquals(RecapOpenRequest.Parsed(2026, "p1"), RecapOpenRequest.parse(RecapOpenRequest.encode(2026, "p1")))
        assertNull(RecapOpenRequest.parse("recap:x:p1"))
        assertNull(RecapOpenRequest.parse("recap:2026:../p1"))
        assertNull(RecapOpenRequest.parse("album:1:p1"))
    }
}
