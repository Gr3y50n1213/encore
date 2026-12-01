package uk.gcartee.encore.app.recap

import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import androidx.core.content.FileProvider
import java.io.File
import java.io.OutputStream
import java.util.Locale
import java.util.TimeZone
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.core.DropTarget
import uk.gcartee.encore.core.DropTargetKind
import uk.gcartee.encore.core.Song
import uk.gcartee.encore.core.SongSort
import uk.gcartee.encore.tokens.EncoreTokens.Recap.Variation

/**
 * Phase 11: the year recap on this device. The core builds the document (its `recap` call,
 * counted off the caller's thread); this keeps the last one per profile and year for a few
 * minutes, so Home, Mixes and the story share one build, and keeps every call off the main
 * thread.
 */
object RecapStore {
    private const val CACHE_MS = 10L * 60L * 1000L
    private val cache = HashMap<String, Pair<Long, Recap>>()

    fun southern(): Boolean = southernHere()

    fun utcOffsetMinutes(nowMs: Long = System.currentTimeMillis()): Int = TimeZone.getDefault().getOffset(nowMs) / 60_000

    private fun profile(host: CoreHost): String = runCatching { host.core.currentProfile() }.getOrNull().orEmpty()

    /** The open profile's recap of [year] (a year or a month, [RecapPeriod]); [fresh] builds it again even when one is cached. */
    suspend fun load(host: CoreHost, year: Int, fresh: Boolean = false): Result<Recap> = withContext(Dispatchers.IO) {
        val profile = profile(host)
        if (!RecapSwitch.refresh(host)) return@withContext Result.success(Recap.off(year))
        val month = RecapPeriod.monthOf(year)
        val key = "$profile:$year"
        val now = System.currentTimeMillis()
        if (!fresh) {
            synchronized(cache) { cache[key] }?.takeIf { now - it.first < CACHE_MS }?.let { return@withContext Result.success(it.second) }
        }
        runCatching {
            parseRecap(
                if (month == null) {
                    host.core.recap(year, Variation.packsAtLaunch, southern(), utcOffsetMinutes(now))
                } else {
                    host.core.recapMonth(RecapPeriod.yearOf(year), month.toUInt(), Variation.packsAtLaunch, southern(), utcOffsetMinutes(now))
                },
            )
        }.onSuccess { r -> synchronized(cache) { cache[key] = now to r } }
    }

    /** Forgets the built documents: after history is cleared, or Recap is turned off. */
    fun forget() = synchronized(cache) { cache.clear() }

    /** Where the profile stopped in [year]'s story, on any of its devices (`recap_progress`). */
    suspend fun progress(host: CoreHost, year: Int): StoryPlace? = withContext(Dispatchers.IO) {
        runCatching {
            host.core.recapProgress(year)?.let { StoryPlace(it.card.toInt(), it.finished, it.updatedUtcMs) }
        }.getOrNull()
    }

    /** One writer at a time and in order, in a scope that outlives the story: Close is never lost. */
    private val writer = CoroutineScope(SupervisorJob() + Dispatchers.IO.limitedParallelism(1))

    /** The card on screen (`set_recap_progress`). Nothing is kept in Guest, where the core refuses. */
    fun saveProgress(host: CoreHost, year: Int, card: Int, finished: Boolean) {
        val profile = profile(host)
        writer.launch {
            // A profile switched meanwhile never takes another profile's place.
            if (profile(host) == profile) runCatching { host.core.setRecapProgress(year, card.coerceAtLeast(0).toUInt(), finished) }
        }
    }

    /** The years with a recap kept on this device or by the companion server, newest first. */
    suspend fun pastYears(host: CoreHost): List<Int> = withContext(Dispatchers.IO) {
        if (!RecapSwitch.refresh(host)) return@withContext emptyList()
        runCatching { host.core.recapKeptYears() }.getOrDefault(emptyList())
    }

    /** Guest has no recap (board 41, "Guest or Private"). */
    suspend fun isGuest(host: CoreHost): Boolean = withContext(Dispatchers.IO) {
        runCatching { host.core.guestSession() != null }.getOrDefault(false)
    }

