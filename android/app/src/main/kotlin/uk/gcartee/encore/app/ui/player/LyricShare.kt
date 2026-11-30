package uk.gcartee.encore.app.ui.player

import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextUtils
import androidx.core.content.FileProvider
import androidx.core.content.res.ResourcesCompat
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import uk.gcartee.encore.app.R
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.ui.components.ArtworkCache
import uk.gcartee.encore.app.ui.components.shareSongText
import uk.gcartee.encore.core.ArtworkOf
import uk.gcartee.encore.core.Song

/** Board 10, item 7: at most this many lines go on one image card. */
const val SHARE_LINES_MAX = 5

/**
 * The lines picked after a tap on line [index]: added or taken away, never more than
 * [SHARE_LINES_MAX] (a sixth leaves the picks as they are).
 */
fun togglePicked(picked: List<Int>, index: Int): List<Int> = when {
    index in picked -> picked - index
    picked.size >= SHARE_LINES_MAX -> picked
    else -> (picked + index).sorted()
}

/** The picked lines as words, then the song. Nothing about the server or the library. */
fun shareLyricText(lines: List<String>, title: String, artist: String): String =
    lines.joinToString("\n") + "\n\n" + shareSongText(title, artist, null)

/** The colours a card is drawn in (ARGB): the album's palette, as the Now Playing field uses it. */
data class CardColours(val base: Int, val stops: List<Int>, val text: Int)

/**
 * The image card (board 10, item 7): the picked lines large on the album's colours, the cover
 * and the song under them. Drawn on the device; nothing is uploaded.
 */
object LyricCard {
    const val WIDTH = 1080
    const val HEIGHT = 1350
    private const val MARGIN = 96f
    private const val COVER = 160f
    private const val FOOT_GAP = 64f
    private const val TEXT_PX = 76f
    private const val MIN_TEXT_PX = 34f
    private const val TEXT_STEP = 4f

    fun draw(lines: List<String>, title: String, artist: String, cover: Bitmap?, colours: CardColours, face: Typeface?): Bitmap {
        val out = Bitmap.createBitmap(WIDTH, HEIGHT, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        canvas.drawColor(colours.base or OPAQUE)
        // Soft pools of the album's colours in the corners.
        val spots = listOf(0f to 0f, WIDTH.toFloat() to HEIGHT * 0.3f, 0f to HEIGHT * 0.75f, WIDTH.toFloat() to HEIGHT.toFloat())
        colours.stops.take(spots.size).forEachIndexed { i, c ->
            val (x, y) = spots[i]
            val paint = Paint(Paint.ANTI_ALIAS_FLAG)
            paint.shader = RadialGradient(x, y, WIDTH * 0.85f, (c and RGB) or SPOT_ALPHA, c and RGB, Shader.TileMode.CLAMP)
            canvas.drawRect(0f, 0f, WIDTH.toFloat(), HEIGHT.toFloat(), paint)
        }
        val width = (WIDTH - 2 * MARGIN).toInt()
        val room = HEIGHT - 2 * MARGIN - COVER - FOOT_GAP
        // The lines, made smaller until they all fit.
        var size = TEXT_PX
        var laid = lyricLayout(lines, size, colours.text, face, width)
        while (laid.height > room && size > MIN_TEXT_PX) {
            size -= TEXT_STEP
            laid = lyricLayout(lines, size, colours.text, face, width)
        }
        canvas.save()
        canvas.clipRect(0f, MARGIN, WIDTH.toFloat(), MARGIN + room)
        canvas.translate(MARGIN, MARGIN + ((room - laid.height) / 2f).coerceAtLeast(0f))
        laid.draw(canvas)
        canvas.restore()
        // The foot: cover, title, artist.
        val top = HEIGHT - MARGIN - COVER
        var left = MARGIN
        if (cover != null) {
            val side = minOf(cover.width, cover.height)
            val from = Rect((cover.width - side) / 2, (cover.height - side) / 2, (cover.width + side) / 2, (cover.height + side) / 2)
            val to = RectF(left, top, left + COVER, top + COVER)
            canvas.save()
            canvas.clipPath(Path().apply { addRoundRect(to, 24f, 24f, Path.Direction.CW) })
            canvas.drawBitmap(cover, from, to, Paint(Paint.FILTER_BITMAP_FLAG))
            canvas.restore()
            left += COVER + 32f
        }
        val titlePaint = textPaint(42f, colours.text, face, bold = true)
        val artistPaint = textPaint(36f, (colours.text and RGB) or SECOND_ALPHA, face, bold = false)
        val space = WIDTH - MARGIN - left
        canvas.drawText(TextUtils.ellipsize(title, titlePaint, space, TextUtils.TruncateAt.END).toString(), left, top + COVER / 2 - 8f, titlePaint)
        canvas.drawText(TextUtils.ellipsize(artist, artistPaint, space, TextUtils.TruncateAt.END).toString(), left, top + COVER / 2 + 48f, artistPaint)
        return out
    }

    private fun textPaint(size: Float, colour: Int, face: Typeface?, bold: Boolean) = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = size
        color = colour
        typeface = Typeface.create(face ?: Typeface.DEFAULT, if (bold) Typeface.BOLD else Typeface.NORMAL)
    }

