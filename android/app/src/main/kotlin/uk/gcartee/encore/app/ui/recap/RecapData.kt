package uk.gcartee.encore.app.ui.recap

import android.content.Context
import android.graphics.Bitmap
import androidx.compose.runtime.Immutable
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asAndroidBitmap
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.recap.Recap
import uk.gcartee.encore.app.recap.RecapLab
import uk.gcartee.encore.app.recap.RecapPage
import uk.gcartee.encore.app.recap.RecapPages
import uk.gcartee.encore.app.recap.RecapSeed
import uk.gcartee.encore.app.recap.RecapStore
import uk.gcartee.encore.app.recap.RecapTones
import uk.gcartee.encore.app.ui.components.ArtworkCache
import uk.gcartee.encore.core.ArtworkOf
import uk.gcartee.encore.core.Song

/** One of the recap's songs as the library has it now. */
@Immutable
data class RecapTrack(val key: String, val id: Long?, val title: String, val artist: String, val albumId: Long? = null)

/** What the library knows about the recap's names. Empty until it has been asked. */
@Immutable
data class RecapLibrary(
    /** Every recap song the library still has, by its key. */
    val songs: Map<String, RecapTrack> = emptyMap(),
    /** The Top Songs playlist's songs the library has, in its order. */
    val playlist: List<RecapTrack> = emptyList(),
    val artistId: Long? = null,
    /** The song the top artist's screen plays. */
    val artistSong: RecapTrack? = null,
    val albumId: Long? = null,
    /** The top album's songs, for Play album. */
    val albumSongs: List<Long> = emptyList(),
    val albumSong: RecapTrack? = null,
    /** The albums whose covers fill the shapes, best loved first. */
    val coverAlbums: List<Long> = emptyList(),
    val ready: Boolean = false,
)

/** The pictures the screens draw. Each is null (or left out) until loaded, and when there is none. */
@Immutable
data class RecapPictures(
    /** The media server's photo of the top artist, or a cover of theirs when it has none. */
    val artist: ImageBitmap? = null,
    val album: ImageBitmap? = null,
    /** Covers of the top songs, by song key. */
    val songs: Map<String, ImageBitmap> = emptyMap(),
    /** Album covers for the welcome and the time listened. */
    val covers: List<ImageBitmap> = emptyList(),
    /** The colours each screen's own picture leads with. */
    val seeds: Map<RecapRole, RecapSeed> = emptyMap(),
    /** Everything that can be loaded has been. */
    val ready: Boolean = false,
)

/** Which screen's colours. */
enum class RecapRole { WELCOME, ARTIST, SONGS, ALBUM, MINUTES, SHARE, PLAYLIST }

fun roleOf(page: RecapPage): RecapRole = when (page) {
    RecapPage.Welcome -> RecapRole.WELCOME
    is RecapPage.Artist -> RecapRole.ARTIST
    is RecapPage.Songs -> RecapRole.SONGS
    is RecapPage.Album -> RecapRole.ALBUM
    is RecapPage.Minutes -> RecapRole.MINUTES
    is RecapPage.Share -> RecapRole.SHARE
    is RecapPage.Playlist -> RecapRole.PLAYLIST
}

