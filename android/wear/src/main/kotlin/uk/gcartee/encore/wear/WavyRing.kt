package uk.gcartee.encore.wear

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.core.withInfiniteAnimationFrameMillis
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.wear.compose.material3.MaterialTheme
import kotlin.math.PI
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

/** How many whole waves go round a ring [circumference] long, each about [wavelength]. */
fun ringWaves(circumference: Float, wavelength: Float): Int =
    if (wavelength <= 0f) MIN_WAVES else max(MIN_WAVES, (circumference / wavelength).roundToInt())

/**
 * Mock-up 50, screen 4: the ring round the edge shows how far into the song it is, drawn as
 * the phone draws its bar (board 09, item 5): the played part is a wave at full height while
 * playing and flat when paused, with a plain track and a gap for the rest. With animations
 * off it stays flat, as the phone's does.
 */
@Composable
fun WavyRing(progress: Float, playing: Boolean, modifier: Modifier = Modifier) {
    val still = animationsOff()
    val moving = playing && !still
    val height by animateFloatAsState(if (moving) 1f else 0f, tween(SETTLE_MS), label = "wave height")
    val phase = remember { mutableFloatStateOf(0f) }
    if (moving) {
        LaunchedEffect(Unit) {
            var drawn = 0L
            while (true) {
                // About 30 steps a second is smooth enough, and easier on the battery.
                withInfiniteAnimationFrameMillis { now ->
                    if (now - drawn >= FRAME_MS) {
                        drawn = now
                        phase.floatValue = (now % WAVE_MS) / WAVE_MS.toFloat() * (2 * PI).toFloat()
                    }
                }
            }
        }
    }
    val colour = MaterialTheme.colorScheme.primary
    val label = stringResource(R.string.progress, (progress * 100).toInt())
    Canvas(modifier.fillMaxSize().semantics { contentDescription = label }) {
        val width = STROKE_DP.dp.toPx()
        val swing = SWING_DP.dp.toPx()
        val radius = size.minDimension / 2 - INSET_DP.dp.toPx() - width / 2 - swing
        if (radius <= 0f) return@Canvas
        val done = progress.coerceIn(0f, 1f)
        val sweep = 360f * done
        // The gap between the played part and the track, in degrees, round caps included.
        val gap = Math.toDegrees(((width + GAP_DP.dp.toPx()) / radius).toDouble()).toFloat()
        val rest = if (done > 0f) 360f - sweep - 2 * gap else 360f
        if (rest > 0f) {
            drawArc(
                colour.copy(alpha = TRACK_ALPHA),
                startAngle = if (done > 0f) TOP + sweep + gap else TOP,
                sweepAngle = rest,
                useCenter = false,
                topLeft = Offset(center.x - radius, center.y - radius),
                size = Size(radius * 2, radius * 2),
                style = Stroke(width, cap = StrokeCap.Round),
            )
        }
        if (done > 0f) {
            val waves = ringWaves((2 * PI).toFloat() * radius, WAVELENGTH_DP.dp.toPx())
            val start = Math.toRadians(TOP.toDouble()).toFloat()
            val span = Math.toRadians(sweep.toDouble()).toFloat()
            // A point every few pixels along the arc.
            val steps = max(2, ceil(span * radius / STEP_PX).toInt())
            val path = Path()
            val full = swing * height
            for (i in 0..steps) {
                val turned = span * i / steps
                // The wave grows over its first length, so the ring starts cleanly at the top.
                val grown = min(1f, turned * radius / WAVELENGTH_DP.dp.toPx())
                val r = radius + full * grown * sin(waves * turned - phase.floatValue)
                val x = center.x + r * cos(start + turned)
                val y = center.y + r * sin(start + turned)
                if (i == 0) path.moveTo(x, y) else path.lineTo(x, y)
            }
            drawPath(path, colour, style = Stroke(width, cap = StrokeCap.Round, join = StrokeJoin.Round))
        }
    }
}

private const val TOP = -90f
private const val STROKE_DP = 4f
private const val SWING_DP = 1.6f
private const val INSET_DP = 3f
private const val GAP_DP = 3f
private const val WAVELENGTH_DP = 20f
private const val TRACK_ALPHA = 0.22f
private const val STEP_PX = 4f
private const val MIN_WAVES = 8
private const val WAVE_MS = 1_400L
private const val FRAME_MS = 33L
private const val SETTLE_MS = 400
