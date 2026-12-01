package uk.gcartee.encore.wear

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The watch screens' small rules: which way a name reads, and the ring's waves. */
class WatchLookTest {
    @Test
    fun aNameReadsAsItsFirstLetterSays() {
        assertFalse(isRightToLeft("Low Water"))
        assertFalse(isRightToLeft("静かな港で"))
        assertTrue(isRightToLeft("נמל שקט"))
        assertTrue(isRightToLeft("مرفأ هادئ"))
        // Digits and marks have no direction of their own.
        assertTrue(isRightToLeft("7 - נמל"))
        assertFalse(isRightToLeft("(7) Harbour נמל"))
        assertFalse(isRightToLeft("1999"))
        assertFalse(isRightToLeft(""))
    }

    @Test
    fun theRingHasWholeWaves() {
        assertEquals(33, ringWaves(660f, 20f))
        assertEquals(8, ringWaves(40f, 20f))
        assertEquals(8, ringWaves(660f, 0f))
    }
}
