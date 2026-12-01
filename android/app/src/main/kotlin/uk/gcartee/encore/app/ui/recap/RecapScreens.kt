@file:OptIn(androidx.compose.material3.ExperimentalMaterial3ExpressiveApi::class, androidx.compose.foundation.layout.ExperimentalLayoutApi::class)

package uk.gcartee.encore.app.ui.recap

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.PageSize
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.SubcomposeLayout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.lerp
import androidx.compose.ui.unit.min
import kotlin.math.abs
import kotlinx.coroutines.launch
import uk.gcartee.encore.app.recap.RecapFormat
import uk.gcartee.encore.app.recap.RecapPage
import uk.gcartee.encore.app.recap.RecapPages
import uk.gcartee.encore.app.recap.RecapWords
import uk.gcartee.encore.app.recap.SharePictureKind
import uk.gcartee.encore.app.recap.SnippetState
import uk.gcartee.encore.app.ui.components.Artwork
import uk.gcartee.encore.app.ui.components.GroupButton
import uk.gcartee.encore.app.ui.components.Icons
import uk.gcartee.encore.core.ArtworkOf

/** What the story is doing, for a screen to draw. */
@Immutable
data class RecapStatus(
    /** Reduce Motion, TalkBack, a TV or a picture: nothing moves by itself. */
    val still: Boolean = false,
    val tv: Boolean = false,
    val talkBack: Boolean = false,
    val soundOn: Boolean = true,
    /** The song this screen's sound is on. */
    val hearing: String? = null,
    val sound: SnippetState = SnippetState.SILENT,
    val paused: Boolean = false,
    /** A finger held down: the top controls hide. */
    val chromeHidden: Boolean = false,
    /** Resumed part way: "Start over" is offered. */
    val startOver: Boolean = false,
    val saving: Boolean = false,
    val saved: Boolean = false,
) {
    fun playing(key: String?): Boolean = key != null && key == hearing && soundOn && !paused && sound == SnippetState.PLAYING

    /** Why a chosen song is quiet; null when it isn't. */
    fun note(key: String?): String? = when {
        !soundOn -> "Sound off"
        key == null || key != hearing -> null
        sound == SnippetState.OFFLINE -> "Offline"
        sound == SnippetState.GONE -> "Not in your library now"
        else -> null
    }
}

/** What a screen's buttons do. */
@Immutable
class RecapActions(
    val next: () -> Unit = {},
    val previous: () -> Unit = {},
    val restart: () -> Unit = {},
    val close: () -> Unit = {},
    val toggleSound: () -> Unit = {},
    /** A song was chosen to hear: play its snippet, or pause it. */
    val hear: (String) -> Unit = {},
    val playAlbum: () -> Unit = {},
    val playPlaylist: (shuffle: Boolean) -> Unit = {},
    val playFrom: (Int) -> Unit = {},
    val savePlaylist: () -> Unit = {},
    val share: (SharePictureKind) -> Unit = {},
    val savePicture: (SharePictureKind) -> Unit = {},
    val toPlaylist: () -> Unit = {},
    val watchAgain: () -> Unit = {},
)

/**
 * One screen of the recap, whole: its colours, the progress bar, the top row and the
 * screen itself. A window at least 700 dp wide and wider than it is tall gets the two-pane
 * layout (tablets on their side, TVs); the rest a single column. Screens cross-fade on the
 * expressive springs.
 */
@Composable
fun RecapScreen(
    view: RecapView,
    index: Int,
    status: RecapStatus,
    actions: RecapActions,
    progress: () -> Float,
    snippetProgress: () -> Float,
    insets: PaddingValues,
    modifier: Modifier = Modifier,
) {
    val fade = MaterialTheme.motionScheme.defaultEffectsSpec<Float>()
    val grow = MaterialTheme.motionScheme.defaultSpatialSpec<Float>()
    BoxWithConstraints(modifier.fillMaxSize()) {
        val zoom = zoomFor(maxWidth, maxHeight)
        AnimatedContent(
            targetState = index.coerceIn(0, view.pages.lastIndex),
            transitionSpec = {
                if (status.still) {
                    EnterTransition.None togetherWith ExitTransition.None
                } else {
                    (fadeIn(fade) + scaleIn(grow, initialScale = 0.94f)) togetherWith fadeOut(fade)
                }
            },
            modifier = Modifier.fillMaxSize(),
            label = "recap screen",
        ) { i ->
            val page = view.pages[i]
            RecapSkin(view.tones(roleOf(page))) {
                val ground by animateColorAsState(MaterialTheme.colorScheme.surface, tween(if (status.still) 0 else 400), label = "ground")
                Box(Modifier.fillMaxSize().background(ground).padding(insets)) {
                    Zoomed(zoom) { wide ->
                        Column(Modifier.widthIn(max = if (wide) WIDE_MAX else COLUMN_MAX).fillMaxSize()) {
                            val chrome = Modifier.alpha(if (status.chromeHidden) 0f else 1f)
                            val segments = remember(view.pages) { RecapPages.segments(view.pages) }
                            if (page.seconds != null && segments.size > 1) {
                                RecapSegments(
                                    count = segments.size,
                                    current = segments.indexOf(i).coerceAtLeast(0),
                                    progress = if (i == index) progress else ({ 1f }),
                                    still = status.still,
                                    modifier = chrome.fillMaxWidth().padding(horizontal = if (wide) 40.dp else 20.dp).padding(top = 10.dp),
                                )
                            } else {
                                Spacer(Modifier.height(24.dp))
                            }
                            TopRow(view, page, status, actions, wide, chrome)
                            when (page) {
                                RecapPage.Welcome -> WelcomeScreen(view, status, actions, wide)
                                is RecapPage.Artist -> ArtistScreen(view, page, status, actions, snippetProgress, wide)
                                is RecapPage.Songs -> SongsScreen(view, page, status, actions, wide)
                                is RecapPage.Album -> AlbumScreen(view, page, status, actions, wide)
                                is RecapPage.Minutes -> MinutesScreen(view, page, status, actions, wide)
                                is RecapPage.Share -> ShareScreen(view, page, status, actions, wide)
                                is RecapPage.Playlist -> PlaylistScreen(view, page, status, actions, wide)
                            }
                        }
                    }
                }
            }
        }
    }
}

