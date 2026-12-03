package uk.gcartee.encore.app.ui.home

import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import uk.gcartee.encore.app.ui.input.HoverTip
import uk.gcartee.encore.app.ui.input.focusOutline
import uk.gcartee.encore.app.ui.input.onRightClick
import uk.gcartee.encore.app.ui.input.shiftWheelScrolls
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import uk.gcartee.encore.app.ui.components.topBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.LoadingIndicator
import androidx.compose.material3.MaterialShapes
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.foundation.gestures.snapping.SnapPosition
import androidx.compose.foundation.gestures.snapping.rememberSnapFlingBehavior
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.layout
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.sp
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.animation.core.animateFloat
import androidx.compose.ui.graphics.graphicsLayer
import uk.gcartee.encore.core.SongSort
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.graphics.shapes.RoundedPolygon
import kotlinx.coroutines.launch
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.userMessage
import uk.gcartee.encore.app.ui.components.Artwork
import uk.gcartee.encore.app.ui.components.Haptic
import uk.gcartee.encore.app.ui.components.Icons
import uk.gcartee.encore.app.ui.components.LocalAppActions
import uk.gcartee.encore.app.ui.components.TILE_ART_DP
import uk.gcartee.encore.app.ui.components.TILE_RADIUS_DP
import uk.gcartee.encore.app.ui.components.rememberHaptics
import uk.gcartee.encore.app.ui.components.toPath
import uk.gcartee.encore.app.ui.components.statusBarBacking
import uk.gcartee.encore.app.ui.library.EmptyState
import uk.gcartee.encore.app.ui.library.Mosaic
import uk.gcartee.encore.app.ui.library.MosaicFill
import uk.gcartee.encore.app.ui.library.SectionTitle
import uk.gcartee.encore.app.ui.library.SyncRow
import uk.gcartee.encore.app.ui.library.madeWhen
import uk.gcartee.encore.app.ui.nav.Route
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.core.Home
import uk.gcartee.encore.core.MixState
import uk.gcartee.encore.core.MixSummary
import uk.gcartee.encore.core.Song
import uk.gcartee.encore.core.StartedFrom
import uk.gcartee.encore.tokens.EncoreTokens.Grid
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Home's data, shared by Home and Mixes; yesterday's set shows while a new one builds. */
class HomeData(private val host: CoreHost) {
    var home by mutableStateOf<Home?>(null)
        private set
    var loading by mutableStateOf(false)
        private set
    var problem by mutableStateOf<String?>(null)
        private set
    /** The `remoteChanges` count Mixes last loaded under. */
    var madeAtChange = 0

    suspend fun load(regenerate: Boolean = false) {
        if (loading) return
        loading = true
        val r = runCatching { if (regenerate) host.core.regenerateMixes() else host.core.home() }
        r.onSuccess { home = it; problem = null }.onFailure { problem = it.userMessage() }
        loading = false
    }
}

/** Whether the profile has Made for you on (`mix_settings`). */
private fun madeForYouOn(host: CoreHost): Boolean = runCatching { host.core.mixSettings().enabled }.getOrDefault(true)

/** A Material shape as a Compose shape (board 23: generated mix covers only, never real art). */
class PolygonShape(private val polygon: RoundedPolygon) : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline =
        Outline.Generic(polygon.toPath(size))
}

