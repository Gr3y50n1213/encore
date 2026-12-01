package uk.gcartee.encore.app.ui.profile

import uk.gcartee.encore.app.ui.components.EncoreDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.userMessage
import uk.gcartee.encore.app.playback.PlaybackHub
import uk.gcartee.encore.app.ui.components.Haptic
import uk.gcartee.encore.app.ui.components.LocalAppActions
import uk.gcartee.encore.app.ui.components.rememberHaptics
import uk.gcartee.encore.core.ProfileSummary
import uk.gcartee.encore.core.QueueState

private enum class Step { PIN, CHOOSE, GO }

/**
 * Board 14, item 2, switching to [target] from anywhere (the sheet, the held avatar, an
 * app-icon shortcut): its PIN when it is locked, "Keep playing" or "Stop and switch" while
 * music plays, then the switch. Stays composed until [onFinished].
 */
@Composable
fun ProfileSwitcher(host: CoreHost, target: ProfileSummary, playing: Boolean, onFinished: (switched: Boolean) -> Unit) {
    val context = LocalContext.current
    val actions = LocalAppActions.current
    val haptics = rememberHaptics()
    val afterPin = if (playing) Step.CHOOSE else Step.GO
    var step by remember(target.profileId) { mutableStateOf(if (target.locked) Step.PIN else afterPin) }
    var keep by remember(target.profileId) { mutableStateOf(false) }
    when (step) {
        Step.PIN -> UnlockDialog(host, target, onUnlocked = { step = afterPin }, onCancel = { onFinished(false) })
        // Item 2: music is playing, so ask first.
        Step.CHOOSE -> EncoreDialog(
            onDismissRequest = { onFinished(false) },
            title = { Text("Switch to ${target.displayName}?") },
            text = { Text("Keep the music going for ${target.displayName}, or stop and open their own queue.") },
            confirmButton = { TextButton(onClick = { keep = true; step = Step.GO }) { Text("Keep playing") } },
            dismissButton = { TextButton(onClick = { keep = false; step = Step.GO }) { Text("Stop and switch") } },
        )
        Step.GO -> LaunchedEffect(target.profileId) {
            // Stopped first, so this profile's queue never runs on into the next one.
            if (!keep && playing) PlaybackHub.withPlayback(context) { it.pause() }
            val result = runCatching {
                withContext(Dispatchers.IO) { host.core.switchProfile(target.profileId, host.tokensOf(target), keep) }
            }
            result.onSuccess { q: QueueState ->
                host.profileSwitched(q)
                if (keep) PlaybackHub.playCurrent(context) else PlaybackHub.withPlayback(context) { it.pause() }
                haptics.perform(Haptic.Confirm)
            }.onFailure {
                haptics.perform(Haptic.Reject)
                actions.toaster.show(it.userMessage())
            }
            onFinished(result.isSuccess)
        }
    }
}

/**
 * Board 14, item 3: sign a profile out of its media servers and the companion server,
 * the open one or another. Its data stays on this device. False when a server couldn't
 * be told.
 */
suspend fun signOutProfile(host: CoreHost, profile: ProfileSummary): Boolean = withContext(Dispatchers.IO) {
    // A profile that isn't open is signed out by the core, with the sign-ins from the Keystore.
    if (!profile.active) {
        val told = host.core.signOutProfile(profile.profileId, host.tokensOf(profile))
        profile.credentials.forEach { host.tokens.delete(it.key) }
        return@withContext told
    }
    var told = true
    runCatching { host.core.servers() }.getOrDefault(emptyList())
        .filter { it.signedIn && it.kind != "local" }
        .forEach { server -> runCatching { host.core.signOut(server.sourceId) }.onFailure { told = false } }
    // Not connected is fine; either way the sign-ins leave the Keystore below.
    runCatching { host.core.disconnectCompanion() }
    profile.credentials.forEach { host.tokens.delete(it.key) }
    uk.gcartee.encore.app.sync.CompanionSync.resume(host.context)
    told
}

/**
 * Board 14, item 3: remove a profile from this device only, with its sign-ins. When it was
 * the open one the app goes back to "Who's listening?".
 */
suspend fun removeProfile(host: CoreHost, profile: ProfileSummary) {
    withContext(Dispatchers.IO) {
        host.core.removeProfileFromDevice(profile.profileId)
        profile.credentials.forEach { host.tokens.delete(it.key) }
        // Its name leaves the app icon's shortcuts at once.
        ProfileShortcuts.update(host.context, host.core.profiles())
    }
    if (profile.active) host.profileClosed()
    // Its songs leave the watch too.
    uk.gcartee.encore.app.wear.WearLink.profileChanged(host)
}

/** A confirm step before something that takes data or a sign-in away. */
@Composable
fun ConfirmDialog(title: String, text: String, action: String, onConfirm: () -> Unit, onDismiss: () -> Unit) {
    val haptics = rememberHaptics()
    EncoreDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = { Text(text) },
        confirmButton = { TextButton(onClick = { haptics.perform(Haptic.Confirm); onConfirm() }) { Text(action, color = MaterialTheme.colorScheme.error) } },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
    )
}
