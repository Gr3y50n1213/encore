package uk.gcartee.encore.app.ui.library

import android.content.Context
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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.size
import uk.gcartee.encore.app.ui.components.topBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.ButtonGroupDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.ToggleButton
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.foundation.combinedClickable
import uk.gcartee.encore.app.ui.input.onRightClick
import uk.gcartee.encore.app.ui.input.shiftWheelScrolls
import kotlinx.coroutines.launch
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.ui.semantics.heading
import uk.gcartee.encore.app.ui.components.LIST_ART_RADIUS_DP
import uk.gcartee.encore.app.ui.components.LIST_ART_DP
import kotlin.math.roundToInt
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.material3.rememberTopAppBarState
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.text.NumberFormat
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.SyncUi
import uk.gcartee.encore.app.playback.PlaybackHub
import uk.gcartee.encore.app.ui.components.AlbumTile
import uk.gcartee.encore.app.ui.components.Haptic
import uk.gcartee.encore.app.ui.components.Icons
import uk.gcartee.encore.app.ui.components.ListRow
import uk.gcartee.encore.app.ui.components.SongRow
import uk.gcartee.encore.app.ui.components.rememberHaptics
import uk.gcartee.encore.app.ui.nav.Route
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.core.AlbumSort
import uk.gcartee.encore.core.SongSort
import uk.gcartee.encore.core.StartedFrom
import uk.gcartee.encore.tokens.EncoreTokens.Grid

enum class Shelf(val label: String) { Albums("Albums"), Playlists("Playlists"), Artists("Artists"), Songs("Songs"), Genres("Genres"), Downloaded("Downloaded") }

/** Board 06's sort menu, limited to the orders the core offers today. */
private enum class SortChoice(val label: String, val album: AlbumSort?, val song: SongSort?) {
    RecentlyAdded("Recently added", AlbumSort.RECENTLY_ADDED, SongSort.RECENTLY_ADDED),
    Title("Title", AlbumSort.TITLE, SongSort.TITLE),
    Artist("Artist", AlbumSort.ARTIST, SongSort.ARTIST),
    Year("Year", AlbumSort.YEAR, null),
    Album("Album", null, SongSort.ALBUM),
    // From this profile's own plays (CORE-API `AlbumSort`, `SongSort`).
    MostPlayed("Most played", AlbumSort.MOST_PLAYED, SongSort.MOST_PLAYED),
    FewestSkips("Fewest skips", AlbumSort.FEWEST_SKIPS, SongSort.FEWEST_SKIPS),
}

/** Board 06: the last chip, sort and grid-or-list per chip, remembered per profile. */
private class LibraryPrefs(context: Context, profile: String) {
    private val prefs = context.getSharedPreferences("library-$profile", Context.MODE_PRIVATE)
    var shelf: Shelf
        get() = runCatching { Shelf.valueOf(prefs.getString("shelf", null)!!) }.getOrDefault(Shelf.Albums)
        set(v) = prefs.edit().putString("shelf", v.name).apply()
    fun sort(s: Shelf): SortChoice = runCatching { SortChoice.valueOf(prefs.getString("sort-${s.name}", null)!!) }.getOrDefault(SortChoice.RecentlyAdded)
    fun setSort(s: Shelf, v: SortChoice) = prefs.edit().putString("sort-${s.name}", v.name).apply()
    fun grid(s: Shelf): Boolean = prefs.getBoolean("grid-${s.name}", s == Shelf.Albums)
    fun setGrid(s: Shelf, v: Boolean) = prefs.edit().putBoolean("grid-${s.name}", v).apply()
}

