package uk.gcartee.encore.app.ui.settings

import uk.gcartee.encore.app.ui.components.EncoreDialog
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import java.text.DateFormat
import java.util.Date
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.canSaveLibraries
import uk.gcartee.encore.app.core.serverTrouble
import uk.gcartee.encore.app.core.toggledLibrary
import uk.gcartee.encore.app.core.userMessage
import uk.gcartee.encore.app.ui.components.Haptic
import uk.gcartee.encore.app.ui.components.Icons
import uk.gcartee.encore.app.ui.components.LocalAppActions
import uk.gcartee.encore.app.ui.components.rememberHaptics
import uk.gcartee.encore.app.ui.profile.ConfirmDialog
import uk.gcartee.encore.core.ErrorKind
import uk.gcartee.encore.core.MediaLibrary
import uk.gcartee.encore.core.ServerHealth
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

/** Board 18, item 2: the listener's own name for a server; null brings the server's back. */
@Composable
internal fun RenameServerDialog(host: CoreHost, server: ServerRow, onDismiss: () -> Unit, onRenamed: () -> Unit) {
    val actions = LocalAppActions.current
    val scope = rememberCoroutineScope()
    NameDialog(
        title = "Rename ${server.name}",
        initial = server.name,
        max = SERVER_NAME_MAX,
        reset = "Use the server's own name",
        onDismiss = onDismiss,
    ) { name ->
        scope.launch {
            runCatching { withContext(Dispatchers.IO) { host.core.renameServer(server.sourceId, name) } }
                .onSuccess { onRenamed() }
                .onFailure { actions.toaster.show(it.userMessage()) }
            onDismiss()
        }
    }
}

/** Board 21, "Choose what to include": which of the server's music libraries sync. */
@Composable
private fun LibraryFoldersDialog(host: CoreHost, server: ServerRow, onDismiss: () -> Unit) {
    val actions = LocalAppActions.current
    val scope = rememberCoroutineScope()
    val loaded by produceState<Result<List<MediaLibrary>>?>(null, server.sourceId) {
        value = runCatching { host.core.mediaLibraries(server.sourceId) }
    }
    val libraries = loaded?.getOrNull().orEmpty()
    val before = remember(loaded) { libraries.filter { it.included }.map { it.id }.toSet() }
    var chosen by remember(loaded) { mutableStateOf(before) }
    var saving by remember { mutableStateOf(false) }
    EncoreDialog(
        onDismissRequest = onDismiss,
        title = { Text("Library folders") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                val failure = loaded?.exceptionOrNull()
                when {
                    loaded == null -> Text("Asking ${server.name}\u2026")
                    failure != null -> Text(failure.userMessage(), color = MaterialTheme.colorScheme.error)
                    libraries.isEmpty() -> Text("This server lists no music folders.")
                    else -> {
                        Text("Only the ticked ones are listed on this device. Listening history stays, and nothing on the server is touched.")
                        libraries.forEach { library ->
                            Row(
                                Modifier
                                    .fillMaxWidth()
                                    .heightIn(min = 48.dp)
                                    .toggleable(library.id in chosen, role = Role.Checkbox) { chosen = toggledLibrary(chosen, library.id) },
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Checkbox(checked = library.id in chosen, onCheckedChange = null)
                                Spacer(Modifier.width(12.dp))
                                Column {
                                    Text(library.name)
                                    library.songCount?.let { Text("$it songs", style = MaterialTheme.typography.bodySmall) }
                                }
                            }
                        }
                    }
                }
            }
        },
        confirmButton = {
            TextButton(enabled = !saving && canSaveLibraries(chosen, before), onClick = {
                saving = true
                scope.launch {
                    runCatching { withContext(Dispatchers.IO) { host.core.setIncludedLibraries(server.sourceId, libraries.map { it.id }.filter { it in chosen }) } }
                        .onSuccess { host.sync.syncAfterChange() }
                        .onFailure { actions.toaster.show(it.userMessage()) }
                    onDismiss()
                }
            }) { Text("Save") }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
    )
}

