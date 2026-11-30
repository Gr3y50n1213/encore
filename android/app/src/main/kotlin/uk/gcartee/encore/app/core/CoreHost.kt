package uk.gcartee.encore.app.core

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.provider.Settings
import java.io.File
import java.security.SecureRandom
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import uk.gcartee.encore.core.CoreConfig
import uk.gcartee.encore.core.CoreEvent
import uk.gcartee.encore.core.CoreListener
import uk.gcartee.encore.core.EncoreCore
import uk.gcartee.encore.core.EventKind
import uk.gcartee.encore.core.Network
import uk.gcartee.encore.core.ProfileSummary
import uk.gcartee.encore.core.QueueState
import uk.gcartee.encore.core.SignedIn
import uk.gcartee.encore.core.SourceToken
import uk.gcartee.encore.core.TranscodeCodec

/**
 * The one core for the whole process: the app's screens and the playback service share
 * it. Events arrive on a core thread and are re-sent as a flow; collect them on the main
 * thread before touching UI (CORE-API, "Events").
 */
class CoreHost private constructor(val context: Context) {
    val tokens = TokenStore(context)
    val core: EncoreCore = EncoreCore(
        CoreConfig(
            dataDir = File(context.filesDir, "core").apply { mkdirs() }.absolutePath,
            deviceId = deviceId(context),
            deviceName = deviceName(context),
            // Encore TV says so, so Play on lists it among the TVs (ADR android-0007, T4).
            platform = if (uk.gcartee.encore.app.ui.tv.isTv(context)) "android-tv" else "android",
        ),
    )

    /** The library mirror's sync (sync_library), shared by every screen. */
    val sync: LibrarySync by lazy { LibrarySync(this) }

    /** Downloads' badges and offline dimming (Phase 8). */
    val downloads: Downloads by lazy { Downloads(this) }

    /** Phase 12 stage 4: music files in folders the listener chose (mock-up 49). */
    val localMusic: LocalMusic by lazy { LocalMusic(context, this) }

    /** The network, settled, for the core and the offline banner (Phase 8). */
    val connectivity: Connectivity by lazy { Connectivity(context, this) }

    /** Board 25: ask for notifications in context, once, before the first download. */
    val notificationPrimer = MutableStateFlow(false)

    /** A screen another part of the app asked for (the download notification). */
    val openRequest = MutableStateFlow<String?>(null)

    private val _events = MutableSharedFlow<CoreEvent>(extraBufferCapacity = 256)
    val events: SharedFlow<CoreEvent> = _events.asSharedFlow()

    private val _queue = MutableStateFlow<QueueState?>(null)
    /** The live queue (board 11): updated by every `QueueChanged`. */
    val queue: StateFlow<QueueState?> = _queue.asStateFlow()

    /** "Playing from Home" on Now Playing (board 09): where the current list was started. */
    val playingFrom = MutableStateFlow<String?>(null)

    /** What is recorded, as the core says: learning, Private listening, Guest. */
    val listening: Listening = Listening(
        CoreListening(core),
        LearningPrefs(context),
        profile = { runCatching { core.currentProfile() }.getOrNull() },
        noted = { profile, recording -> uk.gcartee.encore.app.wear.WatchPlays.noted(context, profile, recording) },
    )

    /** Board 19: deleted profiles still waiting for the companion server. */
    val pendingDeletes: PendingDeletes by lazy { PendingDeletes(this) }

    /** Private listening (board 09, More): the core records nothing while it is on. */
    val privateListening: StateFlow<Boolean> get() = listening.privateOn

    /** Board 20: why a song couldn't play, until a screen has shown it. */
    val playbackProblem = MutableStateFlow<String?>(null)

    /** Board 18, "Sign in again": the address the sign-in screen starts with, used once. */
    var connectAddress: String? = null

    /** Bumped when another device's likes or playlists arrive (`RemoteChange`). */
    val remoteChanges = MutableStateFlow(0)

    /** Counts likes and unlikes made on this device, so every heart reads again. */
    val likesChanged = MutableStateFlow(0)

    fun likesTouched() {
        likesChanged.value++
    }

    fun refreshQueue() {
        _queue.value = runCatching { core.queue() }.getOrNull()
    }

    private val _profileOpen = MutableStateFlow(false)
    /** True once a profile is open: the app shows its library, not Welcome. */
    val profileOpen: StateFlow<Boolean> = _profileOpen.asStateFlow()

