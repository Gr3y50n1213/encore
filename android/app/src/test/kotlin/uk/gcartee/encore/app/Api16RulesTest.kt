package uk.gcartee.encore.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import uk.gcartee.encore.app.core.Contact
import uk.gcartee.encore.app.core.Contacted
import uk.gcartee.encore.app.core.canSaveLibraries
import uk.gcartee.encore.app.core.connectionsList
import uk.gcartee.encore.app.core.originOf
import uk.gcartee.encore.app.core.partialSyncLine
import uk.gcartee.encore.app.core.serverTrouble
import uk.gcartee.encore.app.core.toggledLibrary
import uk.gcartee.encore.app.ui.profile.Square
import uk.gcartee.encore.app.ui.profile.middleSquare
import uk.gcartee.encore.app.ui.settings.syncListeningLine
import uk.gcartee.encore.core.ErrorKind

/** The screens' rules for the CORE-API 16 calls: servers, connections, pictures. */
class Api16RulesTest {
    @Test
    fun aServersTroubleIsSaidInWordsWithTheCoresReason() {
        assertEquals("Sign-in expired. Sign in again", serverTrouble(ErrorKind.SESSION_EXPIRED, "401"))
        assertEquals(
            "Can't be reached. It may be asleep, or the address is wrong\nconnection refused",
            serverTrouble(ErrorKind.UNREACHABLE, "connection refused"),
        )
        assertEquals("The server had a problem", serverTrouble(ErrorKind.SERVER, "The server had a problem"))
        assertEquals("Something went wrong", serverTrouble(null, " "))
    }

    @Test
    fun aPartlyFailedSyncNamesTheServers() {
        val names = mapOf(1L to "Den", 2L to "Attic")
        assertNull(partialSyncLine(emptyList(), names))
        assertEquals("Couldn't sync Attic: unreachable", partialSyncLine(listOf(2L to "unreachable"), names))
        assertEquals("Couldn't sync Den and Attic", partialSyncLine(listOf(1L to "x", 2L to "y"), names))
    }

    @Test
    fun libraryFoldersNeedAtLeastOneAndAChange() {
        assertEquals(setOf("a"), toggledLibrary(emptySet(), "a"))
        assertEquals(emptySet<String>(), toggledLibrary(setOf("a"), "a"))
        assertFalse(canSaveLibraries(emptySet(), setOf("a")))
        assertFalse(canSaveLibraries(setOf("a"), setOf("a")))
        assertTrue(canSaveLibraries(setOf("a", "b"), setOf("a")))
    }

    @Test
    fun connectionsAreCountedAndNamed() {
        val list = connectionsList(
            listOf(Triple("jellyfin", "Den", "https://Den.example/jellyfin"), Triple("subsonic", "Attic", "https://attic.example")),
            companionUrl = "http://encore.example:8097",
            tvs = emptyList(),
            nowMs = 0,
            contacts = listOf(Contact("https://den.example", 12), Contact("https://other.example", 1)),
        )
        assertEquals("https://den.example", list[0].title)
        assertEquals("Your media server, Den · 12 requests in the last 7 days", list[0].detail)
        assertEquals("1 request in the last 7 days", list[1].detail)
        // Listed once each: what wasn't contacted says so.
        assertEquals(1, list.count { it.title.contains("den.example", ignoreCase = true) })
        assertTrue(list.any { it.title == "https://attic.example" && it.detail.endsWith("not contacted in the last 7 days") })
        assertTrue(list.any { it.title == "http://encore.example:8097" && it.detail.startsWith("Your companion server") })
    }

    @Test
    fun originsMatchHowTheCoreLogsThem() {
        assertEquals("https://music.example", originOf("https://Music.Example:443/path?q=1"))
        assertEquals("http://music.example:8096", originOf("http://music.example:8096/"))
    }

    @Test
    fun onlyNetworkRequestsAreRecorded() {
        val seen = ArrayList<String>()
        val before = Contacted.recorder
        Contacted.recorder = { seen += it }
        try {
            Contacted.note("file:///cover.jpg")
            Contacted.note("content://app/cover")
            Contacted.note("https://music.example/song")
        } finally {
            Contacted.recorder = before
        }
        assertEquals(listOf("https://music.example/song"), seen)
    }

    @Test
    fun aPictureIsCutToItsMiddle() {
        assertEquals(Square(50, 0, 100), middleSquare(200, 100))
        assertEquals(Square(0, 25, 100), middleSquare(100, 150))
    }

    @Test
    fun theSyncSwitchSaysWhatItDoes() {
        assertTrue(syncListeningLine(false, "https://encore.example").startsWith("Off"))
        assertEquals("On, through https://encore.example", syncListeningLine(true, "https://encore.example"))
        assertTrue(syncListeningLine(true, null).contains("no companion server"))
    }
}
