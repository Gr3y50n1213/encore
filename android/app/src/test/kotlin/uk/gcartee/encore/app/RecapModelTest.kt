package uk.gcartee.encore.app

import java.io.File
import java.time.ZoneOffset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import uk.gcartee.encore.app.recap.AlbumEntry
import uk.gcartee.encore.app.recap.BeatData
import uk.gcartee.encore.app.recap.Recap
import uk.gcartee.encore.app.recap.RecapFormat
import uk.gcartee.encore.app.recap.RecapKind
import uk.gcartee.encore.app.recap.RecapPage
import uk.gcartee.encore.app.recap.RecapPages
import uk.gcartee.encore.app.recap.RecapPeriod
import uk.gcartee.encore.app.recap.RecapWords
import uk.gcartee.encore.app.recap.SharePictureKind
import uk.gcartee.encore.app.recap.parseRecap

/**
 * Phase 11: the core's golden recap documents (core/encore-recap/tests/golden, copied to
 * test resources) read into the app's types, every beat known, and a newer document's
 * unknown fields and beat types ignored.
 */
class RecapModelTest {
    private fun golden(name: String): String =
        requireNotNull(javaClass.getResource("/recap/$name.expected.json")) { "no golden $name" }.readText()

    private fun read(name: String): Recap = parseRecap(golden(name))

    @Test
    fun theFullStoryReadsWhole() {
        val r = read("heavy")
        assertEquals(1, r.schema)
        assertEquals(2026, r.year)
        assertEquals(RecapKind.FULL, r.kind)
        assertEquals("editorial", r.pack?.id)
        assertFalse(r.soFar)
        assertEquals(6, r.palette?.colours?.size)
        assertEquals(listOf("intro", "minutes", "topSong", "topArtist", "topAlbum", "yourSound", "moodArc", "longestStreak", "biggestDiscovery", "mostSungLine", "personality", "closer"), r.beats.map { it.id })
        assertTrue("every beat known", r.beats.none { it.data is BeatData.Unknown })
        assertEquals(r.beats.size, r.story.size)
        val minutes = r.beats[1].data as BeatData.Minutes
        assertEquals(4466L, minutes.minutes)
        assertEquals(12, minutes.months.size)
        assertEquals(54L, minutes.changePercent)
        val top = r.beats[2].data as BeatData.TopSong
        assertEquals(5, top.top.size)
        assertEquals(82L, top.top.first().plays)
        val sound = r.beats[5].data as BeatData.YourSound
        assertEquals(12, sound.months.size)
        assertEquals("electronic", sound.drift?.genre)
        val closer = r.beats.last().data as BeatData.Closer
        assertEquals(100L, closer.count)
        assertEquals(100, closer.songKeys.size)
        assertNotNull(r.detail)
        assertEquals(50, r.detail?.topSongs?.size)
        assertTrue(r.beats.all { it.math.rule.isNotBlank() })
    }

    @Test
    fun theShortAndTheEmptyStories() {
        val light = read("light")
        assertEquals(RecapKind.SHORT, light.kind)
        assertEquals(listOf("minutes", "topSong", "topArtist"), light.story.map { it.id })
        assertNull(light.detail)
        val none = read("very-new")
        assertEquals(RecapKind.NONE, none.kind)
        assertEquals("notEnoughPlays", none.noneReason)
        assertTrue(none.story.isEmpty())
        assertNull(none.pack)
    }

    @Test
    fun sinceAndSoFar() {
        val cleared = read("cleared")
        assertEquals("2026-08-03", cleared.since?.day)
        assertEquals("cleared", cleared.since?.reason)
        assertEquals("Aug 3", RecapFormat.day(cleared.since!!.day))
        val soFar = read("so-far")
        assertTrue(soFar.soFar)
        assertFalse(soFar.locked)
        // Counted through a December day, never past the year's end.
        assertTrue(RecapFormat.countedThrough(soFar, ZoneOffset.UTC).startsWith("Dec "))
        assertEquals("Dec 31", RecapFormat.countedThrough(read("heavy"), ZoneOffset.UTC))
    }

    private fun names(pages: List<RecapPage>) = pages.map { it::class.simpleName }

    @Test
    fun theScreensComeInTheirOwnOrder() {
        val pages = RecapPages.of(read("heavy"))
        assertEquals(listOf("Welcome", "Artist", "Songs", "Album", "Minutes", "Share", "Playlist"), names(pages))
        val songs = pages[2] as RecapPage.Songs
        assertEquals(5, songs.top.size)
        val share = pages[5] as RecapPage.Share
        assertEquals(listOf(SharePictureKind.ARTIST, SharePictureKind.SONGS, SharePictureKind.ALBUM, SharePictureKind.MINUTES), share.pictures)
        // The bar has the four timed screens and Share; the story is finished from Share.
        assertEquals(listOf(1, 2, 3, 4, 5), RecapPages.segments(pages))
        assertEquals(5, RecapPages.finishedFrom(pages))
        assertTrue(pages.filter { it.seconds != null }.size == 4)
    }

