package uk.gcartee.encore.app.ui.library

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import kotlinx.coroutines.launch
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.userMessage
import uk.gcartee.encore.app.ui.components.Artwork
import uk.gcartee.encore.app.ui.components.Haptic
import uk.gcartee.encore.app.ui.components.Icons
import uk.gcartee.encore.app.ui.components.LocalAppActions
import uk.gcartee.encore.app.ui.components.ROW_ART_DP
import uk.gcartee.encore.app.ui.components.rememberHaptics
import uk.gcartee.encore.app.ui.components.topBarsPadding
import uk.gcartee.encore.app.ui.components.statusBarBacking
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.core.ArtworkOf
import uk.gcartee.encore.core.PlaylistDetail
import uk.gcartee.encore.tokens.EncoreTokens.Grid
import kotlin.math.roundToInt

/** [this] with the item at [from] moved to [to], as the core's move_in_playlist does it. */
fun <T> List<T>.moved(from: Int, to: Int): List<T> {
    if (from !in indices) return this
    val out = toMutableList()
    val item = out.removeAt(from)
    out.add(to.coerceIn(0, out.size), item)
    return out
}

/**
 * A held row at [index], [offset] pixels from its place, in rows [rowHeight] tall: how far
 * it has moved down the list and what is left of the offset. It swaps once it is past half
 * of a neighbour.
 */
fun dragStep(index: Int, offset: Float, rowHeight: Float, last: Int): Pair<Int, Float> {
    var at = index
    var left = offset
    if (rowHeight <= 0f) return at to left
    while (left > rowHeight / 2f && at < last) {
        at++
        left -= rowHeight
    }
    while (left < -rowHeight / 2f && at > 0) {
        at--
        left += rowHeight
    }
    return at to left
}

/**
 * Reordering a playlist (PLAN-UX gesture table: the drag starts on the handle only). Each
 * row also has Move up and Move down buttons, for a remote, a switch or TalkBack. Every
 * move is one core call with an Undo, and syncs like any playlist edit.
 */
