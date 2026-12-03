package uk.gcartee.encore.app.ui.library

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.userMessage
import uk.gcartee.encore.app.ui.components.ActionSheet
import uk.gcartee.encore.app.ui.components.AddToPlaylistSheet
import uk.gcartee.encore.app.ui.components.ConfirmRemoveDownload
import uk.gcartee.encore.app.ui.components.Icons
import uk.gcartee.encore.app.ui.components.LIST_ART_DP
import uk.gcartee.encore.app.ui.components.LIST_ART_RADIUS_DP
import uk.gcartee.encore.app.ui.components.ListRow
import uk.gcartee.encore.app.ui.components.LocalAppActions
import uk.gcartee.encore.app.ui.components.LocalDownloads
import uk.gcartee.encore.app.ui.components.SelectableSongs
import uk.gcartee.encore.app.ui.components.SheetAction
import uk.gcartee.encore.app.ui.components.SongItem
import uk.gcartee.encore.app.ui.components.SwipeAction
import uk.gcartee.encore.app.ui.components.formatLength
import uk.gcartee.encore.app.ui.components.statusBarBacking
import uk.gcartee.encore.app.ui.nav.Route
import uk.gcartee.encore.core.DownloadKind
import uk.gcartee.encore.core.DownloadTarget
import uk.gcartee.encore.core.GenreSummary
import uk.gcartee.encore.core.Song
import uk.gcartee.encore.core.StartedFrom
import uk.gcartee.encore.tokens.EncoreTokens.Grid

/*
 * Library's collections that are not albums, artists or playlists: Liked Songs and the
 * genres (PLAN-UX "Library"). Both read the library off the main thread.
 */

private fun countLine(n: Int) = if (n == 1) "1 song" else "$n songs"

/** The tile Liked Songs wears everywhere: a heart on the theme's soft colour. */
@Composable
fun LikedCover(modifier: Modifier = Modifier, radius: Int = LIST_ART_RADIUS_DP) {
    Box(
        modifier.clip(RoundedCornerShape(radius.dp)).background(MaterialTheme.colorScheme.primaryContainer),
        contentAlignment = Alignment.Center,
    ) {
        Icon(Icons.favorite(true), contentDescription = null, tint = MaterialTheme.colorScheme.onPrimaryContainer, modifier = Modifier.fillMaxSize(HEART_SHARE))
    }
}

/** Liked Songs, first among the playlists. */
@Composable
fun LikedSongsRow(onOpen: (Route) -> Unit) {
    ListRow("Liked Songs", "Every song you've liked", onClick = { onOpen(Route.Liked) }) {
        LikedCover(Modifier.size(LIST_ART_DP.dp))
    }
}

/** Liked Songs: newest like first. Swipe left takes the like away, with Undo. */
@Composable
fun LikedScreen(host: CoreHost, playingSongId: Long?, onBack: () -> Unit, contentPadding: PaddingValues) {
    val actions = LocalAppActions.current
    val remote by host.remoteChanges.collectAsState()
    val sync by host.sync.state.collectAsState()
    val outside by host.likesChanged.collectAsState()
    val songs by produceState<List<Song>?>(null, actions.likes, outside, remote, sync.generation) {
        value = withContext(Dispatchers.IO) { runCatching { host.core.likedSongs(0u, SONGS_MAX) }.getOrDefault(emptyList()) }
    }
    val list = songs ?: run {
        Box(Modifier.fillMaxSize())
        return
    }
    val download = LocalDownloads.current.item(LIKED_TARGET)
    var confirmRemove by remember { mutableStateOf(false) }
    val removeIcon = Icons.remove()
    SongCollection(
        title = "Liked Songs",
        songs = list,
        from = StartedFrom.PLAYLIST,
        contextId = null,
        playingSongId = playingSongId,
        onBack = onBack,
        contentPadding = contentPadding,
        emptyTitle = "Nothing liked yet",
        emptyReason = "Tap the heart on a song and it appears here.",
        third = { tint -> downloadButton(tint, download) { actions.tapDownload(LIKED_TARGET, "Liked Songs", download) { confirmRemove = true } } },
        swipe = { song ->
            SwipeAction("Remove like", destructive = true, icon = { removeIcon }) {
                runCatching { host.core.unlike(listOf(song.id)) }
                    .onSuccess { r ->
                        actions.likesChanged()
                        actions.toaster.show("Removed from Liked Songs") { r.editId?.let { runCatching { host.core.undo(it) } }; actions.likesChanged() }
                    }
                    .onFailure { actions.toaster.show(it.userMessage()) }
            }
        },
        cover = { LikedCover(Modifier.fillMaxWidth().aspectRatio(1f), radius = BIG_RADIUS_DP) },
    )
    if (confirmRemove) {
        ConfirmRemoveDownload("Liked Songs", onConfirm = { actions.removeDownload(LIKED_TARGET, "Liked Songs") }, onDismiss = { confirmRemove = false })
    }
}

