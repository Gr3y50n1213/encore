package uk.gcartee.encore.app.playback

import android.os.Bundle
import androidx.annotation.OptIn
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.CommandButton
import androidx.media3.session.MediaSession
import androidx.media3.session.SessionCommand
import com.google.common.collect.ImmutableList
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import uk.gcartee.encore.app.core.CoreHost

/**
 * The heart the session offers beside play and skip: on the media notification, the lock
 * screen and Android Auto (ADR android-0012). Two commands, not one toggle: a button drawn a
 * moment ago can never do the opposite of what it shows.
 */
object LikeButton {
    val LIKE = SessionCommand("uk.gcartee.encore.app.LIKE", Bundle.EMPTY)
    val UNLIKE = SessionCommand("uk.gcartee.encore.app.UNLIKE", Bundle.EMPTY)

    /** The session's extra buttons: none with no song ([liked] null). */
    @OptIn(UnstableApi::class)
    fun buttons(liked: Boolean?): ImmutableList<CommandButton> {
        if (liked == null) return ImmutableList.of()
        return ImmutableList.of(
            CommandButton.Builder(if (liked) CommandButton.ICON_HEART_FILLED else CommandButton.ICON_HEART_UNFILLED)
                .setSessionCommand(if (liked) UNLIKE else LIKE)
                .setDisplayName(if (liked) "Remove from Liked Songs" else "Like")
                .setSlots(CommandButton.SLOT_FORWARD_SECONDARY, CommandButton.SLOT_OVERFLOW)
                .build(),
        )
    }
}

/** Keeps [session]'s heart true to the playing song, wherever it was liked. */
@OptIn(UnstableApi::class)
internal fun followLike(host: CoreHost, scope: CoroutineScope, state: StateFlow<PlayerState>, session: MediaSession) {
    scope.launch {
        combine(
            state.map { it.entry?.song?.id }.distinctUntilChanged(),
            host.likesChanged,
            host.remoteChanges,
        ) { song, _, _ -> song }.collectLatest { song ->
            val liked = song?.let { id ->
                withContext(Dispatchers.IO) { runCatching { host.core.areLiked(listOf(id)).firstOrNull() }.getOrNull() }
            }
            session.setMediaButtonPreferences(LikeButton.buttons(liked))
        }
    }
}
