package uk.gcartee.encore.app.ui

import uk.gcartee.encore.app.ui.components.EncoreSheet
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.foundation.layout.heightIn
import androidx.activity.compose.BackHandler
import androidx.activity.compose.PredictiveBackHandler
import uk.gcartee.encore.app.ui.drag.DragController
import uk.gcartee.encore.app.ui.drag.DragOverlay
import uk.gcartee.encore.app.ui.drag.DropDialogs
import uk.gcartee.encore.app.ui.drag.DropPlace
import uk.gcartee.encore.app.ui.drag.DropRunner
import uk.gcartee.encore.app.ui.drag.DropTargets
import uk.gcartee.encore.app.ui.drag.LocalDrag
import uk.gcartee.encore.app.ui.drag.NOW_PLAYING_LAYER
import uk.gcartee.encore.app.ui.drag.Resolved
import uk.gcartee.encore.app.ui.drag.dragRoot
import uk.gcartee.encore.app.ui.drag.dragging
import uk.gcartee.encore.app.ui.drag.dropZone
import uk.gcartee.encore.app.ui.fold.FoldSplit
import uk.gcartee.encore.app.ui.fold.LocalPosture
import uk.gcartee.encore.app.ui.fold.Posture
import uk.gcartee.encore.app.ui.fold.rememberPosture
import uk.gcartee.encore.app.ui.input.Shortcut
import uk.gcartee.encore.app.ui.input.LocalShortcuts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.focusGroup
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars

import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationRail
import androidx.compose.material3.NavigationRailItem
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import uk.gcartee.encore.app.MainActivity
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.playback.PlaybackHub
import uk.gcartee.encore.app.playback.PlayerState
import uk.gcartee.encore.app.ui.components.AppActions
import uk.gcartee.encore.app.ui.components.Haptic
import uk.gcartee.encore.app.ui.components.Icons
import uk.gcartee.encore.app.ui.components.LocalAppActions
import uk.gcartee.encore.app.ui.components.LocalToaster
import uk.gcartee.encore.app.ui.components.Toaster
import uk.gcartee.encore.app.ui.components.rememberHaptics
import uk.gcartee.encore.app.ui.components.topBarsPadding
import uk.gcartee.encore.app.ui.components.windowTopPadding
import uk.gcartee.encore.app.ui.home.HomeData
import uk.gcartee.encore.app.ui.home.HomeScreen
import uk.gcartee.encore.app.ui.home.MixesScreen
import uk.gcartee.encore.app.ui.library.AlbumScreen
import uk.gcartee.encore.app.ui.library.ArtistScreen
import uk.gcartee.encore.app.ui.library.LibraryScreen
import uk.gcartee.encore.app.ui.library.MixScreen
import uk.gcartee.encore.app.ui.library.PlaylistScreen
import uk.gcartee.encore.app.ui.nav.Route
import uk.gcartee.encore.app.ui.nav.Tab
import uk.gcartee.encore.app.ui.nav.rememberNavigator
import uk.gcartee.encore.app.ui.onboarding.ChooseLibraries
import uk.gcartee.encore.app.ui.onboarding.ConnectScreen
import uk.gcartee.encore.app.ui.onboarding.WelcomeScreen
import uk.gcartee.encore.app.ui.onboarding.reduceMotion
import uk.gcartee.encore.app.ui.player.ART_PAUSED_SCALE
import uk.gcartee.encore.app.ui.player.COLLAPSE_MIN_WAY_DP
import uk.gcartee.encore.app.ui.player.ContinueBanner
import uk.gcartee.encore.app.ui.player.MINI_ART_RADIUS_DP
import uk.gcartee.encore.app.ui.player.MiniPlayer
import uk.gcartee.encore.app.ui.player.NowPlayingScreen
import uk.gcartee.encore.app.ui.player.OutputSheet
import uk.gcartee.encore.app.ui.player.collapseCloses
import uk.gcartee.encore.app.ui.player.detectCollapseDrag
import uk.gcartee.encore.app.ui.profile.ProfilePicker
import uk.gcartee.encore.app.ui.profile.ProfileSheet
import uk.gcartee.encore.app.ui.profile.ProfileShortcuts
import uk.gcartee.encore.app.ui.profile.ProfileSwitcher
import uk.gcartee.encore.app.ui.profile.SwitchRequest
import uk.gcartee.encore.app.ui.search.SearchScreen
import uk.gcartee.encore.app.ui.settings.SettingsScreen
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.core.EventKind
import uk.gcartee.encore.core.OutputDevice
import uk.gcartee.encore.tokens.EncoreTokens.Breakpoints
import uk.gcartee.encore.tokens.EncoreTokens.Color.Accents.Amber
import uk.gcartee.encore.tokens.EncoreTokens.Grid
import uk.gcartee.encore.tokens.EncoreTokens.Motion.Timing
import uk.gcartee.encore.tokens.EncoreTokens.Radius

/** First launch: Welcome, then Connect; later launches go straight to the library. */
@Composable
fun EncoreRoot(host: CoreHost) {
    // Clear behind gestures, the system's scrim behind buttons, on every screen.
    uk.gcartee.encore.app.ui.components.NavigationBarForNavigationMode()
    val open by host.profileOpen.collectAsState()
    val snackbar = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()
    val toaster = remember { Toaster(snackbar, scope) }
    // Profiles on this device with none open (the last is locked, or the open one was
    // removed): "Who's listening?" instead of Welcome.
    val known = remember(open) {
        !open && runCatching { host.core.profiles().isNotEmpty() || host.core.pendingProfileDeletes().isNotEmpty() }.getOrDefault(false)
    }
    var adding by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(open) {
        if (open) {
            adding = false
        } else {
            // A removed or deleted profile leaves the app icon's shortcuts.
            kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
                runCatching { ProfileShortcuts.update(host.context, host.core.profiles()) }
            }
        }
    }
    val choosing by host.chooseLibraries.collectAsState()
    CompositionLocalProvider(LocalToaster provides toaster) {
        val source = choosing
        when {
            open && source != null -> {
                val finish = {
                    host.chooseLibraries.value = null
                    host.sync.syncAfterChange()
                }
                BackHandler { finish() }
                ChooseLibraries(host, source, onDone = { finish() })
            }
            open -> Shell(host, toaster)
            known && adding -> {
                BackHandler { adding = false }
                ConnectScreen(host, step = 1, steps = 1, onBack = { adding = false }, onSignedIn = { host.signedInFromSetup(it) })
            }
            known -> ProfilePicker(host, onAddAccount = { adding = true })
            else -> Onboarding(host)
        }
    }
}

@Composable
private fun Onboarding(host: CoreHost) {
    var step by rememberSaveable { mutableStateOf(1) }
    val still = reduceMotion()
    BackHandler(enabled = step > 1) { step-- }
    AnimatedContent(
        targetState = step,
        transitionSpec = {
            // Board 22, item 3: a push, shared-axis on Android; a cross-fade with Reduce Motion.
            if (still) fadeIn(tween(Timing.reduceMotionCrossfadeMs)) togetherWith fadeOut(tween(Timing.reduceMotionCrossfadeMs))
            else {
                val forward = targetState > initialState
                (slideInHorizontally { w -> if (forward) w / 4 else -w / 4 } + fadeIn()) togetherWith
                    (slideOutHorizontally { w -> if (forward) -w / 4 else w / 4 } + fadeOut())
            }
        },
        label = "onboarding",
    ) { s ->
        when (s) {
            1 -> WelcomeScreen(onGetStarted = { step = 2 }, onExistingProfile = { step = 2 })
            else -> ConnectScreen(host, step = 2, steps = 2, onBack = { step = 1 }, onSignedIn = { host.signedInFromSetup(it) }, offerDeviceMusic = true)
        }
    }
}

@OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)
@Composable
private fun Shell(host: CoreHost, toaster: Toaster) {
    val context = LocalContext.current
    val type = LocalEncoreType.current
    val haptics = rememberHaptics()
    val nav = rememberNavigator()
    val playerHere by PlaybackHub.state.collectAsState(PlayerState())
    // Board 12: while another device is controlled from here, the mini player and Now
    // Playing show that device's song and state (RemoteControl), Spotify-style.
    androidx.compose.runtime.LaunchedEffect(host) { uk.gcartee.encore.app.playback.RemoteControl.bind(host) }
    val playerThere by uk.gcartee.encore.app.playback.RemoteControl.state.collectAsState(null)
    val player = playerThere ?: playerHere
    var nowPlaying by rememberSaveable { mutableStateOf(false) }
    // Where the mini player is and how big the screen is, for the morph between them.
    var miniBar by remember { mutableStateOf<androidx.compose.ui.geometry.Rect?>(null) }
    var miniArt by remember { mutableStateOf<androidx.compose.ui.geometry.Rect?>(null) }
    // Where Now Playing's artwork is: the big cover, or the small one over Lyrics and the
    // Queue. The big one is kept for the next opening, which always starts on it.
    var nowArt by remember { mutableStateOf<ArtSpot?>(null) }
    var bigArt by remember { mutableStateOf<ArtSpot?>(null) }
    // The mini player and navigation bar's height: pages pad by it, toasts sit above it.
    var miniHeight by remember { mutableIntStateOf(0) }
    var screen by remember { mutableStateOf(androidx.compose.ui.unit.IntSize.Zero) }
    // 1 is Now Playing open, 0 is closed into the bar; a swipe down drives it directly.
    val expand = remember { androidx.compose.animation.core.Animatable(0f) }
    // The bar's bounce once it has taken Now Playing in.
    val pulse = remember { androidx.compose.animation.core.Animatable(0f) }
    var releasing by remember { mutableStateOf(false) }
    var scrubHeld by remember { mutableStateOf(false) }
    val morphScope = rememberCoroutineScope()
    val density = LocalDensity.current
    var profiles by remember { mutableStateOf(false) }
    // The Play on sheet is open, in the colours of the Now Playing page that opened it.
    var output by remember { mutableStateOf<uk.gcartee.encore.app.ui.player.FieldColours?>(null) }
    // The sleep timer sheet is open (Now Playing's More, Settings, the notification); the
    // tint is the album's colours when More opened it, none otherwise.
    var sleepSheet by remember { mutableStateOf(false) }
    var sleepTint by remember { mutableStateOf<uk.gcartee.encore.app.ui.player.FieldColours?>(null) }
    // Sleep mode (mock-up 45): over everything, until Back, its own button or a swipe down.
    var sleepMode by rememberSaveable { mutableStateOf(false) }
    // Phase 11: the year recap's story (board 39), over everything; 0 when closed.
    var recapYear by rememberSaveable { mutableIntStateOf(0) }
    val nowPlayingState = androidx.compose.runtime.saveable.rememberSaveableStateHolder()
    // Encore TV: a projector's picture can be cut at its edges, so pages keep clear of them.
    val tv = uk.gcartee.encore.app.ui.tv.LocalTv.current
    var addingAccount by rememberSaveable { mutableStateOf(false) }
    var addingServer by rememberSaveable { mutableStateOf(false) }
    // Board 14: the profile asked for by the held avatar or an app-icon shortcut.
    var switchTo by remember { mutableStateOf<uk.gcartee.encore.core.ProfileSummary?>(null) }
    var continueFrom by remember { mutableStateOf<OutputDevice?>(null) }
    var switches by remember { mutableIntStateOf(0) }
    val homeData = remember(switches) { HomeData(host) }
    val still = reduceMotion()
    val playingSongId = player.entry?.song?.id
    // The pages are out of sight under a fully open Now Playing or Sleep mode.
    val nowPlayingCovers by remember { androidx.compose.runtime.derivedStateOf { expand.value >= 0.999f } }
    val pagesCovered = sleepMode || (nowPlaying && nowPlayingCovers)
    val widthDp = LocalConfiguration.current.screenWidthDp
    val wide = widthDp >= Breakpoints.railFrom
    val expanded = widthDp >= Breakpoints.expandedRailFrom
    // The owner (8 November 2026): on a portrait tablet (about 880 dp) the 240 dp labelled
    // rail beside the list and the page squeezed the page. The labelled rail waits for a
    // Large window (1200 dp, a landscape tablet); below that the 80 dp rail serves.
    val railLabelled = widthDp >= LABELLED_RAIL_FROM_DP
    // Phase 8: the settled network (board 20: in after 2 s, out 2 s after it returns)
    // and what is downloaded, for every screen.
    val offline by host.connectivity.offline.collectAsState()
    // Board 21, item 7: the demo library says what it is on every page.
    val demo = remember(switches) { uk.gcartee.encore.app.core.DemoLibrary.isDemo(host) }
    // The offline pill (or the demo's) floats over the page; pages move their content down by its height.
    var bannerPx by remember { mutableIntStateOf(0) }
    val bannerTop by androidx.compose.animation.core.animateDpAsState(
        if (offline || demo) with(LocalDensity.current) { bannerPx.toDp() } else 0.dp,
        tween(BANNER_MS),
        label = "banner",
    )
    val downloadView by host.downloads.view.collectAsState()
    val downloadProgress = host.downloads.progress.collectAsState()
    val actions = remember(nav) {
        AppActions(host, toaster, context, open = { route -> nowPlaying = false; nav.push(route) }, openNowPlaying = { nowPlaying = true }, openProfiles = { profiles = true })
    }
    actions.onRefused = { haptics.perform(Haptic.Reject) }
    // Board 43: drag and drop. A mouse always drags; a long press lifts rows from 600 dp.
    val drag = remember { DragController() }
    drag.touchDrags = wide && !tv
    val guest by host.listening.guestOn.collectAsState()
    drag.guest = guest
    drag.minLayer = if (nowPlaying) NOW_PLAYING_LAYER else 0
    val drops = remember(actions) { DropRunner(actions) }
    // Boards 29 and 36: the fold.
    val posture = rememberPosture()
    // The download notification opens Settings › Downloads.
    val openRequest by host.openRequest.collectAsState()
    // Settings and the sleep timer's notification open the sleep timer sheet.
    LaunchedEffect(openRequest) {
        if (openRequest == MainActivity.OPEN_SLEEP_TIMER) {
            sleepTint = null
            sleepSheet = true
            host.openRequest.value = null
        }
    }
    // Phase 9: the Now Playing widget opens the player from its cover or text, and the
    // profile switcher when it belongs to another profile or one with a PIN.
    LaunchedEffect(openRequest) {
        when (openRequest) {
            MainActivity.OPEN_NOW_PLAYING -> {
                profiles = false
                nowPlaying = true
                host.openRequest.value = null
            }
            MainActivity.OPEN_PROFILES -> {
                nowPlaying = false
                profiles = true
                host.openRequest.value = null
            }
        }
    }
    // Phase 9 (WP7): a Recently played cover opens its album, but only when the widget's
    // profile is the one open (else the profile switcher: a tap never switches profiles
    // silently) and the album is in that profile's library.
    LaunchedEffect(openRequest) {
        val album = uk.gcartee.encore.app.widgets.AlbumOpenRequest.parse(openRequest) ?: return@LaunchedEffect
        host.openRequest.value = null
        nowPlaying = false
        val open = runCatching { host.core.currentProfile() }.getOrNull()
        if (open != album.profileId) {
            profiles = true
        } else if (runCatching { host.core.album(album.albumId) }.isSuccess) {
            profiles = false
            nav.push(Route.Album(album.albumId))
        } else {
            toaster.show("That album isn't in this library")
        }
    }
    // The Recap widget opens its year's story, but only for the profile that is open.
    LaunchedEffect(openRequest) {
        val recap = uk.gcartee.encore.app.widgets.RecapOpenRequest.parse(openRequest) ?: return@LaunchedEffect
        host.openRequest.value = null
        nowPlaying = false
        if (runCatching { host.core.currentProfile() }.getOrNull() != recap.profileId) {
            profiles = true
        } else {
            profiles = false
            recapYear = recap.year
        }
    }
    // Phase 9 (WP8): touch and hold on the Start a mix tile opens the mix the tile starts (the
    // first pinned mix, as the tile's tap), on top of the Mixes tab; with no pinned mix (Next up)
    // it is the Mixes tab alone. Board 31 and the tile's own text say "opens the mix in the app".
    LaunchedEffect(openRequest) {
        if (openRequest == MainActivity.OPEN_MIXES) {
            nowPlaying = false
            profiles = false
            nav.select(uk.gcartee.encore.app.ui.nav.Tab.Mixes)
            host.openRequest.value = null
            val pinned = runCatching { host.core.widgetSnapshot().pinnedMixes.firstOrNull()?.mixId }.getOrNull()
            if (pinned != null) nav.push(Route.Mix(pinned))
        }
    }
    LaunchedEffect(openRequest) {
        if (openRequest == MainActivity.OPEN_DOWNLOADS) {
            nowPlaying = false
            if (nav.top != Route.Settings("downloads")) nav.push(Route.Settings("downloads"))
            host.openRequest.value = null
        }
    }

    LaunchedEffect(openRequest) {
        val id = SwitchRequest.parse(openRequest) ?: return@LaunchedEffect
        val target = runCatching { host.core.profiles().firstOrNull { it.profileId == id } }.getOrNull()
        if (target == null) toaster.show("That profile isn't on this device") else if (!target.active) switchTo = target
        host.openRequest.value = null
    }
    // Board 14: the app-icon shortcuts follow the profiles on this device.
    LaunchedEffect(switches, profiles, nav.top) {
        kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
            runCatching { ProfileShortcuts.update(context, host.core.profiles()) }
        }
    }
    // Guest ends by itself after hours idle: the screens follow.
    LaunchedEffect(Unit) {
        while (true) {
            delay(GUEST_CHECK_MS)
            host.checkGuest()
        }
    }
    // Board 20: why a song couldn't play, said once the app is on screen.
    LaunchedEffect(Unit) {
        val lifecycle = (context as? androidx.activity.ComponentActivity)?.lifecycle
        suspend fun say(): Nothing = host.playbackProblem.collect { words ->
            if (words != null) {
                toaster.show(words)
                host.playbackProblem.compareAndSet(words, null)
            }
        }
        if (lifecycle == null) say() else lifecycle.repeatOnLifecycle(androidx.lifecycle.Lifecycle.State.STARTED) { say() }
    }

    LaunchedEffect(Unit) {
        PlaybackHub.connect(context)
        // Content comes from the mirror first; a delta sync follows (board 05).
        host.sync.syncNow()
    }
    LaunchedEffect(Unit) {
        host.events.collect { e ->
            when (e.kind) {
                // Board 12: Continue only while this device isn't playing; the core decides when.
                EventKind.CONTINUE_AVAILABLE -> if (!playerHere.isPlaying && !uk.gcartee.encore.app.playback.RemoteControl.active) continueFrom = e.device
                EventKind.HANDOFF_FAILED -> {
                    haptics.perform(Haptic.Reject)
                    toaster.show(e.handoff?.reason ?: "Couldn't move the music")
                }
                EventKind.HANDOFF_INCOMING -> toaster.show("Playing here from ${e.handoff?.deviceName.orEmpty()}")
                else -> Unit
            }
        }
    }
    // Predictive back: Now Playing starts closing under the gesture, as under a swipe down.
    PredictiveBackHandler(enabled = nowPlaying) { events ->
        try {
            events.collect { e -> if (!still) expand.snapTo(1f - BACK_PEEK * e.progress) }
            nowPlaying = false
        } catch (e: kotlin.coroutines.cancellation.CancellationException) {
            morphScope.launch { expand.animateTo(1f) }
            throw e
        }
    }
    val backPreview = PagePredictiveBack(enabled = !nowPlaying && nav.canGoBack, still = still) { nav.back() }
    // Mock-up 46: picking songs ends when the page changes, Now Playing opens, or on Back.
    val selection = remember { uk.gcartee.encore.app.ui.components.SongSelection() }
    // Board 29, "Input": the keyboard's shortcuts, this window's own.
    val shortcuts = LocalShortcuts.current
    val backOwner = androidx.activity.compose.LocalOnBackPressedDispatcherOwner.current
    val playerNow by androidx.compose.runtime.rememberUpdatedState(player)
    DisposableEffect(shortcuts, nav, selection, drops, backOwner) {
        fun seek(by: Long): Boolean {
            val p = playerNow
            if (p.entry == null) return false
            val end = if (p.durationMs > 0) p.durationMs else Long.MAX_VALUE
            PlaybackHub.seekTo(context, (p.positionMs + by).coerceIn(0L, end))
            return true
        }
        fun go(tab: Tab): Boolean {
            nowPlaying = false
            nav.select(tab)
            return true
        }
        val handler: (Shortcut) -> Boolean = { shortcut ->
            // Alt+Left is Back everywhere, over the recap and Sleep mode too.
            if (shortcut == Shortcut.Back) {
                backOwner?.onBackPressedDispatcher?.let { if (it.hasEnabledCallbacks()) it.onBackPressed() }
                true
            } else if (recapYear != 0 || sleepMode) {
                // The recap story and Sleep mode cover the app and read keys themselves.
                false
            } else when (shortcut) {
                Shortcut.Back -> true
                Shortcut.SeekBack -> seek(-SEEK_KEY_MS)
                Shortcut.SeekForward -> seek(SEEK_KEY_MS)
                Shortcut.Home -> go(Tab.Home)
                Shortcut.Mixes -> go(Tab.Mixes)
                Shortcut.Library -> go(Tab.Library)
                Shortcut.SearchPage -> go(Tab.Search)
                Shortcut.Settings -> {
                    nowPlaying = false
                    if (nav.top !is Route.Settings) nav.push(Route.Settings())
                    true
                }
                // A mouse can't pull the page down.
                Shortcut.Refresh -> {
                    host.sync.syncNow()
                    true
                }
                Shortcut.Copy -> {
                    val picked = if (selection.active) selection.songs() else emptyList()
                    if (picked.isNotEmpty()) {
                        val words = picked.joinToString("\n") { uk.gcartee.encore.app.ui.drag.dragText(it.title, it.artist) }
                        context.getSystemService(android.content.ClipboardManager::class.java)
                            ?.setPrimaryClip(android.content.ClipData.newPlainText("Encore", words))
                        toaster.show(if (picked.size == 1) "Copied 1 song" else "Copied ${picked.size} songs")
                    }
                    picked.isNotEmpty()
                }
                Shortcut.PlayPause -> (PlaybackHub.isConnected.value != null || uk.gcartee.encore.app.playback.RemoteControl.active)
                    .also { if (it) PlaybackHub.togglePlay(context) }
                Shortcut.Next -> { PlaybackHub.next(context); true }
                Shortcut.Previous -> { PlaybackHub.previous(context); true }
                Shortcut.Search -> {
                    nowPlaying = false
                    if (nav.tab != Tab.Search || nav.top != null) {
                        nav.select(Tab.Search)
                        if (nav.top != null) nav.select(Tab.Search)
                    }
                    shortcuts.searchRequests++
                    true
                }
                Shortcut.SelectAll -> (selection.available.isNotEmpty() && !nowPlaying)
                    .also { if (it) { selection.start(); selection.selectAll() } }
                Shortcut.Undo -> drops.undoLast()
            }
        }
        shortcuts.handler = handler
        onDispose { if (shortcuts.handler === handler) shortcuts.handler = null }
    }
    LaunchedEffect(nav.tab, nav.top, nowPlaying, switches) { selection.clear() }
    // Mock-up 47: the last playlist added to, for the swipe that can add to it.
    LaunchedEffect(actions.playlistMemory, switches) {
        actions.lastPlaylistNow = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { actions.lastPlaylist() }
    }
    BackHandler(enabled = selection.active) { selection.clear() }

    CompositionLocalProvider(
        LocalDrag provides if (tv) null else drag,
        LocalPosture provides posture,
        LocalAppActions provides actions,
        uk.gcartee.encore.app.ui.components.LocalDownloads provides downloadView,
        uk.gcartee.encore.app.ui.components.LocalDownloadProgress provides downloadProgress,
        uk.gcartee.encore.app.ui.components.LocalTopBanner provides bannerTop,
        uk.gcartee.encore.app.ui.components.LocalSongSelection provides selection,
        uk.gcartee.encore.app.ui.recap.LocalOpenRecap provides { year: Int ->
            nowPlaying = false
            recapYear = year
        },
    ) {
        if (addingServer) {
            // Board 18, item 1: the same flow, joining the open profile.
            BackHandler { addingServer = false }
            ConnectScreen(host, step = 1, steps = 1, onBack = { addingServer = false }, addToProfile = true, onSignedIn = { signed ->
                host.serverAdded(signed)
                addingServer = false
            })
            return@CompositionLocalProvider
        }
        if (addingAccount) {
            // Board 14, item 4: the onboarding flow; the new profile opens when sign-in succeeds.
            BackHandler { addingAccount = false }
            ConnectScreen(host, step = 1, steps = 1, onBack = { addingAccount = false }, onSignedIn = { signed ->
                host.signedInFromSetup(signed)
                runCatching { host.core.queue() }.onSuccess(host::profileSwitched)
                addingAccount = false
                nav.reset()
                switches++
            })
            return@CompositionLocalProvider
        }
        // Boards 29 and 36, a half-open foldable: below a tabletop hinge the full transport
        // takes the mini player's place; beside a book hinge the mini player is the foot of
        // the list's side. Board 29, item 4: Large windows dock the supporting pane.
        val tabletop = if (tv) null else posture as? Posture.Tabletop
        val book = if (tv) null else posture as? Posture.Book
        val docked = widthDp >= DOCKED_PANE_FROM_DP && !tv && posture == Posture.Flat && player.entry != null
        val aboveHinge = if (tabletop != null) Modifier.heightIn(max = with(density) { tabletop.top.toDp() }) else Modifier
        var pageArea by remember { mutableStateOf(androidx.compose.ui.geometry.Rect.Zero) }
        Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.surface).dragRoot(drag, drops::drop)) {
            Row(Modifier.fillMaxSize().let { if (tv) it.padding(horizontal = TV_OVERSCAN_X_DP.dp, vertical = TV_OVERSCAN_Y_DP.dp) else it }) {
                if (railLabelled) {
                    // Board 29, item 1: the expanded rail, 240 dp, labels beside the icons, on Large windows.
                    ExpandedRail(host, nav.tab, onTab = { nav.select(it) }, onOpen = actions.open, onProfile = { profiles = true }, modifier = aboveHinge)
                } else if (wide) {
                    // Board 29: an 80 dp rail with labels under the icons from 600 dp.
                    NavigationRail(aboveHinge.windowTopPadding().testTag("nav-rail")) {
                        Tab.entries.forEach { tab ->
                            val selected = nav.tab == tab
                            NavigationRailItem(
                                selected = selected,
                                onClick = { nav.select(tab) },
                                icon = { TabIcon(tab, selected) },
                                label = { Text(tab.name, style = if (selected) type.navLabelSelected else type.navLabel) },
                            )
                        }
                    }
                }
                Column(Modifier.weight(1f).fillMaxSize()) {
                    // Board 08: the page runs behind the mini player, which floats over it, so a
                    // tinted album page reaches the bar. Pages pad their lists by its height.
                    Box(Modifier.weight(1f).onGloballyPositioned { pageArea = it.boundsInWindow() }) {
                        // On a TV the pages end above the bar instead: there is no finger to pull a
                        // covered title out from under it, and the remote's focus stops at the page's edge.
                        val barHeight = with(LocalDensity.current) { miniHeight.toDp() }
                        val inner = PaddingValues(bottom = if (tv) 0.dp else barHeight)
                        val top = nav.top
                        CompositionLocalProvider(
                            uk.gcartee.encore.app.ui.components.LocalPlaying provides player.isPlaying,
                            uk.gcartee.encore.app.ui.components.LocalCovered provides pagesCovered,
                        ) {
                        AnimatedContent(
                            targetState = nav.tab to top,
                            // Library's pages are one piece of content, so a window dragged
                            // across the two-pane width moves them instead of making them again.
                            contentKey = { (t, r) -> if (t == Tab.Library && r !is Route.Settings) LIBRARY_PANES else t to r },
                            transitionSpec = {
                                if (still) fadeIn(tween(Timing.reduceMotionCrossfadeMs)) togetherWith fadeOut(tween(Timing.reduceMotionCrossfadeMs))
                                else fadeIn(tween(220)) togetherWith fadeOut(tween(160))
                            },
                            label = "page",
                            // Owner, 24 November 2026: a field near the bottom (the companion
                            // server's address) was typed into behind the keyboard. Pages end
                            // above the keyboard, so the focused field scrolls into view.
                            modifier = Modifier.padding(end = if (docked) (DOCKED_PANE_DP + PANE_GAP_DP).dp else 0.dp, bottom = if (tv) barHeight else 0.dp).imePadding().then(backPreview.modifier()),
                        ) { (tab, route) ->
                            // Board 29, item 10, and board 36: in book posture the list is on one
                            // side of the hinge and the detail, or the player, on the other.
                            // Nothing is drawn across it on any of the main pages.
                            val fold = LocalPosture.current
                            val addServer = { if (demo) addingAccount = true else addingServer = true }
                            val root: @Composable () -> Unit = {
                                when (tab) {
                                    Tab.Home -> HomeScreen(host, homeData, onProfile = { profiles = true }, reselect = nav.reselect, contentPadding = inner)
                                    Tab.Mixes -> MixesScreen(host, homeData, onProfile = { profiles = true }, contentPadding = inner)
                                    Tab.Library -> LibraryScreen(host, actions.open, playingSongId, inner)
                                    Tab.Search -> SearchScreen(host, playingSongId, actions.open, inner, onLibrary = { nav.select(Tab.Library) })
                                }
                            }
                            if (fold is Posture.Book && !tv) {
                                val settings = route as? Route.Settings
                                val detail = route.takeIf { settings == null }
                                FoldSplit(
                                    fold,
                                    Modifier.fillMaxSize(),
                                    first = {
                                        Surface(color = MaterialTheme.colorScheme.surfaceContainerLow, modifier = Modifier.fillMaxSize().topBarsPadding().testTag("book-list")) {
                                            if (settings != null) Page(settings, host, playingSongId, nav::back, inner, onProfiles = { profiles = true }, onAddServer = addServer) else root()
                                        }
                                    },
                                    second = {
                                        Box(Modifier.fillMaxSize().topBarsPadding().testTag("book-detail"), contentAlignment = Alignment.Center) {
                                            if (detail != null) {
                                                CompositionLocalProvider(uk.gcartee.encore.app.ui.components.LocalInPane provides true) {
                                                    Page(detail, host, playingSongId, nav::back, PaddingValues(), onProfiles = { profiles = true }, onAddServer = addServer)
                                                }
                                            } else if (player.entry != null) {
                                                uk.gcartee.encore.app.ui.player.FoldPlayer(host, player, onExpand = { nowPlaying = true }, modifier = Modifier.fillMaxSize().navigationBarsPadding())
                                            } else {
                                                Text("Choose something from your library", style = type.body, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                            }
                                        }
                                    },
                                )
                                return@AnimatedContent
                            }
                            if (tab == Tab.Library && route !is Route.Settings) {
                                LibraryPanes(
                                    route,
                                    twoPane = expanded,
                                    listWidth = if (docked) DOCKED_LIST_PANE_DP else LIST_PANE_DP,
                                    still = still,
                                    list = root,
                                    page = { r -> Page(r, host, playingSongId, nav::back, inner, onProfiles = { profiles = true }, onAddServer = addServer) },
                                )
                                return@AnimatedContent
                            }
                            if (route == null) root() else Page(route, host, playingSongId, nav::back, inner, onProfiles = { profiles = true }, onAddServer = addServer)
                        }
                        }
                        // The mini player and, on phones, the navigation bar float over the
                        // page together; pages pad their lists by the pair's height.
                        val navBar: @Composable () -> Unit = {
                                // Material 3 Expressive is round: the bar's top corners are 28 dp
                                // and it runs under the clear gesture area to the screen's edge.
                                NavigationBar(
                                    containerColor = MaterialTheme.colorScheme.surfaceContainer,
                                    modifier = Modifier.clip(androidx.compose.foundation.shape.RoundedCornerShape(topStart = NAV_RADIUS_DP.dp, topEnd = NAV_RADIUS_DP.dp)).testTag("nav-bar"),
                                ) {
                                    Tab.entries.forEach { tab ->
                                        val selected = nav.tab == tab
                                        NavigationBarItem(
                                            selected = selected,
                                            onClick = { nav.select(tab) },
                                            icon = { TabIcon(tab, selected) },
                                            label = { Text(tab.name, style = if (selected) type.navLabelSelected else type.navLabel) },
                                        )
                                    }
                                }
                        }
                        if (tabletop != null && player.entry != null && pageArea.height > 0f) {
                            // From the hinge's top edge down: the hinge stays empty, the
                            // transport and the bar sit below it.
                            Surface(
                                color = MaterialTheme.colorScheme.surfaceContainerLow,
                                modifier = Modifier
                                    .align(Alignment.BottomCenter)
                                    .fillMaxWidth()
                                    .height(with(density) { (pageArea.bottom - tabletop.top).coerceAtLeast(0f).toDp() })
                                    .onSizeChanged { miniHeight = it.height },
                            ) {
                                Column {
                                    androidx.compose.foundation.layout.Spacer(Modifier.height(with(density) { (tabletop.bottom - tabletop.top).toDp() }))
                                    uk.gcartee.encore.app.ui.player.FoldPlayer(
                                        host,
                                        player,
                                        onExpand = { nowPlaying = true },
                                        modifier = Modifier.weight(1f).fillMaxWidth().let { if (wide) it.navigationBarsPadding() else it },
                                    )
                                    if (!wide) navBar()
                                }
                            }
                        } else {
                            // With a book hinge, the foot of the list's side (board 36).
                            val listSide = book?.let { it.left - pageArea.left }?.takeIf { it > 0f }
                            Column(
                                Modifier
                                    .align(if (listSide != null) Alignment.BottomStart else Alignment.BottomCenter)
                                    .let { m -> if (listSide != null) m.width(with(density) { listSide.toDp() }) else m.fillMaxWidth() }
                                    .onSizeChanged { miniHeight = it.height },
                            ) {
                                MiniPlayer(
                                    host,
                                    player,
                                    onExpand = { nowPlaying = true },
                                    modifier = Modifier
                                        .onGloballyPositioned { miniBar = it.boundsInRoot() }
                                        // The bar takes Now Playing in: it swells a little as the
                                        // artwork arrives and settles with a small bounce after.
                                        .graphicsLayer {
                                            val s = 1f + pulse.value
                                            scaleX = s
                                            scaleY = s
                                        }
                                        .padding(vertical = Grid.base.dp)
                                        .let { if (wide) it.navigationBarsPadding() else it },
                                    bar = wide && listSide == null,
                                    onArtBounds = { if (expand.value == 0f && pulse.value == 0f && it.usable()) miniArt = it },
                                )
                                if (!wide) navBar()
                            }
                        }
                        if (docked && !nowPlaying) {
                            uk.gcartee.encore.app.ui.player.SupportingPane(
                                host,
                                player,
                                Modifier
                                    .align(Alignment.TopEnd)
                                    .windowTopPadding()
                                    .padding(top = PANE_GAP_DP.dp, end = PANE_GAP_DP.dp, bottom = with(density) { miniHeight.toDp() })
                                    .width(DOCKED_PANE_DP.dp)
                                    .fillMaxSize(),
                            )
                        }
                        // Board 20, item 1, the owner's "not too intrusive but notable": a slim
                        // amber pill that floats under the status bar. The page keeps drawing
                        // behind it (an album's colour, the status bar's icons) and moves its
                        // content down by the pill's height (LocalTopBanner), so it covers nothing.
                        // The demo needs no network, so its pill takes the offline one's place.
                        OfflineBanner(offline && !demo, Modifier.align(Alignment.TopCenter), onHeight = { bannerPx = it })
                        if (demo) DemoBanner(Modifier.align(Alignment.TopCenter), onHeight = { bannerPx = it }, onConnect = { addingAccount = true })
                        uk.gcartee.encore.app.ui.components.SelectionTopBar(selection, Modifier.align(Alignment.TopCenter))
                        uk.gcartee.encore.app.ui.components.SelectionBar(
                            selection,
                            // Above the mini player, or above the system's gesture bar when nothing plays.
                            Modifier.align(Alignment.BottomCenter).padding(
                                bottom = maxOf(
                                    with(LocalDensity.current) { miniHeight.toDp() },
                                    androidx.compose.foundation.layout.WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding(),
                                ),
                            ),
                        )
                    }
                }
            }
            ContinueBanner(host, continueFrom, onDone = { continueFrom = null })
            // Board 09 and 42, as the owner asked: one movement, not a shrink then a fade. A
            // swipe down drives it directly: the screen closes in around the artwork, which
            // zooms into the mini player's own cover, centred on it by the time it is its size;
            // the page behind comes up from under a dimming scrim; once the bar has taken it in
            // it eases up a little and floats back. Opening runs the same path backwards, with
            // no swell. Reduce Motion cross-fades.
            val visible = nowPlaying && player.entry != null
            val shown = visible || expand.value > 0f
            var everShown by remember { mutableStateOf(false) }
            LaunchedEffect(shown) {
                if (shown) {
                    everShown = true
                    // Opened again mid-bounce: the bar settles at once rather than staying swollen.
                    pulse.snapTo(0f)
                } else {
                    // Closed: the next opening starts from the big cover, whatever panel
                    // was showing when it closed.
                    nowArt = bigArt
                }
                if (!shown && everShown && !still) {
                    // A soft gulp once the artwork is in: up a little, then floating back.
                    pulse.animateTo(MINI_SWELL, tween(PULSE_UP_MS, easing = androidx.compose.animation.core.FastOutSlowInEasing))
                    pulse.animateTo(0f, androidx.compose.animation.core.spring(dampingRatio = PULSE_DAMPING, stiffness = androidx.compose.animation.core.Spring.StiffnessLow))
                }
            }
            LaunchedEffect(visible) {
                if (!visible && releasing) return@LaunchedEffect
                val target = if (visible) 1f else 0f
                when {
                    still -> expand.animateTo(target, tween(Timing.reduceMotionCrossfadeMs))
                    visible -> expand.animateTo(target, androidx.compose.animation.core.spring(dampingRatio = OPEN_DAMPING, stiffness = androidx.compose.animation.core.Spring.StiffnessMediumLow))
                    else -> expand.animateTo(target, androidx.compose.animation.core.spring(dampingRatio = 1f, stiffness = androidx.compose.animation.core.Spring.StiffnessMediumLow))
                }
            }
            fun travel(): Float {
                val h = screen.height.toFloat().coerceAtLeast(1f)
                val from = nowArt?.rect
                val to = miniArt
                // Never a hair trigger: in landscape the cover sits close to the bar.
                val least = maxOf(h * MIN_TRAVEL, with(density) { COLLAPSE_MIN_WAY_DP.dp.toPx() }).coerceAtMost(h)
                return if (from != null && to != null) (to.center.y - from.center.y).coerceAtLeast(least) else h * DEFAULT_TRAVEL
            }
            fun release(velocity: Float) {
                val way = travel()
                val perSecond = -velocity / way
                val closes = with(density) {
                    collapseCloses(
                        draggedDp = ((1f - expand.value) * way).toDp().value,
                        wayDp = way.toDp().value,
                        velocityDpPerS = velocity.toDp().value,
                    )
                }
                if (closes) {
                    releasing = true
                    nowPlaying = false
                    morphScope.launch {
                        // Finally: a tap on the bar mid-close cancels this, and a flag left
                        // set would stop the next close.
                        try {
                            expand.animateTo(0f, androidx.compose.animation.core.spring(dampingRatio = 1f, stiffness = androidx.compose.animation.core.Spring.StiffnessMediumLow), initialVelocity = perSecond)
                        } finally {
                            releasing = false
                        }
                    }
                } else {
                    morphScope.launch { expand.animateTo(1f, androidx.compose.animation.core.spring(dampingRatio = 0.8f, stiffness = androidx.compose.animation.core.Spring.StiffnessMedium), initialVelocity = perSecond) }
                }
            }
            // Now Playing keeps its state only while Sleep mode covers it. Closed, it opens
            // fresh next time (on the artwork), as before: kept, it came back on the queue
            // with no way to close it (CI, 25 November 2026).
            LaunchedEffect(shown) { if (!shown) nowPlayingState.removeState("now-playing") }
            if (shown && !still) {
                // The page behind, dimmed while Now Playing covers it, clears as it goes.
                Box(Modifier.fillMaxSize().background(androidx.compose.ui.graphics.Color.Black.copy(alpha = SCRIM * expand.value.coerceIn(0f, 1f))))
            }
            // A keyboard stays inside Now Playing while it covers the pages, as in a dialog,
            // and starts there (ADR android-0019).
            val playerFocus = remember { androidx.compose.ui.focus.FocusRequester() }
            val inputMode = androidx.compose.ui.platform.LocalInputModeManager.current.inputMode
            val keyboardLeads = inputMode == androidx.compose.ui.input.InputMode.Keyboard
            LaunchedEffect(visible && !sleepMode, keyboardLeads) {
                if (visible && !sleepMode && keyboardLeads) {
                    androidx.compose.runtime.withFrameNanos { }
                    runCatching { playerFocus.requestFocus() }
                }
            }
            if (shown) Box(
                Modifier
                    .fillMaxSize()
                    .testTag("now-playing")
                    .focusRequester(playerFocus)
                    .focusProperties { onExit = { if (nowPlaying && !sleepMode && recapYear == 0) cancelFocusChange() } }
                    .focusGroup()
                    .onSizeChanged { screen = it }
                    // Outside the layer below, so the finger is read in screen terms however
                    // small the screen has become.
                    .pointerInput(scrubHeld) {
                        if (scrubHeld) return@pointerInput
                        // Deliberate and mostly downward, and never over something that
                        // takes the finger first (CollapseGesture.kt).
                        detectCollapseDrag(
                            onDrag = { dy ->
                                val next = (expand.value - dy / travel()).coerceIn(0f, 1f)
                                if (next != expand.value) morphScope.launch { expand.snapTo(next) }
                            },
                            onRelease = { release(it) },
                        )
                    }
                    .graphicsLayer {
                        val p = expand.value
                        if (still) {
                            alpha = p.coerceIn(0f, 1f)
                        } else if (screen.width > 0 && screen.height > 0) {
                            val g = p.coerceIn(0f, 1f)
                            val w = screen.width.toFloat()
                            val h = screen.height.toFloat()
                            val spot = nowArt
                            val laid = spot?.rect ?: androidx.compose.ui.geometry.Rect(w * 0.06f, h * 0.14f, w * 0.94f, h * 0.14f + w * 0.88f)
                            // The artwork as drawn: the big cover sits at 88 % while paused.
                            val art = if (spot?.shrinks != false && !player.isPlaying) laid.scaledAround(laid.center, ART_PAUSED_SCALE) else laid
                            val thumb = miniArt ?: androidx.compose.ui.geometry.Rect(w * 0.05f, h * 0.86f, w * 0.05f + 48.dp.toPx(), h * 0.86f + 48.dp.toPx())
                            val ratio = thumb.width / art.width
                            val k = if (ratio.isFinite() && ratio > 0f) ratio else 1f
                            // A zoom when the artwork is much bigger than the cover: the size
                            // changes geometrically and the position follows it, so the art is
                            // centred on the cover by the time it is the cover's size. Between
                            // two covers of about one size (Lyrics, the Queue), a straight move.
                            // The owner (8 November 2026): the zoom's formula divided by zero
                            // there, and Now Playing stayed invisible behind its grey scrim.
                            val zoom = k < ZOOM_BELOW
                            val s = if (zoom) Math.pow(k.toDouble(), (1f - g).toDouble()).toFloat() else mix(k, 1f, g)
                            val u = if (zoom) ((s - k) / (1f - k)).coerceIn(0f, 1f) else g
                            val cx = mix(thumb.center.x, art.center.x, u)
                            val cy = mix(thumb.center.y, art.center.y, u)
                            transformOrigin = androidx.compose.ui.graphics.TransformOrigin(0f, 0f)
                            scaleX = s
                            scaleY = s
                            translationX = cx - art.center.x * s
                            translationY = cy - art.center.y * s
                            if (g < 0.999f) {
                                // The visible part closes in from the whole screen to the art,
                                // its corners from a card's to the bar cover's, in the layer's
                                // own coordinates (divided by the scale to land right).
                                val region = androidx.compose.ui.geometry.Rect(
                                    mix(art.left, 0f, u), mix(art.top, 0f, u), mix(art.right, w, u), mix(art.bottom, h, u),
                                )
                                val r = mix(MINI_ART_RADIUS_DP.dp.toPx() / k, CARD_RADIUS_DP.dp.toPx() / s, u)
                                shape = RegionShape(region, r)
                                clip = true
                            }
                            // Only at the very end, already on the cover, does it hand over.
                            alpha = (u / MORPH_FADE_UNTIL).coerceIn(0f, 1f)
                        }
                    },
            ) {
                // The queue's rows don't pick songs.
                CompositionLocalProvider(
                    uk.gcartee.encore.app.ui.components.LocalSongSelection provides null,
                    uk.gcartee.encore.app.ui.components.LocalPlaying provides player.isPlaying,
                ) {
                // Sleep mode covers Now Playing completely, so Now Playing steps out while it is
                // on: its wavy bar and lyrics kept drawing every frame underneath, which made
                // Sleep mode drop frames (owner, 24 November 2026). Its saved state is kept.
                if (!sleepMode) nowPlayingState.SaveableStateProvider("now-playing") {
                NowPlayingScreen(
                    host,
                    player,
                    onCollapse = { nowPlaying = false },
                    onOpen = { route ->
                        nowPlaying = false
                        nav.push(route)
                    },
                    onOutput = { output = it },
                    onSleepTimer = { sleepTint = it; sleepSheet = true },
                    onSleepMode = { sleepMode = true },
                    onArtBounds = { rect, shrinks ->
                        if (expand.value >= 0.999f && rect.usable()) {
                            val spot = ArtSpot(rect, shrinks)
                            nowArt = spot
                            if (shrinks) bigArt = spot
                        }
                    },
                    onScrubHeld = { scrubHeld = it },
                )
                }
                }
            }
            uk.gcartee.encore.app.ui.tv.IdleSleepWatcher(
                playing = player.isPlaying,
                covered = sleepMode || sleepSheet || output != null || recapYear != 0,
                onSleep = { sleepMode = true },
            )
            if (sleepMode) uk.gcartee.encore.app.ui.player.SleepModeScreen(host, onExit = { sleepMode = false }, onSleepTimer = { sleepTint = null; sleepSheet = true })
            if (recapYear != 0) uk.gcartee.encore.app.ui.recap.RecapStory(host, recapYear, onClose = { recapYear = 0 })
            // Toasts above everything, so one from Now Playing is seen there too: over the
            // page they sit above the mini player; over Now Playing, under its top bar. They
            // never cover controls (board 20) and take the app's own colours.
            val underTopBar = uk.gcartee.encore.app.ui.components.windowTopPx() + with(density) { TOAST_UNDER_TOP_BAR_DP.dp.roundToPx() }
            SnackbarHost(
                toaster.host,
                Modifier
                    .align(if (visible) Alignment.TopCenter else Alignment.BottomCenter)
                    .let { if (visible) it.padding(top = with(density) { maxOf(underTopBar, toaster.keepClearPx).toDp() }) else it.padding(bottom = with(density) { miniHeight.toDp() } + Grid.base.dp) }
                    .widthIn(max = TOAST_MAX_DP.dp)
                    .semantics { liveRegion = LiveRegionMode.Polite },
            ) { data ->
                androidx.compose.material3.Snackbar(
                    data,
                    shape = androidx.compose.foundation.shape.RoundedCornerShape(Radius.androidCard.dp),
                    containerColor = MaterialTheme.colorScheme.secondaryContainer,
                    contentColor = MaterialTheme.colorScheme.onSecondaryContainer,
                    actionColor = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.padding(horizontal = (Grid.base * 2).dp),
                )
            }
        }
        DragOverlay(drag, host, needsShelf = !railLabelled)
        DropDialogs(drops, host)
        switchTo?.let { target ->
            ProfileSwitcher(host, target, playing = player.isPlaying) { switched ->
                switchTo = null
                if (switched) {
                    profiles = false
                    nowPlaying = false
                    nav.reset()
                    switches++
                }
            }
        }
        if (profiles) ProfileSheet(host, playing = player.isPlaying, onDismiss = { profiles = false }, onSwitched = { nav.reset(); switches++ }, onAddAccount = { addingAccount = true }, showSettings = nav.top !is Route.Settings)
        val primer by host.notificationPrimer.collectAsState()
        val primerForSleep by uk.gcartee.encore.app.ui.player.PrimerCopy.sleepTimer.collectAsState()
        if (sleepSheet) {
            val close = { sleepSheet = false }
            val tint = sleepTint
            if (tint != null) uk.gcartee.encore.app.ui.player.FieldSheetTheme(tint) { uk.gcartee.encore.app.ui.player.SleepTimerSheet(host, onDismiss = close) }
            else uk.gcartee.encore.app.ui.player.SleepTimerSheet(host, onDismiss = close)
        }
        if (primer) NotificationPrimer(forSleepTimer = primerForSleep, onDone = { host.notificationPrimer.value = false })
        output?.let { tint ->
            uk.gcartee.encore.app.ui.player.FieldSheetTheme(tint) { OutputSheet(host, playingHere = playerHere.isPlaying, onDismiss = { output = null }) }
        }
    }
}

