package uk.gcartee.encore.app.recap

/**
 * The recap's screens (the approved year recap, ADR android-0020) and their few words, as
 * plain Kotlin so they are tested on the JVM and the desktop and web can copy them. A screen
 * is made only when the document has its data, so a short or monthly recap shows the ones it
 * supports. The order is fixed, whatever order the document's beats come in; beats with no
 * screen here (charts, mood arc, personality and the rest) are read and left out.
 */
sealed interface RecapPage {
    /** Seconds before the story moves on by itself; null: it waits for the listener. */
    val seconds: Int?

    data object Welcome : RecapPage {
        override val seconds: Int? = null
    }

    data class Artist(val artist: ArtistEntry, override val seconds: Int) : RecapPage

    /** The first five songs at most; [snippetStartMs] is where the first one's sound starts. */
    data class Songs(val top: List<SongEntry>, val snippetStartMs: Long?, override val seconds: Int) : RecapPage

    data class Album(val album: AlbumEntry, val playThroughs: Long?, override val seconds: Int) : RecapPage

    data class Minutes(val minutes: Long, val days: Long, val hours: Long, val peakHour: Int?, val peakPart: String?, override val seconds: Int) : RecapPage

    /** Pictures made from the screens before it, to share or save. */
    data class Share(val pictures: List<SharePictureKind>) : RecapPage {
        override val seconds: Int? = null
    }

    data class Playlist(val closer: BeatData.Closer) : RecapPage {
        override val seconds: Int? = null
    }
}

enum class SharePictureKind { ARTIST, SONGS, ALBUM, MINUTES }

object RecapPages {
    const val TOP_SONGS = 5

    /** [recap]'s screens; empty when it has nothing a screen shows. */
    fun of(recap: Recap): List<RecapPage> {
        if (recap.kind == RecapKind.NONE) return emptyList()
        var artist: RecapPage.Artist? = null
        var songs: RecapPage.Songs? = null
        var album: RecapPage.Album? = null
        var minutes: RecapPage.Minutes? = null
        var playlist: RecapPage.Playlist? = null
        val clock = recap.beats.firstNotNullOfOrNull { it.data as? BeatData.ListeningClock }
        for (beat in recap.beats) {
            val seconds = beat.seconds
            when (val d = beat.data) {
                is BeatData.TopArtist -> d.top.firstOrNull()?.takeIf { it.name.isNotBlank() }?.let { artist = RecapPage.Artist(it, seconds) }
                is BeatData.TopSong -> d.top.filter { it.title.isNotBlank() }.take(TOP_SONGS).takeIf { it.isNotEmpty() }
                    ?.let { songs = RecapPage.Songs(it, d.snippetStartMs, seconds) }
                is BeatData.TopAlbum -> d.top.firstOrNull()?.takeIf { it.name.isNotBlank() }?.let { album = RecapPage.Album(it, d.playThroughs, seconds) }
                is BeatData.Minutes -> if (d.minutes > 0) minutes = RecapPage.Minutes(d.minutes, d.days, d.hours, clock?.peakHour, d.peakPart, seconds)
                is BeatData.Closer -> if (d.songKeys.isNotEmpty()) playlist = RecapPage.Playlist(d)
                else -> Unit
            }
        }
        val middle = listOfNotNull<RecapPage>(artist, songs, album, minutes)
        if (middle.isEmpty() && playlist == null) return emptyList()
        val pictures = listOfNotNull(
            SharePictureKind.ARTIST.takeIf { artist != null },
            SharePictureKind.SONGS.takeIf { songs != null },
            SharePictureKind.ALBUM.takeIf { album != null },
            SharePictureKind.MINUTES.takeIf { minutes != null },
        )
        return listOf(RecapPage.Welcome) + middle +
            listOfNotNull(pictures.takeIf { it.isNotEmpty() }?.let { RecapPage.Share(it) }, playlist)
    }

    /**
     * The progress bar's segments, as page indexes: the timed screens, then Share, where
     * the story arrives. The bar shows on the timed screens.
     */
    fun segments(pages: List<RecapPage>): List<Int> = pages.indices.filter { pages[it].seconds != null || pages[it] is RecapPage.Share }

    /** The page from which the story counts as finished (the New dot clears). */
    fun finishedFrom(pages: List<RecapPage>): Int =
        pages.indexOfFirst { it is RecapPage.Share || it is RecapPage.Playlist }.takeIf { it >= 0 } ?: pages.lastIndex
}

/** The screens' words. The app's words are English. */
object RecapWords {
    /** The big mark: "’26", or a month's short name. */
    fun mark(recap: Recap): String = recap.month?.let { RecapPeriod.monthName(it).take(3) } ?: "’" + (recap.year % 100).toString().padStart(2, '0')

    fun welcomeTitle(recap: Recap): String = recap.month?.let { "Your ${RecapPeriod.monthName(it)} in music" } ?: "Your year in music"

    fun welcomeButton(recap: Recap): String = if (recap.month == null) "Play my year" else "Play my month"

