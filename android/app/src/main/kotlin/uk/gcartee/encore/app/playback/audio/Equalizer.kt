package uk.gcartee.encore.app.playback.audio

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/*
 * The 10-band equalizer (plan section 8; ADR android-0011). It runs inside the app's own
 * audio path (EncoreAudioProcessor), so it sounds the same on every phone, tablet and TV,
 * whatever the maker's own effects do. Pure Kotlin: the unit tests feed it generated tones.
 */

/** The bands: octaves from 31 Hz to 16 kHz, as on a graphic equalizer. */
object EqBands {
    const val COUNT = 10

    /** Exact centres, octaves of 1 kHz; [LABELS] are the names people know. */
    val CENTERS_HZ = doubleArrayOf(31.25, 62.5, 125.0, 250.0, 500.0, 1_000.0, 2_000.0, 4_000.0, 8_000.0, 16_000.0)
    val LABELS = listOf("31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k")

    /** Each band and the preamp move from -12 dB to +12 dB. */
    const val MIN_DB = -12f
    const val MAX_DB = 12f

    /** One octave wide: Q = 2^(1/2) / (2^1 - 1). Neighbouring bands meet near -3 dB. */
    const val Q = 1.4142135623730951

    /** A band this close to half the sample rate can't be drawn by a peaking filter: left out. */
    const val NYQUIST_SHARE = 0.45

    /** A band at or below this is flat: no filter for it. */
    const val FLAT_DB = 0.01f

    /** Where the equalizer's own level check (headroom) and the drawn curve look. */
    fun grid(points: Int = 240, sampleRate: Int = 48_000): DoubleArray {
        val top = minOf(20_000.0, sampleRate * 0.49)
        val lo = log10(20.0)
        val hi = log10(top)
        return DoubleArray(points) { i -> 10.0.pow(lo + (hi - lo) * i / (points - 1)) }
    }
}

/** What the listener chose: on or off, the ten band gains and the preamp, in dB. */
data class EqSettings(
    val enabled: Boolean = false,
    val gainsDb: List<Float> = List(EqBands.COUNT) { 0f },
    val preampDb: Float = 0f,
) {
    init {
        require(gainsDb.size == EqBands.COUNT) { "an equalizer has ${EqBands.COUNT} bands" }
    }

    /** Off, or on with every band and the preamp at 0 dB: the sound is untouched (bit for bit). */
    val isFlat: Boolean get() = !enabled || (gainsDb.all { abs(it) < EqBands.FLAT_DB } && abs(preampDb) < EqBands.FLAT_DB)
}

/** A second-order filter's coefficients, normalised so a0 is 1. */
data class Biquad(val b0: Double, val b1: Double, val b2: Double, val a1: Double, val a2: Double) {
    /** |H| at [hz] for [sampleRate], as a plain ratio. */
    fun magnitude(hz: Double, sampleRate: Int): Double {
        val w = 2 * PI * hz / sampleRate
        val c1 = cos(w)
        val s1 = sin(w)
        val c2 = cos(2 * w)
        val s2 = sin(2 * w)
        // H(e^jw) = (b0 + b1 e^-jw + b2 e^-2jw) / (1 + a1 e^-jw + a2 e^-2jw)
        val nr = b0 + b1 * c1 + b2 * c2
        val ni = -(b1 * s1 + b2 * s2)
        val dr = 1 + a1 * c1 + a2 * c2
        val di = -(a1 * s1 + a2 * s2)
        return sqrt((nr * nr + ni * ni) / (dr * dr + di * di))
    }

    companion object {
        /** A peaking filter (R. Bristow-Johnson's Audio EQ Cookbook): [gainDb] at [hz], width [q]. */
        fun peaking(hz: Double, gainDb: Double, q: Double, sampleRate: Int): Biquad {
            val a = 10.0.pow(gainDb / 40)
            val w0 = 2 * PI * hz / sampleRate
            val alpha = sin(w0) / (2 * q)
            val cw = cos(w0)
            val a0 = 1 + alpha / a
            return Biquad(
                b0 = (1 + alpha * a) / a0,
                b1 = -2 * cw / a0,
                b2 = (1 - alpha * a) / a0,
                a1 = -2 * cw / a0,
                a2 = (1 - alpha / a) / a0,
            )
        }
    }
}

/**
 * The filters for [settings] at one sample rate, and the level that keeps them from clipping:
 * when the bands lift the curve above 0 dB anywhere, the whole curve comes down by that much
 * (headroom), so the equalizer alone never makes the loudest part of a song louder. The
 * preamp is applied on top; a positive preamp is held below full scale by the limiter.
 */
class EqCurve(val settings: EqSettings, val sampleRate: Int) {
    /** The band filters that do something here, with the band index each came from. */
    val filters: List<Biquad>

