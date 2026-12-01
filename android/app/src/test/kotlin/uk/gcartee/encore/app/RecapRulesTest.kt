package uk.gcartee.encore.app

import java.time.LocalDate
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import uk.gcartee.encore.app.recap.RecapColour
import uk.gcartee.encore.app.recap.RecapFit
import uk.gcartee.encore.app.recap.RecapFormat
import uk.gcartee.encore.app.recap.RecapLab
import uk.gcartee.encore.app.recap.RecapPalette
import uk.gcartee.encore.app.recap.RecapRules
import uk.gcartee.encore.app.recap.RecapSeed
import uk.gcartee.encore.app.recap.RecapTones
import uk.gcartee.encore.app.recap.SongKey
import uk.gcartee.encore.tokens.EncoreTokens.Recap.Taps

/** Phase 11: the story's taps and timing, the season window, the song key and the colours. */
class RecapRulesTest {
    @Test
    fun tapsGoBackOnTheLeftThirdAndForwardElsewhere() {
        val w = 1000f
        assertEquals(35, Taps.backZonePercent)
        assertEquals(RecapRules.Tap.BACK, RecapRules.tapZone(0f, w))
        assertEquals(RecapRules.Tap.BACK, RecapRules.tapZone(349f, w))
        assertEquals(RecapRules.Tap.FORWARD, RecapRules.tapZone(350f, w))
        assertEquals(RecapRules.Tap.FORWARD, RecapRules.tapZone(999f, w))
        assertEquals(RecapRules.Tap.FORWARD, RecapRules.tapZone(10f, 0f))
    }

    @Test
    fun rightToLeftMirrorsTheTapZones() {
        val w = 1000f
        assertEquals(RecapRules.Tap.BACK, RecapRules.tapZone(999f, w, rtl = true))
        assertEquals(RecapRules.Tap.BACK, RecapRules.tapZone(651f, w, rtl = true))
        assertEquals(RecapRules.Tap.FORWARD, RecapRules.tapZone(650f, w, rtl = true))
        assertEquals(RecapRules.Tap.FORWARD, RecapRules.tapZone(0f, w, rtl = true))
        assertEquals(RecapRules.Tap.FORWARD, RecapRules.tapZone(10f, 0f, rtl = true))
    }

    @Test
    fun onlyABreakInsideAWordCounts() {
        assertEquals(true, RecapFit.breaksAWord("Raedonos", listOf(4, 8)))
        assertEquals(true, RecapFit.breaksAWord("\u0939\u093f\u0928\u094d\u0926\u0940", listOf(1, 6)))
        assertEquals(false, RecapFit.breaksAWord("Long Name", listOf(5, 9)))
        assertEquals(false, RecapFit.breaksAWord("Half-Light", listOf(5, 10)))
        assertEquals(false, RecapFit.breaksAWord("\u591c\u306b\u99c6\u3051\u308b", listOf(2, 5)))
        assertEquals(false, RecapFit.breaksAWord("One", listOf(3)))
    }

    @Test
    fun theFirstTapAfterACardIsIgnored() {
        assertFalse(RecapRules.tapCounts(0))
        assertFalse(RecapRules.tapCounts(Taps.firstTapIgnoredMs - 1L))
        assertTrue(RecapRules.tapCounts(Taps.firstTapIgnoredMs.toLong()))
    }

    @Test
    fun cardsStayForTheirSecondsWithinTheRange() {
        assertEquals(7_000L, RecapRules.cardMillis(7))
        assertEquals(9_000L, RecapRules.cardMillis(9))
        assertEquals(6_000L, RecapRules.cardMillis(0))
        assertEquals(9_000L, RecapRules.cardMillis(60))
    }

    @Test
    fun itResumesWithinThirtyDays() {
        val day = 24L * 60 * 60 * 1000
        val now = 100L * day
        assertEquals(4, RecapRules.resumeIndex(4, now - day, now, finished = false, count = 12))
        assertEquals(0, RecapRules.resumeIndex(4, now - 31 * day, now, finished = false, count = 12))
        assertEquals(0, RecapRules.resumeIndex(4, now - day, now, finished = true, count = 12))
        assertEquals(2, RecapRules.resumeIndex(9, now, now, finished = false, count = 3))
        assertEquals(0, RecapRules.resumeIndex(3, now + day, now, finished = false, count = 12))
        assertEquals(0, RecapRules.resumeIndex(3, now, now, finished = false, count = 0))
    }

