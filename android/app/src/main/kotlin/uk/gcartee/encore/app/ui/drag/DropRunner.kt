package uk.gcartee.encore.app.ui.drag

import uk.gcartee.encore.app.ui.components.EncoreDialog
import android.os.SystemClock
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import uk.gcartee.encore.app.core.userMessage
import uk.gcartee.encore.app.ui.components.AppActions
import uk.gcartee.encore.app.ui.library.RenamePlaylistDialog
import uk.gcartee.encore.core.DropTarget
import uk.gcartee.encore.core.DropTargetKind
import uk.gcartee.encore.core.Song

/**
 * What a drop does (board 43), through the core: one call with the whole list, one undo
 * entry, a toast with Undo, and Ctrl+Z for 10 s.
 */
@Stable
class DropRunner(private val actions: AppActions) {
    private val core get() = actions.host.core
    private val scope = MainScope()

    /** A large drop waiting for a yes ("Added 214 songs?", asked first). */
    class Pending(val songs: List<Song>, val place: DropPlace)

    var confirm by mutableStateOf<Pending?>(null)
        private set
    /** A playlist just made by a drop, its name open to rename: its ID and name. */
    var rename by mutableStateOf<Pair<Long, String>?>(null)
        private set

    private var lastUndo: (() -> Unit)? = null
    private var lastAt = 0L

    fun drop(payload: DragPayload, place: DropPlace) {
        if (place is DropPlace.Refused) {
            refuse(place.reason)
            return
        }
        // A row moved within its own list: a reorder, never an add.
        if (payload is DragPayload.Songs && reordered(payload, place)) return
        scope.launch {
            val songs = withContext(Dispatchers.IO) { runCatching { songsOf(payload) } }
                .getOrElse { refuse(it.userMessage()); return@launch }
            if (songs.isEmpty()) {
                refuse("There are no songs to add")
                return@launch
            }
            val preview = withContext(Dispatchers.IO) { runCatching { core.dropPreview(targetOf(place), songs.map { it.id }) } }
                .getOrElse { refuse(it.userMessage()); return@launch }
            val reason = preview.refusalReason
            when {
                reason != null -> refuse(reason)
                preview.needsConfirm -> confirm = Pending(songs, place)
                else -> apply(songs, place, allowDuplicates = false)
            }
        }
    }

    /** The songs a payload stands for, in order. A library read. */
    fun songsOf(payload: DragPayload): List<Song> = when (payload) {
        is DragPayload.Songs -> payload.songs
        is DragPayload.Album -> core.album(payload.id).songs
        is DragPayload.Artist -> core.artistSongs(payload.id, 0u, MOST_SONGS)
        is DragPayload.Playlist -> core.playlist(payload.id).entries.mapNotNull { it.song }
    }

    private fun reordered(p: DragPayload.Songs, place: DropPlace): Boolean {
        val uid = p.queueUid
        if (uid != null && place is DropPlace.UpNext) {
            val queue = actions.host.queue.value ?: return true
            val size = queue.upNext.size
            val from = queue.upNext.indexOfFirst { it.uid == uid }
            val before = place.position ?: size
            val to = if (from >= 0) moveTarget(from, before) else before
            if (to != from) {
                runCatching { core.moveInQueue(uid, to.coerceAtLeast(0).toUInt()) }
                    .onSuccess { done("Moved") { runCatching { core.undoQueue() } } }
                    .onFailure { refuse(it.userMessage()) }
            }
            return true
        }
        val from = p.position
        if (place is DropPlace.Playlist && p.playlistId == place.id && from != null && place.position != null) {
            val to = moveTarget(from, place.position)
            if (to != from) {
                runCatching { core.moveInPlaylist(place.id, from.toUInt(), to.toUInt()) }
                    .onSuccess { r ->
                        changed()
                        done("Moved") { r.editId?.let { runCatching { core.undo(it) } }; changed() }
                    }
                    .onFailure { refuse(it.userMessage()) }
            }
            return true
        }
        return false
    }

    fun confirmed() {
        val p = confirm ?: return
        confirm = null
        apply(p.songs, p.place, allowDuplicates = false)
    }

    fun cancelled() {
        confirm = null
    }

    fun renamed(changedName: Boolean) {
        rename = null
        if (changedName) changed()
    }

