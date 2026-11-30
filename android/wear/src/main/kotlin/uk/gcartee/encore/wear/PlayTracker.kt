package uk.gcartee.encore.wear

import android.content.Context
import android.os.SystemClock
import android.util.Log
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import com.google.android.gms.wearable.PutDataMapRequest
import com.google.android.gms.wearable.Wearable
import java.util.TimeZone
import uk.gcartee.encore.wearlink.WatchPlay
import uk.gcartee.encore.wearlink.WatchPlayCodec
import uk.gcartee.encore.wearlink.WearGms

/** The wall clock, a steady one, and the zone, so a test can set them. */
interface PlayClock {
    fun utcMs(): Long
    fun steadyMs(): Long
    fun offsetMinutes(atUtcMs: Long): Int
}

private object DeviceClock : PlayClock {
    override fun utcMs() = System.currentTimeMillis()
    override fun steadyMs() = SystemClock.elapsedRealtime()
    override fun offsetMinutes(atUtcMs: Long) = TimeZone.getDefault().getOffset(atUtcMs) / 60_000
}

/**
 * ADR android-0018: one play at a time. It starts when a song first sounds, counts only the
 * time it sounds, and is handed to [out] when the song gives way to another or stops. A song
 * heard for less than a second leaves nothing.
 */
class PlayTracker(private val clock: PlayClock = DeviceClock, private val out: (WatchPlay) -> Unit) {
    private var key: String? = null
    private var startedUtcMs = 0L
    private var heardMs = 0L
    private var soundingSince: Long? = null

    /** The player sounds [song] now, or (with [sounding] false) has fallen silent. */
    fun sounding(song: String?, sounding: Boolean) {
        val now = clock.steadyMs()
        soundingSince?.let { heardMs += now - it }
        soundingSince = null
        if (!sounding || song == null) return
        if (key != song) {
            key = song
            startedUtcMs = clock.utcMs()
            heardMs = 0
        }
        soundingSince = now
    }

    /** The open play ended this way. */
    fun close(end: WatchPlay.Ending) {
        sounding(null, false)
        val song = key ?: return
        key = null
        if (heardMs >= LEAST_MS) out(WatchPlay(song, startedUtcMs, clock.offsetMinutes(startedUtcMs), heardMs, end))
        heardMs = 0
    }

    private companion object {
        const val LEAST_MS = 1_000L
    }
}

/** Tells [tracker] what the watch's player does. */
class PlayRecorder(private val player: Player, private val tracker: PlayTracker) : Player.Listener {
    override fun onIsPlayingChanged(isPlaying: Boolean) {
        tracker.sounding(player.currentMediaItem?.mediaId, isPlaying)
    }

    override fun onMediaItemTransition(mediaItem: MediaItem?, reason: Int) {
        tracker.close(
            when (reason) {
                Player.MEDIA_ITEM_TRANSITION_REASON_AUTO, Player.MEDIA_ITEM_TRANSITION_REASON_REPEAT -> WatchPlay.Ending.FINISHED
                Player.MEDIA_ITEM_TRANSITION_REASON_SEEK -> WatchPlay.Ending.SKIPPED
                else -> WatchPlay.Ending.STOPPED
            },
        )
        // Gapless: the next song is already sounding.
        if (player.isPlaying) tracker.sounding(mediaItem?.mediaId, true)
    }

    override fun onPlaybackStateChanged(playbackState: Int) {
        when (playbackState) {
            Player.STATE_ENDED -> tracker.close(WatchPlay.Ending.FINISHED)
            Player.STATE_IDLE -> tracker.close(WatchPlay.Ending.STOPPED)
            else -> Unit
        }
    }
}

/**
 * Sends a play to the phone as a DataItem: Google Play services keeps it and delivers it
 * when the phone is next in reach, even if neither app is running. The phone deletes it.
 */
object PlaysOut {
    private const val TAG = "PlaysOut"

    fun send(context: Context, play: WatchPlay) {
        if (!WearGms.available(context)) return
        runCatching {
            val request = PutDataMapRequest.create(play.path)
            WearGms.put(request.dataMap, WatchPlayCodec.encode(play))
            request.setUrgent()
            Wearable.getDataClient(context).putDataItem(request.asPutDataRequest())
                .addOnFailureListener { Log.w(TAG, "Couldn't hand a play on: ${it.javaClass.simpleName}") }
        }.onFailure { Log.w(TAG, "Couldn't hand a play on: ${it.javaClass.simpleName}") }
    }
}