    private fun lyricLayout(lines: List<String>, size: Float, colour: Int, face: Typeface?, width: Int): StaticLayout {
        val text = lines.joinToString("\n\n")
        return StaticLayout.Builder.obtain(text, 0, text.length, textPaint(size, colour, face, bold = true), width)
            .setAlignment(Layout.Alignment.ALIGN_NORMAL)
            .setLineSpacing(0f, 1.05f)
            .build()
    }

    private const val OPAQUE = 0xFF000000.toInt()
    private const val RGB = 0x00FFFFFF
    private const val SPOT_ALPHA = 0xB0000000.toInt()
    private const val SECOND_ALPHA = 0xB8000000.toInt()
}

/**
 * Draws the card for [song] and hands it to the system's share sheet as a PNG through the
 * export folder (res/xml/export_paths.xml). [fallback] is used with no album palette.
 */
suspend fun shareLyricImage(context: Context, host: CoreHost, song: Song, lines: List<String>, fallback: CardColours): Result<Unit> = runCatching {
    val palette = song.albumId?.let { runCatching { host.core.albumPalette(it) }.getOrNull() }
    val colours = palette?.let { p ->
        fun argb(hex: String) = android.graphics.Color.parseColor("#" + hex.removePrefix("#"))
        CardColours(argb(p.base), p.stops.map(::argb), argb(p.text))
    } ?: fallback
    val file = withContext(Dispatchers.IO) {
        val cover = ArtworkCache.file(context, ArtworkOf.SONG, song.id, COVER_PX)?.let { BitmapFactory.decodeFile(it.path) }
        val face = runCatching { ResourcesCompat.getFont(context, R.font.inter_variable) }.getOrNull()
        val card = LyricCard.draw(lines, song.title, song.artist, cover, colours, face)
        val dir = File(context.cacheDir, "exports").apply { mkdirs() }
        // One lyric image at a time in the folder.
        dir.listFiles()?.filter { it.name.startsWith("lyric-") }?.forEach { it.delete() }
        File(dir, "lyric-${song.id}.png").also { f -> f.outputStream().use { card.compress(Bitmap.CompressFormat.PNG, 100, it) } }
    }
    val uri = FileProvider.getUriForFile(context, context.packageName + ".exports", file)
    val send = Intent(Intent.ACTION_SEND).apply {
        type = "image/png"
        putExtra(Intent.EXTRA_STREAM, uri)
        clipData = ClipData.newRawUri("", uri)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
    context.startActivity(Intent.createChooser(send, "Share lyrics").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}

private const val COVER_PX = 320
