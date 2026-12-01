package uk.gcartee.encore.wear

import android.content.ComponentName
import android.content.Intent
import android.provider.Settings
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import androidx.media3.common.Player
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import androidx.wear.compose.foundation.lazy.rememberTransformingLazyColumnState
import androidx.wear.compose.foundation.pager.VerticalPager
import androidx.wear.compose.foundation.pager.rememberPagerState
import androidx.wear.compose.material3.AnimatedPage
import androidx.wear.compose.material3.ButtonDefaults
import androidx.wear.compose.material3.CircularProgressIndicator
import androidx.wear.compose.material3.PagerScaffoldDefaults
import androidx.wear.compose.material3.ScreenScaffold
import androidx.wear.compose.material3.VerticalPagerScaffold
import uk.gcartee.encore.wearlink.KeptSong
import uk.gcartee.encore.wearlink.OutputChoice
import uk.gcartee.encore.wearlink.WearCommand

/** ADR android-0017: "Play on": the places the phone's own sheet lists; a tap moves the music. */
@Composable
fun PlayOnScreen(locked: Boolean, send: (WearCommand) -> Unit) {
    val outputs by WatchStore.outputs.collectAsState()
    val notice by WatchStore.notice.collectAsState()
    LaunchedEffect(locked) { if (!locked) send(WearCommand.ListOutputs) }
    val again = stringResource(R.string.look_again)
    WatchList(
        edge = if (locked) null else { { FootButton(R.drawable.sym_refresh, again) { send(WearCommand.ListOutputs) } } },
    ) { spec ->
        item { Heading(spec, stringResource(R.string.play_on)) }
        if (locked) {
            // Device names are personal: nothing on a locked watch.
            item { Sentence(stringResource(R.string.unlock_to_see)) }
        } else {
            notice?.let { n -> item { Sentence(n.text) } }
            val list = outputs
            list?.choices.orEmpty().distinctBy { it.id }.forEach { choice ->
                item(key = choice.id) {
                    WideButton(
                        spec,
                        choice.name,
                        onClick = { send(WearCommand.PlayOn(choice.id)) },
                        icon = outputIcon(choice.id),
                        line = when {
                            choice.active -> stringResource(R.string.playing_here)
                            choice.offline -> stringResource(R.string.offline)
                            choice.id.startsWith(OutputChoice.TV) -> stringResource(R.string.tv)
                            else -> null
                        },
                        colors = if (choice.active) ButtonDefaults.buttonColors() else null,
                        enabled = !choice.offline,
                    )
                }
            }
            if (list == null || list.searching) {
                item {
                    Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
                        Box(Modifier.size(28.dp)) { CircularProgressIndicator(strokeWidth = 3.dp) }
                        Sentence(stringResource(R.string.looking))
                    }
                }
            }
        }
    }
}

/** The phone, one of the profile's other devices, or a TV. */
private fun outputIcon(id: String): Int = when {
    id == OutputChoice.HERE -> R.drawable.sym_phone_android
    id.startsWith(OutputChoice.TV) -> R.drawable.sym_tv
    else -> R.drawable.sym_devices
}

/**
 * ADR android-0017: the songs kept on the watch, played by the watch itself to headphones,
 * with or without the phone.
 */
