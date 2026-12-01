package uk.gcartee.encore.app.ui.input

import androidx.compose.foundation.gestures.ScrollableState
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.isShiftPressed
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.input.pointer.PointerIcon
import androidx.compose.ui.input.pointer.isCtrlPressed
import androidx.compose.ui.input.pointer.isSecondaryPressed
import androidx.compose.ui.input.pointer.isShiftPressed
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch

/**
 * Board 26, item 4: a mouse's or trackpad's right click opens the same menu as a long
 * press, and so do a keyboard's Menu key and Shift+F10 on the focused item (ADR
 * android-0019). The press is taken before the row's own click sees it. Put it before the
 * clickable in the chain, so it hears the focused item's keys.
 */
fun Modifier.onRightClick(action: (() -> Unit)?): Modifier = if (action == null) this else composed {
    val current by rememberUpdatedState(action)
    onKeyEvent { e ->
        val menu = e.key == Key.Menu || (e.key == Key.F10 && e.isShiftPressed)
        if (menu && e.type == KeyEventType.KeyUp) current.invoke()
        menu
    }.pointerInput(Unit) {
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

/** A hand over words that act like a link, so a pointer shows they can be clicked. */
fun Modifier.handPointer(): Modifier = pointerHoverIcon(PointerIcon.Hand)

/**
 * A row that scrolls sideways takes a plain mouse's wheel with Shift held, as on a
 * desktop. A trackpad's sideways scroll needs nothing.
 */
fun Modifier.shiftWheelScrolls(state: ScrollableState): Modifier = composed {
    val scope = rememberCoroutineScope()
    val notch = with(LocalDensity.current) { WHEEL_NOTCH_DP.dp.toPx() }
    pointerInput(state, notch) {
        awaitPointerEventScope {
            while (true) {
                // Before the row and the page under it, so neither also takes it.
                val event = awaitPointerEvent(PointerEventPass.Initial)
                if (event.type != PointerEventType.Scroll || !event.keyboardModifiers.isShiftPressed) continue
                val change = event.changes.firstOrNull() ?: continue
                val delta = if (change.scrollDelta.y != 0f) change.scrollDelta.y else change.scrollDelta.x
                if (delta == 0f) continue
                change.consume()
                scope.launch { state.scrollBy(delta * notch) }
            }
        }
    }
}

/** Ctrl and the wheel (or a trackpad's scroll) make something bigger or smaller. */
fun Modifier.onCtrlScroll(step: (bigger: Boolean) -> Unit): Modifier = composed {
    val current by rememberUpdatedState(step)
    pointerInput(Unit) {
        awaitPointerEventScope {
            while (true) {
                val event = awaitPointerEvent(PointerEventPass.Initial)
                if (event.type != PointerEventType.Scroll || !event.keyboardModifiers.isCtrlPressed) continue
                val change = event.changes.firstOrNull() ?: continue
                val delta = change.scrollDelta.y
                if (delta == 0f) continue
                change.consume()
                current(delta < 0f)
            }
        }
    }
}

private const val WHEEL_NOTCH_DP = 64