    @Test
    fun homeOffersTheYearFromDecemberToTheEighthOfJanuary() {
        assertNull(RecapRules.seasonYear(LocalDate.of(2026, 11, 30)))
        assertEquals(2026, RecapRules.seasonYear(LocalDate.of(2026, 12, 1)))
        assertEquals(2026, RecapRules.seasonYear(LocalDate.of(2026, 12, 31)))
        assertEquals(2026, RecapRules.seasonYear(LocalDate.of(2027, 1, 1)))
        assertEquals(2026, RecapRules.seasonYear(LocalDate.of(2027, 1, 8)))
        assertNull(RecapRules.seasonYear(LocalDate.of(2027, 1, 9)))
        assertNull(RecapRules.seasonYear(LocalDate.of(2027, 6, 1)))
        assertTrue(RecapRules.inFinalRun(LocalDate.of(2027, 1, 3)))
        assertFalse(RecapRules.inFinalRun(LocalDate.of(2026, 12, 3)))
    }

    @Test
    fun theSeasonsTurnRoundInTheSouth() {
        assertTrue(RecapRules.southern("AU", "Europe/London"))
        assertTrue(RecapRules.southern("gb", "Australia/Sydney"))
        assertTrue(RecapRules.southern("NZ", "UTC"))
        assertFalse(RecapRules.southern("GB", "Europe/London"))
        assertFalse(RecapRules.southern("", "America/New_York"))
    }

    @Test
    fun numbersAndDatesAsTheScreensWriteThem() {
        assertEquals("12 am", RecapFormat.hour(0))
        assertEquals("11 am", RecapFormat.hour(11))
        assertEquals("12 pm", RecapFormat.hour(12))
        assertEquals("11 pm", RecapFormat.hour(23))
        assertEquals("Mar 2", RecapFormat.day("2026-03-02"))
        assertEquals("not a day", RecapFormat.day("not a day"))
        assertEquals(1L, RecapFormat.hours(31 * 60_000L))
        assertEquals(0L, RecapFormat.hours(29 * 60_000L))
    }

    @Test
    fun theSongKeyIsTheCoresOwn() {
        // core/encore-sources/src/song_key.rs, fallback_key_is_frozen.
        assertEquals("t1:5a0ab3d41d0b7ae62cddb08fa411c1f1:222", SongKey.t1("Ember Cove", "Golden Hour Static", 222_400))
        assertEquals(SongKey.t1("Ember Cove", "Golden Hour Static", 222_400), SongKey.t1("ember  cove ", "GOLDEN HOUR STATIC", 222_100))
        assertEquals(SongKey.t1("Beyoncé", "Halo", 261_000), SongKey.t1("Beyoncé", "Halo", 261_000))
        assertEquals("abc", SongKey.normalize("ＡＢＣ"))
        assertTrue(SongKey.same("t1:aa:200", "t1:aa:202"))
        assertFalse(SongKey.same("t1:aa:200", "t1:aa:203"))
        assertFalse(SongKey.same("t1:aa:200", "t1:bb:200"))
        assertFalse(SongKey.same("mb:x", "mb:y"))
        assertNull(SongKey.split("mb:5b11f4ce"))
    }

    @Test
    fun contrastIsMeasuredTheWcagWay() {
        assertEquals(21.0, RecapColour.contrast(RecapColour.WHITE, 0xFF000000.toInt()), 0.01)
        assertEquals(1.0, RecapColour.contrast(0xFF777777.toInt(), 0xFF777777.toInt()), 0.0001)
        val c = 0xFF3A7BD5.toInt()
        val back = RecapColour.hsl(c).let { RecapColour.fromHsl(it[0], it[1], it[2]) }
        assertTrue(abs(RecapColour.red(c) - RecapColour.red(back)) <= 1 && abs(RecapColour.blue(c) - RecapColour.blue(back)) <= 1)
    }

    private fun abs(i: Int) = if (i < 0) -i else i

    @Test
    fun aToneKeepsItsLightnessAtAnyHue() {
        for (tone in listOf(10.0, 25.0, 50.0, 82.0, 91.0)) {
            for (hue in 0 until 360 step 15) {
                val c = RecapLab.colour(tone, 80.0, hue.toDouble())
                assertEquals("tone $tone hue $hue", tone, RecapLab.of(c)[0], 1.0)
            }
        }
        assertEquals(RecapColour.WHITE, RecapLab.colour(100.0, 0.0, 0.0))
    }

