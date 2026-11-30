package uk.gcartee.encore.app.widgets

/** What the Recap widget draws. */
sealed interface RecapView {
    data class Card(val kind: CardKind, val tap: WidgetTarget) : RecapView

    /** Words only: no recap data in the file yet, Recap off, or too few plays. */
    enum class Words { OPEN_APP, OFF, NOT_YET }

    data class Message(val words: Words, val tap: WidgetTarget) : RecapView

    data class Year(
        val profileId: String,
        val recap: SnapshotRecap,
        /** Over 24 h old: says Open Encore to refresh. */
        val stale: Boolean,
        /** Null opens the year's story; the switcher or the app otherwise. */
        val open: WidgetTarget?,
    ) : RecapView
}

/** Pure rules for the Recap widget: the other history widget's cards, then the year so far. */
object RecapStates {
    /** [recapOn] is the profile's Recap switch. */
    fun view(read: SnapshotRead?, recapOn: Boolean, canControl: Boolean, nowUtcMs: Long): RecapView {
        val snapshot = when (read) {
            null, SnapshotRead.Unreadable -> return RecapView.Card(CardKind.OPEN_APP, WidgetTarget.APP)
            SnapshotRead.Missing -> return RecapView.Card(CardKind.REMOVED, WidgetTarget.PROFILES)
            is SnapshotRead.Ok -> when (read.snapshot.privacy) {
                SnapshotPrivacy.LOCKED -> return RecapView.Card(CardKind.LOCKED, WidgetTarget.APP)
                SnapshotPrivacy.GUEST -> return RecapView.Card(CardKind.OPEN_APP, WidgetTarget.APP)
                SnapshotPrivacy.NORMAL -> read.snapshot
            }
        }
        val elsewhere = if (canControl) WidgetTarget.APP else WidgetTarget.PROFILES
        if (!recapOn) return RecapView.Message(RecapView.Words.OFF, elsewhere)
        val recap = snapshot.recap ?: return RecapView.Message(RecapView.Words.OPEN_APP, elsewhere)
        if (!recap.ready) return RecapView.Message(RecapView.Words.NOT_YET, elsewhere)
        val stale = nowUtcMs - snapshot.writtenAtUtcMs > NowPlayingStates.STALE_MS
        val open = if (stale) WidgetTarget.APP else if (canControl) null else WidgetTarget.PROFILES
        return RecapView.Year(snapshot.profileId, recap, stale, open)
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
