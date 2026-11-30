package uk.gcartee.encore.app.playback

/**
 * Which copy of a song a queue entry plays after the first one failed (`stream_fallbacks`):
 * each of the others is tried once. [address] tells copies apart.
 */
class CopyChoices<T : Any>(private val address: (T) -> String) {
    private val chosen = HashMap<Long, T>()
    private val tried = HashMap<Long, MutableSet<String>>()

    /** The copy [uid] moved to; null while it plays the first choice. */
    fun of(uid: Long): T? = chosen[uid]

    /** The first of [others] (best first) that [uid] hasn't been moved to. */
    fun next(uid: Long, others: List<T>): T? = others.firstOrNull { address(it) !in tried[uid].orEmpty() }

    fun move(uid: Long, copy: T) {
        if (chosen.size >= REMEMBERED) {
            chosen.clear()
            tried.clear()
        }
        chosen[uid] = copy
        tried.getOrPut(uid) { mutableSetOf() }.add(address(copy))
    }

    private companion object {
        const val REMEMBERED = 128
    }
}
