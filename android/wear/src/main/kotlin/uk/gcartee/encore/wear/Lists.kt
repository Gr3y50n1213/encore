package uk.gcartee.encore.wear

import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.wear.compose.foundation.lazy.TransformingLazyColumn
import androidx.wear.compose.foundation.lazy.TransformingLazyColumnItemScope
import androidx.wear.compose.foundation.lazy.TransformingLazyColumnScope
import androidx.wear.compose.foundation.lazy.TransformingLazyColumnState
import androidx.wear.compose.foundation.lazy.rememberTransformingLazyColumnState
import androidx.wear.compose.material3.Button
import androidx.wear.compose.material3.ButtonColors
import androidx.wear.compose.material3.ButtonDefaults
import androidx.wear.compose.material3.EdgeButton
import androidx.wear.compose.material3.Icon
import androidx.wear.compose.material3.ListHeader
import androidx.wear.compose.material3.MaterialTheme
import androidx.wear.compose.material3.ScreenScaffold
import androidx.wear.compose.material3.SurfaceTransformation
import androidx.wear.compose.material3.Text
import androidx.wear.compose.material3.lazy.TransformationSpec
import androidx.wear.compose.material3.lazy.rememberTransformationSpec
import androidx.wear.compose.material3.lazy.transformedHeight
import uk.gcartee.encore.wearlink.MixChip
import uk.gcartee.encore.wearlink.Mixes
import uk.gcartee.encore.wearlink.WearCommand

/**
 * A scrolling screen in Material 3 Expressive's way for the watch: the time at the top, a
 * scroll bar at the edge, items that shrink towards the round edge, the crown or bezel to
 * scroll, and, with [edge], one button hugging the bottom.
 */
@Composable
internal fun WatchList(
    state: TransformingLazyColumnState = rememberTransformingLazyColumnState(),
    edge: (@Composable BoxScope.() -> Unit)? = null,
    content: TransformingLazyColumnScope.(TransformationSpec) -> Unit,
) {
    val spec = rememberTransformationSpec()
    val list: @Composable BoxScope.(PaddingValues) -> Unit = { padding ->
        TransformingLazyColumn(
            state = state,
            modifier = Modifier.fillMaxSize(),
            contentPadding = padding,
            horizontalAlignment = Alignment.CenterHorizontally,
        ) { content(spec) }
    }
    if (edge == null) {
        ScreenScaffold(scrollState = state, content = list)
    } else {
        ScreenScaffold(scrollState = state, edgeButton = edge, content = list)
    }
}

/** The one button at the foot of a list: an icon, so that no text size cuts a word short. */
@Composable
internal fun FootButton(icon: Int, label: String, onClick: () -> Unit) {
    EdgeButton(onClick = onClick) {
        Icon(painterResource(icon), contentDescription = label, modifier = Modifier.size(ButtonDefaults.LargeIconSize))
    }
}

/** A list's title. */
@Composable
internal fun TransformingLazyColumnItemScope.Heading(spec: TransformationSpec, text: String) {
    ListHeader(
        modifier = Modifier.fillMaxWidth().transformedHeight(this, spec),
        transformation = SurfaceTransformation(spec),
    ) { Text(text) }
}

/** One full-width button: an icon, a name and, below it, a line. */
@Composable
internal fun TransformingLazyColumnItemScope.WideButton(
    spec: TransformationSpec,
    label: String,
    onClick: () -> Unit,
    icon: Int? = null,
    line: String? = null,
    colors: ButtonColors? = null,
    enabled: Boolean = true,
    onLongClick: (() -> Unit)? = null,
    longClickLabel: String? = null,
) {
    Button(
        onClick = onClick,
        onLongClick = onLongClick,
        onLongClickLabel = longClickLabel,
        enabled = enabled,
        modifier = Modifier.fillMaxWidth().transformedHeight(this, spec),
        transformation = SurfaceTransformation(spec),
        colors = colors ?: ButtonDefaults.filledTonalButtonColors(),
        icon = if (icon == null) {
            null
        } else {
            { Icon(painterResource(icon), contentDescription = null, modifier = Modifier.size(ButtonDefaults.IconSize)) }
        },
        secondaryLabel = if (line.isNullOrBlank()) {
            null
        } else {
            { Text(line, maxLines = 1, overflow = TextOverflow.Ellipsis) }
        },
        label = { Text(label, maxLines = 2, overflow = TextOverflow.Ellipsis) },
    )
}

/** A sentence in a list. */
@Composable
internal fun Sentence(text: String, color: Color = MaterialTheme.colorScheme.onSurfaceVariant) {
    Text(
        text,
        style = MaterialTheme.typography.bodySmall,
        color = color,
        textAlign = TextAlign.Center,
        modifier = Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 2.dp),
    )
}

/**
 * The pinned mixes, in their own colours, and Liked Songs: what the tile starts, started from
 * the app too. A locked watch shows none (they come from listening history).
 */
internal fun TransformingLazyColumnScope.mixItems(
    spec: TransformationSpec,
    mixes: Mixes,
    send: (WearCommand) -> Unit,
) {
    if (mixes.mixes.isEmpty() && !mixes.likedSongs) return
    item { Heading(spec, stringResource(R.string.mixes)) }
    mixes.mixes.distinctBy { it.id }.forEach { mix ->
        item(key = "mix:" + mix.id) { MixButton(spec, mix, onClick = { send(WearCommand.PlayMix(mix.id)) }) }
    }
    if (mixes.likedSongs) {
        item {
            WideButton(
                spec,
                stringResource(R.string.liked_songs),
                icon = R.drawable.sym_favorite_fill,
                colors = ButtonDefaults.buttonColors(),
                onClick = { send(WearCommand.PlayLiked) },
            )
        }
    }
}

@Composable
private fun TransformingLazyColumnItemScope.MixButton(spec: TransformationSpec, mix: MixChip, onClick: () -> Unit) {
    // The mix's own colour, as on the tile; a mix without one wears the watch's panel.
    val colors = if (mix.colour == 0) {
        null
    } else {
        val container = Color(mix.colour)
        val ink = Color(if (mix.text != 0) mix.text else 0xFF1B1530.toInt())
        ButtonDefaults.buttonColors(containerColor = container, contentColor = ink, secondaryContentColor = ink, iconColor = ink)
    }
    WideButton(
        spec,
        mix.title.ifBlank { stringResource(R.string.tile_label) },
        icon = R.drawable.sym_queue_music,
        colors = colors,
        onClick = onClick,
    )
}

/** The app's mark and one sentence, for a screen with nothing else. */
@Composable
internal fun MarkAndSentence(text: String, modifier: Modifier = Modifier) {
    Column(modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
        Icon(
            painterResource(R.drawable.sym_encore),
            contentDescription = null,
            tint = MaterialTheme.colorScheme.primary,
            modifier = Modifier.size(32.dp),
        )
        Text(
            text,
            style = MaterialTheme.typography.titleSmall,
            color = MaterialTheme.colorScheme.onSurface,
            textAlign = TextAlign.Center,
            modifier = Modifier.padding(top = 8.dp, start = 8.dp, end = 8.dp),
        )
    }
}
