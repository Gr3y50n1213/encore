package uk.gcartee.encore.wear

import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.pager.VerticalPager
import android.content.ComponentName
import android.content.Intent
import android.provider.Settings
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.core.content.ContextCompat
import androidx.media3.common.Player
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import androidx.wear.compose.foundation.lazy.ScalingLazyColumn
import androidx.wear.compose.material3.Button
import androidx.wear.compose.material3.ButtonDefaults
import androidx.wear.compose.material3.MaterialTheme
import androidx.wear.compose.material3.Text
import uk.gcartee.encore.wearlink.OutputChoice
import uk.gcartee.encore.wearlink.WearCommand

/** One full-width button with a name and, below it, a line. */
@Composable
fun WideButton(label: String, onClick: () -> Unit, line: String? = null, lit: Boolean = false, enabled: Boolean = true) {
    val second: (@Composable RowScope.() -> Unit)? =
        if (line == null) null else { { Text(line, maxLines = 1, overflow = TextOverflow.Ellipsis) } }
    Button(
        onClick = onClick,
        enabled = enabled,
        modifier = Modifier.fillMaxWidth(),
        colors = if (lit) ButtonDefaults.buttonColors() else ButtonDefaults.filledTonalButtonColors(),
        secondaryLabel = second,
        label = { Text(label, maxLines = 2, overflow = TextOverflow.Ellipsis) },
    )
}

@Composable
private fun Heading(text: String) {
    Text(text, style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center, modifier = Modifier.semantics { heading() })
}

@Composable
private fun Words(text: String) {
    Text(text, style = MaterialTheme.typography.bodySmall, textAlign = TextAlign.Center)
}

/** ADR android-0017: "Play on": the places the phone's own sheet lists; a tap moves the music. */
@Composable
fun PlayOnScreen(locked: Boolean, send: (WearCommand) -> Unit) {
    val outputs by WatchStore.outputs.collectAsState()
    val notice by WatchStore.notice.collectAsState()
    LaunchedEffect(locked) { if (!locked) send(WearCommand.ListOutputs) }
    ScalingLazyColumn(Modifier.fillMaxSize()) {
        item { Heading(stringResource(R.string.play_on)) }
        if (locked) {
            // Device names are personal: nothing on a locked watch.
            item { Words(stringResource(R.string.unlock_to_see)) }
        } else {
            notice?.let { n -> item { Words(n.text) } }
            val list = outputs
            list?.choices.orEmpty().forEach { choice ->
                item {
                    WideButton(
                        choice.name,
                        onClick = { send(WearCommand.PlayOn(choice.id)) },
                        line = when {
                            choice.active -> stringResource(R.string.playing_here)
                            choice.offline -> stringResource(R.string.offline)
                            choice.id.startsWith(OutputChoice.TV) -> stringResource(R.string.tv)
                            else -> null
                        },
                        lit = choice.active,
                        enabled = !choice.offline,
                    )
                }
            }
            if (list == null || list.searching) item { Words(stringResource(R.string.looking)) }
            item { WideButton(stringResource(R.string.look_again), onClick = { send(WearCommand.ListOutputs) }) }
        }
    }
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
    var removing by remember { mutableStateOf(false) }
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
        ScalingLazyColumn(Modifier.fillMaxSize()) {
            item { Heading(stringResource(R.string.on_this_watch)) }
            if (needsHeadphones) {
                item { Words(stringResource(R.string.connect_headphones)) }
                item {
                    WideButton(stringResource(R.string.bluetooth), onClick = {
                        runCatching { context.startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS)) }
                    })
                }
            }
            if (songs.isEmpty()) item { Words(stringResource(R.string.nothing_kept)) }
            if (locked) {
                // Titles are personal: a locked watch plays them without showing them.
                if (songs.isNotEmpty()) {
                    item { Words(stringResource(R.string.unlock_to_see)) }
                    item { WideButton(stringResource(R.string.play_all), onClick = { playFrom(0) }) }
                }
            } else {
                songs.forEachIndexed { index, song ->
                    item {
                        WideButton(song.title, onClick = { playFrom(index) }, line = song.artist, lit = song.key == current)
                    }
                }
                if (songs.isNotEmpty()) {
                    item {
                        // Two taps: the first asks.
                        WideButton(stringResource(if (removing) R.string.remove_all_sure else R.string.remove_all), onClick = {
                            if (removing) {
                                controller?.clearMediaItems()
                                KeptStore.removeAll(context)
                            }
                            removing = !removing
                        })
                    }
                }
            }
        }
    }
    val player = controller
    if (player == null || current == null || needsHeadphones) {
        list()
    } else {
        // Page one is the player, swipe up for the songs.
        val pager = rememberPagerState(pageCount = { 2 })
        VerticalPager(state = pager, modifier = Modifier.fillMaxSize()) { page ->
            if (page == 0) {
                KeptNowPlaying(songs.firstOrNull { it.key == current }, playing, locked, player, onPlayPause = {
                    if (playing) player.pause() else ready()?.play()
                })
            } else {
                list()
            }
        }
    }
}
