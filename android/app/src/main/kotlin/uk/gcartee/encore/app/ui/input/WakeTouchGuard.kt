package uk.gcartee.encore.app.ui.input

/**
 * Board 03, "Pocket and bag": in the app, a touch that lands during the first 150 ms after
 * the screen wakes is ignored, the whole gesture with it, so a touch that woke the screen
 * (or came with it) never acts. Times are `SystemClock.uptimeMillis`, as touch events use.
 */
class WakeTouchGuard(private val windowMs: Long = WINDOW_MS) {
    private var wokeAt: Long? = null
    private var swallowing = false

    /** The screen came on. */
    fun woke(atMs: Long) {
        wokeAt = atMs
    }

    /**
     * Whether this touch event is dropped. [starts]: the first finger going down; [ends]:
     * the last finger lifting, or the gesture cancelled; [downTimeMs]: when the gesture's
     * first finger landed.
     */
    fun swallow(starts: Boolean, ends: Boolean, downTimeMs: Long): Boolean {
        if (starts) {
            val woke = wokeAt
            // A little before, too: the report that the screen is on can trail the touch.
            swallowing = woke != null && downTimeMs - woke >= -EARLY_MS && downTimeMs - woke < windowMs
        }
        val out = swallowing
        if (ends) swallowing = false
        return out
    }

    companion object {
        const val WINDOW_MS = 150L
        const val EARLY_MS = 50L
    }
}