@Composable
fun KeptScreen(locked: Boolean) {
    val context = LocalContext.current
    val songs by KeptStore.songs.collectAsState()
    var controller by remember { mutableStateOf<MediaController?>(null) }
    var current by remember { mutableStateOf<String?>(null) }
    var playing by remember { mutableStateOf(false) }
    var needsHeadphones by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { KeptStore.load(context) }
    DisposableEffect(Unit) {
        val future = MediaController.Builder(context, SessionToken(context, ComponentName(context, KeptPlayerService::class.java))).buildAsync()
        val listener = object : Player.Listener {
            override fun onEvents(player: Player, events: Player.Events) {
                current = player.currentMediaItem?.mediaId
                playing = player.isPlaying
            }
        }
        future.addListener({
            runCatching { future.get() }.onSuccess {
                it.addListener(listener)
                current = it.currentMediaItem?.mediaId
                playing = it.isPlaying
                controller = it
            }
        }, ContextCompat.getMainExecutor(context))
        onDispose {
            controller?.removeListener(listener)
            controller = null
            MediaController.releaseFuture(future)
        }
    }

    fun ready(): MediaController? {
        needsHeadphones = !headphonesConnected(context)
        return controller.takeIf { !needsHeadphones }
    }

    fun playFrom(index: Int) {
        val player = ready() ?: return
        player.setMediaItems(songs.map { keptItem(context, it) }, index, 0L)
        player.prepare()
        player.play()
    }

    val list: @Composable () -> Unit = {
        KeptList(
            songs = songs,
            locked = locked,
            current = current,
            needsHeadphones = needsHeadphones,
            onBluetooth = { runCatching { context.startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS)) } },
            onPlay = { playFrom(it) },
            onRemove = { KeptStore.remove(context, it) },
            onRemoveAll = {
                controller?.clearMediaItems()
                KeptStore.removeAll(context)
            },
        )
    }
    val player = controller
    if (player == null || current == null || needsHeadphones) {
        list()
    } else {
        // Page one is the player, swipe up for the songs.
        val pager = rememberPagerState(pageCount = { 2 })
        VerticalPagerScaffold(pagerState = pager, pageIndicatorAnimationSpec = PagerScaffoldDefaults.FadeOutAnimationSpec) {
            VerticalPager(state = pager, rotaryScrollableBehavior = null) { page ->
                AnimatedPage(pageIndex = page, pagerState = pager) {
                    if (page == 0) {
                        ScreenScaffold(timeText = {}) {
                            KeptNowPlaying(songs.firstOrNull { it.key == current }, playing, locked, player, onPlayPause = {
                                if (playing) player.pause() else ready()?.play()
                            })
                        }
                    } else {
                        list()
                    }
                }
            }
        }
    }
}

/**
 * The kept songs. A tap plays from there; a long press takes one song off the watch, and
 * "Remove all" all of them, each after a second tap.
 */
@Composable
private fun KeptList(
    songs: List<KeptSong>,
    locked: Boolean,
    current: String?,
    needsHeadphones: Boolean,
    onBluetooth: () -> Unit,
    onPlay: (Int) -> Unit,
    onRemove: (String) -> Unit,
    onRemoveAll: () -> Unit,
) {
    var removingAll by remember { mutableStateOf(false) }
    var removing by remember { mutableStateOf<String?>(null) }
    val state = rememberTransformingLazyColumnState()
    // "Connect headphones" comes in at the top: bring it into view (the second item).
    LaunchedEffect(needsHeadphones) { if (needsHeadphones) state.scrollToItem(1) }
    WatchList(state = state) { spec ->
        item { Heading(spec, stringResource(R.string.on_this_watch)) }
        if (needsHeadphones) {
            item { Sentence(stringResource(R.string.connect_headphones), Words) }
            item {
                WideButton(
                    spec,
                    stringResource(R.string.bluetooth),
                    icon = R.drawable.sym_headphones,
                    colors = ButtonDefaults.buttonColors(),
                    onClick = onBluetooth,
                )
            }
        }
        if (songs.isEmpty()) item { Sentence(stringResource(R.string.nothing_kept)) }
        if (locked) {
            // Titles are personal: a locked watch plays them without showing them.
            if (songs.isNotEmpty()) {
                item { Sentence(stringResource(R.string.unlock_to_see)) }
                item {
                    WideButton(spec, stringResource(R.string.play_all), icon = R.drawable.sym_play_arrow_fill, onClick = { onPlay(0) })
                }
            }
        } else {
            songs.forEachIndexed { index, song ->
                item(key = song.key) {
                    if (removing == song.key) {
                        WideButton(
                            spec,
                            stringResource(R.string.remove_song),
                            icon = R.drawable.sym_delete,
                            line = song.title,
                            colors = ButtonDefaults.buttonColors(),
                            onClick = {
                                removing = null
                                onRemove(song.key)
                            },
                        )
                    } else {
                        WideButton(
                            spec,
                            song.title,
                            icon = if (song.key == current) R.drawable.sym_graphic_eq else null,
                            line = song.artist,
                            colors = if (song.key == current) ButtonDefaults.buttonColors() else null,
                            onClick = {
                                removing = null
                                onPlay(index)
                            },
                            onLongClick = { removing = song.key },
                            longClickLabel = stringResource(R.string.remove_from_watch),
                        )
                    }
                }
            }
            if (songs.isNotEmpty()) {
                item {
                    // Two taps: the first asks.
                    WideButton(
                        spec,
                        stringResource(if (removingAll) R.string.remove_all_sure else R.string.remove_all),
                        icon = R.drawable.sym_delete,
                        colors = if (removingAll) ButtonDefaults.buttonColors() else ButtonDefaults.childButtonColors(),
                        onClick = {
                            if (removingAll) onRemoveAll()
                            removingAll = !removingAll
                        },
                    )
                }
            }
        }
    }
}
