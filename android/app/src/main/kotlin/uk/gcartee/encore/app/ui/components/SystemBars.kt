package uk.gcartee.encore.app.ui.components

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.captionBar
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.layout.tappableElement
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.foundation.layout.padding

import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.unit.dp
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.core.view.WindowCompat

/** A page drawn in a pane beside others (tablets, board 29): it isn't under the status bar. */
val LocalInPane = compositionLocalOf { false }

/** Room a floating banner takes under the status bar (the offline pill, board 20). */
val LocalTopBanner = compositionLocalOf { 0.dp }

/**
 * The status bar's height plus any floating banner: pages pad their tops with this, so
 * their colours still run edge to edge behind both while their content moves down.
 */
fun Modifier.topBarsPadding(): Modifier = composed {
    windowTopPadding().padding(top = LocalTopBanner.current)
}

/**
 * Room for what the system draws along the window's top: the status bar, or in a desktop
 * window its title bar (the caption bar, which `statusBarsPadding` doesn't count). The
 * system draws that bar itself, with buttons that can be seen (ADR android-0019).
 */
fun Modifier.windowTopPadding(): Modifier = composed {
    windowInsetsPadding(WindowInsets.statusBars.union(WindowInsets.captionBar).only(WindowInsetsSides.Top))
}

/** How tall that room is, in pixels. */
@Composable
fun windowTopPx(): Int = WindowInsets.statusBars.union(WindowInsets.captionBar).getTop(LocalDensity.current)

/**
 * A page whose heading scrolls away passes its rows under the status bar, where they ran into
 * the clock and the icons. As [list] moves, [color], the page's own colour there, comes in
 * behind that bar (and a desktop window's title bar). At the top of the page nothing is drawn,
 * and a list that doesn't reach under the bar (in a pane, on a TV) draws none. [after] is how
 * many pixels the page may move first, for a picture made to sit under the bar.
 */
fun Modifier.statusBarBacking(list: LazyListState, color: Color, after: Int = 0): Modifier =
    statusBarBacking(color) { if (list.firstVisibleItemIndex > 0) Float.MAX_VALUE else (list.firstVisibleItemScrollOffset - after).toFloat() }

/** The same for a page that is a grid (Mixes). */
fun Modifier.statusBarBacking(grid: LazyGridState, color: Color): Modifier =
    statusBarBacking(color) { if (grid.firstVisibleItemIndex > 0) Float.MAX_VALUE else grid.firstVisibleItemScrollOffset.toFloat() }

private fun Modifier.statusBarBacking(color: Color, moved: () -> Float): Modifier = composed {
    val bar = windowTopPx()
    val soft = with(LocalDensity.current) { BACKING_FADE_DP.dp.toPx() }
    var listTop by remember { mutableFloatStateOf(0f) }
    onGloballyPositioned { listTop = it.positionInWindow().y }.drawWithContent {
        drawContent()
        val height = bar - listTop
        if (height <= 0f) return@drawWithContent
        // Read while drawing, so a scroll only redraws.
        val alpha = (moved() / height).coerceIn(0f, 1f)
        if (alpha == 0f) return@drawWithContent
        val brush = Brush.verticalGradient(0f to color, height / (height + soft) to color, 1f to color.copy(alpha = 0f), endY = height + soft)
        drawRect(brush, size = Size(size.width, height + soft), alpha = alpha)
    }
}

/** The backing's soft lower edge, below the bar. */
private const val BACKING_FADE_DP = 8

private fun Context.activity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.activity()
    else -> null
}

/** Above this luminance, dark icons stand out more than light ones: where black and white
 * contrast the same, (L + 0.05)² = 1.05 × 0.05. */
private const val ICON_SWITCH_LUMINANCE = 0.179f

/** Light status icons over [background]? Whichever of the two reads better. */
internal fun lightStatusIcons(background: Color): Boolean = background.luminance() < ICON_SWITCH_LUMINANCE

/**
 * Edge to edge, the status and navigation bar icons sit over whatever the screen draws.
 * Over an album's dark field they must be light, over a light page dark; the previous
 * style comes back when the screen leaves (board 08 and 09 draw the field to the top).
 */
@Composable
fun SystemBarIconsFor(background: Color) {
    // In a pane the status bar sits over the app's plain surface, whatever the page draws:
    // light icons there were white on white (seen on the tablet).
    if (LocalInPane.current) return
    val view = LocalView.current
    val themeDark = isSystemInDarkTheme()
    val lightIcons = lightStatusIcons(background)
    DisposableEffect(lightIcons) {
        val window = view.context.activity()?.window
        val controller = window?.let { WindowCompat.getInsetsController(it, view) }
        val before = controller?.isAppearanceLightStatusBars
        controller?.isAppearanceLightStatusBars = !lightIcons
        onDispose {
            controller?.isAppearanceLightStatusBars = before ?: !themeDark
        }
    }
}

/**
 * The navigation bar as each device's own navigation expects it (Android's edge-to-edge
 * guidance): with gesture navigation the bar is fully clear and the app draws to the
 * bottom edge, the handle over it; with three-button navigation the system's translucent
 * scrim stays so the buttons read over anything. A tablet's taskbar is the system's own
 * and stays as it is. Gesture navigation has no tappable inset at the bottom, buttons do.
 */
@Composable
fun NavigationBarForNavigationMode() {
    val view = LocalView.current
    val density = androidx.compose.ui.platform.LocalDensity.current
    val tappable = WindowInsets.tappableElement
    val buttons = tappable.getBottom(density) > 0 ||
        tappable.getLeft(density, androidx.compose.ui.unit.LayoutDirection.Ltr) > 0 ||
        tappable.getRight(density, androidx.compose.ui.unit.LayoutDirection.Ltr) > 0
    androidx.compose.runtime.SideEffect {
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.Q) {
            view.context.activity()?.window?.isNavigationBarContrastEnforced = buttons
        }
    }
}