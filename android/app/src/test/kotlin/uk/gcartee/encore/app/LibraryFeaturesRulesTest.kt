package uk.gcartee.encore.app

import org.junit.Assert.assertEquals
import org.junit.Test
import uk.gcartee.encore.app.ui.components.imageFileName
import uk.gcartee.encore.app.ui.components.shareAlbumText
import uk.gcartee.encore.app.ui.components.shareListText
import uk.gcartee.encore.app.ui.components.shareSongText
import uk.gcartee.encore.app.ui.library.appearsOnIds
import uk.gcartee.encore.app.ui.library.dragStep
import uk.gcartee.encore.app.ui.library.fastScrollFraction
import uk.gcartee.encore.app.ui.library.fastScrollIndex
import uk.gcartee.encore.app.ui.library.fastScrollLetter
import uk.gcartee.encore.app.ui.library.mixSignals
import uk.gcartee.encore.app.ui.library.moved
import uk.gcartee.encore.app.ui.nav.Route
import uk.gcartee.encore.app.ui.settings.artistsPerTwenty
import uk.gcartee.encore.app.ui.settings.perThousand
import uk.gcartee.encore.app.ui.settings.shelfName
import uk.gcartee.encore.core.ReasonKind

/** The plain rules behind the library and discovery pages. */
class LibraryFeaturesRulesTest {
    @Test
    fun sharedWordsNameTheMusicOnly() {
        assertEquals("Paper Boats by The Lanterns\nFrom the album Harbour", shareSongText("Paper Boats", "The Lanterns", "Harbour"))
        assertEquals("Paper Boats", shareSongText("Paper Boats", "", null))
        assertEquals("Harbour by The Lanterns (2020)", shareAlbumText("Harbour", "The Lanterns", 2020))
        assertEquals("Quiet hours\nOne by A\nTwo\nand 1 more", shareListText("Quiet hours", listOf("One" to "A", "Two" to "", "Three" to "C"), limit = 2))
    }

    @Test
    fun imageNamesAreSafeFileNames() {
        assertEquals("AC DC Live.jpg", imageFileName("AC/DC: Live"))
        assertEquals("cover.jpg", imageFileName(" / "))
    }

    @Test
    fun movingARowMatchesTheCore() {
        assertEquals(listOf("b", "c", "a"), listOf("a", "b", "c").moved(0, 2))
        assertEquals(listOf("c", "a", "b"), listOf("a", "b", "c").moved(2, 0))
        assertEquals(listOf("a", "b", "c"), listOf("a", "b", "c").moved(7, 0))
        assertEquals(listOf("b", "c", "a"), listOf("a", "b", "c").moved(0, 9))
    }

    @Test
    fun aHeldRowSwapsPastHalfANeighbourAndStopsAtTheEnds() {
        assertEquals(1 to 40f, dragStep(1, 40f, 100f, 4))
        assertEquals(2 to -40f, dragStep(1, 60f, 100f, 4))
        assertEquals(4 to 400f, dragStep(3, 500f, 100f, 4))
        assertEquals(0 to -200f, dragStep(1, -300f, 100f, 4))
    }

    @Test
    fun fastScrollMapsTheHandleToItems() {
        assertEquals(0f, fastScrollFraction(0, 100, 10), 0f)
        assertEquals(1f, fastScrollFraction(95, 100, 10), 0f)
        assertEquals(0f, fastScrollFraction(0, 5, 10), 0f)
        assertEquals(45, fastScrollIndex(0.5f, 100, 10))
        assertEquals(90, fastScrollIndex(2f, 100, 10))
        assertEquals("A", fastScrollLetter(" apple"))
        assertEquals("#", fastScrollLetter("1999"))
        assertEquals("#", fastScrollLetter(""))
    }

    @Test
    fun appearsOnLeavesOutTheArtistsOwnAlbums() {
        assertEquals(listOf(3L, 5L), appearsOnIds(listOf(1L, 3L, null, 3L, 2L, 5L), setOf(1L, 2L)))
    }

    @Test
    fun whyTheseSongsCountsTheReasonsMostFirst() {
        assertEquals(
            listOf("2 songs you liked", "1 song you play at this time of day", "3 songs are new to you"),
            mixSignals(listOf(ReasonKind.YOU_LIKED_IT, null, ReasonKind.TIME_OF_DAY, ReasonKind.YOU_LIKED_IT), 3),
        )
    }

    @Test
    fun suggestionNumbersReadAsPercentages() {
        assertEquals("12.3%", perThousand(123))
        assertEquals("0.0%", perThousand(0))
        assertEquals("8.4", artistsPerTwenty(84))
        assertEquals("Needs 20 plays", artistsPerTwenty(0))
        assertEquals("Smart shuffle", shelfName("smartShuffle"))
        assertEquals("Mixes", shelfName("mix"))
    }

    @Test
    fun theNewPagesSurviveRotation() {
        for (route in listOf(Route.Liked, Route.Genre("Drum: and = bass"))) {
            assertEquals(route, Route.decode(route.encode()))
        }
    }
}
