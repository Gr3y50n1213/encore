package uk.gcartee.encore.app.ui.player

import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.playback.PlaybackHub
import uk.gcartee.encore.app.playback.PlayerState
import uk.gcartee.encore.app.ui.components.Artwork
import uk.gcartee.encore.app.ui.components.SongName
import uk.gcartee.encore.app.ui.drag.DropPlace
import uk.gcartee.encore.app.ui.drag.Resolved
import uk.gcartee.encore.app.ui.drag.dropZone
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.core.ArtworkOf
import uk.gcartee.encore.tokens.EncoreTokens.Grid

/**
 * Boards 29 and 36: the full transport that stands in for the mini player on a half-open
 * foldable: below the hinge in tabletop, and on the other side of it in book posture.
 */
@Composable
fun FoldPlayer(host: CoreHost, state: PlayerState, onExpand: () -> Unit, modifier: Modifier = Modifier) {
    val entry = state.entry ?: return
    val song = entry.song
    val context = LocalContext.current
    val type = LocalEncoreType.current
    val ink = MaterialTheme.colorScheme.onSurface
    val smooth = rememberSmoothPosition(state.positionMs, state.isPlaying, state.durationMs)
    var scrubbing by remember { mutableStateOf<Long?>(null) }
    BoxWithConstraints(
        modifier
            .testTag("fold-player")
            // Board 43: a drop on the player plays next.
            .dropZone("fold-player") { _, _ -> Resolved(DropPlace.PlayNext) },
    ) {
        val art = if (maxHeight >= TALL_DP.dp) BIG_ART_DP.dp else SMALL_ART_DP.dp
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = (Grid.base * 3).dp, vertical = Grid.base.dp),
            verticalArrangement = Arrangement.Center,
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Row(
                Modifier.widthLimit().clickable(onClickLabel = "Open Now Playing", onClick = onExpand).heightIn(min = art),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Artwork(ArtworkOf.SONG, song.id, art, Modifier.size(art), cornerRadius = 16.dp)
                Spacer(Modifier.width((Grid.base * 2).dp))
                Column(Modifier.weight(1f)) {
                    SongName(song.title, Modifier.fillMaxWidth(), style = type.nowPlayingTitle, color = ink)
                    SongName(song.artist, Modifier.fillMaxWidth(), style = type.nowPlayingSubtitle, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            ScrubBar(
                positionMs = state.positionMs,
                durationMs = state.durationMs,
                playing = state.isPlaying,
                colour = MaterialTheme.colorScheme.primary,
                onSeek = { PlaybackHub.seekTo(context, it) },
                onScrub = { scrubbing = it },
                modifier = Modifier.widthLimit(),
                buffering = state.buffering,
                smooth = { smooth.value },
            )
            Box(contentAlignment = Alignment.Center) {
                TransportRow(
                    playing = state.isPlaying,
                    loading = state.buffering,
                    onPrevious = { PlaybackHub.previous(context) },
                    onToggle = { PlaybackHub.togglePlay(context) },
                    onNext = { PlaybackHub.next(context) },
                    onScan = { forward, active -> if (active) PlaybackHub.startScan(context, forward) else PlaybackHub.stopScan(context) },
                    container = MaterialTheme.colorScheme.primary,
                    onContainer = MaterialTheme.colorScheme.onPrimary,
                    size = TransportSize.Medium,
                )
            }
        }
    }
}

/** A wide pane keeps the transport within reach of the middle. */
private fun Modifier.widthLimit(): Modifier = widthIn(max = MOST_WIDE_DP.dp).fillMaxWidth()

private const val TALL_DP = 360
private const val BIG_ART_DP = 96
private const val SMALL_ART_DP = 56
private const val MOST_WIDE_DP = 560
