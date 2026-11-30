package uk.gcartee.encore.app.core

/**
 * Board 19, "What this app connects to": the core counts its own requests, and the app
 * tells it about each one it makes itself (streams, covers, TVs), so the list is whole
 * (CORE-API `record_connection`; it keeps only the scheme, host and port). CoreHost sets
 * [recorder]; without it (a unit test) nothing is recorded.
 */
object Contacted {
    @Volatile var recorder: ((String) -> Unit)? = null

    /** Call off the main thread when possible: the core writes it down. */
    fun note(url: String) {
        if (!isNetworkAddress(url)) return
        runCatching { recorder?.invoke(url) }
    }
}

/** Whether [url] is a request over the network, not a file or one of the app's own addresses. */
fun isNetworkAddress(url: String): Boolean =
    NETWORK_SCHEMES.any { url.startsWith("$it://", ignoreCase = true) }

private val NETWORK_SCHEMES = listOf("http", "https", "ws", "wss")
