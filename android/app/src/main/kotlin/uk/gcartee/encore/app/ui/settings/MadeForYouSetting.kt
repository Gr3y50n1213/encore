package uk.gcartee.encore.app.ui.settings

import uk.gcartee.encore.app.ui.components.EncoreDialog
import android.text.format.DateFormat
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.selection.selectable
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import java.util.Calendar
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.userMessage
import uk.gcartee.encore.app.ui.components.Haptic
import uk.gcartee.encore.app.ui.components.Icons
import uk.gcartee.encore.app.ui.components.LocalAppActions
import uk.gcartee.encore.app.ui.components.rememberHaptics
import uk.gcartee.encore.tokens.EncoreTokens.Grid

/** An hour of the day as this device writes times ("6:00 AM" or "06:00"). */
private fun hourText(context: android.content.Context, hour: Int): String {
    val at = Calendar.getInstance().apply {
        set(Calendar.HOUR_OF_DAY, hour)
        set(Calendar.MINUTE, 0)
    }
    return DateFormat.getTimeFormat(context).format(at.time)
}

/**
 * Board 17, item 4: Made for you on or off, and the hour it refreshes. The profile's own
 * choice, followed by every device and the companion server (`set_mix_settings`).
 */
@Composable
internal fun MadeForYouSetting(host: CoreHost) {
    val context = LocalContext.current
    val actions = LocalAppActions.current
    val haptics = rememberHaptics()
    val changes by host.remoteChanges.collectAsState()
    var settings by remember(changes) { mutableStateOf(runCatching { host.core.mixSettings() }.getOrNull()) }
    var choosing by remember { mutableStateOf(false) }
    val now = settings ?: return
    fun save(enabled: Boolean, hour: UInt): Boolean = runCatching { host.core.setMixSettings(enabled, hour) }
        .onSuccess {
            settings = it
            // Home and Mixes build again with the new choice.
            host.remoteChanges.value++
        }
        .onFailure { actions.toaster.show(it.userMessage()) }
        .isSuccess
    val toggle: @Composable () -> Unit = {
        CheckSwitch(now.enabled) { on ->
            if (save(on, now.refreshHour)) haptics.perform(if (on) Haptic.ToggleOn else Haptic.ToggleOff)
        }
    }
    Column {
        SectionLabel("Made for you")
        SettingRows(
            listOfNotNull(
                Row0("Made for you mixes", "New mixes each day on Home and Mixes", trailing = toggle),
                if (now.enabled) {
                    Row0("Refresh time", "A new set from this time each day", { Icons.refresh() }, right = hourText(context, now.refreshHour.toInt())) { choosing = true }
                } else {
                    null
                },
            ),
        )
    }
    if (choosing) {
        EncoreDialog(
            onDismissRequest = { choosing = false },
            title = { Text("Refresh time") },
            text = {
                LazyColumn(state = rememberLazyListState((now.refreshHour.toInt() - 2).coerceAtLeast(0)), modifier = Modifier.heightIn(max = 360.dp)) {
                    items((0 until HOURS).toList()) { hour ->
                        val selected = hour == now.refreshHour.toInt()
                        Row(
                            Modifier.fillMaxWidth().heightIn(min = 48.dp).selectable(selected, role = Role.RadioButton) {
                                if (save(now.enabled, hour.toUInt())) choosing = false
                            },
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            RadioButton(selected, onClick = null)
                            Spacer(Modifier.width(Grid.base.dp))
                            Text(hourText(context, hour))
                        }
                    }
                }
            },
            confirmButton = { TextButton(onClick = { choosing = false }) { Text("Cancel") } },
        )
    }
}

private const val HOURS = 24