/**
 * Board 18, items 2 and 3, the server page: its name, address, sign-in and whether it
 * answers (with the reason in words, tapped to try again), the library folders, sync
 * now, sign out and remove.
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
    var renaming by remember { mutableStateOf(false) }
    var folders by remember { mutableStateOf(false) }
    val haptics = rememberHaptics()
    // Asked as the page opens, after each sync, and when the row is tapped.
    var tries by remember { mutableIntStateOf(0) }
    var health by remember { mutableStateOf<ServerHealth?>(null) }
    var checking by remember { mutableStateOf(true) }
    LaunchedEffect(sourceId, tries, version, sync.generation) {
        checking = true
        health = runCatching { host.core.checkServer(sourceId) }.getOrNull()
        checking = false
        host.downloads.refresh()
        if (tries > 0 && health?.ok == false) haptics.perform(Haptic.Reject)
    }
    val fmt = remember { DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT) }
    if (server == null) {
        Page("Server", onBack, contentPadding) { item { Body("This server is no longer in your library.") } }
        return
    }

    val trouble = health?.takeIf { !it.ok }
    val needsSignIn = !server.signedIn || trouble?.kind == ErrorKind.SESSION_EXPIRED || trouble?.kind == ErrorKind.CERTIFICATE_UNTRUSTED

    fun signInAgain() {
        host.connectAddress = server.baseUrl
        onAddServer()
    }

    val unknown = MaterialTheme.colorScheme.outline

    Page(server.name, onBack, contentPadding) {
        group(null, listOf(
            Row0("Name", server.name, onClick = { renaming = true }),
            // A new address is a new sign-in to the same server (CORE-API `rename_server`).
            Row0("Address", server.baseUrl, onClick = { signInAgain() }),
            Row0("Type", listOfNotNull(serverKindName(server.kind), server.version).joinToString(" ")),
            Row0(
                "Sign-in",
                if (server.signedIn) "Signed in as ${server.userName}" else "Session ended. Sign in again",
                dot = if (server.signedIn) HEALTHY else androidx.compose.ui.graphics.Color(ENDED_RED),
            ),
            Row0(
                "Connection",
                when {
                    checking -> "Checking\u2026"
                    trouble != null -> serverTrouble(trouble.kind, trouble.reason)
                    health != null -> "Answers. Tap to check again"
                    else -> "Couldn't be checked. Tap to try again"
                },
                dot = when {
                    checking || health == null -> unknown
                    trouble == null -> HEALTHY
                    else -> androidx.compose.ui.graphics.Color(ENDED_RED)
                },
                trailing = if (checking) {
                    { CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp) }
                } else {
                    null
                },
                onClick = { if (!checking) tries++ },
            ),
            Row0(
                "Library",
                listOfNotNull("${server.songCount} songs", server.lastSyncUtcMs?.let { "synced " + fmt.format(Date(it)) }).joinToString(" · "),
            ),
        ))
        group("Actions", listOfNotNull(
            if (needsSignIn) Row0("Sign in again", "Your password goes to this server only", { Icons.personAdd() }) { signInAgain() } else null,
            if (server.signedIn) Row0("Sync now", if (sync.running) "Syncing…" else sync.problem ?: sync.partial, { Icons.sync() }) { host.sync.syncNow() } else null,
            if (server.signedIn) Row0("Library folders", "Choose which music folders to include", { Icons.library(false) }) { folders = true } else null,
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
    if (renaming) RenameServerDialog(host, server, onDismiss = { renaming = false }, onRenamed = { version++ })
    if (folders) LibraryFoldersDialog(host, server) { folders = false }
    if (removing) RemoveServerDialog(host, server, onDismiss = { removing = false }, onRemoved = onBack)
}

private const val ENDED_RED = 0xFFBA1A1A
private const val SERVER_NAME_MAX = 60
