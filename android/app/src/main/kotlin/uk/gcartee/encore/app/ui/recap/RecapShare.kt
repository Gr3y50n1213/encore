package uk.gcartee.encore.app.ui.recap

import android.graphics.Bitmap
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.width
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.layout.SubcomposeLayout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
import uk.gcartee.encore.app.recap.RecapFormat
import uk.gcartee.encore.app.recap.RecapPage
import uk.gcartee.encore.app.recap.RecapWords
import uk.gcartee.encore.app.recap.SharePictureKind
import uk.gcartee.encore.core.appName

/** The share pictures are designed at 270 by 480 dp and saved at 1080 by 1920 pixels (9:16). */
const val PICTURE_W = 270f
const val PICTURE_H = 480f
const val PICTURE_PX_W = 1080
const val PICTURE_PX_H = 1920

/**
 * Lays [content] out at the picture's own size: inside, a dp is a dp of the 270-wide design,
 * scaled to [widthDp]. A picture's words keep their design size whatever the text setting.
 */
@Composable
private fun DesignScale(widthDp: Float, content: @Composable () -> Unit) {
    val d = LocalDensity.current
    val scale = (widthDp / PICTURE_W).coerceAtLeast(0.1f)
    CompositionLocalProvider(LocalDensity provides Density(d.density * scale, 1f), content = content)
}

/** The screen a picture is made from, for its colours. */
fun roleOf(kind: SharePictureKind): RecapRole = when (kind) {
    SharePictureKind.ARTIST -> RecapRole.ARTIST
    SharePictureKind.SONGS -> RecapRole.SONGS
    SharePictureKind.ALBUM -> RecapRole.ALBUM
    SharePictureKind.MINUTES -> RecapRole.MINUTES
}

/** One share picture, made from a screen, drawn to fill a 9:16 box. */
@Composable
fun SharePicture(view: RecapView, kind: SharePictureKind, modifier: Modifier = Modifier) {
    val role = roleOf(kind)
    BoxWithConstraints(modifier.clearAndSetSemantics { }) {
        DesignScale(maxWidth.value) {
            RecapSkin(view.tones(role)) {
                when (kind) {
                    SharePictureKind.ARTIST -> ArtistPicture(view)
                    SharePictureKind.SONGS -> SongsPicture(view)
                    SharePictureKind.ALBUM -> AlbumPicture(view)
                    SharePictureKind.MINUTES -> MinutesPicture(view)
                }
            }
        }
    }
}