/** Board 23, item 2: one shape per mix, picked from its id so it stays the same. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
fun shapeFor(mixId: String): Shape {
    val set = listOf(MaterialShapes.Cookie9Sided, MaterialShapes.Square, MaterialShapes.Arch, MaterialShapes.Clover4Leaf)
    return PolygonShape(set[Math.floorMod(mixId.hashCode(), set.size)])
}

/** Board 05. */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun HomeScreen(host: CoreHost, data: HomeData, onProfile: () -> Unit, reselect: Int, contentPadding: PaddingValues) {
    val type = LocalEncoreType.current
    val actions = LocalAppActions.current
    val sync by host.sync.state.collectAsState()
    val scope = rememberCoroutineScope()
    val list = rememberLazyListState()
    ScrollToTopOn(reselect, list)
    val changes by host.remoteChanges.collectAsState()
    LaunchedEffect(sync.generation, changes) { data.load() }
    val home = data.home
    val madeForYouOn = remember(home, changes) { madeForYouOn(host) }
    Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.surface) {
        // Whole screen: pull down refreshes the library (and Home after it).
        PullToRefreshBox(isRefreshing = sync.running, onRefresh = { host.sync.syncNow() }) {
            LazyColumn(Modifier.statusBarBacking(list, MaterialTheme.colorScheme.surface), state = list, contentPadding = PaddingValues(bottom = contentPadding.calculateBottomPadding() + (Grid.base * 2).dp)) {
                // A greeting for the time of day, the way a listening app says hello.
                // Phase 11: touch and hold the greeting to open this year's recap so far, so the
                // story can be tried outside December (no menu or hint; it is a tester's way in).
                item {
                    val openRecap = uk.gcartee.encore.app.ui.recap.LocalOpenRecap.current
                    PageTitleRow(greeting(), host, onProfile, onTitleHold = { openRecap(java.time.LocalDate.now().year) })
                }
                item { SyncRow(sync) }
                item { CompanionStalled(host) }
                // Phase 11 (board 41): the year's recap from 1 December to 8 January.
                item { uk.gcartee.encore.app.ui.recap.RecapHomeCard(host, Modifier.padding(top = Grid.base.dp, bottom = Grid.base.dp)) }
                if (home == null) {
                    item {
                        Box(Modifier.fillMaxWidth().height(240.dp), contentAlignment = Alignment.Center) {
                            if (data.problem != null) Text(data.problem.orEmpty(), style = type.body, color = MaterialTheme.colorScheme.error)
                            else LoadingIndicator()
                        }
                    }
                    return@LazyColumn
                }
                // The last album played, big, with Play; then more of what was played
                // lately as quick tiles, two to a row.
                val recent = (home.recentlyPlayed + home.recentlyAdded + home.mostPlayed).filter { it.albumId != null }.distinctBy { it.albumId }
                // Phase 10 (mock-up 44, board 1): the sound analysis card, once.
                item { uk.gcartee.encore.app.ui.sound.SoundHomeCard(host, Modifier.padding(top = Grid.base.dp, bottom = Grid.base.dp)) }
                recent.firstOrNull()?.let { s -> item { JumpBackIn(s) } }
                val picks = recent.drop(1).take(QUICK_PICKS)
                if (picks.size >= 2) item { QuickPicks(picks) }
                // Item 2: Made for you, with every shelf state (CORE-API "Mix states").
                // Turned off: only the mixes the listener pinned, under their own name.
                if (madeForYouOn || home.madeForYou.mixes.isNotEmpty()) {
                    item { SectionTitle(if (madeForYouOn) "Made for you" else "Pinned mixes") }
                    item { MadeForYou(home, data, onOpenMix = { actions.open(Route.Mix(it)) }, onRefresh = { scope.launch { data.load(regenerate = true) } }) }
                }
                // Items 3 and 4: tiles open, never play; Rediscover holds Not interested.
                shelf("Recently played", home.recentlyPlayed)
                shelf("Rediscover", home.rediscover, tileDp = LARGE_TILE_DP)
                shelf("Deep cuts", home.deepCuts)
                shelf("Recently added", home.recentlyAdded)
                shelf("Most played", home.mostPlayed)
                if (home.recentlyPlayed.isEmpty() && home.recentlyAdded.isEmpty() && home.mostPlayed.isEmpty()) {
                    item { EmptyState("Play something to train your mixes", "Your library is in the Library tab.") }
                }
            }
        }
    }
}

/** The title row with the profile button (board 05, item 1): a dot when changes wait to sync. */
@Composable
fun PageTitleRow(title: String, host: CoreHost, onProfile: () -> Unit, trailing: (@Composable () -> Unit)? = null, onTitleHold: (() -> Unit)? = null) {
    val type = LocalEncoreType.current
    Row(
        Modifier.fillMaxWidth().topBarsPadding().padding(start = (Grid.base * 2).dp, end = (Grid.base * 2).dp, top = (Grid.base * 2).dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            title,
            style = type.pageTitle,
            color = MaterialTheme.colorScheme.onSurface,
            modifier = Modifier.weight(1f).semantics { heading() }.let { m ->
                if (onTitleHold == null) m else m.pointerInput(onTitleHold) { detectTapGestures(onLongPress = { onTitleHold() }) }
            },
        )
        trailing?.invoke()
        ProfileButton(host, onProfile)
    }
}

/**
 * Board 05, item 1 and board 14: the avatar, the media server's picture or the initials,
 * with a dot while changes wait to sync. It presses in a little on a spring.
 */
