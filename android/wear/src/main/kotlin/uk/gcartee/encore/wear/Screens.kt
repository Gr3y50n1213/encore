package uk.gcartee.encore.wear

import android.provider.Settings
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity

/** Under this many dp across (a 40 mm Galaxy Watch), the players tighten up. */
private const val SMALL_WATCH_DP = 210

/** A small round watch. */
@Composable
internal fun smallWatch(): Boolean = LocalConfiguration.current.screenWidthDp < SMALL_WATCH_DP

/** Text a step or more above the watch's usual size. */
@Composable
internal fun largeText(): Boolean = LocalDensity.current.fontScale > LARGE_TEXT

private const val LARGE_TEXT = 1.1f

/** With animations off (the watch's reduced motion), nothing moves. */
@Composable
internal fun animationsOff(): Boolean {
    val resolver = LocalContext.current.contentResolver
    return remember(resolver) { Settings.Global.getFloat(resolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f }
}
