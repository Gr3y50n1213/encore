package uk.gcartee.encore.app.playback.audio

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.Timeline
import androidx.media3.common.audio.AudioProcessor.AudioFormat
import androidx.media3.common.audio.AudioProcessor.StreamMetadata
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import java.nio.ByteBuffer
import kotlin.math.roundToInt

/**
 * The app's own step in ExoPlayer's audio path (ADR android-0011): loudness normalisation and
 * the equalizer, then the crossfade's volume curves, on every sample this device plays. Every player the app makes for
 * this device has one (PlaybackService); a TV or a Cast receiver plays its own audio and never
 * goes through it.
 *
 * - Off, flat, and with no fade on the song, the audio is copied byte for byte.
 * - It always says it is active for 16-bit and float PCM, so switching the equalizer on or off
 *   needs no reconfiguration (which would flush the audio and leave a gap).
 * - The sink tells it which song each stretch of audio is ([StreamMetadata]: the period and its
 *   position), so a fade is applied by position in that song, to the sample.
 */
@OptIn(UnstableApi::class)
class EncoreAudioProcessor(
    private val settings: () -> EqSettings = { AudioEffects.eqNow },
    /** The loudness normalisation gain for a song (media id), dB (ADR android-0012). */
    private val songGainDb: (String) -> Float = SongGains::dbFor,
) : BaseAudioProcessor() {
    /** The crossfade's curves for this player's songs (Crossfader writes them). */
    val fades = FadeBook()

    /** The song (media id) the audio now passing through belongs to; null before any. */
    @Volatile
    var streamMediaId: String? = null
        private set

    /** Where in that song the last sample handed on was, microseconds. */
    @Volatile
    var processedUs: Long = C.TIME_UNSET
        private set

    /** The format is one this handles (16-bit or float PCM): fades and the equalizer apply. */
    @Volatile
    var handling = false
        private set

    private var engine: AudioEngine? = null

    /** This processor is following [mediaId]'s audio and can fade it. */
    fun tracking(mediaId: String): Boolean = handling && streamMediaId == mediaId

    override fun onConfigure(inputAudioFormat: AudioFormat): AudioFormat =
        if (inputAudioFormat.encoding == C.ENCODING_PCM_16BIT || inputAudioFormat.encoding == C.ENCODING_PCM_FLOAT) {
            inputAudioFormat
        } else {
            // Anything else (a passthrough format, say) goes by untouched: not active.
            AudioFormat.NOT_SET
        }

    override fun onFlush(streamMetadata: StreamMetadata) {
        val format = inputAudioFormat
        if (format == AudioFormat.NOT_SET) {
            engine = null
            handling = false
            streamMediaId = null
            return
        }
        val float = format.encoding == C.ENCODING_PCM_FLOAT
        val same = engine?.takeIf { it.sampleRate == format.sampleRate && it.channels == format.channelCount && it.float == float }
        val e = same ?: AudioEngine(format.sampleRate, format.channelCount, float)
        engine = e
        e.startStream(streamMetadata.positionOffsetUs.coerceAtLeast(0))
        streamMediaId = mediaIdOf(streamMetadata)
        processedUs = e.positionUs
        handling = true
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        val remaining = inputBuffer.remaining()
        if (remaining == 0) return
        val out = replaceOutputBuffer(remaining)
        val e = engine
        if (e == null) {
            out.put(inputBuffer)
        } else {
            val id = streamMediaId
            val book = fades
            val wanted = Loudness.with(settings(), id?.let(songGainDb) ?: 0f)
            e.process(inputBuffer, out, wanted, id?.let { book.envelopes[it] }, book.version)
            processedUs = e.positionUs
        }
        out.flip()
    }

    override fun onReset() {
        engine = null
        handling = false
        streamMediaId = null
        processedUs = C.TIME_UNSET
    }

    private fun mediaIdOf(m: StreamMetadata): String? {
        val uid = m.periodUid ?: return null
        val timeline = m.timeline
        if (timeline.isEmpty) return null
        return runCatching {
            val period = timeline.getPeriodByUid(uid, Timeline.Period())
            timeline.getWindow(period.windowIndex, Timeline.Window()).mediaItem.mediaId
        }.getOrNull()
    }
}

