package uk.gcartee.encore.app.core

import android.content.Context

/**
 * Board 19, item 3, "What this app connects to": every address contacted in the last 7
 * days with its count (CORE-API `connections`), each named when the app knows what it is,
 * then the places it may contact that haven't been. The names of the TVs the music was
 * sent to are remembered here, for seven days, on this device only.
 */
data class Connection(val title: String, val detail: String)

data class UsedTv(val name: String, val kind: String, val lastUsedMs: Long)

/** One address from the core's log: scheme, host and port, and how often. */
data class Contact(val address: String, val count: Long)

/**
 * The list as the page shows it. [servers] are (kind, name, address); "local" ones never
 * connect. [contacts] come most contacted first, as the core gives them.
 */
fun connectionsList(
    servers: List<Triple<String, String, String>>,
    companionUrl: String?,
    tvs: List<UsedTv>,
    nowMs: Long,
    onlineLyrics: Boolean = false,
    contacts: List<Contact> = emptyList(),
): List<Connection> {
    val remote = servers.filter { it.first != "local" }
    val companion = companionUrl?.takeIf { it.isNotBlank() }
    val known = buildMap {
        remote.forEach { (_, name, url) -> put(originOf(url), "Your media server, $name") }
        companion?.let { put(originOf(it), "Your companion server") }
    }
    val contacted = contacts.map { originOf(it.address) }.toSet()
    return buildList {
        contacts.forEach { c ->
            val origin = originOf(c.address)
            val what = known[origin] ?: if (origin.endsWith("plex.tv")) "Plex" else null
            add(Connection(c.address, listOfNotNull(what, timesLine(c.count)).joinToString(" · ")))
        }
        remote.filter { originOf(it.third) !in contacted }.forEach { (_, name, url) ->
            add(Connection(url, "Your media server, $name · $NOT_CONTACTED"))
        }
        companion?.takeIf { originOf(it) !in contacted }?.let { add(Connection(it, "Your companion server · $NOT_CONTACTED")) }
        if (onlineLyrics) add(Connection("LRCLIB", "Lyrics your companion server looks up there when you turned on Find lyrics online"))
        if (remote.any { it.first == "plex" }) add(Connection("plex.tv", "Plex signs you in and finds your server through it"))
        recentTvs(tvs, nowMs).forEach { add(Connection(it.name, "${it.kind} on your network, in the last 7 days")) }
        add(Connection("TVs and speakers on your network", "Looked for only while Play on is open. Google Cast uses Google Play services"))
    }
}

fun timesLine(count: Long): String = if (count == 1L) "1 request in the last 7 days" else "$count requests in the last 7 days"

/** An address as the core logs it: scheme, host and port, a default port left out, in lower case. */
fun originOf(url: String): String {
    val uri = runCatching { java.net.URI(url.trim()) }.getOrNull()
    val scheme = uri?.scheme?.lowercase()
    val host = uri?.host?.lowercase()
    if (scheme == null || host == null) return url.trim().trimEnd('/').lowercase()
    val port = uri.port.takeUnless { it == -1 || (it == 80 && scheme == "http") || (it == 443 && scheme == "https") }
    return "$scheme://$host" + (port?.let { ":$it" } ?: "")
}

fun recentTvs(tvs: List<UsedTv>, nowMs: Long): List<UsedTv> =
    tvs.filter { nowMs - it.lastUsedMs <= TV_KEPT_MS }.sortedByDescending { it.lastUsedMs }

/** The TVs used lately, in the app's preferences (names stay on this device). */
object TvLog {
    private const val FILE = "connections"
    private const val KEY = "tvs"
    private const val SEPARATOR = '\u001F'

    fun used(context: Context, name: String, kind: String, nowMs: Long = System.currentTimeMillis()) {
        val kept = recentTvs(read(context), nowMs).filterNot { it.name == name && it.kind == kind }
        val all = kept + UsedTv(name, kind, nowMs)
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE).edit()
            .putStringSet(KEY, all.map(::encode).toSet()).apply()
    }

    fun read(context: Context): List<UsedTv> =
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE).getStringSet(KEY, emptySet()).orEmpty().mapNotNull(::decode)

    fun encode(tv: UsedTv): String = "${tv.lastUsedMs}$SEPARATOR${tv.kind}$SEPARATOR${tv.name}"

    fun decode(line: String): UsedTv? {
        val parts = line.split(SEPARATOR, limit = 3)
        if (parts.size != 3) return null
        return UsedTv(parts[2], parts[1], parts[0].toLongOrNull() ?: return null)
    }
}

private const val TV_KEPT_MS = 7L * 24 * 3_600_000

private const val NOT_CONTACTED = "not contacted in the last 7 days"
