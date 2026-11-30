package uk.gcartee.encore.app.ui.drag

import android.content.ClipData
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Point
import android.graphics.RectF
import android.view.View
import androidx.compose.foundation.draganddrop.dragAndDropTarget
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.runtime.withFrameMillis
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draganddrop.DragAndDropEvent
import androidx.compose.ui.draganddrop.DragAndDropTarget
import androidx.compose.ui.draganddrop.toAndroidDragEvent
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerType
import androidx.compose.ui.input.pointer.isPrimaryPressed
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.dp
import uk.gcartee.encore.app.ui.components.Haptic
import uk.gcartee.encore.app.ui.components.rememberHaptics

/** What a zone makes of the pointer over it: the place, and where to draw an insertion line. */
data class Resolved(val place: DropPlace, val lineY: Float? = null)

/** The zone under the pointer and what a drop there would do. */
data class Hover(val key: Any, val resolved: Resolved)

/**
 * The topmost zone holding [point]: the highest layer from [minLayer] up, and in one layer
 * the smallest, so a row wins over the list around it. [zones]: key, layer, bounds.
 */
fun <K> zonesAt(zones: List<Triple<K, Int, Rect>>, point: Offset, minLayer: Int): List<K> =
    zones.filter { it.second >= minLayer && it.third.contains(point) }
        .sortedWith(compareByDescending<Triple<K, Int, Rect>> { it.second }.thenBy { it.third.width * it.third.height })
        .map { it.first }

/**
 * One drag at a time (board 43). Places that take drops say where they are with
 * [dropZone]; the app's root is the one Android drop target and asks them.
 */
@Stable
class DragController {
    class Zone(val layer: Int, val bounds: () -> Rect, val resolve: (local: Offset, payload: DragPayload) -> Resolved?)

    /** Being dragged now; null otherwise. */
    var payload by mutableStateOf<DragPayload?>(null)
        private set
    var hover by mutableStateOf<Hover?>(null)
        private set
    var pointer by mutableStateOf<Offset?>(null)
        private set
    /** The side panel of playlists is out (windows without the labelled rail). */
    var shelfOpen by mutableStateOf(false)
    /** Guest: nothing that saves takes a drop. */
    var guest = false
    /** Zones under this layer are covered (Now Playing is open over the pages). */
    var minLayer = 0
    /** A long press lifts a row (windows 600 dp and wider); a mouse always drags. */
    var touchDrags by mutableStateOf(false)

    private val zones = LinkedHashMap<Any, Zone>()

    fun register(key: Any, zone: Zone) {
        zones[key] = zone
    }

    fun unregister(key: Any, zone: Zone) {
        if (zones[key] === zone) zones.remove(key)
    }

    fun begin(p: DragPayload) {
        payload = p
        hover = null
        shelfOpen = false
    }

    fun move(at: Offset) {
        val p = payload ?: return
        pointer = at
        val live = zones.entries.map { Triple(it.key, it.value.layer, it.value.bounds()) }
        hover = zonesAt(live, at, minLayer).firstNotNullOfOrNull { key ->
            val zone = zones[key] ?: return@firstNotNullOfOrNull null
            val bounds = zone.bounds()
            zone.resolve(at - bounds.topLeft, p)?.let {
                Hover(key, if (guest && guestRefuses(it.place)) Resolved(DropPlace.Refused(GUEST_REFUSES)) else it)
            }
        }
    }

    fun leave() {
        hover = null
        pointer = null
    }

    fun end() {
        payload = null
        hover = null
        pointer = null
        shelfOpen = false
    }
}

val LocalDrag = staticCompositionLocalOf<DragController?> { null }

/** The app root's drop target: every drag of ours over the window comes here. */
fun Modifier.dragRoot(controller: DragController, onDrop: (DragPayload, DropPlace) -> Unit): Modifier = composed {
    val drop by rememberUpdatedState(onDrop)
    val target = remember(controller) {
        object : DragAndDropTarget {
            private fun at(event: DragAndDropEvent) = event.toAndroidDragEvent().let { Offset(it.x, it.y) }

            override fun onStarted(event: DragAndDropEvent) {
                val p = event.toAndroidDragEvent().localState as? DragPayload ?: return
                controller.begin(p)
            }

            override fun onEntered(event: DragAndDropEvent) = controller.move(at(event))

            override fun onMoved(event: DragAndDropEvent) = controller.move(at(event))

            override fun onExited(event: DragAndDropEvent) = controller.leave()

            override fun onDrop(event: DragAndDropEvent): Boolean {
                controller.move(at(event))
                val p = controller.payload ?: return false
                // Board 43: dropping outside any target does nothing and the image slides back.
                val place = controller.hover?.resolved?.place ?: return false
                drop(p, place)
                return true
            }

            override fun onEnded(event: DragAndDropEvent) = controller.end()
        }
    }
    dragAndDropTarget(shouldStartDragAndDrop = { it.toAndroidDragEvent().localState is DragPayload }, target = target)
}