/**
 * Library at any width (ADR android-0019). Board 29, item 2: on expanded windows a 340 dp
 * list with the chosen album, artist or playlist open beside it, two panes 12 dp apart;
 * narrower, one or the other. The list and each page are movable content, so a window
 * dragged across that width keeps their scroll and whatever they hold open; the list's
 * scroll also comes back after a page covered it.
 */
@Composable
private fun LibraryPanes(
    route: Route?,
    twoPane: Boolean,
    listWidth: Int,
    still: Boolean,
    list: @Composable () -> Unit,
    page: @Composable (Route) -> Unit,
) {
    val saved = androidx.compose.runtime.saveable.rememberSaveableStateHolder()
    val currentList by androidx.compose.runtime.rememberUpdatedState(list)
    val currentPage by androidx.compose.runtime.rememberUpdatedState(page)
    val movedList = remember(saved) { androidx.compose.runtime.movableContentOf { saved.SaveableStateProvider("list") { currentList() } } }
    val pages = remember { HashMap<Route, @Composable (Boolean) -> Unit>() }
    fun pageFor(r: Route): @Composable (Boolean) -> Unit = pages.getOrPut(r) {
        androidx.compose.runtime.movableContentOf { inPane: Boolean ->
            CompositionLocalProvider(uk.gcartee.encore.app.ui.components.LocalInPane provides inPane) { currentPage(r) }
        }
    }
    if (twoPane && route != null) {
        // The row has made room for the demo's or the offline pill; on a TV, with no height
        // to spare, the pages inside don't make it a second time.
        val banner = uk.gcartee.encore.app.ui.components.LocalTopBanner.current
        val paneBanner = if (uk.gcartee.encore.app.ui.tv.LocalTv.current) 0.dp else banner
        Row(Modifier.fillMaxSize().topBarsPadding().padding(PANE_GAP_DP.dp)) {
            CompositionLocalProvider(uk.gcartee.encore.app.ui.components.LocalTopBanner provides paneBanner) {
                Surface(shape = androidx.compose.foundation.shape.RoundedCornerShape(PANE_RADIUS_DP.dp), color = MaterialTheme.colorScheme.surfaceContainerLow, modifier = Modifier.width(listWidth.dp).fillMaxSize().testTag("library-list-pane")) {
                    movedList()
                }
                androidx.compose.foundation.layout.Spacer(Modifier.width(PANE_GAP_DP.dp))
                Surface(shape = androidx.compose.foundation.shape.RoundedCornerShape(PANE_RADIUS_DP.dp), modifier = Modifier.weight(1f).fillMaxSize().testTag("library-detail-pane")) {
                    androidx.compose.animation.Crossfade(route, animationSpec = tween(if (still) Timing.reduceMotionCrossfadeMs else 220), label = "detail") { r -> pageFor(r)(true) }
                }
            }
        }
    } else {
        AnimatedContent(
            targetState = route,
            transitionSpec = {
                if (still) fadeIn(tween(Timing.reduceMotionCrossfadeMs)) togetherWith fadeOut(tween(Timing.reduceMotionCrossfadeMs))
                else fadeIn(tween(220)) togetherWith fadeOut(tween(160))
            },
            label = "library",
        ) { r -> if (r == null) movedList() else pageFor(r)(false) }
    }
}

