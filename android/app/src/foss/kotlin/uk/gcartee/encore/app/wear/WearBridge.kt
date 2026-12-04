package uk.gcartee.encore.app.wear

import android.content.Context
import java.io.InputStream
import kotlinx.coroutines.CoroutineScope
import uk.gcartee.encore.wearlink.KeptSong

/**
 * The F-Droid build carries no Google library, so it has no Wear OS link: nothing is ever
 * available, no watch is ever found and nothing is sent. The Pebble link, which needs no
 * Google code, works as before. Keep this in step with the twin in src/google.
 */
@Suppress("UNUSED_PARAMETER")
internal object WearBridge {
    fun available(context: Context): Boolean = false

    fun watchForWatches(context: Context, scope: CoroutineScope, onChange: (Boolean) -> Unit) = Unit

    suspend fun put(
        context: Context,
        path: String,
        values: Map<String, Any>,
        urgent: Boolean,
        assetKey: String? = null,
        asset: ByteArray? = null,
    ): Boolean = false

    suspend fun watchNode(context: Context): String? = null

    suspend fun sendSong(context: Context, node: String, meta: KeptSong, open: () -> InputStream?): Boolean = false
}
