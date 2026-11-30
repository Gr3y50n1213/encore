package uk.gcartee.encore.app.ui.onboarding

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.userMessage
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.core.MediaLibrary
import uk.gcartee.encore.tokens.EncoreTokens.Grid

/** The rules of "Choose what to include" (board 21), apart from the screen. */
object LibraryChoice {
    /** Setup asks only when there is something to choose between. */
    fun worthAsking(count: Int): Boolean = count > 1

    fun songs(count: Long?): String? = count?.let { if (it == 1L) "1 song" else "$it songs" }
}

/**
 * Board 21, "Choose what to include": the server's music libraries with check rows, all
 * ticked until changed. In [setup] a server with one library (or one that can't be asked)
 * is passed by; from the server page the list always shows. [onDone] gets true when the
 * choice changed and a sync should follow.
 */
@Composable
fun ChooseLibraries(host: CoreHost, sourceId: Long, setup: Boolean, onDone: (changed: Boolean) -> Unit) {
    val type = LocalEncoreType.current
    val scheme = MaterialTheme.colorScheme
    val scope = rememberCoroutineScope()
    val done by rememberUpdatedState(onDone)
    var libraries by remember(sourceId) { mutableStateOf<List<MediaLibrary>?>(null) }
    var chosen by remember(sourceId) { mutableStateOf(emptySet<String>()) }
    var problem by remember(sourceId) { mutableStateOf<String?>(null) }
    var saving by remember { mutableStateOf(false) }
    var attempt by remember { mutableStateOf(0) }
    LaunchedEffect(sourceId, attempt) {
        problem = null
        withContext(Dispatchers.IO) { runCatching { host.core.mediaLibraries(sourceId) } }
            .onSuccess { found ->
                if (setup && !LibraryChoice.worthAsking(found.size)) {
                    done(false)
                } else {
                    chosen = found.filter { it.included }.map { it.id }.toSet()
                    libraries = found
                }
            }
            // Setup never gets stuck here: everything stays included.
            .onFailure { if (setup) done(false) else problem = it.userMessage() }
    }
    Box(Modifier.fillMaxSize().background(scheme.surface).safeDrawingPadding(), contentAlignment = Alignment.TopCenter) {
        Column(Modifier.widthIn(max = 560.dp).fillMaxSize().verticalScroll(rememberScrollState()).padding((Grid.base * 3).dp)) {
            Text("Choose what to include", style = type.sheetTitle, color = scheme.onSurface, modifier = Modifier.semantics { heading() })
            Spacer(Modifier.height(Grid.base.dp))
            Text("Encore shows the music from the libraries you tick. Nothing on the server changes.", style = type.body, color = scheme.onSurfaceVariant)
            Spacer(Modifier.height((Grid.base * 2).dp))
            val list = libraries
            when {
                problem != null -> {
                    Text(problem.orEmpty(), style = type.body, color = scheme.error)
                    TextButton(onClick = { attempt++ }) { Text("Try again") }
                }
                list == null -> CircularProgressIndicator(Modifier.semantics { contentDescription = "Asking your server" })
                list.isEmpty() -> Text("This source has no music libraries to choose from.", style = type.body, color = scheme.onSurfaceVariant)
                else -> list.forEach { library ->
                    val on = library.id in chosen
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .heightIn(min = 56.dp)
                            .toggleable(value = on, role = Role.Checkbox) { now -> chosen = if (now) chosen + library.id else chosen - library.id },
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Checkbox(checked = on, onCheckedChange = null)
                        Spacer(Modifier.width((Grid.base * 2).dp))
                        Column {
                            Text(library.name, style = type.listRowTitle, color = scheme.onSurface)
                            LibraryChoice.songs(library.songCount?.toLong())?.let { Text(it, style = type.caption, color = scheme.onSurfaceVariant) }
                        }
                    }
                }
            }
            Spacer(Modifier.height((Grid.base * 3).dp))
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End, verticalAlignment = Alignment.CenterVertically) {
                if (!setup) TextButton(onClick = { done(false) }) { Text("Cancel") }
                Spacer(Modifier.width(Grid.base.dp))
                Button(
                    enabled = !saving && !list.isNullOrEmpty() && chosen.isNotEmpty(),
                    onClick = {
                        saving = true
                        val before = list.orEmpty().filter { it.included }.map { it.id }.toSet()
                        scope.launch {
                            withContext(Dispatchers.IO) { runCatching { host.core.setIncludedLibraries(sourceId, chosen.toList()) } }
                                .onSuccess { done(chosen != before) }
                                .onFailure { problem = it.userMessage() }
                            saving = false
                        }
                    },
                    modifier = Modifier.heightIn(min = 48.dp),
                ) { Text(if (setup) "Continue" else "Save") }
            }
        }
    }
}
