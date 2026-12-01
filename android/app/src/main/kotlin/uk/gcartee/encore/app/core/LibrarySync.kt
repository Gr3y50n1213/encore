package uk.gcartee.encore.app.core

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import uk.gcartee.encore.core.EncoreException
import uk.gcartee.encore.core.ErrorKind
import uk.gcartee.encore.core.EventKind
import uk.gcartee.encore.core.Network

/** Board 06 "Syncing" row: "Indexing 3,200 of 12,480", content stays usable. */
data class SyncUi(
    val running: Boolean = false,
    val done: Long = 0,
    val total: Long = 0,
    /** Set when the last sync failed; the cached library stays usable (board 05 states). */
    val problem: String? = null,
    val signInAgain: Boolean = false,
    /** Set when some servers synced and others failed (`server_problems`, ADR core-0031). */
    val partial: String? = null,
    /** Bumped after each finished sync so lists reload from the mirror. */
    val generation: Int = 0,
)

/**
 * Runs `sync_library` off the main thread, one at a time, and reports its progress.
 *
 * It also tries again by itself (found 8 November 2026: after the owner's server came
 * back, every open app kept "Couldn't reach the server" until it was restarted). While
 * the app is in front, a failed sync is retried after 15 s, 30 s, 1, 2, then every
 * 5 minutes; at once when the network comes back or changes; and coming back to the
 * app syncs when the last sync failed or is over 15 minutes old. "Sign in again" waits
 * for the person.
 */
class LibrarySync(private val host: CoreHost) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val _state = MutableStateFlow(SyncUi())
    val state: StateFlow<SyncUi> = _state.asStateFlow()
    private var job: Job? = null
    private var retry: Job? = null
    @Volatile private var foreground = false
    @Volatile private var failures = 0
    @Volatile private var lastOkAt = 0L

    /** The library changed without a sync (a look through the phone's music): lists reload. */
    fun libraryChanged() {
        _state.value = _state.value.copy(generation = _state.value.generation + 1)
    }

    /** The app came to the front. */
    fun onForeground() {
        foreground = true
        val stale = _state.value.problem != null || _state.value.partial != null || android.os.SystemClock.elapsedRealtime() - lastOkAt > FRESH_MS
        if (stale && canRetry()) syncNow()
    }

    /** The app went to the background: no retries until it's back. */
    fun onBackground() {
        foreground = false
        retry?.cancel()
    }

    /** The network came back or changed (Connectivity): a failed sync tries again now. */
    fun onNetworkChanged() {
        if ((_state.value.problem != null || _state.value.partial != null) && canRetry()) syncNow()
    }

    private fun canRetry() = host.profileOpen.value && !_state.value.signInAgain

    private fun scheduleRetry() {
        retry?.cancel()
        if (!foreground || !canRetry()) return
        val wait = RETRY_MS.getOrElse(failures - 1) { RETRY_MS.last() }
        retry = scope.launch {
            kotlinx.coroutines.delay(wait)
            if (foreground && canRetry()) syncNow()
        }
    }

    init {
        scope.launch {
            host.events.collect { e ->
                if (e.kind == EventKind.SYNC_PROGRESS) {
                    _state.value = _state.value.copy(running = true, done = e.syncDone, total = e.syncTotal)
                }
            }
        }
    }

    /**
     * The servers or their library folders changed: sync, and again after a sync that is
     * already running, which may have started before the change.
     */
    fun syncAfterChange() {
        val running = job?.takeIf { it.isActive }
        if (running == null) {
            syncNow()
        } else {
            scope.launch {
                running.join()
                syncNow()
            }
        }
    }

    fun syncNow() {
        if (job?.isActive == true) return
        retry?.cancel()
        job = scope.launch {
            _state.value = _state.value.copy(running = true, done = 0, total = 0, problem = null, partial = null)
            val result = runCatching { host.core.syncLibrary() }
            val error = result.exceptionOrNull()
            // The call fails only when every server did; the others' failures are listed apart.
            val failed = if (error == null) runCatching { host.core.serverProblems() }.getOrDefault(emptyList()) else emptyList()
            val partial = partialSyncLine(
                failed.map { it.sourceId to it.reason },
                runCatching { host.core.servers() }.getOrDefault(emptyList()).associate { it.sourceId to it.name },
            )
            // An ended sign-in waits for the person; anything else is tried again.
            val worthRetrying = failed.any { it.kind != ErrorKind.SESSION_EXPIRED }
            _state.value = _state.value.copy(
                running = false,
                problem = error?.userMessage(),
                signInAgain = error is EncoreException.SessionExpired,
                partial = partial,
                generation = _state.value.generation + 1,
            )
            // Which songs a server that failed takes out of reach, or gives back.
            host.downloads.refresh()
            if (error == null && !worthRetrying) {
                failures = 0
                lastOkAt = android.os.SystemClock.elapsedRealtime()
            } else {
                failures++
                scheduleRetry()
            }
            if (error == null && host.network() == Network.WIFI) {
                // So search finds songs by their lyrics before they are opened; on Wi-Fi only (CORE-API).
                runCatching {
                    while (host.core.fetchLyricsAhead(LYRICS_BATCH.toUInt()) > 0u) { /* next batch */ }
                }
            }
        }
    }

    private companion object {
        const val LYRICS_BATCH = 25
        const val FRESH_MS = 15 * 60_000L
        val RETRY_MS = longArrayOf(15_000, 30_000, 60_000, 120_000, 300_000)
    }
}
