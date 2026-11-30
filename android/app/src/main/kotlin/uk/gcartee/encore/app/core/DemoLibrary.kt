package uk.gcartee.encore.app.core

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Shader
import android.net.Uri
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.pow
import kotlin.math.sin
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import uk.gcartee.encore.core.LocalFoundFile
import uk.gcartee.encore.core.SignedIn

/**
 * The demo library (board 21, item 7): a few short tracks with synced lyrics and covers
 * that the app makes itself, on the phone, so there is nothing to license, download or
 * sign in to. The names and words are invented and the sound is synthesized here. It is
 * its own profile with only these files (the core's device source), so demo songs never
 * mix with a real profile's.
 */
object DemoLibrary {
    const val PROFILE_NAME = "Demo library"
    /** The folder's address in the core: not a folder Android knows, so nothing looks through it. */
    const val FOLDER_URI = "encore-demo:library"

    data class Album(val title: String, val artist: String, val genre: String, val year: Int, val top: Int, val bottom: Int, val tracks: List<String>)

    val albums = listOf(
        Album("Paper Harbour", "The Tin Lanterns", "Folk", 2024, 0xFF0F6E78.toInt(), 0xFFF2B880.toInt(), listOf("Low Water", "Kite String", "Borrowed Compass", "Lamps Along the Quay")),
        Album("Night Greenhouse", "Mara Quill", "Electronic", 2025, 0xFF2D1B69.toInt(), 0xFF35C98E.toInt(), listOf("Fern Light", "Glass Roof", "Slow Sprinklers", "Moth Hours")),
        Album("Small Weather", "Orchard Relay", "Pop", 2023, 0xFFB23A48.toInt(), 0xFFFFD166.toInt(), listOf("Umbrella Weekend", "Chalk Clouds", "Warm Front", "Last Puddle")),
    )

    /** Invented lines, one every few seconds, as an `.lrc` file's text. */
    private val LINES = listOf(
        "The morning draws a quiet line", "We fold the map and let it lie", "A little light on every sill",
        "The kettle hums, the street is still", "Hold the door for one more song", "The shortest way is twice as long",
    )

    const val SECONDS = 36
    private const val RATE = 22_050
    private const val FIRST_LINE_S = 4
    private const val LINE_EVERY_S = 5

    fun lyrics(trackIndex: Int): String = (0 until LINES.size).joinToString("\n") { i ->
        val at = FIRST_LINE_S + i * LINE_EVERY_S
        "[%02d:%02d.00]%s".format(java.util.Locale.ROOT, at / 60, at % 60, LINES[(trackIndex + i) % LINES.size])
    }

    fun isDemo(host: CoreHost): Boolean = runCatching { host.core.localFolders().any { it.uri == FOLDER_URI } }.getOrDefault(false)

    private class Track(val file: File, val cover: File, val lrc: String)

    /** Makes the files, then the profile and its library. The profile is open when it returns. */
    suspend fun create(host: CoreHost): Result<SignedIn> = withContext(Dispatchers.IO) {
        runCatching {
            val tracks = write(host.context)
            val signed = host.core.createDeviceProfile(PROFILE_NAME)
            val folder = host.core.addLocalFolder(FOLDER_URI, "Demo tracks")
            val seen = tracks.map { t ->
                val uri = Uri.fromFile(t.file).toString()
                host.core.localAddFile(
                    LocalFoundFile(
                        folderId = folder.folderId,
                        uri = uri,
                        fileName = t.file.name,
                        size = t.file.length().toULong(),
                        modifiedMs = t.file.lastModified(),
                        readPath = t.file.absolutePath,
                        readFd = null,
                        lrc = t.lrc,
                        folderCoverPath = t.cover.absolutePath,
                        folderCoverFd = null,
                    ),
                )
                uri
            }
            host.core.localFinishLook(folder.folderId, seen)
            signed
        }
    }

