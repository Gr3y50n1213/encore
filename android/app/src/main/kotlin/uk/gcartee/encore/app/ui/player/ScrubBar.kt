package uk.gcartee.encore.app.ui.player

import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.withInfiniteAnimationFrameMillis
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.focusable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import uk.gcartee.encore.app.ui.input.focusOutline
import uk.gcartee.encore.app.ui.input.handPointer
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.background
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.WavyProgressIndicatorDefaults
import androidx.compose.ui.unit.IntOffset
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.LinearWavyProgressIndicator
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameMillis
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.ClipOp
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import kotlin.math.PI
import kotlin.math.max
import kotlin.math.sin
import kotlinx.coroutines.delay
import uk.gcartee.encore.app.ui.components.Haptic
import uk.gcartee.encore.app.ui.components.formatDuration
import uk.gcartee.encore.app.ui.components.rememberHaptics
import uk.gcartee.encore.app.ui.onboarding.reduceMotion
import uk.gcartee.encore.tokens.EncoreTokens.Motion

/**
 * The playing position between the player's reports, on frame time, so the bar and the
 * lyrics glide instead of stepping once a second. Each report re-bases it; a report a
 * hair behind what is already shown is ignored rather than pulling the bar backwards.
 * It runs as an infinite animation, so Compose's InfiniteAnimationPolicy can pause it
 * (UI tests do: a loop on plain frames never lets the screen go idle while playing).
 */
/**
 * The lyrics' clock (owner, 24 November 2026: timed lyrics "can get a little choppy"): it
 * moves every frame, so a word's fill never steps, and the player's once-a-second reports
 * pull it gently toward them instead of making it jump; only a real seek (more than half a
 * second away) moves it at once. A correction never runs it backwards. Only composed while
 * lyrics are on screen.
 */
@Composable
fun rememberFramePosition(positionMs: Long, playing: Boolean, durationMs: Long): State<Long> {
    val out = remember { mutableLongStateOf(positionMs) }
    val latest = androidx.compose.runtime.rememberUpdatedState(positionMs)
    LaunchedEffect(playing, durationMs) {
        if (!playing) {
            snapshotFlow { latest.value }.collect { out.longValue = it }
            return@LaunchedEffect
        }
        val end = if (durationMs > 0) durationMs else Long.MAX_VALUE
        var reportPos = latest.value
        var reportAt = withFrameMillis { it }
        var last = reportAt
        var shown = out.longValue.toDouble()
        if (kotlin.math.abs(shown - reportPos) > SNAP_MS) shown = reportPos.toDouble()
        while (true) {
            withInfiniteAnimationFrameMillis { now ->
                val p = latest.value
                if (p != reportPos) {
                    reportPos = p
                    reportAt = now
                }
                val dt = (now - last).coerceAtLeast(0)
                last = now
                val target = (reportPos + (now - reportAt)).toDouble()
                val before = shown
                shown += dt
                val diff = target - shown
                shown = if (kotlin.math.abs(diff) > SNAP_MS) target else shown + diff * CATCH_UP
                // Running slow for a moment is invisible; running backwards is not.
                if (kotlin.math.abs(diff) <= SNAP_MS && shown < before) shown = before
                out.longValue = shown.toLong().coerceAtMost(end)
            }
        }
    }
    return out
}

@Composable
fun rememberSmoothPosition(positionMs: Long, playing: Boolean, durationMs: Long): State<Long> {
    val out = remember { mutableLongStateOf(positionMs) }
    LaunchedEffect(positionMs, playing, durationMs) {
        val shown = out.longValue
        val base = if (playing && positionMs < shown && shown - positionMs < JITTER_MS) shown else positionMs
        out.longValue = base
        if (!playing) return@LaunchedEffect
        val start = withFrameMillis { it }
        val end = if (durationMs > 0) durationMs else Long.MAX_VALUE
        // About 30 steps a second: the bar moves a pixel every few hundred ms, so stepping
        // on every frame of a 120 Hz screen only spent battery.
        var stepped = start - SMOOTH_FRAME_MS
        while (true) {
            withInfiniteAnimationFrameMillis { now ->
                if (now - stepped >= SMOOTH_FRAME_MS) {
                    stepped = now
                    out.longValue = (base + (now - start)).coerceAtMost(end)
                }
            }
        }
    }
    return out
}

