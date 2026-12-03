package uk.gcartee.encore.app.ui.library

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.ui.Alignment
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import uk.gcartee.encore.core.ArtistSummary
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.ui.components.ActionSheet
import uk.gcartee.encore.app.ui.components.AddToPlaylistSheet
import uk.gcartee.encore.app.ui.components.AlbumTile
import uk.gcartee.encore.app.ui.components.Artwork
import uk.gcartee.encore.app.ui.components.ConnectedButtons
import uk.gcartee.encore.app.ui.components.GroupButton
import uk.gcartee.encore.app.ui.components.Icons
import uk.gcartee.encore.app.ui.components.LocalAppActions
import uk.gcartee.encore.app.ui.components.MenuPlace
import uk.gcartee.encore.app.ui.components.NotInterestedSheet
import uk.gcartee.encore.app.ui.components.SelectableSongs
import uk.gcartee.encore.app.ui.components.SheetAction
import uk.gcartee.encore.app.ui.components.SongItem
import uk.gcartee.encore.app.ui.components.TILE_ART_DP
import uk.gcartee.encore.app.ui.components.shareText
import uk.gcartee.encore.app.ui.components.topBarsPadding
import uk.gcartee.encore.app.ui.components.windowTopPx
import uk.gcartee.encore.app.ui.components.statusBarBacking
import uk.gcartee.encore.app.ui.nav.Route
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.core.AlbumSummary
import uk.gcartee.encore.core.ArtworkOf
import uk.gcartee.encore.core.RadioSeed
import uk.gcartee.encore.core.Song
import uk.gcartee.encore.core.StartedFrom
import uk.gcartee.encore.tokens.EncoreTokens.Grid

/** The albums this artist is on but that aren't their own: where their other songs come from. */
fun appearsOnIds(songAlbums: List<Long?>, ownAlbums: Set<Long>, limit: Int = APPEARS_MAX): List<Long> =
    songAlbums.filterNotNull().distinct().filter { it !in ownAlbums }.take(limit)

