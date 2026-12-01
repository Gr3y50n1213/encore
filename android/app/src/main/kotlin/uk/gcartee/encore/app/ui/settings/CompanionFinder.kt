package uk.gcartee.encore.app.ui.settings

import uk.gcartee.encore.app.ui.components.EncoreDialog
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.findCompanions
import uk.gcartee.encore.app.core.userMessage
import uk.gcartee.encore.app.ui.components.Icons
import uk.gcartee.encore.core.FoundCompanion
import uk.gcartee.encore.tokens.EncoreTokens.Grid

/**
 * "Find on my network" (ADR core-0032): the companion servers that answer, each with its
 * address. Choosing one asks first, showing that address, since connecting sends it the
 * media server's sign-in; [onConnect] runs only after that.
 */
@Composable
internal fun FindCompanion(host: CoreHost, onConnect: (String) -> Unit) {
    val scope = rememberCoroutineScope()
    var searching by remember { mutableStateOf(false) }
    var found by remember { mutableStateOf<List<FoundCompanion>?>(null) }
    var problem by remember { mutableStateOf<String?>(null) }
    var chosen by remember { mutableStateOf<FoundCompanion?>(null) }
    Column {
        FilledTonalButton(
            enabled = !searching,
            onClick = {
                searching = true
                problem = null
                found = null
                scope.launch {
                    runCatching { findCompanions(host) }
                        .onSuccess { found = it }
                        .onFailure { problem = it.userMessage() }
                    searching = false
                }
            },
            modifier = Modifier.padding(horizontal = (Grid.base * 2).dp, vertical = Grid.base.dp),
        ) { Text(if (searching) "Searching…" else "Find on my network") }
        problem?.let { Body(it) }
        found?.let { list ->
            if (list.isEmpty()) {
                Body("No companion server answered. You can still type its address.")
            } else {
                SettingRows(list.map { c -> Row0(c.name, "${c.url} · version ${c.version}", { Icons.devices() }) { chosen = c } })
            }
        }
    }
    chosen?.let { c ->
        EncoreDialog(
            onDismissRequest = { chosen = null },
            title = { Text("Connect to ${c.name}?") },
            text = {
                Text("${c.url}\n\nConnecting sends this address your media server sign-in once, so it can check who you are. Connect only if the address is your own companion server.")
            },
            confirmButton = {
                TextButton(onClick = {
                    chosen = null
                    onConnect(c.url)
                }) { Text("Connect") }
            },
            dismissButton = { TextButton(onClick = { chosen = null }) { Text("Cancel") } },
        )
    }
}
