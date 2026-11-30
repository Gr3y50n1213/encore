package uk.gcartee.encore.app.ui.fold

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.window.layout.FoldingFeature
import androidx.window.layout.WindowInfoTracker

/**
 * Boards 29 (item 10) and 36 (items 9 and 10): how a foldable is held. [Tabletop]: half
 * open with a horizontal hinge, content above and controls below. [Book]: a vertical hinge
 * half open (or two screens), one pane each side. Nothing is drawn across the hinge, whose
 * edges are in window pixels. A flat screen is [Flat] and uses the normal layout.
 */
sealed interface Posture {
    data object Flat : Posture
    data class Tabletop(val top: Int, val bottom: Int) : Posture
    data class Book(val left: Int, val right: Int) : Posture
}

/** The posture a folding feature means. */
fun postureOf(halfOpen: Boolean, horizontal: Boolean, separating: Boolean, left: Int, top: Int, right: Int, bottom: Int): Posture = when {
    horizontal -> if (halfOpen) Posture.Tabletop(top, bottom) else Posture.Flat
    halfOpen || separating -> Posture.Book(left, right)
    else -> Posture.Flat
}

/**
 * The two areas either side of the hinge, in the coordinates of a container at ([x], [y])
 * in the window, [width] by [height]. Null when flat, or when the hinge doesn't cross the
 * container with room on both sides.
 */
fun splitAreas(posture: Posture, x: Int, y: Int, width: Int, height: Int): Pair<IntRect, IntRect>? = when (posture) {
    Posture.Flat -> null
    is Posture.Tabletop -> {
        val top = posture.top - y
        val bottom = posture.bottom - y
        if (top <= 0 || bottom >= height) null
        else IntRect(0, 0, width, top) to IntRect(0, bottom, width, height)
    }
    is Posture.Book -> {
        val left = posture.left - x
        val right = posture.right - x
        if (left <= 0 || right >= width) null
        else IntRect(0, 0, left, height) to IntRect(right, 0, width, height)
    }
}

/** The window's posture; the app's root provides it (a test can provide its own). */
val LocalPosture = compositionLocalOf<Posture> { Posture.Flat }

private tailrec fun Context.activity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.activity()
    else -> null
}

/** Jetpack WindowManager's report of the fold, as it changes. */
@Composable
fun rememberPosture(): Posture {
    val context = LocalContext.current
    val posture by produceState<Posture>(Posture.Flat, context) {
        val activity = context.activity() ?: return@produceState
        runCatching {
            WindowInfoTracker.getOrCreate(activity).windowLayoutInfo(activity).collect { info ->
                val fold = info.displayFeatures.filterIsInstance<FoldingFeature>().firstOrNull()
                value = if (fold == null) {
                    Posture.Flat
                } else {
                    postureOf(
                        halfOpen = fold.state == FoldingFeature.State.HALF_OPENED,
                        horizontal = fold.orientation == FoldingFeature.Orientation.HORIZONTAL,
                        separating = fold.isSeparating,
                        left = fold.bounds.left,
                        top = fold.bounds.top,
                        right = fold.bounds.right,
                        bottom = fold.bounds.bottom,
                    )
                }
            }
        }
    }
    return posture
}

/**
 * [first] and [second] either side of the hinge (above and below it, or left and right),
 * leaving the hinge empty. If the hinge doesn't cross this container, they share it half
 * and half the way the posture runs.
 */
@Composable
fun FoldSplit(posture: Posture, modifier: Modifier = Modifier, first: @Composable () -> Unit, second: @Composable () -> Unit) {
    val origin = remember { mutableStateOf(IntOffset.Zero) }
    Layout(
        contents = listOf(first, second),
        modifier = modifier.onGloballyPositioned {
            val p = it.positionInWindow()
            origin.value = IntOffset(p.x.toInt(), p.y.toInt())
        },
    ) { (a, b), constraints ->
        val width = constraints.maxWidth
        val height = constraints.maxHeight
        val areas = splitAreas(posture, origin.value.x, origin.value.y, width, height)
            ?: if (posture is Posture.Book) {
                IntRect(0, 0, width / 2, height) to IntRect(width / 2, 0, width, height)
            } else {
                IntRect(0, 0, width, height / 2) to IntRect(0, height / 2, width, height)
            }
        val one = a.map { it.measure(Constraints.fixed(areas.first.width, areas.first.height)) }
        val two = b.map { it.measure(Constraints.fixed(areas.second.width, areas.second.height)) }
        layout(width, height) {
            one.forEach { it.place(areas.first.left, areas.first.top) }
            two.forEach { it.place(areas.second.left, areas.second.top) }
        }
    }
}