/**
 * A place that takes drops. [resolve] gets the pointer in this element's coordinates and
 * answers what a drop there does ([DropPlace.Refused] to dim and say why), or null to stay
 * out of it. While hovered it is outlined (or a
 * line shows where the songs go), and [list] scrolls when the pointer nears its edge.
 */
fun Modifier.dropZone(
    key: Any,
    layer: Int = 0,
    list: LazyListState? = null,
    resolve: (local: Offset, payload: DragPayload) -> Resolved?,
): Modifier = composed {
    val drag = LocalDrag.current ?: return@composed this
    val current by rememberUpdatedState(resolve)
    val bounds = remember { arrayOf(Rect.Zero) }
    DisposableEffect(drag, key, layer) {
        val zone = DragController.Zone(layer, { bounds[0] }) { at, p -> current(at, p) }
        drag.register(key, zone)
        onDispose { drag.unregister(key, zone) }
    }
    val hovered = drag.hover?.takeIf { it.key == key }
    if (list != null) {
        val over = hovered != null
        LaunchedEffect(over, list) {
            if (!over) return@LaunchedEffect
            while (true) {
                withFrameMillis { }
                val y = (drag.pointer?.y ?: continue) - bounds[0].top
                val step = edgeScroll(y, bounds[0].height, EDGE_PX_PER_FRAME)
                if (step != 0f && list.scrollBy(step) != 0f) drag.pointer?.let(drag::move)
            }
        }
    }
    val colour = MaterialTheme.colorScheme.primary
    val veil = MaterialTheme.colorScheme.scrim.copy(alpha = REFUSED_VEIL)
    onGloballyPositioned { bounds[0] = it.boundsInRoot() }
        .drawWithContent {
            drawContent()
            val r = hovered?.resolved ?: return@drawWithContent
            // Item 15: a target that refuses dims, with no outline.
            if (r.place is DropPlace.Refused) {
                drawRoundRect(veil, cornerRadius = CornerRadius(16.dp.toPx()))
                return@drawWithContent
            }
            val line = r.lineY
            if (line != null) {
                drawRect(colour, topLeft = Offset(8.dp.toPx(), line - 1.5.dp.toPx()), size = Size(size.width - 16.dp.toPx(), 3.dp.toPx()))
            } else {
                drawRoundRect(colour, style = Stroke(2.dp.toPx()), cornerRadius = CornerRadius(16.dp.toPx()))
            }
        }
}

/** Board 43: within 40 px of the top or bottom a list scrolls, faster the closer it gets. */
fun edgeScroll(y: Float, height: Float, most: Float, zone: Float = EDGE_ZONE_PX): Float = when {
    height <= 0f -> 0f
    y < zone -> -most * ((zone - y) / zone).coerceIn(0f, 1f)
    y > height - zone -> most * ((y - (height - zone)) / zone).coerceIn(0f, 1f)
    else -> 0f
}

/** The gap under [local] among a lazy list's rows whose keys [index] knows. */
fun LazyListState.insertionAt(local: Offset, index: (key: Any) -> Int?): Pair<Int, Float>? {
    val info = layoutInfo
    val rows = info.visibleItemsInfo.mapNotNull { item ->
        val i = index(item.key) ?: return@mapNotNull null
        Triple(i, (item.offset - info.viewportStartOffset).toFloat(), item.size.toFloat())
    }
    val gap = insertionIndex(rows, local.y) ?: return null
    val lineY = rows.firstOrNull { it.first == gap }?.second ?: rows.last().let { it.second + it.third }
    return gap to lineY
}

/**
 * Board 43, item 3: a mouse drags a row after moving 5 px; a finger lifts it with a long
 * press of 300 ms and then drags. A finger that lets go without moving gets [onHold] (the
 * menu a long press opens), so nothing is lost where rows can be lifted.
 */
