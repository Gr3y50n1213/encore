package uk.gcartee.encore.app.ui.components

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.view.Window
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.captionBar
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.layout.tappableElement
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.foundation.layout.padding

import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.unit.dp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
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
 * page's colours run behind both.
 */
fun Modifier.windowTopPadding(): Modifier = composed {
    windowInsetsPadding(WindowInsets.statusBars.union(WindowInsets.captionBar).only(WindowInsetsSides.Top))
}

/**
 * A desktop window's title bar is clear, so the app's own colours fill it, with the
 * system's buttons dark on a light page (Android 15 and later; older versions draw their
 * own bar). Screens with a colour of their own set the buttons' shade ([SystemBarIconsFor]).
 */
@Composable
fun CaptionBarStyle() {
    if (android.os.Build.VERSION.SDK_INT < android.os.Build.VERSION_CODES.VANILLA_ICE_CREAM) return
    val view = LocalView.current
    val dark = androidx.compose.material3.MaterialTheme.colorScheme.surface.luminance() < 0.5f
    val focused = androidx.compose.ui.platform.LocalWindowInfo.current.isWindowFocused
    // Again once the window has the focus: set only while the window was still being made,
    // the buttons stayed white on a light page (Android 16 emulator).
    androidx.compose.runtime.LaunchedEffect(view, dark, focused) {
        androidx.compose.runtime.withFrameNanos { }
        val window = view.context.activity()?.window ?: return@LaunchedEffect
        val clear = android.view.WindowInsetsController.APPEARANCE_TRANSPARENT_CAPTION_BAR_BACKGROUND
        window.insetsController?.setSystemBarsAppearance(clear, clear)
        // The shade is set twice, the other way first, so the system hears of a change.
        captionButtons(window, darkButtons = dark)
        captionButtons(window, darkButtons = !dark)
    }
}

/** The title bar's buttons: dark over a light colour, light over a dark one. */
private fun captionButtons(window: Window, darkButtons: Boolean) {
    if (android.os.Build.VERSION.SDK_INT < android.os.Build.VERSION_CODES.VANILLA_ICE_CREAM) return
    val light = android.view.WindowInsetsController.APPEARANCE_LIGHT_CAPTION_BARS
    window.insetsController?.setSystemBarsAppearance(if (darkButtons) light else 0, light)
}

private fun Context.activity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.activity()
    else -> null
}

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
    val lightIcons = background.luminance() < 0.5f
    DisposableEffect(lightIcons) {
        val window = view.context.activity()?.window
        val controller = window?.let { WindowCompat.getInsetsController(it, view) }
        val before = controller?.isAppearanceLightStatusBars
        controller?.isAppearanceLightStatusBars = !lightIcons
        window?.let { captionButtons(it, darkButtons = !lightIcons) }
        onDispose {
            controller?.isAppearanceLightStatusBars = before ?: !themeDark
            window?.let { captionButtons(it, darkButtons = before ?: !themeDark) }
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