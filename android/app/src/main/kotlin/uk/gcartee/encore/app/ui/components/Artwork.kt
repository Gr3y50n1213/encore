package uk.gcartee.encore.app.ui.components

import android.content.Context
import android.graphics.BitmapFactory
import android.util.LruCache
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.foundation.layout.size
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.core.ArtworkOf

/**
 * Album art at the exact pixel size the core asks the server for (CORE-API `artwork`).
 * The platform's loader caches it: memory first, then a disk cache named by a hash of
 * the URL (the URL carries the token, so it never becomes a file name). One plain corner
 * radius on all four corners (CLAUDE.md, board 04).
 */
@Composable
fun Artwork(
    of: ArtworkOf,
    id: Long,
    size: Dp,
    modifier: Modifier = Modifier,
    cornerRadius: Dp = 8.dp,
    /** False: transparent until the image arrives, so something drawn beneath shows (a mosaic). */
    placeholder: Boolean = true,
    /** True: fill the frame it is given (a carousel item) instead of keeping a square. */
    fill: Boolean = false,
) {
    val context = LocalContext.current
    val px = with(LocalDensity.current) { size.roundToPx() }.coerceIn(64, 1200)
    var image by remember(of, id, px) { mutableStateOf(ArtworkCache.memory(context, of, id, px)) }
    LaunchedEffect(of, id, px) {
        if (image == null) image = ArtworkCache.load(context, of, id, px)
    }
    val shape = RoundedCornerShape(cornerRadius)
    Box(
        modifier
            .let { if (fill) it.fillMaxSize() else it.aspectRatio(1f) }
            .clip(shape)
            .let { if (placeholder) it.background(MaterialTheme.colorScheme.surfaceContainerHighest) else it }
            .clearAndSetSemantics { },
    ) {
        image?.let {
            Image(bitmap = it, contentDescription = null, contentScale = ContentScale.Crop, modifier = Modifier.matchParentSize())
        }
    }
}

object ArtworkCache {
    private val memory = object : LruCache<String, ImageBitmap>(MEMORY_CACHE_BYTES) {
        override fun sizeOf(key: String, value: ImageBitmap) = value.width * value.height * 4
    }

    /** IDs are per profile (each has its own database), so the key names the profile. */
    private fun key(context: Context, of: ArtworkOf, id: Long, px: Int): String {
        val profile = runCatching { CoreHost.get(context).core.currentProfile() }.getOrNull().orEmpty()
        return "$profile-${of.name}-$id-$px"
    }

    fun memory(context: Context, of: ArtworkOf, id: Long, px: Int): ImageBitmap? = memory.get(key(context, of, id, px))

    suspend fun load(context: Context, of: ArtworkOf, id: Long, px: Int): ImageBitmap? = withContext(Dispatchers.IO) {
        val key = key(context, of, id, px)
        memory.get(key)?.let { return@withContext it }
        val bytes = file(context, of, id, px)?.readBytes() ?: return@withContext null
        // A cover from a music file on the phone can be thousands of pixels across
        // (mock-up 49): decode it near the size shown, as a profile picture is.
        val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
        var sample = 1
        while (opts.outWidth / (sample * 2) >= px && opts.outHeight / (sample * 2) >= px) sample *= 2
        val bitmap = decodeUpright(bytes, sample)?.asImageBitmap() ?: return@withContext null
        memory.put(key, bitmap)
        bitmap
    }

    /**
     * The image as a file: a downloaded album's kept cover (the core gives a
     * `file://`, so covers show offline, Phase 8), else the disk cache, fetched once.
     * Blocking: call it off the main thread.
     */
    fun file(context: Context, of: ArtworkOf, id: Long, px: Int): File? {
        val request = runCatching { CoreHost.get(context).core.artwork(of, id, px.toUInt()) }.getOrNull()
        if (request != null && request.url.startsWith("file:")) {
            return runCatching { File(java.net.URI(request.url)) }.getOrNull()?.takeIf { it.isFile }
        }
        val dir = File(context.cacheDir, "artwork").apply { mkdirs() }
        val file = File(dir, hash(key(context, of, id, px)))
        if (file.isFile) return file
        request ?: return null
        val bytes = fetch(request.url, request.headers.associate { it.name to it.value }) ?: return null
        return runCatching { file.writeBytes(bytes); file }.getOrNull()
    }

    /**
     * A profile's picture (`ProfileSummary.avatar_url`, CORE-API): the media server's,
     * served without a token, or the file of one chosen here, whose name changes with
     * it. Cached in memory only, so a changed server picture shows on the next launch.
     */
    fun memoryUrl(url: String, px: Int): ImageBitmap? = memory.get("url-$px-$url")

    suspend fun loadUrl(url: String, px: Int): ImageBitmap? = withContext(Dispatchers.IO) {
        val key = "url-$px-$url"
        memory.get(key)?.let { return@withContext it }
        val bytes = fetch(url, emptyMap()) ?: return@withContext null
        val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
        var sample = 1
        while (opts.outWidth / (sample * 2) >= px && opts.outHeight / (sample * 2) >= px) sample *= 2
        val bitmap = decodeUpright(bytes, sample)?.asImageBitmap() ?: return@withContext null
        memory.put(key, bitmap)
        bitmap
    }