private val WIDE_FROM = 700.dp
private val WIDE_MAX = 1120.dp
private val COLUMN_MAX = 600.dp

/** How much larger than a phone's a tablet draws everything: from 1 to 1.35 times. */
private fun zoomFor(width: Dp, height: Dp): Float {
    if (min(width, height) < 600.dp) return 1f
    val room = if (width > height) minOf(width.value / 960f, height.value / 640f) else minOf(width.value / 600f, height.value / 900f)
    return room.coerceIn(1f, 1.35f)
}

/** [content] with every dp and sp [zoom] times as large, told whether its window is wide. */
@Composable
private fun Zoomed(zoom: Float, content: @Composable (wide: Boolean) -> Unit) {
    val density = LocalDensity.current
    CompositionLocalProvider(LocalDensity provides Density(density.density * zoom, density.fontScale)) {
        BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.TopCenter) {
            content(maxWidth >= WIDE_FROM && maxWidth > maxHeight)
        }
    }
}

// --- The top row ------------------------------------------------------------------------------

/** The screen's title, then Start over, the sound button and Close. */
@Composable
private fun TopRow(view: RecapView, page: RecapPage, status: RecapStatus, actions: RecapActions, wide: Boolean, modifier: Modifier) {
    val scheme = MaterialTheme.colorScheme
    val title = when (page) {
        is RecapPage.Artist -> "Your top artist"
        is RecapPage.Songs -> RecapWords.songsTitle(page)
        is RecapPage.Album -> "Your top album"
        is RecapPage.Share -> RecapWords.shareTitle(view.recap)
        else -> null
    }
    val large = page is RecapPage.Songs || page is RecapPage.Share
    val sound = page is RecapPage.Artist || page is RecapPage.Songs || page is RecapPage.Album
    Row(
        modifier.fillMaxWidth().padding(start = if (wide) 40.dp else 28.dp, end = if (wide) 28.dp else 12.dp, top = 8.dp).heightIn(min = 52.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.weight(1f)) {
            if (title != null) {
                Headline(
                    title,
                    size = if (large) 34 else 20,
                    color = if (large) scheme.onSurface else scheme.primary,
                    maxLines = 2,
                    smallest = if (large) 24 else 17,
                    preferOneLine = true,
                    isHeading = true,
                )
            }
        }
        if (status.startOver) {
            TextButton(onClick = actions.restart, modifier = Modifier.heightIn(min = 48.dp)) {
                Words("Start over", 14, 700, color = scheme.onSurfaceVariant)
            }
        }
        if (status.talkBack) {
            // With TalkBack nothing moves on by itself: these step through the screens.
            TopButton("Previous screen", actions.previous) { Icon(Icons.previous(), null, tint = scheme.onSurfaceVariant) }
            TopButton("Next screen", actions.next) { Icon(Icons.next(), null, tint = scheme.onSurfaceVariant) }
        }
        if (sound) {
            TopButton(if (status.soundOn) "Sound on" else "Sound off", actions.toggleSound) {
                Icon(if (status.soundOn) Icons.volume() else Icons.volumeOff(), null, tint = scheme.onSurfaceVariant)
            }
        }
        TopButton("Close your ${view.recap.label}", actions.close) { Icon(Icons.close(), null, tint = scheme.onSurfaceVariant) }
    }
}

@Composable
private fun TopButton(label: String, onClick: () -> Unit, icon: @Composable () -> Unit) {
    IconButton(onClick = onClick, modifier = Modifier.size(48.dp).semantics { contentDescription = label }) { icon() }
}

// --- Layout ---------------------------------------------------------------------------------

/**
 * The single column's middle: it gets the room left, and scrolls only when its content
 * does not fit (large text, a small window), so a swipe down still closes the story.
 */
@Composable
private fun ColumnScope.Middle(content: @Composable ColumnScope.(width: Dp, height: Dp) -> Unit) {
    BoxWithConstraints(Modifier.weight(1f).fillMaxWidth()) {
        val width = maxWidth
        val height = maxHeight
        val scroll = rememberScrollState()
        val scrolls = scroll.maxValue > 0 && scroll.maxValue != Int.MAX_VALUE
        Column(Modifier.fillMaxWidth().verticalScroll(scroll, enabled = scrolls).heightIn(min = height)) { content(width, height) }
    }
}

/**
 * A picture and words in [height]: the words are measured first and the picture gets what
 * they leave, between [smallest] and [largest]. With more words than room it all scrolls,
 * so nothing is cut off. [artFirst] puts the picture above; [wordsAtFoot] keeps the words
 * at the bottom of the room; with [fill] false it is only as tall as what it holds.
 */
