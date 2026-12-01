package uk.gcartee.encore.app.ui.player

import uk.gcartee.encore.app.ui.components.SongName
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandVertically
import androidx.compose.animation.shrinkVertically
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ButtonGroupDefaults
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.FilledTonalIconToggleButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.ToggleButton
import androidx.compose.material3.ToggleButtonDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.rememberScrollState
import uk.gcartee.encore.app.ui.input.HoverTip
import uk.gcartee.encore.app.ui.input.handPointer
import uk.gcartee.encore.app.ui.input.onRightClick
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.playback.PlaybackHub
import uk.gcartee.encore.app.playback.PlayerState
import uk.gcartee.encore.app.ui.components.Artwork
import uk.gcartee.encore.app.ui.components.Haptic
import uk.gcartee.encore.app.ui.components.Icons
import uk.gcartee.encore.app.ui.components.rememberPop
import uk.gcartee.encore.app.ui.components.fadingEdges
import uk.gcartee.encore.app.ui.components.LocalAppActions
import uk.gcartee.encore.app.ui.components.MenuPlace
import uk.gcartee.encore.app.ui.components.SongMenu
import uk.gcartee.encore.app.ui.components.formatDuration
import uk.gcartee.encore.app.ui.components.rememberHaptics
import uk.gcartee.encore.app.ui.nav.Route
import uk.gcartee.encore.app.ui.onboarding.reduceMotion
import uk.gcartee.encore.app.ui.fold.FoldSplit
import uk.gcartee.encore.app.ui.fold.LocalPosture
import uk.gcartee.encore.app.ui.fold.Posture
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.core.ArtworkOf
import uk.gcartee.encore.tokens.EncoreTokens.Grid
import uk.gcartee.encore.tokens.EncoreTokens.Motion.Timing

/** Board 09, item 8: the view shown in place of the artwork. */
enum class PlayerPanel { Artwork, Lyrics, Queue }

/**
 * Board 09, Android: the album's moving field; collapse and More over it; the artwork
 * (swipe to skip, double tap to like, hold for the menu, 88 % while paused); title and
 * artist; like; the wavy scrub bar; the transport row; and Lyrics, Output and Queue as one
 * connected group that swaps the artwork for that view in place. A deliberate swipe down
 * follows the finger and closes past 30 % of the way to the mini player or on a real
 * flick, never while the scrub bar is held (CollapseGesture.kt). Landscape phones put the
 * artwork left and the rest right.
 */