/** A pushed page, for the detail pane. */
@Composable
private fun Page(route: Route, host: CoreHost, playingSongId: Long?, onBack: () -> Unit, inner: PaddingValues, onProfiles: () -> Unit, onAddServer: () -> Unit) {
    when (route) {
        is Route.Album -> AlbumScreen(host, route.id, playingSongId, onBack = onBack, contentPadding = inner)
        is Route.Artist -> ArtistScreen(host, route.id, playingSongId, onBack = onBack, contentPadding = inner)
        is Route.Playlist -> PlaylistScreen(host, route.id, playingSongId, onBack = onBack, contentPadding = inner)
        is Route.Mix -> MixScreen(host, route.id, playingSongId, onBack = onBack, contentPadding = inner)
        Route.Liked -> uk.gcartee.encore.app.ui.library.LikedScreen(host, playingSongId, onBack = onBack, contentPadding = inner)
        is Route.Genre -> uk.gcartee.encore.app.ui.library.GenreScreen(host, route.name, playingSongId, onBack = onBack, contentPadding = inner)
        is Route.Settings -> SettingsScreen(host, route.page, onBack = onBack, onProfiles = onProfiles, onAddServer = onAddServer, contentPadding = inner)
    }
}

/**
 * Board 29, item 1: the expanded rail: the four destinations as full-round tonal pills,
 * then pinned mixes and playlists, and the profile at the foot.
 */