/**
 * Board 09, item 5: Android's bar is wavy while playing and flat when paused, with a tall
 * pill handle and a gap around it, as in the Material 3 Expressive slider. The wave stops
 * one gap short of the handle and the track picks up one gap after it, so nothing of the
 * bar shows inside the handle's clear space. Tap or drag scrubs; sliding
 * the finger down halves, then quarters the speed (`motion.scrubSlowdown`). Haptics at
 * the start and end only. While it is held, [onHeld] tells Now Playing to ignore its own
 * swipe-down (item 1, GUARD). [smooth] is the frame-time position from
 * [rememberSmoothPosition]; [positionMs] is the reported one, for TalkBack.
 */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun ScrubBar(
    positionMs: Long,
    durationMs: Long,
    playing: Boolean,
    colour: Color,
    onSeek: (Long) -> Unit,
    onScrub: (Long?) -> Unit,
    onHeld: (Boolean) -> Unit = {},
    modifier: Modifier = Modifier,
    buffering: Boolean = false,
    smooth: (() -> Long)? = null,
) {
    val haptics = rememberHaptics()
    val still = reduceMotion()
    val duration = durationMs.coerceAtLeast(1)
    // The bar is drawn from the right in right-to-left languages, so a touch is read from there too.
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    var scrub by remember { mutableStateOf<Float?>(null) }
    // Board 09, States: "Buffering: bar shows a moving stripe", after 500 ms of stalling so a
    // quick load never flashes (board 20). The play button keeps its glyph (owner's choice).
    var stalled by remember { mutableStateOf(false) }
    LaunchedEffect(buffering) {
        if (buffering) {
            delay(STALL_MS)
            stalled = true
        } else {
            stalled = false
        }
    }
    val reported = (scrub ?: (positionMs.toFloat() / duration)).coerceIn(0f, 1f)
    // A keyboard can stop here, and the arrows then move in the song (ADR android-0019). A
    // TV's remote walks past, as before.
    val tv = uk.gcartee.encore.app.ui.tv.LocalTv.current
    val focus = remember { MutableInteractionSource() }
    BoxWithConstraints(
        modifier
            .fillMaxWidth()
            .height(BAR_TOUCH_DP.dp)
            .onKeyEvent { e ->
                val left = e.key == Key.DirectionLeft
                if (tv || (!left && e.key != Key.DirectionRight)) return@onKeyEvent false
                if (e.type == KeyEventType.KeyDown) {
                    val back = left != rtl
                    onSeek((positionMs + if (back) -ARROW_SEEK_MS else ARROW_SEEK_MS).coerceIn(0L, duration))
                }
                true
            }
            .focusOutline(focus, RoundedCornerShape(50))
            .focusable(enabled = !tv, interactionSource = focus)
            .handPointer()
            .semantics {
                contentDescription = "Song position"
                stateDescription = "${formatDuration((reported * duration).toLong())} of ${formatDuration(duration)}"
                progressBarRangeInfo = ProgressBarRangeInfo(reported, 0f..1f)
                setProgress { v -> onSeek((v.coerceIn(0f, 1f) * duration).toLong()); true }
            }
            .pointerInput(duration, rtl) {
                val bands = Motion.scrubSlowdown
                val band = BAND_DP.dp.toPx()
                awaitEachGesture {
                    val down = awaitFirstDown()
                    down.consume()
                    onHeld(true)
                    haptics.perform(Haptic.ScrubStart)
                    var f = (down.position.x / size.width).let { if (rtl) 1f - it else it }.coerceIn(0f, 1f)
                    scrub = f
                    onScrub((f * duration).toLong())
                    var lastX = down.position.x
                    while (true) {
                        val event = awaitPointerEvent()
                        val change = event.changes.firstOrNull { it.id == down.id } ?: break
                        if (!change.pressed) break
                        change.consume()
                        val below = (change.position.y - size.height).coerceAtLeast(0f)
                        val speed = bands[(below / band).toInt().coerceAtMost(bands.lastIndex)].toFloat()
                        val moved = if (rtl) lastX - change.position.x else change.position.x - lastX
                        f = (f + moved / size.width * speed).coerceIn(0f, 1f)
                        lastX = change.position.x
                        scrub = f
                        onScrub((f * duration).toLong())
                    }
                    onSeek((f * duration).toLong())
                    scrub = null
                    onScrub(null)
                    onHeld(false)
                    haptics.perform(Haptic.ScrubEnd)
                }
            },
        contentAlignment = Alignment.CenterStart,
    ) {
        if (stalled && scrub == null) {
            LinearWavyProgressIndicator(
                color = colour,
                trackColor = colour.copy(alpha = 0.24f),
                modifier = Modifier.fillMaxWidth().padding(vertical = 8.dp),
            )
        } else {
            // Material 3 Expressive's own wavy indicator, its wave and motion as designed,
            // a touch slower than its default; it reads the frame-time position itself, so
            // it glides rather than stepping. The tall pill handle sits at the head.
            val widthPx = constraints.maxWidth
            val density = LocalDensity.current
            // Half the handle plus its gap: how far the handle's clear space reaches each way.
            val reach = with(density) { (HANDLE_W_DP / 2f + GAP_DP).dp.toPx() }
            // The indicator ends its lines in round caps half a stroke long.
            val cap = max(WavyProgressIndicatorDefaults.linearIndicatorStroke.width, WavyProgressIndicatorDefaults.linearTrackStroke.width) / 2
            // The handle's centre, in pixels from the start, kept clear of both ends.
            val head = {
                val f = (scrub ?: ((smooth?.invoke() ?: positionMs).toFloat() / duration)).coerceIn(0f, 1f)
                (f * widthPx).coerceIn(reach, (widthPx - reach).coerceAtLeast(reach))
            }
            LinearWavyProgressIndicator(
                // The indicator would draw its wave up to the playing point and a cap beyond,
                // which let the wave's tip show past the handle. So it is told a point just
                // short of the handle, and its gap is the handle's whole clear space: the
                // wave's round end stops one gap before the handle and the track starts one
                // gap after it.
                progress = { if (widthPx > 0) ((head() - reach - cap) / widthPx).coerceIn(0f, 1f) else 0f },
                color = colour,
                trackColor = colour.copy(alpha = 0.24f),
                gapSize = (HANDLE_W_DP + 2 * GAP_DP).dp,
                amplitude = { if (playing && scrub == null && !still) 1f else 0f },
                waveSpeed = WavyProgressIndicatorDefaults.LinearDeterminateWavelength * WAVE_SPEED,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(vertical = 8.dp)
                    // In a song's first seconds the indicator's gap is still opening, and at
                    // the very end its stop dot sits where the handle arrives: nothing of
                    // the bar is ever drawn inside the handle's clear space.
                    .drawWithContent {
                        val centre = if (layoutDirection == LayoutDirection.Rtl) size.width - head() else head()
                        // clipRect's block is a plain DrawScope, which cannot draw the content itself.
                        val bar = this
                        clipRect(left = centre - reach, top = 0f, right = centre + reach, bottom = size.height, clipOp = ClipOp.Difference) {
                            bar.drawContent()
                        }
                    },
            )
            Box(
                Modifier
                    .align(Alignment.CenterStart)
                    .offset { IntOffset((head() - reach).toInt(), 0) }
                    .size(width = (HANDLE_W_DP + 2 * GAP_DP).dp, height = (HANDLE_H_DP + 2 * GAP_DP).dp)
                    .padding(GAP_DP.dp)
                    .background(colour, RoundedCornerShape(50)),
            )
        }
    }
}

// Board 09's handle, measured from the Android render.
private const val BAR_TOUCH_DP = 48
private const val ARROW_SEEK_MS = 5_000L
private const val BAND_DP = 56
private const val HANDLE_W_DP = 4
private const val HANDLE_H_DP = 24
private const val GAP_DP = 2
private const val WAVE_SPEED = 0.75f
private const val STALL_MS = 500L
private const val JITTER_MS = 400L
private const val SMOOTH_FRAME_MS = 33L
/** Further than this from the player's position is a seek: go there at once. */
private const val SNAP_MS = 500.0
/** How much of the drift each frame takes back: about a third of a second to settle. */
private const val CATCH_UP = 0.08
