package uk.gcartee.encore.wear

import android.os.SystemClock
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.wear.compose.material3.FilledTonalIconButton
import androidx.wear.compose.material3.Icon
import androidx.wear.compose.material3.IconButtonDefaults
import androidx.wear.compose.material3.IconToggleButton
import androidx.wear.compose.material3.IconToggleButtonDefaults
import androidx.wear.compose.material3.MaterialTheme

/**
 * Mock-up 50's controls with the phone's proportions (board 35): three separate buttons of one
 * height, Play the widest. Previous and Next are tonal, round at the end their arrow points to
 * and 10 dp beside Play. Play is round while paused and a rounded square while playing, tighter
 * while pressed.
 */
@Composable
fun Transport(playing: Boolean, onPrevious: () -> Unit, onPlayPause: () -> Unit, onNext: () -> Unit, modifier: Modifier = Modifier) {
    val small = smallWatch()
    val height = if (small) 48.dp else 52.dp
    val skip = if (small) 40.dp else 48.dp
    val play = if (small) 52.dp else 62.dp
    Row(
        modifier,
        horizontalArrangement = Arrangement.spacedBy(if (small) 4.dp else 5.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Skip(next = false, width = skip, height = height, onClick = onPrevious)
        val tap = debounced(onPlayPause)
        val label = stringResource(if (playing) R.string.pause else R.string.play)
        val colour = MaterialTheme.colorScheme.primary
        val glyph = MaterialTheme.colorScheme.onPrimary
        IconToggleButton(
            checked = playing,
            onCheckedChange = { tap() },
            modifier = Modifier.size(width = play, height = height).semantics { contentDescription = label },
            shapes = IconToggleButtonDefaults.variantAnimatedShapes(
                uncheckedShape = RoundedCornerShape(percent = 50),
                checkedShape = RoundedCornerShape(height / 3),
            ),
            // The same colour playing and paused: only the shape and the glyph tell them apart.
            colors = IconToggleButtonDefaults.colors(
                checkedContainerColor = colour,
                checkedContentColor = glyph,
                uncheckedContainerColor = colour,
                uncheckedContentColor = glyph,
            ),
        ) {
            Icon(
                painterResource(if (playing) R.drawable.sym_pause_fill else R.drawable.sym_play_arrow_fill),
                contentDescription = null,
                modifier = Modifier.size(28.dp),
            )
        }
        Skip(next = true, width = skip, height = height, onClick = onNext)
    }
}

@Composable
private fun Skip(next: Boolean, width: Dp, height: Dp, onClick: () -> Unit) {
    fun shape(inner: Dp): RoundedCornerShape {
        val round = height / 2
        return if (next) {
            RoundedCornerShape(topStart = inner, topEnd = round, bottomEnd = round, bottomStart = inner)
        } else {
            RoundedCornerShape(topStart = round, topEnd = inner, bottomEnd = inner, bottomStart = round)
        }
    }
    val tap = debounced(onClick)
    FilledTonalIconButton(
        onClick = tap,
        modifier = Modifier.size(width = width, height = height),
        shapes = IconButtonDefaults.animatedShapes(shape = shape(INNER), pressedShape = shape(PRESSED_INNER)),
        colors = IconButtonDefaults.filledTonalIconButtonColors(containerColor = Panel, contentColor = Words),
    ) {
        Icon(
            painterResource(if (next) R.drawable.sym_skip_next_fill else R.drawable.sym_skip_previous_fill),
            contentDescription = stringResource(if (next) R.string.next else R.string.previous),
        )
    }
}

/** One tap, one command (the phone's 200 ms transport debounce), with a touch to feel. */
@Composable
private fun debounced(action: () -> Unit): () -> Unit {
    val haptics = LocalHapticFeedback.current
    val last = remember { longArrayOf(0L) }
    return {
        val now = SystemClock.uptimeMillis()
        if (now - last[0] >= DEBOUNCE_MS) {
            last[0] = now
            haptics.performHapticFeedback(HapticFeedbackType.ContextClick)
            action()
        }
    }
}

private val INNER = 10.dp
private val PRESSED_INNER = 4.dp
private const val DEBOUNCE_MS = 200L