@OptIn(ExperimentalMaterial3ExpressiveApi::class, ExperimentalFoundationApi::class)
@Composable
fun NowPlayingScreen(
    host: CoreHost,
    state: PlayerState,
    onCollapse: () -> Unit,
    onOpen: (Route) -> Unit,
    // Output was tapped; the sheet is EncoreRoot's and is drawn in these colours.
    onOutput: (FieldColours) -> Unit,
    // More > Sleep timer was tapped; the sheet is EncoreRoot's and is drawn in these colours.
    onSleepTimer: (FieldColours) -> Unit = {},
    // Sleep mode (mock-up 45): full screen, big dim lyrics; drawn by EncoreRoot over everything.
    onSleepMode: () -> Unit = {},
    // Where the artwork is on screen, for the morph into the mini player (EncoreRoot), and
    // whether it is the big cover (which shrinks while paused) or the small one over a panel.
    onArtBounds: (androidx.compose.ui.geometry.Rect, Boolean) -> Unit = { _, _ -> },
    // The scrub bar is held: the swipe down to collapse (EncoreRoot) must not start.
    onScrubHeld: (Boolean) -> Unit = {},
) {
    val entry = state.entry ?: return
    val song = entry.song
    val context = LocalContext.current
    val type = LocalEncoreType.current
    val haptics = rememberHaptics()
    val actions = LocalAppActions.current
    val still = reduceMotion()
    val scope = rememberCoroutineScope()
    val colours = rememberFieldColours(host, song.albumId)
    uk.gcartee.encore.app.ui.components.SystemBarIconsFor(colours.base)
    val content = colours.text
    // Encore TV: the lyrics are always beside the cover, so they are the panel it opens on.
    val tv = uk.gcartee.encore.app.ui.tv.LocalTv.current
    // Board 17, "Show lyrics by default".
    var panel by rememberSaveable {
        LyricsPrefs.load(context)
        mutableStateOf(if (tv || LyricsPrefs.choice.value.showByDefault) PlayerPanel.Lyrics else PlayerPanel.Artwork)
    }
    // Board 10, item 8: over the lyrics the controls fade after 4 s with no touch, and the
    // lyrics fill the screen; a tap on empty space brings them back.
    var controlsShown by remember { mutableStateOf(true) }
    var touches by remember { androidx.compose.runtime.mutableIntStateOf(0) }
    var touching by remember { mutableStateOf(false) }
    val explored = rememberTouchExploration()
    var liked by remember(song.id) { mutableStateOf(actions.isLiked(song)) }
    var scrubbing by remember { mutableStateOf<Long?>(null) }
    // The position on frame time, read where it is drawn (the bar, the lyrics).
    val smooth = rememberSmoothPosition(state.positionMs, state.isPlaying, state.durationMs)
    val position: () -> Long = { scrubbing ?: smooth.value }
    var scrubHeld by remember { mutableStateOf(false) }
    var menu by remember { mutableStateOf(false) }
    var moreMenu by remember { mutableStateOf(false) }
    var heart by remember { mutableStateOf(false) }
    var endOfQueue by remember { mutableStateOf(false) }
    val playingFrom by host.playingFrom.collectAsState()
    val remoteDevice by uk.gcartee.encore.app.playback.RemoteControl.device.collectAsState()
    // Mock-up 50, screen 2: a TV has the music (ADR android-0007).
    val tvActive by uk.gcartee.encore.app.playback.tv.TvOutput.active.collectAsState()
    val privateOn by host.privateListening.collectAsState()
    val remoteChanges by host.remoteChanges.collectAsState()
    // Liked from the notification, the car or a watch too (ADR android-0012).
    val likes by host.likesChanged.collectAsState()
    LaunchedEffect(remoteChanges, likes, song.id) { liked = actions.isLiked(song) }
    LaunchedEffect(heart) {
        if (heart) {
            kotlinx.coroutines.delay(HEART_MS)
            heart = false
        }
    }

    fun toggleLike(on: Boolean) {
        if (actions.setLiked(song, on)) {
            liked = on
            haptics.perform(if (on) Haptic.ToggleOn else Haptic.ToggleOff)
        } else {
            haptics.perform(Haptic.Reject)
        }
    }

    // Item 4: More's menu, the same wherever its button is (top bar, a panel's song row, a
    // turned phone's controls): the song's actions plus Private listening. It and the sheets
    // it leads to are drawn in the album's colours, like the page under them.
    val moreSheet: @Composable () -> Unit = {
        FieldSheetTheme(colours) {
            SongMenu(
                song,
                expanded = moreMenu,
                onDismiss = { moreMenu = false },
                place = MenuPlace(
                    chosenBy = entry.chosenBy,
                    extra = listOf(
                        uk.gcartee.encore.app.ui.components.MenuExtra(
                            "Smart shuffle Up Next",
                            destructive = false,
                            icon = { Icons.spark() },
                        ) { actions.smartShuffleUpNext() },
                        uk.gcartee.encore.app.ui.components.MenuExtra(
                            "Sleep mode",
                            destructive = false,
                            icon = { Icons.lyrics() },
                        ) { onSleepMode() },
                        uk.gcartee.encore.app.ui.components.MenuExtra(
                            "Sleep timer",
                            destructive = false,
                            icon = { Icons.sleepTimer() },
                        ) { onSleepTimer(colours) },
                        uk.gcartee.encore.app.ui.components.MenuExtra(
                            if (privateOn) "Turn off Private listening" else "Private listening",
                            destructive = false,
                            icon = { if (privateOn) Icons.visibility() else Icons.visibilityOff() },
                        ) {
                            val on = !privateOn
                            // Never in Guest: leaving Private there would record the guest's plays.
                            if (host.listening.setPrivate(on)) {
                                actions.toaster.show(if (on) "Private listening is on. Nothing is recorded." else "Private listening is off")
                            } else if (host.listening.guestOn.value) {
                                actions.toaster.show("Guest already saves nothing")
                            }
                        },
                    ),
                ),
            )
        }
    }
    // Collapse is round and squeezes to a rounded square under the finger, as More does.
    val collapseShapes = IconButtonDefaults.shapes(RoundedCornerShape(50), RoundedCornerShape(COLLAPSE_PRESSED_DP.dp))

    // Item 1: the swipe down is EncoreRoot's: it drives the morph into the mini player.
    BoxWithConstraints(
        Modifier.fillMaxSize(),
    ) {
        // Landscape (a turned phone, a tablet): artwork left, the rest right.
        val landscape = maxWidth > maxHeight
        // Read here, in the BoxWithConstraints scope itself.
        val shortWindow = maxHeight < LANDSCAPE_TALL_DP.dp
        // A desktop window can be any shape (ADR android-0019). Two columns need room for
        // the transport beside the cover; a short one column scrolls instead of cutting.
        val sideBySide = landscape && maxWidth >= SIDE_BY_SIDE_DP.dp
        val narrowSides = maxWidth < ROOMY_SIDES_DP.dp
        val scrollSide = maxHeight < SCROLL_SIDE_DP.dp
        val squat = !sideBySide && maxHeight < SQUAT_DP.dp
        // The cover gives way first, so play and pause show without scrolling.
        val squatArt = minOf(maxWidth, (maxHeight - SQUAT_REST_DP.dp).coerceAtLeast(SQUAT_ART_MIN_DP.dp))
        val queueList = androidx.compose.foundation.lazy.rememberLazyListState()
        // Boards 29 and 36: a foldable held half open.
        val fold = if (tv) Posture.Flat else LocalPosture.current
        // A phone on its side: nothing scrolls on the controls side, so the top bar's two
        // buttons move into that column and the spacing tightens. Half open, the same.
        val dense = (sideBySide && shortWindow) || fold != Posture.Flat
        AlbumField(colours, Modifier.fillMaxSize())
        // A projector's picture can be cut at its edges: TV keeps a wider margin (overscan).
        val framed = if (fold == Posture.Flat) {
            Modifier.fillMaxSize().safeDrawingPadding().padding(horizontal = if (tv) TV_SIDE_DP.dp else (Grid.base * 3).dp, vertical = if (tv) TV_TOP_DP.dp else 0.dp)
        } else {
            // The two sides keep their own margins, so the split is measured from the edges.
            Modifier.fillMaxSize()
        }
        Column(framed) {
            // Item 1: collapse, "Playing from", More.
            // Board 10: with Lyrics or the Queue open the header is the compact song row below.
            if ((panel == PlayerPanel.Artwork || sideBySide) && !dense) Row(Modifier.fillMaxWidth().padding(vertical = Grid.base.dp), verticalAlignment = Alignment.CenterVertically) {
                HoverTip("Close (Esc)") {
                    FilledTonalIconButton(
                        onClick = onCollapse,
                        shapes = collapseShapes,
                        colors = IconButtonDefaults.filledTonalIconButtonColors(containerColor = content.copy(alpha = 0.16f), contentColor = content),
                    ) { Icon(Icons.collapse(), contentDescription = "Close Now Playing") }
                }
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                    // Phase 8: offline, a small chip says why other songs are passed over.
                    if (!uk.gcartee.encore.app.ui.components.LocalDownloads.current.online) {
                        uk.gcartee.encore.app.ui.components.OfflineChip(content, Modifier.padding(bottom = 2.dp))
                    }
                    if (privateOn) Text("Private listening", style = type.caption, color = content.copy(alpha = 0.8f))
                    playingFrom?.let {
                        Text("Playing from", style = type.caption, color = content.copy(alpha = 0.72f))
                        Text(it, style = type.buttonLabelSelected, color = content, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
                Box {
                    MoreButton(moreMenu, content) { moreMenu = true }
                    // Item 4: the artwork's menu plus Sleep timer and Private listening.
                    moreSheet()
                }
            }
            // Mock-up 50, screen 2: "Playing on <TV>" under the top bar; a tap opens Play on.
            tvActive?.let { t -> if (!dense) TvBand(t, content, onOpen = { onOutput(colours) }, Modifier.padding(bottom = Grid.base.dp)) }
            val artArea: @Composable (Modifier) -> Unit = { m ->
                AnimatedContent(
                    targetState = panel,
                    transitionSpec = { fadeIn(tween(if (still) Timing.reduceMotionCrossfadeMs else 250)) togetherWith fadeOut(tween(if (still) Timing.reduceMotionCrossfadeMs else 200)) },
                    label = "panel",
                    modifier = m,
                ) { p ->
                    when (p) {
                        PlayerPanel.Artwork -> ArtworkArea(host, state, liked, heart, endOfQueue, onArtBounds = { onArtBounds(it, true) }, onLike = {
                            // Double tap likes with a heart pop.
                            if (!liked) toggleLike(true) else haptics.perform(Haptic.Confirm)
                            heart = true
                        }, onMenu = { menu = true }, onEnd = { endOfQueue = it })
                        PlayerPanel.Lyrics -> LyricsPanel(host, song, state.positionMs, state.isPlaying, state.durationMs, { scrubbing }, content, onSeek = { PlaybackHub.seekAndPlay(context, it) }, modifier = Modifier.fillMaxSize().fadingEdges())
                        PlayerPanel.Queue -> remoteDevice?.let { d -> RemoteQueuePanel(host, d, content, Modifier.fillMaxSize().fadingEdges()) }
                            ?: QueuePanel(host, content, onPlayer = { panel = PlayerPanel.Artwork }, modifier = Modifier.fillMaxSize().fadingEdges(), onColour = colours.base, listState = queueList)
                    }
                }
                Box { FieldSheetTheme(colours) { SongMenu(song, expanded = menu, onDismiss = { menu = false }, place = MenuPlace(chosenBy = entry.chosenBy)) } }
            }
            val controls: @Composable (Boolean, TransportSize) -> Unit = { compact, transport ->
                Column {
                    if (dense) {
                        // Collapse and More, at the top of the controls instead of a top bar.
                        Row(Modifier.fillMaxWidth().padding(bottom = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                            FilledTonalIconButton(
                                onClick = onCollapse,
                                shapes = collapseShapes,
                                colors = IconButtonDefaults.filledTonalIconButtonColors(containerColor = content.copy(alpha = 0.16f), contentColor = content),
                            ) { Icon(Icons.collapse(), contentDescription = "Close Now Playing") }
                            Spacer(Modifier.weight(1f))
                            Box {
                                MoreButton(moreMenu, content) { moreMenu = true }
                                moreSheet()
                            }
                        }
                    }
                    if (!compact) Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            // Item 3: title opens the album, artist the artist, both collapsing first.
                            // A long name scrolls in place (SongName); the layout never moves.
                            SongName(
                                song.title,
                                style = if (dense) type.nowPlayingTitle.copy(fontSize = DENSE_TITLE_SP.sp, lineHeight = (DENSE_TITLE_SP + 4).sp) else type.nowPlayingTitle,
                                color = content,
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .semantics { heading() }
                                    .handPointer()
                                    .clickable(enabled = song.albumId != null) {
                                        onCollapse()
                                        song.albumId?.let { onOpen(Route.Album(it)) }
                                    },
                            )
                            SongName(
                                listOfNotNull(song.artist, song.albumTitle).joinToString(" · "),
                                style = type.nowPlayingSubtitle,
                                color = colours.secondary,
                                modifier = Modifier.fillMaxWidth().handPointer().clickable {
                                    onCollapse()
                                    actions.goToArtist(song)
                                },
                            )
                        }
                        // Item 4: like; also the "love" signal. Board 35: off it is round and
                        // tonal, on it turns squarer and fills, and the heart pops 1 -> 1.25 -> 1.
                        val heart = rememberPop(liked)
                        FilledTonalIconToggleButton(
                            checked = liked,
                            onCheckedChange = ::toggleLike,
                            shapes = IconButtonDefaults.toggleableShapes(
                                shape = androidx.compose.foundation.shape.RoundedCornerShape(50),
                                pressedShape = androidx.compose.foundation.shape.RoundedCornerShape(14.dp),
                                checkedShape = androidx.compose.foundation.shape.RoundedCornerShape(18.dp),
                            ),
                            colors = IconButtonDefaults.filledTonalIconToggleButtonColors(
                                containerColor = content.copy(alpha = 0.16f),
                                contentColor = content,
                                checkedContainerColor = content,
                                checkedContentColor = colours.base,
                            ),
                            modifier = Modifier.size(if (dense) 48.dp else 56.dp).semantics { stateDescription = if (liked) "Liked" else "Not liked" },
                        ) { Icon(Icons.favorite(liked), contentDescription = "Like", modifier = Modifier.graphicsLayer { scaleX = heart; scaleY = heart }) }
                    }
                    if (endOfQueue) Text("End of queue", style = type.caption, color = content.copy(alpha = 0.8f))
                    Spacer(Modifier.height(Grid.base.dp))
                    // Item 5.
                    ScrubBar(
                        smooth = { smooth.value },
                        positionMs = state.positionMs,
                        durationMs = state.durationMs,
                        playing = state.isPlaying,
                        colour = content,
                        onSeek = { PlaybackHub.seekTo(context, it) },
                        onScrub = { scrubbing = it },
                        onHeld = { scrubHeld = it; onScrubHeld(it) },
                        buffering = state.buffering,
                    )
                    var remaining by rememberSaveable { mutableStateOf(false) }
                    val pos = scrubbing ?: state.positionMs
                    if (!compact) Row(Modifier.fillMaxWidth()) {
                        Text(formatDuration(pos), style = type.caption, color = colours.secondary)
                        Spacer(Modifier.weight(1f))
                        Text(
                            if (remaining) "-" + formatDuration(state.durationMs - pos) else formatDuration(state.durationMs),
                            style = type.caption,
                            color = colours.secondary,
                            modifier = Modifier.handPointer().clickable { remaining = !remaining },
                        )
                    }
                    Spacer(Modifier.height(if (dense) Grid.base.dp else (Grid.base * 2).dp))
                    // Item 6: three separate buttons 8 dp apart, centred.
                    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                        TransportRow(
                            playing = state.isPlaying,
                            loading = state.buffering,
                            onPrevious = { PlaybackHub.previous(context) },
                            onToggle = { PlaybackHub.togglePlay(context) },
                            onNext = { PlaybackHub.next(context) },
                            onScan = { forward, active -> if (active) PlaybackHub.startScan(context, forward) else PlaybackHub.stopScan(context) },
                            container = content,
                            onContainer = colours.base,
                            size = transport,
                        )
                    }
                    // Board 12: while another device plays, its capsule and volume.
                    remoteDevice?.let { d ->
                        Spacer(Modifier.height(if (dense) Grid.base.dp else (Grid.base * 1.5f).dp))
                        RemoteCapsule(d, content)
                    }
                    // Mock-up 50, screen 2: the TV's volume under the controls (and the band, on
                    // a phone on its side, where there is no top bar).
                    tvActive?.let { t ->
                        Spacer(Modifier.height(if (dense) Grid.base.dp else (Grid.base * 1.5f).dp))
                        if (dense) TvBand(t, content, onOpen = { onOutput(colours) }, Modifier.padding(bottom = 4.dp))
                        TvVolume(t, content)
                        if (!dense && t.kind == uk.gcartee.encore.app.playback.tv.TvKind.ROKU) TvActions(content)
                    }
                    Spacer(Modifier.height(if (dense) (Grid.base * 1.5f).dp else (Grid.base * 3).dp))
                    // Item 8: Lyrics, Output and Queue, one connected group. With large text, or
                    // a column too narrow for both (a TV), the icons make way, so each word
                    // stays whole on one line.
                    val largeText = androidx.compose.ui.platform.LocalDensity.current.fontScale > LARGE_TEXT_SCALE
                    BoxWithConstraints(Modifier.fillMaxWidth()) {
                    val tight = largeText || maxWidth < GROUP_WITH_ICONS_DP.dp
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(ButtonGroupDefaults.ConnectedSpaceBetween)) {
                        listOf(PlayerPanel.Lyrics to "Lyrics", null to "Output", PlayerPanel.Queue to "Queue").forEachIndexed { i, (p, label) ->
                            val checked = p != null && panel == p
                            ToggleButton(
                                checked = checked,
                                onCheckedChange = {
                                    haptics.perform(Haptic.Tick)
                                    if (p == null) onOutput(colours) else panel = if (panel == p) PlayerPanel.Artwork else p
                                },
                                shapes = when (i) {
                                    0 -> ButtonGroupDefaults.connectedLeadingButtonShapes()
                                    2 -> ButtonGroupDefaults.connectedTrailingButtonShapes()
                                    else -> ButtonGroupDefaults.connectedMiddleButtonShapes()
                                },
                                colors = ToggleButtonDefaults.colors(
                                    containerColor = content.copy(alpha = 0.12f),
                                    contentColor = content,
                                    checkedContainerColor = content.copy(alpha = 0.3f),
                                    checkedContentColor = content,
                                ),
                                contentPadding = if (tight) androidx.compose.foundation.layout.PaddingValues(horizontal = 4.dp) else androidx.compose.material3.ButtonDefaults.ContentPadding,
                                modifier = Modifier.weight(1f),
                            ) {
                                if (!tight) {
                                    Icon(
                                        when (i) {
                                            0 -> Icons.lyrics()
                                            1 -> Icons.output()
                                            else -> Icons.queue()
                                        },
                                        contentDescription = null,
                                        modifier = Modifier.size(18.dp),
                                    )
                                    Spacer(Modifier.size(6.dp))
                                }
                                Text(label, style = type.buttonLabel, maxLines = 1, softWrap = false, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
                            }
                        }
                    }
                    }
                    Spacer(Modifier.height(if (dense) 0.dp else (Grid.base * 2).dp))
                }
            }
            if (tv) {
                // Mock-up 45, board 2: cover and controls on the left, the lyrics (or the
                // queue) on the right. The cover takes the height the controls leave.
                Row(Modifier.fillMaxSize(), horizontalArrangement = Arrangement.spacedBy(TV_GAP_DP.dp)) {
                    Column(Modifier.weight(TV_LEFT).fillMaxSize()) {
                        Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                            Artwork(ArtworkOf.SONG, song.id, TV_ART_DP.dp, Modifier.aspectRatio(1f, matchHeightConstraintsFirst = true), cornerRadius = 20.dp)
                        }
                        Spacer(Modifier.height(Grid.base.dp))
                        controls(false, TransportSize.Medium)
                        androidx.compose.material3.FilledTonalButton(
                            onClick = onSleepMode,
                            colors = androidx.compose.material3.ButtonDefaults.filledTonalButtonColors(containerColor = content.copy(alpha = 0.16f), contentColor = content),
                            modifier = Modifier.align(Alignment.CenterHorizontally),
                        ) {
                            Icon(Icons.sleepTimer(), contentDescription = null, modifier = Modifier.size(18.dp))
                            Spacer(Modifier.size(8.dp))
                            Text("Sleep mode", style = type.buttonLabel)
                        }
                    }
                    Box(Modifier.weight(1f - TV_LEFT).fillMaxSize().fadingEdges()) {
                        when (panel) {
                            PlayerPanel.Queue -> remoteDevice?.let { d -> RemoteQueuePanel(host, d, content, Modifier.fillMaxSize()) } ?: QueuePanel(host, content, onPlayer = { panel = PlayerPanel.Lyrics }, modifier = Modifier.fillMaxSize(), onColour = colours.base, listState = queueList)
                            else -> LyricsPanel(host, song, state.positionMs, state.isPlaying, state.durationMs, { scrubbing }, content, onSeek = { PlaybackHub.seekAndPlay(context, it) }, modifier = Modifier.fillMaxSize())
                        }
                    }
                }
            } else if (fold != Posture.Flat) {
                // Tabletop: artwork and lyrics above the hinge, controls below. Book: the
                // artwork (or lyrics, or the queue) one side, the controls the other. Nothing
                // crosses the hinge.
                val margin = Modifier.fillMaxSize().safeDrawingPadding().padding(horizontal = (Grid.base * 3).dp)
                FoldSplit(
                    fold,
                    Modifier.fillMaxSize(),
                    first = {
                        Row(margin.testTag("fold-content"), horizontalArrangement = Arrangement.spacedBy((Grid.base * 3).dp)) {
                            artArea(Modifier.weight(1f).fillMaxSize().padding(vertical = Grid.base.dp))
                            if (fold is Posture.Tabletop && panel == PlayerPanel.Artwork && song.hasLyrics) {
                                LyricsPanel(host, song, state.positionMs, state.isPlaying, state.durationMs, { scrubbing }, content, onSeek = { PlaybackHub.seekAndPlay(context, it) }, modifier = Modifier.weight(1f).fillMaxSize().fadingEdges())
                            }
                        }
                    },
                    second = {
                        Box(margin.verticalScroll(rememberScrollState()).testTag("fold-controls"), contentAlignment = Alignment.Center) {
                            controls(false, TransportSize.Medium)
                        }
                    },
                )
            } else if (sideBySide) {
                // The controls side is fixed: it fits (the medium transport on a short window),
                // so only the artwork's swipe, the lyrics and the queue move. A window too
                // short for it scrolls it.
                Row(Modifier.fillMaxSize(), horizontalArrangement = Arrangement.spacedBy((Grid.base * 3).dp)) {
                    artArea(Modifier.weight(1f).fillMaxSize().padding(vertical = if (dense) Grid.base.dp else 0.dp))
                    Box(Modifier.weight(1f).fillMaxSize(), contentAlignment = Alignment.Center) {
                        val side = rememberScrollState()
                        Box(Modifier.widthIn(max = CONTROLS_MAX_DP.dp).testTag("now-playing-controls").let { if (scrollSide) it.verticalScroll(side) else it }) {
                            controls(false, if (shortWindow || narrowSides) TransportSize.Medium else TransportSize.Large)
                        }
                    }
                }
            } else if (panel != PlayerPanel.Artwork) {
                LaunchedEffect(panel) { controlsShown = true }
                val idle = panel == PlayerPanel.Lyrics && !touching && scrubbing == null && !moreMenu && !explored && state.isPlaying
                LaunchedEffect(idle, touches, controlsShown) {
                    if (idle && controlsShown) {
                        kotlinx.coroutines.delay(CONTROLS_IDLE_MS)
                        controlsShown = false
                    }
                }
                // Board 10, item 1: art and title stay pinned so the song is always known; a
                // tap returns to the artwork. Item 8: the controls, compact.
                Row(Modifier.fillMaxWidth().padding(vertical = Grid.base.dp), verticalAlignment = Alignment.CenterVertically) {
                    Row(
                        Modifier.weight(1f).clickable(onClickLabel = "Show artwork") { panel = PlayerPanel.Artwork },
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Artwork(ArtworkOf.SONG, song.id, COMPACT_ART_DP.dp, Modifier.size(COMPACT_ART_DP.dp).onGloballyPositioned { onArtBounds(it.boundsInRoot(), false) }, cornerRadius = 12.dp)
                        Spacer(Modifier.size((Grid.base * 1.5f).dp))
                        Column(Modifier.weight(1f)) {
                            SongName(song.title, Modifier.fillMaxWidth(), style = type.songRowTitle.copy(fontSize = type.nowPlayingSubtitle.fontSize), color = content)
                            SongName(song.artist, Modifier.fillMaxWidth(), style = type.body, color = colours.secondary)
                        }
                    }
                    Box {
                        MoreButton(moreMenu, content) { moreMenu = true }
                        moreSheet()
                    }
                }
                // Lyrics and the Queue sit straight on the field, fading at their edges.
                // Any finger on the lyrics or the controls starts the 4 s again.
                val watchTouches = Modifier.pointerInput(Unit) {
                    awaitPointerEventScope {
                        while (true) {
                            val event = awaitPointerEvent(PointerEventPass.Initial)
                            val down = event.changes.any { it.pressed }
                            if (down != touching) {
                                touching = down
                                touches++
                            }
                        }
                    }
                }
                Box(Modifier.weight(1f).align(Alignment.CenterHorizontally).widthIn(max = PANEL_MAX_DP.dp).fillMaxWidth().then(watchTouches).fadingEdges()) {
                    when (panel) {
                        PlayerPanel.Lyrics -> LyricsPanel(host, song, state.positionMs, state.isPlaying, state.durationMs, { scrubbing }, content, onSeek = { PlaybackHub.seekAndPlay(context, it) }, modifier = Modifier.fillMaxSize(), onEmptyTap = { controlsShown = true })
                        else -> remoteDevice?.let { d -> RemoteQueuePanel(host, d, content, Modifier.fillMaxSize()) } ?: QueuePanel(host, content, onPlayer = { panel = PlayerPanel.Artwork }, modifier = Modifier.fillMaxSize(), onColour = colours.base, listState = queueList)
                    }
                }
                AnimatedVisibility(
                    // A squat window has no room for both the queue and the controls.
                    (controlsShown || panel != PlayerPanel.Lyrics) && !(squat && panel == PlayerPanel.Queue),
                    modifier = Modifier.align(Alignment.CenterHorizontally).widthIn(max = CONTROLS_MAX_DP.dp),
                    enter = if (still) fadeIn(tween(Timing.reduceMotionCrossfadeMs)) else expandVertically(tween(CONTROLS_MOVE_MS)) + fadeIn(tween(CONTROLS_MOVE_MS)),
                    exit = if (still) fadeOut(tween(Timing.reduceMotionCrossfadeMs)) else shrinkVertically(tween(CONTROLS_MOVE_MS)) + fadeOut(tween(CONTROLS_MOVE_MS)),
                ) {
                    Box(watchTouches) { controls(true, TransportSize.Medium) }
                }
            } else if (squat) {
                Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).testTag("now-playing-controls"), horizontalAlignment = Alignment.CenterHorizontally) {
                    artArea(Modifier.fillMaxWidth().height(squatArt))
                    Box(Modifier.widthIn(max = CONTROLS_MAX_DP.dp)) { controls(false, TransportSize.Medium) }
                }
            } else {
                artArea(Modifier.weight(1f).fillMaxWidth())
                Box(Modifier.align(Alignment.CenterHorizontally).widthIn(max = CONTROLS_MAX_DP.dp).testTag("now-playing-controls")) { controls(false, TransportSize.Large) }
            }
        }
    }
}

