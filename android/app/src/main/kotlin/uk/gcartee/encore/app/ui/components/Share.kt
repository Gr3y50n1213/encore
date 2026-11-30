package uk.gcartee.encore.app.ui.components

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Rect
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import uk.gcartee.encore.core.ArtworkOf

/*
 * Boards 08, 13 and 15: Share and Save image. What is shared is plain words about the music
 * (title, artist, album): never a server address, a link into the library or a token.
 */

/** A song in words. */
fun shareSongText(title: String, artist: String, album: String?): String = listOfNotNull(
    if (artist.isBlank()) title else "$title by $artist",
    album?.takeIf { it.isNotBlank() }?.let { "From the album $it" },
).joinToString("\n")

/** An album in words. */
fun shareAlbumText(title: String, artist: String, year: Int?): String {
    val name = if (artist.isBlank()) title else "$title by $artist"
    return if (year == null) name else "$name ($year)"
}

/** A mix or list: its name, then up to [limit] songs. */
fun shareListText(title: String, songs: List<Pair<String, String>>, limit: Int = SHARE_SONGS): String {
    val lines = songs.take(limit).map { (t, a) -> if (a.isBlank()) t else "$t by $a" }
    val rest = songs.size - lines.size
    return (listOf(title) + lines + listOfNotNull(if (rest > 0) "and $rest more" else null)).joinToString("\n")
}

/** The system's share sheet with [text]. False when nothing on the device can take it. */
fun shareText(context: Context, text: String): Boolean = runCatching {
    val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
    context.startActivity(Intent.createChooser(send, "Share").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}.isSuccess

/** Press and hold on a cover; TalkBack reaches the same menu as a custom action. */
fun Modifier.holdForCoverMenu(enabled: Boolean, onHold: () -> Unit): Modifier = if (!enabled) {
    this
} else {
    pointerInput(onHold) { detectTapGestures(onLongPress = { onHold() }) }
        .semantics { customActions = listOf(CustomAccessibilityAction("Share or save image") { onHold(); true }) }
}

/** The sheet a held cover opens. */
@Composable
fun CoverSheet(onDismiss: () -> Unit, onShare: () -> Unit, onSave: () -> Unit) {
    val share = Icons.share()
    val save = Icons.download()
    ActionSheet(
        onDismiss = onDismiss,
        groups = listOf(listOf(SheetAction("Share", share) { onShare() }, SheetAction("Save image", save) { onSave() })),
    )
}

/**
 * Save a cover as a picture the person places themselves (the system's "save to" screen, so
 * no storage permission). One cover, or a mix's four as its 2x2 mosaic. The returned
 * function takes a title for the file's name. What to draw survives a recreated activity.
 */
@Composable
fun rememberCoverSaver(of: ArtworkOf, ids: List<Long>): (String) -> Unit {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val toaster = LocalAppActions.current.toaster
    var pending by rememberSaveable { mutableStateOf<LongArray?>(null) }
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("image/jpeg")) { uri ->
        val wanted = pending
        pending = null
        if (uri == null || wanted == null) return@rememberLauncherForActivityResult
        val app = context.applicationContext
        scope.launch {
            val saved = withContext(Dispatchers.IO) {
                runCatching {
                    val picture = coverPicture(app, of, wanted.toList())
                    picture != null && app.contentResolver.openOutputStream(uri)?.use { picture.compress(Bitmap.CompressFormat.JPEG, JPEG_QUALITY, it) } == true
                }.getOrDefault(false)
            }
            toaster.show(if (saved) "Image saved" else "Couldn't save the image")
        }
    }
    return { title ->
        pending = ids.take(MOSAIC).toLongArray()
        runCatching { launcher.launch(imageFileName(title)) }.onFailure { toaster.show("Nothing on this device can save the image") }
    }
}

/** A safe file name from a title. */
fun imageFileName(title: String): String =
    title.replace(Regex("[\\\\/:*?\"<>|\\p{Cntrl}]"), " ").replace(Regex("\\s+"), " ").trim().take(NAME_MAX).ifBlank { "cover" } + ".jpg"

private fun coverPicture(context: Context, of: ArtworkOf, ids: List<Long>): Bitmap? {
    val covers = ids.mapNotNull { id -> ArtworkCache.file(context, of, id, SAVE_PX)?.let { BitmapFactory.decodeFile(it.path) } }
    if (covers.size < MOSAIC) return covers.firstOrNull()
    val half = SAVE_PX / 2
    val out = Bitmap.createBitmap(SAVE_PX, SAVE_PX, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(out)
    covers.take(MOSAIC).forEachIndexed { i, c ->
        // The middle square of each cover, as the mosaic on screen crops it.
        val side = minOf(c.width, c.height)
        val from = Rect((c.width - side) / 2, (c.height - side) / 2, (c.width + side) / 2, (c.height + side) / 2)
        val x = (i % 2) * half
        val y = (i / 2) * half
        canvas.drawBitmap(c, from, Rect(x, y, x + half, y + half), null)
    }
    return out
}

private const val SHARE_SONGS = 30
private const val MOSAIC = 4
private const val SAVE_PX = 1200
private const val JPEG_QUALITY = 95
private const val NAME_MAX = 80