@Composable
private fun ArtGivesWay(
    height: Dp,
    smallest: Dp,
    largest: Dp,
    art: @Composable (room: Dp) -> Unit,
    artFirst: Boolean = true,
    wordsAtFoot: Boolean = false,
    fill: Boolean = true,
    words: @Composable ColumnScope.() -> Unit,
) {
    SubcomposeLayout(Modifier.fillMaxWidth()) { constraints ->
        val across = Constraints(minWidth = constraints.maxWidth, maxWidth = constraints.maxWidth)
        val text = subcompose("words") { Column(Modifier.fillMaxWidth(), content = words) }.first().measure(across)
        val room = (height.roundToPx() - text.height).coerceIn(smallest.roundToPx(), maxOf(smallest.roundToPx(), largest.roundToPx()))
        val picture = subcompose("art") { Box(Modifier.fillMaxWidth()) { art(room.toDp()) } }.first().measure(across)
        val total = maxOf(if (fill) height.roundToPx() else 0, picture.height + text.height)
        layout(constraints.maxWidth, total) {
            if (artFirst) {
                picture.place(0, 0)
                text.place(0, if (wordsAtFoot) total - text.height else picture.height)
            } else {
                text.place(0, 0)
                picture.place(0, text.height)
            }
        }
    }
}

/** The buttons under the single column, always on screen. */
@Composable
private fun Foot(content: @Composable ColumnScope.() -> Unit) {
    Column(
        Modifier.fillMaxWidth().padding(start = 24.dp, end = 24.dp, top = 8.dp, bottom = 16.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        content = content,
    )
}

/** The wide layout: the picture in one half, the words and buttons in the other. */
@Composable
private fun ColumnScope.Panes(
    artFirst: Boolean,
    art: @Composable (width: Dp, height: Dp) -> Unit,
    words: @Composable ColumnScope.(width: Dp, height: Dp) -> Unit,
) {
    BoxWithConstraints(Modifier.weight(1f).fillMaxWidth().padding(start = 40.dp, end = 40.dp, bottom = 24.dp)) {
        val half = (maxWidth - PANE_GAP) / 2
        val height = maxHeight
        val picture: @Composable () -> Unit = {
            Box(Modifier.width(half).fillMaxHeight(), contentAlignment = Alignment.Center) { art(half, height) }
        }
        val text: @Composable () -> Unit = {
            val scroll = rememberScrollState()
            val scrolls = scroll.maxValue > 0 && scroll.maxValue != Int.MAX_VALUE
            Column(
                Modifier.width(half).verticalScroll(scroll, enabled = scrolls).heightIn(min = height),
                verticalArrangement = Arrangement.Center,
            ) { words(half, height) }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(PANE_GAP)) {
            if (artFirst) {
                picture()
                text()
            } else {
                text()
                picture()
            }
        }
    }
}

private val PANE_GAP = 48.dp

/** A pane's content, centred in [height], scrolling when it is taller. */
@Composable
private fun PaneScroll(height: Dp, modifier: Modifier, content: @Composable () -> Unit) {
    val scroll = rememberScrollState()
    val scrolls = scroll.maxValue > 0 && scroll.maxValue != Int.MAX_VALUE
    Column(modifier.verticalScroll(scroll, enabled = scrolls).heightIn(min = height), verticalArrangement = Arrangement.Center) { content() }
}

/** On a TV the remote starts on the screen's main button. */
@Composable
private fun Modifier.startsFocus(tv: Boolean): Modifier {
    if (!tv) return this
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
    return focusRequester(focus).focusGroup()
}

@Composable
private fun NextButton(status: RecapStatus, actions: RecapActions, soft: Boolean = true, modifier: Modifier = Modifier) {
    val scheme = MaterialTheme.colorScheme
    RecapPill(
        "Next",
        actions.next,
        modifier = modifier.startsFocus(status.tv),
        container = if (soft) scheme.primaryContainer else scheme.primary,
        content = if (soft) scheme.onPrimaryContainer else scheme.onPrimary,
        height = 52.dp,
    )
}

/** Large text takes this much more room than normal, where heights are worked out. */
@Composable
private fun textGrowth(): Float = LocalDensity.current.fontScale.coerceAtLeast(1f)

/** A song's cover: the loaded picture, else the library's (loaded as the row appears). */
@Composable
private fun Cover(view: RecapView, track: RecapTrack?, key: String, size: Dp, radius: Dp, variant: Int, modifier: Modifier = Modifier) {
    val image = view.pictures.songs[key]
    Box(modifier.size(size)) {
        RecapPicture(image, RoundedCornerShape(radius), Modifier.fillMaxSize(), variant)
        val id = track?.id ?: view.library.songs[key]?.id
        if (image == null && id != null) Artwork(ArtworkOf.SONG, id, size, cornerRadius = radius, placeholder = false)
    }
}

// --- 1, welcome -------------------------------------------------------------------------------

@Composable
private fun ColumnScope.WelcomeScreen(view: RecapView, status: RecapStatus, actions: RecapActions, wide: Boolean) {
    val note = RecapWords.welcomeNote(view.recap, view.countedThrough)
    val words: @Composable () -> Unit = {
        val scheme = MaterialTheme.colorScheme
        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Headline(RecapWords.mark(view.recap), 128, color = scheme.onSurfaceVariant, oneLine = true)
            Headline(RecapWords.welcomeTitle(view.recap), 30, maxLines = 3, isHeading = true)
            if (note != null) Words(note, 15, 600, Modifier.padding(top = 6.dp))
        }
    }
    val play: @Composable () -> Unit = {
        RecapPill(
            RecapWords.welcomeButton(view.recap),
            actions.next,
            modifier = Modifier.startsFocus(status.tv),
            icon = Icons.play(),
            height = 64.dp,
        )
    }
    if (wide) {
        Panes(artFirst = false, art = { _, _ -> Collage(view, status.still, Modifier.fillMaxSize()) }) { _, _ ->
            words()
            Spacer(Modifier.height(32.dp))
            play()
        }
    } else {
        Middle { _, height ->
            ArtGivesWay(
                height = height,
                smallest = 150.dp,
                largest = 560.dp,
                wordsAtFoot = true,
                art = { room -> Collage(view, status.still, Modifier.fillMaxWidth().height(room)) },
            ) { Box(Modifier.padding(horizontal = 28.dp)) { words() } }
        }
        Box(Modifier.fillMaxWidth().padding(start = 28.dp, end = 28.dp, top = 16.dp, bottom = 24.dp)) { play() }
    }
}

