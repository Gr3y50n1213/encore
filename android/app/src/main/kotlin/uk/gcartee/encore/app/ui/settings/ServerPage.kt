package uk.gcartee.encore.app.ui.settings

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import java.text.DateFormat
import java.util.Date
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.userMessage
import uk.gcartee.encore.app.ui.components.Icons
import uk.gcartee.encore.app.ui.components.LocalAppActions
import uk.gcartee.encore.app.ui.onboarding.ChooseLibraries
import uk.gcartee.encore.app.ui.profile.ConfirmDialog
import uk.gcartee.encore.core.ServerRow

/** The settings page of one media server: "server-<source id>". */
internal fun serverPage(sourceId: Long) = "server-$sourceId"

internal fun serverPageId(page: String): Long? = page.takeIf { it.startsWith("server-") }?.removePrefix("server-")?.toLongOrNull()

/** The sign-in of [sourceId] leaves the Keystore. */
private fun forgetSignIn(host: CoreHost, sourceId: Long) {
    host.core.profiles().firstOrNull { it.active }?.credentials
        ?.filter { it.sourceId == sourceId }
        ?.forEach { host.tokens.delete(it.key) }
}

/**
 * Board 18: sign out of one media server. Its songs stay listed and downloads still play.
 * False when the server couldn't be told (this device has forgotten the sign-in anyway).
 */
internal suspend fun signOutServer(host: CoreHost, sourceId: Long): Boolean {
    val told = runCatching { host.core.signOut(sourceId) }.isSuccess
    withContext(Dispatchers.IO) { forgetSignIn(host, sourceId) }
    return told
}

/** Board 18, item 2: remove a server: its index and downloads here, nothing on the server. */
internal suspend fun removeServerHere(host: CoreHost, server: ServerRow) {
    if (server.signedIn) runCatching { host.core.signOut(server.sourceId) }
    withContext(Dispatchers.IO) {
        forgetSignIn(host, server.sourceId)
        host.core.removeServer(server.sourceId)
    }
    host.downloads.refresh()
    host.refreshQueue()
    host.remoteChanges.value++
}

@Composable
internal fun RemoveServerDialog(host: CoreHost, server: ServerRow, onDismiss: () -> Unit, onRemoved: () -> Unit) {
    val device = deviceNoun()
    val actions = LocalAppActions.current
    val scope = rememberCoroutineScope()
    var busy by remember { mutableStateOf(false) }
    ConfirmDialog(
        "Remove ${server.name}?",
        "Its song list and downloads leave this $device. Your listening history stays, and nothing on the server is touched.",
        "Remove",
        onConfirm = {
            if (busy) return@ConfirmDialog
            busy = true
            scope.launch {
                runCatching { removeServerHere(host, server) }
                    .onSuccess {
                        actions.toaster.show("${server.name} removed")
                        onRemoved()
                    }
                    .onFailure { actions.toaster.show(it.userMessage()) }
                onDismiss()
            }
        },
        onDismiss = { if (!busy) onDismiss() },
    )
}

/**
 * Board 18, item 2, the server page: address, sign-in status, sync now, sign out and
 * remove. Renaming and choosing folders wait for core calls.
 */
@Composable
internal fun ServerPage(host: CoreHost, sourceId: Long, onBack: () -> Unit, onAddServer: () -> Unit, contentPadding: PaddingValues) {
    val device = deviceNoun()
    val actions = LocalAppActions.current
    val scope = rememberCoroutineScope()
    val sync by host.sync.state.collectAsState()
    var version by remember { mutableIntStateOf(0) }
    val server = remember(version, sync.generation) { runCatching { host.core.servers().firstOrNull { it.sourceId == sourceId } }.getOrNull() }
    var signingOut by remember { mutableStateOf(false) }
    var removing by remember { mutableStateOf(false) }
    val fmt = remember { DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT) }
    if (server == null) {
        Page("Server", onBack, contentPadding) { item { Body("This server is no longer in your library.") } }
        return
    }

    // Board 21's "Choose what to include", again from the server's page.
    var choosing by remember { mutableStateOf(false) }
    if (choosing) {
        BackHandler { choosing = false }
        Box(Modifier.padding(contentPadding)) {
            ChooseLibraries(host, sourceId, setup = false) { changed ->
                choosing = false
                if (changed) host.sync.syncAfterChange()
            }
        }
        return
    }

    fun signInAgain() {
        host.connectAddress = server.baseUrl
        onAddServer()
    }

    Page(server.name, onBack, contentPadding) {
        group(null, listOf(
            Row0("Address", server.baseUrl),
            Row0("Type", listOfNotNull(serverKindName(server.kind), server.version).joinToString(" ")),
            Row0(
                "Sign-in",
                if (server.signedIn) "Signed in as ${server.userName}" else "Session ended. Sign in again",
                dot = if (server.signedIn) HEALTHY else androidx.compose.ui.graphics.Color(ENDED_RED),
            ),
            Row0(
                "Library",
                listOfNotNull("${server.songCount} songs", server.lastSyncUtcMs?.let { "synced " + fmt.format(Date(it)) }).joinToString(" · "),
            ),
        ))
        group("Actions", listOfNotNull(
            if (server.signedIn) {
                Row0("Sync now", if (sync.running) "Syncing…" else sync.problem, { Icons.sync() }) { host.sync.syncNow() }
            } else {
                Row0("Sign in again", "Your password goes to this server only", { Icons.personAdd() }) { signInAgain() }
            },
            if (server.signedIn) Row0("Choose what to include", "The server's music libraries", { Icons.servers() }) { choosing = true } else null,
            if (server.signedIn) Row0("Sign out", "Songs stay listed, and downloads still play", { Icons.logout() }) { signingOut = true } else null,
            Row0("Remove server", "Only this $device's copy", { Icons.delete() }, destructive = true) { removing = true },
        ))
    }
    if (signingOut) {
        ConfirmDialog(
            "Sign out of ${server.name}?",
            "Songs from it stay listed and downloaded ones still play. Sign in again to stream.",
            "Sign out",
            onConfirm = {
                signingOut = false
                scope.launch {
                    val told = signOutServer(host, server.sourceId)
                    actions.toaster.show(if (told) "Signed out" else "Signed out here. The server couldn't be told.")
                    version++
                }
            },
            onDismiss = { signingOut = false },
        )
    }
    if (removing) RemoveServerDialog(host, server, onDismiss = { removing = false }, onRemoved = onBack)
}

private const val ENDED_RED = 0xFFBA1A1A
