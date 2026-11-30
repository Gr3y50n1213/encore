package uk.gcartee.encore.app.ui.settings

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.userMessage
import uk.gcartee.encore.app.ui.components.ActionSheet
import uk.gcartee.encore.app.ui.components.Icons
import uk.gcartee.encore.app.ui.components.LocalAppActions
import uk.gcartee.encore.app.ui.components.ProfileAvatar
import uk.gcartee.encore.app.ui.components.SheetAction
import uk.gcartee.encore.app.ui.profile.ConfirmDialog
import uk.gcartee.encore.app.ui.profile.ManagePinDialog
import uk.gcartee.encore.app.ui.profile.NAME_MAX
import uk.gcartee.encore.app.ui.profile.PinTask
import uk.gcartee.encore.app.ui.profile.canMove
import uk.gcartee.encore.app.ui.profile.moved
import uk.gcartee.encore.app.ui.profile.removeProfile
import uk.gcartee.encore.app.ui.profile.rowActions
import uk.gcartee.encore.app.ui.profile.signOutProfile
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.core.ProfileSummary
import uk.gcartee.encore.tokens.EncoreTokens.Grid

/**
 * Board 14, item 6, Manage profiles: rename, reorder, a PIN, sign out and remove. One
 * list and one menu, so a remote's D-pad and TalkBack reach everything. The picture is the
 * media server's (the core has no call to change it).
 */
@Composable
internal fun ProfilesPage(host: CoreHost, onBack: () -> Unit, contentPadding: PaddingValues) {
    val device = deviceNoun()
    val actions = LocalAppActions.current
    val scope = rememberCoroutineScope()
    val type = LocalEncoreType.current
    var version by remember { mutableIntStateOf(0) }
    val profiles = remember(version) { runCatching { host.core.profiles() }.getOrDefault(emptyList()) }
    val guest = remember(version) { runCatching { host.core.guestSession() }.getOrNull() != null }
    var menu by remember { mutableStateOf<ProfileSummary?>(null) }
    var renaming by remember { mutableStateOf<ProfileSummary?>(null) }
    var pinTask by remember { mutableStateOf<Pair<ProfileSummary, PinTask>?>(null) }
    var signingOut by remember { mutableStateOf<ProfileSummary?>(null) }
    var removing by remember { mutableStateOf<ProfileSummary?>(null) }

    fun move(from: Int, by: Int) {
        scope.launch {
            runCatching { withContext(Dispatchers.IO) { host.core.reorderProfiles(moved(profiles.map { it.profileId }, from, by)) } }
                .onSuccess { version++ }
                .onFailure { actions.toaster.show(it.userMessage()) }
        }
    }

    Page("Manage profiles", onBack, contentPadding) {
        if (guest) {
            item { Body("End Guest to manage profiles.") }
        } else {
            group(null, profiles.map { p ->
                Row0(
                    p.displayName,
                    listOfNotNull(
                        if (p.active) "Active" else null,
                        if (p.locked) "Locked with a PIN" else null,
                        if (p.needsSignIn) "Session ended. Sign in again" else null,
                    ).joinToString(" · ").ifEmpty { null },
                    leading = { ProfileAvatar(p.initials, p.avatarUrl, 40.dp) },
                ) { menu = p }
            })
            item {
                Body("Choose a profile to rename it, move it, lock it with a PIN, sign it out or remove it. The picture comes from your media server; without one, the initials show.")
            }
        }
    }

    menu?.let { p ->
        val at = profiles.indexOfFirst { it.profileId == p.profileId }
        val activeFirst = profiles.firstOrNull()?.active == true
        val arrange = listOfNotNull(
            SheetAction("Rename", Icons.edit()) { renaming = p },
            if (canMove(at, -1, profiles.size, activeFirst)) SheetAction("Move up", Icons.expandLess()) { move(at, -1) } else null,
            if (canMove(at, 1, profiles.size, activeFirst)) SheetAction("Move down", Icons.expandMore()) { move(at, 1) } else null,
        )
        ActionSheet(
            onDismiss = { menu = null },
            header = { Text(p.displayName, style = type.sectionHeader) },
            groups = listOf(arrange) + rowActions(
                p,
                onPin = { task -> pinTask = p to task },
                onSignOut = { signingOut = p },
                onRemove = { removing = p },
            ),
        )
    }
    renaming?.let { p ->
        NameDialog(
            title = "Rename ${p.displayName}",
            initial = p.displayName,
            max = NAME_MAX,
            reset = "Use the server's name",
            onDismiss = { renaming = null },
        ) { name ->
            renaming = null
            scope.launch {
                runCatching { withContext(Dispatchers.IO) { host.core.renameProfile(p.profileId, name) } }
                    .onSuccess { version++ }
                    .onFailure { actions.toaster.show(it.userMessage()) }
            }
        }
    }
    pinTask?.let { (p, task) ->
        ManagePinDialog(host, p, task) { changed ->
            pinTask = null
            if (changed) version++
        }
    }
    signingOut?.let { p ->
        ConfirmDialog(
            "Sign out ${p.displayName}?",
            "Its servers and the companion server are signed out on this $device. Downloads and history stay here.",
            "Sign out",
            onConfirm = {
                signingOut = null
                scope.launch {
                    val told = signOutProfile(host, p)
                    actions.toaster.show(if (told) "Signed out" else "Signed out here. A server couldn't be told.")
                    version++
                }
            },
            onDismiss = { signingOut = null },
        )
    }
    removing?.let { p ->
        ConfirmDialog(
            "Remove ${p.displayName} from this $device?",
            "This $device's copy is deleted, downloads included. What is on your companion server and media server stays.",
            "Remove",
            onConfirm = {
                removing = null
                scope.launch {
                    runCatching { removeProfile(host, p) }
                        .onSuccess { version++ }
                        .onFailure { actions.toaster.show(it.userMessage()) }
                }
            },
            onDismiss = { removing = null },
        )
    }
}

/** One name to type (a profile, a device). [reset], when given, saves null: the original name. */
@Composable
internal fun NameDialog(title: String, initial: String, max: Int, reset: String? = null, onDismiss: () -> Unit, onSave: (String?) -> Unit) {
    var name by remember { mutableStateOf(initial) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                OutlinedTextField(name, { if (it.length <= max) name = it }, label = { Text("Name") }, singleLine = true, modifier = Modifier.fillMaxWidth())
                if (reset != null) TextButton(onClick = { onSave(null) }, modifier = Modifier.padding(top = Grid.base.dp)) { Text(reset) }
            }
        },
        confirmButton = { TextButton(enabled = name.isNotBlank(), onClick = { onSave(name.trim()) }) { Text("Save") } },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
    )
}