/** The covers the welcome and the time listened are made of, as many as there are. */
private fun collageImages(view: RecapView): List<ImageBitmap> {
    val p = view.pictures
    return (p.covers + listOfNotNull(p.album) + p.songs.values + listOfNotNull(p.artist)).distinct()
}

/** The welcome's four shapes: a turning cookie, a circle, a rounded square and a tall pill. */
@Composable
private fun Collage(view: RecapView, still: Boolean, modifier: Modifier = Modifier) {
    val images = collageImages(view)
    fun image(i: Int) = if (images.isEmpty()) null else images[i % images.size].takeIf { i < images.size }
    BoxWithConstraints(modifier.clearAndSetSemantics { }, contentAlignment = Alignment.Center) {
        val scale = minOf(maxWidth.value / COLLAGE_W, maxHeight.value / COLLAGE_H)
        fun at(x: Int, y: Int, w: Int, h: Int) = Modifier.offset((x * scale).dp, (y * scale).dp).size((w * scale).dp, (h * scale).dp)
        Box(Modifier.size((COLLAGE_W * scale).dp, (COLLAGE_H * scale).dp)) {
            RecapPicture(image(0), RecapShapes.cookie, at(-30, 0, 218, 218).enters(still).spins(still), variant = 0)
            RecapPicture(image(1), RecapShapes.round, at(196, 22, 170, 170).enters(still, after = 90).bobs(still, 5_000), variant = 1)
            RecapPicture(image(2), RecapShapes.soft((40 * scale).dp), at(36, 238, 150, 150).enters(still, after = 180).bobs(still, 6_000), variant = 2)
            RecapPicture(image(3), RecapShapes.round, at(206, 218, 150, 200).enters(still, after = 270).bobs(still, 4_500), variant = 3)
        }
    }
}

private const val COLLAGE_W = 390
private const val COLLAGE_H = 420

@Composable
private fun Modifier.spins(still: Boolean): Modifier {
    if (still) return this
    val turn by rememberInfiniteTransition(label = "spin").animateFloat(0f, 360f, infiniteRepeatable(tween(40_000, easing = LinearEasing)), label = "turn")
    return graphicsLayer { rotationZ = turn }
}

@Composable
private fun Modifier.bobs(still: Boolean, millis: Int): Modifier {
    if (still) return this
    val lift by rememberInfiniteTransition(label = "bob").animateFloat(0f, -14f, infiniteRepeatable(tween(millis), RepeatMode.Reverse), label = "lift")
    return graphicsLayer { translationY = lift.dp.toPx() }
}

// --- 2, top artist ------------------------------------------------------------------------------

@Composable
private fun ColumnScope.ArtistScreen(
    view: RecapView,
    page: RecapPage.Artist,
    status: RecapStatus,
    actions: RecapActions,
    snippetProgress: () -> Float,
    wide: Boolean,
) {
    val song = view.library.artistSong
    // A way on besides a tap: with no song, on a TV and with TalkBack.
    val needsNext = song == null || status.tv || status.talkBack
    val picture: @Composable (Dp) -> Unit = { size ->
        RecapPicture(
            view.pictures.artist,
            RecapShapes.cookie,
            Modifier.size(size).enters(status.still, from = 0.7f),
            variant = 0,
            description = "Picture of your top artist",
        )
    }
    val words: @Composable () -> Unit = {
        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Headline(page.artist.name, 64, maxLines = 3, smallest = 26, preferOneLine = true, isHeading = true)
            FlowRow(
                Modifier.enters(status.still, after = 160),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) { RecapWords.artistChips(page.artist).forEachIndexed { i, chip -> RecapChip(chip, i) } }
        }
    }
    val foot: @Composable () -> Unit = {
        if (song != null) SnippetCard(view, song, status, actions, snippetProgress, Modifier.enters(status.still, after = 260))
        if (needsNext) NextButton(status, actions)
    }
    if (wide) {
        Panes(artFirst = true, art = { w, h -> picture(min(w, h)) }) { _, _ ->
            words()
            Spacer(Modifier.height(32.dp))
            Column(verticalArrangement = Arrangement.spacedBy(12.dp), horizontalAlignment = Alignment.CenterHorizontally) { foot() }
        }
    } else {
        Middle { width, height ->
            ArtGivesWay(
                height = height,
                smallest = 178.dp,
                largest = 508.dp,
                art = { room ->
                    Box(Modifier.fillMaxWidth().padding(top = 4.dp, bottom = 24.dp), contentAlignment = Alignment.Center) {
                        picture(min(room - 28.dp, width - 48.dp))
                    }
                },
            ) { Box(Modifier.padding(start = 28.dp, end = 28.dp, bottom = 4.dp)) { words() } }
        }
        Foot { foot() }
    }
}

