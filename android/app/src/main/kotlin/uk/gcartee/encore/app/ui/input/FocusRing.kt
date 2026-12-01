package uk.gcartee.encore.app.ui.input

import androidx.compose.foundation.border
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.material3.LocalRippleThemeConfiguration
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RippleThemeConfiguration
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.unit.dp

/*
 * The focus a keyboard (or a TV's remote) moves must be plain to see (ADR android-0019).
 * Touch never leaves a ring behind: Android gives nothing the focus while fingers lead.
 */

/**
 * Material 3's own focus ring (two strokes, so it shows on light and dark covers alike) on
 * everything that ripples, instead of the faint tint.
 */
@Composable
fun FocusRings(content: @Composable () -> Unit) {
    CompositionLocalProvider(
        LocalRippleThemeConfiguration provides RippleThemeConfiguration(
            RippleThemeConfiguration.Focus.InsetRing(0.dp, RING_OUTER_DP.dp, RING_OUTER_DP.dp, RING_INNER_DP.dp),
        ),
        content = content,
    )
}

/** The ring for a control that draws no ripple of its own. */
fun Modifier.focusOutline(source: InteractionSource, shape: Shape): Modifier = composed {
    val focused by source.collectIsFocusedAsState()
    if (focused) border(RING_OUTER_DP.dp, MaterialTheme.colorScheme.primary, shape) else this
}

private const val RING_OUTER_DP = 3
private const val RING_INNER_DP = 2