/** A recap with its screens and what the library gave for them. */
@Immutable
class RecapView(
    val recap: Recap,
    val pages: List<RecapPage> = RecapPages.of(recap),
    val library: RecapLibrary = RecapLibrary(),
    val pictures: RecapPictures = RecapPictures(),
    /** "Nov 30": the day the counting reached. */
    val countedThrough: String = "",
) {
    private val years = RecapTones.yearColours(recap.palette)

    /** The same recap and screens with what has been loaded since. */
    fun with(library: RecapLibrary = this.library, pictures: RecapPictures = this.pictures): RecapView =
        RecapView(recap, pages, library, pictures, countedThrough)

    /**
     * A screen's colours: from its own picture, else one of the year's colours. The
     * screens with no picture of their own take the year's colours, each a hue apart.
     */
    fun tones(role: RecapRole): RecapTones = RecapTones.of(
        pictures.seeds[role] ?: RecapSeed(
            when (role) {
                RecapRole.WELCOME, RecapRole.MINUTES -> years[0]
                RecapRole.ARTIST -> apart(1)
                RecapRole.SONGS -> apart(2)
                RecapRole.ALBUM -> apart(3)
                RecapRole.SHARE -> apart(1)
                RecapRole.PLAYLIST -> apart(2)
            },
        ),
    )

    /** The [n]th year colour whose hue is at least 50 degrees from those taken before it. */
    private fun apart(n: Int): Int {
        val taken = mutableListOf(years[0])
        fun far(a: Int, b: Int): Boolean {
            val d = kotlin.math.abs(RecapLab.of(a)[2] - RecapLab.of(b)[2])
            return minOf(d, 360.0 - d) >= 50.0
        }
        for (c in years) {
            if (taken.size > n) break
            if (taken.all { far(it, c) }) taken += c
        }
        return taken.getOrElse(n) { years[n % years.size] }
    }
}

private fun same(a: String, b: String) = a.trim().equals(b.trim(), ignoreCase = true)

/** Whether [credit] ("A", or "A, B") names [artist] first. */
private fun credits(credit: String, artist: String) = same(credit, artist) || credit.trim().startsWith("${artist.trim()}, ", ignoreCase = true)

/** Asks the library about [view]'s songs, artist and album. Off the main thread; works offline. */
suspend fun loadRecapLibrary(host: CoreHost, view: RecapView): RecapLibrary = withContext(Dispatchers.IO) {
    val core = host.core
    val pages = view.pages
    val artist = pages.filterIsInstance<RecapPage.Artist>().firstOrNull()?.artist
    val album = pages.filterIsInstance<RecapPage.Album>().firstOrNull()?.album
    val closer = pages.filterIsInstance<RecapPage.Playlist>().firstOrNull()?.closer
    val top = pages.filterIsInstance<RecapPage.Songs>().firstOrNull()?.top.orEmpty()
    // Best loved first: the top five, the fifty of the detail, then the playlist.
    val ranked = (top.map { it.key } + view.recap.detail?.topSongs.orEmpty().map { it.key } + closer?.songKeys.orEmpty()).distinct()
    val found: Map<String, Song> = RecapStore.songs(host, ranked)
    val tracks = ranked.mapNotNull { key -> found[key]?.let { key to RecapTrack(key, it.id, it.title, it.artist, it.albumId) } }.toMap()
    val inOrder = ranked.mapNotNull { key -> found[key]?.let { key to it } }

    val artistId = artist?.let { a -> runCatching { core.search(a.name).artists.firstOrNull { same(it.name, a.name) }?.id }.getOrNull() }
    val artistSong = artist?.let { a ->
        inOrder.firstOrNull { (_, s) -> credits(s.artist, a.name) || same(s.albumArtist, a.name) }?.let { tracks[it.first] }
    }
    val albumId = album?.let { a ->
        inOrder.firstOrNull { (_, s) -> s.albumTitle?.let { same(it, a.name) } == true && (credits(s.artist, a.artist) || same(s.albumArtist, a.artist)) }?.second?.albumId
            ?: runCatching {
                val named = core.search(a.name).albums.filter { same(it.title, a.name) }
                (named.firstOrNull { credits(it.artist, a.artist) } ?: named.firstOrNull())?.id
            }.getOrNull()
    }
    val albumSongs = albumId?.let { id -> runCatching { core.album(id).songs.map { it.id } }.getOrNull() }.orEmpty()
    val albumSong = albumId?.let { id -> inOrder.firstOrNull { it.second.albumId == id }?.let { tracks[it.first] } }

    RecapLibrary(
        songs = tracks,
        playlist = closer?.songKeys.orEmpty().mapNotNull { tracks[it] }.distinctBy { it.id },
        artistId = artistId,
        artistSong = artistSong,
        albumId = albumId,
        albumSongs = albumSongs,
        albumSong = albumSong,
        coverAlbums = (listOfNotNull(albumId) + inOrder.mapNotNull { it.second.albumId }).distinct().take(COVERS),
        ready = true,
    )
}

