package uk.gcartee.encore.app.core

import android.content.Context

/**
 * Board 19, item 3, "What this app connects to": every kind of place the app contacts, so
 * the page's promise can be checked. The core keeps no log of requests (so no counts); the
 * TVs the music was sent to are remembered here, for seven days, on this device only.
 */
data class Connection(val title: String, val detail: String)

data class UsedTv(val name: String, val kind: String, val lastUsedMs: Long)

/** The list as the page shows it. [servers] are (kind, name, address); "local" ones never connect. */
fun connectionsList(
    servers: List<Triple<String, String, String>>,
    companionUrl: String?,
    tvs: List<UsedTv>,
    nowMs: Long,
    onlineLyrics: Boolean = false,
): List<Connection> {
    val remote = servers.filter { it.first != "local" }
    return buildList {
        remote.forEach { (_, name, url) -> add(Connection(url, "Your media server, $name")) }
        companionUrl?.takeIf { it.isNotBlank() }?.let { add(Connection(it, "Your companion server")) }
        if (onlineLyrics) add(Connection("LRCLIB", "Lyrics your companion server looks up there when you turned on Find lyrics online"))
        if (remote.any { it.first == "plex" }) add(Connection("plex.tv", "Plex signs you in and finds your server through it"))
        recentTvs(tvs, nowMs).forEach { add(Connection(it.name, "${it.kind} on your network, in the last 7 days")) }
        add(Connection("TVs and speakers on your network", "Looked for only while Play on is open. Google Cast uses Google Play services"))
    }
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
