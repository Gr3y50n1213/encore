package uk.gcartee.encore.app.ui.library

import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.systemGestureExclusion
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import uk.gcartee.encore.app.ui.components.Haptic
import uk.gcartee.encore.app.ui.components.rememberHaptics
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import kotlin.math.roundToInt

/** How far down a list of [count] items showing [visible] at a time the item [first] is, 0 to 1. */
fun fastScrollFraction(first: Int, count: Int, visible: Int): Float {
    val span = count - visible
    return if (span <= 0) 0f else (first.toFloat() / span).coerceIn(0f, 1f)
}

/** The item to scroll to for a handle [fraction] of the way down. */
fun fastScrollIndex(fraction: Float, count: Int, visible: Int): Int {
    val span = (count - visible).coerceAtLeast(0)
    return (fraction.coerceIn(0f, 1f) * span).roundToInt()
}

/** The bubble's letter: the name's first, or # for digits and signs. */
fun fastScrollLetter(name: String): String {
    val first = name.trimStart().firstOrNull() ?: return "#"
    return if (first.isLetter()) first.uppercase() else "#"
}

/**
 * Board 06, item 6: a draggable scroll handle with a letter bubble, on long lists. It shows
 * while the list moves, keeps the back gesture off itself, and is a touch shortcut only
 * (a remote and TalkBack scroll the list as usual).
 */
@Composable
fun BoxScope.FastScroller(state: LazyListState, count: Int, bottom: Dp, label: (Int) -> String?, onStart: () -> Unit) {
    if (count < MIN_ITEMS || uk.gcartee.encore.app.ui.tv.LocalTv.current) return
    val haptics = rememberHaptics()
    val type = LocalEncoreType.current
    var dragging by remember { mutableStateOf(false) }
    var held by remember { mutableFloatStateOf(0f) }
    var shown by remember { mutableStateOf(false) }
    val moving = state.isScrollInProgress
    LaunchedEffect(moving, dragging) {
        if (moving || dragging) {
            shown = true
        } else {
            delay(LINGER_MS)
            shown = false
        }
    }
    if (!shown) return
    val items by rememberUpdatedState(count)
    val letter by rememberUpdatedState(label)
    val start by rememberUpdatedState(onStart)
    BoxWithConstraints(Modifier.matchParentSize().padding(bottom = bottom)) {
        val density = LocalDensity.current
        val travel = with(density) { (maxHeight - THUMB_DP.dp).toPx() }.coerceAtLeast(1f)
        val visible = state.layoutInfo.visibleItemsInfo.size
        val fraction = if (dragging) held else fastScrollFraction(state.firstVisibleItemIndex, count, visible)
        val y = (fraction * travel).roundToInt()
        Box(
            Modifier
                .align(Alignment.TopEnd)
                .offset { IntOffset(0, y) }
                .size(width = TOUCH_DP.dp, height = THUMB_DP.dp)
                .systemGestureExclusion()
                .pointerInput(state, travel) {
                    detectVerticalDragGestures(
                        onDragStart = {
                            held = fastScrollFraction(state.firstVisibleItemIndex, items, state.layoutInfo.visibleItemsInfo.size)
                            dragging = true
                            haptics.perform(Haptic.DragStart)
                            start()
                        },
                        onDragEnd = { dragging = false },
                        onDragCancel = { dragging = false },
                    ) { change, amount ->
                        change.consume()
                        val before = letter(state.firstVisibleItemIndex)
                        held = (held + amount / travel).coerceIn(0f, 1f)
                        val to = fastScrollIndex(held, items, state.layoutInfo.visibleItemsInfo.size)
                        state.requestScrollToItem(to)
                        if (letter(to) != before) haptics.perform(Haptic.Tick)
                    }
                }
                .clearAndSetSemantics { },
            contentAlignment = Alignment.CenterEnd,
        ) {
            Box(Modifier.padding(end = 4.dp).width(BAR_DP.dp).height(THUMB_DP.dp).background(MaterialTheme.colorScheme.primary, CircleShape))
        }
        val bubble = if (dragging) label(state.firstVisibleItemIndex) else null
        if (bubble != null) {
            Surface(
                color = MaterialTheme.colorScheme.primaryContainer,
                contentColor = MaterialTheme.colorScheme.onPrimaryContainer,
                shape = RoundedCornerShape(50),
                modifier = Modifier.align(Alignment.TopEnd).offset { IntOffset(0, y) }.padding(end = (TOUCH_DP + 8).dp),
            ) {
                Text(bubble, style = type.sectionHeader, modifier = Modifier.padding(horizontal = 20.dp, vertical = 10.dp))
            }
        }
    }
}

private const val MIN_ITEMS = 40
private const val THUMB_DP = 56
private const val TOUCH_DP = 24
private const val BAR_DP = 6
private const val LINGER_MS = 1500L
