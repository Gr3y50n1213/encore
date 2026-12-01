package uk.gcartee.encore.wear

import androidx.compose.foundation.MarqueeSpacing
import androidx.compose.foundation.basicMarquee
import androidx.compose.foundation.layout.height
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.wear.compose.material3.Text

/** Whether [text] reads right to left: its first letter with a direction of its own says. */
fun isRightToLeft(text: String): Boolean {
    var i = 0
    while (i < text.length) {
        val letter = text.codePointAt(i)
        when (Character.getDirectionality(letter)) {
            Character.DIRECTIONALITY_LEFT_TO_RIGHT -> return false
            Character.DIRECTIONALITY_RIGHT_TO_LEFT, Character.DIRECTIONALITY_RIGHT_TO_LEFT_ARABIC -> return true
        }
        i += Character.charCount(letter)
    }
    return false
}

/**
 * A song's or artist's name on a watch player: one line, always the same height, so nothing
 * moves with the name. A name too wide holds [HOLD_MS], glides calmly round to its start,
 * holds again, and so on; with animations off it ends in "..." instead. A name written right
 * to left starts, and glides, from the right. The phone's players follow the same rule.
 */
@Composable
fun SongName(text: String, style: TextStyle, color: Color, modifier: Modifier = Modifier) {
    val still = animationsOff()
    // A name in another script can ask for a taller line. Every name gets the line a plain one
    // needs at this size (large text included), so the height never follows the name.
    val measurer = rememberTextMeasurer()
    val density = LocalDensity.current
    val line = remember(style, density) { with(density) { measurer.measure(PLAIN, style, maxLines = 1).size.height.toDp() } }
    val direction = if (isRightToLeft(text)) LayoutDirection.Rtl else LayoutDirection.Ltr
    CompositionLocalProvider(LocalLayoutDirection provides direction) {
        val fixed = modifier.height(line)
        Text(
            text,
            style = style,
            color = color,
            maxLines = 1,
            softWrap = false,
            textAlign = TextAlign.Center,
            overflow = if (still) TextOverflow.Ellipsis else TextOverflow.Clip,
            modifier = if (still) {
                fixed
            } else {
                fixed.basicMarquee(
                    iterations = Int.MAX_VALUE,
                    initialDelayMillis = HOLD_MS,
                    repeatDelayMillis = HOLD_MS,
                    spacing = MarqueeSpacing(GAP_DP.dp),
                    velocity = GLIDE_DP.dp,
                )
            },
        )
    }
}

/** A name with a tall letter and a deep one. */
private const val PLAIN = "Ág"
private const val HOLD_MS = 2_000
private const val GLIDE_DP = 24
private const val GAP_DP = 32