/** Library's Genres shelf. A long press offers the genre's actions. */
@Composable
fun GenresList(host: CoreHost, generation: Int, onOpen: (Route) -> Unit, padding: PaddingValues) {
    val genres by produceState<List<GenreSummary>?>(null, generation) {
        value = withContext(Dispatchers.IO) { runCatching { host.core.genres() }.getOrDefault(emptyList()) }
    }
    val list = genres ?: return
    if (list.isEmpty()) {
        EmptyState("Nothing here yet", "Genres appear when your songs are tagged with them.")
        return
    }
    LazyColumn(contentPadding = PaddingValues(bottom = padding.calculateBottomPadding())) {
        itemsIndexed(list, key = { _, g -> g.name }) { _, genre ->
            var menu by remember { mutableStateOf(false) }
            if (menu) GenreMenu(host, genre.name) { menu = false }
            ListRow(genre.name, countLine(genre.songCount.toInt()), onClick = { onOpen(Route.Genre(genre.name)) }, onLongClick = { menu = true }) {
                Box(
                    Modifier.size(LIST_ART_DP.dp).clip(RoundedCornerShape(LIST_ART_RADIUS_DP.dp)).background(MaterialTheme.colorScheme.secondaryContainer),
                    contentAlignment = Alignment.Center,
                ) { Icon(Icons.library(false), contentDescription = null, tint = MaterialTheme.colorScheme.onSecondaryContainer) }
            }
        }
    }
}

@Composable
private fun GenreMenu(host: CoreHost, name: String, onDismiss: () -> Unit) {
    val actions = LocalAppActions.current
    val songs by produceState<List<Song>?>(null, name) {
        value = withContext(Dispatchers.IO) { runCatching { host.core.genreSongs(name, 0u, SONGS_MAX) }.getOrDefault(emptyList()) }
    }
    var sheet by remember { mutableStateOf(true) }
    var addAll by remember { mutableStateOf<List<Song>?>(null) }
    val list = songs ?: return
    if (sheet) {
        val ids = list.map { it.id }
        val play = Icons.play()
        val shuffle = Icons.shuffle()
        val next = Icons.playNext()
        val queue = Icons.queue()
        val add = Icons.playlistAdd()
        val spark = Icons.spark()
        ActionSheet(
            onDismiss = { sheet = false },
            header = { SheetHeader(name, countLine(list.size)) { LikedOrMosaic(list) } },
            quick = listOf(
                SheetAction("Play", play) { actions.play(ids, 0, StartedFrom.GENRE, name, name) },
                SheetAction("Shuffle", shuffle) { if (ids.isNotEmpty()) actions.play(ids, ids.indices.random(), StartedFrom.GENRE, name, name, shuffle = true) },
                SheetAction("Play next", next) { actions.playNext(list) },
            ),
            groups = listOf(
                listOf(
                    SheetAction("Smart shuffle", spark) { actions.smartShuffle(ids, StartedFrom.GENRE, name, name) },
                    SheetAction("Add to queue", queue) { actions.addToQueue(list) },
                    SheetAction("Add all to a playlist", add) { addAll = list },
                ),
            ),
        )
    }
    androidx.compose.runtime.LaunchedEffect(sheet, addAll) { if (!sheet && addAll == null) onDismiss() }
    addAll?.let { AddToPlaylistSheet(it) { addAll = null } }
}

@Composable
private fun LikedOrMosaic(songs: List<Song>) {
    Box(Modifier.size(LIST_ART_DP.dp).clip(RoundedCornerShape(LIST_ART_RADIUS_DP.dp))) { MosaicFill(coverSongs(songs), Modifier.fillMaxSize()) }
}