/** Library opens on [shelf] the next time it shows (Search's Browse tiles). */
fun showLibraryShelf(context: Context, host: CoreHost, shelf: Shelf) {
    LibraryPrefs(context, host.core.currentProfile().orEmpty()).shelf = shelf
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun LibraryScreen(host: CoreHost, onOpen: (Route) -> Unit, playingSongId: Long?, contentPadding: PaddingValues) {
    val type = LocalEncoreType.current
    val haptics = rememberHaptics()
    val context = LocalContext.current
    val profile = remember { host.core.currentProfile().orEmpty() }
    val prefs = remember(profile) { LibraryPrefs(context, profile) }
    var shelf by remember { mutableStateOf(prefs.shelf) }
    var sort by remember(shelf) { mutableStateOf(prefs.sort(shelf)) }
    var grid by remember(shelf) { mutableStateOf(prefs.grid(shelf)) }
    var sortOpen by remember { mutableStateOf(false) }
    val sync by host.sync.state.collectAsState()

    // The header (title, the shelf group, sort and grid or list) slides away as the list
    // scrolls down and returns as soon as it scrolls up, so browsing is just the albums.
    val headerState = rememberTopAppBarState()
    val collapse = TopAppBarDefaults.enterAlwaysScrollBehavior(headerState)
    var headerHeight by remember { mutableIntStateOf(0) }
    LaunchedEffect(headerHeight) { headerState.heightOffsetLimit = -headerHeight.toFloat() }
    val sortable = shelf == Shelf.Albums || shelf == Shelf.Songs
    Column(Modifier.fillMaxSize().topBarsPadding().nestedScroll(collapse.nestedScrollConnection)) {
        Layout(
            content = {
                Column(Modifier.onSizeChanged { headerHeight = it.height }) {
                    Row(
                        Modifier.fillMaxWidth().padding(start = (Grid.base * 2).dp, end = (Grid.base * 2).dp, top = (Grid.base * 2).dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text("Library", style = type.pageTitle, color = MaterialTheme.colorScheme.onSurface, modifier = Modifier.weight(1f))
                        // Board 14: the avatar on Library too; its sheet holds Settings (board 17).
                        uk.gcartee.encore.app.ui.home.ProfileButton(host, uk.gcartee.encore.app.ui.components.LocalAppActions.current.openProfiles)
                    }
                    // Item 1: Albums, Playlists, Artists, Songs as one connected group, the
                    // chosen one round and filled (boards 06, 24), like every group in the app.
                    ChoiceGroup(
                        options = Shelf.entries.map { it to it.label },
                        selected = shelf,
                        onSelect = { s ->
                            shelf = s
                            prefs.shelf = s
                        },
                        modifier = Modifier.padding(vertical = Grid.base.dp),
                        edge = (Grid.base * 2).dp,
                    )
                    Row(
                        Modifier.fillMaxWidth().padding(start = Grid.base.dp, end = (Grid.base * 2).dp, bottom = Grid.base.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        // Item 2: the order is its own menu, named by what it is.
                        Box(Modifier.weight(1f)) {
                            if (sortable) {
                                androidx.compose.material3.TextButton(onClick = { sortOpen = true }) {
                                    Text(sort.label, style = type.groupLabel, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                    Spacer(Modifier.size(4.dp))
                                    Icon(Icons.expandMore(), contentDescription = "Sort", tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(18.dp))
                                }
                                DropdownMenu(expanded = sortOpen, onDismissRequest = { sortOpen = false }, shape = androidx.compose.foundation.shape.RoundedCornerShape(MENU_RADIUS_DP.dp), containerColor = MaterialTheme.colorScheme.surfaceContainerHigh) {
                                    SortChoice.entries.filter { if (shelf == Shelf.Songs) it.song != null else it.album != null }.forEach { choice ->
                                        DropdownMenuItem(
                                            text = { Text(choice.label, style = if (choice == sort) type.buttonLabelSelected else type.buttonLabel) },
                                            trailingIcon = if (choice == sort) ({ Icon(Icons.check(), contentDescription = null) }) else null,
                                            onClick = {
                                                sortOpen = false
                                                sort = choice
                                                prefs.setSort(shelf, choice)
                                            },
                                        )
                                    }
                                }
                            } else {
                                Text(shelf.label, style = type.groupLabel, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(start = Grid.base.dp))
                            }
                        }
                        if (shelf == Shelf.Albums) {
                            // Item 3: grid or list, a compact connected pair of icons.
                            Row(horizontalArrangement = Arrangement.spacedBy(ButtonGroupDefaults.ConnectedSpaceBetween)) {
                                ToggleButton(
                                    checked = grid,
                                    onCheckedChange = {
                                        if (!grid) haptics.perform(Haptic.ToggleOn)
                                        grid = true
                                        prefs.setGrid(shelf, true)
                                    },
                                    shapes = ButtonGroupDefaults.connectedLeadingButtonShapes(),
                                    colors = tonalToggle(),
                                    modifier = Modifier.height(VIEW_TOGGLE_DP.dp).width(VIEW_TOGGLE_W_DP.dp),
                                ) { Icon(Icons.grid(), contentDescription = "Grid", modifier = Modifier.size(20.dp)) }
                                ToggleButton(
                                    checked = !grid,
                                    onCheckedChange = {
                                        if (grid) haptics.perform(Haptic.ToggleOn)
                                        grid = false
                                        prefs.setGrid(shelf, false)
                                    },
                                    shapes = ButtonGroupDefaults.connectedTrailingButtonShapes(),
                                    colors = tonalToggle(),
                                    modifier = Modifier.height(VIEW_TOGGLE_DP.dp).width(VIEW_TOGGLE_W_DP.dp),
                                ) { Icon(Icons.list(), contentDescription = "List", modifier = Modifier.size(20.dp)) }
                            }
                        }
                    }
                }
            },
            modifier = Modifier.clipToBounds(),
        ) { measurables, constraints ->
            val header = measurables.first().measure(constraints.copy(minHeight = 0, maxHeight = Constraints.Infinity))
            val offset = headerState.heightOffset.roundToInt()
            layout(header.width, (header.height + offset).coerceAtLeast(0)) { header.place(0, offset) }
        }
        SyncRow(sync)
        PullToRefreshBox(isRefreshing = sync.running, onRefresh = { host.sync.syncNow() }, modifier = Modifier.weight(1f)) {
            when (shelf) {
                Shelf.Albums -> AlbumsList(host, sort.album ?: AlbumSort.RECENTLY_ADDED, grid, sync.generation, onOpen, contentPadding)
                Shelf.Songs -> SongsList(host, sort.song ?: SongSort.RECENTLY_ADDED, sync.generation, playingSongId, contentPadding)
                Shelf.Artists -> ArtistsList(host, sync.generation, onOpen, contentPadding)
                Shelf.Playlists -> PlaylistsList(host, sync.generation, onOpen, contentPadding)
                Shelf.Genres -> GenresList(host, sync.generation, onOpen, contentPadding)
                Shelf.Downloaded -> DownloadedList(host, onOpen, playingSongId, contentPadding) {
                    shelf = Shelf.Albums
                    prefs.shelf = Shelf.Albums
                }
            }
        }
    }
}

/** Board 06 states: "Syncing: top row with count and a thin progress line, content stays usable." */
@Composable
fun SyncRow(sync: SyncUi) {
    val type = LocalEncoreType.current
    if (!sync.running && sync.problem == null && sync.partial == null) return
    val nf = remember { NumberFormat.getIntegerInstance() }
    Column(Modifier.fillMaxWidth().padding(horizontal = (Grid.base * 2).dp, vertical = 4.dp)) {
        if (sync.running) {
            Text(
                if (sync.total > 0) "Indexing ${nf.format(sync.done)} of ${nf.format(sync.total)}" else "Syncing your library",
                style = type.caption,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Spacer(Modifier.size(4.dp))
            if (sync.total > 0) {
                LinearProgressIndicator(progress = { (sync.done.toFloat() / sync.total).coerceIn(0f, 1f) }, modifier = Modifier.fillMaxWidth())
            } else {
                LinearProgressIndicator(Modifier.fillMaxWidth())
            }
        } else {
            Text(sync.problem ?: sync.partial.orEmpty(), style = type.caption, color = MaterialTheme.colorScheme.error)
        }
    }
}

@Composable
private fun AlbumsList(host: CoreHost, sort: AlbumSort, grid: Boolean, generation: Int, onOpen: (Route) -> Unit, padding: PaddingValues) {
    val pager = rememberPager(sort, generation) { o, l -> host.core.albums(sort, o.toUInt(), l.toUInt()) }
    if (pager.items.isEmpty()) {
        EmptyState("Nothing here yet", "Albums appear once your library has synced.")
        return
    }
    if (grid) {
        val state = rememberLazyGridState()
        LoadMore(state, pager)
        val tv = uk.gcartee.encore.app.ui.tv.LocalTv.current
        LazyVerticalGrid(
            // Smaller on a TV, so a row's names show above the mini player.
            columns = if (tv) TvTiles else AtLeastTwo,
            state = state,
            contentPadding = PaddingValues(start = (Grid.base * 2).dp, end = (Grid.base * 2).dp, top = Grid.base.dp, bottom = padding.calculateBottomPadding() + (Grid.base * 2).dp),
            horizontalArrangement = Arrangement.spacedBy((Grid.base * 1.5f).dp),
            verticalArrangement = Arrangement.spacedBy((Grid.base * 1.5f).dp),
        ) {
            itemsIndexed(pager.items, key = { _, a -> a.id }) { _, album ->
                // Board 06, item 4: a long press opens the album's sheet.
                var menu by remember { mutableStateOf(false) }
                AlbumTile(album, onClick = { onOpen(Route.Album(album.id)) }, onLongClick = { menu = true }, card = !tv)
                if (menu) AlbumSheet(host, album) { menu = false }
            }
        }
    } else {
        val state = rememberLazyListState()
        LoadMore(state, pager)
        val scope = rememberCoroutineScope()
        Box(Modifier.fillMaxSize()) {
            LazyColumn(state = state, contentPadding = PaddingValues(bottom = padding.calculateBottomPadding())) {
                items(pager.items, key = { it.id }) { album ->
                    var menu by remember { mutableStateOf(false) }
                    if (menu) AlbumSheet(host, album) { menu = false }
                    ListRow(album.title, album.artist, onClick = { onOpen(Route.Album(album.id)) }, onLongClick = { menu = true }, drag = uk.gcartee.encore.app.ui.drag.DragPayload.Album(album.id, album.title, album.artist)) {
                        uk.gcartee.encore.app.ui.components.Artwork(uk.gcartee.encore.core.ArtworkOf.ALBUM, album.id, LIST_ART_DP.dp, Modifier.size(LIST_ART_DP.dp), cornerRadius = LIST_ART_RADIUS_DP.dp)
                    }
                }
            }
            FastScroller(state, pager.items.size, padding.calculateBottomPadding(), label = { i ->
                pager.items.getOrNull(i)?.let { a ->
                    when (sort) {
                        AlbumSort.TITLE -> fastScrollLetter(a.title)
                        AlbumSort.ARTIST -> fastScrollLetter(a.artist)
                        AlbumSort.YEAR -> a.year?.toString()
                        else -> null
                    }
                }
            }) { scope.launch { pager.loadAll() } }
        }
    }
}

@Composable
private fun SongsList(host: CoreHost, sort: SongSort, generation: Int, playingSongId: Long?, padding: PaddingValues) {
    val actions = uk.gcartee.encore.app.ui.components.LocalAppActions.current
    val pager = rememberPager(sort, generation) { o, l -> host.core.songs(sort, o.toUInt(), l.toUInt()) }
    if (pager.items.isEmpty()) {
        EmptyState("Nothing here yet", "Songs appear once your library has synced.")
        return
    }
    val state = rememberLazyListState()
    LoadMore(state, pager)
    // Mock-up 46: Select all picks the songs loaded so far.
    uk.gcartee.encore.app.ui.components.SelectableSongs(pager.items, label = "Songs")
    val scope = rememberCoroutineScope()
    Box(Modifier.fillMaxSize()) {
        LazyColumn(state = state, contentPadding = PaddingValues(bottom = padding.calculateBottomPadding())) {
            itemsIndexed(pager.items, key = { _, s -> s.id }) { i, song ->
                uk.gcartee.encore.app.ui.components.SongItem(song, playing = song.id == playingSongId, onClick = {
                    // The loaded pages play from this song (StartedFrom Songs).
                    actions.play(pager.items.map { it.id }, i, StartedFrom.SONGS, null, "Songs")
                })
            }
        }
        FastScroller(state, pager.items.size, padding.calculateBottomPadding(), label = { i ->
            pager.items.getOrNull(i)?.let { s ->
                when (sort) {
                    SongSort.TITLE -> fastScrollLetter(s.title)
                    SongSort.ARTIST -> fastScrollLetter(s.artist)
                    SongSort.ALBUM -> fastScrollLetter(s.albumTitle.orEmpty())
                    else -> null
                }
            }
        }) { scope.launch { pager.loadAll() } }
    }
}

@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
private fun ArtistsList(host: CoreHost, generation: Int, onOpen: (Route) -> Unit, padding: PaddingValues) {
    val type = LocalEncoreType.current
    val pager = rememberPager(generation) { o, l -> host.core.artists(o.toUInt(), l.toUInt()) }
    if (pager.items.isEmpty()) {
        EmptyState("Nothing here yet", "Artists appear once your library has synced.")
        return
    }
    // Artists as round portraits in a grid, the name under each.
    val state = rememberLazyGridState()
    LoadMore(state, pager)
    LazyVerticalGrid(
        columns = GridCells.Adaptive(ARTIST_MIN_DP.dp),
        state = state,
        contentPadding = PaddingValues(start = (Grid.base * 2).dp, end = (Grid.base * 2).dp, top = Grid.base.dp, bottom = padding.calculateBottomPadding() + (Grid.base * 2).dp),
        horizontalArrangement = Arrangement.spacedBy((Grid.base * 1.5f).dp),
        verticalArrangement = Arrangement.spacedBy((Grid.base * 2.5f).dp),
    ) {
        items(pager.items, key = { it.id }) { artist ->
            val n = artist.albumCount.toInt()
            var menu by remember { mutableStateOf(false) }
            if (menu) ArtistMenu(host, artist.id, artist.name) { menu = false }
            val haptics = rememberHaptics()
            Column(
                Modifier
                    .clip(androidx.compose.foundation.shape.RoundedCornerShape(ARTIST_PRESS_RADIUS_DP.dp))
                    .onRightClick { menu = true }
                    .combinedClickable(
                        onLongClickLabel = "More options",
                        onLongClick = { haptics.perform(Haptic.LongPress); menu = true },
                    ) { onOpen(Route.Artist(artist.id)) }
                    .padding(6.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                uk.gcartee.encore.app.ui.components.Artwork(uk.gcartee.encore.core.ArtworkOf.ARTIST, artist.id, ARTIST_ART_DP.dp, Modifier.fillMaxWidth().clip(androidx.compose.foundation.shape.CircleShape), cornerRadius = (ARTIST_ART_DP / 2).dp)
                Spacer(Modifier.size(Grid.base.dp))
                Text(artist.name, style = type.tileTitle.copy(fontSize = 14.sp, lineHeight = 18.sp), maxLines = 2, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
                Text(if (n == 1) "1 album" else "$n albums", style = type.caption.copy(fontSize = 12.sp), color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
            }
        }
    }
}

@Composable
private fun PlaylistsList(host: CoreHost, generation: Int, onOpen: (Route) -> Unit, padding: PaddingValues) {
    val pager = rememberPager(generation) { o, l -> host.core.playlists(o.toUInt(), l.toUInt()) }
    val state = rememberLazyListState()
    LoadMore(state, pager)
    LazyColumn(state = state, contentPadding = PaddingValues(bottom = padding.calculateBottomPadding())) {
        item(key = "liked") { LikedSongsRow(onOpen) }
        if (pager.items.isEmpty()) item(key = "none") { Text("Playlists from your server appear here.", style = LocalEncoreType.current.body, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding((Grid.base * 3).dp)) }
        items(pager.items, key = { it.id }) { p ->
            val n = p.songCount.toInt()
            // Mock-up 47, board 3: press and hold for the playlist's menu.
            var menu by remember { mutableStateOf(false) }
            if (menu) PlaylistMenu(host, p) { menu = false }
            ListRow(p.name, if (n == 1) "1 song" else "$n songs", onClick = { onOpen(Route.Playlist(p.id)) }, onLongClick = { menu = true }, drag = uk.gcartee.encore.app.ui.drag.DragPayload.Playlist(p.id, p.name)) {
                PlaylistCover(p.id, Modifier.size(LIST_ART_DP.dp).clip(androidx.compose.foundation.shape.RoundedCornerShape(LIST_ART_RADIUS_DP.dp)))
            }
        }
    }
}

/** Board 20: "Nothing here yet" with the reason. */
@Composable
fun EmptyState(title: String, reason: String) {
    val type = LocalEncoreType.current
    Column(
        Modifier.fillMaxSize().padding((Grid.base * 4).dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        // Board 20, item 2: one sentence on a tonal card, no cartoons.
        androidx.compose.material3.Surface(
            color = MaterialTheme.colorScheme.surfaceContainer,
            shape = androidx.compose.foundation.shape.RoundedCornerShape(EMPTY_RADIUS_DP.dp),
            modifier = Modifier.fillMaxWidth(),
        ) {
            Column(Modifier.padding((Grid.base * 2).dp)) {
                Text(title, style = type.sectionHeader.copy(fontSize = CHIP_TEXT_SP.sp), color = MaterialTheme.colorScheme.onSurface)
                Spacer(Modifier.size(4.dp))
                Text(reason, style = type.body, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

private const val EMPTY_RADIUS_DP = 24

private const val TILE_MIN_DP = 150

/** As many album tiles as fit at their least width, and never one alone in a narrow list pane. */
private val AtLeastTwo = atLeastTwo(TILE_MIN_DP)
private val TvTiles = atLeastTwo(TV_TILE_MIN_DP)
private const val TV_TILE_MIN_DP = 108

private fun atLeastTwo(minDp: Int) = object : GridCells {
    override fun androidx.compose.ui.unit.Density.calculateCrossAxisCellSizes(availableSize: Int, spacing: Int): List<Int> {
        val count = maxOf(2, (availableSize + spacing) / (minDp.dp.roundToPx() + spacing))
        val room = availableSize - spacing * (count - 1)
        return List(count) { room / count + if (it < room % count) 1 else 0 }
    }
}
private const val GROUP_TEXT_SP = 14
private const val ARTIST_MIN_DP = 104
private const val ARTIST_ART_DP = 112
private const val ARTIST_PRESS_RADIUS_DP = 20
private const val GROUP_SIDE_DP = 8
private const val GROUP_WEIGHT_BASE = 3f
/** A label's width per character at its size, in em (Inter, medium and semibold). */
private const val CHAR_EM = 0.6f
private const val GROUP_SLACK_DP = 6
private const val VIEW_TOGGLE_DP = 40
private const val VIEW_TOGGLE_W_DP = 52

/** Board 06, item 3: the selected one filled with the tonal colour, the other lighter. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
internal fun tonalToggle() = androidx.compose.material3.ToggleButtonDefaults.colors(
    containerColor = MaterialTheme.colorScheme.surfaceContainerHigh,
    contentColor = MaterialTheme.colorScheme.onSurfaceVariant,
    checkedContainerColor = MaterialTheme.colorScheme.inversePrimary,
    checkedContentColor = MaterialTheme.colorScheme.onPrimaryContainer,
)
/** Board 06: chip labels at 16 sp. */
internal const val CHIP_TEXT_SP = 16
internal const val CHIP_RADIUS_DP = 12

/** A chip's label, with the check the selected chip adds (board 35). */
@Composable
internal fun ChipLabel(label: String, on: Boolean) {
    val type = LocalEncoreType.current
    Row(Modifier.padding(start = if (on) 12.dp else 20.dp, end = 20.dp).fillMaxHeight(), verticalAlignment = Alignment.CenterVertically) {
        androidx.compose.animation.AnimatedVisibility(on) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.check(), contentDescription = null, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(6.dp))
            }
        }
        Text(label, style = type.sectionHeader.copy(fontSize = CHIP_TEXT_SP.sp, fontWeight = if (on) androidx.compose.ui.text.font.FontWeight.Medium else androidx.compose.ui.text.font.FontWeight.Normal))
    }
}

/**
 * A one-of choice drawn as a connected button group (boards 06 and 24): outer corners
 * round, facing corners 10 dp, the chosen one fully round and filled. Library's shelves
 * and Search's scopes both use it, like the app's other groups. [edge] is the page's
 * side margin: when the group scrolls it sits inside the scrolling row, so the buttons
 * slide out under the screen's edge rather than being cut at the margin, and the
 * chosen one is scrolled into view.
 */
@OptIn(ExperimentalMaterial3ExpressiveApi::class, androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
internal fun <T> ChoiceGroup(
    options: List<Pair<T, String>>,
    selected: T,
    onSelect: (T) -> Unit,
    modifier: Modifier = Modifier,
    edge: androidx.compose.ui.unit.Dp = 0.dp,
    enabled: (T) -> Boolean = { true },
) {
    val type = LocalEncoreType.current
    val haptics = rememberHaptics()
    val fontScale = androidx.compose.ui.platform.LocalDensity.current.fontScale
    androidx.compose.foundation.layout.BoxWithConstraints(modifier.fillMaxWidth()) {
    // The words never cut: when they don't fit the width (five chips, a large text
    // size), the group scrolls sideways at their natural widths instead of squeezing.
    val needed = options.sumOf { it.second.length } * GROUP_TEXT_SP * CHAR_EM * fontScale +
        options.size * (2 * GROUP_SIDE_DP + GROUP_SLACK_DP)
    val scrolls = needed > (maxWidth - edge * 2).value
    val sideways = androidx.compose.foundation.rememberScrollState()
    Row(
        Modifier
            .fillMaxWidth()
            .let { if (scrolls) it.shiftWheelScrolls(sideways).horizontalScroll(sideways) else it }
            .padding(horizontal = edge),
        horizontalArrangement = Arrangement.spacedBy(ButtonGroupDefaults.ConnectedSpaceBetween),
    ) {
        options.forEachIndexed { i, (value, label) ->
            val on = value == selected
            val inView = remember { androidx.compose.foundation.relocation.BringIntoViewRequester() }
            if (scrolls) LaunchedEffect(on) { if (on) inView.bringIntoView() }
            ToggleButton(
                checked = on,
                onCheckedChange = {
                    if (!on) {
                        haptics.perform(Haptic.Tick)
                        onSelect(value)
                    }
                },
                enabled = enabled(value),
                shapes = when (i) {
                    0 -> ButtonGroupDefaults.connectedLeadingButtonShapes()
                    options.lastIndex -> ButtonGroupDefaults.connectedTrailingButtonShapes()
                    else -> ButtonGroupDefaults.connectedMiddleButtonShapes()
                },
                colors = tonalToggle(),
                // Labels never cut: each button is as wide as its word wants, with slim sides,
                // so large text sizes still fit four in a row.
                contentPadding = PaddingValues(horizontal = if (scrolls) (GROUP_SIDE_DP * 2).dp else GROUP_SIDE_DP.dp),
                modifier = Modifier.let { if (scrolls) it.bringIntoViewRequester(inView) else it.weight(label.length + GROUP_WEIGHT_BASE) }.semantics {
                    role = Role.Tab
                    this.selected = on
                },
            ) {
                Text(label, style = type.sectionHeader.copy(fontSize = GROUP_TEXT_SP.sp, fontWeight = if (on) androidx.compose.ui.text.font.FontWeight.SemiBold else androidx.compose.ui.text.font.FontWeight.Medium), maxLines = 1, softWrap = false)
            }
        }
    }
    }
}

/** Board 06, item 4: an album's actions, in the app's one action sheet. */
@Composable
internal fun AlbumSheet(host: CoreHost, album: uk.gcartee.encore.core.AlbumSummary, onDismiss: () -> Unit) {
    val actions = uk.gcartee.encore.app.ui.components.LocalAppActions.current
    val context = LocalContext.current
    val type = LocalEncoreType.current
    val songs = { runCatching { host.core.album(album.id).songs }.getOrDefault(emptyList()) }
    // The sheet closes before its action runs; what an action opens keeps this alive.
    var sheet by remember { mutableStateOf(true) }
    var addAll by remember { mutableStateOf<List<uk.gcartee.encore.core.Song>?>(null) }
    var removing by remember { mutableStateOf<List<uk.gcartee.encore.core.Song>?>(null) }
    LaunchedEffect(sheet, addAll, removing) { if (!sheet && addAll == null && removing == null) onDismiss() }
    removing?.let { list ->
        uk.gcartee.encore.app.ui.components.RemoveFromLibrarySheet(album.title, onRemove = { actions.removeFromLibrary(list, album.title) }) { removing = null }
    }
    addAll?.let { uk.gcartee.encore.app.ui.components.AddToPlaylistSheet(it) { addAll = null } }
    if (!sheet) return
    val playIcon = Icons.play()
    val next = Icons.playNext()
    val queue = Icons.queue()
    val artist = Icons.artist()
    val download = Icons.download()
    val add = Icons.playlistAdd()
    val shuffle = Icons.shuffle()
    val spark = Icons.spark()
    val radio = Icons.radio()
    val share = Icons.share()
    val removeIcon = Icons.delete()
    val tv = uk.gcartee.encore.app.ui.tv.isTv(context)
    val downloads = uk.gcartee.encore.app.ui.components.LocalDownloads.current
    val kept = downloads.album(album.id)
    fun ids() = songs().map { it.id }
    uk.gcartee.encore.app.ui.components.ActionSheet(
        onDismiss = { sheet = false },
        header = {
            Row(verticalAlignment = Alignment.CenterVertically) {
                uk.gcartee.encore.app.ui.components.Artwork(uk.gcartee.encore.core.ArtworkOf.ALBUM, album.id, 56.dp, Modifier.size(56.dp), cornerRadius = 14.dp)
                Spacer(Modifier.width((Grid.base * 2).dp))
                Column(Modifier.weight(1f)) {
                    Text(album.title, style = type.sectionHeader, maxLines = 2, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
                    Text(album.artist, style = type.body, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
                }
            }
        },
        quick = listOf(
            uk.gcartee.encore.app.ui.components.SheetAction("Play", playIcon) {
                val ids = ids()
                if (ids.isNotEmpty()) actions.play(ids, 0, StartedFrom.ALBUM, album.id.toString(), album.title)
            },
            uk.gcartee.encore.app.ui.components.SheetAction("Play next", next) { actions.playNext(songs()) },
            uk.gcartee.encore.app.ui.components.SheetAction("Add to queue", queue) { actions.addToQueue(songs()) },
        ),
        groups = listOf(
            listOfNotNull(
                uk.gcartee.encore.app.ui.components.SheetAction("Shuffle", shuffle) {
                    val ids = ids()
                    if (ids.isNotEmpty()) actions.play(ids, ids.indices.random(), StartedFrom.ALBUM, album.id.toString(), album.title, shuffle = true)
                },
                uk.gcartee.encore.app.ui.components.SheetAction("Smart shuffle", spark) { actions.smartShuffle(ids(), StartedFrom.ALBUM, album.id.toString(), album.title) },
                uk.gcartee.encore.app.ui.components.SheetAction("Add to playlist", add) { addAll = songs() },
                uk.gcartee.encore.app.ui.components.SheetAction("Start radio", radio) { actions.startRadio(uk.gcartee.encore.core.RadioSeed.ALBUM, album.id, album.title) },
                uk.gcartee.encore.app.ui.components.SheetAction("Go to artist", artist) { songs().firstOrNull()?.let(actions::goToArtist) },
                // An album on this phone is already here: nothing to download (mock-up 49).
                if (album.onDevice) {
                    null
                } else if (kept == null) {
                    uk.gcartee.encore.app.ui.components.SheetAction("Download", download, reason = if (downloads.online) null else "Download when you're back online") {
                        actions.download(uk.gcartee.encore.app.core.albumTarget(album.id), album.title)
                    }
                } else {
                    uk.gcartee.encore.app.ui.components.SheetAction("Remove download", Icons.delete()) {
                        actions.removeDownload(uk.gcartee.encore.app.core.albumTarget(album.id), album.title)
                    }
                },
                if (tv) null else uk.gcartee.encore.app.ui.components.SheetAction("Share", share) {
                    uk.gcartee.encore.app.ui.components.shareText(context, uk.gcartee.encore.app.ui.components.shareAlbumText(album.title, album.artist, album.year))
                },
            ),
            listOf(
                uk.gcartee.encore.app.ui.components.SheetAction("Remove from Library", removeIcon, destructive = true) { removing = songs() },
            ),
        ),
    )
}

/** Menus round like the app's cards and sheets (Material 3 Expressive). */
private const val MENU_RADIUS_DP = 16

/**
 * Library's Downloaded chip (board 06): every downloaded album, playlist and mix
 * with its badge and "7 of 12 saved", then the songs kept on their own. Offline it is
 * the library. A tap opens it; a long press offers Remove download (board 03's sheet).
 */
@Composable
private fun DownloadedList(host: CoreHost, onOpen: (Route) -> Unit, playingSongId: Long?, padding: PaddingValues, onBrowse: () -> Unit) {
    val type = LocalEncoreType.current
    val actions = uk.gcartee.encore.app.ui.components.LocalAppActions.current
    val view = uk.gcartee.encore.app.ui.components.LocalDownloads.current
    val collections = view.items
        .filter { it.target.kind != uk.gcartee.encore.core.DownloadKind.SONG }
        .sortedByDescending { it.addedUtcMs }
    val songIds = view.items.filter { it.target.kind == uk.gcartee.encore.core.DownloadKind.SONG }.map { it.target.id }
    val songs = remember(songIds) { songIds.mapNotNull { id -> runCatching { host.core.song(id) }.getOrNull() } }
    var removing by remember { mutableStateOf<uk.gcartee.encore.core.DownloadedItem?>(null) }
    if (collections.isEmpty() && songs.isEmpty()) {
        // Board 20, item 2: one sentence and one action.
        Column(
            Modifier.fillMaxSize().padding((Grid.base * 4).dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center,
        ) {
            androidx.compose.material3.Surface(
                color = MaterialTheme.colorScheme.surfaceContainer,
                shape = androidx.compose.foundation.shape.RoundedCornerShape(EMPTY_RADIUS_DP.dp),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Column(Modifier.padding((Grid.base * 2).dp)) {
                    Icon(Icons.download(), contentDescription = null, tint = MaterialTheme.colorScheme.primary)
                    Spacer(Modifier.size(Grid.base.dp))
                    Text("Nothing downloaded yet", style = type.sectionHeader.copy(fontSize = CHIP_TEXT_SP.sp), color = MaterialTheme.colorScheme.onSurface)
                    Spacer(Modifier.size(4.dp))
                    Text("Download an album or playlist to play it without a connection.", style = type.body, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Spacer(Modifier.size((Grid.base * 1.5f).dp))
                    androidx.compose.material3.FilledTonalButton(onClick = onBrowse) { Text("Browse albums") }
                }
            }
        }
        return
    }
    LazyColumn(contentPadding = PaddingValues(bottom = padding.calculateBottomPadding() + Grid.base.dp)) {
        items(collections, key = { "${it.target.kind}-${it.target.id}-${it.target.mixId}" }) { item ->
            val target = item.target
            val line = uk.gcartee.encore.app.ui.components.downloadLine(item, uk.gcartee.encore.app.ui.components.LocalDownloads.current.waitReason)
                ?: listOf(item.subtitle.ifBlank { null }, if (item.total == 1u) "1 song" else "${item.total} songs").filterNotNull().joinToString(" · ")
            ListRow(
                item.title,
                line,
                onClick = {
                        when (target.kind) {
                            uk.gcartee.encore.core.DownloadKind.ALBUM -> onOpen(Route.Album(target.id))
                            uk.gcartee.encore.core.DownloadKind.PLAYLIST -> onOpen(Route.Playlist(target.id))
                            uk.gcartee.encore.core.DownloadKind.MIX -> target.mixId?.let { onOpen(Route.Mix(it)) }
                            uk.gcartee.encore.core.DownloadKind.LIKED_SONGS -> onOpen(Route.Liked)
                            else -> onOpen(Route.Settings("downloads"))
                        }
                },
                onLongClick = { if (!item.auto) removing = item },
            ) {
                Box {
                    DownloadedArt(item)
                    uk.gcartee.encore.app.ui.components.DownloadBadge(item, Modifier.align(Alignment.BottomEnd).padding(2.dp))
                }
            }
        }
        if (songs.isNotEmpty()) {
            item {
                Text("Songs", style = type.groupLabel, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(start = (Grid.base * 3).dp, top = (Grid.base * 2).dp, bottom = 4.dp).semantics { heading() })
            }
            val ids = songs.map { it.id }
            itemsIndexed(songs, key = { _, s -> "song-${s.id}" }) { i, s ->
                uk.gcartee.encore.app.ui.components.SongItem(
                    s,
                    playing = s.id == playingSongId,
                    onClick = { actions.play(ids, i, uk.gcartee.encore.core.StartedFrom.SONGS, null, "Downloads") },
                )
            }
        }
    }
    removing?.let { item ->
        uk.gcartee.encore.app.ui.components.ConfirmRemoveDownload(item.title, onConfirm = { actions.removeDownload(item.target, item.title) }, onDismiss = { removing = null })
    }
}

/** A downloaded item's picture: the cover, the mix's mosaic, or a tonal mark. */
@Composable
private fun DownloadedArt(item: uk.gcartee.encore.core.DownloadedItem) {
    val art = Modifier.size(LIST_ART_DP.dp)
    when (item.target.kind) {
        uk.gcartee.encore.core.DownloadKind.ALBUM -> uk.gcartee.encore.app.ui.components.Artwork(uk.gcartee.encore.core.ArtworkOf.ALBUM, item.target.id, LIST_ART_DP.dp, art, cornerRadius = LIST_ART_RADIUS_DP.dp)
        uk.gcartee.encore.core.DownloadKind.PLAYLIST -> PlaylistCover(item.target.id, art.clip(androidx.compose.foundation.shape.RoundedCornerShape(LIST_ART_RADIUS_DP.dp)))
        else -> {
            val icon = when (item.target.kind) {
                uk.gcartee.encore.core.DownloadKind.LIKED_SONGS -> Icons.favorite(true)
                uk.gcartee.encore.core.DownloadKind.SMART -> Icons.spark()
                else -> Icons.mixes()
            }
            Box(art.clip(androidx.compose.foundation.shape.RoundedCornerShape(LIST_ART_RADIUS_DP.dp)).background(MaterialTheme.colorScheme.secondaryContainer), contentAlignment = Alignment.Center) {
                Icon(icon, contentDescription = null, tint = MaterialTheme.colorScheme.onSecondaryContainer)
            }
        }
    }
}
