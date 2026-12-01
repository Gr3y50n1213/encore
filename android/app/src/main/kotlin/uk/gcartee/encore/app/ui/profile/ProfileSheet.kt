package uk.gcartee.encore.app.ui.profile

import uk.gcartee.encore.app.ui.components.EncoreSheet
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import uk.gcartee.encore.app.ui.input.onRightClick
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.sp
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.graphics.Color
import androidx.compose.material3.Surface
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.userMessage
import uk.gcartee.encore.app.ui.components.Haptic
import uk.gcartee.encore.app.ui.components.Icons
import uk.gcartee.encore.app.ui.components.LocalAppActions
import uk.gcartee.encore.app.ui.components.rememberHaptics
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.core.ProfileSummary
import uk.gcartee.encore.tokens.EncoreTokens.Grid

/** Board 14. [onSwitched] resets the app to Home; [onAddAccount] opens the sign-in flow. */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class, androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable
fun ProfileSheet(host: CoreHost, playing: Boolean, onDismiss: () -> Unit, onSwitched: () -> Unit, onAddAccount: () -> Unit, showSettings: Boolean = true) {
    val device = uk.gcartee.encore.app.ui.settings.deviceNoun()
    val type = LocalEncoreType.current
    val haptics = rememberHaptics()
    val actions = LocalAppActions.current
    val scope = rememberCoroutineScope()
    var version by remember { mutableStateOf(0) }
    val profiles = remember(version) { runCatching { host.core.profiles() }.getOrDefault(emptyList()) }
    val guest = remember(version) { runCatching { host.core.guestSession() }.getOrNull() }
    var switching by remember { mutableStateOf<ProfileSummary?>(null) }
    var pinTask by remember { mutableStateOf<Pair<ProfileSummary, PinTask>?>(null) }
    var removing by remember { mutableStateOf<ProfileSummary?>(null) }
    var signingOut by remember { mutableStateOf<ProfileSummary?>(null) }

    fun pick(p: ProfileSummary) {
        if (!p.active) switching = p
    }

    EncoreSheet(onDismissRequest = onDismiss) {
        Column(Modifier.navigationBarsPadding().verticalScroll(rememberScrollState()).padding(bottom = (Grid.base * 2).dp)) {
            Text("Who's listening?", style = type.sheetTitle, modifier = Modifier.padding(horizontal = (Grid.base * 3).dp, vertical = Grid.base.dp))
            if (guest != null) {
                Row(Modifier.fillMaxWidth().padding(horizontal = (Grid.base * 3).dp, vertical = Grid.base.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text("Guest, nothing is saved", style = type.listRowTitle, modifier = Modifier.weight(1f))
                    FilledTonalButton(onClick = {
                        runCatching { host.core.endGuest() }.onSuccess { q ->
                            host.profileSwitched(q)
                            version++
                        }
                    }) { Text("End Guest") }
                }
            }
            profiles.forEach { p ->
                var menu by remember { mutableStateOf(false) }
                Box {
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .heightIn(min = 64.dp)
                            // Board 14: the active profile sits in a tonal highlight.
                            .padding(horizontal = Grid.base.dp)
                            .clip(RoundedCornerShape(ROW_RADIUS_DP.dp))
                            .background(if (p.active) MaterialTheme.colorScheme.secondaryContainer else androidx.compose.ui.graphics.Color.Transparent)
                            .onRightClick { menu = true }
                            .combinedClickable(onClick = { pick(p) }, onLongClick = { haptics.perform(Haptic.LongPress); menu = true })
                            .padding(horizontal = (Grid.base * 2).dp)
                            .semantics { stateDescription = if (p.active) "Current profile" else if (p.needsSignIn) "Sign in again" else "" },
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        uk.gcartee.encore.app.ui.components.ProfileAvatar(
                            p.initials,
                            p.avatarUrl,
                            AVATAR_DP.dp,
                            container = if (p.active) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.surfaceContainerHighest,
                            content = if (p.active) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Spacer(Modifier.width((Grid.base * 2).dp))
                        Column(Modifier.weight(1f)) {
                            Text(p.displayName, style = type.listRowTitle)
                            if (p.needsSignIn) Text("Session ended. Sign in again", style = type.caption, color = MaterialTheme.colorScheme.error)
                            else if (p.active) Text("Active", style = type.caption, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        // Board 14: a locked profile wears a small PIN pill.
                        if (p.locked) Surface(shape = CircleShape, color = Color.Transparent, border = androidx.compose.foundation.BorderStroke(1.dp, MaterialTheme.colorScheme.outline), modifier = Modifier.semantics { contentDescription = "Locked with a PIN" }) {
                            Text("PIN", style = type.caption, modifier = Modifier.padding(horizontal = 8.dp, vertical = 2.dp))
                        }
                        if (p.active) Icon(Icons.check(), contentDescription = null, tint = MaterialTheme.colorScheme.primary)
                    }
                    // Item 3: row actions, in the app's one action sheet. Removing is not
                    // deleting (that lives in Privacy and data).
                    if (menu) uk.gcartee.encore.app.ui.components.ActionSheet(
                        onDismiss = { menu = false },
                        header = { Text(p.displayName, style = type.sectionHeader) },
                        groups = rowActions(
                            p,
                            onPin = { task -> pinTask = p to task },
                            onSignOut = { signingOut = p },
                            onRemove = { removing = p },
                        ),
                    )
                }
            }
            // Item 4: Add account, drawn like a profile row with a + in its circle.
            Row(
                Modifier.fillMaxWidth().heightIn(min = 64.dp).padding(horizontal = Grid.base.dp).clip(RoundedCornerShape(ROW_RADIUS_DP.dp)).combinedClickable(onClick = { onDismiss(); onAddAccount() }).padding(horizontal = (Grid.base * 2).dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Avatar(MaterialTheme.colorScheme.surfaceContainerHighest) { Icon(Icons.add(), contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant) }
                Spacer(Modifier.width((Grid.base * 2).dp))
                Text("Add account", style = type.listRowTitle)
            }
            if (guest == null) {
                // Item 5: Guest records nothing and ends after 4 hours idle.
                Row(
                    Modifier.fillMaxWidth().heightIn(min = 64.dp).padding(horizontal = Grid.base.dp).clip(RoundedCornerShape(ROW_RADIUS_DP.dp)).combinedClickable(onClick = {
                        runCatching { host.core.startGuest() }
                            .onSuccess { q ->
                                host.profileSwitched(q)
                                haptics.perform(Haptic.Confirm)
                                actions.toaster.show("Guest, nothing is saved")
                                onSwitched()
                                onDismiss()
                            }
                            .onFailure { actions.toaster.show(it.userMessage()) }
                    }).padding(horizontal = (Grid.base * 2).dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Avatar(MaterialTheme.colorScheme.surfaceContainerHighest) { Text("G", style = type.buttonLabelSelected, color = MaterialTheme.colorScheme.onSurfaceVariant) }
                    Spacer(Modifier.width((Grid.base * 2).dp))
                    Column {
                        Text("Guest", style = type.listRowTitle)
                        Text("Nothing is saved", style = type.caption, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
            }
            // Where board 14 has "Manage profiles": a tonal pill to Settings (board 17), the
            // phone's way in to every setting and the profile page.
            // Not when the sheet was opened from Settings itself.
            // Board 14, item 6, and the phone's way in to every setting. They wrap at large
            // text. Not offered when the sheet was opened from Settings itself.
            FlowRow(
                modifier = Modifier.padding(start = (Grid.base * 3).dp, end = (Grid.base * 3).dp, top = (Grid.base * 2).dp),
                horizontalArrangement = Arrangement.spacedBy(Grid.base.dp),
                verticalArrangement = Arrangement.spacedBy(Grid.base.dp),
            ) {
                if (guest == null) FilledTonalButton(
                    onClick = { onDismiss(); actions.open(uk.gcartee.encore.app.ui.nav.Route.Settings("profiles")) },
                    modifier = Modifier.heightIn(min = 48.dp),
                ) { Text("Manage profiles", style = type.sectionHeader.copy(fontSize = 16.sp)) }
                if (showSettings) FilledTonalButton(
                    onClick = { onDismiss(); actions.open(uk.gcartee.encore.app.ui.nav.Route.Settings()) },
                    modifier = Modifier.heightIn(min = 48.dp),
                ) {
                    Icon(Icons.settings(), contentDescription = null, modifier = Modifier.size(20.dp))
                    Spacer(Modifier.width(Grid.base.dp))
                    Text("Settings", style = type.sectionHeader.copy(fontSize = 16.sp))
                }
            }
        }
    }

    switching?.let { p ->
        ProfileSwitcher(host, p, playing) { switched ->
            switching = null
            if (switched) {
                onSwitched()
                onDismiss()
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
                    runCatching { signOutProfile(host, p) }
                        .onSuccess { told -> actions.toaster.show(if (told) "Signed out" else "Signed out here. A server couldn't be told.") }
                        .onFailure { actions.toaster.show(it.userMessage()) }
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

/**
 * Board 14, item 3: a row's actions. The PIN acts on the open profile only (the core's
 * rule); on another it says to switch to it first. Any profile can be signed out; [extra]
 * are rows a page adds above these. Removing is not deleting
 * (that lives in Privacy and data).
 */
@Composable
internal fun rowActions(
    p: ProfileSummary,
    onPin: (PinTask) -> Unit,
    onSignOut: () -> Unit,
    onRemove: () -> Unit,
    extra: List<uk.gcartee.encore.app.ui.components.SheetAction> = emptyList(),
): List<List<uk.gcartee.encore.app.ui.components.SheetAction>> {
    val first = if (p.active) null else "Switch to ${p.displayName} first"
    val lock = Icons.lock()
    val pins = if (p.locked) {
        listOf(
            uk.gcartee.encore.app.ui.components.SheetAction("Change PIN", lock, reason = first) { onPin(PinTask.CHANGE) },
            uk.gcartee.encore.app.ui.components.SheetAction("Remove PIN", lock, reason = first) { onPin(PinTask.REMOVE) },
        )
    } else {
        listOf(uk.gcartee.encore.app.ui.components.SheetAction("Lock with PIN", lock, reason = first) { onPin(PinTask.SET) })
    }
    return listOf(
        extra + pins + uk.gcartee.encore.app.ui.components.SheetAction("Sign out", Icons.logout(), reason = if (!p.active && p.needsSignIn) "Already signed out" else null) { onSignOut() },
        listOf(uk.gcartee.encore.app.ui.components.SheetAction("Remove from this device", Icons.remove(), destructive = true) { onRemove() }),
    )
}


/** Board 14's avatar circle, 48 dp, for profiles, Add account and Guest alike. */
@Composable
private fun Avatar(color: Color, content: @Composable () -> Unit) {
    Box(Modifier.size(AVATAR_DP.dp).background(color, CircleShape), contentAlignment = Alignment.Center) { content() }
}

private const val AVATAR_DP = 48
private const val ROW_RADIUS_DP = 20