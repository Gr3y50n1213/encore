package uk.gcartee.encore.app.ui.settings

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.userMessage
import uk.gcartee.encore.app.ui.components.LocalAppActions

/**
 * What Remove from Library took out of this profile (`removed_from_library`), latest
 * first, each with Restore. The files were never touched (ADR core-0033).
 */
@Composable
internal fun RemovedPage(host: CoreHost, onBack: () -> Unit, contentPadding: PaddingValues) {
    val actions = LocalAppActions.current
    val scope = rememberCoroutineScope()
    var version by remember { mutableIntStateOf(0) }
    val removed = remember(version) { runCatching { host.core.removedFromLibrary() }.getOrDefault(emptyList()) }

    fun restore(keys: List<String>) {
        scope.launch {
            runCatching { withContext(Dispatchers.IO) { host.core.restoreToLibrary(keys) } }
                .onSuccess { n ->
                    actions.libraryChanged()
                    actions.toaster.show(if (n == 1u) "Put back 1 song" else "Put back $n songs")
                    version++
                }
                .onFailure { actions.toaster.show(it.userMessage()) }
        }
    }

    Page(
        "Removed from library",
        onBack,
        contentPadding,
        action = if (removed.size > 1) "Restore all" to { restore(removed.map { it.songKey }) } else null,
    ) {
        if (removed.isEmpty()) {
            item { Body("Nothing is removed. Songs you remove from your library are listed here, to put back.") }
        } else {
            item { Body("Hidden for this profile on all its devices. The files on your server are untouched.") }
            group(null, removed.map { song ->
                Row0(
                    song.title,
                    listOfNotNull(song.artist, song.album).joinToString(" · "),
                    trailing = { TextButton(onClick = { restore(listOf(song.songKey)) }) { Text("Restore") } },
                )
            })
        }
    }
}
