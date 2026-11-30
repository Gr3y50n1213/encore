package uk.gcartee.encore.app.playback.audio

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.log10
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.random.Random
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * ADR android-0011: the equalizer, measured with generated tones through the same sample loop
 * the player uses (AudioEngine): each band moves its own frequency by what it says, boosts
 * never clip, and off (or flat) the audio is copied bit for bit.
 */
class EqualizerTest {
    private val rate = 48_000

    private fun flat() = List(EqBands.COUNT) { 0f }

    private fun band(i: Int, db: Float) = flat().toMutableList().also { it[i] = db }

    /** [seconds] of a sine at [hz], [amp] full scale, as float frames ([channels] the same). */
    private fun tone(hz: Double, amp: Double = 0.25, seconds: Double = 1.0, channels: Int = 2): FloatArray {
        val n = (rate * seconds).toInt()
        return FloatArray(n * channels) { k -> (amp * sin(2 * PI * hz * (k / channels) / rate)).toFloat() }
    }

    private fun floatBuffer(samples: FloatArray): ByteBuffer {
        val b = ByteBuffer.allocate(samples.size * 4).order(ByteOrder.nativeOrder())
        samples.forEach { b.putFloat(it) }
        b.flip()
        return b
    }

    private fun runFloat(engine: AudioEngine, samples: FloatArray, eq: EqSettings, envelope: Envelope? = null, version: Int = 0): FloatArray {
        val input = floatBuffer(samples)
        val out = ByteBuffer.allocate(samples.size * 4).order(ByteOrder.nativeOrder())
        engine.process(input, out, eq, envelope, version)
        out.flip()
        return FloatArray(samples.size) { out.getFloat() }
    }

    /** RMS of the second half (the filters have settled), in dB relative to [ref]. */
    private fun levelDb(out: FloatArray, ref: FloatArray): Double {
        fun rms(a: FloatArray): Double {
            var s = 0.0
            for (i in a.size / 2 until a.size) s += a[i].toDouble() * a[i]
            return sqrt(s / (a.size - a.size / 2))
        }
        return 20 * log10(rms(out) / rms(ref))
    }

    private fun gainAt(hz: Double, eq: EqSettings): Double {
        val input = tone(hz)
        return levelDb(runFloat(AudioEngine(rate, 2, true), input, eq), input)
    }

    @Test
    fun aPeakingFilterHasItsGainAtItsCentre() {
        for (db in listOf(-12.0, -6.0, 3.0, 12.0)) {
            val f = Biquad.peaking(1_000.0, db, EqBands.Q, rate)
            assertEquals(db, 20 * log10(f.magnitude(1_000.0, rate)), 0.01)
            // An octave and more away it has little effect.
            assertTrue(abs(20 * log10(f.magnitude(62.5, rate))) < 0.5)
        }
    }

    @Test
    fun eachBandCutsItsOwnFrequencyByWhatItSays() {
        for (i in 0 until EqBands.COUNT) {
            val hz = EqBands.CENTERS_HZ[i]
            val measured = gainAt(hz, EqSettings(true, band(i, -9f), 0f))
            assertEquals("band ${EqBands.LABELS[i]}", -9.0, measured, 0.5)
        }
    }

    @Test
    fun aCutLeavesFarFrequenciesAlone() {
        val eq = EqSettings(true, band(5, -6f), 0f)
        assertEquals(-6.0, gainAt(1_000.0, eq), 0.3)
        assertEquals(0.0, gainAt(62.5, eq), 0.3)
        assertEquals(0.0, gainAt(16_000.0, eq), 0.3)
    }

    @Test
    fun aBoostLowersTheWholeCurveSoItsPeakIsZeroDecibels() {
        val eq = EqSettings(true, band(5, 6f), 0f)
        assertEquals("the boosted band ends at 0 dB", 0.0, gainAt(1_000.0, eq), 0.3)
        assertEquals("the rest comes down by the boost", -6.0, gainAt(62.5, eq), 0.3)
        assertEquals(6.0, EqCurve(eq, rate).headroomDb, 0.1)
    }

    @Test
    fun thePreampMovesEverything() {
        val eq = EqSettings(true, flat(), -6f)
        assertEquals(-6.0, gainAt(250.0, eq), 0.05)
        assertEquals(-6.0, gainAt(8_000.0, eq), 0.05)
    }

    @Test
    fun theDrawnCurveMatchesWhatIsHeard() {
        val eq = EqSettings(true, EqPreset.ROCK.gainsDb!!, -2f)
        val curve = EqCurve(eq, rate)
        for (hz in listOf(62.5, 500.0, 4_000.0)) assertEquals(curve.responseDb(hz), gainAt(hz, eq), 0.3)
    }

    @Test
    fun aBandTooCloseToHalfTheSampleRateIsLeftOut() {
        // At 32 kHz, 16 kHz is the very top: the filter would be unstable there.
        val curve = EqCurve(EqSettings(true, band(9, 12f), 0f), 32_000)
        assertEquals(0, curve.filters.size)
    }

