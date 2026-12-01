package uk.gcartee.encore.wear

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.rotary.onRotaryScrollEvent
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.wear.compose.foundation.BasicSwipeToDismissBox
import androidx.wear.compose.foundation.pager.VerticalPager
import androidx.wear.compose.foundation.pager.rememberPagerState
import androidx.wear.compose.foundation.requestFocusOnHierarchyActive
import androidx.wear.compose.material3.AnimatedPage
import androidx.wear.compose.material3.AppScaffold
import androidx.wear.compose.material3.Icon
import androidx.wear.compose.material3.MaterialTheme
import androidx.wear.compose.material3.PagerScaffoldDefaults
import androidx.wear.compose.material3.ScreenScaffold
import androidx.wear.compose.material3.Text
import androidx.wear.compose.material3.VerticalPagerScaffold
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.StateFlow
import uk.gcartee.encore.wearlink.KeptSong
import uk.gcartee.encore.wearlink.Mixes
import uk.gcartee.encore.wearlink.NowPlaying
import uk.gcartee.encore.wearlink.WatchPrivacy
import uk.gcartee.encore.wearlink.WearCommand

/** One step of the crown or bezel: this many scroll pixels turn the volume one step. */
private const val VOLUME_STEP_PX = 48f
private const val VOLUME_MIN_GAP_MS = 120L
private const val VOLUME_SHOWN_MS = 1_200L
private const val SENTENCE_SHOWN_MS = 4_000L
private const val LOCK_CHECK_MS = 3_000L
private const val RING_TICK_MS = 1_000L
private const val RING_IDLE_MS = 10_000L

/** What the app shows: Now Playing's pages, or one of the lists over them. */
internal enum class Screen { NowPlaying, PlayOn, Kept }

@Composable
fun NowPlayingApp(locked: StateFlow<Boolean>, checkLocked: () -> Unit, send: (WearCommand) -> Unit) {
    NowPlayingApp(locked, checkLocked, send, start = Screen.NowPlaying)
}