private const val COVERS = 5
private const val BIG_PX = 1080
private const val SMALL_PX = 192
private const val COVER_PX = 600
private const val SEED_PX = 48
private const val OPAQUE = 0xFF shl 24

/** A picture's leading colour, from a small copy of it. */
fun seedOf(image: ImageBitmap): RecapSeed? = runCatching {
    var bitmap = image.asAndroidBitmap()
    if (bitmap.config == Bitmap.Config.HARDWARE) bitmap = bitmap.copy(Bitmap.Config.ARGB_8888, false)
    val small = Bitmap.createScaledBitmap(bitmap, SEED_PX, SEED_PX, true)
    val pixels = IntArray(SEED_PX * SEED_PX)
    small.getPixels(pixels, 0, SEED_PX, 0, 0, SEED_PX, SEED_PX)
    // A see-through pixel (a logo on nothing) says nothing about the colour.
    RecapSeed.of(pixels.filter { it ushr 24 > 200 }.map { it or OPAQUE }.toIntArray())
}.getOrNull()

/**
 * Loads the screens' pictures from the app's artwork cache (the media server's images, or a
 * downloaded album's kept cover, so offline shows what it has). [publish] is called as each
 * arrives; what cannot be loaded stays empty and the screen draws shapes there.
 */
suspend fun loadRecapPictures(context: Context, view: RecapView, publish: (RecapPictures) -> Unit) = coroutineScope {
    val lib = view.library
    val top = view.pages.filterIsInstance<RecapPage.Songs>().firstOrNull()?.top.orEmpty()
    val songs = ConcurrentHashMap<String, ImageBitmap>()
    var pictures = RecapPictures()
    fun update(change: (RecapPictures) -> RecapPictures) {
        pictures = change(pictures)
        publish(pictures)
    }
    suspend fun load(of: ArtworkOf, id: Long?, px: Int): ImageBitmap? = id?.let { runCatching { ArtworkCache.load(context, of, it, px) }.getOrNull() }
    suspend fun seed(role: RecapRole, image: ImageBitmap?) {
        val s = image?.let { withContext(Dispatchers.Default) { seedOf(it) } } ?: return
        update { it.copy(seeds = it.seeds + (role to s)) }
    }

    val jobs = listOf(
        async {
            if (view.pages.none { it is RecapPage.Artist }) return@async
            // The server's photo; with none, a cover of theirs.
            val image = load(ArtworkOf.ARTIST, lib.artistId, BIG_PX)
                ?: load(ArtworkOf.SONG, lib.artistSong?.id, BIG_PX)
                ?: load(
                    ArtworkOf.ALBUM,
                    lib.artistId?.let { id ->
                        withContext(Dispatchers.IO) {
                            runCatching { CoreHost.get(context).core.artist(id).albums.firstOrNull { it.hasArtwork }?.id }.getOrNull()
                        }
                    },
                    BIG_PX,
                )
            seed(RecapRole.ARTIST, image)
            update { it.copy(artist = image) }
        },
        async {
            val first = top.firstOrNull() ?: return@async
            val image = load(ArtworkOf.SONG, lib.songs[first.key]?.id, BIG_PX) ?: return@async
            songs[first.key] = image
            seed(RecapRole.SONGS, image)
            seed(RecapRole.PLAYLIST, image)
            update { it.copy(songs = songs.toMap()) }
        },
        async {
            top.drop(1).forEach { s ->
                load(ArtworkOf.SONG, lib.songs[s.key]?.id, SMALL_PX)?.let { image ->
                    songs[s.key] = image
                    update { it.copy(songs = songs.toMap()) }
                }
            }
        },
        async {
            val image = load(ArtworkOf.ALBUM, lib.albumId, BIG_PX) ?: return@async
            seed(RecapRole.ALBUM, image)
            update { it.copy(album = image) }
        },
        async {
            val covers = lib.coverAlbums.map { id -> async { load(ArtworkOf.ALBUM, id, COVER_PX) } }.awaitAll().filterNotNull()
            update { it.copy(covers = covers) }
        },
    )
    jobs.awaitAll()
    update { it.copy(ready = true) }
}
