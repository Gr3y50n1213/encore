package uk.gcartee.encore.app.ui.input

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.PointerType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupPositionProvider
import androidx.compose.ui.window.PopupProperties
import kotlinx.coroutines.delay
import uk.gcartee.encore.app.ui.theme.LocalEncoreType

/**
 * A tooltip for a mouse or trackpad resting on an icon button (ADR android-0019). Only a
 * pointer shows it: a long press keeps its own meaning (the skip buttons scan), and
 * TalkBack already reads the button's name.
 */
@Composable
fun HoverTip(label: String, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    var over by remember { mutableStateOf(false) }
    var shown by remember { mutableStateOf(false) }
    LaunchedEffect(over) {
        shown = false
        if (over) {
            delay(TIP_DELAY_MS)
            shown = true
        }
    }
    Box(
        modifier.pointerInput(Unit) {
            awaitPointerEventScope {
                while (true) {
                    val event = awaitPointerEvent(PointerEventPass.Initial)
                    if (event.changes.any { it.type != PointerType.Mouse }) continue
                    when (event.type) {
                        PointerEventType.Enter -> over = true
                        // A click has said what the button is for.
                        PointerEventType.Exit, PointerEventType.Press -> over = false
                    }
                }
            }
        },
        propagateMinConstraints = true,
    ) {
        content()
        if (shown) {
            val gap = with(LocalDensity.current) { TIP_GAP_DP.dp.roundToPx() }
            val place = remember(gap) { AboveOrBelow(gap) }
            Popup(popupPositionProvider = place, properties = PopupProperties(focusable = false)) {
                Surface(
                    color = MaterialTheme.colorScheme.inverseSurface,
                    contentColor = MaterialTheme.colorScheme.inverseOnSurface,
                    shape = RoundedCornerShape(TIP_RADIUS_DP.dp),
                    modifier = Modifier.testTag("hover-tip"),
                ) {
                    Text(label, style = LocalEncoreType.current.caption, modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp))
                }
            }
        }
    }
}

/** Centred above the button; below it where there is no room, and never off the window. */
private class AboveOrBelow(private val gap: Int) : PopupPositionProvider {
    override fun calculatePosition(anchorBounds: IntRect, windowSize: IntSize, layoutDirection: LayoutDirection, popupContentSize: IntSize): IntOffset {
        val x = (anchorBounds.left + (anchorBounds.width - popupContentSize.width) / 2)
            .coerceIn(0, (windowSize.width - popupContentSize.width).coerceAtLeast(0))
        val above = anchorBounds.top - popupContentSize.height - gap
        return IntOffset(x, if (above >= 0) above else anchorBounds.bottom + gap)
    }
}

private const val TIP_DELAY_MS = 500L
private const val TIP_GAP_DP = 8
private const val TIP_RADIUS_DP = 8