/**
 * An artist (PLAN-UX "Artist"): the picture edge to edge, fading into the page, Play and
 * Shuffle, what you play most of theirs, their albums, where they appear, and their songs.
 */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun ArtistScreen(host: CoreHost, artistId: Long, playingSongId: Long?, onBack: () -> Unit, contentPadding: PaddingValues) {
    val actions = LocalAppActions.current
    val type = LocalEncoreType.current
    val detail = remember(artistId) { runCatching { host.core.artist(artistId) }.getOrNull() }
    val songs = remember(artistId) { runCatching { host.core.artistSongs(artistId, 0u, ARTIST_SONGS.toUInt()) }.getOrDefault(emptyList()) }
    if (detail == null) {
        EmptyState("This artist isn't in your library", "They may have been removed from the server.")
        return
    }
    val name = detail.artist.name
    val ids = remember(songs) { songs.map { it.id } }
    SelectableSongs(songs, label = name)
    val appears by produceState(emptyList<AlbumSummary>(), artistId) {
        value = withContext(Dispatchers.IO) {
            appearsOnIds(songs.map { it.albumId }, detail.albums.mapTo(HashSet()) { it.id })
                .mapNotNull { id -> runCatching { host.core.album(id).album }.getOrNull() }
        }
    }
    // Most played here, then in other apps, then newest (CORE-API `artist_top_songs`).
    val top by produceState(emptyList<Song>(), artistId, songs) {
        value = withContext(Dispatchers.IO) { runCatching { host.core.artistTopSongs(artistId, TOP_SONGS.toUInt()) }.getOrDefault(emptyList()) }
    }
    val similar by produceState(emptyList<ArtistSummary>(), artistId) {
        value = withContext(Dispatchers.IO) { runCatching { host.core.similarArtists(artistId, SIMILAR_ARTISTS.toUInt()) }.getOrDefault(emptyList()) }
    }
    var menu by remember { mutableStateOf(false) }
    if (menu) ArtistMenu(host, artistId, name, onPage = true) { menu = false }
    val surface = MaterialTheme.colorScheme.surface
    val content = MaterialTheme.colorScheme.onSurface
    val window = with(LocalDensity.current) { LocalWindowInfo.current.containerSize.height.toDp() }
    val hero = min(window * HERO_SHARE, HERO_MAX_DP.dp)
    // The picture is made to sit under the status bar: the backing comes once it has moved past.
    val past = with(LocalDensity.current) { hero.roundToPx() } - windowTopPx()
    val list = androidx.compose.foundation.lazy.rememberLazyListState()
    LazyColumn(Modifier.fillMaxSize().background(surface).statusBarBacking(list, surface, after = past), state = list, contentPadding = PaddingValues(bottom = contentPadding.calculateBottomPadding() + (Grid.base * 2).dp)) {
        item {
            Box(Modifier.fillMaxWidth().height(hero)) {
                Artwork(ArtworkOf.ARTIST, artistId, HERO_MAX_DP.dp, Modifier.fillMaxSize(), cornerRadius = 0.dp, fill = true)
                Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0f to Color.Transparent, FADE_FROM to Color.Transparent, 1f to surface)))
                Row(Modifier.fillMaxWidth().topBarsPadding().padding((Grid.base * 2).dp)) {
                    HeroButton(onBack) { Icon(Icons.back(), contentDescription = "Back") }
                    Spacer(Modifier.weight(1f))
                    HeroButton({ menu = true }) { Icon(Icons.more(), contentDescription = "More") }
                }
            }
        }
        item {
            Column(Modifier.padding(horizontal = (Grid.base * 2).dp)) {
                Text(name, style = type.collectionTitle, color = content, modifier = Modifier.semantics { heading() })
                val n = detail.albums.size
                Text(if (n == 1) "1 album" else "$n albums", style = type.body, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Spacer(Modifier.height((Grid.base * 2).dp))
                ShuffleChoices(onShuffle = { shuffleArtist(actions, ids, artistId, name) }, onSmart = { actions.smartShuffle(ids, StartedFrom.ARTIST, artistId.toString(), name) }) { hold ->
                    ConnectedButtons(
                        listOf(
                            GroupButton("Play", MaterialTheme.colorScheme.primary, MaterialTheme.colorScheme.onPrimary, icon = Icons.play(), enabled = ids.isNotEmpty()) { actions.play(ids, 0, StartedFrom.ARTIST, artistId.toString(), name) },
                            GroupButton("Shuffle", MaterialTheme.colorScheme.secondaryContainer, MaterialTheme.colorScheme.onSecondaryContainer, icon = Icons.shuffle(), enabled = ids.isNotEmpty(), onHold = hold) { shuffleArtist(actions, ids, artistId, name) },
                        ),
                        height = BUTTON_DP.dp,
                    )
                }
            }
        }
        if (top.isNotEmpty()) {
            item { SectionTitle("Top songs", content) }
            items(top, key = { "top-${it.id}" }) { song ->
                SongItem(
                    song,
                    playing = song.id == playingSongId,
                    onClick = { actions.play(top.map { it.id }, top.indexOf(song), StartedFrom.ARTIST, artistId.toString(), name) },
                    subtitle = song.albumTitle,
                    place = MenuPlace(onArtist = true),
                )
            }
        }
        if (detail.albums.isNotEmpty()) {
            item { SectionTitle("Albums", content) }
            item { AlbumShelf(host, detail.albums) }
        }
        if (appears.isNotEmpty()) {
            item { SectionTitle("Appears on", content) }
            item { AlbumShelf(host, appears) }
        }
        if (songs.isNotEmpty()) {
            item { SectionTitle("Songs", content) }
            itemsIndexed(songs, key = { _, s -> s.id }) { i, song ->
                SongItem(
                    song,
                    playing = song.id == playingSongId,
                    onClick = { actions.play(ids, i, StartedFrom.ARTIST, artistId.toString(), name) },
                    subtitle = song.albumTitle,
                    place = MenuPlace(onArtist = true),
                )
            }
        }
        if (similar.isNotEmpty()) {
            item { SectionTitle("Similar artists", content) }
            item { ArtistShelf(similar) }
        }
    }
}

/** A row of round portraits, each opening its artist. */
@Composable
private fun ArtistShelf(artists: List<ArtistSummary>) {
    val actions = LocalAppActions.current
    val type = LocalEncoreType.current
    LazyRow(contentPadding = PaddingValues(horizontal = (Grid.base * 2).dp), horizontalArrangement = Arrangement.spacedBy((Grid.base * 2).dp)) {
        items(artists, key = { it.id }) { a ->
            Column(
                Modifier.width(SIMILAR_ART_DP.dp).clip(RoundedCornerShape(16.dp)).clickable { actions.open(Route.Artist(a.id)) },
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Artwork(ArtworkOf.ARTIST, a.id, SIMILAR_ART_DP.dp, Modifier.size(SIMILAR_ART_DP.dp).clip(CircleShape), cornerRadius = (SIMILAR_ART_DP / 2).dp)
                Text(a.name, style = type.caption, color = MaterialTheme.colorScheme.onSurface, maxLines = 2, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center, modifier = Modifier.padding(top = Grid.base.dp))
            }
        }
    }
}

private fun shuffleArtist(actions: uk.gcartee.encore.app.ui.components.AppActions, ids: List<Long>, artistId: Long, name: String) {
    if (ids.isNotEmpty()) actions.play(ids, ids.indices.random(), StartedFrom.ARTIST, artistId.toString(), name, shuffle = true)
}

