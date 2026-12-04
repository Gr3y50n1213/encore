package uk.gcartee.encore.app.playback.tv

import android.content.Context
import androidx.media3.common.Player

/** A Cast device found on the Wi-Fi (never one in this build). */
data class CastTv(val routeId: String, val name: String, val model: String?, val video: Boolean)

/**
 * The F-Droid build carries no Google library, so it has no Google Cast: nothing is found,
 * and "Play on" lists only the profile's own devices, DLNA players and Roku. Keep this in
 * step with the twin in src/google.
 */
@Suppress("UNUSED_PARAMETER")
internal object CastTvs {
    fun discover(context: Context, onChange: (List<CastTv>) -> Unit) = Unit

    fun stopDiscovery() = Unit

    fun connect(
        context: Context,
        routeId: String,
        onConnected: (Player) -> Unit,
        onFailed: () -> Unit,
        onEnded: () -> Unit,
    ) = onFailed()

    fun disconnect(context: Context) = Unit
}
