package uk.gcartee.encore.wear

import kotlinx.coroutines.launch
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.cancel
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.CoroutineScope
import android.content.Context
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.net.Uri
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import uk.gcartee.encore.wearlink.KeptSong

/** A kept song as the player's item; the file is added by the service. */
fun keptItem(context: Context, song: KeptSong): MediaItem = MediaItem.Builder()
    .setMediaId(song.key)
    .setUri(Uri.fromFile(KeptStore.audio(context, song.key)))
    .setMediaMetadata(MediaMetadata.Builder().setTitle(song.title).setArtist(song.artist).setAlbumTitle(song.album).build())
    .build()

/** Music goes to headphones or a speaker you connected, never to the watch's own speaker. */
fun headphonesConnected(context: Context): Boolean {
    val audio = context.getSystemService(AudioManager::class.java) ?: return false
    return audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS).any { isHeadphones(it.type) }
}

fun isHeadphones(type: Int): Boolean = type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
    type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
    type == AudioDeviceInfo.TYPE_BLE_SPEAKER ||
    type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
    type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
    type == AudioDeviceInfo.TYPE_USB_HEADSET

/**
 * ADR android-0017: the watch's own player for the songs kept on it, for a run without the
 * phone. It plays local files only: no network and no sign-in. Each play goes to the phone
 * afterwards (ADR android-0018), which writes it into the history.
 */
class KeptPlayerService : MediaSessionService() {
    private var session: MediaSession? = null
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    @OptIn(UnstableApi::class)
    override fun onCreate() {
        super.onCreate()
        val player = ExoPlayer.Builder(this)
            .setAudioAttributes(
                AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build(),
                true,
            )
            // Headphones taken off: pause, never carry on aloud.
            .setHandleAudioBecomingNoisy(true)
            .setWakeMode(C.WAKE_MODE_LOCAL)
            .setSeekBackIncrementMs(SEEK_MS)
            .setSeekForwardIncrementMs(SEEK_MS)
            .build()
        // ADR android-0018: what is played here reaches the phone's history.
        player.addListener(PlayRecorder(player, PlayTracker { PlaysOut.send(applicationContext, it) }))
        player.addListener(object : Player.Listener {
            override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
                if (playWhenReady && !headphonesConnected(this@KeptPlayerService)) player.pause()
            }
        })
        // A song deleted here (or with its profile) leaves what is playing.
        scope.launch {
            KeptStore.songs.drop(1).collect {
                for (i in player.mediaItemCount - 1 downTo 0) {
                    if (!KeptStore.audio(this@KeptPlayerService, player.getMediaItemAt(i).mediaId).isFile) player.removeMediaItem(i)
                }
            }
        }
        session = MediaSession.Builder(this, player)
            .setCallback(object : MediaSession.Callback {
                // A controller's items come without their files: only kept songs get one.
                override fun onAddMediaItems(
                    mediaSession: MediaSession,
                    controller: MediaSession.ControllerInfo,
                    mediaItems: MutableList<MediaItem>,
                ): ListenableFuture<MutableList<MediaItem>> {
                    val kept = KeptStore.read(java.io.File(filesDir, "kept")).associateBy { it.key }
                    val items = mediaItems.mapNotNull { item -> kept[item.mediaId]?.let { keptItem(this@KeptPlayerService, it) } }
                    return Futures.immediateFuture(items.toMutableList())
                }
            })
            .build()
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? = session

    override fun onDestroy() {
        scope.cancel()
        session?.run {
            // Stopping first closes the play that is open.
            player.stop()
            player.clearMediaItems()
            player.release()
            release()
        }
        session = null
        super.onDestroy()
    }
}

private const val SEEK_MS = 10_000L