/** Back and More over the picture: solid tonal, so they read on any photograph. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun HeroButton(onClick: () -> Unit, content: @Composable () -> Unit) {
    FilledTonalIconButton(
        onClick = onClick,
        shapes = IconButtonDefaults.shapes(RoundedCornerShape(12.dp), RoundedCornerShape(50)),
        modifier = Modifier.size(48.dp),
    ) { content() }
}

/** A row of albums; a long press opens the album's menu. */
@Composable
private fun AlbumShelf(host: CoreHost, albums: List<AlbumSummary>) {
    val actions = LocalAppActions.current
    LazyRow(contentPadding = PaddingValues(horizontal = (Grid.base * 2).dp), horizontalArrangement = Arrangement.spacedBy((Grid.base * 2).dp)) {
        items(albums, key = { it.id }) { a ->
            var menu by remember { mutableStateOf(false) }
            AlbumTile(a, onClick = { actions.open(Route.Album(a.id)) }, onLongClick = { menu = true }, modifier = Modifier.width((TILE_ART_DP * 3 / 4).dp))
            if (menu) AlbumSheet(host, a) { menu = false }
        }
    }
}

/**
 * An artist's menu: from the Artists grid (held) and the artist page's More. Not interested
 * here is about the whole artist (board 38, note 2).
 */
@Composable
fun ArtistMenu(host: CoreHost, artistId: Long, name: String, onPage: Boolean = false, onDismiss: () -> Unit) {
    val actions = LocalAppActions.current
    val context = LocalContext.current
    val songs by produceState<List<Song>?>(null, artistId) {
        value = withContext(Dispatchers.IO) { runCatching { host.core.artistSongs(artistId, 0u, ARTIST_SONGS.toUInt()) }.getOrDefault(emptyList()) }
    }
    var sheet by remember { mutableStateOf(true) }
    var addAll by remember { mutableStateOf<List<Song>?>(null) }
    var hiding by remember { mutableStateOf(false) }
    val selection = uk.gcartee.encore.app.ui.components.LocalSongSelection.current
    val tv = uk.gcartee.encore.app.ui.tv.isTv(context)
    val list = songs ?: return
    if (sheet) {
        val ids = list.map { it.id }
        val play = Icons.play()
        val shuffle = Icons.shuffle()
        val next = Icons.playNext()
        val queue = Icons.queue()
        val add = Icons.playlistAdd()
        val radio = Icons.radio()
        val spark = Icons.spark()
        val check = Icons.check()
        val share = Icons.share()
        val block = Icons.block()
        ActionSheet(
            onDismiss = { sheet = false },
            header = {
                SheetHeader(name, if (list.size == 1) "1 song" else "${list.size} songs") {
                    Artwork(ArtworkOf.ARTIST, artistId, 56.dp, Modifier.size(56.dp).clip(CircleShape), cornerRadius = 28.dp)
                }
            },
            quick = listOf(
                SheetAction("Play", play) { actions.play(ids, 0, StartedFrom.ARTIST, artistId.toString(), name) },
                SheetAction("Shuffle", shuffle) { shuffleArtist(actions, ids, artistId, name) },
                SheetAction("Play next", next) { actions.playNext(list) },
            ),
            groups = listOf(
                listOfNotNull(
                    SheetAction("Add to queue", queue) { actions.addToQueue(list) },
                    SheetAction("Start radio", radio) { actions.startRadio(RadioSeed.ARTIST, artistId, name) },
                    SheetAction("Smart shuffle", spark) { actions.smartShuffle(ids, StartedFrom.ARTIST, artistId.toString(), name) },
                    SheetAction("Add all to a playlist", add) { addAll = list },
                    selection?.takeIf { onPage }?.let { sel -> SheetAction("Select songs", check) { sel.start() } },
                    if (tv) null else SheetAction("Share", share) { shareText(context, name) },
                ),
                listOf(SheetAction("Not interested", block, destructive = true) { hiding = true }),
            ),
        )
    }
    LaunchedEffect(sheet, addAll, hiding) { if (!sheet && addAll == null && !hiding) onDismiss() }
    addAll?.let { AddToPlaylistSheet(it) { addAll = null } }
    if (hiding) NotInterestedSheet(null, name) { hiding = false }
}

private const val ARTIST_SONGS = 200
private const val APPEARS_MAX = 24
private const val TOP_SONGS = 5
private const val SIMILAR_ARTISTS = 12
private const val SIMILAR_ART_DP = 104
private const val BUTTON_DP = 56
private const val HERO_SHARE = 0.45f
private const val HERO_MAX_DP = 420
private const val FADE_FROM = 0.55f
