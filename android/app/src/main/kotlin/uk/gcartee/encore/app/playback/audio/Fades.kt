package uk.gcartee.encore.app.playback.audio

import java.util.concurrent.atomic.AtomicReference
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/*
 * Crossfade's volume curves (ADR android-0011). Each is a gain by position in one song (its
 * media time), worked out by the audio processor for every sample it hands on, so a fade is
 * exact to the sample whatever the device's audio latency. Pure Kotlin, unit-tested.
 *
 * Three curves make one crossfade, with A the song ending and B the next:
 * - [HandOff] on this device's player, for A: full, then a 40 ms ramp to silence at the
 *   moment the helper player takes A over, then silent until A's end.
 * - [TailOut] on the helper player, for A: silent until that moment, the same 40 ms ramp
 *   up, then A's fade-out.
 * - [FadeIn] on this device's player, for B: up from silence over the fade's length.
 * The 40 ms ramp joins two copies of the same music at the same point (equal gain); the
 * fade between two songs is equal power (sine and cosine), as their sounds don't correlate.
 */

/** A gain by position (microseconds into the song), 0 to 1. */
sealed interface Envelope {
    fun gainAt(positionUs: Long): Float
}

/**
 * Whether a hand-over between the two players happens. It is decided on the main thread
 * ([commit]) before the audio gets there; the audio thread, reaching the ramp undecided, rules
 * it out ([reach]): the music then plays on as if there were no crossfade. Either side wins
 * once, atomically, so the two players can never disagree.
 */
class Gate {
    sealed interface State
    data object Pending : State
    /** Go, with where the hand-over is in this player's song. */
    data class Go(val handOverUs: Long) : State
    data object Missed : State
    data object Cancelled : State

    private val state = AtomicReference<State>(Pending)

    val now: State get() = state.get()

    /** Main thread: go, at [handOverUs]. False when the audio got there first, or it was cancelled. */
    fun commit(handOverUs: Long): Boolean = state.compareAndSet(Pending, Go(handOverUs))

    /** Audio thread, at the ramp: undecided means no hand-over. Returns the state that holds. */
    fun reach(): State {
        state.compareAndSet(Pending, Missed)
        return state.get()
    }

    /** Main thread: never mind (a pause, a seek, a skip): the gain goes back to full. */
    fun cancel() {
        while (true) {
            val s = state.get()
            if (s == Cancelled || state.compareAndSet(s, Cancelled)) return
        }
    }
}

object FadeCurves {
    /** Equal power, rising: sin(x * pi / 2). */
    fun rise(x: Double): Double = sin(x.coerceIn(0.0, 1.0) * PI / 2)

    /** Equal power, falling: cos(x * pi / 2). */
    fun fall(x: Double): Double = cos(x.coerceIn(0.0, 1.0) * PI / 2)

    /** The hand-over ramp, equal gain: 0 at [fromUs], 1 at [toUs]. */
    fun ramp(positionUs: Long, fromUs: Long, toUs: Long): Double = when {
        positionUs <= fromUs -> 0.0
        positionUs >= toUs -> 1.0
        else -> (positionUs - fromUs).toDouble() / (toUs - fromUs)
    }
}

/** B coming in: silent at its start, full after [lengthUs]. */
class FadeIn(val lengthUs: Long) : Envelope {
    override fun gainAt(positionUs: Long): Float =
        if (lengthUs <= 0) 1f else FadeCurves.rise(positionUs.toDouble() / lengthUs).toFloat()
}

/**
 * A on this device's player: full until the hand-over's ramp, silent from the hand-over at
 * [handOverUs] until A's end ([endUs]); full again after it, so whatever follows in the same
 * stream (a gapless next song, if the switch never came) is never silenced.
 */
class HandOff(val handOverUs: Long, val overlapUs: Long, val endUs: Long, val gate: Gate) : Envelope {
    override fun gainAt(positionUs: Long): Float {
        if (positionUs >= endUs || positionUs < handOverUs - overlapUs) return 1f
        return when (gate.reach()) {
            is Gate.Go -> (1.0 - FadeCurves.ramp(positionUs, handOverUs - overlapUs, handOverUs)).toFloat()
            else -> 1f
        }
    }
}

/**
 * A on the helper player: silent until the hand-over's ramp, which ends at the position the
 * gate commits ([Gate.Go.handOverUs], this player's own, so the two players line up in time),
 * then A's fade-out over [fadeUs]. Undecided or ruled out, it stays silent.
 */
class TailOut(val overlapUs: Long, val fadeUs: Long, val gate: Gate) : Envelope {
    override fun gainAt(positionUs: Long): Float {
        val go = gate.now as? Gate.Go
        if (go == null) {
            // Before any ramp could start nothing is decided; it only matters once one could.
            return 0f
        }
        val at = go.handOverUs
        if (positionUs < at - overlapUs) return 0f
        val ramp = FadeCurves.ramp(positionUs, at - overlapUs, at)
        val fade = if (positionUs <= at) 1.0 else FadeCurves.fall((positionUs - at).toDouble() / fadeUs.coerceAtLeast(1))
        return (ramp * fade).toFloat()
    }
}

/**
 * The fades a player's audio processor applies, by song (the queue uid in the player's media
 * id). Written on the main thread, read on the audio thread; [version] changes with every edit,
 * so the processor knows to move to the new gain smoothly rather than jump.
 */
class FadeBook {
    @Volatile
    var envelopes: Map<String, Envelope> = emptyMap()
        private set

    @Volatile
    var version = 0
        private set

    @Synchronized
    fun put(mediaId: String, envelope: Envelope) {
        envelopes = envelopes + (mediaId to envelope)
        version++
    }

    @Synchronized
    fun remove(mediaId: String) {
        if (mediaId !in envelopes) return
        envelopes = envelopes - mediaId
        version++
    }

    @Synchronized
    fun clear() {
        if (envelopes.isEmpty()) return
        envelopes = emptyMap()
        version++
    }
}