    /** What Save to library did: [saved] of [wanted] songs went into the new playlist. */
    data class Saved(val saved: Int, val wanted: Int, val playlistId: Long?)

    /** The library's songs for the document's song keys (`recap_songs`); the gone and hidden are left out. */
    suspend fun songs(host: CoreHost, keys: List<String>): Map<String, Song> = withContext(Dispatchers.IO) {
        if (keys.isEmpty()) return@withContext emptyMap()
        runCatching {
            host.core.recapSongs(keys.distinct()).mapNotNull { r -> r.song?.let { r.songKey to it } }.toMap()
        }.getOrDefault(emptyMap())
    }

    /**
     * The Top Songs playlist into the library. [songs] finds most keys; for any it misses the
     * keys are recomputed for the library's songs (the key's own rules, [SongKey]), and a
     * song whose title the recap lists and that the keys missed is found by title and artist.
     * What cannot be found is left out.
     */
    suspend fun saveTopSongs(host: CoreHost, recap: Recap, closer: BeatData.Closer): Result<Saved> = withContext(Dispatchers.IO) {
        runCatching {
            val core = host.core
            val wanted = closer.songKeys
            val known = songs(host, wanted)
            // Hash -> (seconds, song id) for every library song, read a page at a time.
            val byHash = HashMap<String, MutableList<Pair<Long, Long>>>()
            var offset = 0
            while (known.size < wanted.size && offset < LIBRARY_SCAN_MAX) {
                val page = core.songs(SongSort.TITLE, offset.toUInt(), PAGE.toUInt())
                if (page.isEmpty()) break
                for (s in page) {
                    val artists = listOf(s.artist, s.artist.substringBefore(", "), s.albumArtist).filter { it.isNotBlank() }.distinct()
                    for (a in artists) {
                        SongKey.split(SongKey.t1(a, s.title, s.durationMs))?.let { (hash, secs) ->
                            byHash.getOrPut(hash) { mutableListOf() }.add(secs to s.id)
                        }
                    }
                }
                offset += page.size
            }
            val titled = HashMap<String, SongEntry>()
            recap.detail?.topSongs?.forEach { titled[it.key] = it }
            recap.beats.forEach { b -> (b.data as? BeatData.TopSong)?.top?.forEach { titled.putIfAbsent(it.key, it) } }
            val ids = LinkedHashSet<Long>()
            for (key in wanted) {
                val byKey = known[key]?.id ?: SongKey.split(key)?.let { (hash, secs) ->
                    byHash[hash]?.firstOrNull { kotlin.math.abs(it.first - secs) <= uk.gcartee.encore.tokens.EncoreTokens.Recap.Counting.sameSongDurationToleranceSeconds }?.second
                }
                val found = byKey ?: titled[key]?.let { e ->
                    runCatching { core.search(e.title).songs }.getOrDefault(emptyList())
                        .firstOrNull { it.title.equals(e.title, ignoreCase = true) && (it.artist.equals(e.artist, ignoreCase = true) || it.artist.startsWith(e.artist, ignoreCase = true)) }
                        ?.id
                }
                found?.let(ids::add)
            }
            if (ids.isEmpty()) return@runCatching Saved(0, wanted.size, null)
            val edit = core.addTo(DropTarget(DropTargetKind.NEW_PLAYLIST, null), ids.toList(), null, false)
            edit.playlistId?.let { pid -> runCatching { core.renamePlaylist(pid, closer.title.ifBlank { "Your Top Songs ${recap.year}" }) } }
            Saved(ids.size, wanted.size, edit.playlistId)
        }
    }

    private const val PAGE = 500
    private const val LIBRARY_SCAN_MAX = 400_000

