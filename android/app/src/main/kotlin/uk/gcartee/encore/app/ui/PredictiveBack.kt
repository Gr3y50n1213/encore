package uk.gcartee.encore.app.ui

import androidx.activity.BackEventCompat
import androidx.activity.compose.PredictiveBackHandler
import androidx.compose.animation.core.Animatable
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.unit.dp
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.launch

/**
 * The page under a back gesture (boards 02 and 29): as the edge is dragged it shrinks and
 * moves away from the finger, so what Back will do shows before it happens.
 */
class BackPreview {
    /** 0 at rest, 1 with the gesture all the way. */
    val progress = Animatable(0f)
    var fromLeft = true

    fun modifier(): Modifier = Modifier.graphicsLayer {
        val p = progress.value
        if (p > 0f) {
            val s = 1f - SHRINK * p
            scaleX = s
            scaleY = s
            translationX = (if (fromLeft) 1f else -1f) * SHIFT_DP.dp.toPx() * p
            shape = androidx.compose.foundation.shape.RoundedCornerShape(CORNER_DP.dp * p)
            clip = true
        }
    }

    private companion object {
        const val SHRINK = 0.1f
        const val SHIFT_DP = 24
        const val CORNER_DP = 32
    }
}

/** Back with a preview: [onBack] when the gesture commits, everything as it was if not. */
@Composable
fun PagePredictiveBack(enabled: Boolean, still: Boolean, onBack: () -> Unit): BackPreview {
    val preview = remember { BackPreview() }
    val scope = rememberCoroutineScope()
    PredictiveBackHandler(enabled) { events ->
        try {
            events.collect { e ->
                preview.fromLeft = e.swipeEdge == BackEventCompat.EDGE_LEFT
                if (!still) preview.progress.snapTo(e.progress)
            }
            onBack()
            preview.progress.snapTo(0f)
        } catch (e: CancellationException) {
            scope.launch { preview.progress.animateTo(0f) }
            throw e
        }
    }
    return preview
}