    /** How far the bands' curve rises above 0 dB at its highest (0 when it doesn't). */
    val headroomDb: Double

    /** The gain after the filters: the preamp minus the headroom, as a ratio. */
    val outputGain: Double

    init {
        val usable = (0 until EqBands.COUNT).filter { i ->
            abs(settings.gainsDb[i]) >= EqBands.FLAT_DB && EqBands.CENTERS_HZ[i] < sampleRate * EqBands.NYQUIST_SHARE
        }
        filters = usable.map { i -> Biquad.peaking(EqBands.CENTERS_HZ[i], settings.gainsDb[i].toDouble(), EqBands.Q, sampleRate) }
        headroomDb = max(0.0, EqBands.grid(sampleRate = sampleRate).maxOf { bandsDb(it) })
        outputGain = dbToGain(settings.preampDb - headroomDb)
    }

    /** The bands' response at [hz], in dB, before the preamp and headroom. */
    fun bandsDb(hz: Double): Double {
        var ratio = 1.0
        for (f in filters) ratio *= f.magnitude(hz, sampleRate)
        return 20 * log10(ratio)
    }

    /** What the listener hears at [hz], in dB: the bands, the preamp and the headroom. */
    fun responseDb(hz: Double): Double = bandsDb(hz) + settings.preampDb - headroomDb

    companion object {
        fun dbToGain(db: Double): Double = 10.0.pow(db / 20)
    }
}

/**
 * Runs an [EqCurve] over interleaved float samples, keeping each filter's memory per channel
 * (transposed direct form II, in doubles). A new curve takes over with a short crossfade from
 * the old one ([EqualizerDsp]), so moving a slider is heard at once and never clicks.
 */
internal class EqChain(val curve: EqCurve, private val channels: Int) {
    private val n = curve.filters.size
    private val b0 = DoubleArray(n) { curve.filters[it].b0 }
    private val b1 = DoubleArray(n) { curve.filters[it].b1 }
    private val b2 = DoubleArray(n) { curve.filters[it].b2 }
    private val a1 = DoubleArray(n) { curve.filters[it].a1 }
    private val a2 = DoubleArray(n) { curve.filters[it].a2 }
    private val z1 = DoubleArray(n * channels)
    private val z2 = DoubleArray(n * channels)
    private val gain = curve.outputGain

    /** Starts from another chain's memory where the same bands exist, so a change doesn't thump. */
    fun takeStateFrom(other: EqChain?) {
        if (other == null || other.n != n || other.channels != channels) return
        other.z1.copyInto(z1)
        other.z2.copyInto(z2)
    }

    /** One sample of one channel through every band, then the output gain. */
    fun process(x: Double, channel: Int): Double {
        var y = x
        var k = channel * n
        for (i in 0 until n) {
            val out = b0[i] * y + z1[k]
            z1[k] = b1[i] * y - a1[i] * out + z2[k]
            z2[k] = b2[i] * y - a2[i] * out
            y = out
            k++
        }
        return y * gain
    }

    fun clear() {
        z1.fill(0.0)
        z2.fill(0.0)
    }
}

/**
 * The limiter that makes clipping impossible: an instant attack, a smooth release, linked
 * across channels, so no sample leaves above [CEILING] (about -0.2 dBFS) whatever the bands and
 * the preamp ask for. It only works when the equalizer is on; off, the audio is untouched.
 */
internal class PeakLimiter(sampleRate: Int) {
    private val release = exp(-1.0 / (RELEASE_S * sampleRate))
    var gain = 1.0
        private set

    /** The gain for a frame whose loudest channel is [peak] (after the equalizer). */
    fun next(peak: Double): Double {
        gain = 1 - (1 - gain) * release
        if (peak * gain > CEILING) gain = CEILING / peak
        return gain
    }

    /** Back at unity: nothing is being held down. */
    val idle: Boolean get() = gain >= 1 - 1e-6

    fun clear() {
        gain = 1.0
    }

    companion object {
        const val CEILING = 0.977 // -0.2 dBFS
        const val RELEASE_S = 0.08
    }
}

/**
 * The equalizer as the audio path uses it: [setTarget] with the listener's settings (any thread
 * reads them through [EncoreAudioProcessor]), [process] on the audio thread. Off or flat, and
 * with nothing still fading, [isBypassed] is true and the processor copies the audio as it is.
 */
internal class EqualizerDsp(val sampleRate: Int, val channels: Int) {
    private var target: EqSettings = EqSettings()
    private var current: EqChain? = null
    private var previous: EqChain? = null
    private val crossfadeFrames = max(1, (sampleRate * SWAP_S).toInt())
    private var crossfadeLeft = 0
    private val limiter = PeakLimiter(sampleRate)
    private val frame = DoubleArray(channels)
    /** A new stretch of audio: its first settings apply whole, with nothing older to move from. */
    private var fresh = false

