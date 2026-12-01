package uk.gcartee.encore.wear

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.wear.compose.foundation.lazy.TransformingLazyColumnItemScope
import androidx.wear.compose.material3.Button
import androidx.wear.compose.material3.ButtonDefaults
import androidx.wear.compose.material3.Icon
import androidx.wear.compose.material3.MaterialTheme
import androidx.wear.compose.material3.SurfaceTransformation
import androidx.wear.compose.material3.Text
import androidx.wear.compose.material3.lazy.TransformationSpec
import androidx.wear.compose.material3.lazy.transformedHeight
import androidx.compose.ui.res.painterResource
import uk.gcartee.encore.wearlink.Mixes
import uk.gcartee.encore.wearlink.NowPlaying
import uk.gcartee.encore.wearlink.WearCommand

/** "12 songs", for the button that opens the songs kept on the watch. */
@Composable
internal fun keptCount(songs: Int): String? =
    if (songs == 0) null else pluralStringResource(R.plurals.kept_count, songs, songs)

/**
 * Swipe up from Now Playing: Like and Up Next (mock-up 50, screen 4), then Play on and the
 * songs kept on the watch (ADR android-0017), and the pinned mixes. A locked watch shows no
 * cover, title, next song or mix.
 */
@Composable
internal fun MorePage(
    n: NowPlaying,
    showSong: Boolean,
    cover: ImageBitmap?,
    mixes: Mixes,
    kept: Int,
    send: (WearCommand) -> Unit,
    open: (Screen) -> Unit,
) {
    val notice by WatchStore.notice.collectAsState()
    WatchList { spec ->
        if (showSong) item { SongHead(cover, n.title) }
        item { LikeButton(spec, n.liked, send) }
        if (showSong && n.upNext.isNotBlank()) item { UpNext(n.upNext) }
        item {
            WideButton(spec, stringResource(R.string.play_on), icon = R.drawable.sym_devices, onClick = { open(Screen.PlayOn) })
        }
        item {
            WideButton(spec, stringResource(R.string.keep_song), icon = R.drawable.sym_download, onClick = { send(WearCommand.KeepSong) })
        }
        item {
            WideButton(spec, stringResource(R.string.keep_album), icon = R.drawable.sym_album, onClick = { send(WearCommand.KeepAlbum) })
        }
        notice?.let { said -> item { Sentence(said.text, MaterialTheme.colorScheme.primary) } }
        item {
            WideButton(
                spec,
                stringResource(R.string.on_this_watch),
                icon = R.drawable.sym_watch,
                line = keptCount(kept),
                onClick = { open(Screen.Kept) },
            )
        }
        mixItems(spec, mixes, send)
    }
}

/** The song these actions are for: its cover and its name. */
@Composable
private fun SongHead(cover: ImageBitmap?, title: String) {
    // Clear of the time at the top, whatever the text size.
    Column(Modifier.fillMaxWidth().padding(top = 8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        if (cover != null) {
            Image(
                cover,
                contentDescription = stringResource(R.string.cover),
                contentScale = ContentScale.Crop,
                modifier = Modifier.size(52.dp).clip(RoundedCornerShape(14.dp)),
            )
        }
        SongName(
            title,
            MaterialTheme.typography.titleSmall,
            Words,
            Modifier.fillMaxWidth(0.8f).padding(top = 4.dp),
        )
    }
}

@Composable
private fun TransformingLazyColumnItemScope.LikeButton(spec: TransformationSpec, liked: Boolean, send: (WearCommand) -> Unit) {
    val label = stringResource(if (liked) R.string.unlike else R.string.like)
    Button(
        onClick = { send(if (liked) WearCommand.Unlike else WearCommand.Like) },
        modifier = Modifier.fillMaxWidth().transformedHeight(this, spec).semantics { contentDescription = label },
        transformation = SurfaceTransformation(spec),
        colors = ButtonDefaults.filledTonalButtonColors(),
        icon = {
            Icon(
                painterResource(if (liked) R.drawable.sym_favorite_fill else R.drawable.sym_favorite),
                contentDescription = null,
                tint = MaterialTheme.colorScheme.primary,
                modifier = Modifier.size(ButtonDefaults.IconSize),
            )
        },
        label = { Text(stringResource(if (liked) R.string.liked else R.string.like)) },
    )
}

/** The next song's name, set apart: it isn't a button. */
@Composable
private fun UpNext(title: String) {
    Column(
        Modifier
            .fillMaxWidth()
            .background(MaterialTheme.colorScheme.surfaceContainerLow, RoundedCornerShape(20.dp))
            .padding(horizontal = 14.dp, vertical = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(stringResource(R.string.up_next), style = MaterialTheme.typography.labelSmall, color = Muted)
        SongName(title, MaterialTheme.typography.bodyMedium, Words, Modifier.fillMaxWidth())
    }
}
