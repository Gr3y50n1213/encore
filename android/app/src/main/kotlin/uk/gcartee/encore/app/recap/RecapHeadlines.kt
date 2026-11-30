package uk.gcartee.encore.app.recap

import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.widgets.HeadlineState
import uk.gcartee.encore.app.widgets.RecapHeadline
import uk.gcartee.encore.app.widgets.RecapHeadlineFiles
import uk.gcartee.encore.app.widgets.WidgetSync

/**
 * Writes the Recap widget's headline (widgets/RecapHeadline.kt) for the open profile, in
 * the app's process where the core already runs. The widget never builds a recap itself.
 */
object RecapHeadlines {
    /** A headline this young isn't built again: widgets are told of every song change. */
    private const val FRESH_MS = 15L * 60L * 1000L
    private val one = Mutex()

    /** The year the widget shows: last year until its final run ends (8 January), else this one. */
    fun year(today: LocalDate): Int = RecapRules.seasonYear(today) ?: today.year

    /** Pure: what a document says on the widget. */
    fun of(profileId: String, recap: Recap, nowUtcMs: Long): RecapHeadline {
        val state = when {
            recap.noneReason == "off" -> HeadlineState.OFF
            recap.kind == RecapKind.NONE -> HeadlineState.NOT_YET
            else -> HeadlineState.READY
        }
        val artist = recap.beats.firstNotNullOfOrNull { (it.data as? BeatData.TopArtist)?.top?.firstOrNull()?.name }
            ?: recap.detail?.topArtists?.firstOrNull()?.name
        val colour = if (state == HeadlineState.READY) {
            val c = PackColours(PackId.EDITORIAL, recap.palette)
            c.year.firstOrNull()?.let { RecapColour.darkForWhite(it) } ?: RecapColour.darkForWhite(c.spot) ?: c.ink
        } else {
            null
        }
        return RecapHeadline(profileId, recap.year, state, recap.totals.minutes, artist, colour, recap.soFar, nowUtcMs)
    }

    /** Whether [old] must be built again for [year]; [off] is Recap's switch now. */
    fun due(old: RecapHeadline?, year: Int, off: Boolean, nowUtcMs: Long): Boolean =
        old == null || old.year != year || (old.state == HeadlineState.OFF) != off ||
            nowUtcMs - old.writtenAtUtcMs !in 0 until FRESH_MS

    /** True when a file changed, so the widget should be drawn again. */
    suspend fun refresh(host: CoreHost): Boolean = one.withLock {
        val dir = RecapHeadlineFiles.dir(host.context.filesDir)
        runCatching { host.core.profiles().map { it.profileId }.toSet() }.onSuccess { RecapHeadlineFiles.keepOnly(dir, it) }
        val profile = runCatching { host.core.currentProfile() }.getOrNull() ?: return@withLock false
        // Guest has no recap, and nothing of it is written.
        if (RecapStore.isGuest(host)) return@withLock false
        val now = System.currentTimeMillis()
        val year = year(LocalDate.now(ZoneId.systemDefault()))
        val off = !RecapSwitch.on(host.context, profile)
        if (!due(RecapHeadlineFiles.read(dir, profile), year, off, now)) return@withLock false
        val recap = RecapStore.load(host, year).getOrNull() ?: return@withLock false
        // A profile switched while it was built never takes another's headline.
        if (runCatching { host.core.currentProfile() }.getOrNull() != profile) return@withLock false
        RecapHeadlineFiles.write(dir, of(profile, recap, now))
        true
    }

    /** After Recap is switched or history is cleared: nothing old stays on the home screen. */
    fun forget(host: CoreHost) {
        RecapStore.forget()
        runCatching { host.core.currentProfile() }.getOrNull()
            ?.let { RecapHeadlineFiles.delete(RecapHeadlineFiles.dir(host.context.filesDir), it) }
        WidgetSync.request(host)
    }
}