@Composable
private fun ExpandedRail(host: CoreHost, tab: Tab, onTab: (Tab) -> Unit, onOpen: (Route) -> Unit, onProfile: () -> Unit, modifier: Modifier = Modifier) {
    val type = LocalEncoreType.current
    val dragging = dragging()
    // Read again when a drop makes or changes a playlist.
    val changes by host.remoteChanges.collectAsState()
    val playlists = remember(changes) { runCatching { host.core.playlists(0u, 8u) }.getOrDefault(emptyList()) }
    val profile = remember { runCatching { host.core.profiles().firstOrNull { it.active } }.getOrNull() }
    androidx.compose.material3.PermanentDrawerSheet(
        modifier.width(EXPANDED_RAIL_DP.dp).windowTopPadding().testTag("nav-rail"),
        drawerContainerColor = MaterialTheme.colorScheme.surface,
    ) {
        androidx.compose.foundation.lazy.LazyColumn(Modifier.weight(1f).padding(horizontal = 12.dp)) {
            items(Tab.entries.size) { i ->
                val t = Tab.entries[i]
                androidx.compose.material3.NavigationDrawerItem(
                    label = { Text(t.name, style = if (t == tab) type.navLabelSelected else type.listRowTitle) },
                    icon = { TabIcon(t, t == tab) },
                    selected = t == tab,
                    onClick = { onTab(t) },
                )
            }
            // Board 43: while something is dragged, the queue, Liked Songs and New playlist
            // are here too.
            if (dragging) item { Column { DropTargets(emptyList(), 0) } }
            if (playlists.isNotEmpty()) {
                item { Text("Playlists", style = type.groupLabel, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(start = 16.dp, top = 24.dp, bottom = 8.dp)) }
                items(playlists.size) { i ->
                    val p = playlists[i]
                    androidx.compose.material3.NavigationDrawerItem(
                        label = { Text(p.name, style = type.listRowTitle, maxLines = 1) },
                        selected = false,
                        onClick = { onTab(Tab.Library); onOpen(Route.Playlist(p.id)) },
                        // Board 43: dropped songs are added to this playlist.
                        modifier = Modifier.dropZone("rail-${p.id}") { _, _ -> Resolved(DropPlace.Playlist(p.id, p.name)) },
                    )
                }
            }
        }
        androidx.compose.material3.NavigationDrawerItem(
            label = { Text(profile?.displayName ?: "Profile", style = type.listRowTitle) },
            icon = { Icon(Icons.artist(), contentDescription = null) },
            selected = false,
            onClick = onProfile,
            modifier = Modifier.padding(12.dp),
        )
    }
}

