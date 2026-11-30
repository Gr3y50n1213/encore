package uk.gcartee.encore.app

import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import uk.gcartee.encore.app.widgets.CardKind
import uk.gcartee.encore.app.widgets.RecapOpenRequest
import uk.gcartee.encore.app.widgets.RecapStates
import uk.gcartee.encore.app.widgets.RecapView
import uk.gcartee.encore.app.widgets.SnapshotRead
import uk.gcartee.encore.app.widgets.SnapshotReader
import uk.gcartee.encore.app.widgets.SnapshotRecap
import uk.gcartee.encore.app.widgets.WidgetTarget

/** The Recap widget's file reading and rules (on a device, where org.json is real). No core. */
@RunWith(AndroidJUnit4::class)
class RecapWidgetStatesTest {
    private val year = SnapshotRecap(2026, true, "Mara Quill", 1206, listOf("#2d1b69"))

    private fun file(privacy: String, recap: String = """{"year":2026,"ready":true,"topArtist":"Mara Quill","minutes":1206,"plays":300,"pack":"tide","colors":["#2d1b69"]}""") =
        SnapshotReader.parse(
            """{"schema":1,"profileId":"p1","privacy":"$privacy","isPlaying":false,"positionMs":0,"positionAtUtcMs":0,
               "pinnedMixes":[],"recentAlbums":[],"reachable":true,"writtenAtUtcMs":1000,"recap":$recap}""",
            "p1",
        )

    @Test
    fun theYearIsReadFromTheCoresFile() {
        assertEquals(year, (file("normal") as SnapshotRead.Ok).snapshot.recap)
        assertNull((file("normal", "null") as SnapshotRead.Ok).snapshot.recap)
        assertEquals(RecapView.Year("p1", year, false, null), RecapStates.view(file("normal"), true, true, 2_000L))
    }

    @Test
    fun aPinOrGuestHidesTheNumbers() {
        assertEquals(RecapView.Card(CardKind.LOCKED, WidgetTarget.APP), RecapStates.view(file("locked"), true, true, 2_000L))
        assertEquals(RecapView.Card(CardKind.OPEN_APP, WidgetTarget.APP), RecapStates.view(file("guest"), true, true, 2_000L))
        assertEquals(RecapView.Card(CardKind.REMOVED, WidgetTarget.PROFILES), RecapStates.view(SnapshotRead.Missing, true, true, 2_000L))
    }

    @Test
    fun wordsOldFilesAndOtherProfiles() {
        val normal = file("normal")
        assertEquals(RecapView.Message(RecapView.Words.OFF, WidgetTarget.APP), RecapStates.view(normal, false, true, 2_000L))
        assertEquals(RecapView.Message(RecapView.Words.OPEN_APP, WidgetTarget.APP), RecapStates.view(file("normal", "null"), true, true, 2_000L))
        val few = file("normal", """{"year":2026,"ready":false,"topArtist":null,"minutes":3,"plays":2,"pack":null,"colors":[]}""")
        assertEquals(RecapView.Message(RecapView.Words.NOT_YET, WidgetTarget.PROFILES), RecapStates.view(few, true, false, 2_000L))
        assertEquals(RecapView.Year("p1", year, true, WidgetTarget.APP), RecapStates.view(normal, true, true, 1_000L + 25L * 3_600_000L))
        assertEquals(RecapView.Year("p1", year, false, WidgetTarget.PROFILES), RecapStates.view(normal, true, false, 2_000L))
    }

    @Test
    fun theOpenRequestRefusesWhatItDidNotWrite() {
        assertEquals(RecapOpenRequest.Parsed(2026, "p1"), RecapOpenRequest.parse(RecapOpenRequest.encode(2026, "p1")))
        assertNull(RecapOpenRequest.parse("recap:x:p1"))
        assertNull(RecapOpenRequest.parse("recap:2026:../p1"))
        assertNull(RecapOpenRequest.parse("album:1:p1"))
    }
}