    /** Nothing to do: off (or flat), no change still crossfading, the limiter at rest. */
    val isBypassed: Boolean get() = current == null && previous == null && limiter.idle

    /** The settings to sound like from now on; a change crossfades over 30 ms. */
    fun setTarget(settings: EqSettings) {
        val snap = fresh
        fresh = false
        if (settings == target && (current != null || settings.isFlat)) return
        target = settings
        val next = if (settings.isFlat) null else EqChain(EqCurve(settings, sampleRate), channels).also { it.takeStateFrom(current) }
        if (next == null && current == null) return
        // The next song's own loudness gain starts with its first sample.
        previous = if (snap) null else current
        current = next
        crossfadeLeft = if (snap) 0 else crossfadeFrames
    }

    /** [frames] interleaved frames in [buf], in place, on the audio thread. */
    fun process(buf: FloatArray, frames: Int) {
        if (isBypassed) return
        var p = 0
        for (f in 0 until frames) {
            val w = if (crossfadeLeft > 0) 1.0 - crossfadeLeft.toDouble() / crossfadeFrames else 1.0
            var peak = 0.0
            for (c in 0 until channels) {
                val x = buf[p + c].toDouble()
                val wet = current?.process(x, c) ?: x
                val y = if (crossfadeLeft > 0) {
                    val old = previous?.process(x, c) ?: x
                    old + (wet - old) * w
                } else {
                    wet
                }
                frame[c] = y
                peak = max(peak, abs(y))
            }
            if (crossfadeLeft > 0 && --crossfadeLeft == 0) previous = null
            val g = limiter.next(peak)
            for (c in 0 until channels) buf[p + c] = (frame[c] * g).toFloat()
            p += channels
        }
    }

    /** A seek or a new stream: the filters forget the old sound (the limiter too). */
    fun clear() {
        current?.clear()
        previous = null
        crossfadeLeft = 0
        limiter.clear()
        fresh = true
    }

    companion object {
        /** How long a change of settings crossfades between the old curve and the new. */
        const val SWAP_S = 0.03
    }
}

/** The presets, plus Custom (whatever the listener moved the sliders to). */
enum class EqPreset(val id: String, val label: String, val gainsDb: List<Float>?) {
    FLAT("flat", "Flat", listOf(0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f)),
    BASS_BOOST("bass-boost", "Bass boost", listOf(6f, 5f, 4f, 2f, 0f, 0f, 0f, 0f, 0f, 0f)),
    BASS_CUT("bass-cut", "Less bass", listOf(-6f, -5f, -4f, -2f, 0f, 0f, 0f, 0f, 0f, 0f)),
    TREBLE_BOOST("treble-boost", "Treble boost", listOf(0f, 0f, 0f, 0f, 0f, 0f, 2f, 4f, 5f, 6f)),
    TREBLE_CUT("treble-cut", "Less treble", listOf(0f, 0f, 0f, 0f, 0f, 0f, -2f, -4f, -5f, -6f)),
    VOCAL("vocal", "Voices", listOf(-3f, -2f, -1f, 1f, 3f, 4f, 3f, 1f, 0f, -1f)),
    LOUDNESS("loudness", "Loudness", listOf(6f, 4f, 2f, 0f, -1f, -1f, 0f, 2f, 4f, 5f)),
    ROCK("rock", "Rock", listOf(5f, 4f, 2f, -1f, -2f, -1f, 1f, 3f, 4f, 5f)),
    POP("pop", "Pop", listOf(-1f, 0f, 2f, 3f, 4f, 3f, 1f, 0f, -1f, -1f)),
    JAZZ("jazz", "Jazz", listOf(3f, 2f, 1f, 2f, -1f, -1f, 0f, 1f, 2f, 3f)),
    CLASSICAL("classical", "Classical", listOf(4f, 3f, 2f, 1f, 0f, 0f, 0f, 1f, 2f, 3f)),
    ELECTRONIC("electronic", "Electronic", listOf(5f, 4f, 1f, 0f, -2f, 1f, 0f, 1f, 4f, 5f)),
    HIP_HOP("hip-hop", "Hip-hop", listOf(5f, 4f, 2f, 3f, -1f, -1f, 1f, -1f, 2f, 3f)),
    ACOUSTIC("acoustic", "Acoustic", listOf(4f, 3f, 2f, 1f, 2f, 2f, 3f, 3f, 2f, 1f)),
    SMALL_SPEAKERS("small-speakers", "Small speakers", listOf(-6f, -3f, 3f, 3f, 2f, 1f, 2f, 2f, 1f, 0f)),
    CUSTOM("custom", "Custom", null);

    companion object {
        fun byId(id: String?): EqPreset = entries.firstOrNull { it.id == id } ?: FLAT
    }
}