@Composable
private fun TabIcon(tab: Tab, selected: Boolean) {
    when (tab) {
        Tab.Home -> Icon(Icons.home(selected), contentDescription = null)
        Tab.Mixes -> Icon(Icons.mixes(), contentDescription = null)
        Tab.Library -> Icon(Icons.library(selected), contentDescription = null)
        Tab.Search -> Icon(Icons.search(), contentDescription = null)
    }
}

/**
 * Board 20, item 1: offline after 2 s without a network, back 2 s after it returns, so a
 * short drop doesn't flash a banner.
 */
/**
 * Board 20, item 1 (States.html: an amber 16 dp banner, "Offline. Showing downloaded
 * music"): the owner asked for it "not too intrusive but notable". A slim pill in the
 * Amber accent's container colours, light and dark, under the status bar; it slides
 * in after 2 s without a network and out 2 s after it returns (Connectivity), and is
 * announced politely to screen readers.
 */
@Composable
private fun OfflineBanner(visible: Boolean, modifier: Modifier = Modifier, onHeight: (Int) -> Unit) {
    val dark = MaterialTheme.colorScheme.surface.luminance() < 0.5f
    val container = uk.gcartee.encore.app.ui.theme.tokenColor(if (dark) Amber.Dark.primaryContainer else Amber.Light.primaryContainer)
    val content = uk.gcartee.encore.app.ui.theme.tokenColor(if (dark) Amber.Dark.onPrimaryContainer else Amber.Light.onPrimaryContainer)
    Box(modifier.fillMaxWidth().windowTopPadding(), contentAlignment = Alignment.TopCenter) {
    androidx.compose.animation.AnimatedVisibility(
        visible,
        enter = androidx.compose.animation.slideInVertically(tween(BANNER_MS)) { -it } + fadeIn(tween(BANNER_MS)),
        exit = androidx.compose.animation.slideOutVertically(tween(BANNER_MS)) { -it } + fadeOut(tween(BANNER_MS)),
    ) {
        Box(
            Modifier.padding(horizontal = (Grid.base * 2).dp, vertical = 6.dp).onSizeChanged { onHeight(it.height) },
            contentAlignment = Alignment.Center,
        ) {
            Surface(
                shape = androidx.compose.foundation.shape.RoundedCornerShape(BANNER_RADIUS_DP.dp),
                color = container,
                contentColor = content,
                // A soft lift so it reads over an album's colours as well as a plain page.
                shadowElevation = BANNER_LIFT_DP.dp,
                modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
            ) {
                Row(Modifier.padding(horizontal = 14.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.offline(), contentDescription = null, modifier = Modifier.size(18.dp))
                    androidx.compose.foundation.layout.Spacer(Modifier.width(8.dp))
                    Text("Offline · Showing downloaded music", style = LocalEncoreType.current.body.copy(fontSize = 14.sp, fontWeight = androidx.compose.ui.text.font.FontWeight.Medium), maxLines = 2)
                }
            }
        }
    }
    }
}