    @Test
    fun aShortRecapShowsWhatItHas() {
        val pages = RecapPages.of(read("light"))
        assertEquals(listOf("Welcome", "Artist", "Songs", "Minutes", "Share"), names(pages))
        assertTrue(RecapPages.of(read("very-new")).isEmpty())
        assertTrue(RecapPages.of(Recap.off(2026)).isEmpty())
        for (name in listOf("cleared", "so-far")) assertEquals(name, RecapPage.Welcome, RecapPages.of(read(name)).first())
    }

    @Test
    fun theScreensSayLittleAndSayItRight() {
        val r = read("heavy")
        val pages = RecapPages.of(r)
        assertEquals("’26", RecapWords.mark(r))
        assertEquals("Your year in music", RecapWords.welcomeTitle(r))
        assertEquals("Play my year", RecapWords.welcomeButton(r))
        assertNull(RecapWords.welcomeNote(r, "Dec 31"))
        val artist = pages[1] as RecapPage.Artist
        assertEquals(listOf("13 hours", "248 plays"), RecapWords.artistChips(artist.artist))
        val songs = pages[2] as RecapPage.Songs
        assertEquals("Your songs", RecapWords.songsTitle(songs))
        assertEquals("\u2068Klonugu Rumaepir\u2069 · 82 plays", RecapWords.songLine(songs.top.first()))
        val minutes = pages[4] as RecapPage.Minutes
        assertTrue(RecapWords.minutesLine(minutes).orEmpty().startsWith("3 whole days"))
        val playlist = pages[6] as RecapPage.Playlist
        assertEquals("Your Top Songs 2026", RecapWords.playlistTitle(r, playlist.closer))
        assertTrue(RecapWords.playlistLine(playlist.closer).startsWith("100 songs"))
        assertEquals("Your ’26 playlist", RecapWords.playlistButton(r))
    }

    @Test
    fun soFarAndSinceAreSaidOnTheWelcome() {
        assertEquals("So far, to Dec 5", RecapWords.welcomeNote(read("so-far"), "Dec 5"))
        assertEquals("Since Aug 3", RecapWords.welcomeNote(read("cleared"), "Dec 31"))
    }

    @Test
    fun albumsAndTimeAreSaidPlainly() {
        val entry = AlbumEntry(1, "k", "Paper Harbour", "The Tin Lanterns", 140, 9 * 3_600_000L)
        val through = RecapPage.Album(entry, 14, 7)
        assertEquals("14×" to null, RecapWords.albumBadge(through))
        assertEquals("\u2068The Tin Lanterns\u2069 · front to back, 14 times", RecapWords.albumLine(through))
        assertEquals("front to back, once", RecapWords.albumLine(through.copy(playThroughs = 1)).substringAfter("· "))
        val none = through.copy(playThroughs = null)
        assertEquals("140" to "plays", RecapWords.albumBadge(none))
        assertEquals("\u2068The Tin Lanterns\u2069 · 9 hours", RecapWords.albumLine(none))
        assertEquals("41 minutes", RecapWords.listened(41 * 60_000L))
        assertEquals("1 hour", RecapWords.listened(60 * 60_000L))
        fun minutes(m: Long, hour: Int? = null, part: String? = null) = RecapPage.Minutes(m, m / 1440, 0, hour, part, 7)
        assertEquals("15 whole days, mostly around 10 pm", RecapWords.minutesLine(minutes(21_600, hour = 22)))
        assertEquals("1 whole day, mostly late at night", RecapWords.minutesLine(minutes(1_500, part = "lateNight")))
        assertEquals("2 hours", RecapWords.minutesLine(minutes(125)))
        assertEquals("Mostly in the evening", RecapWords.minutesLine(minutes(30, part = "evening")))
        assertNull(RecapWords.minutesLine(minutes(30)))
        assertEquals("1 song · 3 min", RecapWords.playlistLine(BeatData.Closer("", listOf("a"), 1, 200_000, 1)))
        // A length only some songs have is not the playlist's.
        assertEquals("2 songs", RecapWords.playlistLine(BeatData.Closer("", listOf("a", "b"), 2, 200_000, 1)))
    }

    @Test
    fun theScreensOfEveryGoldenAreWhole() {
        val dir = File("../../core/encore-recap/tests/golden")
        if (!dir.isDirectory) return
        for (f in dir.listFiles { f -> f.name.endsWith(".expected.json") }.orEmpty()) {
            val r = parseRecap(f.readText())
            val pages = RecapPages.of(r)
            assertEquals(f.name, r.kind == RecapKind.NONE, pages.isEmpty())
            if (pages.isNotEmpty()) assertEquals(f.name, RecapPage.Welcome, pages.first())
        }
    }

