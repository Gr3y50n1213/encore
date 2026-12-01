package uk.gcartee.encore.app.playback

import android.app.PendingIntent
import android.content.Intent
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.ForwardingPlayer
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.DataSourceBitmapLoader
import androidx.media3.datasource.ResolvingDataSource
import androidx.media3.datasource.TransferListener
import androidx.media3.datasource.cache.CacheDataSource
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.util.EventLogger
import androidx.media3.extractor.DefaultExtractorsFactory
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.session.MediaLibraryService
import androidx.media3.session.MediaSession
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.Dispatchers
import uk.gcartee.encore.app.MainActivity
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.playback.audio.AudioEffects
import uk.gcartee.encore.app.playback.audio.EncoreAudioProcessor
import uk.gcartee.encore.app.playback.tv.DataSourceSong
import uk.gcartee.encore.app.playback.tv.PhoneRelay
import uk.gcartee.encore.app.playback.tv.TvOutput
import uk.gcartee.encore.app.playback.tv.TvState
import uk.gcartee.encore.app.playback.tv.parseTvAdd
import uk.gcartee.encore.app.playback.tv.queueMove
import uk.gcartee.encore.app.playback.tv.tvMode
import uk.gcartee.encore.core.ListeningMode
import uk.gcartee.encore.core.RepeatMode
import uk.gcartee.encore.app.playback.tv.TvTarget
import uk.gcartee.encore.core.StreamInfo
import kotlinx.coroutines.launch
import uk.gcartee.encore.core.SkipOrigin
import uk.gcartee.encore.core.appName
import kotlinx.coroutines.runBlocking
import uk.gcartee.encore.app.playback.tv.detailsSource
import uk.gcartee.encore.app.playback.tv.queueFrom
import uk.gcartee.encore.app.playback.tv.tvDetails
import uk.gcartee.encore.app.playback.tv.tvLines

/**
 * Background playback (plan section 8): a Media3 library session service of type
 * mediaPlayback. The session gives the notification, the lock screen player, headset
 * and Bluetooth buttons, and Android Auto's browse lists and voice (Phase 8,
 * AutoLibrary); every Next and Previous from them goes through the core with its
 * origin, exactly like the app's own buttons (board 42, rule 15).
 */