fun Modifier.dragSource(payload: () -> DragPayload?, onHold: (() -> Unit)? = null): Modifier = composed {
    val drag = LocalDrag.current ?: return@composed this
    val view = LocalView.current
    val haptics = rememberHaptics()
    val currentPayload by rememberUpdatedState(payload)
    val currentHold by rememberUpdatedState(onHold)
    val back = MaterialTheme.colorScheme.secondaryContainer.toArgb()
    val ink = MaterialTheme.colorScheme.onSecondaryContainer.toArgb()
    pointerInput(drag, view, back, ink) {
        fun start(): Boolean {
            val p = currentPayload() ?: return false
            val clip = ClipData.newPlainText("Encore", p.text)
            // Global, so another app's text field gets the words (board 43, item 10).
            return view.startDragAndDrop(clip, ChipShadow(view, dragLabel(p), back, ink), p, View.DRAG_FLAG_GLOBAL)
        }
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
            if (down.type == PointerType.Mouse) {
                if (!currentEvent.buttons.isPrimaryPressed) return@awaitEachGesture
                var moved = false
                while (!moved) {
                    val event = awaitPointerEvent(PointerEventPass.Initial)
                    val c = event.changes.firstOrNull { it.id == down.id } ?: return@awaitEachGesture
                    if (!c.pressed) return@awaitEachGesture
                    moved = (c.position - down.position).getDistance() > MOUSE_SLOP_DP.dp.toPx()
                    if (moved) event.changes.forEach { it.consume() }
                }
                start()
                return@awaitEachGesture
            }
            if (!drag.touchDrags) return@awaitEachGesture
            val gaveUp = withTimeoutOrNull(LIFT_MS) {
                var out = false
                while (!out) {
                    val event = awaitPointerEvent(PointerEventPass.Initial)
                    val c = event.changes.firstOrNull { it.id == down.id }
                    out = c == null || !c.pressed || c.isConsumed || event.changes.size > 1 ||
                        (c.position - down.position).getDistance() > viewConfiguration.touchSlop
                }
                true
            }
            if (gaveUp == true) return@awaitEachGesture
            haptics.perform(Haptic.LongPress)
            var started = false
            while (true) {
                val event = awaitPointerEvent(PointerEventPass.Initial)
                val c = event.changes.firstOrNull { it.id == down.id }
                // The row is lifted: neither its click, its swipe nor the list's scroll act now.
                event.changes.forEach { it.consume() }
                if (c == null || !c.pressed) {
                    if (!started && c != null) currentHold?.invoke()
                    break
                }
                if (!started && (c.position - down.position).getDistance() > viewConfiguration.touchSlop) {
                    started = true
                    if (start()) haptics.perform(Haptic.DragStart)
                }
            }
        }
    }
}

/** Board 43, item 4: the drag image, what is dragged in a tonal pill above the finger. */
private class ChipShadow(view: View, label: String, back: Int, ink: Int) : View.DragShadowBuilder(view) {
    private val density = view.resources.displayMetrics.density
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = back }
    private val words = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = ink
        textSize = TEXT_SP * view.resources.displayMetrics.density
        isFakeBoldText = true
    }
    private val text = if (label.length > MAX_CHARS) label.take(MAX_CHARS - 1) + "…" else label
    private val width = (words.measureText(text) + PAD_DP * 2 * density).toInt()
    private val height = (HEIGHT_DP * density).toInt()

    override fun onProvideShadowMetrics(outShadowSize: Point, outShadowTouchPoint: Point) {
        outShadowSize.set(width, height)
        outShadowTouchPoint.set((PAD_DP * density).toInt(), height)
    }

    override fun onDrawShadow(canvas: Canvas) {
        val radius = height / 2f
        canvas.drawRoundRect(RectF(0f, 0f, width.toFloat(), height.toFloat()), radius, radius, fill)
        canvas.drawText(text, PAD_DP * density, height / 2f - (words.ascent() + words.descent()) / 2f, words)
    }

    private companion object {
        const val TEXT_SP = 14f
        const val PAD_DP = 18f
        const val HEIGHT_DP = 44f
        const val MAX_CHARS = 36
    }
}

/** Reading what a composable should do while a drag is on. */
@Composable
fun dragging(): Boolean = LocalDrag.current?.payload != null

const val LIFT_MS = 300L

/** Drop layers: the pages, the side panel of playlists over them, Now Playing over all. */
const val SHELF_LAYER = 1
const val NOW_PLAYING_LAYER = 2
private const val MOUSE_SLOP_DP = 5
private const val EDGE_ZONE_PX = 40f
private const val REFUSED_VEIL = 0.4f
private const val EDGE_PX_PER_FRAME = 24f
