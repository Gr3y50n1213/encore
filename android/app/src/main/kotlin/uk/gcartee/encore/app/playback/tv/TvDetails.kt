package uk.gcartee.encore.app.playback.tv

import java.io.ByteArrayInputStream
import uk.gcartee.encore.core.LyricsSync
import uk.gcartee.encore.core.QueueState
import uk.gcartee.encore.core.SongLyrics

/** One song of the queue as a TV lists it. */
data class TvQueueSong(val uid: Long, val title: String, val artist: String, val durationMs: Long)

/** One synced lyric line: when it starts, and its words. */
data class TvLine(val ms: Long, val text: String)

/** The most queue entries a TV is sent. */
const val TV_QUEUE_MAX = 50

/**
 * The queue from the entry [uid] on: that song, then what comes after it. The whole queue
 * from its current song when [uid] isn't in it.
 */
fun queueFrom(state: QueueState, uid: Long): List<TvQueueSong> {
    val all = (listOfNotNull(state.current) + state.upNext + state.autoplay)
        .map { TvQueueSong(it.uid, it.song.title, it.song.artist, it.song.durationMs) }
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
 * lyrics. Words and the queue's own entry numbers only: no ids or addresses of the server.
 */
fun tvDetails(queue: List<TvQueueSong>, lines: List<TvLine>): String {
    val next = queue.getOrNull(1)?.let { """{"title":${quoted(it.title)},"artist":${quoted(it.artist)}}""" } ?: "null"
    val songs = queue.joinToString(",") {
        """{"id":"${it.uid}","title":${quoted(it.title)},"artist":${quoted(it.artist)},"ms":${it.durationMs}}"""
    }
    val words = lines.joinToString(",") { """{"ms":${it.ms},"text":${quoted(it.text)}}""" }
    return """{"index":0,"next":$next,"queue":[$songs],"lyrics":[$words]}"""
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
