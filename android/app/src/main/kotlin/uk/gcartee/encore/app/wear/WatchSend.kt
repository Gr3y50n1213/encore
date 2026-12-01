package uk.gcartee.encore.app.wear

import android.content.ComponentName
import android.app.job.JobScheduler
import android.app.job.JobInfo
import android.content.Context
import android.net.Uri
import android.util.Log
import com.google.android.gms.wearable.CapabilityClient
import com.google.android.gms.wearable.ChannelClient
import com.google.android.gms.wearable.Wearable
import java.io.File
import java.io.InputStream
import java.security.MessageDigest
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.widgets.SnapshotPrivacy
import uk.gcartee.encore.app.widgets.SnapshotRead
import uk.gcartee.encore.app.widgets.SnapshotReader
import uk.gcartee.encore.core.Network
import uk.gcartee.encore.core.Song
import uk.gcartee.encore.wearlink.KeptSong
import uk.gcartee.encore.wearlink.KeptSongCodec
import uk.gcartee.encore.wearlink.Paths
import uk.gcartee.encore.wearlink.WearGms
import uk.gcartee.encore.wearlink.awaitOrNull

/**
 * ADR android-0017: songs kept on the watch. Only audio already on this phone (downloads and
 * the phone's own music) is sent, over the Data Layer's channels, so the watch needs no
 * server address, sign-in or network. Guest and a profile with a PIN send nothing.
 */
object WatchSend {
    private const val TAG = "WatchSend"
    const val MOST_SONGS = 100
    private const val CLOSE_WAIT_MS = 60_000L

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val oneAtATime = Mutex()
    private val queue = SendQueue
    /** Where the phone's own toast goes, while the screen that asked is around. */
    @Volatile private var speaker: ((String) -> Unit)? = null

    private const val JOB = 61_01
    private const val BACKOFF_MS = 30_000L
    private const val MOST_TRIES = 5

    /**
     * Puts [songs] in the queue for the watch and starts on it; [say] gets a sentence on
     * the main thread, as does the watch. The queue is on disk and a job works through it
     * ([WatchSendJobService]), so closing the app doesn't lose what is left.
     */
    fun send(context: Context, songs: List<Song>, say: (String) -> Unit = {}) {
        val app = context.applicationContext
        scope.launch {
            suspend fun tell(words: String) {
                WearOutputs.say(app, words)
                withContext(Dispatchers.Main) { say(words) }
            }
            val host = CoreHost.get(app)
            val refusal = refusal(host, app)
            if (refusal != null) return@launch tell(refusal)
            if (watch(app) == null) return@launch tell("No watch with Encore in reach")
            val profile = runCatching { host.core.currentProfile() }.getOrNull() ?: return@launch
            val at = System.currentTimeMillis()
            val wanted = songs.distinctBy { it.id }.take(MOST_SONGS).map { song ->
                Waiting(profile, song.id, at, 0, song.durationMs, song.title, song.artist, song.albumTitle.orEmpty())
            }
            queue.add(app, wanted)
            if (wanted.size == 1) tell("Sending 1 song to your watch") else tell("Sending ${wanted.size} songs to your watch")
            speaker = say
            start(app)
        }
    }

    /** Carries on with what is still queued (the app opened, a profile opened). */
    fun resume(context: Context) {
        if (queue.read(context).isNotEmpty()) start(context.applicationContext)
    }

    private fun start(context: Context) {
        schedule(context)
        scope.launch { drain(context) }
    }

    private fun schedule(context: Context) {
        val jobs = context.getSystemService(JobScheduler::class.java) ?: return
        if (jobs.getPendingJob(JOB) != null) return
        runCatching {
            jobs.schedule(
                JobInfo.Builder(JOB, ComponentName(context, WatchSendJobService::class.java))
                    .setOverrideDeadline(0)
                    .setBackoffCriteria(BACKOFF_MS, JobInfo.BACKOFF_POLICY_EXPONENTIAL)
                    .build(),
            )
        }.onFailure { Log.w(TAG, "No job for the watch: ${it.javaClass.simpleName}") }
    }

