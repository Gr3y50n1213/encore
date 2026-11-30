package uk.gcartee.encore.app.ui.player

import androidx.compose.runtime.collectAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.dp
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.playback.PlaybackHub
import uk.gcartee.encore.app.playback.PlayerState
import uk.gcartee.encore.app.ui.components.ConnectedButtons
import uk.gcartee.encore.app.ui.components.GroupButton
import uk.gcartee.encore.app.ui.components.fadingEdges
import uk.gcartee.encore.app.ui.components.formatDuration
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.tokens.EncoreTokens.Grid

/** The supporting pane's three views (board 29, item 4). */
enum class PaneView(val label: String) { UpNext("Up next"), Lyrics("Lyrics"), Info("Info") }

/**
 * Board 29, item 4: on a Large window (1200 dp and wider) Up next, Lyrics and Info stay
 * docked in a 340 dp pane beside the page, on the album's colours. Songs dragged from the
 * page drop straight into its queue (board 43).
 */
@Composable
fun SupportingPane(host: CoreHost, state: PlayerState, modifier: Modifier = Modifier) {
    val entry = state.entry ?: return
    val song = entry.song
    val context = LocalContext.current
    val type = LocalEncoreType.current
    val colours = rememberFieldColours(host, song.albumId)
    val content = colours.text
    var view by rememberSaveable { mutableStateOf(PaneView.UpNext) }
    val remote by uk.gcartee.encore.app.playback.RemoteControl.device.collectAsState()
    Box(modifier.clip(RoundedCornerShape(PANE_CORNER_DP.dp)).testTag("supporting-pane")) {
        AlbumField(colours, Modifier.matchParentSize())
        FieldSheetTheme(colours) {
            Column(Modifier.fillMaxSize().padding(Grid.base.dp)) {
                ConnectedButtons(
                    PaneView.entries.map { v ->
                        val on = v == view
                        GroupButton(
                            v.label,
                            container = if (on) content else content.copy(alpha = 0.16f),
                            content = if (on) colours.base else content,
                        ) { view = v }
                    },
                    height = TOGGLE_DP.dp,
                    modifier = Modifier.semantics { stateDescription = "${view.label} shown" },
                )
                val rest = Modifier.weight(1f).fillMaxWidth().padding(top = Grid.base.dp)
                when (view) {
                    PaneView.UpNext -> remote?.let { d -> RemoteQueuePanel(host, d, content, rest.fadingEdges()) }
                        ?: QueuePanel(host, content, onPlayer = { view = PaneView.Lyrics }, modifier = rest.fadingEdges(), onColour = colours.base, layer = 0)
                    PaneView.Lyrics -> LyricsPanel(host, song, state.positionMs, state.isPlaying, state.durationMs, { null }, content, onSeek = { PlaybackHub.seekAndPlay(context, it) }, modifier = rest.fadingEdges())
                    PaneView.Info -> Column(
                        rest.verticalScroll(rememberScrollState()).padding(horizontal = Grid.base.dp),
                        verticalArrangement = Arrangement.spacedBy((Grid.base * 1.5f).dp),
                    ) {
                        Text(song.title, style = type.sheetTitle, color = content, modifier = Modifier.semantics { heading() })
                        listOf(
                            "Artist" to song.artist,
                            "Album" to song.albumTitle,
                            "Year" to song.year?.toString(),
                            "Track" to song.trackNumber?.toString(),
                            "Length" to formatDuration(song.durationMs),
                            "Format" to song.container?.uppercase(),
                            "Lyrics" to if (song.hasLyrics) "In your library" else null,
                        ).forEach { (name, value) ->
                            if (!value.isNullOrBlank()) Column {
                                Text(name, style = type.caption, color = colours.secondary)
                                Text(value, style = type.body, color = content)
                            }
                        }
                    }
                }
            }
        }
    }
}

private const val PANE_CORNER_DP = 28
private const val TOGGLE_DP = 48