/** Board 21, item 7: "Demo library" with "Connect a server", which adds a profile of its own. */
@Composable
@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
private fun DemoBanner(modifier: Modifier = Modifier, onHeight: (Int) -> Unit, onConnect: () -> Unit) {
    Box(modifier.fillMaxWidth().windowTopPadding(), contentAlignment = Alignment.TopCenter) {
        Box(Modifier.padding(horizontal = (Grid.base * 2).dp, vertical = 6.dp).onSizeChanged { onHeight(it.height) }) {
            Surface(
                shape = androidx.compose.foundation.shape.RoundedCornerShape(BANNER_RADIUS_DP.dp),
                color = MaterialTheme.colorScheme.tertiaryContainer,
                contentColor = MaterialTheme.colorScheme.onTertiaryContainer,
                shadowElevation = BANNER_LIFT_DP.dp,
                modifier = Modifier.testTag("demo-banner"),
            ) {
                // With large text the button drops to a line of its own rather than being cut.
                androidx.compose.foundation.layout.FlowRow(
                    Modifier.padding(start = 16.dp, end = 4.dp),
                    horizontalArrangement = androidx.compose.foundation.layout.Arrangement.spacedBy(8.dp),
                ) {
                    Text("Demo library", style = LocalEncoreType.current.body.copy(fontSize = 14.sp, fontWeight = androidx.compose.ui.text.font.FontWeight.Medium), maxLines = 1, modifier = Modifier.align(Alignment.CenterVertically))
                    androidx.compose.material3.TextButton(onClick = onConnect, modifier = Modifier.align(Alignment.CenterVertically)) { Text("Connect a server") }
                }
            }
        }
    }
}

