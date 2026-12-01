package uk.gcartee.encore.app.ui.settings

import uk.gcartee.encore.app.ui.components.EncoreDialog
import uk.gcartee.encore.app.recap.RecapStore
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.userMessage
import uk.gcartee.encore.app.recap.RecapSwitch
import uk.gcartee.encore.app.ui.components.Haptic
import uk.gcartee.encore.app.ui.components.Icons
import uk.gcartee.encore.app.ui.components.LocalAppActions
import uk.gcartee.encore.app.ui.components.rememberHaptics
import uk.gcartee.encore.app.ui.nav.Route
import uk.gcartee.encore.app.ui.profile.ConfirmDialog
import uk.gcartee.encore.app.ui.profile.pinTyping
import uk.gcartee.encore.app.widgets.WidgetSync
import uk.gcartee.encore.core.ExplicitFilter
import uk.gcartee.encore.core.OnlineLyrics
import uk.gcartee.encore.core.OnlineLyricsState
import uk.gcartee.encore.core.PendingDelete
import uk.gcartee.encore.core.PendingDeleteState
import uk.gcartee.encore.tokens.EncoreTokens.Grid
import uk.gcartee.encore.tokens.EncoreTokens.Profiles

/** What a waiting delete says under the profile's name (board 19, "Offline"). */
fun pendingDeleteLine(signInNeeded: Boolean, serverUrl: String, reason: String?): String = if (signInNeeded) {
    "$serverUrl no longer takes this device. Connect the account to it again, which finishes the delete, or delete it from another device."
} else {
    listOfNotNull("Waiting to finish on server: $serverUrl", reason?.takeIf { it.isNotBlank() }).joinToString(". ")
}

/**
 * Board 19, "Waiting to finish on server": one row per waiting delete, on Privacy and data
 * and on the screen shown when no profile is open. Nothing when none wait.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun PendingDeleteRows(host: CoreHost, modifier: Modifier = Modifier) {
    val rows by host.pendingDeletes.rows.collectAsState()
    val scope = rememberCoroutineScope()
    var trying by remember { mutableStateOf<String?>(null) }
    var stopping by remember { mutableStateOf<PendingDelete?>(null) }
    LaunchedEffect(Unit) { host.pendingDeletes.refresh() }
    if (rows.isNotEmpty()) {
        Column(modifier.fillMaxWidth().padding(top = (Grid.base * 2).dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            SectionLabel("Deleted profiles")
            rows.forEach { row ->
                Surface(
                    shape = RoundedCornerShape(OUTER.dp),
                    color = MaterialTheme.colorScheme.surfaceContainer,
                    modifier = Modifier.fillMaxWidth().padding(horizontal = (Grid.base * 2).dp),
                ) {
                    Column(Modifier.padding((Grid.base * 2).dp)) {
                        Text(row.displayName, style = rowTitle())
                        Text(
                            if (trying == row.profileId) {
                                "Trying…"
                            } else {
                                pendingDeleteLine(row.state == PendingDeleteState.SIGN_IN_NEEDED, row.serverUrl, row.reason)
                            },
                            style = rowValue(),
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
                        )
                        FlowRow {
                            TextButton(
                                enabled = trying == null,
                                onClick = {
                                    trying = row.profileId
                                    scope.launch {
                                        host.pendingDeletes.finish(row)
                                        trying = null
                                    }
                                },
                                modifier = Modifier.heightIn(min = 48.dp),
                            ) { Text("Try again") }
                            TextButton(onClick = { stopping = row }, modifier = Modifier.heightIn(min = 48.dp)) { Text("Stop waiting") }
                        }
                    }
                }
            }
        }
    }
    stopping?.let { row ->
        ConfirmDialog(
            "Stop waiting?",
            "${row.displayName}'s data stays on ${row.serverUrl}. It can then be deleted only from a device still signed in to it.",
            "Stop waiting",
            onConfirm = {
                stopping = null
                scope.launch { runCatching { host.pendingDeletes.cancel(row) } }
            },
            onDismiss = { stopping = null },
        )
    }
}

/**
 * "Hide explicit songs", per profile (CORE-API `explicit_filter`): turning it off asks for
 * the profile's PIN when it has one. Each source that can't mark songs says so.
 */
