package uk.gcartee.encore.app.ui.settings

import uk.gcartee.encore.app.ui.components.EncoreDialog
import androidx.compose.foundation.layout.Column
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
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.userMessage
import uk.gcartee.encore.app.ui.components.Haptic
import uk.gcartee.encore.app.ui.components.Icons
import uk.gcartee.encore.app.ui.components.LocalAppActions
import uk.gcartee.encore.app.ui.components.rememberHaptics
import uk.gcartee.encore.app.ui.nav.Route
import uk.gcartee.encore.core.HouseholdLearning

/** What the "Sync listening to my server" row says (board 19, item 2). */
fun syncListeningLine(on: Boolean, companion: String?): String = when {
    !on -> "Off: new plays stay on this device for good. Likes, playlists, the queue and clearing history still sync"
    companion != null -> "On, through $companion"
    else -> "On. With no companion server your history stays on this device, apart from the play counts your media server keeps"
}

/** Said before household learning is turned on, ahead of the core's own words. */
const val HOUSEHOLD_OF_TWO = "In a household of two, the counts you receive are the other person's, and yours go to them."

/**
 * Board 19, item 2: "Sync listening to my server", per profile (`set_sync_listening`).
 * Turning it off asks nothing and is reversible for what is heard from then on.
 */
@Composable
internal fun SyncListeningSetting(host: CoreHost, companion: String?) {
    val actions = LocalAppActions.current
    val haptics = rememberHaptics()
    var on by remember { mutableStateOf(runCatching { host.core.syncListening() }.getOrNull()) }
    val now = on ?: return
    val toggle: @Composable () -> Unit = {
        CheckSwitch(now) { want ->
            runCatching { host.core.setSyncListening(want) }
                .onSuccess {
                    on = want
                    haptics.perform(if (want) Haptic.ToggleOn else Haptic.ToggleOff)
                }
                .onFailure { actions.toaster.show(it.userMessage()) }
        }
    }
    Column {
        SectionLabel("Sync")
        SettingRows(listOf(Row0("Sync listening to my server", syncListeningLine(now, companion), { Icons.sync() }, trailing = toggle)))
    }
}

/**
 * Household learning, opt-in (ADR core-0030): through the companion server, off until
 * turned on, and said in full before it is, the two-person case first.
 */
@Composable
internal fun HouseholdLearningSetting(host: CoreHost) {
    val actions = LocalAppActions.current
    val haptics = rememberHaptics()
    val scope = rememberCoroutineScope()
    var state by remember { mutableStateOf<HouseholdLearning?>(null) }
    var problem by remember { mutableStateOf<String?>(null) }
    var asking by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        runCatching { host.core.householdLearning() }
            .onSuccess { state = it }
            .onFailure { problem = it.userMessage() }
    }

    fun set(on: Boolean) {
        busy = true
        scope.launch {
            runCatching { host.core.setHouseholdLearning(on) }
                .onSuccess {
                    state = it
                    haptics.perform(if (on) Haptic.ToggleOn else Haptic.ToggleOff)
                    // The mixes may be made differently now.
                    withContext(Dispatchers.Main) { host.remoteChanges.value++ }
                }
                .onFailure { actions.toaster.show(it.userMessage()) }
            busy = false
        }
    }

    Column {
        SectionLabel("Household")
        val now = state
        when {
            now == null -> SettingRows(listOf(Row0("Household learning", problem ?: "Asking your companion server…", { Icons.devices() })))
            !now.available -> SettingRows(
                listOf(
                    Row0("Household learning", "Needs a companion server. Connect one on the Servers page", { Icons.devices() }) {
                        actions.open(Route.Settings("servers"))
                    },
                ),
            )
            else -> {
                val toggle: @Composable () -> Unit = {
                    CheckSwitch(now.enabled) { on ->
                        if (!busy) {
                            if (on) asking = true else set(false)
                        }
                    }
                }
                SettingRows(
                    listOf(
                        Row0(
                            "Household learning",
                            when {
                                !now.enabled -> "Off"
                                now.others == 1u -> "On, with 1 other person"
                                else -> "On, with ${now.others} other people"
                            },
                            { Icons.devices() },
                            trailing = toggle,
                        ),
                    ),
                )
                Body(now.privacy)
            }
        }
    }
    val privacy = state?.privacy
    if (asking && privacy != null) {
        EncoreDialog(
            onDismissRequest = { asking = false },
            title = { Text("Turn on household learning?") },
            text = { Text("$HOUSEHOLD_OF_TWO\n\n$privacy") },
            confirmButton = {
                TextButton(onClick = {
                    asking = false
                    set(true)
                }) { Text("Turn on") }
            },
            dismissButton = { TextButton(onClick = { asking = false }) { Text("Cancel") } },
        )
    }
}
