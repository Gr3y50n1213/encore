package uk.gcartee.encore.wear

import android.provider.Settings
import androidx.compose.foundation.MarqueeSpacing
import androidx.compose.foundation.basicMarquee
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.wear.compose.material3.Text

/**
 * A song's or artist's name on a watch player: one line, so nothing moves with the name. A
 * name too wide holds [HOLD_MS], glides calmly round to its start, holds again, and so on;
 * with animations off it ends in "..." instead. The phone's players follow the same rule.
 */
@Composable
fun SongName(text: String, style: TextStyle, color: Color, modifier: Modifier = Modifier) {
    val resolver = LocalContext.current.contentResolver
    val still = remember(resolver) { Settings.Global.getFloat(resolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f }
    Text(
        text,
        style = style,
        color = color,
        maxLines = 1,
        softWrap = false,
        textAlign = TextAlign.Center,
        overflow = if (still) TextOverflow.Ellipsis else TextOverflow.Clip,
        modifier = if (still) {
            modifier
        } else {
            modifier.basicMarquee(
                iterations = Int.MAX_VALUE,
                initialDelayMillis = HOLD_MS,
                repeatDelayMillis = HOLD_MS,
                spacing = MarqueeSpacing(GAP_DP.dp),
                velocity = GLIDE_DP.dp,
            )
        },
    )
}

private const val HOLD_MS = 2_000
private const val GLIDE_DP = 24
private const val GAP_DP = 32
