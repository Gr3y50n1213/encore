package uk.gcartee.encore.wear

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.wear.compose.material3.MaterialTheme

/**
 * The artist over the title on both watch players, each line as wide as the round screen is at
 * its height. With large text the artist gets a little more width, and on a small watch a
 * smaller style, so that an ordinary name stays still.
 */
@Composable
internal fun PlayerNames(artist: String, title: String) {
    val large = largeText()
    SongName(
        artist,
        if (large && smallWatch()) MaterialTheme.typography.bodySmall else MaterialTheme.typography.labelSmall,
        Muted,
        Modifier.fillMaxWidth(if (large) ARTIST_WIDTH_LARGE else ARTIST_WIDTH),
    )
    SongName(
        title,
        MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.SemiBold),
        Words,
        Modifier.fillMaxWidth(TITLE_WIDTH).semantics { heading() },
    )
}

/** How far below the middle a player sits: with large text, clear of the narrow top. */
@Composable
internal fun playerDrop(): Dp = if (largeText()) 5.dp else 0.dp

private const val ARTIST_WIDTH = 0.6f
private const val ARTIST_WIDTH_LARGE = 0.65f
private const val TITLE_WIDTH = 0.72f
