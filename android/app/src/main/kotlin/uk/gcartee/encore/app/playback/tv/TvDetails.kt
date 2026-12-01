package uk.gcartee.encore.app.playback.tv

import java.io.ByteArrayInputStream
import uk.gcartee.encore.core.LyricsSync
import uk.gcartee.encore.core.QueueState
import uk.gcartee.encore.core.SongLyrics

/** One song of the queue as a TV lists it. */
data class TvQueueSong(
    val uid: Long,
    val title: String,
    val artist: String,
    val durationMs: Long,
    val songId: Long = 0,
    /** Autoplay chose it. */
    val auto: Boolean = false,
)

/** The playing modes a TV's one button goes through (ADR android-0010). */
val TV_MODES = listOf("off", "shuffle", "smart", "one", "autoplay")

/** The one mode the TV's button shows for this phone's switches. */
fun tvMode(repeatOne: Boolean, shuffle: Boolean, autoplay: Boolean, smart: Boolean = false): String = when {
    repeatOne -> "one"
    shuffle && smart -> "smart"
    shuffle -> "shuffle"
    autoplay -> "autoplay"
    else -> "off"
}

/** One synced lyric line: when it starts, and its words. */
data class TvLine(val ms: Long, val text: String)

/** The most queue entries a TV is sent. */
const val TV_QUEUE_MAX = 50

/**
 * The queue from the entry [uid] on: that song, then what comes after it. The whole queue
 * from its current song when [uid] isn't in it.
 */
fun queueFrom(state: QueueState, uid: Long): List<TvQueueSong> {
    val picks = state.autoplay.mapTo(HashSet()) { it.uid }
    val all = (listOfNotNull(state.current) + state.upNext + state.autoplay)
        .map { TvQueueSong(it.uid, it.song.title, it.song.artist, it.song.durationMs, it.song.id, it.uid in picks) }
    val at = all.indexOfFirst { it.uid == uid }
    return all.drop(at.coerceAtLeast(0)).take(TV_QUEUE_MAX)
}

/** The lines a TV can follow: only lyrics with times, never a guess at unsynced ones. */
fun tvLines(lyrics: SongLyrics?): List<TvLine> {
    if (lyrics == null || lyrics.instrumental || lyrics.syncLevel == LyricsSync.UNSYNCED) return emptyList()
    return lyrics.lines.mapNotNull { line -> line.startMs?.let { TvLine(it, line.text) } }
}

/**
 * What a TV that draws Encore's screen (the Roku channel) is told about the song it plays,
 * as JSON (ADR android-0007): the queue, whose first entry is that song, and its synced
 * lyrics. Words and the queue's own entry numbers; and, for a song on a Jellyfin server,
 * that [server]'s id and each queue song's item there ([items], by song id), so a TV
 * signed in to it can play the songs itself (ADR android-0010). [listener] is the user name
 * on that server while plays are recorded (ADR android-0014). Never an address or a key.
 */
fun tvDetails(
    queue: List<TvQueueSong>,
    lines: List<TvLine>,
    server: String? = null,
    items: Map<Long, String> = emptyMap(),
    mode: String? = null,
    listener: String? = null,
): String {
    val next = queue.getOrNull(1)?.let { """{"title":${quoted(it.title)},"artist":${quoted(it.artist)}}""" } ?: "null"
    val songs = queue.joinToString(",") {
        val item = items[it.songId]?.takeIf { server != null }?.let { id -> ""","item":${quoted(id)}""" }.orEmpty()
        val auto = if (it.auto) ""","auto":true""" else ""
        """{"id":"${it.uid}","title":${quoted(it.title)},"artist":${quoted(it.artist)},"ms":${it.durationMs}$item$auto}"""
    }
    val words = lines.joinToString(",") { """{"ms":${it.ms},"text":${quoted(it.text)}}""" }
    val from = server?.let { """"server":${quoted(it)},""" }.orEmpty()
    val how = mode?.let { """"mode":${quoted(it)},""" }.orEmpty()
    // Who is listening, said only while the plays are recorded: a Roku signed in as the
    // same user may record the ones it takes over (ADR android-0014).
    val who = listener?.let { """"listener":${quoted(it)},""" }.orEmpty()
    return """{$from$how$who"index":0,"next":$next,"queue":[$songs],"lyrics":[$words]}"""
}

