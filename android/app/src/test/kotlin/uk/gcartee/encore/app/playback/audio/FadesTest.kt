package uk.gcartee.encore.app.playback.audio

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.sin
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** ADR android-0011: crossfade's curves, and the audio step applying them to the sample. */
class FadesTest {
    @Test
    fun theNextSongRisesFromSilenceWithEqualPower() {
        val f = FadeIn(2_000_000)
        assertEquals(0f, f.gainAt(0), 0f)
        assertEquals(sin(PI / 4).toFloat(), f.gainAt(1_000_000), 1e-6f)
        assertEquals(1f, f.gainAt(2_000_000), 0f)
        assertEquals(1f, f.gainAt(9_000_000), 0f)
    }

    @Test
    fun anUndecidedHandOverMeansNoCrossfade() {
        val gate = Gate()
        val a = HandOff(handOverUs = 10_000_000, overlapUs = 40_000, endUs = 16_000_000, gate = gate)
        assertEquals(1f, a.gainAt(9_000_000), 0f)
        // The audio reaches the ramp with nothing decided: it plays on, and it's too late now.
        assertEquals(1f, a.gainAt(9_980_000), 0f)
        assertEquals(Gate.Missed, gate.now)
        assertEquals(1f, a.gainAt(12_000_000), 0f)
        assertEquals("a commit after that loses", false, gate.commit(10_000_000))
    }

    @Test
    fun aCommittedHandOverJoinsTheTwoPlayersAtTheSamePoint() {
        val mainGate = Gate()
        val tailGate = Gate()
        val a = HandOff(10_000_000, 40_000, 16_000_000, mainGate)
        val t = TailOut(40_000, 6_000_000, tailGate)
        // Before a commit the helper is silent.
        assertEquals(0f, t.gainAt(9_990_000), 0f)
        assertTrue(tailGate.commit(10_000_000))
        assertTrue(mainGate.commit(10_000_000))
        for (us in longArrayOf(9_000_000, 9_960_000, 9_970_000, 9_980_000, 9_990_000, 10_000_000)) {
            assertEquals("the two copies add up to one at $us", 1f, a.gainAt(us) + t.gainAt(us), 1e-6f)
        }
        assertEquals(0.5f, a.gainAt(9_980_000), 1e-6f)
        // Then this player is silent to the song's end, and the helper fades out.
        assertEquals(0f, a.gainAt(12_000_000), 0f)
        assertEquals(sin(PI / 4).toFloat(), t.gainAt(13_000_000), 1e-6f) // cos(pi/4) = sin(pi/4)
        assertEquals(0f, t.gainAt(16_000_000), 1e-6f)
        assertEquals(0f, t.gainAt(17_000_000), 1e-6f)
        // Past the song's end (a gapless next song in the same stream) nothing is silenced.
        assertEquals(1f, a.gainAt(16_000_000), 0f)
    }

    @Test
    fun theHelperLinesUpByItsOwnPosition() {
        val gate = Gate()
        val t = TailOut(40_000, 6_000_000, gate)
        // The helper plays 30 ms later music at the same moment: its join is 30 ms later in the song.
        assertTrue(gate.commit(10_030_000))
        assertEquals(0f, t.gainAt(9_990_000), 0f)
        assertEquals(0.5f, t.gainAt(10_010_000), 1e-6f)
        assertEquals(1f, t.gainAt(10_030_000), 1e-6f)
    }

    @Test
    fun aCancelPutsThisPlayerBackToFull() {
        val gate = Gate()
        val a = HandOff(10_000_000, 40_000, 16_000_000, gate)
        assertTrue(gate.commit(10_000_000))
        assertEquals(0f, a.gainAt(11_000_000), 0f)
        gate.cancel()
        assertEquals(Gate.Cancelled, gate.now)
        assertEquals(1f, a.gainAt(11_000_000), 0f)
    }

    private fun dc(frames: Int, level: Float): ByteBuffer {
        val b = ByteBuffer.allocate(frames * 4).order(ByteOrder.nativeOrder())
        repeat(frames) { b.putFloat(level) }
        b.flip()
        return b
    }

    private fun run(engine: AudioEngine, frames: Int, envelope: Envelope?, version: Int): FloatArray {
        val out = ByteBuffer.allocate(frames * 4).order(ByteOrder.nativeOrder())
        engine.process(dc(frames, 0.5f), out, EqSettings(), envelope, version)
        out.flip()
        return FloatArray(frames) { out.getFloat() }
    }

    @Test
    fun theAudioStepAppliesAFadeByPositionToTheSample() {
        val rate = 48_000
        val engine = AudioEngine(rate, 1, true)
        // A stream starting 0.5 s into the song (after a seek): the curve follows the song, not the stream.
        engine.startStream(500_000)
        val fade = FadeIn(1_000_000)
        val out = run(engine, rate, fade, 1)
        for (f in listOf(0, 1, 12_000, 23_999, 24_000, 47_999)) {
            val us = 500_000 + f * 1_000_000L / rate
            assertEquals("frame $f", 0.5f * fade.gainAt(us), out[f], 1e-6f)
        }
        assertEquals(1_500_000L, engine.positionUs)
    }

    @Test
    fun aFadeAddedOrRemovedMidSongMovesTheGainSmoothly() {
        val rate = 48_000
        val engine = AudioEngine(rate, 1, true)
        engine.startStream(0)
        run(engine, 4_800, null, 1)
        // A fade appears that wants silence here: the gain gets there over 100 ms, not at once.
        val silence = FadeIn(100_000_000)
        val out = run(engine, 9_600, silence, 2)
        var worst = 0f
        for (i in 1 until out.size) worst = maxOf(worst, abs(out[i] - out[i - 1]))
        assertTrue("largest step $worst", worst <= 0.5f / 4_800 + 1e-6f)
        assertTrue("it got there", out.last() < 0.01f)
        // And back to full when it goes.
        val back = run(engine, 9_600, null, 3)
        assertEquals(0.5f, back.last(), 1e-6f)
    }

    @Test
    fun noFadeAndNoEqualizerIsBitExactEvenWithFadesForOtherSongs() {
        val engine = AudioEngine(48_000, 2, false)
        val bytes = ByteArray(4_000).also { kotlin.random.Random(3).nextBytes(it) }
        val out = ByteBuffer.allocate(bytes.size).order(ByteOrder.nativeOrder())
        // The processor looks the envelope up by song: none for this one.
        engine.process(ByteBuffer.wrap(bytes.copyOf()).order(ByteOrder.nativeOrder()), out, EqSettings(), null, 0)
        org.junit.Assert.assertArrayEquals(bytes, out.array())
    }
}
