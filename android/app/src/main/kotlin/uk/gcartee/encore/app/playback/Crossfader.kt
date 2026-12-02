package uk.gcartee.encore.app.playback

import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import kotlin.math.abs
import uk.gcartee.encore.app.playback.audio.AudioEffects
import uk.gcartee.encore.app.playback.audio.EncoreAudioProcessor
import uk.gcartee.encore.app.playback.audio.FadeIn
import uk.gcartee.encore.app.playback.audio.Gate
import uk.gcartee.encore.app.playback.audio.HandOff
import uk.gcartee.encore.app.playback.audio.TailOut

/** A short-lived second player for the end of the song that is fading out, with its own audio step. */
@OptIn(UnstableApi::class)
class TailPlayer(val player: ExoPlayer, val effects: EncoreAudioProcessor)

/**
 * Crossfade (ADR android-0011). This device's player and the session, the play log, the queue,
 * the notification, the car and the widgets stay exactly as they are: at the fade, the song
 * simply finishes a few seconds early and the next one (already loaded behind it) starts, fading
 * in. A helper player that nothing else knows about plays the end of the old song, fading out,
 * and is thrown away.
 *
 * The join is made inaudible like this. The helper starts the old song 5 s early, silent, and is
 * lined up with this device's player by their positions (re-seeked until close
 * enough: [CrossfadeRules.align]). Then both
 * players' audio steps ([EncoreAudioProcessor]) swap the same music over a 40 ms ramp at the same
 * point in the song, by position, to the sample. This device's player is then silent, and moves
 * to the next song a moment later without a sound. Anything that can't be lined up in time
 * (a slow device, the song not readable without asking the server again) leaves the song to end
 * as it would without crossfade.
 *
 * Any pause, seek, skip, queue jump, handoff or move to a TV during a crossfade ends it: the helper
 * fades out in 200 ms and the song on this device comes up to full over 100 ms. Main thread.
 */
