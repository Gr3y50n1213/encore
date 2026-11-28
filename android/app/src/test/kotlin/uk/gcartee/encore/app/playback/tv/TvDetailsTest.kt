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
}