/**
 * Board 25: before Android's own question, say what notifications are for, once, when
 * the first download starts. Not now asks nothing (the one system prompt is kept for
 * later); Settings › Downloads then shows a quiet "Turn on".
 */
@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class, androidx.compose.material3.ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun NotificationPrimer(forSleepTimer: Boolean, onDone: () -> Unit) {
    val type = LocalEncoreType.current
    val launcher = androidx.activity.compose.rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestPermission()) { onDone() }
    EncoreSheet(onDismissRequest = onDone, containerColor = MaterialTheme.colorScheme.surfaceContainerLow) {
        Column(
            Modifier.fillMaxWidth().navigationBarsPadding().verticalScroll(rememberScrollState()).padding(horizontal = (Grid.base * 3).dp, vertical = Grid.base.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Box(
                Modifier.size(PRIMER_MARK_DP.dp).clip(uk.gcartee.encore.app.ui.home.PolygonShape(androidx.compose.material3.MaterialShapes.Cookie9Sided)).background(MaterialTheme.colorScheme.primaryContainer),
                contentAlignment = Alignment.Center,
            ) { Icon(if (forSleepTimer) Icons.sleepTimer() else Icons.download(), contentDescription = null, tint = MaterialTheme.colorScheme.onPrimaryContainer, modifier = Modifier.size(28.dp)) }
            androidx.compose.foundation.layout.Spacer(Modifier.size((Grid.base * 2).dp))
            Text(if (forSleepTimer) "Show the sleep timer?" else "Show download progress?", style = type.sheetTitle, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
            androidx.compose.foundation.layout.Spacer(Modifier.size(Grid.base.dp))
            Text(
                if (forSleepTimer) {
                    "See time left and add 15 minutes from your notifications. The timer works if you say no."
                } else {
                    "Allow notifications so downloads can show progress and tell you when they finish. Playback keeps working if you say no."
                },
                style = type.body,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = androidx.compose.ui.text.style.TextAlign.Center,
            )
            androidx.compose.foundation.layout.Spacer(Modifier.size((Grid.base * 3).dp))
            androidx.compose.material3.Button(
                onClick = {
                    if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.TIRAMISU) launcher.launch(android.Manifest.permission.POST_NOTIFICATIONS) else onDone()
                },
                shapes = androidx.compose.material3.ButtonDefaults.shapes(),
                modifier = Modifier.fillMaxWidth().heightIn(min = PRIMER_BUTTON_DP.dp),
            ) { Text("Allow", style = type.sectionHeader) }
            androidx.compose.material3.TextButton(onClick = onDone, modifier = Modifier.fillMaxWidth().heightIn(min = PRIMER_BUTTON_DP.dp)) { Text("Not now", style = type.sectionHeader) }
            androidx.compose.foundation.layout.Spacer(Modifier.size((Grid.base * 2).dp))
        }
    }
}

/** How far Now Playing closes under a back gesture before it commits. */
private const val BACK_PEEK = 0.2f
private const val BANNER_MS = 280
/** Shift and an arrow move this far in the song. */
private const val SEEK_KEY_MS = 10_000L
private const val LIBRARY_PANES = "library-panes"
private const val GUEST_CHECK_MS = 60_000L
private const val BANNER_LIFT_DP = 3
private const val BANNER_RADIUS_DP = 16
private const val PRIMER_MARK_DP = 64
private const val PRIMER_BUTTON_DP = 52

// Board 29's panes.
private const val LIST_PANE_DP = 340
private const val LABELLED_RAIL_FROM_DP = 1200
private const val PANE_GAP_DP = 12
private const val PANE_RADIUS_DP = 28
/** Board 29: from a Large window the supporting pane is docked, 340 dp wide. */
private const val DOCKED_PANE_FROM_DP = 1200
private const val DOCKED_PANE_DP = 340
private const val DOCKED_LIST_PANE_DP = 280
private val EXPANDED_RAIL_DP = Breakpoints.expandedRailWidth

private const val OPEN_FADE_MS = 200
private const val CLOSE_MS = 280
private const val NAV_RADIUS_DP = 28

private fun mix(start: Float, stop: Float, fraction: Float): Float = start + (stop - start) * fraction
private const val OPEN_DAMPING = 0.85f
private const val MORPH_FADE_UNTIL = 0.04f
/** Below this cover-to-artwork ratio the morph zooms; above it, it moves. */
private const val ZOOM_BELOW = 0.8f
private const val TOAST_UNDER_TOP_BAR_DP = 64
private const val TOAST_MAX_DP = 560
private const val CARD_RADIUS_DP = 32
private const val SCRIM = 0.32f
private const val MINI_SWELL = 0.04f
private const val PULSE_DAMPING = 0.7f
private const val PULSE_UP_MS = 140
private const val MIN_TRAVEL = 0.3f
private const val DEFAULT_TRAVEL = 0.6f


private fun androidx.compose.ui.geometry.Rect.scaledAround(c: androidx.compose.ui.geometry.Offset, s: Float) =
    androidx.compose.ui.geometry.Rect(c.x + (left - c.x) * s, c.y + (top - c.y) * s, c.x + (right - c.x) * s, c.y + (bottom - c.y) * s)

/** A rounded rectangle at [region] within the layer: the part of Now Playing still seen. */
private class RegionShape(val region: androidx.compose.ui.geometry.Rect, val radius: Float) : androidx.compose.ui.graphics.Shape {
    override fun createOutline(size: androidx.compose.ui.geometry.Size, layoutDirection: androidx.compose.ui.unit.LayoutDirection, density: androidx.compose.ui.unit.Density): androidx.compose.ui.graphics.Outline =
        androidx.compose.ui.graphics.Outline.Rounded(androidx.compose.ui.geometry.RoundRect(region, androidx.compose.ui.geometry.CornerRadius(radius)))
}

/** Now Playing's artwork on screen; [shrinks]: the big cover, drawn at 88 % while paused. */
private class ArtSpot(val rect: androidx.compose.ui.geometry.Rect, val shrinks: Boolean)

/** A rect worth morphing to: finite, and not empty. */
private fun androidx.compose.ui.geometry.Rect.usable(): Boolean =
    left.isFinite() && top.isFinite() && right.isFinite() && bottom.isFinite() && width > 1f && height > 1f

/** Encore TV: the margins Android TV keeps clear of a picture's edges (overscan), in dp. */
private const val TV_OVERSCAN_X_DP = 40
private const val TV_OVERSCAN_Y_DP = 20
