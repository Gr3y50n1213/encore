package uk.gcartee.encore.wear

import android.media.AudioManager
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.rotary.onRotaryScrollEvent
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.media3.common.Player
import androidx.wear.compose.foundation.requestFocusOnHierarchyActive
import androidx.wear.compose.material3.Icon
import androidx.wear.compose.material3.IconButton
import androidx.wear.compose.material3.IconButtonDefaults
import androidx.wear.compose.material3.MaterialTheme
import androidx.wear.compose.material3.touchTargetAwareSize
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
    val turned = remember { mutableFloatStateOf(0f) }
    val lastStep = remember { mutableLongStateOf(0L) }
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
            .requestFocusOnHierarchyActive()
            .focusable()
            .semantics { contentDescription = volumeHint },
        contentAlignment = Alignment.Center,
    ) {
        WavyRing(progress, playing)
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
            if (!locked && song != null) {
                SongName(song.artist, MaterialTheme.typography.labelSmall, Muted, Modifier.fillMaxWidth(ARTIST_WIDTH))
                SongName(
                    song.title,
                    MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.SemiBold),
                    Words,
                    Modifier.fillMaxWidth(TITLE_WIDTH).semantics { heading() },
                )
            } else {
                MarkAndSentence(stringResource(R.string.app_name))
            }
            Spacer(Modifier.height(4.dp))
            Transport(
                playing = playing,
                onPrevious = { player.seekToPrevious() },
                onPlayPause = onPlayPause,
                onNext = { player.seekToNextMediaItem() },
            )
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Seek(R.drawable.sym_replay_10, stringResource(R.string.back_ten)) { player.seekBack() }
                Seek(R.drawable.sym_forward_10, stringResource(R.string.on_ten)) { player.seekForward() }
            }
        }
    }
}

/** Ten seconds back or on. */
@Composable
private fun Seek(icon: Int, label: String, onClick: () -> Unit) {
    IconButton(onClick = onClick, modifier = Modifier.touchTargetAwareSize(IconButtonDefaults.ExtraSmallButtonSize)) {
        Icon(painterResource(icon), contentDescription = label, tint = Muted, modifier = Modifier.size(24.dp))
    }
}

private const val ARTIST_WIDTH = 0.58f
private const val TITLE_WIDTH = 0.7f
private const val TICK_MS = 500L
private const val STEP_PX = 48f
private const val STEP_GAP_MS = 120L
