package uk.gcartee.encore.app.wear

import android.content.Context
import android.util.Log
import com.google.android.gms.wearable.Asset
import com.google.android.gms.wearable.CapabilityClient
import com.google.android.gms.wearable.ChannelClient
import com.google.android.gms.wearable.PutDataMapRequest
import com.google.android.gms.wearable.Wearable
import java.io.InputStream
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import uk.gcartee.encore.wearlink.KeptSong
import uk.gcartee.encore.wearlink.KeptSongCodec
import uk.gcartee.encore.wearlink.Paths
import uk.gcartee.encore.wearlink.WearGms
import uk.gcartee.encore.wearlink.awaitOrNull

/**
 * The phone's only calls into Google's watch library (the Wear OS Data Layer), for the
 * builds that carry it. The F-Droid build has a twin in src/foss that does nothing
 * (docs/adr/android-0021-a-build-without-google.md): keep the two in step.
 */
internal object WearBridge {
    private const val TAG = "WearBridge"
    private const val CLOSE_WAIT_MS = 60_000L

    /** False on a device without Google Play services. */
    fun available(context: Context): Boolean = WearGms.available(context)

    /** [onChange] hears whether a watch with the Encore watch app is in reach, now and on each change. */
    fun watchForWatches(context: Context, scope: CoroutineScope, onChange: (Boolean) -> Unit) {
        val capabilities = Wearable.getCapabilityClient(context)
        scope.launch {
            val info = capabilities.getCapability(Paths.WATCH_CAPABILITY, CapabilityClient.FILTER_REACHABLE).awaitOrNull()
            onChange(info?.nodes?.isNotEmpty() == true)
        }
        runCatching {
            capabilities.addListener({ info -> onChange(info.nodes.isNotEmpty()) }, Paths.WATCH_CAPABILITY)
        }.onFailure { Log.w(TAG, "No capability listener: ${it.javaClass.simpleName}") }
    }

    /** Puts [values] at [path] for the watch, with [asset] under [assetKey]. True when it was taken. */
    suspend fun put(
        context: Context,
        path: String,
        values: Map<String, Any>,
        urgent: Boolean,
        assetKey: String? = null,
        asset: ByteArray? = null,
    ): Boolean {
        val request = PutDataMapRequest.create(path)
        WearGms.put(request.dataMap, values)
        if (assetKey != null && asset != null) request.dataMap.putAsset(assetKey, Asset.createFromBytes(asset))
        if (urgent) request.setUrgent()
        return Wearable.getDataClient(context).putDataItem(request.asPutDataRequest()).awaitOrNull() != null
    }

    /** The watch with Encore to send songs to, a nearby one first; null when none is in reach. */
    suspend fun watchNode(context: Context): String? {
        if (!WearGms.available(context)) return null
        val nodes = Wearable.getCapabilityClient(context)
            .getCapability(Paths.WATCH_CAPABILITY, CapabilityClient.FILTER_REACHABLE)
            .awaitOrNull()?.nodes.orEmpty()
        return (nodes.firstOrNull { it.isNearby } ?: nodes.firstOrNull())?.id
    }

    /** Sends one song over a channel. True once the watch says it has the whole song. */
    suspend fun sendSong(context: Context, node: String, meta: KeptSong, open: () -> InputStream?): Boolean {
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
                val source = open() ?: return false
                source.use { it.copyTo(sink) }
            }
            return withTimeoutOrNull(CLOSE_WAIT_MS) { closed.await() } != null
        } finally {
            client.unregisterChannelCallback(callback)
            client.close(channel)
        }
    }
}
