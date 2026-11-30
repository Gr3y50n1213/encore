package uk.gcartee.encore.app.ui.input

import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.isSecondaryPressed
import androidx.compose.ui.input.pointer.pointerInput

/**
 * Board 26, item 4: a mouse's or trackpad's right click opens the same menu as a long
 * press. The press is taken before the row's own click sees it.
 */
fun Modifier.onRightClick(action: (() -> Unit)?): Modifier = if (action == null) this else composed {
    val current by rememberUpdatedState(action)
    pointerInput(Unit) {
        awaitEachGesture {
            val event = awaitPointerEvent(PointerEventPass.Initial)
            if (event.type == PointerEventType.Press && event.buttons.isSecondaryPressed) {
                event.changes.forEach { it.consume() }
                current.invoke()
                // Until every button is up, nothing else reacts.
                do {
                    val next = awaitPointerEvent(PointerEventPass.Initial)
                    next.changes.forEach { it.consume() }
                } while (next.changes.any { it.pressed })
            }
        }
    }
}

/** Board 29 "Input": scrolling over a volume changes it, a step for each notch. */
fun Modifier.onScrollSteps(step: (up: Boolean) -> Unit): Modifier = composed {
    val current by rememberUpdatedState(step)
    pointerInput(Unit) {
        awaitPointerEventScope {
            while (true) {
                val event = awaitPointerEvent()
                if (event.type != PointerEventType.Scroll) continue
                val change = event.changes.firstOrNull() ?: continue
                val delta = if (change.scrollDelta.y != 0f) change.scrollDelta.y else -change.scrollDelta.x
                if (delta == 0f) continue
                // A wheel turned away from you scrolls up (a negative delta): louder.
                current(delta < 0f)
                change.consume()
            }
        }
    }
}