/** The song playing under the top artist: its cover, its name, the wavy line and Pause. */
@Composable
private fun SnippetCard(view: RecapView, song: RecapTrack, status: RecapStatus, actions: RecapActions, progress: () -> Float, modifier: Modifier) {
    val scheme = MaterialTheme.colorScheme
    val playing = status.playing(song.key)
    val note = status.note(song.key)
    Surface(shape = RoundedCornerShape(32.dp), color = scheme.secondaryContainer, modifier = modifier.fillMaxWidth()) {
        Row(Modifier.padding(16.dp).heightIn(min = 60.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            Cover(view, song, song.key, 60.dp, 18.dp, variant = 1)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Headline(song.title, 16, color = scheme.onSurface, maxLines = 2, smallest = 12)
                if (note != null) Words(note, 13, 600) else SnippetWave(progress, playing, status.still)
            }
            SquirclePlay(playing, song.title, 60.dp, 20.dp) { actions.hear(song.key) }
        }
    }
}

/** A square play button with round corners that grow rounder when pressed. */
@Composable
private fun SquirclePlay(playing: Boolean, title: String, size: Dp, radius: Dp, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val scheme = MaterialTheme.colorScheme
    Button(
        onClick = onClick,
        shapes = ButtonDefaults.shapes(shape = RoundedCornerShape(radius), pressedShape = CircleShape),
        colors = ButtonDefaults.buttonColors(containerColor = scheme.primary, contentColor = scheme.onPrimary),
        contentPadding = PaddingValues(0.dp),
        modifier = modifier.size(size).semantics { contentDescription = if (playing) "Pause" else "Play $title" },
    ) {
        Icon(if (playing) Icons.pause() else Icons.play(), contentDescription = null, modifier = Modifier.size(size * 0.46f))
    }
}

// --- 3, your songs ------------------------------------------------------------------------------

@Composable
private fun ColumnScope.SongsScreen(view: RecapView, page: RecapPage.Songs, status: RecapStatus, actions: RecapActions, wide: Boolean) {
    val first = page.top.first()
    val scheme = MaterialTheme.colorScheme
    val hero: @Composable (Modifier) -> Unit = { modifier ->
        Box(modifier) {
            val shape = RoundedCornerShape(44.dp)
            RecapPicture(view.pictures.songs[first.key], shape, Modifier.fillMaxSize().enters(status.still), variant = 0, description = "Cover of your number one song")
            Box(
                Modifier
                    .padding(20.dp)
                    .size(56.dp)
                    // A shadow keeps the badge apart from a white cover.
                    .shadow(6.dp, CircleShape)
                    .background(Color.White, CircleShape)
                    .clearAndSetSemantics { contentDescription = "Number 1" },
                contentAlignment = Alignment.Center,
            ) { Headline("1", 24, color = scheme.onPrimary, oneLine = true, align = TextAlign.Center) }
            SquirclePlay(
                status.playing(first.key),
                first.title,
                80.dp,
                28.dp,
                Modifier.align(Alignment.BottomEnd).offset((-12).dp, 38.dp).enters(status.still, after = 160, from = 0.4f),
            ) { actions.hear(first.key) }
        }
    }
    val name: @Composable () -> Unit = {
        Column(
            Modifier.fillMaxWidth().padding(start = 28.dp, end = 116.dp, top = 14.dp).heightIn(min = 60.dp),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Headline(first.title, 28, maxLines = 3, smallest = 20, preferOneLine = true)
            Words(status.note(first.key) ?: RecapWords.songLine(first), 15, 600, direction = TextDirection.Ltr)
        }
    }
    val rows: @Composable () -> Unit = {
        val rest = page.top.drop(1)
        Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            rest.forEachIndexed { i, song ->
                val playing = status.playing(song.key)
                RecapRow(
                    first = i == 0,
                    last = i == rest.lastIndex,
                    height = 64.dp,
                    selected = status.hearing == song.key,
                    onClick = { actions.hear(song.key) },
                    modifier = Modifier.enters(status.still, after = 120 + 60 * i, from = 0.96f),
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                        Box(Modifier.widthIn(min = 22.dp), contentAlignment = Alignment.Center) {
                            Words("${i + 2}", 18, 900, color = scheme.onSurface, align = TextAlign.Center)
                        }
                        Cover(view, view.library.songs[song.key], song.key, 48.dp, 16.dp, variant = i + 1)
                        Column(Modifier.weight(1f)) {
                            Words(song.title, 16, 800, color = scheme.onSurface)
                            Words(status.note(song.key)?.takeIf { status.hearing == song.key } ?: song.artist, 13, 500)
                        }
                        if (playing) Icon(Icons.pause(), contentDescription = "Playing", tint = scheme.primary, modifier = Modifier.size(24.dp))
                    }
                }
            }
        }
    }
    if (wide) {
        Panes(
            artFirst = true,
            art = { w, h ->
                val across = min(w, h - 110.dp * textGrowth()).coerceAtLeast(min(w, 300.dp))
                PaneScroll(h, Modifier.width(across)) {
                    ArtGivesWay(
                        height = h,
                        smallest = 150.dp,
                        largest = across,
                        fill = false,
                        art = { room -> hero(Modifier.fillMaxWidth().height(room)) },
                    ) { Box(Modifier.offset((-24).dp, 0.dp)) { name() } }
                }
            },
        ) { _, _ ->
            rows()
            Spacer(Modifier.height(24.dp))
            Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) { NextButton(status, actions) }
        }
    } else {
        Middle { width, height ->
            ArtGivesWay(
                height = height,
                smallest = 150.dp,
                largest = min(width - 48.dp, 420.dp),
                art = { room -> hero(Modifier.padding(horizontal = 24.dp).fillMaxWidth().height(room)) },
            ) {
                name()
                Spacer(Modifier.height(16.dp))
                rows()
                Spacer(Modifier.height(4.dp))
            }
        }
        Foot { NextButton(status, actions) }
    }
}

