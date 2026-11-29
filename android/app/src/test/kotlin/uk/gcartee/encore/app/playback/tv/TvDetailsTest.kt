package uk.gcartee.encore.app.playback.tv

import org.junit.Assert.assertEquals
import org.junit.Test

/** What the Roku channel is told about the song it plays (ADR android-0007). */
class TvDetailsTest {
    @Test
    fun the_queue_starts_at_the_song_and_names_the_next_one() {
        val queue = listOf(
            TvQueueSong(12, "Paper Lanterns", "June Avenue", 221_000),
            TvQueueSong(13, "Slow Harbor", "Harbor Lights", 242_000),
        )
        assertEquals(
            """{"index":0,"next":{"title":"Slow Harbor","artist":"Harbor Lights"},""" +
                """"queue":[{"id":"12","title":"Paper Lanterns","artist":"June Avenue","ms":221000},""" +
                """{"id":"13","title":"Slow Harbor","artist":"Harbor Lights","ms":242000}],""" +
                """"lyrics":[{"ms":0,"text":"We left the porch light burning"}]}""",
            tvDetails(queue, listOf(TvLine(0, "We left the porch light burning"))),
        )
        assertEquals("""{"index":0,"next":null,"queue":[],"lyrics":[]}""", tvDetails(emptyList(), emptyList()))
    }

    @Test
    fun words_with_quotes_and_line_breaks_stay_valid_json() {
        val out = tvDetails(emptyList(), listOf(TvLine(5, "say \"hi\" \\ now\nplease\t\u0001")))
        assertEquals("""{"index":0,"next":null,"queue":[],"lyrics":[{"ms":5,"text":"say \"hi\" \\ now\nplease\u0009\u0001"}]}""", out)
    }

    @Test
    fun a_jellyfin_song_carries_its_server_and_item() {
        val queue = listOf(TvQueueSong(7, "A", "B", 1_000, songId = 70), TvQueueSong(8, "C", "D", 2_000, songId = 80))
        val out = tvDetails(queue, emptyList(), "abc123", mapOf(70L to "f00d"))
        assertEquals(
            """{"server":"abc123","index":0,"next":{"title":"C","artist":"D"},""" +
                """"queue":[{"id":"7","title":"A","artist":"B","ms":1000,"item":"f00d"},""" +
                """{"id":"8","title":"C","artist":"D","ms":2000}],"lyrics":[]}""",
            out,
        )
        // Without a server, no items: another kind of source stays on the phone.
        assertEquals(false, "item" in tvDetails(queue, emptyList(), null, mapOf(70L to "f00d")))
    }

    @Test
    fun what_the_tv_hands_over_is_read_back() {
        assertEquals(
            TvState("srv", listOf("a1", "b2", "c3"), 1, 8_500, true),
            parseTvState("state?server=srv&at=1&ms=8500&playing=1&ids=a1,b2,c3"),
        )
        assertEquals("b2", parseTvState("state?server=srv&at=1&ms=0&playing=0&ids=a1,b2")?.current)
        for (bad in listOf("state?none=1", "state?server=srv&at=3&ids=a1", "state?server=&at=0&ids=a1", "state?server=srv&ids=a1", "next")) {
            assertEquals(bad, null, parseTvState(bad))
        }
    }

    @Test
    fun what_the_tv_adds_to_the_queue_is_read_back() {
        assertEquals(TvAdd("srv", listOf("a1", "b2"), true), parseTvAdd("add?server=srv&where=next&ids=a1,b2"))
        assertEquals(false, parseTvAdd("add?server=srv&where=end&ids=a1")?.next)
        for (bad in listOf("add?server=srv&where=up&ids=a1", "add?server=srv&where=end&ids=", "add?where=end&ids=a1")) {
            assertEquals(bad, null, parseTvAdd(bad))
        }
    }

    @Test
    fun a_release_says_where_the_song_was() {
        assertEquals(8_500L, releaseAt("release?ms=8500"))
        assertEquals(null, releaseAt("release"))
        assertEquals(null, releaseAt("state?ms=3"))
    }

    @Test
    fun the_tv_hears_the_mode_and_which_songs_autoplay_chose() {
        assertEquals("one", tvMode(repeatOne = true, shuffle = true, autoplay = true))
        assertEquals("shuffle", tvMode(repeatOne = false, shuffle = true, autoplay = true))
        assertEquals("autoplay", tvMode(repeatOne = false, shuffle = false, autoplay = true))
        assertEquals("off", tvMode(repeatOne = false, shuffle = false, autoplay = false))
        val out = tvDetails(listOf(TvQueueSong(9, "A", "B", 1_000, auto = true)), emptyList(), mode = "autoplay")
        assertEquals(
            """{"mode":"autoplay","index":0,"next":null,"queue":[{"id":"9","title":"A","artist":"B","ms":1000,"auto":true}],"lyrics":[]}""",
            out,
        )
        assertEquals("one", parseTvState("state?server=s&at=0&ids=a1&mode=one")?.mode)
        assertEquals(null, parseTvState("state?server=s&at=0&ids=a1&mode=party")?.mode)
    }

    @Test
    fun moving_a_song_stays_in_the_queue() {
        val upNext = listOf(1L, 2L, 3L)
        val autoplay = listOf(8L, 9L)
        assertEquals(0, queueMove(upNext, autoplay, 2, up = true))
        assertEquals(2, queueMove(upNext, autoplay, 2, up = false))
        assertEquals(null, queueMove(upNext, autoplay, 1, up = true))
        assertEquals(null, queueMove(upNext, autoplay, 3, up = false))
        assertEquals(3, queueMove(upNext, autoplay, 9, up = true))
        assertEquals(null, queueMove(upNext, autoplay, 8, up = false))
        assertEquals(null, queueMove(upNext, autoplay, 42, up = true))
    }

    @Test
    fun play_on_says_what_a_tap_on_a_roku_will_do() {
        val tv = TvDevice("roku:1", "Living room TV", TvKind.ROKU, "Roku · Encore's screen", video = true)
        assertEquals("Roku · Encore's screen", tvLine(tv, null, phonePlaying = false))
        assertEquals("Plays on its own · tap to send your music", tvLine(tv.copy(ownTv = true), null, phonePlaying = true))
        assertEquals("Playing now · tap to control it", tvLine(tv.copy(playing = true, ownTv = true), null, phonePlaying = false))
        assertEquals("Plays on its own · tap to send your music", tvLine(tv.copy(playing = true, ownTv = true), null, phonePlaying = true))
        val active = ActiveTv(tv.id, tv.name, TvKind.ROKU, 0.5f, true, own = true)
        assertEquals("Closing the app won't stop it", tvLine(tv.copy(playing = true), active, phonePlaying = true))
    }
}