/**
 * The sample loop, apart from Media3 so it can be unit-tested with generated tones: reads 16-bit
 * or float PCM from one buffer, runs the equalizer and the fade, writes the same format out.
 */
internal class AudioEngine(val sampleRate: Int, val channels: Int, val float: Boolean) {
    val eq = EqualizerDsp(sampleRate, channels)
    private val bytesPerFrame = channels * if (float) 4 else 2
    private var scratch = FloatArray(0)

    /** Where the stream started (microseconds into its song) and how many frames since. */
    private var startUs = 0L
    private var frames = 0L

    /** The gain last applied, to move from smoothly when the fades change. */
    private var lastGain = Float.NaN
    private var seenVersion = -1
    private var fromGain = 1f
    private var moveLeft = 0
    private val moveFrames = (sampleRate * MOVE_S).toInt().coerceAtLeast(1)

    /** The position, in the song, of the next sample. */
    val positionUs: Long get() = startUs + frames * 1_000_000L / sampleRate

    /** A new stretch of audio (a seek, a new song) starting at [positionUs]. */
    fun startStream(positionUs: Long) {
        startUs = positionUs
        frames = 0
        // A flush is a break in the sound: the next gain is taken as it is, not moved to.
        lastGain = Float.NaN
        moveLeft = 0
        eq.clear()
    }

    /**
     * [input] to [output] (which has room for all of it), with [eqSettings] and, if the song
     * has one, [envelope]. [version] is the fade book's; a change moves the gain over 100 ms.
     */
    fun process(input: ByteBuffer, output: ByteBuffer, eqSettings: EqSettings, envelope: Envelope?, version: Int) {
        val count = input.remaining() / bytesPerFrame
        eq.setTarget(eqSettings)
        if (version != seenVersion) {
            if (seenVersion != -1 && !lastGain.isNaN()) {
                fromGain = lastGain
                moveLeft = moveFrames
            }
            seenVersion = version
        }
        if (eq.isBypassed && envelope == null && moveLeft == 0) {
            // Bit for bit: off, flat or done fading, nothing to fade.
            output.put(input)
            frames += count
            lastGain = 1f
            return
        }
        val samples = count * channels
        if (scratch.size < samples) scratch = FloatArray(samples)
        val buf = scratch
        if (float) {
            for (i in 0 until samples) buf[i] = input.getFloat()
        } else {
            for (i in 0 until samples) buf[i] = input.getShort() * (1f / 32768f)
        }
        // Whatever is left of a partial frame goes on as it is.
        eq.process(buf, count)
        if (envelope != null || moveLeft > 0) {
            var p = 0
            for (f in 0 until count) {
                val at = startUs + (frames + f) * 1_000_000L / sampleRate
                var g = envelope?.gainAt(at) ?: 1f
                if (moveLeft > 0) {
                    g = fromGain + (g - fromGain) * (1f - moveLeft.toFloat() / moveFrames)
                    moveLeft--
                }
                if (g != 1f) for (c in 0 until channels) buf[p + c] *= g
                lastGain = g
                p += channels
            }
        } else {
            lastGain = 1f
        }
        if (float) {
            for (i in 0 until samples) output.putFloat(buf[i])
        } else {
            for (i in 0 until samples) output.putShort((buf[i] * 32768f).roundToInt().coerceIn(-32768, 32767).toShort())
        }
        while (input.hasRemaining()) output.put(input.get())
        frames += count
    }

    private companion object {
        /** How long the gain takes to follow a change of fades (one added, or cancelled). */
        const val MOVE_S = 0.1
    }
}
