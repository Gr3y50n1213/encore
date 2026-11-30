package uk.gcartee.encore.app

import java.nio.ByteBuffer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import uk.gcartee.encore.app.core.DemoLibrary
import uk.gcartee.encore.app.recap.BeatData
import uk.gcartee.encore.app.recap.Recap
import uk.gcartee.encore.app.recap.ShareShape
import uk.gcartee.encore.app.recap.SnippetAsk
import uk.gcartee.encore.app.recap.SnippetRules
import uk.gcartee.encore.app.recap.parseRecap
import uk.gcartee.encore.app.ui.onboarding.LibraryChoice
import uk.gcartee.encore.app.widgets.RecapSizing

/** Song snippets, the square picture, the Recap widget's sizes and the demo library's files. */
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
    fun theWidgetFitsFromTwoByOne() {
        assertEquals(48, RecapSizing.of(110, 48).h)
        assertTrue(RecapSizing.of(200, 130).artist)
        assertEquals(48, RecapSizing.of(60, 30).h)
    }

    @Test
    fun setupAsksAboutLibrariesOnlyWhenThereIsAChoice() {
        assertTrue(!LibraryChoice.worthAsking(0))
        assertTrue(!LibraryChoice.worthAsking(1))
        assertTrue(LibraryChoice.worthAsking(2))
        assertEquals("1 song", LibraryChoice.songs(1))
        assertNull(LibraryChoice.songs(null))
    }

    @Test
    fun theDemoLibraryIsInventedAndWellFormed() {
        assertEquals(12, DemoLibrary.albums.sumOf { it.tracks.size })
        assertTrue(DemoLibrary.lyrics(0).startsWith("[00:04.00]"))
        val samples = DemoLibrary.tune(3, seconds = 2)
        val flac = DemoLibrary.flac(samples, "Low Water", DemoLibrary.albums[0], 1)
        assertEquals("fLaC", String(flac, 0, 4, Charsets.US_ASCII))
        // STREAMINFO's last 36 bits of its second long are the length in samples.
        assertEquals(samples.size.toLong(), ByteBuffer.wrap(flac).getLong(18) and 0xFFFFFFFFFL)
        assertTrue(String(flac, Charsets.ISO_8859_1).contains("ALBUM=Paper Harbour"))
        // The published check values of CRC-8 (SMBus) and CRC-16 (UMTS) for "123456789".
        val check = "123456789".toByteArray()
        assertEquals(0xF4, DemoLibrary.crc(check, 0x07, 8))
        assertEquals(0xFEE8, DemoLibrary.crc(check, 0x8005, 16))
        assertTrue(samples.any { it.toInt() != 0 })
    }
}
