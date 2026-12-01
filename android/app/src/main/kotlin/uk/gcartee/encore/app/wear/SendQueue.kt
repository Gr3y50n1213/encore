package uk.gcartee.encore.app.wear

import android.app.job.JobParameters
import android.app.job.JobService
import android.content.Context
import java.io.File
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/** One song waiting to go to the watch. */
data class Waiting(
    val profile: String,
    val songId: Long,
    val askedAtMs: Long,
    val tries: Int,
    val durationMs: Long,
    val title: String,
    val artist: String,
    val album: String,
) {
    fun same(other: Waiting) = profile == other.profile && songId == other.songId

    fun line(): String = listOf(profile, songId, askedAtMs, tries, durationMs, title, artist, album)
        .joinToString("\t") { it.toString().replace('\t', ' ').replace('\n', ' ').replace('\r', ' ') }

    companion object {
        fun parse(line: String): Waiting? {
            val f = line.split('\t')
            if (f.size != 8) return null
            return Waiting(
                f[0], f[1].toLongOrNull() ?: return null, f[2].toLongOrNull() ?: return null,
                f[3].toIntOrNull() ?: return null, f[4].toLongOrNull() ?: return null, f[5], f[6], f[7],
            )
        }
    }
}

/** The songs still to be sent, in the app's private storage (never backed up). */
object SendQueue {
    /** A song nobody could take for a week is forgotten. */
    private const val KEPT_MS = 7L * 24 * 60 * 60 * 1000

    private fun file(context: Context) =
        File(File(context.noBackupFilesDir, "watch").apply { mkdirs() }, "queue")

    @Synchronized
    fun read(context: Context): List<Waiting> {
        val old = System.currentTimeMillis() - KEPT_MS
        return file(context).takeIf { it.isFile }?.readLines().orEmpty().mapNotNull(Waiting::parse).filter { it.askedAtMs >= old }
    }

    @Synchronized
    private fun write(context: Context, songs: List<Waiting>) {
        val to = file(context)
        val part = File(to.path + ".part")
        part.writeText(songs.joinToString("") { it.line() + "\n" })
        part.renameTo(to)
    }

    @Synchronized
    fun add(context: Context, songs: List<Waiting>) {
        write(context, read(context).filterNot { had -> songs.any { it.same(had) } } + songs)
    }

    @Synchronized
    fun drop(context: Context, which: (Waiting) -> Boolean) = write(context, read(context).filterNot(which))

    @Synchronized
    fun tried(context: Context, song: Waiting) =
        write(context, read(context).map { if (it.same(song)) it.copy(tries = it.tries + 1) else it })
}

/**
 * ADR android-0018: keeps the app alive while the queue goes to the watch, so a long album
 * arrives with the phone app closed. Android gives a job some minutes; what is left is
 * tried again.
 */
class WatchSendJobService : JobService() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private var running: Job? = null

    override fun onStartJob(params: JobParameters): Boolean {
        running = scope.launch {
            val again = runCatching { WatchSend.drain(applicationContext) }.getOrDefault(true)
            jobFinished(params, again)
        }
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean {
        running?.cancel()
        return true
    }

    override fun onDestroy() {
        scope.cancel()
        super.onDestroy()
    }
}
