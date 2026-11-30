package uk.gcartee.encore.app.wear

import android.content.Context
import android.util.Log
import com.google.android.gms.wearable.PutDataMapRequest
import com.google.android.gms.wearable.Wearable
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.userMessage
import uk.gcartee.encore.app.playback.RemoteControl
import uk.gcartee.encore.app.playback.tv.TvDevice
import uk.gcartee.encore.app.playback.tv.TvOutput
import uk.gcartee.encore.app.playback.tv.isTvPlatform
import uk.gcartee.encore.core.DeviceState
import uk.gcartee.encore.core.OutputDevice
import uk.gcartee.encore.core.OutputState
import uk.gcartee.encore.wearlink.Notice
import uk.gcartee.encore.wearlink.NoticeCodec
import uk.gcartee.encore.wearlink.OutputChoice
import uk.gcartee.encore.wearlink.Outputs
import uk.gcartee.encore.wearlink.OutputsCodec
import uk.gcartee.encore.wearlink.Paths
import uk.gcartee.encore.wearlink.WearGms
import uk.gcartee.encore.wearlink.awaitOrNull

/**
 * ADR android-0017: the watch's "Play on". The watch asks; the phone answers with the same
 * places its own Play on sheet lists (this phone, the profile's other devices, TVs on the
 * Wi-Fi) and moves the music the way a tap on that sheet does. No activity is opened.
 */
internal object WearOutputs {
    private const val TAG = "WearOutputs"
    private const val ROUNDS = 8
    private const val ROUND_MS = 2_000L
    private const val TV_WAIT_MS = 10_000L

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var listing: Job? = null

    /** Looks for about 15 s, publishing the list as TVs answer. */
    fun list(context: Context) {
        scope.launch {
            listing?.cancel()
            listing = scope.launch {
                val host = openProfile(context) ?: return@launch
                RemoteControl.bind(host)
                TvOutput.startDiscovery(context)
                try {
                    repeat(ROUNDS) { round ->
                        publish(context, build(host, searching = round < ROUNDS - 1))
                        delay(ROUND_MS)
                    }
                } finally {
                    TvOutput.stopDiscovery()
                }
            }
        }
    }

    fun playOn(context: Context, target: String) {
        scope.launch {
            val host = openProfile(context) ?: return@launch
            RemoteControl.bind(host)
            when {
                target == OutputChoice.HERE -> {
                    if (TvOutput.active.value != null) TvOutput.playHere()
                    else if (RemoteControl.active) RemoteControl.playHere { say(context, it.userMessage()) }
                }
                target.startsWith(OutputChoice.DEVICE) -> handOff(context, host, target.removePrefix(OutputChoice.DEVICE))
                target.startsWith(OutputChoice.TV) -> toTv(context, target.removePrefix(OutputChoice.TV))
            }
            publish(context, build(host, searching = false))
        }
    }

    private suspend fun openProfile(context: Context): CoreHost? {
        val host = CoreHost.get(context)
        val open = withContext(Dispatchers.IO) { runCatching { host.ensureProfile() }.getOrDefault(false) }
        if (!open) say(context, "Open Encore on your phone")
        return host.takeIf { open }
    }

    /** Board 12, item 5, as the sheet does it. */
    private suspend fun handOff(context: Context, host: CoreHost, deviceId: String) {
        TvOutput.playHere(play = false)
        runCatching { host.core.handOffTo(deviceId) }
            .onSuccess { RemoteControl.start(deviceId) }
            .onFailure { say(context, it.userMessage()) }
    }

    private suspend fun toTv(context: Context, id: String) {
        TvOutput.startDiscovery(context)
        try {
            val device: TvDevice? = withTimeoutOrNull(TV_WAIT_MS) {
                var found = TvOutput.devices.value.firstOrNull { it.id == id }
                while (found == null) {
                    delay(500)
                    found = TvOutput.devices.value.firstOrNull { it.id == id }
                }
                found
            }
            if (device == null) {
                say(context, "That TV can't be found")
                return
            }
            TvOutput.playOn(device) { say(context, it) }
            // Discovery stays on while it connects.
            withTimeoutOrNull(TV_WAIT_MS) { while (TvOutput.connecting.value != null) delay(250) }
        } finally {
            TvOutput.stopDiscovery()
        }
    }

    private suspend fun build(host: CoreHost, searching: Boolean): Outputs {
        val answer = withContext(Dispatchers.IO) { runCatching { host.core.outputDevices() }.getOrNull() }
        val devices = answer?.takeIf { it.state == OutputState.READY }?.devices.orEmpty()
        return Outputs(
            choices(devices, TvOutput.devices.value, TvOutput.active.value?.id, RemoteControl.device.value?.deviceId),
            searching,
            System.currentTimeMillis(),
        )
    }

    /** This phone, then the profile's other devices, then TVs; one of them is lit. */
    fun choices(devices: List<OutputDevice>, tvs: List<TvDevice>, activeTv: String?, controlled: String?): List<OutputChoice> {
        val here = OutputChoice(OutputChoice.HERE, "This phone", active = activeTv == null && controlled == null)
        // TVs with the Encore TV app are devices of the profile too.
        val others = devices.filter { !it.thisDevice }
            .sortedBy { isTvPlatform(it.platform) }
            .map {
                OutputChoice(OutputChoice.DEVICE + it.deviceId, it.name, active = it.deviceId == controlled, offline = it.state == DeviceState.OFFLINE)
            }
        val found = tvs.map { OutputChoice(OutputChoice.TV + it.id, it.name, active = it.id == activeTv) }
        return listOf(here) + others + found
    }

    private suspend fun publish(context: Context, outputs: Outputs) = put(context, Paths.OUTPUTS, OutputsCodec.encode(outputs))

    /** One sentence for the watch. */
    fun say(context: Context, words: String) {
        scope.launch { put(context, Paths.NOTICE, NoticeCodec.encode(Notice(words, System.currentTimeMillis()))) }
    }

    private suspend fun put(context: Context, path: String, values: Map<String, Any>) {
        if (!WearGms.available(context)) return
        runCatching {
            val request = PutDataMapRequest.create(path)
            WearGms.put(request.dataMap, values)
            request.setUrgent()
            Wearable.getDataClient(context).putDataItem(request.asPutDataRequest()).awaitOrNull()
        }.onFailure { Log.w(TAG, "Couldn't tell the watch: ${it.javaClass.simpleName}") }
    }
}
