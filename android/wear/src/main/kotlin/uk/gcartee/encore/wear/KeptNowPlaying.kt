package uk.gcartee.encore.wear

import android.media.AudioManager
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.rotary.onRotaryScrollEvent
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.media3.common.Player
import androidx.wear.compose.material3.CompactButton
import androidx.wear.compose.material3.FilledIconButton
import androidx.wear.compose.material3.FilledTonalIconButton
import androidx.wear.compose.material3.Icon
import androidx.wear.compose.material3.IconButtonDefaults
import androidx.wear.compose.material3.MaterialTheme
import androidx.wear.compose.material3.Text
import kotlinx.coroutines.delay
import uk.gcartee.encore.wearlink.KeptSong

/** How far into a song of [durationMs] the position [positionMs] is, 0 to 1. */
fun keptProgress(positionMs: Long, durationMs: Long): Float =
    if (durationMs <= 0) 0f else (positionMs.toFloat() / durationMs).coerceIn(0f, 1f)

/**
 * ADR android-0018: the player for a song kept on the watch: the ring round the edge shows
 * how far into it, ten seconds back or on, and the crown or bezel sets the watch's own
 * volume. A locked watch shows no titles.
 */
@Composable
fun KeptNowPlaying(song: KeptSong?, playing: Boolean, locked: Boolean, player: Player, onPlayPause: () -> Unit) {
    val context = LocalContext.current
    val focus = remember { FocusRequester() }
    val turned = remember { mutableFloatStateOf(0f) }
    val lastStep = remember { mutableLongStateOf(0L) }
    LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
    val progress by produceState(0f, song?.key, playing) {
        while (true) {
            value = keptProgress(player.currentPosition, song?.durationMs ?: player.duration)
            delay(TICK_MS)
        }
    }
    val volumeHint = stringResource(R.string.watch_volume_hint)
    Box(
        Modifier
            .fillMaxSize()
            .onRotaryScrollEvent { event ->
                turned.floatValue += event.verticalScrollPixels
                val at = System.currentTimeMillis()
                if (kotlin.math.abs(turned.floatValue) >= STEP_PX && at - lastStep.longValue >= STEP_GAP_MS) {
                    context.getSystemService(AudioManager::class.java)?.adjustStreamVolume(
                        AudioManager.STREAM_MUSIC,
                        if (turned.floatValue > 0) AudioManager.ADJUST_RAISE else AudioManager.ADJUST_LOWER,
                        AudioManager.FLAG_SHOW_UI,
                    )
                    turned.floatValue = 0f
                    lastStep.longValue = at
                }
                true
            }
            .focusRequester(focus)
            .focusable()
            .semantics { contentDescription = volumeHint },
        contentAlignment = Alignment.Center,
    ) {
        val label = stringResource(R.string.progress, (progress * 100).toInt())
        val ring = MaterialTheme.colorScheme.primary
        Canvas(Modifier.fillMaxSize().padding(4.dp).semantics { contentDescription = label }) {
            val stroke = 4.dp.toPx()
            val topLeft = Offset(stroke / 2, stroke / 2)
            val arc = Size(size.width - stroke, size.height - stroke)
            drawArc(ring.copy(alpha = 0.18f), 0f, 360f, useCenter = false, topLeft = topLeft, size = arc, style = Stroke(stroke))
            if (progress > 0f) {
                drawArc(ring, -90f, 360f * progress, useCenter = false, topLeft = topLeft, size = arc, style = Stroke(stroke, cap = StrokeCap.Round))
            }
        }
        Column(Modifier.fillMaxWidth().padding(horizontal = 28.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            if (!locked && song != null) {
                SongName(song.artist, MaterialTheme.typography.labelSmall, MaterialTheme.colorScheme.onSurfaceVariant)
                SongName(song.title, MaterialTheme.typography.titleMedium, MaterialTheme.colorScheme.onSurface)
            } else {
                Text(stringResource(R.string.app_name), style = MaterialTheme.typography.titleMedium)
            }
            Spacer(Modifier.height(6.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                FilledTonalIconButton(onClick = { player.seekToPrevious() }, modifier = Modifier.size(48.dp)) {
                    Icon(painterResource(R.drawable.sym_skip_previous_fill), contentDescription = stringResource(R.string.previous))
                }
                FilledIconButton(
                    onClick = onPlayPause,
                    modifier = Modifier.size(52.dp),
                    shapes = IconButtonDefaults.shapes(RoundedCornerShape(18.dp)),
                ) {
                    Icon(
                        painterResource(if (playing) R.drawable.sym_pause_fill else R.drawable.sym_play_arrow_fill),
                        contentDescription = stringResource(if (playing) R.string.pause else R.string.play),
                    )
                }
                FilledTonalIconButton(onClick = { player.seekToNextMediaItem() }, modifier = Modifier.size(48.dp)) {
                    Icon(painterResource(R.drawable.sym_skip_next_fill), contentDescription = stringResource(R.string.next))
                }
            }
            Spacer(Modifier.height(4.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                val back = stringResource(R.string.back_ten)
                val on = stringResource(R.string.on_ten)
                CompactButton(
                    onClick = { player.seekBack() },
                    modifier = Modifier.semantics { contentDescription = back },
                    label = { Text("-10 s") },
                )
                CompactButton(
                    onClick = { player.seekForward() },
                    modifier = Modifier.semantics { contentDescription = on },
                    label = { Text("+10 s") },
                )
            }
        }
    }
}

private const val TICK_MS = 500L
private const val STEP_PX = 48f
private const val STEP_GAP_MS = 120L
