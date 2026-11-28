package uk.gcartee.encore.app.playback.tv

import java.io.IOException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** A TV that couldn't be read once is asked again (ADR android-0007). */
class ReadOnceTest {
    @Test
    fun a_read_that_failed_is_tried_again_and_one_that_worked_is_kept() {
        val seen = HashMap<String, String?>()
        var reads = 0
        assertTrue(seen.readOnce("tv") { reads++; throw IOException("EPERM") }.isFailure)
        assertEquals("Living room", seen.readOnce("tv") { reads++; "Living room" }.getOrNull())
        assertEquals("Living room", seen.readOnce("tv") { reads++; "Another" }.getOrNull())
        assertEquals(2, reads)
    }

    @Test
    fun an_answer_that_there_is_nothing_to_list_is_kept_too() {
        val seen = HashMap<String, String?>()
        var reads = 0
        repeat(2) { assertEquals(null, seen.readOnce("printer") { reads++; null }.getOrNull()) }
        assertEquals(1, reads)
    }
}
