package uk.gcartee.encore.app.ui.recap

import android.content.Context
import android.content.ContextWrapper
import android.graphics.Bitmap
import android.os.SystemClock
import android.view.accessibility.AccessibilityManager
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.animate
import androidx.compose.foundation.background
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.LoadingIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.runtime.withFrameMillis
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.PointerInputChange
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.LifecycleOwner
import java.time.ZoneId
import kotlin.math.abs
import kotlinx.coroutines.launch
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.userMessage
import uk.gcartee.encore.app.recap.Recap
import uk.gcartee.encore.app.recap.RecapFormat
import uk.gcartee.encore.app.recap.RecapKind
import uk.gcartee.encore.app.recap.RecapPage
import uk.gcartee.encore.app.recap.RecapPages
import uk.gcartee.encore.app.recap.RecapPeriod
import uk.gcartee.encore.app.recap.RecapRules
import uk.gcartee.encore.app.recap.RecapSeen
import uk.gcartee.encore.app.recap.RecapSnippets
import uk.gcartee.encore.app.recap.RecapSound
import uk.gcartee.encore.app.recap.RecapStore
import uk.gcartee.encore.app.recap.RecapWords
import uk.gcartee.encore.app.recap.SharePictureKind
import uk.gcartee.encore.app.recap.SnippetAsk
import uk.gcartee.encore.app.recap.SnippetRules
import uk.gcartee.encore.app.recap.StoryPlace
import uk.gcartee.encore.app.ui.components.Haptic
import uk.gcartee.encore.app.ui.components.LocalAppActions
import uk.gcartee.encore.app.ui.components.LocalToaster
import uk.gcartee.encore.app.ui.components.SystemBarIconsFor
import uk.gcartee.encore.app.ui.components.rememberHaptics
import uk.gcartee.encore.app.ui.onboarding.reduceMotion
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.app.ui.tv.LocalTv
import uk.gcartee.encore.core.StartedFrom
import uk.gcartee.encore.tokens.EncoreTokens.Motion.Timing

/** Opens the recap's story for a year or a month (EncoreRoot provides it). */
val LocalOpenRecap = staticCompositionLocalOf<(Int) -> Unit> { {} }

/**
 * The recap, full screen (ADR android-0020): welcome, top artist, your songs, top album,
 * time listened, share and the playlist, as far as the document has them. Loads off the
 * main thread; a recap with nothing to show says so plainly.
 */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun RecapStory(host: CoreHost, year: Int, onClose: () -> Unit) {
    var result by remember(year) { mutableStateOf<Result<Recap>?>(null) }
    // Where this profile stopped, on any device: read before the story is drawn.
    var place by remember(year) { mutableStateOf<StoryPlace?>(null) }
    LaunchedEffect(year) {
        val loaded = RecapStore.load(host, year)
        // A month's story keeps no place: the synced one is the year's.
        place = if (RecapPeriod.monthOf(year) == null) RecapStore.progress(host, year) else null
        result = loaded
    }
    BackHandler(onBack = onClose)
    val r = result
    val recap = r?.getOrNull()
    val label = RecapPeriod.label(year)
    val pages = remember(recap) { recap?.let(RecapPages::of).orEmpty() }
    when {
        r == null -> Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.surface).blockTouches(), contentAlignment = Alignment.Center) {
            LoadingIndicator(Modifier.semantics { contentDescription = "Making your $label" })
        }
        recap == null -> Plain("Your $label couldn't be made", r.exceptionOrNull()?.userMessage() ?: "Try again later.", onClose)
        recap.kind == RecapKind.NONE || pages.isEmpty() -> Plain(
            "Your $label builds as you listen",
            if (recap.noneReason == "off") "Recap is off. Turn it on in Settings, Privacy and data." else "Play a few more songs and your recap appears here.",
            onClose,
        )
        else -> RecapPlayer(host, recap, place, onClose)
    }
}