@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
fun ProfileButton(host: CoreHost, onProfile: () -> Unit, size: androidx.compose.ui.unit.Dp = 48.dp) {
    val profile = remember { runCatching { host.core.profiles().firstOrNull { it.active } }.getOrNull() }
    val pending = remember { runCatching { host.core.pendingEdits() }.getOrDefault(0u) > 0u }
    val press = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    val pressed by press.collectIsPressedAsState()
    val scale by androidx.compose.animation.core.animateFloatAsState(if (pressed) 0.9f else 1f, androidx.compose.animation.core.spring(dampingRatio = 0.6f), label = "press")
    var quick by remember { mutableStateOf<List<uk.gcartee.encore.core.ProfileSummary>?>(null) }
    val switch: () -> Unit = {
        val others = runCatching { host.core.profiles() }.getOrDefault(emptyList()).filterNot { it.active }
        // Nobody else here: the sheet offers Add account and Guest.
        if (others.isEmpty()) onProfile() else quick = others
    }
    HoverTip("Profiles and settings") {
    Box {
        Box(
            Modifier
                .size(size)
                .graphicsLayer {
                    scaleX = scale
                    scaleY = scale
                }
                .clip(CircleShape)
                .onRightClick(switch)
                .combinedClickable(
                    interactionSource = press,
                    indication = androidx.compose.material3.ripple(),
                    onLongClickLabel = "Switch profile",
                    onLongClick = switch,
                    onClick = onProfile,
                )
                .semantics { contentDescription = "Profiles and settings" },
        ) {
            uk.gcartee.encore.app.ui.components.ProfileAvatar(profile?.initials ?: "You", profile?.avatarUrl, size)
            if (pending) Box(Modifier.align(Alignment.TopEnd).size(10.dp).background(MaterialTheme.colorScheme.primary, CircleShape))
        }
        androidx.compose.material3.DropdownMenu(expanded = quick != null, onDismissRequest = { quick = null }) {
            quick.orEmpty().forEach { p ->
                androidx.compose.material3.DropdownMenuItem(
                    text = { Text(if (p.locked) "${p.displayName} · PIN" else p.displayName) },
                    leadingIcon = { uk.gcartee.encore.app.ui.components.ProfileAvatar(p.initials, p.avatarUrl, 32.dp) },
                    onClick = {
                        quick = null
                        host.openRequest.value = uk.gcartee.encore.app.ui.profile.SwitchRequest.encode(p.profileId)
                    },
                )
            }
        }
    }
    }
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun MadeForYou(home: Home, data: HomeData, onOpenMix: (String) -> Unit, onRefresh: () -> Unit) {
    val type = LocalEncoreType.current
    val shelf = home.madeForYou
    when (shelf.state) {
        MixState.NOT_ENOUGH_PLAYS -> if (shelf.mixes.isEmpty()) {
            Notice("Encore is learning your taste", "${shelf.playsSoFar} of ${shelf.playsNeeded} plays. Mixes appear as you listen.", learning = true)
            return
        }
        MixState.LEARNING_OFF -> {
            Notice("Learning is off", "Turn on Learn from my listening in Privacy and data for mixes.")
            return
        }
        MixState.PRIVATE -> {
            Notice("Private listening", "Mixes come back when Private listening or Guest ends.")
            return
        }
        else -> Unit
    }
    if (shelf.state == MixState.OUT_OF_DATE) {
        Row(Modifier.padding(horizontal = (Grid.base * 2).dp), verticalAlignment = Alignment.CenterVertically) {
            Text(madeWhen(shelf.madeUtcMs), style = type.caption, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.weight(1f))
            FilledTonalButton(onClick = onRefresh, enabled = !data.loading) { Text("Refresh") }
        }
    }
    // A row of whole square tiles that snaps to a tile's edge: two and a deliberate peek
    // of the next on a phone, more on a wide screen. Board 05 drew Material's multi-browse
    // carousel here (a wide first tile that shrinks as it leaves), but that squeezes and
    // masks the tiles at both ends, so covers and names were cut mid-swipe; the owner asked
    // for it gone on 9 November 2026. Nothing is resized or masked now: a tile is only ever
    // cut by the screen's edge. The Material shapes stay the Mixes tab's (board 23).
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val side = (Grid.base * 2).dp
        val tile = ((maxWidth - side * 2) / MIX_ROW_TILES).coerceIn(MIX_ROW_MIN_DP.dp, MIX_ROW_MAX_DP.dp)
        val row = rememberLazyListState()
        LazyRow(
            modifier = Modifier.shiftWheelScrolls(row),
            state = row,
            flingBehavior = rememberSnapFlingBehavior(row, SnapPosition.Start),
            contentPadding = PaddingValues(horizontal = side),
            horizontalArrangement = Arrangement.spacedBy(Grid.base.dp),
        ) {
            items(shelf.mixes, key = { it.mixId }) { m ->
                val press = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
                val pressed by press.collectIsPressedAsState()
                // Board 05, item 2: a long press opens the mix's menu.
                var menu by remember { mutableStateOf(false) }
                if (menu) uk.gcartee.encore.app.ui.library.MixMenu(data, m) { menu = false }
                val haptics = uk.gcartee.encore.app.ui.components.rememberHaptics()
                val scale by androidx.compose.animation.core.animateFloatAsState(if (pressed) MIX_ROW_PRESSED_SCALE else 1f, MaterialTheme.motionScheme.fastSpatialSpec(), label = "press")
                Column(
                    Modifier
                        .width(tile)
                        .graphicsLayer {
                            scaleX = scale
                            scaleY = scale
                        }
                        .focusOutline(press, MaterialTheme.shapes.extraLarge)
                        .onRightClick { menu = true }
                        .combinedClickable(
                            interactionSource = press,
                            indication = uk.gcartee.encore.app.ui.components.tvIndication(),
                            onLongClickLabel = "More options",
                            onLongClick = { haptics.perform(uk.gcartee.encore.app.ui.components.Haptic.LongPress); menu = true },
                            onClick = { onOpenMix(m.mixId) },
                        ),
                ) {
                    MosaicFill(m.coverSongIds, Modifier.size(tile).clip(MaterialTheme.shapes.extraLarge))
                    Spacer(Modifier.height(6.dp))
                    Text(m.title, style = type.tileTitle, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(horizontal = MIX_ROW_LABEL_INSET_DP.dp))
                    Text(m.subtitle, style = type.tileSubtitle, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(horizontal = MIX_ROW_LABEL_INSET_DP.dp))
                }
            }
        }
    }
}