    private fun apply(songs: List<Song>, place: DropPlace, allowDuplicates: Boolean) {
        val ids = songs.map { it.id }
        // The queue goes through the app's own actions, which also reach a controlled device.
        if (place == DropPlace.PlayNext) {
            actions.playNext(songs)
            remember { runCatching { core.undoQueue() } }
            return
        }
        if (place is DropPlace.UpNext && place.position == null) {
            actions.addToQueue(songs)
            remember { runCatching { core.undoQueue() } }
            return
        }
        val position = when (place) {
            is DropPlace.Playlist -> place.position?.toUInt()
            is DropPlace.UpNext -> place.position?.toUInt()
            else -> null
        }
        runCatching { core.addTo(targetOf(place), ids, position, allowDuplicates) }
            .onSuccess { r ->
                val added = r.added.toInt()
                val there = r.alreadyThere.toInt()
                val words = dropMessage(place, added, there)
                if (place is DropPlace.Playlist) actions.usedPlaylist(place.id)
                if (place == DropPlace.Liked) actions.likesChanged()
                changed()
                val made = r.playlistId
                if (place == DropPlace.NewPlaylist && made != null) {
                    actions.usedPlaylist(made)
                    val name = runCatching { core.playlist(made).playlist.name }.getOrNull()
                    if (name != null) rename = made to name
                }
                val undo: (() -> Unit)? = when {
                    place is DropPlace.UpNext -> ({ runCatching { core.undoQueue() }; Unit })
                    else -> r.editId?.let { id -> { runCatching { core.undo(id) }; changed() } }
                }
                when {
                    // Board 43: duplicates are found by song, and can still be added.
                    added == 0 && there > 0 && place is DropPlace.Playlist && !allowDuplicates ->
                        actions.toaster.show(words, "Add anyway") { apply(songs, place, allowDuplicates = true) }
                    added > 0 && undo != null -> done(words, undo)
                    else -> actions.toaster.show(words)
                }
            }
            .onFailure { refuse(it.userMessage()) }
    }

    private fun done(words: String, undo: () -> Unit) {
        remember(undo)
        actions.toaster.show(words) { lastUndo = null; undo() }
    }

    private fun remember(undo: () -> Unit) {
        lastUndo = undo
        lastAt = SystemClock.elapsedRealtime()
    }

    /** Ctrl+Z: undoes the last drop, for 10 s. */
    fun undoLast(): Boolean {
        val undo = lastUndo ?: return false
        if (SystemClock.elapsedRealtime() - lastAt > UNDO_MS) return false
        lastUndo = null
        undo()
        actions.toaster.show("Undone")
        return true
    }

    private fun changed() {
        actions.host.remoteChanges.value++
    }

    private fun refuse(words: String) {
        actions.onRefused()
        actions.toaster.show(words)
    }

    private fun targetOf(place: DropPlace): DropTarget = when (place) {
        is DropPlace.Playlist -> DropTarget(DropTargetKind.PLAYLIST, place.id)
        DropPlace.NewPlaylist -> DropTarget(DropTargetKind.NEW_PLAYLIST, null)
        DropPlace.Liked -> DropTarget(DropTargetKind.LIKED_SONGS, null)
        DropPlace.PlayNext -> DropTarget(DropTargetKind.PLAY_NEXT, null)
        is DropPlace.UpNext -> DropTarget(DropTargetKind.UP_NEXT, null)
        is DropPlace.Refused -> error("a refused drop never reaches the core")
    }

    private companion object {
        val MOST_SONGS = 5000u
        const val UNDO_MS = 10_000L
    }
}

/** The questions a drop can ask: a large drop's yes, a new playlist's name. */
@Composable
fun DropDialogs(runner: DropRunner, host: uk.gcartee.encore.app.core.CoreHost) {
    runner.confirm?.let { p ->
        EncoreDialog(
            onDismissRequest = runner::cancelled,
            title = { Text("Add ${p.songs.size} songs?") },
            text = { Text("That is a lot to look through afterwards. ${dropTip(p.place)}?") },
            confirmButton = { TextButton(onClick = runner::confirmed) { Text("Add ${p.songs.size} songs") } },
            dismissButton = { TextButton(onClick = runner::cancelled) { Text("Cancel") } },
        )
    }
    runner.rename?.let { (id, name) -> RenamePlaylistDialog(host, id, name) { runner.renamed(it) } }
}