// --- 4, top album -------------------------------------------------------------------------------

@Composable
private fun ColumnScope.AlbumScreen(view: RecapView, page: RecapPage.Album, status: RecapStatus, actions: RecapActions, wide: Boolean) {
    val scheme = MaterialTheme.colorScheme
    val art: @Composable (Dp) -> Unit = { size ->
        Box(Modifier.size(size)) {
            RecapPicture(
                view.pictures.album,
                RoundedCornerShape(56.dp),
                Modifier.fillMaxSize().enters(status.still),
                variant = 0,
                description = "Cover of your top album",
            )
            val (number, under) = RecapWords.albumBadge(page)
            Box(
                Modifier
                    .align(Alignment.BottomEnd)
                    .offset(16.dp, 40.dp)
                    .size(96.dp)
                    .enters(status.still, after = 220, from = 0.2f)
                    .background(scheme.tertiary, RecapShapes.badge)
                    .clearAndSetSemantics { contentDescription = RecapWords.albumBadgeSays(page) },
                contentAlignment = Alignment.Center,
            ) {
                Column(Modifier.width(72.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    FixedSize { Headline(number, 28, color = scheme.onTertiary, oneLine = true, align = TextAlign.Center) }
                    if (under != null) FixedSize { Words(under, 12, 800, color = scheme.onTertiary, align = TextAlign.Center) }
                }
            }
        }
    }
    val words: @Composable () -> Unit = {
        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Headline(page.album.name, 52, maxLines = 3, smallest = 26, preferOneLine = true, isHeading = true)
            Words(RecapWords.albumLine(page), 18, 600, direction = TextDirection.Ltr)
        }
    }
    val buttons: @Composable () -> Unit = {
        val play = GroupButton("Play album", scheme.primary, scheme.onPrimary, weight = 2.05f, enabled = view.library.albumSongs.isNotEmpty(), onClick = actions.playAlbum)
        val next = GroupButton("Next", scheme.primaryContainer, scheme.onPrimaryContainer, onClick = actions.next)
        RecapGroup(if (view.library.ready && view.library.albumSongs.isEmpty()) listOf(next) else listOf(play, next), Modifier.startsFocus(status.tv))
    }
    if (wide) {
        Panes(artFirst = true, art = { w, h -> art(min(w - 24.dp, h - 48.dp)) }) { _, _ ->
            words()
            Spacer(Modifier.height(32.dp))
            buttons()
        }
    } else {
        Middle { width, height ->
            ArtGivesWay(
                height = height,
                smallest = 214.dp,
                largest = 544.dp,
                art = { room ->
                    // The badge hangs below the cover, into the space under it.
                    Box(Modifier.fillMaxWidth().padding(top = 8.dp, bottom = 52.dp), contentAlignment = Alignment.Center) {
                        art(min(room - 60.dp, width - 48.dp))
                    }
                },
            ) { Box(Modifier.padding(start = 28.dp, end = 28.dp, bottom = 4.dp)) { words() } }
        }
        Foot { buttons() }
    }
}

/** Words inside a shape of a fixed size keep their design size. */
@Composable
private fun FixedSize(content: @Composable () -> Unit) {
    val density = LocalDensity.current
    CompositionLocalProvider(LocalDensity provides Density(density.density, 1f), content = content)
}

// --- 5, time listened ---------------------------------------------------------------------------

@Composable
private fun ColumnScope.MinutesScreen(view: RecapView, page: RecapPage.Minutes, status: RecapStatus, actions: RecapActions, wide: Boolean) {
    val scheme = MaterialTheme.colorScheme
    val words: @Composable () -> Unit = {
        Column(Modifier.fillMaxWidth()) {
            Headline(
                RecapFormat.count(page.minutes),
                116,
                Modifier.enters(status.still, from = 0.7f),
                color = scheme.primary,
                oneLine = true,
            )
            Headline(RecapWords.minutesLabel(page.minutes), 36, maxLines = 2, isHeading = true)
            RecapWords.minutesLine(page)?.let { Words(it, 18, 600, Modifier.padding(top = 8.dp)) }
        }
    }
    if (wide) {
        Panes(artFirst = false, art = { w, h -> Mosaic(view, status.still, Modifier.fillMaxWidth().height(min(h - 24.dp, w * 0.86f))) }) { _, _ ->
            words()
            Spacer(Modifier.height(32.dp))
            NextButton(status, actions, soft = false)
        }
    } else {
        Middle { _, height ->
            ArtGivesWay(
                height = height,
                smallest = 188.dp,
                largest = 408.dp,
                artFirst = false,
                art = { room -> Mosaic(view, status.still, Modifier.padding(horizontal = 24.dp).fillMaxWidth().height(room - 8.dp)) },
            ) { Box(Modifier.padding(start = 28.dp, end = 28.dp, top = 16.dp, bottom = 28.dp)) { words() } }
        }
        Foot { NextButton(status, actions, soft = false) }
    }
}

/**
 * Covers in large shapes: a circle beside a rounded square, over a square beside a long
 * pill. With fewer covers, fewer and larger shapes; with none, four stand-ins.
 */