    /**
     * Sends the open profile's queued songs, one at a time. True when some are left that
     * another try may get there.
     */
    suspend fun drain(context: Context): Boolean = oneAtATime.withLock {
        if (queue.read(context).isEmpty()) return@withLock false
        val host = CoreHost.get(context)
        if (!host.ensureProfile()) return@withLock false
        val profile = runCatching { host.core.currentProfile() }.getOrNull() ?: return@withLock false
        var sent = 0
        var absent = 0
        var failed = 0
        var again = false
        while (true) {
            val next = queue.read(context).firstOrNull { it.profile == profile } ?: break
            // Guest or a PIN since it was asked for: nothing of this profile goes.
            val refusal = refusal(host, context)
            if (refusal != null) {
                queue.drop(context) { it.profile == profile }
                break
            }
            val node = watch(context)
            if (node == null) {
                again = true
                break
            }
            val audio = localAudio(host, context, next.songId)
            if (audio == null) {
                absent++
                queue.drop(context) { it.same(next) }
                continue
            }
            val meta = KeptSong(key(profile, next.songId), next.title, next.artist, next.album, next.durationMs, audio.size)
            val ok = runCatching { transfer(context, node, meta, audio) }
                .onFailure { Log.w(TAG, "A song didn't reach the watch: ${it.javaClass.simpleName}") }
                .getOrDefault(false)
            if (ok) {
                sent++
                queue.drop(context) { it.same(next) }
            } else if (next.tries + 1 >= MOST_TRIES) {
                failed++
                queue.drop(context) { it.same(next) }
            } else {
                queue.tried(context, next)
                again = true
                break
            }
        }
        if (sent + absent + failed > 0 && !again) {
            val words = summary(sent, absent, failed)
            WearOutputs.say(context, words)
            withContext(Dispatchers.Main) { speaker?.invoke(words) }
        }
        again
    }

    fun summary(sent: Int, absent: Int, failed: Int): String {
        fun songs(n: Int) = if (n == 1) "1 song" else "$n songs"
        val parts = ArrayList<String>()
        if (sent > 0) parts += "Sent ${songs(sent)} to your watch"
        if (absent > 0) parts += if (sent == 0 && failed == 0) "Download ${if (absent == 1) "it" else "them"} to this phone first" else "${songs(absent)} not downloaded to this phone"
        if (failed > 0) parts += "${songs(failed)} didn't get there"
        return parts.joinToString(". ").ifEmpty { "Nothing to send" }
    }

    /** The file's name on the watch: the profile is only a hash there. */
    fun key(profileId: String, songId: Long): String = "${hash(profileId)}-${songId.toString(16)}"

    fun hash(profileId: String): String = MessageDigest.getInstance("SHA-256").digest(profileId.toByteArray())
        .take(6).joinToString("") { "%02x".format(it.toInt() and 0xff) }

    private fun refusal(host: CoreHost, context: Context): String? {
        val profile = runCatching { host.core.currentProfile() }.getOrNull() ?: return "Open Encore on your phone"
        if (host.listening.guestOn.value) return "Guest keeps no songs on a watch"
        val read = SnapshotReader.read(SnapshotReader.widgetsDir(context.filesDir), profile)
        val privacy = (read as? SnapshotRead.Ok)?.snapshot?.privacy
        return if (privacy != null && privacy != SnapshotPrivacy.NORMAL) "A profile with a PIN keeps no songs on a watch" else null
    }

    private suspend fun watch(context: Context): String? {
        if (!WearGms.available(context)) return null
        val nodes = Wearable.getCapabilityClient(context)
            .getCapability(Paths.WATCH_CAPABILITY, CapabilityClient.FILTER_REACHABLE)
            .awaitOrNull()?.nodes.orEmpty()
        return (nodes.firstOrNull { it.isNearby } ?: nodes.firstOrNull())?.id
    }

    private class Audio(val size: Long, val open: () -> InputStream?)

    /** The song's audio if it is on this phone, as the player would open it. */
    private fun localAudio(host: CoreHost, context: Context, songId: Long): Audio? {
        return runCatching<Audio?> {
        val info = host.core.streamFor(songId, Network.WIFI)
        if (!info.local) return@runCatching null
        val uri = Uri.parse(info.url)
        if (uri.scheme == "file") {
            val file = File(uri.path.orEmpty())
            if (file.isFile && file.length() > 0) Audio(file.length()) { file.inputStream() } else null
        } else {
            val size = context.contentResolver.openAssetFileDescriptor(uri, "r")?.use { it.length } ?: -1L
            if (size > 0) Audio(size) { context.contentResolver.openInputStream(uri) } else null
        }
        }.getOrNull()
    }

    private suspend fun transfer(context: Context, node: String, meta: KeptSong, audio: Audio): Boolean {
        val client = Wearable.getChannelClient(context)
        val channel = client.openChannel(node, Paths.SONG_CHANNEL + meta.key).awaitOrNull() ?: return false
        // The watch closes the channel once it has the whole song.
        val closed = CompletableDeferred<Unit>()
        val callback = object : ChannelClient.ChannelCallback() {
            override fun onChannelClosed(c: ChannelClient.Channel, closeReason: Int, appSpecificErrorCode: Int) {
                closed.complete(Unit)
            }
        }
        client.registerChannelCallback(channel, callback).awaitOrNull()
        try {
            val out = client.getOutputStream(channel).awaitOrNull() ?: return false
            out.use { sink ->
                KeptSongCodec.write(sink, meta)
                val source = audio.open() ?: return false
                source.use { it.copyTo(sink) }
            }
            return withTimeoutOrNull(CLOSE_WAIT_MS) { closed.await() } != null
        } finally {
            client.unregisterChannelCallback(callback)
            client.close(channel)
        }
    }
}
