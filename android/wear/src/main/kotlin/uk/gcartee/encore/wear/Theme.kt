package uk.gcartee.encore.wear

import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.wear.compose.material3.ColorScheme
import androidx.wear.compose.material3.MaterialTheme

// Mock-up 50's watch colours (screen 4), on the phone's Iris accent.
internal val Lilac = Color(0xFFE8DDFF)
internal val Ink = Color(0xFF2A1A73)
internal val Words = Color(0xFFF1ECFF)
internal val Muted = Color(0xFFB9B2CF)
internal val Panel = Color(0xFF2A2735)

/** Every role is named, so no part of the watch falls back to the library's own colours. */
private val EncoreColors = ColorScheme(
    primary = Lilac,
    primaryDim = Color(0xFFCFBEFA),
    primaryContainer = Lilac,
    onPrimary = Ink,
    onPrimaryContainer = Ink,
    secondary = Color(0xFFCBC2E0),
    secondaryDim = Color(0xFFB3AAC8),
    secondaryContainer = Color(0xFF494260),
    onSecondary = Color(0xFF302A45),
    onSecondaryContainer = Color(0xFFE8DEFC),
    tertiary = Color(0xFFEFB8C8),
    tertiaryDim = Color(0xFFD3A0B0),
    tertiaryContainer = Color(0xFF5F3B48),
    onTertiary = Color(0xFF492532),
    onTertiaryContainer = Color(0xFFFFD9E3),
    surfaceContainerLow = Color(0xFF1E1B27),
    surfaceContainer = Panel,
    surfaceContainerHigh = Color(0xFF38344A),
    onSurface = Words,
    onSurfaceVariant = Muted,
    outline = Color(0xFF938EA8),
    outlineVariant = Color(0xFF494559),
    background = Color.Black,
    onBackground = Words,
)

/** Material 3 for Wear (expressive), in Encore's colours. */
@Composable
fun EncoreWatchTheme(content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = EncoreColors, content = content)
}
