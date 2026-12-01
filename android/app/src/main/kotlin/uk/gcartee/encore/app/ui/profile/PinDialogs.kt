package uk.gcartee.encore.app.ui.profile

import uk.gcartee.encore.app.ui.components.EncoreDialog
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.userMessage
import uk.gcartee.encore.app.ui.components.Haptic
import uk.gcartee.encore.app.ui.components.LocalAppActions
import uk.gcartee.encore.app.ui.components.rememberHaptics
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.core.ProfileSummary
import uk.gcartee.encore.tokens.EncoreTokens.Profiles

@Composable
private fun PinField(value: String, label: String, onChange: (String) -> Unit) {
    OutlinedTextField(
        value,
        { if (pinTyping(it)) onChange(it) },
        label = { Text(label) },
        singleLine = true,
        visualTransformation = PasswordVisualTransformation(),
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
        modifier = Modifier.fillMaxWidth(),
    )
}

/** An error under the fields, read out when it appears. */
@Composable
private fun Problem(text: String?) {
    if (text != null) {
        Text(
            text,
            color = MaterialTheme.colorScheme.error,
            style = LocalEncoreType.current.body,
            modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
        )
    }
}

/** Board 14, item 2: a locked profile's PIN, checked by the core (which counts wrong tries). */
@Composable
fun UnlockDialog(host: CoreHost, profile: ProfileSummary, onUnlocked: () -> Unit, onCancel: () -> Unit) {
    val haptics = rememberHaptics()
    val scope = rememberCoroutineScope()
    var pin by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    EncoreDialog(
        onDismissRequest = onCancel,
        title = { Text("Enter ${profile.displayName}'s PIN") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                PinField(pin, "PIN") { pin = it }
                Problem(error)
            }
        },
        confirmButton = {
            TextButton(enabled = pin.length >= Profiles.pinMinDigits && !busy, onClick = {
                busy = true
                scope.launch {
                    runCatching { withContext(Dispatchers.IO) { host.core.unlockProfile(profile.profileId, pin) } }
                        .onSuccess { onUnlocked() }
                        .onFailure {
                            haptics.perform(Haptic.Reject)
                            error = it.userMessage()
                            pin = ""
                        }
                    busy = false
                }
            }) { Text("Unlock") }
        },
        dismissButton = { TextButton(onClick = onCancel) { Text("Cancel") } },
    )
}

/** What the PIN dialog of Manage profiles does. */
enum class PinTask { SET, CHANGE, REMOVE }

/**
 * Board 14, item 6: set, change or remove the open profile's PIN. Changing and removing
 * ask for the current one first, so a borrowed unlocked phone can't take the lock off.
 */
@Composable
fun ManagePinDialog(host: CoreHost, profile: ProfileSummary, task: PinTask, onDone: (changed: Boolean) -> Unit) {
    val haptics = rememberHaptics()
    val actions = LocalAppActions.current
    val scope = rememberCoroutineScope()
    var current by remember { mutableStateOf("") }
    var pin by remember { mutableStateOf("") }
    var again by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    val needsCurrent = task != PinTask.SET
    val needsNew = task != PinTask.REMOVE
    val ready = !busy && (!needsCurrent || current.length >= Profiles.pinMinDigits) && (!needsNew || (pin.isNotEmpty() && again.isNotEmpty()))
    EncoreDialog(
        onDismissRequest = { onDone(false) },
        title = {
            Text(
                when (task) {
                    PinTask.SET -> "Lock ${profile.displayName} with a PIN"
                    PinTask.CHANGE -> "Change the PIN"
                    PinTask.REMOVE -> "Remove the PIN?"
                },
            )
        },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                if (task == PinTask.SET) {
                    Text("Encore asks for it before opening this profile. It locks the screen; it doesn't encrypt your data. If you forget it, remove the profile and sign in again.")
                }
                if (needsCurrent) PinField(current, "Current PIN") { current = it }
                if (needsNew) {
                    PinField(pin, "New PIN, ${Profiles.pinMinDigits} to ${Profiles.pinMaxDigits} digits") { pin = it }
                    PinField(again, "New PIN again") { again = it }
                }
                Problem(error)
            }
        },
        confirmButton = {
            TextButton(enabled = ready, onClick = {
                val problem = if (needsNew) pinProblem(pin, again) else null
                if (problem != null) {
                    haptics.perform(Haptic.Reject)
                    error = problem
                    return@TextButton
                }
                busy = true
                scope.launch {
                    runCatching {
                        withContext(Dispatchers.IO) {
                            if (needsCurrent) host.core.unlockProfile(profile.profileId, current)
                            if (needsNew) host.core.setProfilePin(profile.profileId, pin) else host.core.removeProfilePin(profile.profileId)
                        }
                    }.onSuccess {
                        haptics.perform(Haptic.Confirm)
                        actions.toaster.show(if (needsNew) "PIN saved" else "PIN removed")
                        onDone(true)
                    }.onFailure {
                        haptics.perform(Haptic.Reject)
                        error = it.userMessage()
                        current = ""
                    }
                    busy = false
                }
            }) { Text(if (needsNew) "Save PIN" else "Remove PIN") }
        },
        dismissButton = { TextButton(onClick = { onDone(false) }) { Text("Cancel") } },
    )
}