    /** What the numbers cover, only when it is not the whole span. [counted] is "Nov 30". */
    fun welcomeNote(recap: Recap, counted: String): String? = listOfNotNull(
        if (recap.soFar) "So far, to $counted" else null,
        recap.since?.let { "Since ${RecapFormat.day(it.day)}" },
    ).joinToString(" · ").ifEmpty { null }

    private fun plural(n: Long, one: String) = "${RecapFormat.count(n)} ${if (n == 1L) one else "${one}s"}"

    fun plays(n: Long): String = plural(n, "play")

    /** "38 hours" (to the nearest), or "41 minutes" under an hour. */
    fun listened(ms: Long): String =
        if (ms >= 3_600_000L) plural(RecapFormat.hours(ms), "hour") else plural(ms / 60_000L, "minute")

    fun artistChips(artist: ArtistEntry): List<String> =
        listOfNotNull(if (artist.listenedMs >= 60_000L) listened(artist.listenedMs) else null, plays(artist.plays))

    fun songsTitle(page: RecapPage.Songs): String = if (page.top.size == 1) "Your top song" else "Your songs"

    /** A name set apart (FSI, PDI), so a right-to-left one does not turn the line around. */
    fun apart(name: String): String = if (name.isBlank()) "" else "\u2068$name\u2069"

    fun songLine(song: SongEntry): String = listOf(apart(song.artist), plays(song.plays)).filter { it.isNotBlank() }.joinToString(" · ")

    /** The cookie badge on the top album: the number and, under a play count, what it counts. */
    fun albumBadge(page: RecapPage.Album): Pair<String, String?> {
        val through = page.playThroughs?.takeIf { it > 0 }
        return if (through != null) "${RecapFormat.count(through)}×" to null
        else RecapFormat.count(page.album.plays) to (if (page.album.plays == 1L) "play" else "plays")
    }

    fun albumBadgeSays(page: RecapPage.Album): String =
        page.playThroughs?.takeIf { it > 0 }?.let { "Played start to finish ${times(it)}" } ?: plays(page.album.plays)

    private fun times(n: Long): String = if (n == 1L) "once" else "${RecapFormat.count(n)} times"

    fun albumLine(page: RecapPage.Album): String {
        val through = page.playThroughs?.takeIf { it > 0 }
        val second = if (through != null) "front to back, ${times(through)}" else listened(page.album.listenedMs)
        return listOf(apart(page.album.artist), second).filter { it.isNotBlank() }.joinToString(" · ")
    }

    fun minutesLabel(minutes: Long): String = if (minutes == 1L) "minute of music" else "minutes of music"

    /** "15 whole days, mostly around 10 pm"; null when there is neither. */
    fun minutesLine(page: RecapPage.Minutes): String? {
        val days = page.minutes / (24 * 60)
        val span = when {
            days > 0 -> if (days == 1L) "1 whole day" else "${RecapFormat.count(days)} whole days"
            page.minutes >= 60 -> plural(page.minutes / 60, "hour")
            else -> null
        }
        val hour = page.peakHour
        val peak = when {
            hour != null -> "mostly around ${RecapFormat.hour(hour)}"
            else -> when (page.peakPart) {
                "morning" -> "mostly in the morning"
                "afternoon" -> "mostly in the afternoon"
                "evening" -> "mostly in the evening"
                "lateNight" -> "mostly late at night"
                else -> null
            }
        }
        return listOfNotNull(span, peak).joinToString(", ").replaceFirstChar { it.uppercaseChar() }.ifEmpty { null }
    }

    fun shareTitle(recap: Recap): String = recap.month?.let { "Share your ${RecapPeriod.monthName(it)}" } ?: "Share your year"

    fun playlistButton(recap: Recap): String = "Your ${mark(recap)} playlist"

    fun playlistTitle(recap: Recap, closer: BeatData.Closer): String = closer.title.ifBlank { "Your Top Songs ${recap.label}" }

    /** "100 songs · 6 h 55 min"; the length only when every song's is known. */
    fun playlistLine(closer: BeatData.Closer): String {
        val count = closer.count.takeIf { it > 0 } ?: closer.songKeys.size.toLong()
        val length = if (closer.durationMs > 0 && closer.durationKnown >= count) {
            val minutes = closer.durationMs / 60_000L
            if (minutes >= 60) "${minutes / 60} h ${minutes % 60} min" else "$minutes min"
        } else {
            null
        }
        return listOfNotNull(plural(count, "song"), length).joinToString(" · ")
    }

    /** The first line of a share picture: "My top artist · ’26". */
    fun pictureLabel(recap: Recap, kind: SharePictureKind): String = when (kind) {
        SharePictureKind.ARTIST -> "My top artist"
        SharePictureKind.SONGS -> "My top songs"
        SharePictureKind.ALBUM -> "My top album"
        SharePictureKind.MINUTES -> "My time with music"
    } + " · " + mark(recap)

    fun pictureSays(kind: SharePictureKind): String = when (kind) {
        SharePictureKind.ARTIST -> "Your top artist picture"
        SharePictureKind.SONGS -> "Your top songs picture"
        SharePictureKind.ALBUM -> "Your top album picture"
        SharePictureKind.MINUTES -> "Your time listened picture"
    }
}
