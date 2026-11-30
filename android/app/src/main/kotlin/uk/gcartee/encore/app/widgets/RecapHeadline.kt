package uk.gcartee.encore.app.widgets

import java.io.File
import org.json.JSONException
import org.json.JSONObject

/** What the Recap widget has to say about a year. */
enum class HeadlineState { READY, NOT_YET, OFF }

/**
 * The Recap widget's few facts (board 34, item 3: the top artist and the minutes so far).
 * The core's widget file does not carry them yet (its `recap` is always null), so the app
 * writes this small file beside it whenever it runs (RecapHeadlines, outside `widgets/`),
 * and the widget only reads it. [colour] is the year's lead colour, deep enough for white.
 */
data class RecapHeadline(
    val profileId: String,
    val year: Int,
    val state: HeadlineState,
    val minutes: Long = 0,
    val topArtist: String? = null,
    val colour: Int? = null,
    /** The year has not ended yet. */
    val soFar: Boolean = false,
    val writtenAtUtcMs: Long,
)

/** The files, one per profile, in the app's private folder (never backed up). */
object RecapHeadlineFiles {
    private const val SCHEMA = 1

    fun dir(filesDir: File): File = File(filesDir, "recap-widget")

    private fun file(dir: File, profileId: String): File? =
        if (SnapshotReader.isSafeName(profileId)) File(dir, "$profileId.json") else null

    fun encode(h: RecapHeadline): String = JSONObject()
        .put("schema", SCHEMA)
        .put("profileId", h.profileId)
        .put("year", h.year)
        .put("state", h.state.name)
        .put("minutes", h.minutes)
        .put("topArtist", h.topArtist ?: JSONObject.NULL)
        .put("colour", h.colour ?: JSONObject.NULL)
        .put("soFar", h.soFar)
        .put("writtenAtUtcMs", h.writtenAtUtcMs)
        .toString()

    /** Null for anything this app did not write: another schema, a missing field, not JSON. */
    fun decode(text: String): RecapHeadline? = try {
        val o = JSONObject(text)
        val state = HeadlineState.entries.firstOrNull { it.name == o.optString("state") }
        if (o.optInt("schema") != SCHEMA || state == null) {
            null
        } else {
            RecapHeadline(
                profileId = o.getString("profileId"),
                year = o.getInt("year"),
                state = state,
                minutes = o.optLong("minutes"),
                topArtist = if (o.isNull("topArtist")) null else o.optString("topArtist").ifBlank { null },
                colour = if (o.isNull("colour")) null else o.optInt("colour"),
                soFar = o.optBoolean("soFar"),
                writtenAtUtcMs = o.getLong("writtenAtUtcMs"),
            )
        }
    } catch (e: JSONException) {
        null
    }

    /** The profile's own headline, never another's. */
    fun read(dir: File, profileId: String): RecapHeadline? {
        val f = file(dir, profileId)?.takeIf { it.isFile } ?: return null
        return runCatching { decode(f.readText()) }.getOrNull()?.takeIf { it.profileId == profileId }
    }

    fun write(dir: File, headline: RecapHeadline) {
        val f = file(dir, headline.profileId) ?: return
        dir.mkdirs()
        val part = File(dir, "${f.name}.part")
        part.writeText(encode(headline))
        if (!part.renameTo(f)) {
            f.delete()
            part.renameTo(f)
        }
    }

    fun delete(dir: File, profileId: String) {
        file(dir, profileId)?.delete()
    }

    /** Removes the files of profiles that are no longer on this device. */
    fun keepOnly(dir: File, profileIds: Set<String>) {
        dir.listFiles()?.filter { it.name.removeSuffix(".part").removeSuffix(".json") !in profileIds }?.forEach { it.delete() }
    }
}

/** What the Recap widget draws. */
sealed interface RecapView {
    data class Card(val kind: CardKind, val tap: WidgetTarget) : RecapView

    /** Words only: nothing written yet, Recap off, or too few plays. */
    enum class Words { OPEN_APP, OFF, NOT_YET }

    data class Message(val words: Words, val tap: WidgetTarget) : RecapView

    data class Year(
        val headline: RecapHeadline,
        /** Over 24 h old: says Open Encore to refresh. */
        val stale: Boolean,
        /** Null opens the year's story; the switcher or the app otherwise. */
        val open: WidgetTarget?,
    ) : RecapView
}

/** Pure rules for the Recap widget: the other history widget's cards, then the headline. */
object RecapStates {
    fun view(read: SnapshotRead?, headline: RecapHeadline?, canControl: Boolean, nowUtcMs: Long): RecapView {
        when (read) {
            null, SnapshotRead.Unreadable -> return RecapView.Card(CardKind.OPEN_APP, WidgetTarget.APP)
            SnapshotRead.Missing -> return RecapView.Card(CardKind.REMOVED, WidgetTarget.PROFILES)
            is SnapshotRead.Ok -> when (read.snapshot.privacy) {
                SnapshotPrivacy.LOCKED -> return RecapView.Card(CardKind.LOCKED, WidgetTarget.APP)
                SnapshotPrivacy.GUEST -> return RecapView.Card(CardKind.OPEN_APP, WidgetTarget.APP)
                SnapshotPrivacy.NORMAL -> Unit
            }
        }
        val elsewhere = if (canControl) WidgetTarget.APP else WidgetTarget.PROFILES
        if (headline == null) return RecapView.Message(RecapView.Words.OPEN_APP, elsewhere)
        return when (headline.state) {
            HeadlineState.OFF -> RecapView.Message(RecapView.Words.OFF, elsewhere)
            HeadlineState.NOT_YET -> RecapView.Message(RecapView.Words.NOT_YET, elsewhere)
            HeadlineState.READY -> {
                val stale = nowUtcMs - headline.writtenAtUtcMs > NowPlayingStates.STALE_MS
                RecapView.Year(headline, stale, if (stale) WidgetTarget.APP else if (canControl) null else WidgetTarget.PROFILES)
            }
        }
    }
}

/**
 * The request the Recap widget sends the app (MainActivity puts it in `host.openRequest`,
 * EncoreRoot acts on it): `recap:<year>:<profileId>`.
 */
object RecapOpenRequest {
    private const val PREFIX = "recap:"

    data class Parsed(val year: Int, val profileId: String)

    fun encode(year: Int, profileId: String): String = "$PREFIX$year:$profileId"

    fun parse(request: String?): Parsed? {
        if (request == null || !request.startsWith(PREFIX)) return null
        val parts = request.removePrefix(PREFIX).split(':', limit = 2)
        if (parts.size != 2) return null
        val year = parts[0].toIntOrNull()?.takeIf { it in 2000..9999 } ?: return null
        if (!SnapshotReader.isSafeName(parts[1])) return null
        return Parsed(year, parts[1])
    }
}
