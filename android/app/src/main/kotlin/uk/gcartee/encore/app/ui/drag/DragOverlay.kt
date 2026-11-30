package uk.gcartee.encore.app.ui.drag

import androidx.compose.foundation.layout.widthIn
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.core.PlaylistSummary
import uk.gcartee.encore.tokens.EncoreTokens.Grid

/**
 * Over the pages while something is dragged: a tip by the pointer naming what a drop does,
 * and, in windows without the labelled rail (so no playlists beside the page), a side panel
 * of them that opens when the drag rests at the left edge for 600 ms and closes with the drop
 * (board 43, "Narrow window").
 */
@Composable
fun DragOverlay(drag: DragController, host: CoreHost, needsShelf: Boolean) {
    val payload = drag.payload ?: return
    val type = LocalEncoreType.current
    val density = LocalDensity.current
    var origin by remember { mutableStateOf(androidx.compose.ui.geometry.Offset.Zero) }
    Box(Modifier.fillMaxSize().onGloballyPositioned { origin = it.boundsInRoot().topLeft }) {
        if (needsShelf) {
            val edge = with(density) { EDGE_DP.dp.toPx() }
            val atEdge by remember(drag) { derivedStateOf { drag.pointer?.let { it.x < edge } == true } }
            LaunchedEffect(atEdge) {
                if (atEdge && !drag.shelfOpen) {
                    delay(EDGE_HOLD_MS)
                    drag.shelfOpen = true
                }
            }
            AnimatedVisibility(drag.shelfOpen, enter = slideInHorizontally { -it }, exit = slideOutHorizontally { -it }) {
                Shelf(host)
            }
        }
        val hover = drag.hover
        val at = drag.pointer
        // Item 15: why a target refuses is said after resting on it a moment.
        var explain by remember { mutableStateOf(false) }
        val refused = hover?.resolved?.place as? DropPlace.Refused
        LaunchedEffect(hover?.key, refused) {
            explain = false
            if (refused != null) {
                delay(REFUSAL_AFTER_MS)
                explain = true
            }
        }
        val words = when {
            refused != null -> refused.reason.takeIf { explain }
            hover != null -> dropTip(hover.resolved.place)
            needsShelf && !drag.shelfOpen -> "${dragLabel(payload)} · hold at the left edge for playlists"
            else -> null
        }
        if (words != null && at != null) {
            Surface(
                shape = RoundedCornerShape(16.dp),
                color = MaterialTheme.colorScheme.inverseSurface,
                contentColor = MaterialTheme.colorScheme.inverseOnSurface,
                modifier = Modifier
                    .offset {
                        // Above the drag image, which sits above the finger.
                        IntOffset((at.x - origin.x).roundToInt().coerceAtLeast(0), (at.y - origin.y - TIP_ABOVE_DP.dp.toPx()).roundToInt().coerceAtLeast(0))
                    }
                    .widthIn(max = TIP_MAX_DP.dp)
                    .testTag("drop-tip"),
            ) {
                Text(words, style = type.caption, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp))
            }
        }
    }
}

@Composable
private fun Shelf(host: CoreHost) {
    val playlists = remember { runCatching { host.core.playlists(0u, SHELF_PLAYLISTS) }.getOrDefault(emptyList()) }
    Surface(
        shape = RoundedCornerShape(topEnd = 28.dp, bottomEnd = 28.dp),
        color = MaterialTheme.colorScheme.surfaceContainerHigh,
        shadowElevation = 6.dp,
        modifier = Modifier.width(SHELF_DP.dp).fillMaxHeight().testTag("drop-shelf"),
    ) {
        Column(Modifier.statusBarsPadding().verticalScroll(rememberScrollState()).padding((Grid.base * 1.5f).dp)) {
            DropTargets(playlists, SHELF_LAYER)
        }
    }
}

/** Every place a drag can go that isn't a page: the queue, Liked Songs and playlists. */
@Composable
fun DropTargets(playlists: List<PlaylistSummary>, layer: Int) {
    DropRow("Play next", DropPlace.PlayNext, layer)
    DropRow("Add to Up Next", DropPlace.UpNext(), layer)
    DropRow("Liked Songs", DropPlace.Liked, layer)
    DropRow("+ New playlist", DropPlace.NewPlaylist, layer)
    playlists.forEach { p -> DropRow(p.name, DropPlace.Playlist(p.id, p.name), layer) }
}

@Composable
private fun DropRow(label: String, place: DropPlace, layer: Int) {
    val type = LocalEncoreType.current
    Box(
        Modifier
            .fillMaxWidth()
            .dropZone("row-$layer-$place", layer = layer) { _, _ -> Resolved(place) }
            .heightIn(min = ROW_DP.dp)
            .padding(horizontal = 16.dp),
        contentAlignment = Alignment.CenterStart,
    ) {
        Text(label, style = type.listRowTitle, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

private const val EDGE_DP = 80
private const val EDGE_HOLD_MS = 600L
private const val SHELF_DP = 280
private const val ROW_DP = 48
private const val TIP_ABOVE_DP = 88
private const val TIP_MAX_DP = 280
private const val REFUSAL_AFTER_MS = 600L
private val SHELF_PLAYLISTS = 30u