    private fun write(context: Context): List<Track> {
        val dir = File(context.filesDir, "demo").apply { mkdirs() }
        var n = 0
        return albums.flatMapIndexed { a, album ->
            val cover = File(dir, "cover-${a + 1}.png")
            drawCover(album, a, cover)
            album.tracks.mapIndexed { i, title ->
                val index = n++
                val file = File(dir, "%02d - %s - %s.wav".format(java.util.Locale.ROOT, i + 1, album.artist, title))
                file.writeBytes(wav(tune(index), title, album, i + 1))
                Track(file, cover, lyrics(index))
            }
        }
    }

    /** A soft arpeggio over a bass note; each track has its own key, pace and shape. */
    fun tune(index: Int, seconds: Int = SECONDS): ShortArray {
        val steps = listOf(0, 4, 7, 12, 7, 4, 9, 5)
        val root = 196.0 * 2.0.pow((index * 5 % 12) / 12.0)
        val noteSamples = RATE * (28 + index % 4 * 6) / 100
        val out = ShortArray(RATE * seconds)
        for (i in out.indices) {
            val note = i / noteSamples
            val t = (i % noteSamples).toDouble() / RATE
            val time = i.toDouble() / RATE
            val f = root * 2.0.pow(steps[(note * (1 + index % 3)) % steps.size] / 12.0)
            val bass = root / 2.0 * 2.0.pow(steps[(note / 8) % 4] / 12.0)
            val envelope = minOf(1.0, t * 80.0) * exp(-t * 5.0)
            val fade = minOf(1.0, time, seconds - time).coerceAtLeast(0.0)
            val v = (sin(2 * PI * f * t) + 0.3 * sin(4 * PI * f * t)) * envelope * 0.35 + sin(2 * PI * bass * time) * 0.18
            out[i] = (v * fade * Short.MAX_VALUE * 0.7).toInt().toShort()
        }
        return out
    }

    /** 16-bit mono WAV with its title, artist, album, track, genre and year in a LIST INFO chunk. */
    fun wav(samples: ShortArray, title: String, album: Album, track: Int): ByteArray {
        val info = ByteArrayOutputStream()
        info.write("INFO".toByteArray(Charsets.US_ASCII))
        for ((id, value) in listOf(
            "INAM" to title, "IART" to album.artist, "IPRD" to album.title,
            "ITRK" to track.toString(), "IGNR" to album.genre, "ICRD" to album.year.toString(),
        )) {
            // Zero-terminated, and padded to an even length as RIFF asks.
            val text = value.toByteArray(Charsets.UTF_8) + 0
            info.write(id.toByteArray(Charsets.US_ASCII))
            info.write(le(text.size))
            info.write(text)
            if (text.size % 2 == 1) info.write(0)
        }
        val list = info.toByteArray()
        val data = samples.size * 2
        val total = 4 + (8 + 16) + (8 + list.size) + (8 + data)
        val b = ByteBuffer.allocate(8 + total).order(ByteOrder.LITTLE_ENDIAN)
        b.put("RIFF".toByteArray(Charsets.US_ASCII)).putInt(total).put("WAVE".toByteArray(Charsets.US_ASCII))
        b.put("fmt ".toByteArray(Charsets.US_ASCII)).putInt(16)
            .putShort(1).putShort(1).putInt(RATE).putInt(RATE * 2).putShort(2).putShort(16)
        b.put("LIST".toByteArray(Charsets.US_ASCII)).putInt(list.size).put(list)
        b.put("data".toByteArray(Charsets.US_ASCII)).putInt(data)
        for (s in samples) b.putShort(s)
        return b.array()
    }

    private fun le(n: Int): ByteArray = ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(n).array()

    private fun drawCover(album: Album, index: Int, file: File) {
        val size = 600
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        paint.shader = LinearGradient(0f, 0f, size * 0.4f, size.toFloat(), album.top, album.bottom, Shader.TileMode.CLAMP)
        canvas.drawRect(0f, 0f, size.toFloat(), size.toFloat(), paint)
        paint.shader = null
        paint.color = 0x55FFFFFF
        for (i in 0..index + 1) canvas.drawCircle(size * (0.25f + 0.22f * i), size * (0.7f - 0.15f * i), size * (0.22f - 0.04f * i), paint)
        file.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        bitmap.recycle()
    }
}