@OptIn(UnstableApi::class)
class PlaybackService : MediaLibraryService() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var session: MediaLibrarySession? = null
    private var playback: CorePlayback? = null
    private var exo: ExoPlayer? = null
    /** Request headers by URL: stream and artwork URLs need the server's auth header. */
    private val headers = ConcurrentHashMap<String, Map<String, String>>()
    /** The relay reads songs as the player does: headers, the rolling cache, downloads (ADR android-0007). */
    private val relaySource: DataSource.Factory by lazy { dataSourceFactory() }
    /** Grants the playing song's cover to the car, Bluetooth and the system's media controls. */
    private val coverGrants = object : Player.Listener {
        override fun onMediaMetadataChanged(mediaMetadata: MediaMetadata) {
            val art = mediaMetadata.artworkUri ?: return
            if (art.scheme != "content") return
            val readers = COVER_READERS + session?.connectedControllers.orEmpty().map { it.packageName }
            readers.forEach { ArtworkProvider.grant(this@PlaybackService, it, art) }
        }
    }


    override fun onCreate() {
        super.onCreate()
        val host = CoreHost.get(this)
        // Started by the car or Bluetooth with the app closed: the last profile.
        host.ensureProfile()
        val dataSource = dataSourceFactory()
        // ADR android-0011: the equalizer and crossfade settings, before the first player.
        AudioEffects.load(this)
        PlaybackPrefs.load(this)
        val effects = EncoreAudioProcessor()
        val exo = ExoPlayer.Builder(this, renderers(effects))
            .setMediaSourceFactory(DefaultMediaSourceFactory(dataSource, extractors()).setLoadErrorHandlingPolicy(PatientRetries()))
            .setLoadControl(wholeSongLoadControl())
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(C.USAGE_MEDIA)
                    .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
                    .build(),
                /* handleAudioFocus = */ true,
            )
            .setHandleAudioBecomingNoisy(PlaybackPrefs.choice.value.pauseOnUnplug)
            .setWakeMode(C.WAKE_MODE_NETWORK)
            .build()
        this.exo = exo
        // Board 17: "Pause when headphones unplug", changed at once.
        scope.launch { PlaybackPrefs.choice.collect { exo.setHandleAudioBecomingNoisy(it.pauseOnUnplug) } }
        // Debug builds (and CI's emulators) log every player event: no addresses, no titles.
        if (applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE != 0) {
            exo.addAnalyticsListener(EventLogger("EncorePlayer"))
        }
        val core = CorePlayback(host, exo, headers, scope, { key -> RollingCache.isWhole(this, key) }, AudioManagerVolume(this), effects, ::tailPlayer).also { it.start() }
        playback = core
        PlaybackHub.attach(core)

        val sessionPlayer = sessionPlayer(exo, core)

        session = MediaLibrarySession.Builder(this, sessionPlayer, AutoLibrary(this, host, scope) { playback })
            .setSessionActivity(
                PendingIntent.getActivity(
                    this,
                    0,
                    Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                ),
            )
            .setBitmapLoader(DataSourceBitmapLoader.Builder(this).setDataSourceFactory(dataSourceFactory(cached = false)).build())
            // Controllers work the position out from the last state and the speed, so Media3's
            // re-send every 3 seconds isn't needed. (It wasn't what made the car's squiggle
            // step: Android Auto redraws that only every 500 ms whatever the app sends,
            // measured on the Desktop Head Unit, 26 November 2026.)
            .setPeriodicPositionUpdateEnabled(false)
            .build()

        // The Like button on the notification, the lock screen and in the car (ADR android-0012).
        session?.let { followLike(host, scope, core.state, it) }

        // The playing song's cover is this app's own address (ArtworkProvider): the car,
        // Bluetooth and the system's media controls read it themselves, so each is allowed
        // to read that one cover, like every controller that is connected.
        exo.addListener(coverGrants)

        // ADR android-0007: Play on a TV. The session's player becomes the TV's, so the lock
        // screen, the notification, Bluetooth buttons and the volume keys drive the TV.
        TvOutput.attach(object : TvOutput.Host {
            override val context: android.content.Context get() = this@PlaybackService

            override fun move(target: TvTarget?, play: Boolean?) {
                switchTo(target) { it.moveTo(target, play); true }
            }

            override fun takeOver(target: TvTarget, state: TvState): Boolean = switchTo(target) { corePlayback ->
                corePlayback.takeOver(target, state.playing) {
                    val shuffled = state.mode == "shuffle" || state.mode == "smart"
                    host.core.takeOverQueue(state.server, state.items, state.at.toUInt(), shuffled)
                    // The mode the TV was in carries on here. A queue the TV mixed already
                    // holds its suggestions, so it is not mixed a second time.
                    state.mode?.let { applyMode(if (it == "smart") "shuffle" else it) }
                }
            }

            /** The TV's one mode button, as this phone's three switches. */
            private fun applyMode(mode: String) {
                val smart = host.core.queue().smartShuffle
                if (mode == "smart") {
                    // Refused with nothing up next: shuffle then stays as it was.
                    if (!smart) runCatching { host.core.smartShuffleUpNext() }
                } else {
                    // From Smart shuffle to Shuffle: off first, so its suggestions go.
                    if (smart) host.core.setShuffle(false)
                    host.core.setShuffle(mode == "shuffle")
                }
                host.core.setRepeat(if (mode == "one") RepeatMode.ONE else RepeatMode.OFF)
                host.core.setAutoplay(mode == "autoplay")
            }

            /** The core's player moves ([move]), then the session's follows it. */
            private fun switchTo(target: TvTarget?, move: (CorePlayback) -> Boolean): Boolean {
                val corePlayback = playback ?: return false
                val local = exo ?: return false
                val before = (session?.player as? ForwardingPlayer)?.wrappedPlayer
                if (!move(corePlayback)) return false
                val now = target?.player ?: local
                if (before != null && before !== local && before !== now) before.removeListener(coverGrants)
                if (now !== local && now !== before) now.addListener(coverGrants)
                session?.player = sessionPlayer(now, corePlayback)
                return true
            }

            override fun hasSong(): Boolean = runCatching { host.core.queue().current != null }.getOrDefault(false)

            override fun songOrigin(songId: Long): String? = runCatching {
                host.core.songOrigins(listOf(songId)).firstOrNull()?.let { "${it.serverId}:${it.itemId}" }
            }.getOrNull()

            override fun songSource(info: StreamInfo, type: String): PhoneRelay.Source =
                DataSourceSong(relaySource, android.net.Uri.parse(info.url), if (info.local) null else info.cacheKey, type)

            override fun playing(): Boolean = session?.player?.playWhenReady == true

            override fun songDetails(uid: Long, songId: Long): PhoneRelay.Source = detailsSource {
                // On the relay's own thread, so the lyrics may be fetched while the TV waits.
                val state = runCatching { host.core.queue() }.getOrNull()
                val queue = state?.let { queueFrom(it, uid) }.orEmpty()
                val mode = state?.let { tvMode(it.repeat == RepeatMode.ONE, it.shuffle, it.autoplayEnabled, it.smartShuffle) }
                val lyrics = runCatching { runBlocking { host.core.lyrics(songId) } }.getOrNull()
                // A TV signed in to this song's server can fetch the queue's songs from it.
                val origins = runCatching { host.core.songOrigins(queue.map { it.songId }) }.getOrDefault(emptyList())
                val server = origins.firstOrNull { it.songId == songId }?.serverId
                val items = origins.filter { it.serverId == server }.associate { it.songId to it.itemId }
                val listener = runCatching {
                    if (host.core.listeningState().mode != ListeningMode.NORMAL) return@runCatching null
                    val source = host.core.song(songId).sourceId
                    host.core.servers().firstOrNull { it.sourceId == source }?.userName
                }.getOrNull()
                tvDetails(queue, tvLines(lyrics), server, items, mode, listener)
            }

            override fun command(command: String) {
                val corePlayback = playback ?: return
                runCatching {
                    when {
                        command == "next" -> corePlayback.next(SkipOrigin.BUTTON)
                        command == "previous" -> corePlayback.previous(SkipOrigin.BUTTON)
                        command.startsWith("jump/") -> {
                            host.core.jumpTo(command.removePrefix("jump/").toLong())
                            corePlayback.playCurrent()
                        }
                        command.startsWith("mode/") -> applyMode(command.removePrefix("mode/"))
                        command.startsWith("remove/") -> host.core.removeFromQueue(command.removePrefix("remove/").toLong())
                        command.startsWith("move/") -> {
                            val (uid, way) = command.removePrefix("move/").split('/')
                            val queue = host.core.queue()
                            queueMove(queue.upNext.map { it.uid }, queue.autoplay.map { it.uid }, uid.toLong(), way == "up")
                                ?.let { host.core.moveInQueue(uid.toLong(), it.toUInt()) }
                        }
                        command.startsWith("add?") -> parseTvAdd(command)?.let { add ->
                            val ids = host.core.songsFromServer(add.server, add.items).map { it.id }
                            if (ids.isNotEmpty()) {
                                if (add.next) host.core.playNext(ids) else host.core.addToUpNext(ids)
                            }
                        }
                        else -> Unit
                    }
                }
            }
        })
        // A handoff to another Encore device ends a TV's session.
        scope.launch {
            host.events.collect { if (it.kind == uk.gcartee.encore.core.EventKind.HANDOFF_CONFIRMED) TvOutput.handedOff() }
        }
    }

    /**
     * The session's view of [player] (ExoPlayer, or a TV's): every Next and Previous from the
     * lock screen, the car and Bluetooth goes through the core with its origin (board 42).
     */
    private fun sessionPlayer(player: Player, core: CorePlayback): Player = object : ForwardingPlayer(player) {
        override fun getAvailableCommands(): Player.Commands =
            super.getAvailableCommands().buildUpon()
                .addAll(
                    Player.COMMAND_SEEK_TO_NEXT,
                    Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM,
                    Player.COMMAND_SEEK_TO_PREVIOUS,
                    Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM,
                )
                .build()

        override fun isCommandAvailable(command: Int): Boolean =
            command in TRANSPORT || super.isCommandAvailable(command)

        override fun seekToNext() = core.next(origin())
        override fun seekToNextMediaItem() = core.next(origin())
        override fun seekToPrevious() = core.previous(origin())
        override fun seekToPreviousMediaItem() = core.previous(origin())
        override fun play() = core.play()

        // The lock screen's, the car's and Bluetooth's seeks go the app's way
        // (CorePlayback.seekTo). The session offers them only when ExoPlayer can seek:
        // for a transcode that's from the second song on, opened from the cache.
        override fun seekTo(positionMs: Long) = core.seekTo(positionMs)
        override fun seekTo(mediaItemIndex: Int, positionMs: Long) {
            if (mediaItemIndex == player.currentMediaItemIndex) core.seekTo(positionMs) else super.seekTo(mediaItemIndex, positionMs)
        }

        // A car or another controller chose something: AutoLibrary has already
        // built the queue in the core; load its current song (never the list).
        override fun setMediaItems(mediaItems: MutableList<MediaItem>) = core.loadCurrent()
        override fun setMediaItems(mediaItems: MutableList<MediaItem>, resetPosition: Boolean) = core.loadCurrent()
        override fun setMediaItems(mediaItems: MutableList<MediaItem>, startIndex: Int, startPositionMs: Long) = core.loadCurrent()
        override fun setMediaItem(mediaItem: MediaItem) = core.loadCurrent()
        override fun setMediaItem(mediaItem: MediaItem, resetPosition: Boolean) = core.loadCurrent()
        override fun setMediaItem(mediaItem: MediaItem, startPositionMs: Long) = core.loadCurrent()
    }

    /** Who sent the transport command being handled, for the skip's origin (board 42, rule 15). */
    private fun origin(): SkipOrigin {
        val s = session ?: return SkipOrigin.LOCK_SCREEN
        val controller = s.controllerForCurrentRequest ?: return SkipOrigin.HEADSET
        return when {
            s.isAutomotiveController(controller) || s.isAutoCompanionController(controller) -> SkipOrigin.CAR
            s.isMediaNotificationController(controller) -> SkipOrigin.LOCK_SCREEN
            controller.packageName == packageName -> SkipOrigin.BUTTON
            else -> SkipOrigin.HEADSET
        }
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaLibrarySession? = session

    // --- Phase 9 (WP6): widget and tile starts (WidgetStarts.kt). Media buttons go on to
    // Media3 as before; the private Start a mix action needs this install's token; every
    // start that names an action reaches startForeground in time, or stops. ---
    private val widgetStarts = WidgetStarts(this) { session?.player }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        widgetStarts.onStart(intent, ::playMixFromWidget)
        return super.onStartCommand(intent, flags, startId)
    }

    /** Start a mix (CORE-API `play_mix`) on the profile already open or the last active one; never another. */
    private fun playMixFromWidget(mixId: String?) {
        val host = CoreHost.get(this)
        if (!host.ensureProfile()) {
            android.util.Log.w(WIDGET_TAG, "Start a mix: no profile opens without the app (locked or none)")
            return
        }
        val ref = if (mixId == null) {
            uk.gcartee.encore.core.MixRef(uk.gcartee.encore.core.MixRefKind.NEXT_UP, null)
        } else {
            uk.gcartee.encore.core.MixRef(uk.gcartee.encore.core.MixRefKind.ID, mixId)
        }
        runCatching { host.core.playMix(ref) }.onFailure {
            // Nothing to start (no mixes yet) or the mix couldn't load: the service stops
            // through WidgetStarts. Logged so a quiet tile can be explained.
            android.util.Log.w(WIDGET_TAG, "Start a mix (${if (mixId == null) "Next up" else "a pinned mix"}) failed: ${it.message}")
            return
        }
        // Media3 shows the notification (and goes into the foreground) only for a session
        // it knows; a controller usually adds it, a private action doesn't.
        session?.let { if (!isSessionAdded(it)) addSession(it) }
        runCatching { playback?.playCurrent() }.onFailure { android.util.Log.w(WIDGET_TAG, "Start a mix: play failed: ${it.message}") }
    }
    // --- End Phase 9 (WP6). ---

    override fun onTaskRemoved(rootIntent: Intent?) {
        // Swiped away from Recents while paused: nothing should keep running.
        val player = session?.player
        if (player == null || !player.playWhenReady || player.mediaItemCount == 0) stopSelf()
    }

    override fun onDestroy() {
        widgetStarts.release() // Phase 9 (WP6)
        PlaybackHub.detach()
        playback?.stop()
        // ADR android-0007: the TV's session (the relay's pass, a Cast session) ends with the service.
        TvOutput.detach()
        session?.release()
        exo?.release()
        exo = null
        session = null
        scope.cancel()
        super.onDestroy()
    }

    /** Constant-bitrate seeking: a song downloaded at a capped quality is a plain AAC (ADTS) file with no index, and seeks by its byte rate. */
    private fun extractors() = DefaultExtractorsFactory().setConstantBitrateSeekingEnabled(true)

    /**
     * ADR android-0011: every player this device plays through has the app's own audio step
     * (the equalizer and the crossfade's curves), its own instance, at the end of ExoPlayer's
     * audio path. Nothing else about the audio path changes.
     */
    private fun renderers(effects: EncoreAudioProcessor) = object : DefaultRenderersFactory(this) {
        override fun buildAudioSink(context: android.content.Context, enableFloatOutput: Boolean, enableAudioTrackPlaybackParams: Boolean): AudioSink =
            DefaultAudioSink.Builder(context)
                .setEnableFloatOutput(enableFloatOutput)
                .setEnableAudioTrackPlaybackParams(enableAudioTrackPlaybackParams)
                .setAudioProcessors(arrayOf<AudioProcessor>(effects))
                .build()
    }

    /** Reads songs the way the player does (headers, the rolling cache, downloads), for the crossfade's helper. */
    private val tailSource: DataSource.Factory by lazy { dataSourceFactory() }

    /**
     * ADR android-0011: the helper that plays the end of a song fading out. It never asks for
     * audio focus (this device's player holds it, and a pause there ends the crossfade) and is
     * never the session's player: the lock screen, the car and the widgets don't know it exists.
     */
    private fun tailPlayer(): TailPlayer {
        val effects = EncoreAudioProcessor()
        val player = ExoPlayer.Builder(this, renderers(effects))
            .setMediaSourceFactory(DefaultMediaSourceFactory(tailSource, extractors()))
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(C.USAGE_MEDIA)
                    .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
                    .build(),
                /* handleAudioFocus = */ false,
            )
            .build()
        return TailPlayer(player, effects)
    }

    /**
     * Read a song through in one go (up to [WHOLE_SONG_MS] or [BUFFER_BYTES]) instead of
     * ExoPlayer's 50 s, then the next one right after it (CorePlayback keeps it loaded).
     * A transcoded stream (a capped quality) can't be resumed: when the player paused
     * reading it, the idle connection was dropped, and each reopen started a new
     * transcode on the server. The owner's Jellyfin got 3-4 per song and crashed killing
     * one (8 November 2026). One read per song also lets the radio sleep sooner. 64 MB
     * holds a CD-quality FLAC and the next song.
     */
    private fun wholeSongLoadControl(): DefaultLoadControl = DefaultLoadControl.Builder()
        .setBufferDurationsMs(
            WHOLE_SONG_MS,
            WHOLE_SONG_MS,
            DefaultLoadControl.DEFAULT_BUFFER_FOR_PLAYBACK_MS,
            DefaultLoadControl.DEFAULT_BUFFER_FOR_PLAYBACK_AFTER_REBUFFER_MS,
        )
        .setTargetBufferBytes(BUFFER_BYTES)
        .setPrioritizeTimeOverSizeThresholds(false)
        .build()

    /**
     * Streams go through the rolling cache (Phase 8), keyed by the core's
     * `cache_key`; a downloaded song is a `file://` and goes straight to the file.
     * [cached] false is for artwork, which the image loaders keep themselves.
     */
    private fun dataSourceFactory(cached: Boolean = true): DataSource.Factory {
        // A busy server can take a while to start a transcode (over a minute, on the owner's
        // PC under load): a short timeout made the player retry, and every retry was another
        // transcode. The read timeout is long; a server that can't be reached still fails
        // fast on the connect timeout.
        val http = DefaultHttpDataSource.Factory()
            .setUserAgent("${appName()} Android")
            .setAllowCrossProtocolRedirects(false)
            .setConnectTimeoutMs(CONNECT_TIMEOUT_MS)
            .setReadTimeoutMs(READ_TIMEOUT_MS)
            // Board 19: each request to a server is counted; what the cache holds isn't one.
            .setTransferListener(ContactListener)
        val limit = runCatching { CoreHost.get(this).core.downloadSettings().cacheLimitBytes.toLong() }
            .getOrDefault(DEFAULT_CACHE_BYTES)
        val network: DataSource.Factory = if (cached && limit > 0) {
            RollingCache.setLimit(this, limit)
            CacheDataSource.Factory()
                .setCache(RollingCache.get(this))
                .setUpstreamDataSourceFactory(http)
                .setFlags(CacheDataSource.FLAG_IGNORE_CACHE_ON_ERROR)
        } else {
            http
        }
        return ResolvingDataSource.Factory(DefaultDataSource.Factory(this, network)) { asked ->
            // ExoPlayer tells the cache to skip a stream whose length is unknown (meant for
            // endless radio). A transcoded song (a capped quality) is one, and it must be
            // kept: it's what makes it seekable and playable offline once whole.
            val spec = if (asked.flags and DataSpec.FLAG_DONT_CACHE_IF_LENGTH_UNKNOWN != 0) {
                asked.buildUpon().setFlags(asked.flags and DataSpec.FLAG_DONT_CACHE_IF_LENGTH_UNKNOWN.inv()).build()
            } else {
                asked
            }
            headers[spec.uri.toString()]?.let(spec::withAdditionalHeaders) ?: spec
        }
    }

    private object ContactListener : TransferListener {
        override fun onTransferInitializing(source: DataSource, dataSpec: DataSpec, isNetwork: Boolean) {
            if (isNetwork) uk.gcartee.encore.app.core.Contacted.note(dataSpec.uri.toString())
        }

        override fun onTransferStart(source: DataSource, dataSpec: DataSpec, isNetwork: Boolean) = Unit

        override fun onBytesTransferred(source: DataSource, dataSpec: DataSpec, isNetwork: Boolean, bytesTransferred: Int) = Unit

        override fun onTransferEnd(source: DataSource, dataSpec: DataSpec, isNetwork: Boolean) = Unit
    }

    /**
     * A failed song load is tried again twice, after 5 s and then 15 s, not ExoPlayer's
     * up to six quick retries for a stream of unknown length (a transcode). Every retry is a
     * new request, and on Jellyfin a new transcode while the abandoned one keeps running: on
     * the owner's busy server (9 November 2026, a minute to answer) one song was asked for
     * five times, 20 s apart.
     */
    private class PatientRetries : androidx.media3.exoplayer.upstream.DefaultLoadErrorHandlingPolicy(MEDIA_RETRIES) {
        override fun getRetryDelayMsFor(info: androidx.media3.exoplayer.upstream.LoadErrorHandlingPolicy.LoadErrorInfo): Long {
            val asked = super.getRetryDelayMsFor(info)
            if (asked == C.TIME_UNSET) return asked // not worth retrying (a 404, say)
            return RETRY_DELAYS_MS.getOrElse(info.errorCount - 1) { RETRY_DELAYS_MS.last() }
        }
    }

    private companion object {
        const val WIDGET_TAG = "WidgetStarts"
        const val MEDIA_RETRIES = 2
        val RETRY_DELAYS_MS = longArrayOf(5_000, 15_000).toList()
        const val DEFAULT_CACHE_BYTES = 1_000_000_000L
        const val WHOLE_SONG_MS = 15 * 60_000
        const val BUFFER_BYTES = 64 * 1024 * 1024
        const val CONNECT_TIMEOUT_MS = 10_000
        const val READ_TIMEOUT_MS = 90_000
        val TRANSPORT = setOf(
            Player.COMMAND_SEEK_TO_NEXT,
            Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM,
            Player.COMMAND_SEEK_TO_PREVIOUS,
            Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM,
        )

        /** Who reads the playing song's cover from its address without connecting first. */
        val COVER_READERS = listOf(
            "com.google.android.projection.gearhead", // Android Auto
            "com.android.bluetooth", // cover art for cars and headphones over Bluetooth
            "com.google.android.bluetooth",
            "com.android.systemui", // the media controls
        )
    }
}