    /**
     * Decodes an image the way it is meant to be seen: a phone photo used as a profile
     * picture often stores its turn in EXIF, which the decoder ignores (it came out a
     * quarter turn off).
     */
    /**
     * A chosen picture cut to its middle square, upright and no larger than [side], for a
     * profile (`set_profile_avatar` takes it already cropped). Null: not a picture.
     */
    fun squarePicture(bytes: ByteArray, side: Int): android.graphics.Bitmap? {
        val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
        var sample = 1
        while (minOf(opts.outWidth, opts.outHeight) / (sample * 2) >= side) sample *= 2
        val whole = decodeUpright(bytes, sample) ?: return null
        val crop = uk.gcartee.encore.app.ui.profile.middleSquare(whole.width, whole.height)
        val square = android.graphics.Bitmap.createBitmap(whole, crop.left, crop.top, crop.side, crop.side)
        return if (crop.side <= side) square else android.graphics.Bitmap.createScaledBitmap(square, side, side, true)
    }

    private fun decodeUpright(bytes: ByteArray, sample: Int): android.graphics.Bitmap? {
        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = sample }) ?: return null
        val orientation = runCatching {
            android.media.ExifInterface(java.io.ByteArrayInputStream(bytes)).getAttributeInt(android.media.ExifInterface.TAG_ORIENTATION, android.media.ExifInterface.ORIENTATION_NORMAL)
        }.getOrDefault(android.media.ExifInterface.ORIENTATION_NORMAL)
        val m = android.graphics.Matrix()
        when (orientation) {
            android.media.ExifInterface.ORIENTATION_ROTATE_90 -> m.postRotate(90f)
            android.media.ExifInterface.ORIENTATION_ROTATE_180 -> m.postRotate(180f)
            android.media.ExifInterface.ORIENTATION_ROTATE_270 -> m.postRotate(270f)
            android.media.ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> m.postScale(-1f, 1f)
            android.media.ExifInterface.ORIENTATION_FLIP_VERTICAL -> m.postScale(1f, -1f)
            android.media.ExifInterface.ORIENTATION_TRANSPOSE -> { m.postRotate(90f); m.postScale(-1f, 1f) }
            android.media.ExifInterface.ORIENTATION_TRANSVERSE -> { m.postRotate(270f); m.postScale(-1f, 1f) }
            else -> return bitmap
        }
        return android.graphics.Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, m, true)
    }

    private fun fetch(url: String, headers: Map<String, String>): ByteArray? = runCatching {
        // A picture the listener chose is a file on this device (`set_profile_avatar`).
        if (url.startsWith("file:")) return@runCatching File(java.net.URI(url)).readBytes()
        uk.gcartee.encore.app.core.Contacted.note(url)
        val conn = URL(url).openConnection() as HttpURLConnection
        try {
            conn.connectTimeout = 10_000
            conn.readTimeout = 15_000
            conn.instanceFollowRedirects = false
            headers.forEach(conn::setRequestProperty)
            if (conn.responseCode != 200) return@runCatching null
            conn.inputStream.use { it.readBytes() }
        } finally {
            conn.disconnect()
        }
    }.getOrNull()

    private fun hash(s: String): String =
        MessageDigest.getInstance("SHA-256").digest(s.toByteArray()).joinToString("") { "%02x".format(it) }
}

/**
 * A profile's circle (boards 05 and 14): the media server's user picture when there is one
 * (`avatar_url`), else the initials on a tonal circle.
 */
@Composable
fun ProfileAvatar(
    initials: String,
    avatarUrl: String?,
    size: Dp,
    modifier: Modifier = Modifier,
    container: androidx.compose.ui.graphics.Color = MaterialTheme.colorScheme.surfaceContainerHighest,
    content: androidx.compose.ui.graphics.Color = MaterialTheme.colorScheme.onSurface,
) {
    val px = with(LocalDensity.current) { size.roundToPx() }.coerceIn(48, 512)
    var image by remember(avatarUrl, px) { mutableStateOf(avatarUrl?.let { ArtworkCache.memoryUrl(it, px) }) }
    LaunchedEffect(avatarUrl, px) {
        if (image == null && avatarUrl != null) image = ArtworkCache.loadUrl(avatarUrl, px)
    }
    Box(
        modifier.size(size).clip(androidx.compose.foundation.shape.CircleShape).background(container),
        contentAlignment = androidx.compose.ui.Alignment.Center,
    ) {
        val bitmap = image
        if (bitmap != null) {
            Image(bitmap = bitmap, contentDescription = null, contentScale = ContentScale.Crop, modifier = Modifier.matchParentSize())
        } else {
            androidx.compose.material3.Text(initials, style = uk.gcartee.encore.app.ui.theme.LocalEncoreType.current.buttonLabelSelected, color = content)
        }
    }
}

/**
 * Cover art kept in memory: an eighth of what Android lets the app use, at most 48 MB, so a
 * 1 GB projector (Encore TV) keeps fewer covers instead of running short.
 */
private val MEMORY_CACHE_BYTES: Int = (Runtime.getRuntime().maxMemory() / 8).coerceAtMost(48L * 1024 * 1024).toInt()
