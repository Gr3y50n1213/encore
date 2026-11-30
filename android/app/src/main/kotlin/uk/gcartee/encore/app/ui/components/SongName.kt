package uk.gcartee.encore.app.ui.components

import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.runtime.remember
import androidx.compose.foundation.MarqueeSpacing
import androidx.compose.foundation.basicMarquee
import androidx.compose.foundation.layout.height
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import uk.gcartee.encore.app.ui.onboarding.reduceMotion

/**
 * A name in a player (the song, its artist): one line, always the same height, so nothing
 * moves when the song changes. Only a name too wide for its place scrolls: it holds
 * [HOLD_MS], glides at a calm [GLIDE_DP] a second until it comes round to its start, holds
 * again, and so on. With animations off (and out of sight) it ends in "..." instead. The
 * desktop app follows the same rule.
 */
@Composable
fun SongName(
    text: String,
    modifier: Modifier = Modifier,
    style: TextStyle = LocalTextStyle.current,
    color: Color = Color.Unspecified,
) {
    val moves = !reduceMotion() && !LocalCovered.current
    // A name in another script can ask for a taller line. Every name gets the line a plain
    // one needs at this size (large text included), so the height never follows the name.
    val merged = LocalTextStyle.current.merge(style)
    val measurer = rememberTextMeasurer()
    val density = LocalDensity.current
    val line = remember(merged, density) { with(density) { measurer.measure(PLAIN, merged, maxLines = 1).size.height.toDp() } }
    val fixed = modifier.height(line)
    Text(
        text,
        style = style,
        color = color,
        maxLines = 1,
        softWrap = false,
        overflow = if (moves) TextOverflow.Clip else TextOverflow.Ellipsis,
        modifier = if (moves) {
            fixed.basicMarquee(
                iterations = Int.MAX_VALUE,
                initialDelayMillis = HOLD_MS,
                repeatDelayMillis = HOLD_MS,
                spacing = MarqueeSpacing(GAP_DP.dp),
                velocity = GLIDE_DP.dp,
            )
        } else {
            fixed
        },
    )
}

/** A name with a tall letter and a deep one. */
private const val PLAIN = "Ág"
private const val HOLD_MS = 2_000
private const val GLIDE_DP = 30
private const val GAP_DP = 48