/**
 * What a Roku playing from its own sign-in says when this phone asks to control it: its
 * queue as [server]'s items, which one it is on, where, and whether it is playing.
 */
data class TvState(
    val server: String,
    val items: List<String>,
    val at: Int,
    val positionMs: Long,
    val playing: Boolean,
    /** The mode the TV is in ([TV_MODES]), if it says. */
    val mode: String? = null,
) {
    val current: String get() = items[at]
}

/** Songs the Roku's menu adds to this phone's queue: next, or at the end of Up Next. */
data class TvAdd(val server: String, val items: List<String>, val next: Boolean)

private fun fields(command: String): Map<String, String> =
    command.substringAfter('?', "").split('&').mapNotNull { part ->
        val equals = part.indexOf('=')
        if (equals <= 0) null else part.substring(0, equals) to part.substring(equals + 1)
    }.toMap()

private fun list(value: String?): List<String> = value.orEmpty().split(',').filter { it.isNotEmpty() }

/** "state?server=..&at=..&ms=..&playing=..&ids=..&mode=..", or null (the TV has nothing to hand over). */
fun parseTvState(command: String): TvState? {
    if (!command.startsWith("state?")) return null
    val f = fields(command)
    val server = f["server"]?.takeIf { it.isNotEmpty() } ?: return null
    val items = list(f["ids"])
    val at = f["at"]?.toIntOrNull() ?: return null
    if (at !in items.indices) return null
    return TvState(server, items, at, f["ms"]?.toLongOrNull()?.coerceAtLeast(0) ?: 0, f["playing"] == "1", f["mode"]?.takeIf { it in TV_MODES })
}

/** Where the song was when the TV ended this phone's session ("release?ms=.."). */
fun releaseAt(command: String): Long? = if (command.startsWith("release?")) fields(command)["ms"]?.toLongOrNull() else null

/** "add?server=..&where=next|end&ids=..". */
fun parseTvAdd(command: String): TvAdd? {
    if (!command.startsWith("add?")) return null
    val f = fields(command)
    val server = f["server"]?.takeIf { it.isNotEmpty() } ?: return null
    val items = list(f["ids"])
    val next = when (f["where"]) {
        "next" -> true
        "end" -> false
        else -> return null
    }
    return if (items.isEmpty()) null else TvAdd(server, items, next)
}

/**
 * Where a song the TV moved one place goes in Up Next (the core's `move_in_queue` index);
 * null when it can't move. An Autoplay song moved up joins the end of Up Next.
 */
fun queueMove(upNext: List<Long>, autoplay: List<Long>, uid: Long, up: Boolean): Int? {
    val i = upNext.indexOf(uid)
    return when {
        i >= 0 && up -> (i - 1).takeIf { it >= 0 }
        i >= 0 -> (i + 1).takeIf { it < upNext.size }
        up && uid in autoplay -> upNext.size
        else -> null
    }
}

/** [text] as a JSON string (RFC 8259). */
private fun quoted(text: String): String = buildString {
    append('"')
    for (c in text) {
        when {
            c == '"' -> append("\\\"")
            c == '\\' -> append("\\\\")
            c == '\n' -> append("\\n")
            c < ' ' -> append("\\u").append(c.code.toString(16).padStart(4, '0'))
            else -> append(c)
        }
    }
    append('"')
}

/** A relay source for words made when the TV asks ([read] runs on the relay's own thread). */
fun detailsSource(read: () -> String): PhoneRelay.Source = PhoneRelay.Source { offset ->
    val bytes = read().toByteArray(Charsets.UTF_8)
    val from = offset.coerceIn(0, bytes.size.toLong()).toInt()
    PhoneRelay.Opened(ByteArrayInputStream(bytes, from, bytes.size - from), bytes.size.toLong(), "application/json; charset=utf-8")
}
