package uk.gcartee.encore.app

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.time.LocalDate
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import uk.gcartee.encore.app.core.DemoLibrary
import uk.gcartee.encore.app.recap.BeatData
import uk.gcartee.encore.app.recap.Recap
import uk.gcartee.encore.app.recap.RecapHeadlines
import uk.gcartee.encore.app.recap.ShareShape
import uk.gcartee.encore.app.recap.SnippetAsk
import uk.gcartee.encore.app.recap.SnippetRules
import uk.gcartee.encore.app.recap.parseRecap
import uk.gcartee.encore.app.widgets.HeadlineState
import uk.gcartee.encore.app.widgets.RecapSizing

/** Song snippets, the square picture, the Recap widget's headline and the demo library's files. */
class RecapExtrasTest {
    private fun golden(name: String): Recap =
        parseRecap(requireNotNull(javaClass.getResource("/recap/$name.expected.json")).readText())

    @Test
    fun songCardsAskForTheirSongAndOtherCardsForNone() {
        val heavy = golden("heavy")
        val top = heavy.beats.first { it.data is BeatData.TopSong }.data as BeatData.TopSong
        assertEquals(SnippetAsk(top.top.first().key, top.snippetStartMs), SnippetRules.ask(top))
        val sung = heavy.beats.first { it.data is BeatData.MostSungLine }.data as BeatData.MostSungLine
        assertEquals(SnippetAsk(sung.song.key, sung.lineStartMs), SnippetRules.ask(sung))
        assertNull(SnippetRules.ask(heavy.beats.first { it.data is BeatData.Minutes }.data))
        assertNull(SnippetRules.ask(heavy.beats.first { it.data is BeatData.TopArtist }.data))
    }

    @Test
    fun theDocumentsStartWinsAndTheFallbackCoversTheRest() {
        assertEquals(42_000L, SnippetRules.startMs(SnippetAsk("k", 42_000L), 60_000L, 200_000L))
        assertEquals(60_000L, SnippetRules.startMs(SnippetAsk("k", null), 60_000L, 200_000L))
        // A start past the end of this copy of the song.
        assertEquals(60_000L, SnippetRules.startMs(SnippetAsk("k", 250_000L), 60_000L, 200_000L))
        assertEquals(0L, SnippetRules.startMs(SnippetAsk("k", null), -5L, 200_000L))
    }

    @Test
    fun aSnippetFadesInAndOut() {
        assertEquals(0f, SnippetRules.volume(0, 12_000, 400), 0.001f)
        assertEquals(0.5f, SnippetRules.volume(200, 12_000, 400), 0.001f)
        assertEquals(1f, SnippetRules.volume(6_000, 12_000, 400), 0.001f)
        assertEquals(0.5f, SnippetRules.volume(11_800, 12_000, 400), 0.001f)
        assertEquals(0f, SnippetRules.volume(12_400, 12_000, 400), 0.001f)
    }

    @Test
    fun aCardExportsTallAndSquare() {
        assertEquals(1080 to 1920, ShareShape.TALL.widthPx to ShareShape.TALL.heightPx)
        assertEquals(1080, ShareShape.TALL.cardWidthPx)
        assertEquals(ShareShape.SQUARE.widthPx, ShareShape.SQUARE.heightPx)
        assertEquals(607, ShareShape.SQUARE.cardWidthPx)
    }

    @Test
    fun theWidgetsHeadlineSaysWhatTheDocumentSays() {
        val heavy = golden("heavy")
        val h = RecapHeadlines.of("p", heavy, 5L)
        assertEquals(HeadlineState.READY, h.state)
        assertEquals(heavy.totals.minutes, h.minutes)
        assertNotNull(h.topArtist)
        assertNotNull(h.colour)
        assertEquals(HeadlineState.NOT_YET, RecapHeadlines.of("p", golden("very-new"), 5L).state)
        assertEquals(HeadlineState.OFF, RecapHeadlines.of("p", Recap.off(2026), 5L).state)
    }

    @Test
    fun aHeadlineIsBuiltAgainOnlyWhenItMustBe() {
        val now = 100_000_000L
        val h = RecapHeadlines.of("p", golden("heavy"), now)
        assertTrue(RecapHeadlines.due(null, 2026, false, now))
        assertTrue(!RecapHeadlines.due(h, 2026, false, now + 60_000))
        assertTrue(RecapHeadlines.due(h, 2027, false, now))
        assertTrue(RecapHeadlines.due(h, 2026, true, now))
        assertTrue(RecapHeadlines.due(h, 2026, false, now + 16 * 60_000))
        assertEquals(2026, RecapHeadlines.year(LocalDate.of(2027, 1, 3)))
        assertEquals(2027, RecapHeadlines.year(LocalDate.of(2027, 3, 3)))
    }

    @Test
    fun theWidgetFitsFromTwoByOne() {
        assertEquals(48, RecapSizing.of(110, 48).h)
        assertTrue(RecapSizing.of(200, 130).artist)
        assertEquals(48, RecapSizing.of(60, 30).h)
    }

    @Test
    fun theDemoLibraryIsInventedAndWellFormed() {
        assertEquals(12, DemoLibrary.albums.sumOf { it.tracks.size })
        assertTrue(DemoLibrary.lyrics(0).startsWith("[00:04.00]"))
        val samples = DemoLibrary.tune(3, seconds = 2)
        val wav = DemoLibrary.wav(samples, "Low Water", DemoLibrary.albums[0], 1)
        val b = ByteBuffer.wrap(wav).order(ByteOrder.LITTLE_ENDIAN)
        assertEquals("RIFF", String(wav, 0, 4, Charsets.US_ASCII))
        assertEquals(wav.size - 8, b.getInt(4))
        assertTrue(String(wav, Charsets.ISO_8859_1).contains("INAM"))
        assertTrue(samples.any { it.toInt() != 0 })
    }
}