    /**
     * Board 39, item 8: a share picture as a PNG made on this device and handed to the system
     * share sheet through the export folder (res/xml/export_paths.xml). Nothing is uploaded.
     */
    suspend fun share(context: Context, bitmap: Bitmap, year: Int, picture: Int, label: String = year.toString()): Result<Unit> = runCatching {
        val file = withContext(Dispatchers.IO) {
            val dir = File(context.cacheDir, "exports").apply { mkdirs() }
            // One recap image at a time in the folder.
            dir.listFiles()?.filter { it.name.startsWith("recap-") }?.forEach { it.delete() }
            val f = File(dir, "recap-$year-${picture + 1}.png")
            f.outputStream().use { writePng(bitmap, it) }
            f
        }
        val uri = FileProvider.getUriForFile(context, context.packageName + ".exports", file)
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "image/png"
            putExtra(Intent.EXTRA_STREAM, uri)
            clipData = ClipData.newRawUri("", uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        context.startActivity(Intent.createChooser(send, "Share your $label").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }

    /** Save: the picture into the file the person chose (the system's "save to" screen, so no storage permission). */
    suspend fun save(context: Context, bitmap: Bitmap, to: Uri): Result<Unit> = withContext(Dispatchers.IO) {
        runCatching {
            val out = requireNotNull(context.contentResolver.openOutputStream(to)) { "no stream" }
            out.use { writePng(bitmap, it) }
        }
    }

    private fun writePng(bitmap: Bitmap, out: OutputStream) {
        val soft = if (bitmap.config == Bitmap.Config.HARDWARE) bitmap.copy(Bitmap.Config.ARGB_8888, false) else bitmap
        check(soft.compress(Bitmap.CompressFormat.PNG, 100, out)) { "not written" }
    }
}

/** The synced place in a year's story. */
data class StoryPlace(val card: Int, val finished: Boolean, val updatedUtcMs: Long)

/**
 * Board 41, "Updated": the plays seen last time (the final run's "12 more plays" line), per
 * profile and year, on this device. The card and the finish flag are the core's, synced.
 */
class RecapSeen(context: Context, private val profile: String) {
    private val prefs = context.getSharedPreferences("recap-progress", Context.MODE_PRIVATE)

    private fun k(year: Int) = "$profile:$year:plays"

    fun plays(year: Int): Long = prefs.getLong(k(year), -1L)

    fun setPlays(year: Int, plays: Long) {
        prefs.edit().putLong(k(year), plays).apply()
    }
}

/**
 * Board 41, "Recap off": nothing is shown on Home, in Mixes or on the widget, and no recap
 * is built. The switch is the profile's, in the core (`set_recap_enabled`), so every device
 * and the companion server keep to it. A copy is kept here for the widget, which never
 * opens the core.
 */
object RecapSwitch {
    private fun copy(context: Context) = context.getSharedPreferences("recap-enabled", Context.MODE_PRIVATE)

    /** Where the switch was kept when it was this device's alone: true meant off. */
    private fun old(context: Context) = context.getSharedPreferences("recap-switch", Context.MODE_PRIVATE)

    /** The last known answer for [profile]. */
    fun on(context: Context, profile: String): Boolean =
        !copy(context).getBoolean(profile, false) && !old(context).getBoolean(profile, false)

    private fun keep(context: Context, profile: String, on: Boolean) {
        copy(context).edit().putBoolean(profile, !on).apply()
    }

    /**
     * Asks the core for the open profile's switch and copies it. One turned off before the
     * core had the setting is moved into it (tried again later if it can't be, as in Guest).
     * Call off the main thread.
     */
    fun refresh(host: CoreHost): Boolean {
        val context = host.context
        val profile = runCatching { host.core.currentProfile() }.getOrNull() ?: return true
        if (old(context).getBoolean(profile, false) && runCatching { host.core.setRecapEnabled(false) }.isSuccess) {
            old(context).edit().remove(profile).apply()
        }
        val enabled = runCatching { host.core.recapEnabled() }.getOrNull() ?: return on(context, profile)
        val on = enabled && !old(context).getBoolean(profile, false)
        keep(context, profile, on)
        return on
    }

    /** Turns the open profile's recap on or off, everywhere. */
    fun set(host: CoreHost, on: Boolean): Result<Unit> = runCatching {
        val profile = host.core.currentProfile().orEmpty()
        host.core.setRecapEnabled(on)
        old(host.context).edit().remove(profile).apply()
        keep(host.context, profile, on)
        RecapStore.forget()
    }
}

/** Whether this device's seasons are the southern hemisphere's (recaps and time capsules). */
fun southernHere(): Boolean = RecapRules.southern(Locale.getDefault().country, TimeZone.getDefault().id)
