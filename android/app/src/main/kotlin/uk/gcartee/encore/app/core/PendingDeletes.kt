package uk.gcartee.encore.app.core

import android.net.ConnectivityManager
import android.net.Network
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import uk.gcartee.encore.core.PendingDelete
import uk.gcartee.encore.core.ProfileDeletion

/**
 * What the Keystore does after a try at deleting (CORE-API `finish_profile_delete`): the
 * companion sign-in goes once the server has deleted the profile; a new token replaces the
 * old one, which no longer works.
 */
fun keepDeletionToken(result: ProfileDeletion, key: String, save: (String, String) -> Unit, delete: (String) -> Unit) {
    if (result.finished) {
        delete(key)
        return
    }
    result.token?.takeIf { it.isNotEmpty() }?.let { save(key, it) }
}

/**
 * Board 19, "Waiting to finish on server": profiles deleted here while the companion server
 * was away. They are finished at launch, when the network comes back and on Try again.
 */
class PendingDeletes(private val host: CoreHost) {
    private val scope = CoroutineScope(Dispatchers.Default)
    private val one = Mutex()
    private var watching = false

    private val _rows = MutableStateFlow<List<PendingDelete>>(emptyList())
    val rows: StateFlow<List<PendingDelete>> = _rows.asStateFlow()

    fun refresh() {
        _rows.value = runCatching { host.core.pendingProfileDeletes() }.getOrDefault(emptyList())
        if (_rows.value.isNotEmpty()) watchNetwork()
    }

    /** Tries every waiting delete, in the background. */
    fun finishLater() {
        scope.launch {
            refresh()
            _rows.value.forEach { finish(it) }
        }
    }

    /** True once the server has deleted the profile. */
    suspend fun finish(row: PendingDelete): Boolean = one.withLock {
        withContext(Dispatchers.IO) {
            // Gone already: finished by an earlier try or by connecting again.
            if (runCatching { host.core.pendingProfileDeletes() }.getOrNull()?.none { it.profileId == row.profileId } == true) {
                refresh()
                return@withContext true
            }
            val token = host.tokens.read(row.credentialKey).orEmpty()
            val result = runCatching { host.core.finishProfileDelete(row.profileId, token) }.getOrNull()
            if (result != null) keepDeletionToken(result, row.credentialKey, host.tokens::save, host.tokens::delete)
            refresh()
            result?.finished == true
        }
    }

    /** Stop waiting: the profile's data stays on the server. */
    suspend fun cancel(row: PendingDelete) = one.withLock {
        withContext(Dispatchers.IO) {
            host.core.cancelProfileDelete(row.profileId)
            host.tokens.delete(row.credentialKey)
            refresh()
        }
    }

    @Synchronized
    private fun watchNetwork() {
        if (watching) return
        val manager = host.context.getSystemService(ConnectivityManager::class.java) ?: return
        // With a network already there, the first call only reports it.
        val connected = manager.activeNetwork != null
        watching = runCatching {
            manager.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
                private var first = connected

                override fun onAvailable(network: Network) {
                    if (first) first = false else if (_rows.value.isNotEmpty()) finishLater()
                }
            })
        }.isSuccess
    }
}