    @Test
    fun everythingUpAtFullScaleNeverClips16Bit() {
        val eq = EqSettings(true, List(EqBands.COUNT) { 12f }, 12f)
        val random = Random(7)
        val frames = rate
        val input = ByteBuffer.allocate(frames * 2 * 2).order(ByteOrder.nativeOrder())
        // Full-scale noise and a full-scale square wave in the two channels.
        for (f in 0 until frames) {
            input.putShort(if (random.nextBoolean()) Short.MAX_VALUE else Short.MIN_VALUE)
            input.putShort(if ((f / 50) % 2 == 0) Short.MAX_VALUE else Short.MIN_VALUE)
        }
        input.flip()
        val out = ByteBuffer.allocate(input.remaining()).order(ByteOrder.nativeOrder())
        AudioEngine(rate, 2, false).process(input, out, eq, null, 0)
        out.flip()
        val ceiling = (PeakLimiter.CEILING * 32768).toInt() + 1
        var worst = 0
        while (out.hasRemaining()) worst = maxOf(worst, abs(out.getShort().toInt()))
        assertTrue("loudest sample $worst over the ceiling $ceiling", worst <= ceiling)
    }

    @Test
    fun everythingUpAtFullScaleNeverClipsFloat() {
        val eq = EqSettings(true, List(EqBands.COUNT) { 12f }, 12f)
        val input = tone(60.0, amp = 1.0) + tone(5_000.0, amp = 1.0)
        val out = runFloat(AudioEngine(rate, 2, true), input, eq)
        val worst = out.maxOf { abs(it) }
        assertTrue("loudest sample $worst", worst <= PeakLimiter.CEILING + 1e-6)
    }

    @Test
    fun offOrFlatIsBitExact16Bit() {
        val random = Random(11)
        val bytes = ByteArray(4_096 * 4).also(random::nextBytes)
        for (eq in listOf(EqSettings(false, EqPreset.ROCK.gainsDb!!, 6f), EqSettings(true, flat(), 0f))) {
            val input = ByteBuffer.wrap(bytes.copyOf()).order(ByteOrder.nativeOrder())
            val out = ByteBuffer.allocate(bytes.size).order(ByteOrder.nativeOrder())
            AudioEngine(rate, 2, false).process(input, out, eq, null, 0)
            assertArrayEquals(bytes, out.array())
            assertEquals("all of the input was read", 0, input.remaining())
        }
    }

    @Test
    fun offIsBitExactFloat() {
        val random = Random(13)
        val samples = FloatArray(8_192) { random.nextFloat() * 2 - 1 }
        val out = runFloat(AudioEngine(rate, 2, true), samples, EqSettings())
        assertArrayEquals(samples, out, 0f)
    }

    @Test
    fun turningItOffComesBackToBitExact() {
        val engine = AudioEngine(rate, 2, false)
        val random = Random(17)
        fun chunk(eq: EqSettings): Pair<ByteArray, ByteArray> {
            // Quiet audio, so the limiter is never involved.
            val bytes = ByteBuffer.allocate(4_800 * 4).order(ByteOrder.nativeOrder())
            repeat(4_800 * 2) { bytes.putShort((random.nextInt(-3_000, 3_000)).toShort()) }
            val input = bytes.array()
            val out = ByteBuffer.allocate(input.size).order(ByteOrder.nativeOrder())
            engine.process(ByteBuffer.wrap(input.copyOf()).order(ByteOrder.nativeOrder()), out, eq, null, 0)
            return input to out.array()
        }
        chunk(EqSettings(true, EqPreset.BASS_BOOST.gainsDb!!, 0f))
        chunk(EqSettings()) // the 30 ms change back to off
        val (input, output) = chunk(EqSettings())
        assertArrayEquals(input, output)
    }

    @Test
    fun aChangeWhilePlayingHasNoGapAndNoClick() {
        val engine = AudioEngine(rate, 1, true)
        val hz = 200.0
        val amp = 0.5
        val input = tone(hz, amp = amp, seconds = 0.5, channels = 1)
        val a = runFloat(engine, input.copyOfRange(0, input.size / 2), EqSettings(true, flat(), 0f))
        val b = runFloat(engine, input.copyOfRange(input.size / 2, input.size), EqSettings(true, band(3, -12f), 0f))
        val joined = a + b
        // A sine's own biggest step from one sample to the next; a click or a gap is far bigger.
        val natural = 2 * PI * hz * amp / rate
        var worst = 0.0
        for (i in 1 until joined.size) worst = maxOf(worst, abs(joined[i] - joined[i - 1]).toDouble())
        assertTrue("largest step $worst against the sine's own $natural", worst <= natural * 2)
        assertTrue("never silent", joined.drop(100).windowed(200, 200).all { w -> w.maxOf { abs(it) } > 0.05f })
    }
}
