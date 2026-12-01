package uk.gcartee.encore.app.ui.search

import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import uk.gcartee.encore.app.ui.components.topBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.foundation.layout.widthIn
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.playback.PlaybackHub
import uk.gcartee.encore.app.ui.components.Artwork
import uk.gcartee.encore.app.ui.components.Icons
import uk.gcartee.encore.app.ui.components.ListRow
import uk.gcartee.encore.app.ui.components.SongRow
import uk.gcartee.encore.app.ui.library.EmptyState
import uk.gcartee.encore.app.ui.library.SectionTitle
import uk.gcartee.encore.app.ui.nav.Route
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.core.ArtworkOf
import uk.gcartee.encore.core.ResultKind
import uk.gcartee.encore.core.SearchResults
import uk.gcartee.encore.core.Song
import uk.gcartee.encore.core.StartedFrom
import uk.gcartee.encore.tokens.EncoreTokens.Grid

/** Board 07 on Android: the field docked at the top, results as you type. */
@OptIn(androidx.compose.material3.ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun SearchScreen(host: CoreHost, playingSongId: Long?, onOpen: (Route) -> Unit, contentPadding: PaddingValues, onLibrary: () -> Unit = {}) {
    val type = LocalEncoreType.current
    val context = LocalContext.current
    val keyboard = LocalSoftwareKeyboardController.current
    var query by rememberSaveable { mutableStateOf("") }
    var recents by remember { mutableStateOf(runCatching { host.core.recentSearches() }.getOrDefault(emptyList())) }
    var shown by remember { mutableStateOf<SearchResults?>(null) }
    var scope by rememberSaveable { mutableStateOf("All") }
    // GUARD: results are frozen from touch-down until release, so a row that re-ranks
    // under the finger never launches the wrong song.
    var touching by remember { mutableStateOf(false) }
    var pending by remember { mutableStateOf<SearchResults?>(null) }

    // Board 07: the Downloaded scope searches what plays without a connection.
    val downloads = uk.gcartee.encore.app.ui.components.LocalDownloads.current
    LaunchedEffect(query, scope, downloads.saved.size) {
        val q = query.trim()
        val r = when {
            q.isEmpty() -> null
            scope == "Downloaded" -> runCatching { host.core.searchDownloaded(q) }.getOrNull()
            else -> runCatching { host.core.search(q) }.getOrNull()
        }
        if (touching) pending = r else shown = r
    }
    LaunchedEffect(Unit) {
        snapshotFlow { touching }.collect { if (!it && pending != null) { shown = pending; pending = null } }
    }

    val actions = uk.gcartee.encore.app.ui.components.LocalAppActions.current
    fun playSong(song: Song, list: List<Song>) {
        host.core.addRecentSearch(query.trim())
        // A tapped song plays and Autoplay continues from it (board 07).
        actions.play(list.map { it.id }, list.indexOf(song).coerceAtLeast(0), StartedFrom.SEARCH, null, "Search")
    }

    fun open(route: Route) {
        host.core.addRecentSearch(query.trim())
        onOpen(route)
    }

    // Owner, 24 November 2026: recent searches show only while you're typing in the bar,
    // not sitting under it the rest of the time.
    var fieldFocused by remember { mutableStateOf(false) }
    val focusManager = androidx.compose.ui.platform.LocalFocusManager.current
    // Ctrl+F (board 29): the field takes the keyboard.
    val fieldRequest = remember { androidx.compose.ui.focus.FocusRequester() }
    val shortcuts = uk.gcartee.encore.app.ui.input.LocalShortcuts.current
    LaunchedEffect(shortcuts.searchRequests) {
        val asked = shortcuts.searchRequests
        if (asked != shortcuts.searchAnswered) {
            shortcuts.searchAnswered = asked
            runCatching { fieldRequest.requestFocus() }
        }
    }
    Column(Modifier.fillMaxSize().topBarsPadding()) {
        // Item 1: Android docks a filled search bar at the top, the avatar inside it.
        androidx.compose.material3.TextField(
            value = query,
            onValueChange = { query = it },
            placeholder = { Text("Songs, albums, artists, lyrics", maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis) },
            leadingIcon = { Icon(Icons.search(), contentDescription = null) },
            trailingIcon = {
                if (query.isNotEmpty()) IconButton(onClick = { query = "" }, shapes = androidx.compose.material3.IconButtonDefaults.shapes()) { Icon(Icons.close(), contentDescription = "Clear") }
                // The avatar sits inside the bar with room around it, not against its edge.
                else androidx.compose.foundation.layout.Box(Modifier.padding(end = Grid.base.dp)) {
                    uk.gcartee.encore.app.ui.home.ProfileButton(host, uk.gcartee.encore.app.ui.components.LocalAppActions.current.openProfiles, size = SEARCH_AVATAR_DP.dp)
                }
            },
            singleLine = true,
            shape = CircleShape,
            colors = androidx.compose.material3.TextFieldDefaults.colors(
                focusedContainerColor = androidx.compose.material3.MaterialTheme.colorScheme.surfaceContainerHigh,
                unfocusedContainerColor = androidx.compose.material3.MaterialTheme.colorScheme.surfaceContainerHigh,
                focusedIndicatorColor = androidx.compose.ui.graphics.Color.Transparent,
                unfocusedIndicatorColor = androidx.compose.ui.graphics.Color.Transparent,
            ),
            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
            keyboardActions = KeyboardActions(onSearch = {
                // Item 1: the return key saves the query.
                host.core.addRecentSearch(query.trim())
                recents = runCatching { host.core.recentSearches() }.getOrDefault(recents)
                keyboard?.hide()
            }),
            modifier = Modifier
                // A field the width of a desktop window is hard to read along.
                .widthIn(max = SEARCH_MAX_DP.dp)
                .fillMaxWidth()
                .padding(horizontal = (Grid.base * 2).dp, vertical = Grid.base.dp)
                .focusRequester(fieldRequest)
                // Escape clears what was typed, then leaves the field.
                .onPreviewKeyEvent { e ->
                    if (e.key != Key.Escape) return@onPreviewKeyEvent false
                    if (e.type == KeyEventType.KeyDown) {
                        if (query.isNotEmpty()) query = "" else focusManager.clearFocus()
                    }
                    true
                }
                .onFocusChanged { fieldFocused = it.isFocused },
        )
        // Item 1: Android's scopes, as the same connected group as Library's shelves.
        uk.gcartee.encore.app.ui.library.ChoiceGroup(
            options = listOf("All" to "All", "Library" to "Library", "Downloaded" to "Downloaded"),
            selected = scope,
            onSelect = { scope = it },
            modifier = Modifier.padding(bottom = Grid.base.dp),
            edge = (Grid.base * 2).dp,
        )
        val results = shown
        // Mock-up 46: Select all picks every song found, title matches then lyric matches.
        val found = remember(results) { results?.let { r -> r.songs + r.lyrics.map { it.song }.filter { s -> r.songs.none { it.id == s.id } } }.orEmpty() }
        uk.gcartee.encore.app.ui.components.SelectableSongs(found, label = "Search")
        val listState = rememberLazyListState()
        LaunchedEffect(listState) {
            // SWIPE down on results dismisses the keyboard.
            snapshotFlow { listState.isScrollInProgress }.collect {
                if (it) {
                    keyboard?.hide()
                    focusManager.clearFocus()
                }
            }
        }
        val freeze = Modifier.pointerInput(Unit) {
            awaitEachGesture {
                awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
                touching = true
                waitForUpOrCancellation(PointerEventPass.Initial)
                touching = false
            }
        }
        when {
            query.isBlank() -> LazyColumn(freeze, state = listState, contentPadding = PaddingValues(bottom = contentPadding.calculateBottomPadding())) {
                if (fieldFocused && recents.isNotEmpty()) {
                    item {
                        androidx.compose.foundation.layout.Row(Modifier.fillMaxWidth(), verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
                            androidx.compose.foundation.layout.Box(Modifier.weight(1f)) { SectionTitle("Recent searches") }
                            TextButton(onClick = {
                                host.core.clearRecentSearches()
                                recents = emptyList()
                            }, modifier = Modifier.padding(end = Grid.base.dp)) { Text("Clear all") }
                        }
                    }
                    // Item 2: a tap fills the field and runs it; Remove deletes one.
                    items(recents, key = { it }) { r ->
                        androidx.compose.foundation.layout.Row(verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
                            androidx.compose.foundation.layout.Box(Modifier.weight(1f)) {
                                ListRow(r, null, onClick = {
                                    query = r
                                    keyboard?.hide()
                                    focusManager.clearFocus()
                                })
                            }
                            TextButton(onClick = {
                                host.core.removeRecentSearch(r)
                                recents = recents - r
                            }, modifier = Modifier.padding(end = Grid.base.dp)) { Text("Remove", style = type.caption) }
                        }
                    }
                }
                // Item 3: the tile grid under the recents: the library's own ways in, then the
                // moods from sound analysis (Phase 10).
                item { SectionTitle("Browse") }
                item { BrowseTiles(host, onLibrary) }
                // Phase 10 (mock-up 44, board 3): moods from what the songs sound like.
                item { Column { uk.gcartee.encore.app.ui.sound.MoodTiles(host, ::open) } }
            }
            results == null || isEmpty(results) -> if (scope == "Downloaded") {
                // Board 20, item 6: offer every source when only downloads were searched.
                Column(Modifier.fillMaxWidth().padding((Grid.base * 4).dp)) {
                    androidx.compose.material3.Surface(
                        color = androidx.compose.material3.MaterialTheme.colorScheme.surfaceContainer,
                        shape = androidx.compose.foundation.shape.RoundedCornerShape(NO_MATCH_RADIUS_DP.dp),
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Column(Modifier.padding((Grid.base * 2).dp)) {
                            Text("Nothing downloaded matches “${query.trim()}”", style = type.sectionHeader, color = androidx.compose.material3.MaterialTheme.colorScheme.onSurface)
                            Text("Downloads are only part of your library.", style = type.body, color = androidx.compose.material3.MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(top = 4.dp, bottom = (Grid.base * 1.5f).dp))
                            androidx.compose.material3.FilledTonalButton(onClick = { scope = "All" }) { Text("Search all") }
                        }
                    }
                }
            } else {
                EmptyState("Nothing matches “${query.trim()}”", "Check the spelling, or try fewer words.")
            }
            else -> LazyColumn(freeze, state = listState, contentPadding = PaddingValues(bottom = contentPadding.calculateBottomPadding())) {
                results.top?.let { top ->
                    item { SectionTitle("Top result") }
                    item {
                        when (top.kind) {
                            ResultKind.SONG -> top.song?.let { s -> uk.gcartee.encore.app.ui.components.SongItem(s, s.id == playingSongId, onClick = { playSong(s, results.songs.ifEmpty { listOf(s) }) }) }
                            ResultKind.ALBUM -> top.album?.let { a -> ListRow(a.title, "Album · ${a.artist}", onClick = { open(Route.Album(a.id)) }, drag = uk.gcartee.encore.app.ui.drag.DragPayload.Album(a.id, a.title, a.artist)) { Artwork(ArtworkOf.ALBUM, a.id, 48.dp, Modifier.size(48.dp)) } }
                            ResultKind.ARTIST -> top.artist?.let { a -> ListRow(a.name, "Artist", onClick = { open(Route.Artist(a.id)) }, drag = uk.gcartee.encore.app.ui.drag.DragPayload.Artist(a.id, a.name)) { Artwork(ArtworkOf.ARTIST, a.id, 48.dp, Modifier.size(48.dp), cornerRadius = 24.dp) } }
                            ResultKind.PLAYLIST -> top.playlist?.let { p ->
                                var menu by remember { mutableStateOf(false) }
                                if (menu) uk.gcartee.encore.app.ui.library.PlaylistMenu(host, p) { menu = false }
                                ListRow(p.name, "Playlist", onClick = { open(Route.Playlist(p.id)) }, onLongClick = { menu = true }, drag = uk.gcartee.encore.app.ui.drag.DragPayload.Playlist(p.id, p.name))
                            }
                        }
                    }
                }
                if (results.songs.isNotEmpty() || results.lyrics.isNotEmpty()) {
                    item { SectionTitle("Songs") }
                    items(results.songs, key = { "s${it.id}" }) { s -> uk.gcartee.encore.app.ui.components.SongItem(s, s.id == playingSongId, onClick = { playSong(s, results.songs) }) }
                    // Lyric matches after the title matches, with the line under the title.
                    items(results.lyrics, key = { "l${it.song.id}" }) { m ->
                        uk.gcartee.encore.app.ui.components.SongItem(m.song, m.song.id == playingSongId, subtitle = "“${m.line}”", onClick = { playSong(m.song, listOf(m.song)) })
                    }
                }
                if (results.albums.isNotEmpty()) {
                    item { SectionTitle("Albums") }
                    items(results.albums, key = { "a${it.id}" }) { a ->
                        ListRow(a.title, a.artist, onClick = { open(Route.Album(a.id)) }, drag = uk.gcartee.encore.app.ui.drag.DragPayload.Album(a.id, a.title, a.artist)) { Artwork(ArtworkOf.ALBUM, a.id, 48.dp, Modifier.size(48.dp)) }
                    }
                }
                if (results.artists.isNotEmpty()) {
                    item { SectionTitle("Artists") }
                    items(results.artists, key = { "r${it.id}" }) { a ->
                        ListRow(a.name, null, onClick = { open(Route.Artist(a.id)) }, drag = uk.gcartee.encore.app.ui.drag.DragPayload.Artist(a.id, a.name)) { Artwork(ArtworkOf.ARTIST, a.id, 48.dp, Modifier.size(48.dp), cornerRadius = 24.dp) }
                    }
                }
                if (results.playlists.isNotEmpty()) {
                    item { SectionTitle("Playlists") }
                    items(results.playlists, key = { "p${it.id}" }) { p ->
                        var menu by remember { mutableStateOf(false) }
                        if (menu) uk.gcartee.encore.app.ui.library.PlaylistMenu(host, p) { menu = false }
                        ListRow(p.name, null, onClick = { open(Route.Playlist(p.id)) }, onLongClick = { menu = true }, drag = uk.gcartee.encore.app.ui.drag.DragPayload.Playlist(p.id, p.name))
                    }
                }
            }
        }
    }
}

private const val SEARCH_MAX_DP = 720

private fun isEmpty(r: SearchResults) =
    r.top == null && r.songs.isEmpty() && r.albums.isEmpty() && r.artists.isEmpty() && r.playlists.isEmpty() && r.lyrics.isEmpty()

/**
 * Board 07, item 3: plain-colour tiles two to a row, alternating the two leaf shapes (round
 * at one pair of corners, tight at the other) so the grid reads as a pattern.
 */
@Composable
private fun BrowseTiles(host: CoreHost, onLibrary: () -> Unit) {
    val context = androidx.compose.ui.platform.LocalContext.current
    val actions = uk.gcartee.encore.app.ui.components.LocalAppActions.current
    val scheme = androidx.compose.material3.MaterialTheme.colorScheme
    val type = LocalEncoreType.current
    val haptics = uk.gcartee.encore.app.ui.components.rememberHaptics()
    fun library(shelf: uk.gcartee.encore.app.ui.library.Shelf) {
        uk.gcartee.encore.app.ui.library.showLibraryShelf(context, host, shelf)
        onLibrary()
    }
    val tiles: List<Triple<String, androidx.compose.ui.graphics.Color, () -> Unit>> = listOf(
        Triple("Shuffle all", scheme.primaryContainer, {
            val ids = runCatching { host.core.songs(uk.gcartee.encore.core.SongSort.RECENTLY_ADDED, 0u, SHUFFLE_ALL_SONGS.toUInt()).map { it.id } }.getOrDefault(emptyList())
            if (ids.isNotEmpty()) actions.play(ids, ids.indices.random(), uk.gcartee.encore.core.StartedFrom.SONGS, null, "Your library", shuffle = true)
        }),
        Triple("Recently added", scheme.secondaryContainer, { library(uk.gcartee.encore.app.ui.library.Shelf.Albums) }),
        Triple("Playlists", scheme.secondaryContainer, { library(uk.gcartee.encore.app.ui.library.Shelf.Playlists) }),
        Triple("Artists", scheme.tertiaryContainer, { library(uk.gcartee.encore.app.ui.library.Shelf.Artists) }),
    )
    androidx.compose.foundation.layout.Column(
        Modifier.padding(horizontal = (Grid.base * 2).dp),
        verticalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(Grid.base.dp * 1.5f),
    ) {
        tiles.chunked(2).forEachIndexed { row, pair ->
            androidx.compose.foundation.layout.Row(horizontalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(Grid.base.dp * 1.5f)) {
                pair.forEachIndexed { col, (label, colour, open) ->
                    val big = LEAF_BIG_DP.dp
                    val small = LEAF_SMALL_DP.dp
                    // The two leaves alternate like a checkerboard.
                    val leaf = if ((row + col) % 2 == 0) androidx.compose.foundation.shape.RoundedCornerShape(big, small, big, small)
                    else androidx.compose.foundation.shape.RoundedCornerShape(small, big, small, big)
                    androidx.compose.material3.Surface(
                        onClick = { haptics.perform(uk.gcartee.encore.app.ui.components.Haptic.Soft); open() },
                        shape = leaf,
                        color = colour,
                        modifier = Modifier.weight(1f).heightIn(min = TILE_HEIGHT_DP.dp),
                    ) {
                        androidx.compose.foundation.layout.Box(Modifier.padding(horizontal = (Grid.base * 2).dp), contentAlignment = androidx.compose.ui.Alignment.CenterStart) {
                            Text(label, style = type.sectionHeader)
                        }
                    }
                }
            }
        }
    }
}

private const val LEAF_BIG_DP = 28
private const val LEAF_SMALL_DP = 8
private const val TILE_HEIGHT_DP = 84
private const val SHUFFLE_ALL_SONGS = 300
private const val SEARCH_AVATAR_DP = 40

private const val NO_MATCH_RADIUS_DP = 24
