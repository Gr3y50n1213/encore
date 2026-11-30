package uk.gcartee.encore.wear

import android.net.Uri
import android.util.Log
import com.google.android.gms.tasks.Tasks
import com.google.android.gms.wearable.ChannelClient
import com.google.android.gms.wearable.Wearable
import java.util.concurrent.TimeUnit
import uk.gcartee.encore.wearlink.KeptSong
import uk.gcartee.encore.wearlink.Paths
import com.google.android.gms.wearable.DataEvent
import com.google.android.gms.wearable.DataEventBuffer
import com.google.android.gms.wearable.WearableListenerService

/**
 * The phone's DataItems ([uk.gcartee.encore.wearlink.Paths]): Google Play services binds
 * this when one changes, on a background thread, and checks that the caller is itself.
 */
class WatchDataService : WearableListenerService() {
    /** ADR android-0017: a song from the phone. Play services writes it to the file. */
    override fun onChannelOpened(channel: ChannelClient.Channel) {
        val key = songKey(channel.path) ?: return
        val file = KeptStore.incoming(this, key)
        file.delete()
        runCatching { Tasks.await(Wearable.getChannelClient(this).receiveFile(channel, Uri.fromFile(file), false), OPEN_TIMEOUT_S, TimeUnit.SECONDS) }
            .onFailure { Log.w("WatchData", "Couldn't take a song: ${it.javaClass.simpleName}") }
    }

    /** The whole of it has arrived (or it broke off): keep it if it is complete. */
    override fun onInputClosed(channel: ChannelClient.Channel, closeReason: Int, appSpecificErrorCode: Int) {
        val key = songKey(channel.path) ?: return
        KeptStore.receive(this, key)
        Wearable.getChannelClient(this).close(channel)
    }

    private fun songKey(path: String): String? =
        if (path.startsWith(Paths.SONG_CHANNEL)) path.removePrefix(Paths.SONG_CHANNEL).takeIf(KeptSong::isSafeKey) else null

    private companion object {
        const val OPEN_TIMEOUT_S = 10L
    }

    override fun onDataChanged(events: DataEventBuffer) {
        for (event in events) {
            // The watch's own plays, on their way to the phone.
            if (event.dataItem.uri.path?.startsWith(Paths.PLAYS) == true) continue
            when (event.type) {
                DataEvent.TYPE_CHANGED -> WatchStore.ingest(this, event.dataItem)
                DataEvent.TYPE_DELETED -> WatchStore.forget(this, event.dataItem.uri.path)
            }
        }
    }
}