    /** Pictures of every sort: each hue, pale, deep, grey, black, white. */
    private fun seeds(): List<RecapSeed> {
        val hues = (0 until 360 step 12).flatMap { h ->
            listOf(
                RecapColour.fromHsl(h.toFloat(), 1f, 0.5f),
                RecapColour.fromHsl(h.toFloat(), 0.6f, 0.15f),
                RecapColour.fromHsl(h.toFloat(), 0.5f, 0.85f),
            )
        }
        val flat = listOf(0xFF000000.toInt(), RecapColour.WHITE, 0xFF808080.toInt(), 0xFF030204.toInt(), 0xFFFEFDF8.toInt())
        return (hues + flat + RecapTones.DEFAULTS).map { RecapSeed(it) } + RecapSeed(hues[0], hues[30])
    }

    @Test
    fun everyScreensColoursReadWhateverTheArt() {
        val min = RecapColour.MIN_CONTRAST
        for (seed in seeds()) {
            val t = RecapTones.of(seed)
            val where = "seed %06x".format(seed.main and 0xFFFFFF)
            for (ground in listOf(t.ground, t.container, t.containerHigh)) {
                assertTrue("text, $where", RecapColour.contrast(t.text, ground) >= min)
                assertTrue("title, $where", RecapColour.contrast(RecapColour.WHITE, ground) >= min)
                assertTrue("accent, $where", RecapColour.contrast(t.accent, ground) >= min)
            }
            assertTrue("on accent, $where", RecapColour.contrast(t.onAccent, t.accent) >= min)
            assertTrue("number badge, $where", RecapColour.contrast(t.onAccent, RecapColour.WHITE) >= min)
            assertTrue("on soft, $where", RecapColour.contrast(t.onSoft, t.soft) >= min)
            assertTrue("on badge, $where", RecapColour.contrast(t.onBadge, t.badge) >= min)
            // The progress bar stands off what is still to come, and off the ground.
            assertTrue("progress, $where", RecapColour.contrast(t.accent, t.track) >= 3.0)
        }
    }

    @Test
    fun aGreyPictureGivesGreyColours() {
        val t = RecapTones.of(RecapSeed(0xFF808080.toInt()))
        for (c in listOf(t.ground, t.container, t.accent, t.text, t.badge)) assertTrue(RecapLab.of(c)[1] < 3.0)
    }

    @Test
    fun aPictureLeadsWithItsColour() {
        val grey = 0xFF202020.toInt()
        val red = 0xFFD83020.toInt()
        val blue = 0xFF2050D0.toInt()
        // Mostly dull ground, a good red shape and a smaller blue one.
        val pixels = IntArray(100) { if (it < 60) grey else if (it < 85) red else blue }
        val seed = requireNotNull(RecapSeed.of(pixels))
        assertEquals(RecapLab.of(red)[2], RecapLab.of(seed.main)[2], 8.0)
        assertEquals(RecapLab.of(blue)[2], RecapLab.of(requireNotNull(seed.second))[2], 8.0)
        // Black and white stays neutral; nothing gives nothing.
        val plain = requireNotNull(RecapSeed.of(IntArray(100) { if (it % 2 == 0) grey else RecapColour.WHITE }))
        assertTrue(RecapLab.of(plain.main)[1] < 3.0)
        assertNull(plain.second)
        assertNull(RecapSeed.of(IntArray(0)))
    }

    @Test
    fun theYearsColoursLeaveOutGreysAndAlwaysHaveSome() {
        val palette = RecapPalette("albums", listOf("#eb77b3", "#1d1a1e", "#2f5b9c"), "#eb77b3", 329, null)
        val year = RecapTones.yearColours(palette)
        assertEquals(RecapColour.hex("#eb77b3"), year[0])
        assertEquals(RecapColour.hex("#2f5b9c"), year[1])
        assertEquals(RecapTones.DEFAULTS, RecapTones.yearColours(null))
    }

    @Test
    fun theWidgetsGroundTakesWhiteWords() {
        for (name in listOf("#ffffff", "#ffff00", "#3a7bd5", "#808080")) {
            val c = requireNotNull(RecapColour.darkForWhite(requireNotNull(RecapColour.hex(name))))
            assertTrue(name, RecapColour.contrast(c, RecapColour.WHITE) >= RecapColour.MIN_CONTRAST)
        }
    }
}