/** Item 2: the artwork, which swipes to skip (board 42), double-taps to like, holds for the menu. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun ArtworkArea(
    host: CoreHost,
    state: PlayerState,
    liked: Boolean,
    heart: Boolean,
    endOfQueue: Boolean,
    onLike: () -> Unit,
    onMenu: () -> Unit,
    onEnd: (Boolean) -> Unit,
    onArtBounds: (androidx.compose.ui.geometry.Rect) -> Unit = {},
) {
    val context = LocalContext.current
    val haptics = rememberHaptics()
    val still = reduceMotion()
    val scale by animateFloatAsState(if (state.isPlaying || still) 1f else PAUSED_SCALE, androidx.compose.animation.core.spring(dampingRatio = ART_DAMPING, stiffness = androidx.compose.animation.core.Spring.StiffnessMediumLow), label = "art")
    BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        // As big as the smaller side of the space (landscape is height-bound), never more
        // than the board's 420 dp, so it never runs under the header or off the screen.
        val side = minOf(maxWidth, maxHeight, ART_MAX_DP.dp)
        SkipSwipe(
            host,
            current = state.entry,
            onNext = { PlaybackHub.swipeNext(context) },
            onPrevious = { PlaybackHub.swipePrevious(context) },
            onEndOfQueue = onEnd,
            modifier = Modifier.size(side).testTag("now-playing-art"),
        ) { entry, slot ->
            val id = entry?.song?.id ?: return@SkipSwipe
            Box(
                Modifier
                    .size(side)
                    .let { m -> if (slot == Slot.Current) m.onGloballyPositioned { onArtBounds(it.boundsInRoot()) } else m }
                    .graphicsLayer {
                        val s = if (slot == Slot.Current) scale else 1f
                        scaleX = s
                        scaleY = s
                        // Clipped here too, so a swipe's scale and fade keep the corners.
                        shape = androidx.compose.foundation.shape.RoundedCornerShape(ART_RADIUS_DP.dp)
                        clip = true
                    }
                    .onRightClick(onMenu)
                    .combinedClickable(
                        // The owner: a tap on the cover plays or pauses, like the button; the
                        // cover shrinks to 88 % paused and grows back playing (item 2).
                        onClick = {
                            haptics.perform(Haptic.Transport)
                            PlaybackHub.togglePlay(context)
                        },
                        onClickLabel = if (state.isPlaying || state.buffering) "Pause" else "Play",
                        onDoubleClick = onLike,
                        onLongClick = {
                            haptics.perform(Haptic.LongPress)
                            onMenu()
                        },
                        onLongClickLabel = "More options",
                    )
                    // TalkBack names the cover; tapping it plays or pauses (release pass,
                    // 27 November 2026: it was read as "unlabelled").
                    .semantics { contentDescription = "Cover of ${entry?.song?.title.orEmpty()}" },
            ) {
                Artwork(ArtworkOf.SONG, id, side, Modifier.fillMaxSize(), cornerRadius = ART_RADIUS_DP.dp)
            }
        }
        androidx.compose.animation.AnimatedVisibility(heart, enter = scaleIn(spring()) + fadeIn(), exit = scaleOut() + fadeOut()) {
            Icon(Icons.favorite(true), contentDescription = null, tint = Color.White, modifier = Modifier.size(96.dp))
        }
    }
}

private const val PAUSED_SCALE = 0.88f
/** The paused artwork's scale, for the morph into the mini player (EncoreRoot). */
internal const val ART_PAUSED_SCALE = PAUSED_SCALE
private const val ART_DAMPING = 0.7f
private const val COMPACT_ART_DP = 52