/** [start] is where it opens: Now Playing, except in the debug build's screenshots. */
@Composable
internal fun NowPlayingApp(
    locked: StateFlow<Boolean>,
    checkLocked: () -> Unit,
    send: (WearCommand) -> Unit,
    start: Screen,
) {
    val context = LocalContext.current
    val now by WatchStore.now.collectAsState()
    val mixes by WatchStore.mixes.collectAsState()
    val isLocked by locked.collectAsState()
    val coverVersion by WatchStore.coverVersion.collectAsState()
    val cover: ImageBitmap? = remember(coverVersion) { WatchStore.cover(context)?.asImageBitmap() }
    // The lock can come on while the screen shows: look again every few seconds.
    LaunchedEffect(Unit) {
        while (true) {
            delay(LOCK_CHECK_MS)
            checkLocked()
        }
    }
    val kept by KeptStore.songs.collectAsState()
    LaunchedEffect(Unit) { KeptStore.load(context) }
    var screen by rememberSaveable { mutableStateOf(start) }
    AppScaffold {
        if (screen != Screen.NowPlaying) {
            // Swiping right, or the side button, goes back.
            BackHandler { screen = Screen.NowPlaying }
            BasicSwipeToDismissBox(onDismissed = { screen = Screen.NowPlaying }) { background ->
                Box(Modifier.fillMaxSize().background(Color.Black)) {
                    if (!background) {
                        if (screen == Screen.PlayOn) PlayOnScreen(isLocked, send) else KeptScreen(isLocked)
                    }
                }
            }
        } else {
            val n = now
            if (n == null || n.isEmpty) {
                // Mixes only once the phone has been heard from, and never on a locked watch.
                val offered = if (n != null && WatchPrivacy.showMixes(isLocked)) mixes else Mixes.EMPTY
                Empty(heard = n != null, offered, kept, send, onKept = { screen = Screen.Kept })
            } else {
                val showSong = WatchPrivacy.showSong(isLocked, n)
                val pager = rememberPagerState(pageCount = { 2 })
                VerticalPagerScaffold(pagerState = pager, pageIndicatorAnimationSpec = PagerScaffoldDefaults.FadeOutAnimationSpec) {
                    VerticalPager(state = pager, rotaryScrollableBehavior = null) { page ->
                        AnimatedPage(pageIndex = page, pagerState = pager) {
                            if (page == 0) {
                                // The ring goes round the edge, where the time would sit.
                                ScreenScaffold(timeText = {}) { NowPlayingPage(n, showSong, send) }
                            } else {
                                MorePage(
                                    n = n,
                                    showSong = showSong,
                                    cover = if (showSong) cover else null,
                                    mixes = if (WatchPrivacy.showMixes(isLocked)) mixes else Mixes.EMPTY,
                                    kept = kept.size,
                                    send = send,
                                    open = { screen = it },
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

/**
 * Nothing playing: what to do about it. With the phone heard from, the mixes and Liked Songs
 * start it from here; songs kept on the watch play without it.
 */
@Composable
private fun Empty(heard: Boolean, mixes: Mixes, kept: List<KeptSong>, send: (WearCommand) -> Unit, onKept: () -> Unit) {
    val hasMixes = mixes.mixes.isNotEmpty() || mixes.likedSongs
    val words = if (heard && hasMixes) {
        stringResource(R.string.nothing_playing)
    } else {
        stringResource(R.string.open_on_phone, stringResource(R.string.app_name))
    }
    if (!hasMixes && kept.isEmpty()) {
        Box(Modifier.fillMaxSize().padding(24.dp), contentAlignment = Alignment.Center) { MarkAndSentence(words) }
        return
    }
    WatchList { spec ->
        item { MarkAndSentence(words) }
        if (kept.isNotEmpty()) {
            item {
                WideButton(
                    spec,
                    stringResource(R.string.on_this_watch),
                    icon = R.drawable.sym_watch,
                    line = keptCount(kept.size),
                    onClick = onKept,
                )
            }
        }
        mixItems(spec, mixes, send)
    }
}

/** A step of the volume to show, [at] telling one turn from the next. */
private data class Turn(val up: Boolean, val at: Long)

@Composable
private fun NowPlayingPage(n: NowPlaying, showSong: Boolean, send: (WearCommand) -> Unit) {
    val turned = remember { mutableFloatStateOf(0f) }
    val lastStep = remember { mutableLongStateOf(0L) }
    var turn by remember { mutableStateOf<Turn?>(null) }
    LaunchedEffect(turn) {
        if (turn != null) {
            delay(VOLUME_SHOWN_MS)
            turn = null
        }
    }
    val sentence = newSentence()
    val haptics = LocalHapticFeedback.current
    val volumeHint = stringResource(R.string.volume_hint)
    Box(
        Modifier
            .fillMaxSize()
            // Mock-up 50, screen 4: the crown or bezel sets the phone's volume.
            .onRotaryScrollEvent { event ->
                turned.floatValue += event.verticalScrollPixels
                val at = System.currentTimeMillis()
                if (kotlin.math.abs(turned.floatValue) >= VOLUME_STEP_PX && at - lastStep.longValue >= VOLUME_MIN_GAP_MS) {
                    val up = turned.floatValue > 0
                    send(WearCommand.Volume(up))
                    haptics.performHapticFeedback(HapticFeedbackType.SegmentTick)
                    turn = Turn(up, at)
                    turned.floatValue = 0f
                    lastStep.longValue = at
                }
                true
            }
            .requestFocusOnHierarchyActive()
            .focusable()
            .semantics { contentDescription = volumeHint },
        contentAlignment = Alignment.Center,
    ) {
        WavyRing(progressOf(n), n.isPlaying)
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
            if (showSong) {
                // Each line is as wide as the round screen is at its height.
                SongName(n.artist, MaterialTheme.typography.labelSmall, Muted, Modifier.fillMaxWidth(ARTIST_WIDTH))
                SongName(
                    n.title,
                    MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.SemiBold),
                    Words,
                    Modifier.fillMaxWidth(TITLE_WIDTH).semantics { heading() },
                )
                if (n.line.isNotBlank()) LyricLine(n.line)
            } else {
                // Locked: the name and the controls only.
                MarkAndSentence(stringResource(R.string.app_name))
            }
            Spacer(Modifier.height(if (smallWatch()) 4.dp else 8.dp))
            Transport(
                playing = n.isPlaying,
                onPrevious = { send(WearCommand.Previous) },
                onPlayPause = { send(if (n.isPlaying) WearCommand.Pause else WearCommand.Play) },
                onNext = { send(WearCommand.Next) },
            )
        }
        val shown = turn
        if (shown != null) {
            Pill(
                stringResource(R.string.volume),
                icon = if (shown.up) R.drawable.sym_volume_up else R.drawable.sym_volume_down,
            )
        } else if (sentence != null) {
            Pill(sentence)
        }
    }
}

/** The line being sung, in two lines; one on a small watch with large text. */
@Composable
private fun LyricLine(line: String) {
    val tight = smallWatch() && LocalDensity.current.fontScale > LARGE_TEXT
    Text(
        "“$line”",
        style = MaterialTheme.typography.bodySmall,
        color = Lilac,
        fontStyle = FontStyle.Italic,
        maxLines = if (tight) 1 else 2,
        overflow = TextOverflow.Ellipsis,
        textAlign = TextAlign.Center,
        modifier = Modifier.fillMaxWidth(LINE_WIDTH).padding(top = 2.dp),
    )
}

/** A short answer over the top of Now Playing: a volume step, or a sentence from the phone. */
@Composable
private fun BoxScope.Pill(text: String, icon: Int? = null) {
    val top = LocalConfiguration.current.screenHeightDp * PILL_TOP
    Row(
        Modifier
            .align(Alignment.TopCenter)
            .padding(top = top.dp)
            .fillMaxWidth(PILL_WIDTH)
            .background(MaterialTheme.colorScheme.surfaceContainerHigh, RoundedCornerShape(24.dp))
            .padding(horizontal = 12.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (icon != null) {
            Icon(painterResource(icon), contentDescription = null, modifier = Modifier.size(20.dp))
            Spacer(Modifier.width(6.dp))
        }
        Text(
            text,
            style = MaterialTheme.typography.labelSmall,
            color = Words,
            textAlign = TextAlign.Center,
            maxLines = 3,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

/** A sentence that arrived while this page shows, for a few seconds. */
@Composable
private fun newSentence(): String? {
    val said by WatchStore.notice.collectAsState()
    // One already there when the page opens is old news.
    val before = remember { said }
    var shown by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(said) {
        val heard = said
        if (heard != null && heard != before) {
            shown = heard.text
            delay(SENTENCE_SHOWN_MS)
            shown = null
        }
    }
    return shown
}

/** How far into the song, looked at again every second while it plays. */
@Composable
private fun progressOf(n: NowPlaying): Float {
    val nowMs by produceState(System.currentTimeMillis(), n) {
        while (true) {
            value = System.currentTimeMillis()
            delay(if (n.isPlaying) RING_TICK_MS else RING_IDLE_MS)
        }
    }
    return n.progressAt(nowMs)
}

private const val ARTIST_WIDTH = 0.58f
private const val TITLE_WIDTH = 0.7f
private const val LINE_WIDTH = 0.76f
private const val PILL_WIDTH = 0.68f
private const val PILL_TOP = 0.1f
private const val LARGE_TEXT = 1.1f
