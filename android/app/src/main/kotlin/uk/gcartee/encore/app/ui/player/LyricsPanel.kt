package uk.gcartee.encore.app.ui.player

import androidx.compose.runtime.mutableFloatStateOf
import uk.gcartee.encore.app.core.userMessage
import uk.gcartee.encore.core.OnlineLyricsState
import androidx.compose.foundation.layout.heightIn
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.runtime.derivedStateOf
import androidx.compose.ui.draw.clip
import kotlin.math.abs
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import kotlinx.coroutines.flow.first
import androidx.compose.foundation.interaction.DragInteraction
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.drawText
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.combinedClickable
import uk.gcartee.encore.app.ui.input.handPointer
import uk.gcartee.encore.app.ui.input.onCtrlScroll
import uk.gcartee.encore.app.ui.input.onRightClick
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.material3.Button
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.TextButton
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import kotlinx.coroutines.launch
import uk.gcartee.encore.app.ui.components.Haptic
import uk.gcartee.encore.app.ui.components.LocalAppActions
import uk.gcartee.encore.app.ui.components.rememberHaptics
import uk.gcartee.encore.app.ui.components.shareText
import kotlinx.coroutines.delay
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.ui.components.formatDuration
import uk.gcartee.encore.app.ui.onboarding.reduceMotion
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.core.LyricSide
import uk.gcartee.encore.core.LyricWord
import uk.gcartee.encore.core.LyricsSync
import uk.gcartee.encore.core.Song
import uk.gcartee.encore.core.SongLyrics
import uk.gcartee.encore.tokens.EncoreTokens.Grid
import uk.gcartee.encore.tokens.EncoreTokens.Motion.Timing

private sealed interface LyricsLoad {
    data object Loading : LyricsLoad
    data object None : LyricsLoad
    data class Ready(val lyrics: SongLyrics) : LyricsLoad
}

/**
 * Board 10, drawn in place of the artwork on Now Playing (item 8). [position] is the
 * frame-time playing position (ScrubBar's rememberSmoothPosition), read where it is drawn
 * so lines change on time and words fill smoothly without recomposing the list each frame.
 */
