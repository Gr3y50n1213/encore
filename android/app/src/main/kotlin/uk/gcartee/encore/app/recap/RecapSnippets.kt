package uk.gcartee.encore.app.recap

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import uk.gcartee.encore.app.core.CoreHost

/** Which song a screen plays, and where the document says to start it (null: the fallback). */
data class SnippetAsk(val songKey: String, val startMs: Long?)

/** What the story's sound is doing, for the snippet card, the rows and tests. */
enum class SnippetState { SILENT, PLAYING, OFFLINE, GONE }

object SnippetRules {
    /**
     * The song a screen plays by itself (board 39, item 5): the first of "Your songs", and
     * a song of the top artist and of the top album when one is known ([artistSong],
     * [albumSong]). The other screens are quiet.
     */
    fun ask(page: RecapPage, artistSong: String?, albumSong: String?): SnippetAsk? = when (page) {
        is RecapPage.Artist -> artistSong?.let { SnippetAsk(it, null) }
        is RecapPage.Songs -> page.top.firstOrNull()?.let { SnippetAsk(it.key, page.snippetStartMs) }
        is RecapPage.Album -> albumSong?.let { SnippetAsk(it, null) }
        else -> null
    }

    /** The document's start when it gives one inside the song, else the core's 30 %. */
    fun startMs(ask: SnippetAsk, fallbackMs: Long, durationMs: Long): Long {
        val wanted = ask.startMs?.takeIf { it >= 0 && (durationMs <= 0 || it < durationMs) } ?: fallbackMs
        return wanted.coerceAtLeast(0)
    }

    /** The volume [elapsedMs] into a snippet of [lengthMs]: faded in and out over [fadeMs]. */
    fun volume(elapsedMs: Long, lengthMs: Long, fadeMs: Long): Float {
        if (fadeMs <= 0) return if (elapsedMs < lengthMs) 1f else 0f
        val up = elapsedMs.toFloat() / fadeMs
        val down = (lengthMs - elapsedMs).toFloat() / fadeMs
        return minOf(1f, up, down).coerceAtLeast(0f)
    }
}

/**
 * The story's own small player: 12 s of a screen's song with a 400 ms fade in and out. It is
 * apart from the app's player, so a snippet is never a play in the history. It takes audio
 * focus for a short while only, so music that was playing pauses and comes back by itself.
 * Used from the main thread.
 */
@androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
class RecapSnippets(private val host: CoreHost) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val audio = host.context.getSystemService(AudioManager::class.java)
    private var job: Job? = null
    private var current: ExoPlayer? = null
    private var currentAsk: SnippetAsk? = null
    private var volume = 0f
    private var paused = false
    private var fadeMs = 400L
    private var focused = false

    private val _state = MutableStateFlow(SnippetState.SILENT)
    val state: StateFlow<SnippetState> = _state.asStateFlow()

    private val _progress = MutableStateFlow(0f)
    /** How far through the snippet's 12 s the sound is, 0 to 1. */
    val progress: StateFlow<Float> = _progress.asStateFlow()

    private val focus = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
        .setAudioAttributes(
            AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build(),
        )
        .setOnAudioFocusChangeListener { change -> if (change < 0) lostFocus() }
        .build()

    /**
     * Plays [ask]'s snippet, or fades to silence when null (a screen with no song). Asking
     * again for a snippet that has finished plays it again.
     */
    fun show(ask: SnippetAsk?) {
        if (ask != null && ask == currentAsk) return
        silence(keepFocus = ask != null)
        if (ask == null) return
        currentAsk = ask
        job = scope.launch {
            val found = withContext(Dispatchers.IO) {
                runCatching {
                    val song = host.core.recapSongs(listOf(ask.songKey)).firstOrNull()
                    val s = song?.song
                    val info = if (s != null && song.playableNow) host.core.streamFor(s.id, host.network()) else null
                    song to info
                }.getOrNull()
            }
            val song = found?.first
            val info = found?.second
            val entry = song?.song
            if (song == null || entry == null || info == null) {
                _state.value = if (entry == null) SnippetState.GONE else SnippetState.OFFLINE
                abandon()
                return@launch
            }
            if (!focused) focused = audio.requestAudioFocus(focus) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
            if (!focused) return@launch
            val http = DefaultHttpDataSource.Factory()
                .setAllowCrossProtocolRedirects(false)
                .setDefaultRequestProperties(info.headers.associate { it.name to it.value })
            val player = ExoPlayer.Builder(host.context)
                .setMediaSourceFactory(DefaultMediaSourceFactory(DefaultDataSource.Factory(host.context, http)))
                .build()
            current = player
            player.addListener(object : Player.Listener {
                override fun onPlayerError(error: PlaybackException) {
                    if (current === player) silence(keepFocus = false)
                }
            })
            // The focus is this class's own (a short one), so the player asks for none.
            player.setAudioAttributes(
                androidx.media3.common.AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build(),
                false,
            )
            player.volume = 0f
            player.setMediaItem(MediaItem.fromUri(info.url), SnippetRules.startMs(ask, song.fallbackStartMs, entry.durationMs.toLong()))
            player.playWhenReady = !paused
            player.prepare()
            fadeMs = song.crossfadeMs.toLong()
            val length = song.snippetMs.toLong()
            var elapsed = 0L
            while (elapsed < length && player.playbackState != Player.STATE_ENDED) {
                delay(STEP_MS)
                if (player.isPlaying) {
                    elapsed += STEP_MS
                    volume = SnippetRules.volume(elapsed, length, fadeMs)
                    player.volume = volume
                    _state.value = SnippetState.PLAYING
                    _progress.value = (elapsed.toFloat() / length).coerceIn(0f, 1f)
                }
            }
            release()
            abandon()
            currentAsk = null
            _progress.value = 0f
            _state.value = SnippetState.SILENT
        }
    }

    /** A finger held down, Pause, the app in the background. */
    fun setPaused(value: Boolean) {
        paused = value
        current?.playWhenReady = !value
    }

    /** Something else (a call, another app) took the sound: stop and leave it to them. */
    private fun lostFocus() {
        job?.cancel()
        release()
        abandon()
        currentAsk = null
        _state.value = SnippetState.SILENT
    }

    /** The old snippet fades out by itself while the next one starts. */
    private fun silence(keepFocus: Boolean) {
        job?.cancel()
        job = null
        currentAsk = null
        _progress.value = 0f
        _state.value = SnippetState.SILENT
        val old = current
        current = null
        if (old == null) {
            if (!keepFocus) abandon()
            return
        }
        val from = volume
        volume = 0f
        scope.launch {
            try {
                var t = 0L
                while (old.isPlaying && t < fadeMs) {
                    delay(STEP_MS)
                    t += STEP_MS
                    old.volume = from * (1f - t.toFloat() / fadeMs).coerceAtLeast(0f)
                }
            } finally {
                old.release()
                // The next card may have taken the sound over meanwhile.
                if (!keepFocus && current == null && currentAsk == null) abandon()
            }
        }
    }

    private fun release() {
        current?.release()
        current = null
        volume = 0f
    }

    private fun abandon() {
        if (focused) audio.abandonAudioFocusRequest(focus)
        focused = false
    }

    /** The story closed: stop at once and give the sound back. */
    fun close() {
        job?.cancel()
        release()
        currentAsk = null
        _state.value = SnippetState.SILENT
        // Cancelling releases any player still fading out.
        scope.cancel()
        abandon()
    }

    private companion object {
        const val STEP_MS = 40L
    }
}

/** The Sound button, remembered on this device (board 39, item 5; it doesn't sync). */
object RecapSound {
    private fun prefs(context: Context) = context.getSharedPreferences("recap-sound", Context.MODE_PRIVATE)

    fun on(context: Context): Boolean = prefs(context).getBoolean("on", true)

    fun set(context: Context, on: Boolean) = prefs(context).edit().putBoolean("on", on).apply()
}
