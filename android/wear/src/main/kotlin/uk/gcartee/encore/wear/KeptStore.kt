package uk.gcartee.encore.wear

import android.content.Context
import android.util.Log
import java.io.File
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import uk.gcartee.encore.wearlink.KeptSong
import uk.gcartee.encore.wearlink.KeptSongCodec

/**
 * ADR android-0017: the songs kept on the watch, in the app's private storage (never backed
 * up). For each: `<key>.meta`, the header the phone sent, and `<key>.audio`. A transfer lands
 * in `incoming/` and is kept only when every byte its header promised is there.
 */
object KeptStore {
    private const val TAG = "KeptStore"
    private val _songs = MutableStateFlow<List<KeptSong>>(emptyList())
    val songs: StateFlow<List<KeptSong>> = _songs.asStateFlow()

    private fun dir(context: Context) = File(context.filesDir, "kept").apply { mkdirs() }

    /** Where a channel's bytes land until they are complete. */
    fun incoming(context: Context, key: String): File = File(File(context.filesDir, "incoming").apply { mkdirs() }, key)

    fun audio(context: Context, key: String): File = File(dir(context), "$key.audio")

    @Synchronized
    fun load(context: Context) {
        _songs.value = read(dir(context))
    }

    /** The kept songs in [folder], by artist, album and title. */
    fun read(folder: File): List<KeptSong> = folder.listFiles().orEmpty()
        .filter { it.name.endsWith(".meta") }
        .mapNotNull { meta ->
            val song = meta.inputStream().use(KeptSongCodec::read) ?: return@mapNotNull null
            song.takeIf { File(folder, "${it.key}.audio").length() == it.sizeBytes }
        }
        .sortedWith(compareBy({ it.artist.lowercase() }, { it.album.lowercase() }, { it.title.lowercase() }))

    /**
     * Takes a finished transfer: [file] holds the header and then the audio. Writes both into
     * [folder] and answers the song, or null when it arrived short or isn't one of ours.
     * [file] is deleted either way.
     */
    fun take(file: File, folder: File): KeptSong? {
        try {
            file.inputStream().buffered().use { input ->
                val song = KeptSongCodec.read(input) ?: return null
                folder.mkdirs()
                val part = File(folder, "${song.key}.part")
                val copied = part.outputStream().use { input.copyTo(it) }
                if (copied != song.sizeBytes) {
                    part.delete()
                    return null
                }
                val audio = File(folder, "${song.key}.audio")
                audio.delete()
                if (!part.renameTo(audio)) return null
                File(folder, "${song.key}.meta").outputStream().use { KeptSongCodec.write(it, song) }
                return song
            }
        } finally {
            file.delete()
        }
    }

    @Synchronized
    fun receive(context: Context, key: String) {
        val file = incoming(context, key)
        if (!file.isFile) return
        val song = runCatching { take(file, dir(context)) }
            .onFailure { Log.w(TAG, "A song couldn't be kept: ${it.javaClass.simpleName}") }
            .getOrNull()
        if (song == null) Log.w(TAG, "A song arrived incomplete")
        load(context)
    }

    @Synchronized
    fun remove(context: Context, key: String) {
        File(dir(context), "$key.meta").delete()
        File(dir(context), "$key.audio").delete()
        load(context)
    }

    /** ADR android-0018: a profile left the phone: its songs leave the watch. */
    @Synchronized
    fun removeProfiles(context: Context, profiles: Set<String>) {
        removeProfiles(dir(context), profiles)
        File(context.filesDir, "incoming").listFiles().orEmpty()
            .filter { KeptSong.profileOf(it.name) in profiles }.forEach { it.delete() }
        load(context)
    }

    fun removeProfiles(folder: File, profiles: Set<String>) {
        folder.listFiles().orEmpty().filter { KeptSong.profileOf(it.name) in profiles }.forEach { it.delete() }
    }

    @Synchronized
    fun removeAll(context: Context) {
        dir(context).listFiles().orEmpty().forEach { it.delete() }
        load(context)
    }
}
