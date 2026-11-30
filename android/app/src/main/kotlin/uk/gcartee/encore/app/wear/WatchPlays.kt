package uk.gcartee.encore.app.wear

import android.content.Context
import android.net.Uri
import android.util.Log
import com.google.android.gms.wearable.PutDataMapRequest
import com.google.android.gms.wearable.Wearable
import java.io.File
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.core.EncoreException
import uk.gcartee.encore.core.EndReason
import uk.gcartee.encore.wearlink.KeptSong
import uk.gcartee.encore.wearlink.Paths
import uk.gcartee.encore.wearlink.ForgetCodec
import uk.gcartee.encore.wearlink.WatchPlay
import uk.gcartee.encore.wearlink.WearGms
import uk.gcartee.encore.wearlink.awaitOrNull

/**
 * When a profile recorded nothing (Private listening, Guest, Learn from my listening off),
 * as the phone saw it: "from-to" spans, comma separated, the last one open while it lasts.
 * A play from the watch that overlaps one is dropped, however late it arrives.
 */
object Unrecorded {
    private const val MOST = 200
    private const val OPEN = Long.MAX_VALUE

    private fun spans(saved: String): List<LongRange> = saved.split(',').mapNotNull { part ->
        val from = part.substringBefore('-').toLongOrNull() ?: return@mapNotNull null
        val to = part.substringAfter('-', "").toLongOrNull() ?: OPEN
        from..to
    }

    private fun text(spans: List<LongRange>): String =
        spans.takeLast(MOST).joinToString(",") { if (it.last == OPEN) "${it.first}-" else "${it.first}-${it.last}" }

    /** [saved] after the phone saw it recording, or not, at [now]. */
    fun note(saved: String, recording: Boolean, now: Long): String {
        val all = spans(saved)
        val open = all.lastOrNull()?.takeIf { it.last == OPEN }
        return when {
            !recording && open == null -> text(all + listOf(now..OPEN))
            recording && open != null -> text(all.dropLast(1) + listOf(open.first..now))
            else -> saved
        }
    }

    /** Whether any of [from]..[to] was a time when nothing was recorded. */
    fun overlaps(saved: String, from: Long, to: Long): Boolean = spans(saved).any { from <= it.last && to >= it.first }
}

/** A pending play's line on disk. */
object PendingPlays {
    fun line(p: WatchPlay): String = "${p.key} ${p.startedUtcMs} ${p.utcOffsetMinutes} ${p.listenedMs} ${p.end.name}"

    fun parse(line: String): WatchPlay? {
        val f = line.split(' ')
        if (f.size != 5 || !KeptSong.isSafeKey(f[0])) return null
        val end = WatchPlay.Ending.entries.firstOrNull { it.name == f[4] } ?: return null
        return WatchPlay(f[0], f[1].toLongOrNull() ?: return null, f[2].toIntOrNull() ?: return null, f[3].toLongOrNull() ?: return null, end)
    }
}

/**
 * ADR android-0018: plays made on the watch. They are kept on disk as they arrive, and
 * written into the history of their profile the next time it is open and recording.
 */
object WatchPlays {
    private const val TAG = "WatchPlays"
    private const val PREFS = "watch-unrecorded"
    private const val MOST_PENDING = 2000

    private fun file(context: Context) = File(File(context.filesDir, "watch").apply { mkdirs() }, "plays")

    private fun read(context: Context): List<WatchPlay> =
        file(context).takeIf { it.isFile }?.readLines().orEmpty().mapNotNull(PendingPlays::parse)

    private fun write(context: Context, plays: List<WatchPlay>) {
        val to = file(context)
        val part = File(to.path + ".part")
        part.writeText(plays.takeLast(MOST_PENDING).joinToString("") { PendingPlays.line(it) + "\n" })
        part.renameTo(to)
    }

    @Synchronized
    fun keep(context: Context, plays: List<WatchPlay>) {
        write(context, (read(context) + plays).distinct())
    }

