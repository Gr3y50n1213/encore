package uk.gcartee.encore.app.wear

import android.content.Context
import android.util.Log
import com.google.android.gms.wearable.DataEvent
import com.google.android.gms.wearable.DataEventBuffer
import com.google.android.gms.wearable.DataMapItem
import com.google.android.gms.wearable.MessageEvent
import com.google.android.gms.wearable.Wearable
import com.google.android.gms.wearable.WearableListenerService
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.wearlink.Paths
import uk.gcartee.encore.wearlink.WatchPlay
import uk.gcartee.encore.wearlink.WatchPlayCodec
import uk.gcartee.encore.wearlink.WearCommand
import uk.gcartee.encore.wearlink.WearGms

/**
 * Stage W1: the watch's commands ([Paths.CMD]). Google Play services binds this service
 * when a message arrives and checks that the caller is itself; the Data Layer only
 * delivers messages from the same app, signed with the same key, on a paired watch.
 */
class WearCommandService : WearableListenerService() {
    /** ADR android-0018: plays made on the watch, delivered even with the app closed. */
    override fun onDataChanged(events: DataEventBuffer) {
        val plays = ArrayList<Pair<android.net.Uri, WatchPlay>>()
        for (event in events) {
            val item = event.dataItem
            if (event.type != DataEvent.TYPE_CHANGED || item.uri.path?.startsWith(Paths.PLAYS) != true) continue
            val map = runCatching { DataMapItem.fromDataItem(item).dataMap }.getOrNull() ?: continue
            WatchPlayCodec.decode(WearGms.values(map))?.let { plays += item.uri to it }
        }
        if (plays.isEmpty()) return
        // On disk before the watch's items are deleted.
        runCatching { WatchPlays.keep(applicationContext, plays.map { it.second }) }
            .onFailure { return }
        // The items the phone has handled are deleted, so they aren't delivered again.
        plays.forEach { runCatching { Wearable.getDataClient(applicationContext).deleteDataItems(it.first) } }
        val host = CoreHost.get(applicationContext)
        if (host.ensureProfile()) WatchPlays.apply(applicationContext, host)
    }

    override fun onMessageReceived(event: MessageEvent) {
        if (event.path != Paths.CMD) return
        val command = WearCommand.parse(event.data)
        if (command == null) {
            Log.w(TAG, "Ignored a message that isn't a command")
            return
        }
        WearCommands.run(applicationContext, command)
    }

    private companion object {
        const val TAG = "WearCommand"
    }
}
