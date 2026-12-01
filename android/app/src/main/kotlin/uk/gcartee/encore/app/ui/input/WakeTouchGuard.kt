package uk.gcartee.encore.app.ui.input

/**
 * Board 03, "Pocket and bag": in the app, a touch that lands during the first 150 ms after
 * the screen wakes is ignored, the whole gesture with it, so a touch that woke the screen
 * (or came with it) never acts. Times are `SystemClock.uptimeMillis`, as touch events use.
 */
class WakeTouchGuard(private val windowMs: Long = WINDOW_MS) {
    private var wokeAt: Long? = null
    private var shared: Waking? = null

    /** A guard for another window that wakes when [waking] says the screen did. */
    constructor(waking: Waking) : this() {
        shared = waking
    }
    private var swallowing = false

    /** The screen came on. */
    fun woke(atMs: Long) {
        wokeAt = atMs
        shared?.at = atMs
    }

    /**
     * Whether this touch event is dropped. [starts]: the first finger going down; [ends]:
     * the last finger lifting, or the gesture cancelled; [downTimeMs]: when the gesture's
     * first finger landed.
     */
    fun swallow(starts: Boolean, ends: Boolean, downTimeMs: Long): Boolean {
        if (starts) {
            val woke = shared?.at ?: wokeAt
            // A little before, too: the report that the screen is on can trail the touch.
            swallowing = woke != null && downTimeMs - woke >= -EARLY_MS && downTimeMs - woke < windowMs
        }
        val out = swallowing
        if (ends) swallowing = false
        return out
    }

    /** When the screen last came on, as every window of the app sees it. */
    class Waking {
        @Volatile var at: Long? = null
    }

    companion object {
        /** The app's own: MainActivity writes it, sheets and dialogs read it. */
        val shared = Waking()
        const val WINDOW_MS = 150L
        const val EARLY_MS = 50L
    }
}