    /** The phone saw [profile] recording, or not (Listening). */
    fun noted(context: Context, profile: String, recording: Boolean) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val before = prefs.getString(profile, "").orEmpty()
        val after = Unrecorded.note(before, recording, System.currentTimeMillis())
        if (after != before) prefs.edit().putString(profile, after).apply()
    }

    /** Writes what is waiting for the open profile, and drops what nobody may keep. */
    @Synchronized
    fun apply(context: Context, host: CoreHost) {
        val waiting = read(context)
        if (waiting.isEmpty()) return
        val open = runCatching { host.core.currentProfile() }.getOrNull() ?: return
        val profiles = runCatching { host.core.profiles() }.getOrNull() ?: return
        val state = runCatching { host.core.listeningState() }.getOrNull() ?: return
        val recording = !state.privateListening && !state.guest && state.learning
        val here = WatchSend.hash(open)
        val known = profiles.map { WatchSend.hash(it.profileId) }.toSet()
        val off = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(open, "").orEmpty()
        var written = false
        val left = waiting.filter { play ->
            val owner = KeptSong.profileOf(play.key)
            // Another profile's wait for it; a removed profile's go.
            if (owner != here) return@filter owner in known
            if (Unrecorded.overlaps(off, play.startedUtcMs, play.startedUtcMs + play.listenedMs)) return@filter false
            if (!recording) return@filter true
            val song = KeptSong.songOf(play.key) ?: return@filter false
            val reason = when (play.end) {
                WatchPlay.Ending.FINISHED -> EndReason.FINISHED
                WatchPlay.Ending.SKIPPED -> EndReason.SKIPPED
                WatchPlay.Ending.STOPPED -> EndReason.ENDED_BY_SYSTEM
            }
            runCatching { host.core.recordOfflinePlay(song, play.startedUtcMs, play.utcOffsetMinutes, play.listenedMs, reason) }
                .fold(
                    onSuccess = {
                        written = written || it
                        false
                    },
                    onFailure = {
                        Log.w(TAG, "A play from the watch wasn't written: ${it.javaClass.simpleName}")
                        // A song that has left the library has no history to join.
                        it !is EncoreException.NotFound
                    },
                )
        }
        write(context, left)
        if (written) host.remoteChanges.value++
    }
}

/**
 * ADR android-0018: a profile removed from this phone takes its songs off the watch. The
 * list of removed profiles (as the hashes in their songs' names) stays in a DataItem, which
 * reaches the watch whenever it is next in reach.
 */
object WatchForget {
    private const val PREFS = "watch-profiles"
    private const val KNOWN = "known"
    private const val FORGOTTEN = "forgotten"
    private const val SENT = "sent"

    /** The profiles to remember and to forget, from what was known and what is here now. */
    fun step(known: Set<String>, forgotten: Set<String>, current: Set<String>): Pair<Set<String>, Set<String>> =
        current to (forgotten + (known - current)) - current

    suspend fun reconcile(context: Context, host: CoreHost) {
        val current = runCatching { host.core.profiles() }.getOrNull()?.map { WatchSend.hash(it.profileId) }?.toSet() ?: return
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val (known, forgotten) = step(
            prefs.getStringSet(KNOWN, null).orEmpty(),
            prefs.getStringSet(FORGOTTEN, null).orEmpty(),
            current,
        )
        prefs.edit().putStringSet(KNOWN, known).putStringSet(FORGOTTEN, forgotten).apply()
        if (forgotten.isEmpty() || prefs.getStringSet(SENT, null) == forgotten || !WearGms.available(context)) return
        val request = PutDataMapRequest.create(Paths.FORGET)
        WearGms.put(request.dataMap, ForgetCodec.encode(forgotten))
        request.setUrgent()
        val put = runCatching { Wearable.getDataClient(context).putDataItem(request.asPutDataRequest()).awaitOrNull() }.getOrNull()
        if (put != null) prefs.edit().putStringSet(SENT, forgotten).apply()
    }

    /** The items the phone has handled are deleted, so they aren't delivered again. */
    internal fun done(context: Context, item: Uri) {
        runCatching { Wearable.getDataClient(context).deleteDataItems(item) }
    }
}