@Composable
private fun Notice(title: String, line: String, learning: Boolean = false, onClick: (() -> Unit)? = null) {
    val type = LocalEncoreType.current
    val shape = androidx.compose.foundation.shape.RoundedCornerShape(28.dp)
    val tap = if (onClick == null) Modifier else Modifier.clip(shape).clickable(onClickLabel = "Open Servers and sources", onClick = onClick)
    Surface(color = MaterialTheme.colorScheme.surfaceContainer, shape = shape, modifier = Modifier.fillMaxWidth().padding(horizontal = (Grid.base * 2).dp).then(tap)) {
        Row(Modifier.padding((Grid.base * 2).dp), verticalAlignment = Alignment.CenterVertically) {
            if (learning) {
                LearningOrb(Modifier.size(NOTICE_ORB_DP.dp))
                Spacer(Modifier.width((Grid.base * 2).dp))
            }
            Column(Modifier.weight(1f)) {
                Text(title, style = type.sectionHeader)
                Spacer(Modifier.height(4.dp))
                Text(line, style = type.body.copy(fontSize = 14.sp, lineHeight = 20.sp), color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

/**
 * Said on Home when sync with the companion server has stopped for a day, or the server
 * signed this device out: otherwise nothing tells you until you look. Opens Servers.
 */
@Composable
private fun CompanionStalled(host: CoreHost) {
    val actions = LocalAppActions.current
    var status by remember { mutableStateOf<uk.gcartee.encore.core.SyncStatus?>(null) }
    LaunchedEffect(Unit) {
        status = withContext(Dispatchers.IO) { runCatching { host.core.syncStatus() }.getOrNull() }
        host.events.collect { e -> if (e.kind == uk.gcartee.encore.core.EventKind.SYNC_STATUS_CHANGED) e.syncStatus?.let { status = it } }
    }
    val st = status ?: return
    if (!uk.gcartee.encore.app.ui.settings.syncStalled(st.state, st.lastSyncedUtcMs, System.currentTimeMillis())) return
    val since = st.lastSyncedUtcMs?.let { java.text.DateFormat.getDateTimeInstance(java.text.DateFormat.MEDIUM, java.text.DateFormat.SHORT).format(java.util.Date(it)) }
    Box(Modifier.padding(vertical = Grid.base.dp)) {
        Notice(
            if (since == null) "Your devices aren't syncing" else "Not synced since $since",
            st.reason ?: "The companion server can't be reached.",
            onClick = { actions.open(Route.Settings("servers")) },
        )
    }
}

/** "Good morning" and so on, by the phone's clock. */
private fun greeting(): String = when (java.time.LocalTime.now().hour) {
    in 5..11 -> "Good morning"
    in 12..16 -> "Good afternoon"
    in 17..21 -> "Good evening"
    else -> "Good night"
}

/**
 * The album played last, big: the whole square cover beside its name, on the album's own
 * colour (board 04's palette, leading tone fading to the dark base), with Play. The card
 * opens the album; nothing is cropped.
 */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun JumpBackIn(song: Song) {
    val actions = LocalAppActions.current
    val type = LocalEncoreType.current
    val haptics = rememberHaptics()
    val albumId = song.albumId ?: return
    val tint = uk.gcartee.encore.app.ui.library.rememberAlbumTint(actions.host, albumId)
    val downloads = uk.gcartee.encore.app.ui.components.LocalDownloads.current
    val dim = !downloads.canPlay(song.id) && (downloads.online || downloads.album(albumId) == null)
    val press = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    val pressed by press.collectIsPressedAsState()
    val scale by androidx.compose.animation.core.animateFloatAsState(if (pressed) PRESSED_SCALE else 1f, androidx.compose.animation.core.spring(dampingRatio = 0.6f), label = "press")
    Surface(
        onClick = { actions.open(Route.Album(albumId)) },
        interactionSource = press,
        shape = androidx.compose.foundation.shape.RoundedCornerShape(HERO_RADIUS_DP.dp),
        color = tint.field,
        modifier = Modifier
            .padding(horizontal = (Grid.base * 2).dp, vertical = Grid.base.dp)
            .fillMaxWidth()
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
                alpha = if (dim) uk.gcartee.encore.app.ui.components.OFFLINE_DIM else 1f
            },
    ) {
        Row(
            Modifier
                .background(androidx.compose.ui.graphics.Brush.linearGradient(listOf(tint.top, tint.field)))
                .padding(HERO_INSET_DP.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Artwork(uk.gcartee.encore.core.ArtworkOf.ALBUM, albumId, HERO_ART_DP.dp, Modifier.size(HERO_ART_DP.dp), cornerRadius = (HERO_RADIUS_DP - HERO_INSET_DP).dp)
            Spacer(Modifier.width((Grid.base * 2).dp))
            Column(Modifier.weight(1f)) {
                Text("Jump back in", style = type.buttonLabelSelected, color = tint.secondary)
                Spacer(Modifier.height(4.dp))
                Text(song.albumTitle ?: song.title, style = type.collectionTitle.copy(fontSize = 22.sp, lineHeight = 26.sp), color = tint.content, maxLines = 2, overflow = TextOverflow.Ellipsis)
                Text(song.albumArtist.ifBlank { song.artist }, style = type.body.copy(fontSize = 15.sp), color = tint.secondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Spacer(Modifier.height((Grid.base * 1.5f).dp))
                FilledIconButton(
                    onClick = {
                        haptics.perform(Haptic.Soft)
                        val ids = runCatching { actions.host.core.album(albumId).songs.map { it.id } }.getOrDefault(emptyList())
                        if (ids.isNotEmpty()) actions.play(ids, 0, StartedFrom.ALBUM, albumId.toString(), song.albumTitle)
                    },
                    shapes = IconButtonDefaults.shapes(CircleShape, androidx.compose.foundation.shape.RoundedCornerShape(PLAY_PRESSED_RADIUS_DP.dp)),
                    colors = IconButtonDefaults.filledIconButtonColors(containerColor = tint.content, contentColor = tint.field),
                    modifier = Modifier.size(HERO_PLAY_DP.dp),
                ) { Icon(Icons.play(), contentDescription = "Play ${song.albumTitle ?: song.title}", modifier = Modifier.size(26.dp)) }
            }
        }
    }
}
/** Recent albums as quick tiles, two to a row: the cover at the start, the name beside it. */
@Composable
private fun QuickPicks(songs: List<Song>) {
    val actions = LocalAppActions.current
    val type = LocalEncoreType.current
    Column(Modifier.padding(horizontal = (Grid.base * 2).dp, vertical = Grid.base.dp), verticalArrangement = Arrangement.spacedBy(Grid.base.dp)) {
        songs.chunked(2).forEach { row ->
            Row(horizontalArrangement = Arrangement.spacedBy(Grid.base.dp)) {
                row.forEach { s ->
                    val albumId = s.albumId ?: return@forEach
                    Surface(
                        onClick = { actions.open(Route.Album(albumId)) },
                        shape = androidx.compose.foundation.shape.RoundedCornerShape(QUICK_RADIUS_DP.dp),
                        color = MaterialTheme.colorScheme.surfaceContainerHigh,
                        modifier = Modifier.weight(1f).heightIn(min = QUICK_HEIGHT_DP.dp),
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Artwork(uk.gcartee.encore.core.ArtworkOf.ALBUM, albumId, QUICK_HEIGHT_DP.dp, Modifier.size(QUICK_HEIGHT_DP.dp), cornerRadius = 0.dp)
                            val (title, kind) = releaseTitle(s.albumTitle ?: s.title)
                            val second = listOfNotNull(kind, s.albumArtist.ifBlank { s.artist }.takeIf { it.isNotBlank() }).joinToString(" · ")
                            Column(
                                modifier = Modifier.weight(1f).padding(horizontal = (Grid.base * 1.5f).dp),
                                verticalArrangement = Arrangement.Center,
                            ) {
                                Text(title, style = type.songRowTitle, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                if (second.isNotEmpty()) {
                                    Text(second, style = type.body, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                }
                            }
                        }
                    }
                }
                if (row.size == 1) Spacer(Modifier.weight(1f))
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun MixTile(m: MixSummary, wide: Boolean, onOpen: () -> Unit, modifier: Modifier = Modifier, onHold: (() -> Unit)? = null) {
    val type = LocalEncoreType.current
    val w = if (wide) (TILE_ART_DP * 1.25f) else TILE_ART_DP * 0.9f
    // Board 05: offline, what isn't downloaded dims (it still opens: a mix plays the
    // songs of it that are downloaded).
    val downloads = uk.gcartee.encore.app.ui.components.LocalDownloads.current
    val dim = !downloads.online && downloads.mix(m.mixId) == null
    // 2xTAP does nothing, so nobody likes a playlist by accident.
    Column(modifier.width(w.dp).graphicsLayer { alpha = if (dim) uk.gcartee.encore.app.ui.components.OFFLINE_DIM else 1f }.onRightClick(onHold).combinedClickable(onClick = onOpen, onLongClickLabel = onHold?.let { "More options" }, onLongClick = onHold)) {
        // Board 23: the mix's own Material shape with a tonal ring, the mosaic inside it.
        val shape = shapeFor(m.mixId)
        val ring = if (Math.floorMod(m.mixId.hashCode(), 2) == 0) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.tertiaryContainer
        Box(Modifier.fillMaxWidth().aspectRatio(1f).clip(shape).background(ring).padding(RING_DP.dp).clip(shape)) {
            MosaicFill(m.coverSongIds, Modifier.fillMaxSize())
        }
        Spacer(Modifier.height(6.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(m.title, style = type.tileTitle, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
            if (m.pinned) {
                // Item 4: a "Pinned" label.
                Spacer(Modifier.width(6.dp))
                Surface(shape = CircleShape, color = Color.Transparent, border = androidx.compose.foundation.BorderStroke(1.dp, MaterialTheme.colorScheme.outline)) {
                    Text("Pinned", style = type.caption, modifier = Modifier.padding(horizontal = 6.dp, vertical = 1.dp))
                }
            }
        }
        Text(m.subtitle, style = type.tileSubtitle, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** A shelf of songs shown as their albums; a tap opens the album and never plays. */
private fun androidx.compose.foundation.lazy.LazyListScope.shelf(title: String, songs: List<Song>, tileDp: Int = SHELF_TILE_DP) {
    val albums = songs.filter { it.albumId != null }.distinctBy { it.albumId }
    if (albums.isEmpty()) return
    item { SectionTitle(title) }
    item {
        val actions = LocalAppActions.current
        val row = rememberLazyListState()
        LazyRow(state = row, modifier = Modifier.shiftWheelScrolls(row), contentPadding = PaddingValues(horizontal = (Grid.base * 2).dp), horizontalArrangement = Arrangement.spacedBy((Grid.base * 2).dp)) {
            items(albums.size) { i ->
                val s = albums[i]
                SongAlbumTile(s, tileDp, onOpen = { s.albumId?.let { actions.open(Route.Album(it)) } })
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun SongAlbumTile(song: Song, tileDp: Int, onOpen: () -> Unit) {
    val type = LocalEncoreType.current
    val haptics = rememberHaptics()
    val actions = LocalAppActions.current
    var menu by remember { mutableStateOf(false) }
    var hiding by remember { mutableStateOf(false) }
    if (hiding) uk.gcartee.encore.app.ui.components.NotInterestedSheet(song, song.artist) { hiding = false }
    val downloads = uk.gcartee.encore.app.ui.components.LocalDownloads.current
    val dim = !downloads.canPlay(song.id) && (downloads.online || song.albumId?.let(downloads::album) == null)
    Box {
        Column(Modifier.width(tileDp.dp).graphicsLayer { alpha = if (dim) uk.gcartee.encore.app.ui.components.OFFLINE_DIM else 1f }.onRightClick { menu = true }.combinedClickable(onClick = onOpen, onLongClick = { haptics.perform(Haptic.LongPress); menu = true })) {
            Artwork(uk.gcartee.encore.core.ArtworkOf.SONG, song.id, tileDp.dp, Modifier.fillMaxWidth(), cornerRadius = (tileDp / 7).dp)
            Spacer(Modifier.height(6.dp))
            Text(song.albumTitle ?: song.title, style = type.tileTitle, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(song.albumArtist.ifBlank { song.artist }, style = type.tileSubtitle, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
        }
        // Item 3: the item menu, the app's one action sheet; Rediscover's includes Not interested.
        if (menu) {
            val playIcon = Icons.play()
            val next = Icons.playNext()
            val block = Icons.block()
            uk.gcartee.encore.app.ui.components.ActionSheet(
                onDismiss = { menu = false },
                header = {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Artwork(uk.gcartee.encore.core.ArtworkOf.SONG, song.id, 56.dp, Modifier.size(56.dp), cornerRadius = 14.dp)
                        Spacer(Modifier.width((Grid.base * 2).dp))
                        Column(Modifier.weight(1f)) {
                            Text(song.albumTitle ?: song.title, style = type.sectionHeader, maxLines = 2, overflow = TextOverflow.Ellipsis)
                            Text(song.albumArtist.ifBlank { song.artist }, style = type.body, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                    }
                },
                quick = listOf(
                    uk.gcartee.encore.app.ui.components.SheetAction("Play", playIcon) {
                        song.albumId?.let { id ->
                            val ids = runCatching { actions.host.core.album(id).songs.map { it.id } }.getOrDefault(emptyList())
                            actions.play(ids, 0, StartedFrom.ALBUM, id.toString(), song.albumTitle)
                        }
                    },
                    uk.gcartee.encore.app.ui.components.SheetAction("Play next", next) { actions.playNext(listOf(song)) },
                ),
                groups = listOf(listOf(uk.gcartee.encore.app.ui.components.SheetAction("Not interested", block, destructive = true) { hiding = true })),
            )
        }
    }
}

/** Board 05, item 6: tapping the active tab scrolls to top. */
@Composable
fun ScrollToTopOn(reselect: Int, list: LazyListState) {
    LaunchedEffect(reselect) { if (reselect > 0) list.animateScrollToItem(0) }
}

/**
 * Board 23: today's mixes in a 2-column grid (3 to 5 on wider windows), each cover a
 * mosaic in its own Material shape, a small play button at its corner (44 dp hit area,
 * away from the card's tap), pinned ones first. The title scrolls away with the grid, as
 * Home's does.
 */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun MixesScreen(host: CoreHost, data: HomeData, onProfile: () -> Unit, contentPadding: PaddingValues) {
    val type = LocalEncoreType.current
    val actions = LocalAppActions.current
    val changes by host.remoteChanges.collectAsState()
    LaunchedEffect(changes) {
        if (data.home == null || data.madeAtChange != changes) {
            data.madeAtChange = changes
            data.load()
        }
    }
    val shelf = data.home?.madeForYou
    val on = remember(data.home, changes) { madeForYouOn(host) }
    val grid = rememberLazyGridState()
    when {
        shelf == null -> Column(Modifier.fillMaxSize()) {
            PageTitleRow("Mixes", host, onProfile)
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { LoadingIndicator() }
        }
        on && shelf.mixes.isEmpty() -> MixesLearning(host, shelf.playsSoFar.toInt(), shelf.playsNeeded.toInt(), onProfile, contentPadding)
        else -> LazyVerticalGrid(
            columns = GridCells.Adaptive(MIX_MIN_DP.dp),
            state = grid,
            contentPadding = PaddingValues(start = (Grid.base * 2).dp, end = (Grid.base * 2).dp, bottom = contentPadding.calculateBottomPadding() + (Grid.base * 2).dp),
            horizontalArrangement = Arrangement.spacedBy((Grid.base * 2).dp),
            verticalArrangement = Arrangement.spacedBy((Grid.base * 3).dp),
            modifier = Modifier.fillMaxSize().statusBarBacking(grid, MaterialTheme.colorScheme.surface),
        ) {
            item(span = { androidx.compose.foundation.lazy.grid.GridItemSpan(maxLineSpan) }) {
                // The grid pads its sides; the title row brings its own padding, so it bleeds.
                Column(Modifier.bleed((Grid.base * 2).dp)) {
                    PageTitleRow("Mixes", host, onProfile)
                    // Item 1: when and where they were made.
                    val count = shelf.mixes.size
                    val online = uk.gcartee.encore.app.ui.components.LocalDownloads.current.online
                    val made = if (on) {
                        "${if (count == 1) "One new mix" else "$count new mixes"} today, made on ${if (shelf.fromCompanion) "your server" else "this device"}"
                    } else {
                        "Made for you is off. Turn it on in Settings, Mixes and suggestions."
                    }
                    Text(
                        // Board 37: offline, a mix plays only its downloaded songs.
                        made + if (online) "" else " · Only downloaded songs",
                        style = type.caption,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(start = (Grid.base * 2).dp, end = (Grid.base * 2).dp, top = Grid.base.dp),
                    )
                    // Phase 10 (mock-up 44, board 5): how far sound analysis is, until it's done.
                    uk.gcartee.encore.app.ui.sound.SoundMixesLine(host, Modifier.padding(start = (Grid.base * 2).dp, end = (Grid.base * 2).dp, top = (Grid.base * 1.5f).dp))
                    // PLAN-UX, Mixes: radio from anything.
                    uk.gcartee.encore.app.ui.library.StartRadioButton(host, Modifier.padding(start = (Grid.base * 2).dp, end = (Grid.base * 2).dp, top = (Grid.base * 1.5f).dp))
                }
            }
            items(shelf.mixes.sortedByDescending { it.pinned }, key = { it.mixId }) { m ->
                // Item 2: a long press opens the mix's menu.
                var menu by remember { mutableStateOf(false) }
                if (menu) uk.gcartee.encore.app.ui.library.MixMenu(data, m) { menu = false }
                val haptics = uk.gcartee.encore.app.ui.components.rememberHaptics()
                Box {
                    MixTile(m, wide = false, onOpen = { actions.open(Route.Mix(m.mixId)) }, modifier = Modifier.fillMaxWidth(), onHold = { haptics.perform(uk.gcartee.encore.app.ui.components.Haptic.LongPress); menu = true })
                    // Item 3: play from the card.
                    FilledIconButton(
                        onClick = {
                            val ids = runCatching { host.core.mix(m.mixId).songs.map { it.song.id } }.getOrDefault(emptyList())
                            actions.play(ids, 0, StartedFrom.MIX, m.mixId, m.title)
                        },
                        shapes = IconButtonDefaults.shapes(CircleShape, androidx.compose.foundation.shape.RoundedCornerShape(PLAY_PRESSED_RADIUS_DP.dp)),
                        modifier = Modifier.align(Alignment.TopEnd).padding(6.dp).size(44.dp),
                    ) { Icon(Icons.play(), contentDescription = "Play ${m.title}") }
                }
            }
            // Plan section 7: past seasons and years, kept as they were heard.
            item(span = { androidx.compose.foundation.lazy.grid.GridItemSpan(maxLineSpan) }) {
                TimeCapsules(host, data)
            }
            // Board 23: "Your recap" below the grid when there is one (Phase 11).
            item(span = { androidx.compose.foundation.lazy.grid.GridItemSpan(maxLineSpan) }) {
                uk.gcartee.encore.app.ui.recap.RecapYearsSection(host, Modifier.padding(top = Grid.base.dp))
            }
        }
    }
}

/**
 * The time capsules (`time_capsules`): "Summer 2026 Favorites", "Your 2025", in a row.
 * Nothing shows while the history is too short, with learning off and in Guest.
 */
@Composable
private fun TimeCapsules(host: CoreHost, data: HomeData) {
    val actions = LocalAppActions.current
    val type = LocalEncoreType.current
    val changes by host.remoteChanges.collectAsState()
    val capsules by androidx.compose.runtime.produceState(emptyList<MixSummary>(), changes, data.home) {
        value = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
            runCatching { host.core.timeCapsules(uk.gcartee.encore.app.recap.southernHere()) }.getOrDefault(emptyList())
        }
    }
    if (capsules.isEmpty()) return
    Column {
        Text("Time capsules", style = type.sectionHeader, color = MaterialTheme.colorScheme.onSurface, modifier = Modifier.padding(bottom = (Grid.base * 1.5f).dp).semantics { heading() })
        val row = rememberLazyListState()
        LazyRow(state = row, modifier = Modifier.shiftWheelScrolls(row), horizontalArrangement = Arrangement.spacedBy((Grid.base * 2).dp)) {
            items(capsules, key = { it.mixId }) { m ->
                var menu by remember { mutableStateOf(false) }
                if (menu) uk.gcartee.encore.app.ui.library.MixMenu(data, m) { menu = false }
                val haptics = uk.gcartee.encore.app.ui.components.rememberHaptics()
                MixTile(m, wide = false, onOpen = { actions.open(Route.Mix(m.mixId)) }, modifier = Modifier.width(CAPSULE_DP.dp), onHold = { haptics.perform(uk.gcartee.encore.app.ui.components.Haptic.LongPress); menu = true })
            }
        }
    }
}

/**
 * Boards 15, 23 and 38, before there are any mixes: the learning animation, what is
 * happening in one plain sentence, the plays so far on a progress line and Play something
 * (board 15, "Not enough history"). It scrolls, title and all, on small screens.
 */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun MixesLearning(host: CoreHost, plays: Int, needed: Int, onProfile: () -> Unit, contentPadding: PaddingValues) {
    val device = uk.gcartee.encore.app.ui.settings.deviceNoun()
    val type = LocalEncoreType.current
    val actions = LocalAppActions.current
    val scheme = MaterialTheme.colorScheme
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(bottom = contentPadding.calculateBottomPadding() + (Grid.base * 2).dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        PageTitleRow("Mixes", host, onProfile)
        Spacer(Modifier.height((Grid.base * 3).dp))
        LearningOrb(Modifier.size(LEARNING_ORB_DP.dp))
        Spacer(Modifier.height((Grid.base * 3).dp))
        Text("Encore is learning your taste", style = type.collectionTitle.copy(fontSize = LEARNING_TITLE_SP.sp), textAlign = androidx.compose.ui.text.style.TextAlign.Center, modifier = Modifier.padding(horizontal = (Grid.base * 4).dp))
        Spacer(Modifier.height(Grid.base.dp))
        Text(
            "Keep listening and your mixes will appear here. They're made on this $device, from what you play.",
            style = type.body.copy(fontSize = 15.sp, lineHeight = 21.sp),
            color = scheme.onSurfaceVariant,
            textAlign = androidx.compose.ui.text.style.TextAlign.Center,
            modifier = Modifier.padding(horizontal = (Grid.base * 4).dp),
        )
        Spacer(Modifier.height((Grid.base * 3).dp))
        Column(Modifier.padding(horizontal = (Grid.base * 5).dp).fillMaxWidth()) {
            androidx.compose.material3.LinearWavyProgressIndicator(
                progress = { if (needed > 0) (plays.toFloat() / needed).coerceIn(0f, 1f) else 0f },
                modifier = Modifier.fillMaxWidth(),
            )
            Spacer(Modifier.height(Grid.base.dp))
            Text("$plays of $needed plays", style = type.caption, color = scheme.onSurfaceVariant, modifier = Modifier.align(Alignment.CenterHorizontally))
        }
        Spacer(Modifier.height((Grid.base * 3).dp))
        androidx.compose.material3.Button(
            onClick = {
                val ids = runCatching { host.core.songs(SongSort.RECENTLY_ADDED, 0u, PLAY_SOMETHING_SONGS.toUInt()).map { it.id } }.getOrDefault(emptyList())
                if (ids.isNotEmpty()) actions.play(ids, ids.indices.random(), StartedFrom.SONGS, null, "Your library", shuffle = true)
            },
            modifier = Modifier.heightIn(min = 56.dp),
        ) {
            Icon(Icons.shuffle(), contentDescription = null, modifier = Modifier.size(20.dp))
            Spacer(Modifier.width(Grid.base.dp))
            Text("Play something", style = type.sectionHeader.copy(fontSize = 16.sp))
        }
        uk.gcartee.encore.app.ui.library.StartRadioButton(host, Modifier.padding(top = (Grid.base * 1.5f).dp))
    }
}

/** Lets a full-width item ignore [horizontal] of its list's side padding on each side. */
fun Modifier.bleed(horizontal: androidx.compose.ui.unit.Dp): Modifier = this.then(
    Modifier.layout { measurable, constraints ->
        val extra = horizontal.roundToPx()
        val wide = constraints.copy(minWidth = constraints.minWidth + 2 * extra, maxWidth = constraints.maxWidth + 2 * extra)
        val placeable = measurable.measure(wide)
        layout(constraints.maxWidth, placeable.height) { placeable.place(-extra, 0) }
    },
)

// Two columns even with a large display size (the S20 FE at its zoom is about 360 dp wide).
private const val MIX_MIN_DP = 128
private const val LEARNING_ORB_DP = 240
private const val LEARNING_TITLE_SP = 26
private const val PLAY_SOMETHING_SONGS = 300
// Made for you: this many tiles across (the fraction is the next tile's peek), within limits.
private const val MIX_ROW_TILES = 2.35f
private const val MIX_ROW_MIN_DP = 140
private const val MIX_ROW_MAX_DP = 220
private const val MIX_ROW_LABEL_INSET_DP = 4
private const val MIX_ROW_PRESSED_SCALE = 0.96f
// Play buttons on Home and Mixes: round at rest, squarer while pressed.
private const val PLAY_PRESSED_RADIUS_DP = 14
private const val SHELF_TILE_DP = 132
private const val LARGE_TILE_DP = 160
private const val QUICK_PICKS = 6

private val RELEASE_TAG = Regex("""(?:\s*[-–—]\s*|\s*[(\[]\s*)(single|ep)\s*[)\]]?\s*$""", RegexOption.IGNORE_CASE)

/**
 * Splits a trailing release-type tag off an album name: "Title - Single" gives ("Title", "Single").
 * Anything else is left alone, and a name that would end up empty is kept whole.
 */
internal fun releaseTitle(album: String): Pair<String, String?> {
    val m = RELEASE_TAG.find(album) ?: return album to null
    val opener = m.value.trimStart().firstOrNull()
    val closed = m.value.trimEnd().let { it.endsWith(")") || it.endsWith("]") }
    // A bracket tag must be closed, and a dash tag must not be.
    if ((opener == '(' || opener == '[') != closed) return album to null
    val clean = album.substring(0, m.range.first).trim()
    if (clean.isEmpty()) return album to null
    return clean to if (m.groupValues[1].equals("ep", ignoreCase = true)) "EP" else "Single"
}
private const val QUICK_HEIGHT_DP = 60
private const val QUICK_RADIUS_DP = 16
private const val HERO_RADIUS_DP = 28
private const val HERO_ART_DP = 132
private const val HERO_INSET_DP = 12
private const val HERO_PLAY_DP = 52
private const val PRESSED_SCALE = 0.98f
private const val NOTICE_ORB_DP = 72
private const val SMALL_TILE_DP = 96
private const val RING_DP = 6

private const val CAPSULE_DP = 156