    init {
        core.setListener(object : CoreListener {
            override fun onEvent(event: CoreEvent) {
                // A rotated companion token must be stored before anything else: the
                // old one no longer works.
                if (event.kind == EventKind.CREDENTIAL_CHANGED) event.credential?.let(::storeCredential)
                if (event.kind == EventKind.QUEUE_CHANGED) event.queue?.let { _queue.value = it }
                if (event.kind == EventKind.REMOTE_CHANGE) remoteChanges.value++
                if (event.kind == EventKind.LISTENING_CHANGED) event.listening?.let(listening::changed)
                if (event.kind == EventKind.DOWNLOADS_CHANGED) downloads.refresh()
                if (event.kind == EventKind.DOWNLOAD_PROGRESS) event.download?.let(downloads::progressed)
                _events.tryEmit(event)
            }
        })
    }

    // Phase 9 (WP4): the sleep timer's card follows the timer for the whole process,
    // whether or not the player or a screen is up (playback/SleepTimerNotifier.kt).
    init {
        uk.gcartee.encore.app.playback.SleepTimerNotifier.start(context, this)
    }

    // Phase 9 (WP6): widgets redraw from their files when the core rewrites them, and learn
    // the open and last active profile here, so a widget never has to start the core
    // (widgets/WidgetSync.kt).
    init {
        uk.gcartee.encore.app.widgets.WidgetSync.attach(this)
    }

    // Stage W1: the Wear OS watch app's Now Playing and mixes, sent only while a watch with
    // Encore is reachable (wear/WearLink.kt, ADR android-0008).
    init {
        uk.gcartee.encore.app.wear.WearLink.attach(this)
    }

    // Board 19, "What this app connects to": the app's own requests are counted by the core.
    init {
        Contacted.recorder = core::recordConnection
    }

    // Board 19, "What this app connects to": the TVs the music was sent to are remembered.
    init {
        kotlinx.coroutines.CoroutineScope(kotlinx.coroutines.Dispatchers.Default).launch {
            uk.gcartee.encore.app.playback.tv.TvOutput.active.collect { tv ->
                if (tv != null) TvLog.used(context, tv.name, tvKindName(tv.kind.name))
            }
        }
    }

    // Board 19: a delete that waited for the companion server is tried at every launch.
    init {
        pendingDeletes.finishLater()
    }

    private fun tvKindName(kind: String): String = when (kind) {
        "CAST" -> "Google Cast"
        "ROKU" -> "Roku"
        "DLNA" -> "DLNA player"
        else -> "TV"
    }

    /** At launch: opens the last profile with its tokens from the Keystore. */
    fun openLastProfile(): Boolean {
        val id = core.lastActiveProfile() ?: return false
        val profile = core.profiles().firstOrNull { it.profileId == id } ?: return false
        if (profile.locked) return false
        return runCatching { open(profile) }.isSuccess
    }

    /** Opens [profile] when none is open (the picker at launch). A locked one is unlocked first. */
    fun open(profile: ProfileSummary) {
        core.openProfile(profile.profileId, tokensOf(profile))
        profileOpened()
    }

    /** The profile's sign-ins from the Keystore. */
    fun tokensOf(profile: ProfileSummary): List<SourceToken> = profile.credentials.mapNotNull { key ->
        tokens.read(key.key)?.let { SourceToken(key.sourceId, it) }
    }

    /** Board 21: the server just signed in to, whose libraries setup asks about before the first sync. */
    val chooseLibraries = kotlinx.coroutines.flow.MutableStateFlow<Long?>(null)

    /**
     * A sign-in from the Connect screen: a server's libraries are asked about first (the
     * sync follows the answer); the device's own music syncs at once.
     */
    fun signedInFromSetup(signed: SignedIn) {
        val server = signed.token.isNotEmpty()
        chooseLibraries.value = signed.sourceId.takeIf { server }
        signedIn(signed)
        if (!server) sync.syncNow()
    }

    /** After sign-in: the token goes to the Keystore; the core already opened the profile. */
    fun signedIn(signed: SignedIn) {
        tokens.save(signed.credentialKey, signed.token)
        profileOpened()
    }

    /**
     * Board 18, Add server: another server joined the open profile (`add_server`), or one
     * it has was signed in again. Its token goes to the Keystore and the library syncs.
     */
    fun serverAdded(signed: SignedIn) {
        tokens.save(signed.credentialKey, signed.token)
        remoteChanges.value++
        sync.syncAfterChange()
    }

    /** Board 19, item 2: "Learn from my listening", kept by the core per profile. */
    fun learningOff(): Boolean = listening.learningOff()

    fun setLearningOff(off: Boolean) = listening.setLearningOff(off)

