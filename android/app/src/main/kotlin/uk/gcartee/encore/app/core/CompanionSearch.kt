package uk.gcartee.encore.app.core

import android.net.wifi.WifiManager
import uk.gcartee.encore.core.FoundCompanion

/** How long the home network is searched (CORE-API `discover_companions` suggests 3 s). */
const val COMPANION_SEARCH_MS = 3_000

/**
 * The companion servers answering on the home network (ADR core-0032). Android filters
 * multicast out unless an app holds a Wi-Fi multicast lock, so one is held meanwhile.
 * Nothing connects by itself: the caller shows each address and the listener chooses.
 */
suspend fun findCompanions(host: CoreHost): List<FoundCompanion> {
    val wifi = host.context.applicationContext.getSystemService(WifiManager::class.java)
    val lock = wifi?.createMulticastLock("Encore companion search")?.apply { setReferenceCounted(false) }
    return try {
        lock?.acquire()
        host.core.discoverCompanions(COMPANION_SEARCH_MS.toUInt())
    } finally {
        if (lock?.isHeld == true) lock.release()
    }
}