@Composable
fun LyricsPanel(
    host: CoreHost,
    song: Song,
    positionMs: Long,
    playing: Boolean,
    durationMs: Long,
    scrubbing: () -> Long?,
    colour: Color,
    onSeek: (Long) -> Unit,
    modifier: Modifier = Modifier,
    // A tap that hit no line: Now Playing brings its faded controls back (item 8).
    onEmptyTap: () -> Unit = {},
) {
    val type = LocalEncoreType.current
    val context = LocalContext.current
    LyricsPrefs.load(context) // once per process
    val emptyTap by rememberUpdatedState(onEmptyTap)
    // Every frame while the lyrics show (rememberFramePosition); a held scrubber leads.
    val clock = rememberFramePosition(positionMs, playing, durationMs)
    val position: () -> Long = { scrubbing() ?: clock.value }
    var load by remember(song.id) { mutableStateOf<LyricsLoad>(LyricsLoad.Loading) }
    val scope = rememberCoroutineScope()
    val actions = LocalAppActions.current
    LaunchedEffect(song.id) {
        load = runCatching { host.core.lyrics(song.id) }.getOrNull()?.let { LyricsLoad.Ready(it) } ?: LyricsLoad.None
    }
    // Ctrl and the wheel: bigger or smaller words, the same setting as Settings, Lyrics.
    val resize = Modifier.onCtrlScroll { bigger ->
        val choice = LyricsPrefs.choice.value
        val next = LyricSize.entries[(choice.size.ordinal + if (bigger) 1 else -1).coerceIn(0, LyricSize.entries.lastIndex)]
        if (next != choice.size) LyricsPrefs.set(context, choice.copy(size = next))
    }
    Box(modifier.testTag(LYRICS_TAG).then(resize).pointerInput(Unit) { detectTapGestures { emptyTap() } }) {
        when (val l = load) {
            LyricsLoad.Loading -> Column(Modifier.fillMaxSize().padding((Grid.base * 2).dp)) {
                // Five shimmer lines.
                repeat(5) { i ->
                    Box(Modifier.padding(vertical = 10.dp).fillMaxWidth(if (i % 2 == 0) 0.9f else 0.65f).height(22.dp).background(colour.copy(alpha = 0.12f), RoundedCornerShape(8.dp)))
                }
            }
            LyricsLoad.None -> Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.Center, horizontalAlignment = Alignment.CenterHorizontally) {
                Text("No lyrics for this song", style = type.sectionHeader, color = colour.copy(alpha = 0.72f))
                // Board 10: a search button, only with an online provider on.
                val online = remember(song.id) { runCatching { host.core.onlineLyrics().state == OnlineLyricsState.READY }.getOrDefault(false) }
                if (online) {
                    TextButton(
                        onClick = {
                            load = LyricsLoad.Loading
                            scope.launch {
                                val found = runCatching { host.core.refreshLyrics(song.id) }
                                found.onFailure { actions.toaster.show(it.userMessage()) }
                                found.onSuccess { if (it == null) actions.toaster.show("Still no lyrics found") }
                                load = found.getOrNull()?.let { LyricsLoad.Ready(it) } ?: LyricsLoad.None
                            }
                        },
                        modifier = Modifier.padding(top = Grid.base.dp).heightIn(min = 48.dp),
                    ) { Text("Search again", color = colour) }
                }
            }
            is LyricsLoad.Ready -> Lines(host, song, l.lyrics, position, colour, onSeek, { emptyTap() }, Modifier.fillMaxSize())
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun Lines(
    host: CoreHost,
    song: Song,
    lyrics: SongLyrics,
    position: () -> Long,
    colour: Color,
    onSeek: (Long) -> Unit,
    onEmptyTap: () -> Unit,
    modifier: Modifier,
) {
    val type = LocalEncoreType.current
    val context = LocalContext.current
    val haptics = rememberHaptics()
    val actions = LocalAppActions.current
    val scope = rememberCoroutineScope()
    val view by LyricsPrefs.choice.collectAsState()
    val lyricStyle = type.lyricLine.copy(fontSize = type.lyricLine.fontSize * view.size.scale, lineHeight = type.lyricLine.lineHeight * view.size.scale)
    // Item 7: lines held and tapped to share, by index.
    var picked by remember(lyrics) { mutableStateOf(listOf<Int>()) }
    val picking = picked.isNotEmpty()
    BackHandler(picking) { picked = emptyList() }
    val still = reduceMotion()
    val synced = lyrics.syncLevel != LyricsSync.UNSYNCED
    // After a tap the highlight moves at once; the player's position catches up a moment
    // later and takes over, so the lines never flick back to where they were.
    var pending by remember { mutableStateOf<Long?>(null) }
    LaunchedEffect(Unit) {
        snapshotFlow { position() }.collect { p ->
            val want = pending
            if (want != null && abs(p - want) < CAUGHT_UP_MS) pending = null
        }
    }
    LaunchedEffect(pending) {
        if (pending != null) {
            delay(PENDING_TIMEOUT_MS)
            pending = null
        }
    }
    // A line lights a moment early, so the change has finished as the singing starts (lyricIndex).
    val current by remember(lyrics) {
        derivedStateOf { if (synced) lyricIndex(lyrics, pending ?: position()) else -1 }
    }
    val list = rememberLazyListState()
    var lastTouchEnd by remember { mutableLongStateOf(0L) }
    var back by remember { mutableStateOf<Long?>(null) }

    // Swiping by hand pauses auto-scroll until 3 s after release (item 8). Only a finger
    // counts: the list's own animated scrolls must not pause it, or it falls behind.
    var dragging by remember { mutableStateOf(false) }
    LaunchedEffect(list) {
        list.interactionSource.interactions.collect { i ->
            when (i) {
                is DragInteraction.Start -> dragging = true
                is DragInteraction.Stop, is DragInteraction.Cancel -> {
                    dragging = false
                    lastTouchEnd = System.currentTimeMillis()
                }
            }
        }
    }
    var placed by remember { mutableStateOf(false) }
    LaunchedEffect(current, picking) {
        // Lines being picked stay where they are.
        if (current < 0 || dragging || picking) return@LaunchedEffect
        if (lastTouchEnd != 0L && System.currentTimeMillis() - lastTouchEnd < Timing.lyricAutoScrollResumeMs) return@LaunchedEffect
        // Item 3: the active line sits about 30 % from the top of what is visible. The
        // list's top padding counts, and the first placement waits for the list's size.
        val height = snapshotFlow { list.layoutInfo.viewportSize.height }.first { it > 0 }
        val offset = list.layoutInfo.beforeContentPadding - (height * ACTIVE_LINE_FROM_TOP).toInt()
        val index = current + if (synced) 0 else 1
        val seen = list.layoutInfo.visibleItemsInfo.firstOrNull { it.index == index }
        when {
            still || !placed -> list.scrollToItem(index, offset)
            // One unhurried glide to the next line instead of a spring that overshoots.
            seen != null -> list.animateScrollBy((seen.offset + offset).toFloat(), tween(LINE_SCROLL_MS, easing = FastOutSlowInEasing))
            else -> list.animateScrollToItem(index, offset)
        }
        placed = true
    }
    LaunchedEffect(back) {
        if (back != null) {
            delay(BACK_PILL_MS)
            back = null
        }
    }

    if (lyrics.instrumental) {
        Box(modifier, contentAlignment = Alignment.Center) { BreathingDots(colour) { 1f } }
        return
    }
    Box(modifier) {
        LazyColumn(state = list, contentPadding = PaddingValues(vertical = 120.dp), modifier = Modifier.fillMaxSize()) {
            if (!synced) item {
                Text("Not synced", style = type.caption, color = colour.copy(alpha = 0.6f), modifier = Modifier.padding(horizontal = (Grid.base * 2).dp))
            }
            itemsIndexed(lyrics.lines) { i, line ->
                val past = synced && i < current
                val active = synced && i == current
                val lineAlpha by animateFloatAsState(
                    when {
                        !synced -> 1f
                        active -> 1f
                        past -> PAST_ALPHA
                        else -> UPCOMING_ALPHA
                    },
                    tween(LINE_FADE_MS),
                    label = "line",
                )
                // The sung line grows a touch; the others settle back, all on one curve.
                val scale by animateFloatAsState(if (active || !synced) 1f else IDLE_SCALE, tween(LINE_FADE_MS, easing = FastOutSlowInEasing), label = "scale")
                val gap = remember(i) { lyrics.gaps.firstOrNull { g -> (g.afterLine?.toInt() ?: -1) == i - 1 } }
                val inGap by remember(i) { derivedStateOf { gap != null && position() in gap.startMs until gap.endMs } }
                val words = remember(line) {
                    if (line.words.isEmpty()) line.text else line.words.joinToString("") { w -> w.text + if (w.spaceAfter) " " else "" }
                }
                val chosen = i in picked
                fun pick() {
                    val next = togglePicked(picked, i)
                    haptics.perform(if (next == picked) Haptic.Reject else Haptic.Tick)
                    picked = next
                }
                fun hold() {
                    if (picking) {
                        pick()
                        return
                    }
                    picked = listOf(i)
                }
                Box(
                    Modifier.fillMaxWidth().padding(horizontal = Grid.base.dp),
                    contentAlignment = if (line.side == LyricSide.OPPOSITE) Alignment.TopEnd else Alignment.TopStart,
                ) {
                Column(
                    Modifier
                        .clip(RoundedCornerShape(LINE_RADIUS_DP.dp))
                        .background(if (chosen) colour.copy(alpha = PICKED_ALPHA) else Color.Transparent)
                        .handPointer()
                        .onRightClick(if (words.isNotBlank()) ({ hold() }) else null)
                        .combinedClickable(
                            enabled = words.isNotBlank(),
                            onLongClickLabel = "Select lines to share",
                            // Item 7: a hold starts picking lines (the press gives its own haptic).
                            onLongClick = { hold() },
                        ) {
                            val start = line.startMs
                            when {
                                picking -> pick()
                                !synced || start == null -> onEmptyTap()
                                else -> {
                                    // Item 7: tap plays from the line and offers the way back.
                                    back = position()
                                    pending = start
                                    onSeek(start)
                                    runCatching { host.core.lyricLineTapped(i.toUInt(), start) }
                                }
                            }
                        }
                        .semantics { if (picking) selected = chosen }
                        .padding(horizontal = Grid.base.dp, vertical = 10.dp),
                    horizontalAlignment = if (line.side == LyricSide.OPPOSITE) Alignment.End else Alignment.Start,
                ) {
                    // Item 6: the dots open and close smoothly instead of popping in, so the
                    // move from an instrumental gap to the next line does not jump.
                    androidx.compose.animation.AnimatedVisibility(
                        inGap,
                        enter = androidx.compose.animation.expandVertically(tween(LINE_FADE_MS)) + fadeIn(tween(LINE_FADE_MS)),
                        exit = androidx.compose.animation.shrinkVertically(tween(LINE_FADE_MS)) + fadeOut(tween(LINE_FADE_MS / 2)),
                    ) {
                        val g = gap
                        BreathingDots(colour) { if (g == null) 0f else ((position() - g.startMs).toFloat() / (g.endMs - g.startMs)).coerceIn(0f, 1f) }
                    }
                    val opposite = line.side == LyricSide.OPPOSITE
                    // A word-timed line is one text like any other, so becoming the sung line
                    // never reflows it; its words fill as they are sung (drawSung). One text
                    // a line, not two a word each in its own layer: the list drew hundreds of
                    // layers and dropped frames on the Tab A7 Lite (25 November 2026).
                    val timed = synced && view.wordByWord && line.words.isNotEmpty()
                    val starts = remember(line) {
                        var at = 0
                        IntArray(line.words.size) { k ->
                            val w = line.words[k]
                            val here = at
                            at += w.text.length + if (w.spaceAfter) 1 else 0
                            here
                        }
                    }
                    val laid = remember(line) { arrayOfNulls<TextLayoutResult>(1) }
                    Text(
                        words,
                        style = lyricStyle,
                        color = colour,
                        textAlign = if (opposite) TextAlign.End else TextAlign.Start,
                        onTextLayout = { laid[0] = it },
                        modifier = Modifier
                            .graphicsLayer {
                                alpha = lineAlpha
                                // Faded straight onto the screen, not drawn into a layer of its
                                // own first: a line is one text, so it looks the same, and a dozen
                                // faded lines no longer cost a dozen layer switches a frame while
                                // the list moves (Tab A7 Lite, 25 November 2026).
                                compositingStrategy = CompositingStrategy.ModulateAlpha
                                scaleX = scale
                                scaleY = scale
                                transformOrigin = TransformOrigin(if (opposite) 1f else 0f, 0.5f)
                            }
                            .let {
                                if (!timed) {
                                    it
                                } else {
                                    it.drawWithContent {
                                        val layout = laid[0]
                                        // Read while drawing: the fill moves every frame without recomposing.
                                        if (active && layout != null) drawSung(layout, line.words, starts, position() + LEAD_MS, colour) else drawContent()
                                    }
                                }
                            },
                    )
                    // Item 5: background vocals, smaller and dimmer, while sung.
                    if (active) line.background.forEach { bg ->
                        Text(bg.text, style = lyricStyle.copy(fontSize = lyricStyle.fontSize * 0.65f), color = colour.copy(alpha = 0.6f))
                    }
                    // Romanization, then translation, where the source has them (States).
                    listOfNotNull(line.pronunciation.takeIf { view.romanization }, line.translation.takeIf { view.translation }).forEach {
                        Text(it, style = lyricStyle.copy(fontSize = lyricStyle.fontSize * 0.6f), color = colour.copy(alpha = 0.6f * lineAlpha))
                    }
                }
                }
            }
            // CORE-API `online_lyrics`: lyrics found online say where from.
            lyrics.provider?.let {
                item {
                    Text("Lyrics from $it", style = type.caption, color = colour.copy(alpha = 0.6f), modifier = Modifier.padding(horizontal = (Grid.base * 2).dp, vertical = Grid.base.dp))
                }
            }
        }
        if (picking) {
            ShareBar(
                count = picked.size,
                onCancel = { picked = emptyList() },
                onText = {
                    val lines = picked.mapNotNull { lyrics.lines.getOrNull(it)?.text }
                    if (!shareText(context, shareLyricText(lines, song.title, song.artist))) actions.toaster.show("Nothing on this device can share it")
                    picked = emptyList()
                },
                onImage = {
                    val lines = picked.mapNotNull { lyrics.lines.getOrNull(it)?.text }
                    // The field's own text colour on its opposite, with no album palette.
                    val light = colour.luminance() > 0.5f
                    val fallback = CardColours((if (light) Color.Black else Color.White).toArgb(), emptyList(), colour.toArgb())
                    val app = context
                    scope.launch {
                        shareLyricImage(app, host, song, lines, fallback)
                            .onFailure { actions.toaster.show("Couldn't make the image") }
                        picked = emptyList()
                    }
                },
                modifier = Modifier.align(Alignment.BottomCenter).padding(start = 8.dp, end = 8.dp, bottom = SHARE_BAR_BOTTOM_DP.dp),
            )
        }
        AnimatedVisibility(back != null && !picking, enter = fadeIn(), exit = fadeOut(), modifier = Modifier.align(Alignment.BottomCenter).padding(bottom = (Grid.base * 2).dp)) {
            val to = back ?: 0L
            Surface(shape = CircleShape, color = colour.copy(alpha = 0.18f), modifier = Modifier.clickable {
                pending = to
                onSeek(to)
                back = null
            }) {
                Text("Back to ${formatDuration(to)}", style = type.buttonLabelSelected, color = colour, modifier = Modifier.padding(horizontal = 16.dp, vertical = 10.dp))
            }
        }
    }
}

/** Item 7: what to do with the picked lines. */
@Composable
private fun ShareBar(count: Int, onCancel: () -> Unit, onText: () -> Unit, onImage: () -> Unit, modifier: Modifier) {
    val type = LocalEncoreType.current
    Surface(shape = RoundedCornerShape(24.dp), color = MaterialTheme.colorScheme.surfaceContainerHigh, modifier = modifier.fillMaxWidth()) {
        Column(Modifier.padding(horizontal = 16.dp, vertical = 8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("$count of $SHARE_LINES_MAX lines", style = type.buttonLabelSelected, modifier = Modifier.weight(1f))
                TextButton(onClick = onCancel) { Text("Cancel") }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                FilledTonalButton(onClick = onText, modifier = Modifier.weight(1f)) { Text("Share text", maxLines = 1) }
                Button(onClick = onImage, modifier = Modifier.weight(1f)) { Text("Share image", maxLines = 1) }
            }
        }
    }
}

/**
 * The sung line: dim, with each word filling left to right across its own sung time and a
 * soft edge leading the fill. Drawn from the line's one text with clips and a gradient, so it
 * needs no layer of its own: the words already sung whole, the word being sung up to its
 * fill, the rest dim.
 */
private fun DrawScope.drawSung(layout: TextLayoutResult, words: List<LyricWord>, starts: IntArray, at: Long, colour: Color) {
    drawText(layout, color = colour.copy(alpha = UPCOMING_ALPHA))
    val cur = words.indexOfLast { it.startMs <= at }
    if (cur < 0) return
    val w = words[cur]
    val end = layout.layoutInput.text.length - 1
    if (end < 0) return
    val first = starts[cur].coerceIn(0, end)
    val last = (starts[cur] + w.text.length - 1).coerceIn(first, end)
    val row = layout.getLineForOffset(first)
    val top = layout.getLineTop(row)
    val bottom = layout.getLineBottom(row)
    val wide = size.width * 2f
    // The rows above, and the words before it on its row, are sung: whole.
    if (row > 0) clipRect(left = -wide, top = -wide, right = wide, bottom = top) { drawText(layout, color = colour) }
    val left = layout.getBoundingBox(first).left
    val right = layout.getBoundingBox(last).right
    clipRect(left = -wide, top = top, right = left, bottom = bottom) { drawText(layout, color = colour) }
    // The word itself, up to its fill, with the soft edge just ahead.
    val edge = FILL_EDGE_DP.dp.toPx()
    val fill = ((at - w.startMs).toFloat() / (w.endMs - w.startMs).coerceAtLeast(1)).coerceIn(0f, 1f)
    if (fill <= 0f) return
    val x = left + (right - left + edge) * fill
    clipRect(left = left, top = top, right = right + WORD_OVERHANG_DP.dp.toPx(), bottom = bottom) {
        if (fill >= 1f) {
            drawText(layout, color = colour)
        } else {
            drawText(layout, brush = Brush.horizontalGradient(0f to colour, 1f to colour.copy(alpha = 0f), startX = x - edge, endX = x))
        }
    }
}

/** A glyph's edge can reach a little past its box; the word's clip leaves it that room. */
private const val WORD_OVERHANG_DP = 2

/** The soft edge at the front of a word's fill. */
private const val FILL_EDGE_DP = 14

/** Item 6: three dots breathe in time and fill one by one before the next line. */
@Composable
private fun BreathingDots(colour: Color, progress: () -> Float) {
    // With animations off the dots keep their size; they still fill as the gap passes.
    val breathe by if (reduceMotion()) {
        remember { mutableFloatStateOf(1f) }
    } else {
        rememberInfiniteTransition(label = "dots").animateFloat(0.85f, 1.15f, infiniteRepeatable(tween(900), RepeatMode.Reverse), label = "b")
    }
    // Drawn, not composed: each dot brightens smoothly as its third of the gap passes.
    androidx.compose.foundation.Canvas(Modifier.padding(vertical = 8.dp).size(width = DOTS_W_DP.dp, height = DOTS_H_DP.dp).clearAndSetSemantics { }) {
        val p = progress()
        val r = 5.dp.toPx() * breathe
        val step = 20.dp.toPx()
        repeat(3) { i ->
            val lit = ((p - i / 3f) * 3f).coerceIn(0f, 1f)
            drawCircle(colour.copy(alpha = 0.35f + 0.65f * lit), r, androidx.compose.ui.geometry.Offset(r + 2.dp.toPx() + i * step, size.height / 2))
        }
    }
}

/** The lyrics view, for tests. */
internal const val LYRICS_TAG = "lyrics-panel"
private const val PICKED_ALPHA = 0.18f
/** Above the view's faded bottom edge. */
private const val SHARE_BAR_BOTTOM_DP = 32
private const val PAST_ALPHA = 0.4f
private const val UPCOMING_ALPHA = 0.55f
private const val LEAD_MS = 150L

/**
 * The line being sung at [positionMs]: lit a moment early, so the change has finished as the
 * singing starts. -1 before the first line. Sleep mode uses the same timing.
 */
internal fun lyricIndex(lyrics: SongLyrics, positionMs: Long): Int =
    lyrics.lines.indexOfLast { (it.startMs ?: Long.MAX_VALUE) <= positionMs + LEAD_MS }
private const val LINE_SCROLL_MS = 650
private const val LINE_FADE_MS = 450
private const val IDLE_SCALE = 0.96f
private const val DOTS_W_DP = 56
private const val DOTS_H_DP = 16
private const val BACK_PILL_MS = 4_000L

private const val ACTIVE_LINE_FROM_TOP = 0.3f
private const val CAUGHT_UP_MS = 1_000L
private const val PENDING_TIMEOUT_MS = 2_000L
private const val LINE_RADIUS_DP = 16