    /** After the core opened a profile (at launch, a sign-in, the picker). */
    fun profileOpened() {
        uk.gcartee.encore.app.ui.theme.Appearance.load(context, core.currentProfile())
        listening.refresh()
        // ExoPlayer plays these as they are; the rest is transcoded to AAC. ALAC is left
        // out: Android has no platform decoder for it. The core keeps this per profile
        // (it refuses with NoProfile before one is open), so it is set on every opening.
        core.setPlaybackCapabilities(
            listOf("flac", "mp3", "m4a", "aac", "ogg", "opus", "wav"),
            TranscodeCodec.AAC,
        )
        refreshQueue()
        _profileOpen.value = true
        afterProfileChange()
    }

    /**
     * Phase 8, after any profile opens: its cached songs and downloads, its rolling
     * cache size, and the downloads it was waiting on.
     */
    private fun afterProfileChange() {
        connectivity.start()
        connectivity.report()
        downloads.reset()
        runCatching { core.downloadSettings() }.onSuccess {
            uk.gcartee.encore.app.playback.RollingCache.setLimit(context, it.cacheLimitBytes.toLong())
        }
        runCatching { core.removeUnplayedDownloads() }
        uk.gcartee.encore.app.downloads.DownloadScheduler.resume(context)
        // Phase 10: sound analysis when it is on, and the daily suggestion training.
        uk.gcartee.encore.app.sound.SoundScheduler.resume(context)
        // Sync with a companion server carries on while the app is closed.
        uk.gcartee.encore.app.sync.CompanionSync.resume(context)
        // ADR android-0018: the watch's plays, queued songs and removed profiles.
        uk.gcartee.encore.app.wear.WearLink.profileChanged(this)
        // Mock-up 49: new songs in the chosen folders are looked for when Encore opens.
        localMusic.lookThroughAll(always = false)
    }

    /** Board 14: after a switch, the other profile's queue and settings load. */
    fun profileSwitched(queue: QueueState) {
        uk.gcartee.encore.app.ui.theme.Appearance.load(context, core.currentProfile())
        _queue.value = queue
        playingFrom.value = null
        listening.refresh()
        core.setPlaybackCapabilities(listOf("flac", "mp3", "m4a", "aac", "ogg", "opus", "wav"), TranscodeCodec.AAC)
        afterProfileChange()
    }

    /** Signed out of every source, or the profile removed: back to Welcome. */
    fun profileClosed() {
        uk.gcartee.encore.app.playback.PlaybackHub.isConnected.value?.forget()
        _queue.value = null
        _profileOpen.value = false
        listening.closed()
        downloads.reset()
    }

    /**
     * Opens the last profile when something other than the app's screen started the
     * process (Android Auto, a download job). False when there is none, or it is
     * locked (it opens only from the app).
     */
    fun ensureProfile(): Boolean = profileOpen.value || openLastProfile()

    private fun storeCredential(credential: SourceToken) {
        val profileId = core.currentProfile() ?: return
        val key = core.profiles().firstOrNull { it.profileId == profileId }
            ?.credentials?.firstOrNull { it.sourceId == credential.sourceId }?.key ?: return
        // An empty token means the sign-in is gone (CORE-API `CredentialChanged`).
        if (credential.token.isEmpty()) tokens.delete(key) else tokens.save(key, credential.token)
    }

    /** Now and then and in the foreground: an idle Guest session may have ended. */
    fun checkGuest() {
        if (!listening.guestOn.value) return
        listening.refresh()
        // It ended: the profile's own queue is back.
        if (!listening.guestOn.value) refreshQueue()
    }

    /** Wi-Fi quality on unmetered networks, cellular quality otherwise (CORE-API `stream_for`). */
    fun network(): Network {
        val cm = context.getSystemService(ConnectivityManager::class.java)
        val caps = cm?.getNetworkCapabilities(cm.activeNetwork)
        val unmetered = caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED) == true
        return if (unmetered) Network.WIFI else Network.CELLULAR
    }

    companion object {
        @Volatile private var instance: CoreHost? = null

        fun get(context: Context): CoreHost =
            instance ?: synchronized(this) {
                instance ?: CoreHost(context.applicationContext).also { instance = it }
            }

        /** Stable per installation (CORE-API `CoreConfig.device_id`); not backed up. */
        private fun deviceId(context: Context): String {
            val file = File(context.noBackupFilesDir, "device-id")
            file.takeIf { it.isFile }?.readText()?.trim()?.takeIf { it.isNotEmpty() }?.let { return it }
            val bytes = ByteArray(16).also { SecureRandom().nextBytes(it) }
            val id = bytes.joinToString("") { "%02x".format(it) }
            file.writeText(id)
            return id
        }

        /** The name the owner gave the phone, as the companion's Devices page shows it. */
        private fun deviceName(context: Context): String =
            Settings.Global.getString(context.contentResolver, Settings.Global.DEVICE_NAME)
                ?.takeIf { it.isNotBlank() }
                ?: Build.MODEL
    }
}