@Composable
fun ReorderPlaylist(host: CoreHost, detail: PlaylistDetail, onChanged: () -> Unit, onDone: () -> Unit, contentPadding: PaddingValues) {
    val actions = LocalAppActions.current
    val type = LocalEncoreType.current
    val haptics = rememberHaptics()
    val scope = rememberCoroutineScope()
    val list = rememberLazyListState()
    var order by remember(detail) { mutableStateOf(detail.entries) }
    var held by remember(detail) { mutableStateOf<Int?>(null) }
    var start by remember(detail) { mutableStateOf(0) }
    var offset by remember(detail) { mutableFloatStateOf(0f) }
    BackHandler(onBack = onDone)

    fun commit(from: Int, to: Int) {
        if (from == to) return
        runCatching { host.core.moveInPlaylist(detail.playlist.id, from.toUInt(), to.toUInt()) }
            .onSuccess { r ->
                onChanged()
                actions.toaster.show("Moved") { r.editId?.let { runCatching { host.core.undo(it) } }; onChanged() }
            }
            .onFailure {
                order = detail.entries
                haptics.perform(Haptic.Reject)
                actions.toaster.show(it.userMessage())
            }
    }

    fun step(from: Int, to: Int) {
        if (to !in order.indices) return
        haptics.perform(Haptic.Tick)
        order = order.moved(from, to)
        commit(from, to)
    }

    LazyColumn(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.surface).statusBarBacking(list, MaterialTheme.colorScheme.surface), state = list, contentPadding = PaddingValues(bottom = contentPadding.calculateBottomPadding() + (Grid.base * 2).dp)) {
        item(key = "head") {
            Row(Modifier.fillMaxWidth().topBarsPadding().padding((Grid.base * 2).dp), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text("Reorder songs", style = type.sheetTitle, modifier = Modifier.semantics { heading() })
                    Text(detail.playlist.name, style = type.body, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                FilledTonalButton(onClick = onDone, modifier = Modifier.heightIn(min = 48.dp)) { Text("Done") }
            }
        }
        // The entry's place when the page was read names its row while it moves.
        itemsIndexed(order, key = { _, e -> e.position.toInt() }) { index, entry ->
            val key = entry.position.toInt()
            val isHeld = held == key
            val at by rememberUpdatedState(index)
            val title = entry.song?.title ?: "A song that's no longer in your library"
            Row(
                Modifier
                    .animateItem(fadeInSpec = null, fadeOutSpec = null, placementSpec = if (isHeld) null else androidx.compose.animation.core.spring())
                    .zIndex(if (isHeld) 1f else 0f)
                    .graphicsLayer { translationY = if (isHeld) offset else 0f }
                    .fillMaxWidth()
                    .background(if (isHeld) MaterialTheme.colorScheme.surfaceContainerHighest else Color.Transparent)
                    .heightIn(min = ROW_DP.dp)
                    .padding(start = (Grid.base * 2).dp)
                    .semantics(mergeDescendants = true) {
                        customActions = listOf(
                            CustomAccessibilityAction("Move up") { step(at, at - 1); true },
                            CustomAccessibilityAction("Move down") { step(at, at + 1); true },
                        )
                    },
                verticalAlignment = Alignment.CenterVertically,
            ) {
                entry.song?.let {
                    Artwork(ArtworkOf.SONG, it.id, ROW_ART_DP.dp, Modifier.size(ROW_ART_DP.dp))
                    Spacer(Modifier.width((Grid.base * 1.5f).dp))
                }
                Column(Modifier.weight(1f)) {
                    Text(title, style = type.listRowTitle, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    entry.song?.let { Text(it.artist, style = type.caption, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis) }
                }
                IconButton(onClick = { step(index, index - 1) }, enabled = index > 0) {
                    Icon(Icons.expandLess(), contentDescription = "Move $title up")
                }
                IconButton(onClick = { step(index, index + 1) }, enabled = index < order.lastIndex) {
                    Icon(Icons.expandMore(), contentDescription = "Move $title down")
                }
                Icon(
                    Icons.dragHandle(),
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier
                        .heightIn(min = ROW_DP.dp)
                        .padding(horizontal = 12.dp)
                        .pointerInput(key, detail) {
                            detectDragGestures(
                                onDragStart = {
                                    haptics.perform(Haptic.DragStart)
                                    start = at
                                    offset = 0f
                                    held = key
                                },
                                onDragEnd = {
                                    val to = order.indexOfFirst { it.position.toInt() == key }
                                    haptics.perform(Haptic.ScrubEnd)
                                    held = null
                                    offset = 0f
                                    commit(start, to)
                                },
                                onDragCancel = {
                                    held = null
                                    offset = 0f
                                    order = detail.entries
                                },
                            ) { change, amount ->
                                change.consume()
                                offset += amount.y
                                val from = order.indexOfFirst { it.position.toInt() == key }
                                val row = list.layoutInfo.visibleItemsInfo.firstOrNull { it.key == key }
                                val height = row?.size?.toFloat() ?: return@detectDragGestures
                                val (to, left) = dragStep(from, offset, height, order.lastIndex)
                                if (to != from) {
                                    haptics.perform(Haptic.Tick)
                                    // Keep the list still: it would follow the first row's key.
                                    list.requestScrollToItem(list.firstVisibleItemIndex, list.firstVisibleItemScrollOffset)
                                    order = order.moved(from, to)
                                    offset = left
                                }
                                // Near an edge the list scrolls under the held row.
                                val top = row.offset + offset
                                val edge = height
                                val info = list.layoutInfo
                                val speed = when {
                                    top < info.viewportStartOffset + edge / 2 && amount.y < 0 -> -(height / SCROLL_SHARE).roundToInt()
                                    top + height > info.viewportEndOffset - edge && amount.y > 0 -> (height / SCROLL_SHARE).roundToInt()
                                    else -> 0
                                }
                                if (speed != 0) scope.launch { offset += list.scrollBy(speed.toFloat()) }
                            }
                        },
                )
            }
        }
    }
}

private const val ROW_DP = 64
private const val SCROLL_SHARE = 4f