/**
 * More, on the field: round at rest, it squeezes when pressed and stays a squircle while
 * its sheet is open (board 35's toggle rule), so it is clear what opened the sheet.
 */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun MoreButton(open: Boolean, content: Color, onOpen: () -> Unit) {
    androidx.compose.material3.FilledTonalIconToggleButton(
        checked = open,
        onCheckedChange = { onOpen() },
        shapes = IconButtonDefaults.toggleableShapes(
            shape = androidx.compose.foundation.shape.RoundedCornerShape(50),
            pressedShape = androidx.compose.foundation.shape.RoundedCornerShape(12.dp),
            checkedShape = androidx.compose.foundation.shape.RoundedCornerShape(16.dp),
        ),
        colors = IconButtonDefaults.filledTonalIconToggleButtonColors(
            containerColor = content.copy(alpha = 0.16f),
            contentColor = content,
            checkedContainerColor = content.copy(alpha = 0.30f),
            checkedContentColor = content,
        ),
        modifier = Modifier.testTag("now-playing-more"),
    ) { Icon(Icons.more(), contentDescription = "More") }
}
private const val ART_MAX_DP = 420
private const val LANDSCAPE_TALL_DP = 520
// Desktop windows (ADR android-0019).
private const val SIDE_BY_SIDE_DP = 600
private const val ROOMY_SIDES_DP = 700
private const val SCROLL_SIDE_DP = 440
private const val SQUAT_DP = 560
private const val SQUAT_REST_DP = 340
private const val SQUAT_ART_MIN_DP = 96
private const val CONTROLS_MAX_DP = 640
private const val PANEL_MAX_DP = 760