/** No story to show: a plain page with the reason and Close. */
@Composable
private fun Plain(title: String, line: String, onClose: () -> Unit) {
    val type = LocalEncoreType.current
    Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.surface).blockTouches(), contentAlignment = Alignment.Center) {
        Column(Modifier.padding(32.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Text(title, style = type.sheetTitle, color = MaterialTheme.colorScheme.onSurface, textAlign = TextAlign.Center, modifier = Modifier.semantics { heading() })
            Spacer(Modifier.height(8.dp))
            Text(line, style = type.body, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
            Spacer(Modifier.height(24.dp))
            Button(onClick = onClose, modifier = Modifier.heightIn(min = 48.dp)) { Text("Close") }
        }
    }
}

/** The story covers the app: touches never reach the page underneath. */
internal fun Modifier.blockTouches(): Modifier = pointerInput(Unit) {
    awaitEachGesture { awaitFirstDown(requireUnconsumed = false) }
}

/** Where the story is: the screen, its progress, and what is pausing it. */
@Stable
private class StoryController(val count: Int, start: Int) {
    var index by mutableIntStateOf(start.coerceIn(0, (count - 1).coerceAtLeast(0)))
        private set
    var shownAt by mutableLongStateOf(SystemClock.uptimeMillis())
        private set
    /** The screen's time so far, 0 to 1 (drawn by the progress bar, read in draw only). */
    val progress = mutableFloatStateOf(0f)
    /** A finger is down: paused (board 39, item 6, HOLD). */
    var held by mutableStateOf(false)
    /** Held a while: the controls are hidden too. */
    var hidden by mutableStateOf(false)
    /** Pause, or Space on a keyboard. */
    var userPaused by mutableStateOf(false)
    /** The song the listener chose on this screen. */
    var picked by mutableStateOf<String?>(null)
    /** How far a swipe down has pulled the screen. */
    var dragY by mutableFloatStateOf(0f)

    fun go(to: Int) {
        val next = to.coerceIn(0, (count - 1).coerceAtLeast(0))
        progress.floatValue = 0f
        shownAt = SystemClock.uptimeMillis()
        userPaused = false
        picked = null
        index = next
    }

    fun next(): Boolean {
        if (index >= count - 1) return false
        go(index + 1)
        return true
    }

    /** Back a screen; on the first, it starts again. */
    fun previous() = go(index - 1)
}

/** A share picture being made, to share or to save. */
private data class Capture(val kind: SharePictureKind, val save: Boolean)

/** Held this long, the controls hide (board 39, item 6: hold pauses and hides the controls). */
private const val HOLD_HIDES_MS = 250L

/** A pull this far down closes the story. */
private const val CLOSE_PULL_DP = 96

/** A recap that has screens, playing: [place] is where this profile stopped. */
@Composable
internal fun RecapPlayer(host: CoreHost, recap: Recap, place: StoryPlace?, onClose: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val toaster = LocalToaster.current
    val app = LocalAppActions.current
    val haptics = rememberHaptics()
    val tv = LocalTv.current

    // The screens show at once; the library's answers and the pictures arrive after.
    var view by remember(recap) {
        mutableStateOf(RecapView(recap, countedThrough = RecapFormat.countedThrough(recap, ZoneId.systemDefault())))
    }
    LaunchedEffect(recap) {
        val library = runCatching { loadRecapLibrary(host, view) }.getOrElse { RecapLibrary(ready = true) }
        view = view.with(library = library)
        loadRecapPictures(context, view) { view = view.with(pictures = it) }
    }
    val pages = view.pages
    val finishedFrom = remember(pages) { RecapPages.finishedFrom(pages) }

    val profile = remember { runCatching { host.core.currentProfile() }.getOrNull().orEmpty() }
    val seenStore = remember(profile) { RecapSeen(context, profile) }
    val controller = remember(recap) {
        val start = place?.let {
            RecapRules.resumeIndex(it.card, it.updatedUtcMs, System.currentTimeMillis(), it.finished && it.card >= finishedFrom, pages.size)
        } ?: 0
        StoryController(pages.size, start)
    }
    val resumedAt = remember(recap) { controller.index }
    val index = controller.index
    val page = pages[index]
    val talkBack = rememberTalkBack()
    val still = reduceMotion() || talkBack
    val resumed = rememberResumed()
    var capture by remember { mutableStateOf<Capture?>(null) }
    var saving by remember { mutableStateOf(false) }
    var saved by remember { mutableStateOf(false) }

    // Board 41: the plays seen, for the final run's "more plays since you last looked".
    LaunchedEffect(recap) { if (recap.month == null) seenStore.setPlays(recap.year, recap.totals.plays) }
    // Every screen is kept, so another device resumes here (30 days); reaching Share finishes it.
    LaunchedEffect(index) {
        if (recap.month == null) RecapStore.saveProgress(host, recap.year, index, index >= finishedFrom)
    }

    // Moves on by itself after each timed screen's seconds; not with TalkBack, while held,
    // paused, in the background, or once the listener is choosing songs to hear.
    val choosing = page is RecapPage.Songs && controller.picked != null
    val auto = !talkBack && !choosing && capture == null && resumed && !controller.held && !controller.userPaused
    LaunchedEffect(index, auto) {
        val seconds = pages[index].seconds
        if (!auto || seconds == null) return@LaunchedEffect
        val total = RecapRules.cardMillis(seconds).toFloat()
        var last = withFrameMillis { it }
        while (controller.progress.floatValue < 1f) {
            val now = withFrameMillis { it }
            controller.progress.floatValue = (controller.progress.floatValue + (now - last) / total).coerceAtMost(1f)
            last = now
        }
        controller.next()
    }

    // Board 39, item 5: a screen with a song plays 12 s of it; a hold pauses the sound too.
    val snippets = remember { RecapSnippets(host) }
    DisposableEffect(snippets) { onDispose { snippets.close() } }
    var soundOn by remember { mutableStateOf(RecapSound.on(context)) }
    // Once the listener starts real music from here, screens stop playing songs over it.
    var musicStarted by remember { mutableStateOf(false) }
    val sound by snippets.state.collectAsState()
    val heard by snippets.progress.collectAsState()
    fun askFor(key: String): SnippetAsk =
        SnippetAsk(key, (pages[controller.index] as? RecapPage.Songs)?.takeIf { it.top.first().key == key }?.snippetStartMs)
    val own = SnippetRules.ask(page, view.library.artistSong?.key, view.library.albumSong?.key)
    val ask = controller.picked?.let(::askFor) ?: own
    val hush = capture != null || !resumed || controller.held || controller.userPaused
    LaunchedEffect(hush) { snippets.setPaused(hush) }
    // With a screen reader nothing plays by itself over it; a song chosen to hear does.
    val wanted = ask.takeIf { soundOn && (controller.picked != null || (!talkBack && !musicStarted)) }
    LaunchedEffect(wanted) { snippets.show(wanted) }

    fun setSound(on: Boolean) {
        soundOn = on
        RecapSound.set(context, on)
    }

    fun startMusic(ids: List<Long>, at: Int, from: StartedFrom, contextId: String?, label: String, shuffle: Boolean) {
        if (ids.isEmpty()) return
        // With nothing that can play (offline), the app's own player says why.
        val downloads = host.downloads.view.value
        val can = ids.any { downloads.canPlay(it) }
        val replaced = host.queue.value?.current != null
        if (can) {
            musicStarted = true
            controller.picked = null
            snippets.show(null)
        }
        app.play(ids, at, from, contextId, label, shuffle)
        if (can && !replaced) toaster.show("Playing $label")
    }

    val playlist = pages.filterIsInstance<RecapPage.Playlist>().firstOrNull()?.closer
    val playlistName = playlist?.let { RecapWords.playlistTitle(recap, it) }.orEmpty()
    val actions = RecapActions(
        next = { controller.next() },
        previous = { controller.previous() },
        restart = { controller.go(0) },
        close = onClose,
        toggleSound = {
            val on = !soundOn
            setSound(on)
            if (on) musicStarted = false
        },
        hear = { key ->
            if (controller.picked.let { it ?: own?.songKey } == key && soundOn && sound == uk.gcartee.encore.app.recap.SnippetState.PLAYING && !controller.userPaused) {
                controller.userPaused = true
            } else {
                if (!soundOn) setSound(true)
                controller.userPaused = false
                controller.picked = key
                // Asking again plays a finished snippet once more.
                snippets.show(askFor(key))
            }
        },
        playAlbum = {
            val album = pages.filterIsInstance<RecapPage.Album>().firstOrNull()?.album
            startMusic(view.library.albumSongs, 0, StartedFrom.ALBUM, view.library.albumId?.toString(), album?.name.orEmpty(), false)
        },
        playPlaylist = { shuffle ->
            val ids = view.library.playlist.mapNotNull { it.id }
            if (ids.isNotEmpty()) startMusic(ids, if (shuffle) ids.indices.random() else 0, StartedFrom.OTHER, null, playlistName, shuffle)
        },
        playFrom = { at ->
            val ids = view.library.playlist.mapNotNull { it.id }
            startMusic(ids, at, StartedFrom.OTHER, null, playlistName, false)
        },
        savePlaylist = {
            if (playlist != null && !saving && !saved) {
                saving = true
                scope.launch {
                    val result = RecapStore.saveTopSongs(host, recap, playlist)
                    saving = false
                    result.onSuccess { s ->
                        if (s.saved > 0) {
                            saved = true
                            haptics.perform(Haptic.Confirm)
                            toaster.show(
                                if (s.saved >= s.wanted) "Saved $playlistName to your library"
                                else "Saved ${s.saved} of ${s.wanted} songs. The rest aren't in your library now.",
                            )
                        } else {
                            toaster.show("None of these songs are in your library now")
                        }
                    }.onFailure { toaster.show(it.userMessage()) }
                }
            }
        },
        share = { if (capture == null) capture = Capture(it, save = false) },
        savePicture = { if (capture == null) capture = Capture(it, save = true) },
        toPlaylist = { pages.indexOfFirst { it is RecapPage.Playlist }.takeIf { it >= 0 }?.let(controller::go) },
        watchAgain = { controller.go(0) },
    )

    // Save: the picture waits here while the system's "save to" screen is open.
    var toSave by remember { mutableStateOf<Bitmap?>(null) }
    val saveTo = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("image/png")) { uri ->
        val picture = toSave
        toSave = null
        if (uri != null && picture != null) {
            scope.launch {
                RecapStore.save(context.applicationContext, picture, uri)
                    .onSuccess { toaster.show("Picture saved") }
                    .onFailure { toaster.show("Couldn't save the picture") }
            }
        }
    }

    val status = RecapStatus(
        still = still || tv,
        tv = tv,
        talkBack = talkBack,
        soundOn = soundOn,
        hearing = ask?.songKey,
        sound = sound,
        paused = controller.userPaused,
        chromeHidden = controller.hidden,
        startOver = resumedAt > 0 && index == resumedAt,
        saving = saving,
        saved = saved,
    )

    val focus = remember { FocusRequester() }
    LaunchedEffect(talkBack, tv, index) { if (!talkBack && !tv) runCatching { focus.requestFocus() } }
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val onCloseNow by rememberUpdatedState(onClose)
    val timed by rememberUpdatedState(page.seconds != null)

    SystemBarIconsFor(Color(view.tones(roleOf(page)).ground))
    Box(
        Modifier
            .fillMaxSize()
            .background(Color.Black)
            .blockTouches()
            // Board 41: arrow keys step, Space pauses, Escape closes. On a TV the remote's
            // arrows move between buttons instead; its media keys step and pause.
            .onPreviewKeyEvent { e ->
                if (e.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                when (e.key) {
                    Key.MediaNext -> { controller.next(); true }
                    Key.MediaPrevious -> { controller.previous(); true }
                    Key.MediaPlayPause, Key.MediaPlay, Key.MediaPause -> { controller.userPaused = !controller.userPaused; true }
                    Key.DirectionRight -> if (tv) false else { if (rtl) controller.previous() else controller.next(); true }
                    Key.DirectionLeft -> if (tv) false else { if (rtl) controller.next() else controller.previous(); true }
                    Key.Spacebar -> if (tv) false else { controller.userPaused = !controller.userPaused; true }
                    Key.Escape -> { onCloseNow(); true }
                    else -> false
                }
            }
            .let { if (talkBack || tv) it else it.focusRequester(focus).focusable() },
    ) {
        // The share picture is drawn first, under everything, and recorded.
        capture?.let { wantedPicture ->
            CapturePicture(view, wantedPicture.kind) { bitmap ->
                capture = null
                if (bitmap == null) {
                    toaster.show("Couldn't make the picture")
                } else if (wantedPicture.save) {
                    toSave = bitmap
                    val name = "Encore ${recap.label} ${wantedPicture.kind.name.lowercase()}.png"
                    runCatching { saveTo.launch(name) }.onFailure { toaster.show("Nothing on this device can save the picture") }
                } else {
                    scope.launch {
                        RecapStore.share(context, bitmap, recap.year, wantedPicture.kind.ordinal, recap.label).onFailure { toaster.show("Couldn't share the picture") }
                    }
                }
            }
        }

        val bars = WindowInsets.safeDrawing.asPaddingValues()
        val direction = LocalLayoutDirection.current
        // A TV may crop its edges: keep clear of them.
        val insets = if (tv) {
            PaddingValues(
                start = bars.calculateStartPadding(direction) + TV_SIDE_DP.dp,
                end = bars.calculateEndPadding(direction) + TV_SIDE_DP.dp,
                top = bars.calculateTopPadding() + TV_TOP_DP.dp,
                bottom = bars.calculateBottomPadding() + TV_TOP_DP.dp,
            )
        } else {
            bars
        }
        RecapScreen(
            view = view,
            index = index,
            status = status,
            actions = actions,
            progress = { controller.progress.floatValue },
            snippetProgress = { heard },
            insets = insets,
            modifier = Modifier
                .graphicsLayer {
                    if (!still) {
                        val pull = controller.dragY
                        translationY = pull
                        val s = 1f - (pull / size.height.coerceAtLeast(1f)).coerceIn(0f, 0.4f) * 0.25f
                        scaleX = s
                        scaleY = s
                    }
                }
                .semantics {
                    customActions = listOf(
                        CustomAccessibilityAction("Next screen") { controller.next() },
                        CustomAccessibilityAction("Previous screen") { controller.previous(); true },
                        CustomAccessibilityAction("Close") { onCloseNow(); true },
                    )
                }
                // Taps step through the timed screens, a hold pauses and a swipe down closes
                // (board 39, item 6). A tap a button or a list took is theirs.
                .pointerInput(controller, rtl) {
                    val slop = viewConfiguration.touchSlop
                    val closeAt = CLOSE_PULL_DP.dp.toPx()
                    awaitEachGesture {
                        val down = awaitFirstDown(requireUnconsumed = false)
                        val id = down.id
                        controller.held = true
                        var state = 0
                        var up: PointerInputChange? = null
                        var moved = Offset.Zero
                        var dragging = false
                        var lastTime = down.uptimeMillis
                        var hideArmed = true
                        while (state == 0) {
                            val e = if (hideArmed) {
                                withTimeoutOrNull((down.uptimeMillis + HOLD_HIDES_MS - lastTime).coerceAtLeast(1L)) { awaitPointerEvent() }
                            } else {
                                awaitPointerEvent()
                            }
                            if (e == null) {
                                hideArmed = false
                                if (!dragging && timed) controller.hidden = true
                                continue
                            }
                            val c = e.changes.firstOrNull { it.id == id }
                            if (c == null) {
                                state = 2
                            } else if (!c.pressed) {
                                up = c
                                state = 1
                            } else {
                                lastTime = c.uptimeMillis
                                moved = c.position - down.position
                                if (!dragging && !c.isConsumed && moved.y > slop && moved.y > abs(moved.x)) dragging = true
                                if (dragging) {
                                    controller.dragY = moved.y.coerceAtLeast(0f)
                                    c.consume()
                                }
                            }
                        }
                        controller.held = false
                        controller.hidden = false
                        if (dragging) {
                            if (controller.dragY > closeAt) {
                                onCloseNow()
                            } else {
                                val startY = controller.dragY
                                scope.launch { animate(startY, 0f) { v, _ -> controller.dragY = v } }
                            }
                            return@awaitEachGesture
                        }
                        val u = up ?: return@awaitEachGesture
                        val quick = u.uptimeMillis - down.uptimeMillis <= Timing.tapMaxMs
                        if (!timed || !quick || u.isConsumed || moved.getDistance() > slop) return@awaitEachGesture
                        if (!RecapRules.tapCounts(SystemClock.uptimeMillis() - controller.shownAt)) return@awaitEachGesture
                        when (RecapRules.tapZone(down.position.x, size.width.toFloat(), rtl)) {
                            RecapRules.Tap.BACK -> controller.previous()
                            RecapRules.Tap.FORWARD -> controller.next()
                        }
                    }
                },
        )
    }
}

private const val TV_SIDE_DP = 24
private const val TV_TOP_DP = 12

/** TalkBack (or any touch exploration) is on: nothing moves on or plays by itself. */
@Composable
private fun rememberTalkBack(): Boolean {
    val context = LocalContext.current
    val am = remember(context) { context.getSystemService(AccessibilityManager::class.java) }
    var on by remember { mutableStateOf(am?.isTouchExplorationEnabled == true) }
    DisposableEffect(am) {
        val listener = AccessibilityManager.TouchExplorationStateChangeListener { on = it }
        am?.addTouchExplorationStateChangeListener(listener)
        onDispose { am?.removeTouchExplorationStateChangeListener(listener) }
    }
    return on
}

private fun Context.lifecycleOwner(): LifecycleOwner? = when (this) {
    is LifecycleOwner -> this
    is ContextWrapper -> baseContext.lifecycleOwner()
    else -> null
}

/** The app is in front: the story, its sound and its motion stop in the background. */
@Composable
private fun rememberResumed(): Boolean {
    val context = LocalContext.current
    var resumed by remember { mutableStateOf(true) }
    DisposableEffect(context) {
        val owner = context.lifecycleOwner()
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME) resumed = true
            if (event == Lifecycle.Event.ON_PAUSE) resumed = false
        }
        owner?.lifecycle?.addObserver(observer)
        onDispose { owner?.lifecycle?.removeObserver(observer) }
    }
    return resumed
}
