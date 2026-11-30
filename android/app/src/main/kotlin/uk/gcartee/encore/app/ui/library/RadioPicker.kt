package uk.gcartee.encore.app.ui.library

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.ui.components.Artwork
import uk.gcartee.encore.app.ui.components.Icons
import uk.gcartee.encore.app.ui.components.LIST_ART_DP
import uk.gcartee.encore.app.ui.components.LIST_ART_RADIUS_DP
import uk.gcartee.encore.app.ui.components.ListRow
import uk.gcartee.encore.app.ui.components.LocalAppActions
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.core.AlbumSort
import uk.gcartee.encore.core.ArtworkOf
import uk.gcartee.encore.core.RadioSeed
import uk.gcartee.encore.tokens.EncoreTokens.Grid

/** Something a radio can start from. */
data class RadioChoice(val seed: RadioSeed, val id: Long, val title: String, val line: String)

/** The Mixes tab's "radio from anything" (PLAN-UX "Mixes"). */
@Composable
fun StartRadioButton(host: CoreHost, modifier: Modifier = Modifier) {
    var open by remember { mutableStateOf(false) }
    FilledTonalButton(onClick = { open = true }, modifier = modifier.heightIn(min = 48.dp)) {
        Icon(Icons.radio(), contentDescription = null, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(Grid.base.dp))
        Text("Start a radio")
    }
    if (open) RadioSheet(host) { open = false }
}

/** Pick a song, album, artist or playlist; before typing, recent albums and your playlists. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun RadioSheet(host: CoreHost, onDone: () -> Unit) {
    val actions = LocalAppActions.current
    val type = LocalEncoreType.current
    val scheme = MaterialTheme.colorScheme
    var query by remember { mutableStateOf("") }
    val choices by produceState<List<RadioChoice>?>(null, query) {
        val wanted = query.trim()
        if (wanted.isNotEmpty()) delay(TYPING_MS)
        value = withContext(Dispatchers.IO) { runCatching { radioChoices(host, wanted) }.getOrDefault(emptyList()) }
    }
    ModalBottomSheet(
        onDismissRequest = onDone,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = scheme.surfaceContainerLow,
    ) {
        Column(Modifier.navigationBarsPadding()) {
            Text("Start a radio", style = type.sheetTitle, modifier = Modifier.padding(horizontal = (Grid.base * 3).dp).semantics { heading() })
            Spacer(Modifier.height(Grid.base.dp))
            TextField(
                query,
                { query = it },
                placeholder = { Text("A song, album, artist or playlist") },
                leadingIcon = { Icon(Icons.search(), contentDescription = null) },
                singleLine = true,
                shape = CircleShape,
                colors = TextFieldDefaults.colors(
                    focusedContainerColor = scheme.surfaceContainerHigh,
                    unfocusedContainerColor = scheme.surfaceContainerHigh,
                    focusedIndicatorColor = Color.Transparent,
                    unfocusedIndicatorColor = Color.Transparent,
                ),
                modifier = Modifier.fillMaxWidth().padding(horizontal = (Grid.base * 2).dp),
            )
            val list = choices.orEmpty()
            if (choices != null && list.isEmpty()) {
                Text("Nothing in your library matches", style = type.body, color = scheme.onSurfaceVariant, modifier = Modifier.padding((Grid.base * 3).dp))
            }
            LazyColumn(Modifier.heightIn(max = LIST_MAX_DP.dp)) {
                items(list, key = { "${it.seed}-${it.id}" }) { c ->
                    ListRow(c.title, c.line, onClick = {
                        onDone()
                        actions.startRadio(c.seed, c.id, c.title)
                    }) {
                        val art = Modifier.size(LIST_ART_DP.dp).clip(androidx.compose.foundation.shape.RoundedCornerShape(LIST_ART_RADIUS_DP.dp))
                        when (c.seed) {
                            RadioSeed.SONG -> Artwork(ArtworkOf.SONG, c.id, LIST_ART_DP.dp, art)
                            RadioSeed.ALBUM -> Artwork(ArtworkOf.ALBUM, c.id, LIST_ART_DP.dp, art)
                            RadioSeed.ARTIST -> Artwork(ArtworkOf.ARTIST, c.id, LIST_ART_DP.dp, art.clip(CircleShape))
                            RadioSeed.PLAYLIST -> PlaylistCover(c.id, art)
                        }
                    }
                }
            }
        }
    }
}

private fun radioChoices(host: CoreHost, query: String): List<RadioChoice> {
    if (query.isEmpty()) {
        return host.core.playlists(0u, SHOWN.toUInt()).map { RadioChoice(RadioSeed.PLAYLIST, it.id, it.name, "Playlist") } +
            host.core.albums(AlbumSort.RECENTLY_ADDED, 0u, SHOWN.toUInt()).map { RadioChoice(RadioSeed.ALBUM, it.id, it.title, "Album · ${it.artist}") }
    }
    val found = host.core.search(query)
    return found.artists.take(SHOWN).map { RadioChoice(RadioSeed.ARTIST, it.id, it.name, "Artist") } +
        found.songs.take(SHOWN).map { RadioChoice(RadioSeed.SONG, it.id, it.title, "Song · ${it.artist}") } +
        found.albums.take(SHOWN).map { RadioChoice(RadioSeed.ALBUM, it.id, it.title, "Album · ${it.artist}") } +
        found.playlists.take(SHOWN).map { RadioChoice(RadioSeed.PLAYLIST, it.id, it.name, "Playlist") }
}

private const val SHOWN = 6
private const val TYPING_MS = 200L
private const val LIST_MAX_DP = 520