/** One genre's songs. */
@Composable
fun GenreScreen(host: CoreHost, name: String, playingSongId: Long?, onBack: () -> Unit, contentPadding: PaddingValues) {
    val sync by host.sync.state.collectAsState()
    val songs by produceState<List<Song>?>(null, name, sync.generation) {
        value = withContext(Dispatchers.IO) { runCatching { host.core.genreSongs(name, 0u, SONGS_MAX) }.getOrDefault(emptyList()) }
    }
    val list = songs ?: run {
        Box(Modifier.fillMaxSize())
        return
    }
    SongCollection(
        title = name,
        songs = list,
        from = StartedFrom.GENRE,
        contextId = name,
        playingSongId = playingSongId,
        onBack = onBack,
        contentPadding = contentPadding,
        emptyTitle = "No songs in this genre",
        emptyReason = "They may have been removed from the server.",
        cover = { Mosaic(coverSongs(list)) },
    )
}

/** A page of songs with the app's page header: Play, Shuffle (held: Smart shuffle) and More. */
@Composable
private fun SongCollection(
    title: String,
    songs: List<Song>,
    from: StartedFrom,
    contextId: String?,
    playingSongId: Long?,
    onBack: () -> Unit,
    contentPadding: PaddingValues,
    emptyTitle: String,
    emptyReason: String,
    cover: @Composable () -> Unit,
    third: (@Composable (PageTint) -> uk.gcartee.encore.app.ui.components.GroupButton)? = null,
    swipe: ((Song) -> SwipeAction)? = null,
) {
    val actions = LocalAppActions.current
    val ids = remember(songs) { songs.map { it.id } }
    val tint = PageTint(MaterialTheme.colorScheme.surface, MaterialTheme.colorScheme.onSurface, MaterialTheme.colorScheme.onSurfaceVariant, themed = true)
    SelectableSongs(songs, label = title)
    val selection = uk.gcartee.encore.app.ui.components.LocalSongSelection.current
    var addAll by remember { mutableStateOf(false) }
    if (addAll) AddToPlaylistSheet(songs) { addAll = false }
    val list = androidx.compose.foundation.lazy.rememberLazyListState()
    LazyColumn(Modifier.fillMaxSize().background(tint.field).statusBarBacking(list, tint.field), state = list, contentPadding = PaddingValues(bottom = contentPadding.calculateBottomPadding() + (Grid.base * 2).dp)) {
        item {
            Header(
                tint,
                title,
                null,
                "${countLine(songs.size)} · ${formatLength(songs.sumOf { it.durationMs })}",
                onBack,
                onPlay = if (ids.isEmpty()) null else ({ actions.play(ids, 0, from, contextId, title) }),
                onShuffle = if (ids.isEmpty()) null else ({ actions.play(ids, ids.indices.random(), from, contextId, title, shuffle = true) }),
                onSmartShuffle = { actions.smartShuffle(ids, from, contextId, title) },
                third = third?.invoke(tint),
                trailing = {
                    if (songs.isNotEmpty()) {
                        var open by remember { mutableStateOf(false) }
                        Box {
                            PageButton(tint, { open = true }) { Icon(Icons.more(), contentDescription = "More") }
                            if (open) {
                                val next = Icons.playNext()
                                val queue = Icons.queue()
                                val add = Icons.playlistAdd()
                                val check = Icons.check()
                                val spark = Icons.spark()
                                ActionSheet(
                                    onDismiss = { open = false },
                                    header = { SheetHeader(title, countLine(songs.size)) { LikedOrMosaic(songs) } },
                                    quick = listOf(
                                        SheetAction("Play next", next) { actions.playNext(songs) },
                                        SheetAction("Add to queue", queue) { actions.addToQueue(songs) },
                                    ),
                                    groups = listOf(
                                        listOfNotNull(
                                            SheetAction("Smart shuffle", spark) { actions.smartShuffle(ids, from, contextId, title) },
                                            SheetAction("Add all to a playlist", add) { addAll = true },
                                            selection?.let { sel -> SheetAction("Select songs", check) { sel.start() } },
                                        ),
                                    ),
                                )
                            }
                        }
                    }
                },
                cover = cover,
            )
        }
        if (songs.isEmpty()) item { EmptyState(emptyTitle, emptyReason) }
        itemsIndexed(songs, key = { _, s -> s.id }) { i, song ->
            val onClick = { actions.play(ids, i, from, contextId, title) }
            if (swipe == null) {
                SongItem(song, playing = song.id == playingSongId, onClick = onClick)
            } else {
                SongItem(song, playing = song.id == playingSongId, onClick = onClick, toStart = swipe(song))
            }
        }
    }
}

private val LIKED_TARGET = DownloadTarget(DownloadKind.LIKED_SONGS, 0, null)
private val SONGS_MAX = 10_000u
private const val BIG_RADIUS_DP = 28
private const val HEART_SHARE = 0.45f