@Composable
internal fun Mosaic(view: RecapView, still: Boolean, modifier: Modifier = Modifier, gap: Dp = 12.dp) {
    val images = collageImages(view)
    val count = if (images.isEmpty()) 4 else minOf(images.size, 4)
    @Composable
    fun piece(i: Int, shape: Shape, m: Modifier) {
        RecapPicture(images.getOrNull(i), shape, m.fillMaxHeight().enters(still, after = 100 + 80 * i), variant = i)
    }
    Column(modifier.clearAndSetSemantics { }, verticalArrangement = Arrangement.spacedBy(gap)) {
        Row(Modifier.weight(190f).fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(gap)) {
            piece(0, if (count == 1) RecapShapes.cookie else RecapShapes.round, Modifier.weight(190f))
            if (count >= 2) piece(1, RecapShapes.soft(44.dp), Modifier.weight(140f))
        }
        if (count >= 3) {
            Row(Modifier.weight(120f).fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(gap)) {
                if (count >= 4) piece(2, RecapShapes.soft(36.dp), Modifier.weight(120f))
                piece(count - 1, RecapShapes.round, Modifier.weight(210f))
            }
        }
    }
}

// --- 6, share -------------------------------------------------------------------------------------

@Composable
private fun ColumnScope.ShareScreen(view: RecapView, page: RecapPage.Share, status: RecapStatus, actions: RecapActions, wide: Boolean) {
    val scheme = MaterialTheme.colorScheme
    val pager = rememberPagerState { page.pictures.size }
    val scope = rememberCoroutineScope()
    val spring = MaterialTheme.motionScheme.fastSpatialSpec<Dp>()
    BoxWithConstraints(Modifier.weight(1f).fillMaxWidth()) {
        val room = (maxHeight - 44.dp).coerceAtLeast(180.dp)
        val cardW = min(min(room * (PICTURE_W / PICTURE_H), maxWidth * 0.68f), 360.dp)
        val cardH = cardW * (PICTURE_H / PICTURE_W)
        // A TV or a wide window shows more of the neighbours.
        val side = ((maxWidth - cardW) / 2).coerceAtLeast(0.dp)
        Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.Center, horizontalAlignment = Alignment.CenterHorizontally) {
            HorizontalPager(
                state = pager,
                contentPadding = PaddingValues(horizontal = side),
                pageSize = PageSize.Fixed(cardW),
                pageSpacing = 8.dp,
                beyondViewportPageCount = 2,
                modifier = Modifier.fillMaxWidth().height(cardH),
            ) { i ->
                val pill = Color(view.tones(roleOf(page.pictures[i])).containerHigh)
                Box(
                    Modifier
                        .size(cardW, cardH)
                        .graphicsLayer {
                            // Read here, so a swipe only redraws.
                            val offset = (pager.currentPage - i) + pager.currentPageOffsetFraction
                            clip = true
                            shape = PeekShape(offset)
                            // Only the cards next to the middle one show.
                            alpha = (2f - abs(offset)).coerceIn(0f, 1f)
                        }
                        .drawWithContent {
                            drawContent()
                            // To the side a card is a plain pill of its own colour.
                            val away = abs((pager.currentPage - i) + pager.currentPageOffsetFraction).coerceIn(0f, 1f)
                            if (away > 0f) drawRect(pill, alpha = away)
                        }
                        .onFocusChanged { if (it.isFocused) scope.launch { pager.animateScrollToPage(i) } }
                        .clickable(onClickLabel = "Show this picture") { scope.launch { pager.animateScrollToPage(i) } }
                        .semantics { contentDescription = RecapWords.pictureSays(page.pictures[i]) },
                ) {
                    SharePicture(view, page.pictures[i], Modifier.fillMaxSize())
                }
            }
            Spacer(Modifier.height(18.dp))
            Row(Modifier.height(8.dp).clearAndSetSemantics { }, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                repeat(page.pictures.size) { i ->
                    val on = i == pager.currentPage
                    val width by animateDpAsState(if (on) 28.dp else 8.dp, spring, label = "dot")
                    Box(Modifier.size(width.coerceAtLeast(0.dp), 8.dp).background(if (on) scheme.primary else scheme.outline, RoundedCornerShape(4.dp)))
                }
            }
        }
    }
    val playlist = view.pages.any { it is RecapPage.Playlist }
    val send: @Composable (Modifier) -> Unit = { modifier ->
        RecapGroup(
            listOf(
                GroupButton("Share", scheme.primary, scheme.onPrimary, weight = 2.05f, enabled = view.pictures.ready, onClick = {
                    actions.share(page.pictures[pager.currentPage.coerceIn(0, page.pictures.lastIndex)])
                }),
                GroupButton("Save", scheme.secondaryContainer, scheme.onSecondaryContainer, enabled = view.pictures.ready, onClick = {
                    actions.savePicture(page.pictures[pager.currentPage.coerceIn(0, page.pictures.lastIndex)])
                }),
            ),
            modifier,
        )
    }
    val onward: @Composable () -> Unit = {
        TextButton(
            onClick = if (playlist) actions.toPlaylist else actions.watchAgain,
            modifier = Modifier.heightIn(min = 48.dp).startsFocus(status.tv),
        ) {
            Words(if (playlist) RecapWords.playlistButton(view.recap) else "Watch again", 15, 800, color = scheme.onSurfaceVariant, align = TextAlign.Center)
        }
    }
    // A TV has nowhere to send a picture.
    if (wide && textGrowth() < 1.4f) {
        Row(
            Modifier.fillMaxWidth().padding(start = 40.dp, end = 40.dp, top = 12.dp, bottom = 16.dp),
            horizontalArrangement = Arrangement.spacedBy(24.dp, Alignment.CenterHorizontally),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (!status.tv) send(Modifier.width(BUTTONS_WIDE))
            onward()
        }
    } else {
        Foot {
            if (!status.tv) send(Modifier.widthIn(max = BUTTONS_MAX))
            onward()
        }
    }
}

/**
 * A carousel card's outline: whole in the middle; to the side, only a narrow pill of the
 * edge nearest the middle, as Material's hero carousel masks its neighbours. [offset] is
 * how many cards before the middle one the card is (negative: after it).
 */