/** Art above, words below; the art gives way as far as the words need. */
@Composable
private fun ArtAndWords(view: RecapView, kind: SharePictureKind, art: @Composable (Modifier) -> Unit, words: @Composable ColumnScope.(scale: Float) -> Unit) {
    val scheme = MaterialTheme.colorScheme
    Column(Modifier.fillMaxSize().background(scheme.surfaceContainer)) {
        art(Modifier.weight(1f).fillMaxWidth())
        Fitting(MOST_WORDS) { scale ->
            Column(Modifier.fillMaxWidth().padding(horizontal = 22.dp, vertical = 18.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Words(RecapWords.pictureLabel(view.recap, kind), scaled(13, scale), 800, color = scheme.tertiary)
                words(scale)
                Spacer(Modifier.height((10 * scale).dp))
                Brand()
            }
        }
    }
}

private const val MOST_WORDS = 0.76f

private fun scaled(design: Int, scale: Float): Int = (design * scale).roundToInt().coerceAtLeast(6)

/**
 * [content] at the largest of a few type scales at which it is no taller than [share] of the
 * room, so long names make the words smaller instead of cutting them off.
 */
@Composable
private fun Fitting(share: Float, content: @Composable (Float) -> Unit) {
    SubcomposeLayout(Modifier.fillMaxWidth()) { constraints ->
        val limit = if (constraints.hasBoundedHeight) (constraints.maxHeight * share).roundToInt() else Constraints.Infinity
        val free = constraints.copy(minHeight = 0, maxHeight = Constraints.Infinity)
        var placed = subcompose(SCALES.first()) { content(SCALES.first()) }.first().measure(free)
        var i = 1
        while (placed.height > limit && i < SCALES.size) {
            val scale = SCALES[i++]
            placed = subcompose(scale) { content(scale) }.first().measure(free)
        }
        layout(placed.width, minOf(placed.height, constraints.maxHeight)) { placed.place(0, 0) }
    }
}

private val SCALES = listOf(1f, 0.86f, 0.74f, 0.63f, 0.54f, 0.46f)

@Composable
private fun Brand() {
    Words(appName(), 12, 900, color = MaterialTheme.colorScheme.primary)
}

@Composable
private fun ArtistPicture(view: RecapView) {
    val page = view.pages.filterIsInstance<RecapPage.Artist>().firstOrNull() ?: return
    ArtAndWords(view, SharePictureKind.ARTIST, art = { RecapPicture(view.pictures.artist, RectangleShape, it, variant = 0) }) { scale ->
        Headline(page.artist.name, scaled(34, scale), maxLines = 2, smallest = scaled(18, scale))
        Words("${RecapWords.listened(page.artist.listenedMs)} together", scaled(14, scale), 600)
    }
}

@Composable
private fun SongsPicture(view: RecapView) {
    val page = view.pages.filterIsInstance<RecapPage.Songs>().firstOrNull() ?: return
    val scheme = MaterialTheme.colorScheme
    ArtAndWords(view, SharePictureKind.SONGS, art = { RecapPicture(view.pictures.songs[page.top.first().key], RectangleShape, it, variant = 0) }) { scale ->
        Column(Modifier.padding(top = 4.dp), verticalArrangement = Arrangement.spacedBy((6 * scale).dp)) {
            page.top.forEachIndexed { i, song ->
                Row {
                    Box(Modifier.width(18.dp)) { Words("${i + 1}", scaled(14, scale), 900, color = scheme.primary) }
                    Column(Modifier.weight(1f)) {
                        Words(song.title, scaled(14, scale), 800, color = scheme.onSurface)
                        Words(song.artist, scaled(11, scale), 500)
                    }
                }
            }
        }
    }
}

@Composable
private fun AlbumPicture(view: RecapView) {
    val page = view.pages.filterIsInstance<RecapPage.Album>().firstOrNull() ?: return
    ArtAndWords(view, SharePictureKind.ALBUM, art = { RecapPicture(view.pictures.album, RectangleShape, it, variant = 0) }) { scale ->
        Headline(page.album.name, scaled(30, scale), maxLines = 2, smallest = scaled(18, scale))
        Words(page.album.artist, scaled(14, scale), 700, color = MaterialTheme.colorScheme.onSurface)
        Words(RecapWords.albumBadgeSays(page), scaled(13, scale), 600)
    }
}

@Composable
private fun MinutesPicture(view: RecapView) {
    val page = view.pages.filterIsInstance<RecapPage.Minutes>().firstOrNull() ?: return
    val scheme = MaterialTheme.colorScheme
    Column(Modifier.fillMaxSize().background(scheme.surface).padding(22.dp)) {
        Words(RecapWords.pictureLabel(view.recap, SharePictureKind.MINUTES), 13, 800, color = scheme.tertiary)
        Spacer(Modifier.height(10.dp))
        Headline(RecapFormat.count(page.minutes), 72, color = scheme.primary, oneLine = true)
        Headline(RecapWords.minutesLabel(page.minutes), 24, maxLines = 2)
        Spacer(Modifier.height(18.dp))
        Mosaic(view, still = true, modifier = Modifier.weight(1f).fillMaxWidth(), gap = 8.dp)
        Spacer(Modifier.height(18.dp))
        Brand()
    }
}

/**
 * Draws [kind]'s picture at its full size under the story, records it into a layer and hands
 * it over once drawn (board 39, item 8: made on the device, nothing uploaded).
 */
@Composable
fun CapturePicture(view: RecapView, kind: SharePictureKind, onDone: (Bitmap?) -> Unit) {
    val layer = rememberGraphicsLayer()
    val density = LocalDensity.current
    val w = with(density) { PICTURE_PX_W.toDp() }
    val h = with(density) { PICTURE_PX_H.toDp() }
    val done by rememberUpdatedState(onDone)
    Box(
        Modifier
            .requiredSize(w, h)
            .clearAndSetSemantics { }
            .drawWithContent {
                val picture = this
                layer.record { picture.drawContent() }
                drawLayer(layer)
            },
    ) {
        SharePicture(view, kind, Modifier.fillMaxSize())
    }
    LaunchedEffect(kind) {
        // Frames to lay the picture out, fit its words and record it.
        withFrameNanos { }
        withFrameNanos { }
        delay(CAPTURE_SETTLE_MS)
        done(runCatching { layer.toImageBitmap().asAndroidBitmap() }.getOrNull())
    }
}

private const val CAPTURE_SETTLE_MS = 80L
