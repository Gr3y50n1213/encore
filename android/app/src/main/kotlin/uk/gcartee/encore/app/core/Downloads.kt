package uk.gcartee.encore.app.core

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import uk.gcartee.encore.core.DownloadKind
import uk.gcartee.encore.core.DownloadMarks
import uk.gcartee.encore.core.DownloadProgress
import uk.gcartee.encore.core.DownloadState
import uk.gcartee.encore.core.DownloadStop
import uk.gcartee.encore.core.DownloadTarget
import uk.gcartee.encore.core.DownloadedItem

/**
 * What every list needs to draw download badges and to dim what can't play offline
 * (boards 06, 08, 11, 20), as sets, so a row asks in constant time. Read from the
 * core's `download_marks` on every `DownloadsChanged`; the transfer's progress comes
 * from `DownloadProgress` events.
 */
data class DownloadView(
    val saved: Set<Long> = emptySet(),
    val pending: Set<Long> = emptySet(),
    val failed: Set<Long> = emptySet(),
    val playableOffline: Set<Long> = emptySet(),
    val items: List<DownloadedItem> = emptyList(),
    val online: Boolean = true,
    val activeSong: Long? = null,
    /**
     * Why songs wait when nothing transfers, known before any run: offline, or Wi-Fi
     * only on mobile data (Android holds the job until Wi-Fi, so no run reports it).
     */
    val waitReason: DownloadStop? = null,
    /** Songs whose servers don't answer or are signed out (board 18, item 3). */
    val outOfReach: Set<Long> = emptySet(),
) {
    private val byTarget: Map<Pair<DownloadKind, String>, DownloadedItem> = items.associateBy { key(it.target) }

    fun item(target: DownloadTarget): DownloadedItem? = byTarget[key(target)]

    fun album(id: Long): DownloadedItem? = byTarget[DownloadKind.ALBUM to id.toString()]

    fun playlist(id: Long): DownloadedItem? = byTarget[DownloadKind.PLAYLIST to id.toString()]

    fun mix(id: String): DownloadedItem? = byTarget[DownloadKind.MIX to id]

    /**
     * Offline, only songs on this device play; online, everything does but the songs of a
     * server that doesn't answer, which still play when downloaded.
     */
    fun canPlay(songId: Long): Boolean = (online && songId !in outOfReach) || songId in playableOffline

    /** What a refused tap on a dimmed song says. */
    fun whyNot(): String = if (online) SERVER_AWAY else NOT_DOWNLOADED

    /** Board 06, item 5: an album with no song that can play dims. */
    fun albumPlayable(albumSongs: Collection<Long>): Boolean = albumSongs.any(::canPlay)

    companion object {
        fun key(t: DownloadTarget): Pair<DownloadKind, String> = when (t.kind) {
            DownloadKind.MIX -> t.kind to t.mixId.orEmpty()
            DownloadKind.LIKED_SONGS, DownloadKind.SMART -> t.kind to ""
            else -> t.kind to t.id.toString()
        }

        fun of(m: DownloadMarks, waitReason: DownloadStop? = null, outOfReach: Set<Long> = emptySet()) = DownloadView(
            saved = m.savedSongIds.toHashSet(),
            pending = m.pendingSongIds.toHashSet(),
            failed = m.failedSongIds.toHashSet(),
            playableOffline = m.playableOfflineSongIds.toHashSet(),
            items = m.items,
            online = m.online,
            activeSong = m.activeSongId,
            waitReason = waitReason,
            outOfReach = outOfReach,
        )
    }
}

class Downloads(private val host: CoreHost) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val _view = MutableStateFlow(DownloadView())
    val view: StateFlow<DownloadView> = _view.asStateFlow()
    private val _progress = MutableStateFlow<DownloadProgress?>(null)
    /** The transfer under way, if any. */
    val progress: StateFlow<DownloadProgress?> = _progress.asStateFlow()
    private var pending: Job? = null

    /** Read the marks again soon; a burst of changes reads once. */
    fun refresh() {
        if (pending?.isActive == true) return
        pending = scope.launch {
            delay(COALESCE_MS)
            refreshNow()
        }
    }

    fun refreshNow() {
        val marks = runCatching { host.core.downloadMarks() }.getOrNull()
        val wait = when {
            marks == null || marks.pendingSongIds.isEmpty() || marks.activeSongId != null -> null
            !marks.online -> DownloadStop.OFFLINE
            runCatching { host.core.downloadSettings().wifiOnly }.getOrDefault(false) &&
                host.network() == uk.gcartee.encore.core.Network.CELLULAR -> DownloadStop.WAITING_FOR_WIFI
            else -> null
        }
        val away = runCatching { host.core.songsOutOfReach().toHashSet() }.getOrDefault(hashSetOf())
        _view.value = marks?.let { DownloadView.of(it, wait, away) } ?: DownloadView(online = _view.value.online)
        if (marks?.activeSongId == null) _progress.value = null
    }

    fun progressed(p: DownloadProgress) {
        _progress.value = p
    }

    /** A profile switched or closed: nothing of the last one shows. */
    fun reset() {
        _view.value = DownloadView()
        _progress.value = null
        refresh()
    }

    private companion object {
        const val COALESCE_MS = 150L
    }
}

/** Board 06, item 5: what a refused tap says offline. */
const val NOT_DOWNLOADED = "Not downloaded. It plays when you're back online"

/** Board 18, item 3: and when the song's server is the one that's away. */
const val SERVER_AWAY = "Its server can't be reached. See Settings, Servers"

/** A target for a song, album, playlist or mix. */
fun songTarget(id: Long) = DownloadTarget(DownloadKind.SONG, id, null)
fun albumTarget(id: Long) = DownloadTarget(DownloadKind.ALBUM, id, null)
fun playlistTarget(id: Long) = DownloadTarget(DownloadKind.PLAYLIST, id, null)
fun mixTarget(id: String) = DownloadTarget(DownloadKind.MIX, 0, id)

/** Whether an item is fully on the device. */
val DownloadedItem.saved get() = state == DownloadState.SAVED