private data class PeekShape(private val offset: Float) : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline = with(density) {
        val away = abs(offset).coerceIn(0f, 1f)
        val width = lerp(size.width.toDp(), PEEK, away).toPx().coerceAtMost(size.width)
        val radius = lerp(40.dp, 20.dp, away).toPx()
        // A card after the middle one keeps its leading edge, one before it its trailing edge.
        val keepsLeft = (offset < 0f) != (layoutDirection == LayoutDirection.Rtl)
        val left = if (keepsLeft) 0f else size.width - width
        Outline.Rounded(RoundRect(left, 0f, left + width, size.height, CornerRadius(radius, radius)))
    }
}

private val PEEK = 40.dp
private val BUTTONS_MAX = 440.dp
private val BUTTONS_WIDE = 320.dp

// --- 7, the playlist ----------------------------------------------------------------------------

@Composable
private fun ColumnScope.PlaylistScreen(view: RecapView, page: RecapPage.Playlist, status: RecapStatus, actions: RecapActions, wide: Boolean) {
    val scheme = MaterialTheme.colorScheme
    val tracks = view.library.playlist
    val art: @Composable (Dp) -> Unit = { size ->
        Box(
            Modifier.size(size).enters(status.still, from = 0.7f).background(scheme.primary, RecapShapes.cookie).clearAndSetSemantics { },
            contentAlignment = Alignment.Center,
        ) {
            Box(Modifier.width(size * 0.7f)) {
                FixedSize { Headline(RecapWords.mark(view.recap), (size.value * 0.42f).toInt(), color = scheme.onPrimary, oneLine = true, align = TextAlign.Center) }
            }
        }
    }
    val title: @Composable () -> Unit = {
        Column(Modifier.fillMaxWidth().padding(horizontal = 12.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Headline(RecapWords.playlistTitle(view.recap, page.closer), 26, maxLines = 3, smallest = 20, align = TextAlign.Center, isHeading = true)
            Words(RecapWords.playlistLine(page.closer), 14, 600, align = TextAlign.Center)
        }
    }
    val buttons: @Composable () -> Unit = {
        val can = tracks.isNotEmpty()
        RecapGroup(
            listOf(
                GroupButton("Play", scheme.primary, scheme.onPrimary, weight = 2.4f, enabled = can, onClick = { actions.playPlaylist(false) }),
                GroupButton(null, scheme.secondaryContainer, scheme.onSecondaryContainer, icon = Icons.shuffle(), description = "Shuffle", enabled = can, onClick = { actions.playPlaylist(true) }),
                GroupButton(
                    null,
                    scheme.secondaryContainer,
                    scheme.onSecondaryContainer,
                    icon = if (status.saved) Icons.check() else Icons.add(),
                    description = if (status.saved) "Saved to your library" else "Save to library",
                    enabled = !status.saving && !status.saved,
                    onClick = actions.savePlaylist,
                ),
            ),
            Modifier.startsFocus(status.tv),
        )
    }
    val again: @Composable () -> Unit = {
        RecapPill("Watch again", actions.watchAgain, container = scheme.primaryContainer, content = scheme.onPrimaryContainer, height = 48.dp, minWidth = 184.dp)
    }
    val row: @Composable (Int, RecapTrack) -> Unit = { i, track ->
        RecapRow(first = i == 0, last = i == tracks.lastIndex, onClick = { actions.playFrom(i) }, modifier = Modifier.padding(bottom = 3.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                Cover(view, track, track.key, 48.dp, 14.dp, variant = i)
                Column(Modifier.weight(1f)) {
                    Words(track.title, 16, 800, color = scheme.onSurface)
                    Words(track.artist, 13, 500)
                }
            }
        }
    }
    if (wide) {
        Row(Modifier.weight(1f).fillMaxWidth().padding(horizontal = 40.dp), horizontalArrangement = Arrangement.spacedBy(PANE_GAP)) {
            BoxWithConstraints(Modifier.weight(1f).fillMaxHeight(), contentAlignment = Alignment.Center) {
                val height = maxHeight - 16.dp
                val across = min(maxWidth * 0.8f, 320.dp)
                PaneScroll(height, Modifier.fillMaxWidth()) {
                    ArtGivesWay(
                        height = height,
                        smallest = 134.dp,
                        largest = across + 14.dp,
                        fill = false,
                        art = { room ->
                            Box(Modifier.fillMaxWidth().padding(bottom = 14.dp), contentAlignment = Alignment.Center) { art(min(room - 14.dp, across)) }
                        },
                    ) {
                        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(14.dp)) {
                            title()
                            buttons()
                            again()
                        }
                    }
                }
            }
            LazyColumn(Modifier.weight(1f).fillMaxHeight(), contentPadding = PaddingValues(top = 8.dp, bottom = 24.dp)) {
                itemsIndexed(tracks, key = { _, t -> t.key }) { i, track -> row(i, track) }
            }
        }
    } else {
        BoxWithConstraints(Modifier.weight(1f).fillMaxWidth()) {
            val size = min(min(maxWidth - 78.dp, maxHeight * 0.44f), 340.dp).coerceAtLeast(150.dp)
            LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp)) {
                item(key = "head") {
                    Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
                        art(size)
                        Spacer(Modifier.height(14.dp))
                        title()
                        Spacer(Modifier.height(20.dp))
                        Box(Modifier.padding(horizontal = 8.dp)) { buttons() }
                        Spacer(Modifier.height(20.dp))
                    }
                }
                itemsIndexed(tracks, key = { _, t -> t.key }) { i, track -> row(i, track) }
            }
        }
        Foot { again() }
    }
}
