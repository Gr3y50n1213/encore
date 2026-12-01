package uk.gcartee.encore.app.ui.drag

import uk.gcartee.encore.core.Song

/**
 * Board 43: what is being dragged. Whole albums, artists and playlists become their songs,
 * in order, when they are dropped.
 */
sealed interface DragPayload {
    /** What a text field elsewhere is given (item 10): "Title · Artist". */
    val text: String

    /**
     * Songs from any list, in the order shown. [playlistId] and [position]: one song dragged
     * from its own playlist, which a drop between rows reorders. [queueUid]: a queue row.
     */
    data class Songs(
        val songs: List<Song>,
        val playlistId: Long? = null,
        val position: Int? = null,
        val queueUid: Long? = null,
    ) : DragPayload {
        override val text: String get() = songs.joinToString("\n") { dragText(it.title, it.artist) }
    }

    data class Album(val id: Long, val title: String, val artist: String) : DragPayload {
        override val text: String get() = dragText(title, artist)
    }

    data class Artist(val id: Long, val name: String) : DragPayload {
        override val text: String get() = name
    }

    data class Playlist(val id: Long, val name: String) : DragPayload {
        override val text: String get() = name
    }
}

fun dragText(title: String, artist: String): String = if (artist.isBlank()) title else "$title · $artist"

/** The drag image's words: one thing by name, several songs by count. */
fun dragLabel(p: DragPayload): String = when (p) {
    is DragPayload.Songs -> if (p.songs.size == 1) p.songs[0].title else "${p.songs.size} songs"
    is DragPayload.Album -> p.title
    is DragPayload.Artist -> p.name
    is DragPayload.Playlist -> p.name
}

/** Where a drop lands (board 43, "What each drop does"). */
sealed interface DropPlace {
    /** A playlist: at the end, or before the entry at [position]. */
    data class Playlist(val id: Long, val name: String, val position: Int? = null) : DropPlace
    data object NewPlaylist : DropPlace
    data object Liked : DropPlace
    data object PlayNext : DropPlace
    /** Up Next: at the end, or before the entry at [position]. */
    data class UpNext(val position: Int? = null) : DropPlace
    /** A place that takes nothing: it dims, and says [reason] (item 15). */
    data class Refused(val reason: String) : DropPlace
}

/** Board 43, item 8: songs can't be added to an album. */
const val ALBUMS_REFUSE = "Albums come from your server's files. Drop onto a playlist instead"

/** Board 43, item 1: the same words the core refuses with. */
const val GUEST_REFUSES = "Guest cannot save playlists"

/** The places Guest can't save to. */
fun guestRefuses(place: DropPlace): Boolean =
    place is DropPlace.Playlist || place == DropPlace.NewPlaylist || place == DropPlace.Liked

/** The tip on a target that will take the drop (item 11). */
fun dropTip(place: DropPlace): String = when (place) {
    is DropPlace.Playlist -> if (place.position == null) "Add to ${place.name}" else "Insert here"
    DropPlace.NewPlaylist -> "New playlist"
    DropPlace.Liked -> "Like"
    DropPlace.PlayNext -> "Play next"
    is DropPlace.UpNext -> if (place.position == null) "Add to Up Next" else "Insert here"
    is DropPlace.Refused -> place.reason
}

/** The toast after a drop: "Added 2 songs to Road Trip · 1 already there". */
fun dropMessage(place: DropPlace, added: Int, alreadyThere: Int): String {
    fun songs(n: Int) = if (n == 1) "1 song" else "$n songs"
    val there = if (alreadyThere > 0 && added > 0) " · $alreadyThere already there" else ""
    return when {
        added == 0 && alreadyThere > 0 -> when (place) {
            DropPlace.Liked -> "Already liked"
            is DropPlace.Playlist -> "Already in ${place.name}"
            else -> "Already there"
        }
        added == 0 -> "Nothing to add"
        place is DropPlace.Playlist -> "Added ${songs(added)} to ${place.name}$there"
        place is DropPlace.NewPlaylist -> "Made a playlist with ${songs(added)}$there"
        place is DropPlace.Liked -> "Liked ${songs(added)}$there"
        place is DropPlace.PlayNext -> "Playing next"
        else -> "Added to Up Next"
    }
}

/**
 * Where a dragged row goes in its own list: the index it ends at when dropped before the
 * row at [before] (the list's size: at the end).
 */
fun moveTarget(from: Int, before: Int): Int = if (from < before) before - 1 else before

/**
 * The gap a pointer at [y] means among rows given as (index, top, height), top to bottom:
 * before the row whose upper half it is on, else after it. Null with no rows.
 */
fun insertionIndex(rows: List<Triple<Int, Float, Float>>, y: Float): Int? {
    if (rows.isEmpty()) return null
    val under = rows.firstOrNull { y < it.second + it.third }
    return if (under == null) rows.last().first + 1 else if (y < under.second + under.third / 2) under.first else under.first + 1
}