@OptIn(UnstableApi::class)
internal class Crossfader(
    private val main: ExoPlayer,
    private val mainEffects: EncoreAudioProcessor,
    private val newTail: () -> TailPlayer,
    private val host: Host,
) {
    interface Host {
        /** The facts for this song and the next, or null when they can't be had now. */
        fun facts(durationMs: Long, positionMs: Long): CrossfadeRules.Facts?

        /** A copy of the current song the helper can read without asking the server for anything new; null if none. */
        fun tailItem(): MediaItem?

        /** The media id of the item loaded behind the current one ([strict]: only if it's the song the core will play next). */
        fun nextMediaId(strict: Boolean): String?

        /** Finish the current song now (it is fading out on the helper) and start the next one. */
        fun switchToNext(fadeMs: Long): Boolean
    }

    private enum class Phase { IDLE, PREPARED, ALIGNING, COMMITTED, FADING }

    private val handler = Handler(Looper.getMainLooper())
    private val stepper = Runnable { step() }
    private var phase = Phase.IDLE
    private var tail: TailPlayer? = null
    private var mediaId: String? = null
    private var switchAtMs = 0L
    private var fadeMs = 0L
    private var tailHandOverMs = 0L
    private var mainGate: Gate? = null
    private var tailGate: Gate? = null
    private var steppedAt = 0L
    private var leadMs = 0L
    private var tries = 0
    /** What the helper's start and each seek cost, ms (how far behind it came up). */
    private val costs = mutableListOf<Long>()
    /** Readings of the helper's offset since its last start or seek; the median counts. */
    private val readings = mutableListOf<Long>()
    private var fadeEndsAt = 0L

    /** A song this didn't manage to crossfade: left to end by itself this time. */
    private var givenUp: String? = null

    /** The song whose "why not" has been said already (it is judged every second). */
    private var saidFor: String? = null

    /** Settings says what happened to this crossfade (AudioEffects.crossfadeNote). */
    private fun say(text: String) {
        AudioEffects.noteCrossfade(text)
    }

    private fun sayOnce(id: String, text: String) {
        if (saidFor == id) return
        saidFor = id
        say(text)
    }

    /** Crossfades that reached the next song (tests read it). */
    var completed = 0
        private set

    /** A crossfade is being prepared or is playing. */
    val busy: Boolean get() = phase != Phase.IDLE

    /** During a crossfade the helper plays at this device's player volume. */
    fun followVolume(volume: Float) {
        if (phase == Phase.COMMITTED || phase == Phase.FADING) tail?.player?.volume = volume
    }

    /** Each second from CorePlayback's tick, and after its own steps. */
    fun tick() {
        if (phase == Phase.IDLE) maybePrepare() else step()
    }

    private fun maybePrepare() {
        val choice = AudioEffects.crossfade.value
        if (!choice.on) return
        val id = main.currentMediaItem?.mediaId ?: return
        if (id == givenUp) return
        if (!main.playWhenReady || main.playbackState != Player.STATE_READY) return
        val duration = main.duration
        if (duration == C.TIME_UNSET || duration <= 0) return
        val position = main.currentPosition
        // Not near the end yet: nothing to ask the core.
        if (duration - choice.seconds * 1_000L - position > PREPARE_AHEAD_MS) return
        val facts = host.facts(duration, position) ?: return
        val fade = CrossfadeRules.fadeMs(facts)
        if (fade <= 0) {
            CrossfadeRules.whyNot(facts)?.let { sayOnce(id, it) }
            return
        }
        val switchAt = duration - fade
        val toSwitch = switchAt - position
        if (toSwitch > PREPARE_AHEAD_MS) return
        if (toSwitch < START_AHEAD_MS + SETUP_MS) {
            // Seeked into the last seconds: this time it ends by itself.
            say("No crossfade: you jumped too close to the end of the song.")
            givenUp = id
            return
        }
        if (host.nextMediaId(strict = true) == null) return
        if (!mainEffects.tracking(id)) {
            Log.i(TAG, "no crossfade: this song's audio isn't one the app's audio step handles")
            say("No crossfade: this song's sound format can't be faded.")
            givenUp = id
            return
        }
        val item = host.tailItem()
        if (item == null) {
            Log.i(TAG, "no crossfade: the song isn't whole on the device, and reading it again would ask the server")
            say("No crossfade: the song isn't whole on this phone. Download it, or let it load completely first.")
            givenUp = id
            return
        }
        val t = runCatching(newTail).getOrElse {
            say("No crossfade: the phone couldn't start the second player.")
            givenUp = id
            return
        }
        // Silent until it is lined up: its own audio step keeps it silent too until the hand-over.
        t.player.volume = 0f
        t.player.setMediaItem(item, switchAt - START_AHEAD_MS)
        t.player.prepare()
        t.player.playWhenReady = false
        val mg = Gate()
        val tg = Gate()
        mainEffects.fades.put(id, HandOff(switchAt * 1_000, OVERLAP_US, duration * 1_000, mg))
        t.effects.fades.put(item.mediaId, TailOut(OVERLAP_US, fade * 1_000, tg))
        tail = t
        mediaId = id
        switchAtMs = switchAt
        fadeMs = fade
        mainGate = mg
        tailGate = tg
        leadMs = 0
        tries = 0
        costs.clear()
        phase = Phase.PREPARED
        Log.i(TAG, "crossfade of $fade ms prepared")
        schedule(untilMain(switchAt - START_AHEAD_MS))
    }

    private fun step() {
        handler.removeCallbacks(stepper)
        val id = mediaId ?: return
        val t = tail ?: return
        if (phase != Phase.FADING && main.currentMediaItem?.mediaId != id) {
            cancel("the song changed")
            return
        }
        when (phase) {
            Phase.IDLE -> Unit
            Phase.PREPARED -> start(id, t)
            Phase.ALIGNING -> align(id, t)
            Phase.COMMITTED -> switchOver()
            Phase.FADING -> fading(id, t)
        }
    }

    private fun start(id: String, t: TailPlayer) {
        val pos = main.currentPosition
        val startAt = switchAtMs - START_AHEAD_MS
        if (pos < startAt) {
            schedule(untilMain(startAt))
            return
        }
        if (pos > switchAtMs - COMMIT_BY_MS - SETTLE_MS) {
            fail("the helper player wasn't ready in time")
            return
        }
        val ready = t.player.playbackState == Player.STATE_READY && t.player.isCurrentMediaItemSeekable && t.effects.tracking(id)
        if (!ready) {
            if (t.player.playerError != null) fail("the helper player couldn't open the song") else schedule(POLL_MS)
            return
        }
        if (abs(t.player.currentPosition - pos) > START_OK_MS) t.player.seekTo(pos)
        t.player.play()
        readings.clear()
        steppedAt = SystemClock.elapsedRealtime()
        phase = Phase.ALIGNING
        schedule(SETTLE_MS)
    }

    private fun align(id: String, t: TailPlayer) {
        val pos = main.currentPosition
        val deadline = switchAtMs - COMMIT_BY_MS
        if (pos >= deadline) {
            fail("the players couldn't be lined up in time")
            return
        }
        if (SystemClock.elapsedRealtime() - steppedAt < SETTLE_MS || !t.player.isPlaying || !t.effects.tracking(id)) {
            if (t.player.playerError != null) fail("the helper player stopped") else schedule(POLL_MS)
            return
        }
        // Positive: the helper plays later music than this player, at the same moment. One
        // reading can be off by a frame of the audio clock: the median of a few counts.
        readings += t.player.currentPosition - pos
        if (readings.size < READINGS) {
            schedule(READING_GAP_MS)
            return
        }
        val delta = readings.sorted()[readings.size / 2]
        readings.clear()
        val timeForAnother = pos + SETTLE_MS + READINGS * READING_GAP_MS + POLL_MS < deadline
        // This start or seek cost what it was sent ahead by, less where it came up.
        costs += leadMs - delta
        val next = CrossfadeRules.align(delta, tries, timeForAnother)
        if (next == CrossfadeRules.Align.RESEEK) {
            // It starts late by about the usual cost: seek that much ahead of here.
            leadMs = CrossfadeRules.leadMs(costs)
            tries++
            Log.i(TAG, "lining up: the helper is $delta ms off; seeking it $leadMs ms ahead")
            t.player.seekTo(pos + leadMs)
            steppedAt = SystemClock.elapsedRealtime()
            schedule(SETTLE_MS)
            return
        }
        if (next == CrossfadeRules.Align.GIVE_UP) {
            fail("the players stayed $delta ms apart")
            return
        }
        commit(t, delta)
    }

    /** Both gates go, the helper's first, so neither player can be left silent with the other not taking over. */
    private fun commit(t: TailPlayer, delta: Long) {
        val tailAt = switchAtMs + delta
        val processed = t.effects.processedUs
        if (processed != C.TIME_UNSET && processed >= tailAt * 1_000 - OVERLAP_US - COMMIT_MARGIN_US) {
            fail("the helper's audio was already past the join")
            return
        }
        val tg = tailGate ?: return
        val mg = mainGate ?: return
        if (!tg.commit(tailAt * 1_000)) {
            fail("the helper's gate closed")
            return
        }
        if (!mg.commit(switchAtMs * 1_000)) {
            fail("this player's audio was already past the join")
            return
        }
        t.player.volume = main.volume
        tailHandOverMs = tailAt
        phase = Phase.COMMITTED
        Log.i(TAG, "crossfade committed: the players are $delta ms apart after $tries re-seeks")
        schedule(untilMain(switchAtMs + SWITCH_AFTER_MS))
    }

    private fun switchOver() {
        val pos = main.currentPosition
        val at = switchAtMs + SWITCH_AFTER_MS
        if (pos < at) {
            schedule(untilMain(at))
            return
        }
        // This player is silent on the old song now; the next one comes in from silence.
        host.nextMediaId(strict = false)?.let { mainEffects.fades.put(it, FadeIn(fadeMs * 1_000)) }
        phase = Phase.FADING
        fadeEndsAt = SystemClock.elapsedRealtime() + fadeMs + FADE_GRACE_MS
        if (host.switchToNext(fadeMs)) {
            // The seek to the next song is on its way, and flushes what this player still holds
            // of the old one; its curve goes now, so it can never apply to the next song's audio.
            mediaId?.let(mainEffects.fades::remove)
            completed++
            Log.i(TAG, "crossfade: the next song is fading in")
            say("Faded over ${(fadeMs + 500) / 1000} s into the next song.")
        } else {
            // The old song stays silent here to its end; the helper still plays its fade.
            Log.w(TAG, "crossfade: the next song couldn't start; the old one ends by itself")
        }
        schedule(POLL_MS)
    }

    private fun fading(id: String, t: TailPlayer) {
        // The old song's curve is no longer needed once this player has moved on from it.
        if (mainEffects.streamMediaId != id && main.currentMediaItem?.mediaId != id) mainEffects.fades.remove(id)
        val done = t.player.playbackState == Player.STATE_ENDED ||
            t.player.playerError != null ||
            t.player.currentPosition >= tailHandOverMs + fadeMs + END_SLACK_MS ||
            SystemClock.elapsedRealtime() > fadeEndsAt
        if (done) finish() else schedule(FADE_POLL_MS)
    }

    /** A pause, seek, skip or anything that changes the song: the crossfade ends at once. */
    fun cancel(reason: String) {
        if (phase == Phase.IDLE) return
        Log.i(TAG, "crossfade stopped: $reason")
        say("The crossfade stopped early: $reason.")
        end(fadeTail = true)
    }

    /** Didn't work out: this song ends by itself, as without crossfade. */
    private fun fail(reason: String) {
        Log.i(TAG, "no crossfade this time: $reason")
        say("No crossfade this time: the two copies of the song couldn't be lined up in time (the phone was busy).")
        givenUp = mediaId
        end(fadeTail = true)
    }

    private fun finish() {
        end(fadeTail = false)
    }

    private fun end(fadeTail: Boolean) {
        handler.removeCallbacks(stepper)
        mainGate?.cancel()
        tailGate?.cancel()
        mainEffects.fades.clear()
        tail?.let { release(it, fadeTail) }
        tail = null
        mediaId = null
        mainGate = null
        tailGate = null
        phase = Phase.IDLE
    }

    /** Lets the helper go: faded out over 200 ms first if it may still be heard. */
    private fun release(t: TailPlayer, fade: Boolean) {
        val from = t.player.volume
        if (!fade || from <= 0f || !t.player.isPlaying) {
            t.player.release()
            return
        }
        var stepIndex = 0
        val down = object : Runnable {
            override fun run() {
                stepIndex++
                if (stepIndex >= RELEASE_STEPS) {
                    t.player.release()
                    return
                }
                t.player.volume = from * (1f - stepIndex.toFloat() / RELEASE_STEPS)
                handler.postDelayed(this, RELEASE_MS / RELEASE_STEPS)
            }
        }
        handler.post(down)
    }

    /** The service stops: nothing may be left running. */
    fun release() {
        end(fadeTail = false)
    }

    private fun schedule(delayMs: Long) {
        handler.removeCallbacks(stepper)
        handler.postDelayed(stepper, delayMs.coerceIn(MIN_DELAY_MS, MAX_DELAY_MS))
    }

    /** How long until this device's player reaches [positionMs] (re-checked then). */
    private fun untilMain(positionMs: Long): Long {
        val speed = main.playbackParameters.speed.takeIf { it > 0f } ?: 1f
        return ((positionMs - main.currentPosition) / speed).toLong()
    }

    private companion object {
        const val TAG = "Crossfade"
        /** The helper is made this long before the fade. */
        const val PREPARE_AHEAD_MS = 7_000L
        /** It starts playing (silently) this long before the fade. */
        const val START_AHEAD_MS = 5_000L
        /** Time it needs to get ready, at the least. */
        const val SETUP_MS = 600L
        /** The gates must be decided this long before the join (the audio runs up to about a second ahead of what is heard). */
        const val COMMIT_BY_MS = 1_900L
        /** After a start or a seek, the helper's position settles for this long before it is read. */
        const val SETTLE_MS = 450L
        /** The helper is only moved before it starts if it is further off than this. */
        const val START_OK_MS = 25L
        const val READINGS = 5
        const val READING_GAP_MS = 30L
        /** The join's ramp. */
        const val OVERLAP_US = 40_000L
        const val COMMIT_MARGIN_US = 50_000L
        /** This player moves to the next song this long after the join, when it is silent. */
        const val SWITCH_AFTER_MS = 80L
        const val POLL_MS = 50L
        const val FADE_POLL_MS = 250L
        const val END_SLACK_MS = 150L
        const val FADE_GRACE_MS = 2_000L
        const val RELEASE_MS = 200L
        const val RELEASE_STEPS = 8
        const val MIN_DELAY_MS = 10L
        const val MAX_DELAY_MS = 1_000L
    }
}