@Composable
internal fun ExplicitSongs(host: CoreHost) {
    val actions = LocalAppActions.current
    val haptics = rememberHaptics()
    val scope = rememberCoroutineScope()
    var filter by remember { mutableStateOf<ExplicitFilter?>(runCatching { host.core.explicitFilter() }.getOrNull()) }
    var askPin by remember { mutableStateOf(false) }
    var pin by remember { mutableStateOf("") }
    var problem by remember { mutableStateOf<String?>(null) }
    val guest by host.listening.guestOn.collectAsState()
    val now = filter ?: return

    fun set(hide: Boolean, withPin: String?) {
        scope.launch {
            runCatching { withContext(Dispatchers.IO) { host.core.setHideExplicit(hide, withPin) } }
                .onSuccess {
                    filter = it
                    askPin = false
                    haptics.perform(if (hide) Haptic.ToggleOn else Haptic.ToggleOff)
                    // Lists, hearts and downloads read the library again.
                    host.remoteChanges.value++
                    host.downloads.refresh()
                    host.refreshQueue()
                }
                .onFailure {
                    haptics.perform(Haptic.Reject)
                    pin = ""
                    if (askPin) problem = it.userMessage() else actions.toaster.show(it.userMessage())
                }
        }
    }

    val toggle: @Composable () -> Unit = {
        CheckSwitch(now.hideExplicit) { hide ->
            if (!hide && now.pinNeededToTurnOff) {
                pin = ""
                problem = null
                askPin = true
            } else {
                set(hide, null)
            }
        }
    }
    Column {
        SectionLabel("Explicit songs")
        SettingRows(
            listOf(
                Row0(
                    "Hide explicit songs",
                    if (guest) "Not available in Guest" else "For this profile. ${now.markedSongs} songs are marked explicit",
                    trailing = toggle.takeUnless { guest },
                ),
            ),
        )
        now.sources.forEach { source -> source.note?.let { Body("${source.name}: $it") } }
    }
    if (askPin) {
        EncoreDialog(
            onDismissRequest = { askPin = false },
            title = { Text("Show explicit songs again?") },
            text = {
                Column {
                    OutlinedTextField(
                        pin,
                        { if (pinTyping(it)) pin = it },
                        label = { Text("This profile's PIN") },
                        singleLine = true,
                        visualTransformation = PasswordVisualTransformation(),
                        keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
                    )
                    problem?.let { Text(it, color = MaterialTheme.colorScheme.error, modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite }) }
                }
            },
            confirmButton = { TextButton(enabled = pin.length >= Profiles.pinMinDigits, onClick = { set(false, pin) }) { Text("Show them") } },
            dismissButton = { TextButton(onClick = { askPin = false }) { Text("Cancel") } },
        )
    }
}

/**
 * "Find lyrics online" (CORE-API `online_lyrics`): off by default, looked up by the
 * companion server on LRCLIB. The sentence under it is the core's.
 */
/** Board 41, "Recap off", and deleting the past years' recaps; both for every device of the profile. */
@Composable
internal fun RecapSetting(host: CoreHost) {
    val haptics = rememberHaptics()
    val actions = LocalAppActions.current
    val scope = rememberCoroutineScope()
    val profile = remember { runCatching { host.core.currentProfile() }.getOrNull() } ?: return
    val changes by host.remoteChanges.collectAsState()
    var on by remember(profile, changes) { mutableStateOf(RecapSwitch.on(host.context, profile)) }
    LaunchedEffect(profile, changes) { on = withContext(Dispatchers.IO) { RecapSwitch.refresh(host) } }
    var confirm by remember { mutableStateOf(false) }
    val toggle: @Composable () -> Unit = {
        CheckSwitch(on) { now ->
            RecapSwitch.set(host, now)
                .onSuccess {
                    on = now
                    WidgetSync.request(host)
                    haptics.perform(if (now) Haptic.ToggleOn else Haptic.ToggleOff)
                }
                .onFailure { actions.toaster.show(it.userMessage()) }
        }
    }
    Column {
        SectionLabel("Year recap")
        SettingRows(
            listOf(
                Row0("Year recap", "Your year in music, on Home, Mixes and the widget", trailing = toggle),
                Row0("Delete past recaps", "Every year before this one", { Icons.delete() }, destructive = true) { confirm = true },
            ),
        )
        Body(
            "Off hides the recap on every device of this profile, and neither this ${deviceNoun()} nor your companion server " +
                "builds one. Your listening history and recaps already made stay.",
        )
    }
    if (confirm) {
        EncoreDialog(
            onDismissRequest = { confirm = false },
            title = { Text("Delete past recaps?") },
            text = { Text("The recaps of every year before this one go, here, on the companion server and on every device, and they aren't made again. Your listening history stays. There is no undo.") },
            confirmButton = {
                TextButton(onClick = {
                    confirm = false
                    scope.launch {
                        runCatching { withContext(Dispatchers.IO) { host.core.deletePastRecaps() } }
                            .onSuccess {
                                RecapStore.forget()
                                haptics.perform(Haptic.Confirm)
                                actions.toaster.show("Past recaps deleted")
                            }
                            .onFailure { actions.toaster.show(it.userMessage()) }
                    }
                }) { Text("Delete", color = MaterialTheme.colorScheme.error) }
            },
            dismissButton = { TextButton(onClick = { confirm = false }) { Text("Cancel") } },
        )
    }
}

@Composable
internal fun OnlineLyricsSetting(host: CoreHost) {
    val actions = LocalAppActions.current
    val haptics = rememberHaptics()
    var lyrics by remember { mutableStateOf<OnlineLyrics?>(runCatching { host.core.onlineLyrics() }.getOrNull()) }
    val guest by host.listening.guestOn.collectAsState()
    val now = lyrics ?: return
    val toggle: @Composable () -> Unit = {
        CheckSwitch(now.enabled) { on ->
            runCatching { host.core.setOnlineLyrics(on) }
                .onSuccess {
                    lyrics = it
                    haptics.perform(if (on) Haptic.ToggleOn else Haptic.ToggleOff)
                }
                .onFailure { actions.toaster.show(it.userMessage()) }
        }
    }
    Column {
        SectionLabel("Lyrics")
        SettingRows(
            listOfNotNull(
                Row0(
                    "Find lyrics online",
                    if (guest) "Not available in Guest" else "From ${now.provider}, through your companion server",
                    trailing = toggle.takeUnless { guest },
                ),
                if (now.state == OnlineLyricsState.NEEDS_COMPANION) {
                    Row0("Needs a companion server", "Connect one on the Servers page", { Icons.devices() }) { actions.open(Route.Settings("servers")) }
                } else {
                    null
                },
            ),
        )
        Body(now.privacy)
    }
}