// Encore TV's Now Playing (mock-up 45): the margins Android TV keeps clear of the picture's
// edges, and the split between the cover's side and the lyrics.
private const val TV_SIDE_DP = 48
private const val TV_TOP_DP = 12
private const val TV_GAP_DP = 40
private const val TV_LEFT = 0.4f
private const val TV_ART_DP = 320
/** Narrower than this, three buttons with icons would cut their words. */
private const val GROUP_WITH_ICONS_DP = 344
private const val DENSE_TITLE_SP = 22
private const val ART_RADIUS_DP = 28
private const val COLLAPSE_PRESSED_DP = 12
private const val HEART_MS = 700L

/** A screen reader is exploring by touch: controls never fade away from under it. */
@Composable
private fun rememberTouchExploration(): Boolean {
    val context = LocalContext.current
    val manager = remember { context.getSystemService(android.view.accessibility.AccessibilityManager::class.java) }
    var on by remember { mutableStateOf(manager?.isTouchExplorationEnabled == true) }
    androidx.compose.runtime.DisposableEffect(manager) {
        val listener = android.view.accessibility.AccessibilityManager.TouchExplorationStateChangeListener { on = it }
        manager?.addTouchExplorationStateChangeListener(listener)
        onDispose { manager?.removeTouchExplorationStateChangeListener(listener) }
    }
    return on
}

private const val CONTROLS_IDLE_MS = 4_000L
private const val CONTROLS_MOVE_MS = 300

/** Above this font size, the group under the transport shows its words without icons. */
private const val LARGE_TEXT_SCALE = 1.3f