    @Test
    fun theHouseholdCardAndAMonthRead() {
        val r = parseRecap(
            """{"schema":1,"year":2026,"month":11,"kind":"short","beats":[{"id":"householdDeepCut","role":"surprise","fixed":false,
               "seconds":6,"layout":0,"layoutCount":3,"shapeSeed":1,"template":"t","text":"A deep cut at home.",
               "math":{"counts":[],"rule":""},"data":{"type":"householdDeepCut","others":3,"listeners":0,
               "song":{"rank":2,"key":"k","title":"Low Water","artist":"The Tin Lanterns","plays":14,"listenedMs":1000}}}]}""",
        )
        assertEquals(11, r.month)
        assertEquals("November", r.label)
        assertEquals("month", r.span)
        val cut = r.story.single().data as BeatData.HouseholdDeepCut
        assertEquals(3L, cut.others)
        assertEquals(0L, cut.listeners)
        // A card with no screen is read and left out.
        assertTrue(RecapPages.of(r).isEmpty())
        assertEquals("Nov", RecapWords.mark(r))
        assertEquals("Your November in music", RecapWords.welcomeTitle(r))
        assertEquals("Play my month", RecapWords.welcomeButton(r))
        assertEquals("Share your November", RecapWords.shareTitle(r))
        assertEquals(202611, RecapPeriod.month(2026, 11))
        assertEquals(2026, RecapPeriod.yearOf(202611))
        assertEquals(11, RecapPeriod.monthOf(202611))
        assertEquals(null, RecapPeriod.monthOf(2026))
        assertEquals("2026", RecapPeriod.label(2026))
        assertEquals(listOf(202701, 202612), RecapPeriod.recentMonths(java.time.LocalDate.of(2027, 1, 31)))
    }

    @Test
    fun aNewerCoreDoesNotBreakTheApp() {
        val json = """
            {"schema":2,"engine":3,"year":2031,"kind":"epic","soFar":true,"locked":false,
             "countedThroughUtcMs":1,"futureField":{"a":[1,2.5e3,null,true]},
             "pack":{"id":"contour","version":1},"seed":"00","palette":null,"yearLine":"A \"quoted\" line é",
             "totals":{"plays":10,"listenedMs":0,"minutes":0,"songs":1,"artists":1,"albums":1,"activeDays":1},
             "beats":[
               {"id":"householdDeepCut","role":"surprise","fixed":false,"seconds":7,"layout":0,"layoutCount":3,"shapeSeed":1,"template":"x#0","text":"New.","data":{"type":"householdDeepCut","x":1},"math":{"counts":[],"rule":""}},
               {"id":"longestStreak","role":"surprise","fixed":false,"seconds":7,"layout":1,"layoutCount":3,"shapeSeed":2,"template":"s#0","text":"8 days.","newBeatField":1,"data":{"type":"longestStreak","days":8,"firstDay":"2031-01-01","lastDay":"2031-01-08","extra":[]},"math":{"counts":[{"label":"Days","value":8,"unit":"days","more":0}],"rule":"r"}},
               {"id":"topSong","role":"bigNumbers","fixed":true,"seconds":9,"layout":0,"layoutCount":4,"shapeSeed":3,"template":"t#0","text":"Broken.","data":{"type":"topSong"},"math":{"counts":[],"rule":""}}
             ],
             "detail":null,"logHash":"ab"}
        """.trimIndent()
        val r = parseRecap(json)
        assertEquals(RecapKind.FULL, r.kind)
        assertEquals("A \"quoted\" line é", r.yearLine)
        assertEquals(3, r.beats.size)
        assertTrue(r.beats[0].data is BeatData.Unknown)
        assertTrue("a known type with its numbers missing is left out", r.beats[2].data is BeatData.Unknown)
        assertEquals(listOf("longestStreak"), r.story.map { it.id })
        assertEquals(8L, (r.story[0].data as BeatData.LongestStreak).days)
    }

    @Test
    fun everyGoldenTheCoreHasReads() {
        // The core's own folder, when the tests run inside the repository (android/app).
        val dir = File("../../core/encore-recap/tests/golden")
        if (!dir.isDirectory) return
        val files = dir.listFiles { f -> f.name.endsWith(".expected.json") }.orEmpty()
        assertTrue(files.isNotEmpty())
        for (f in files) {
            val r = parseRecap(f.readText())
            assertTrue("${f.name}: every beat known", r.beats.none { it.data is BeatData.Unknown })
            assertEquals(f.name, r.kind == RecapKind.NONE, r.story.isEmpty())
        }
    }
}
