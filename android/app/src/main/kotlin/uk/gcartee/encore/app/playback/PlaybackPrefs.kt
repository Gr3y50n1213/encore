package uk.gcartee.encore.app.playback

import android.content.Context
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** How this device plays, beyond the equalizer and crossfade (board 17, item 2). */
data class PlaybackChoice(
    /** Loudness normalisation from the library's gain values: off by default (bit-exact). */
    val normalise: Boolean = false,
    /** "Pause when headphones unplug". */
    val pauseOnUnplug: Boolean = true,
    /** "Resume after interruptions": carry on when a call or another app's short sound ends. */
    val resumeAfterInterruption: Boolean = true,
)

/**
 * These settings belong to the device, like the equalizer's (ADR android-0012): they describe
 * its headphones and what it does around calls.
 */
object PlaybackPrefs {
    private const val PREFS = "playback"
    private const val NORMALISE = "normalise"
    private const val UNPLUG = "pause-on-unplug"
    private const val RESUME = "resume-after-interruption"

    private val _choice = MutableStateFlow(PlaybackChoice())
    val choice: StateFlow<PlaybackChoice> = _choice.asStateFlow()

    @Volatile
    private var loaded = false

    /** Once per process, before the first player is built (the service and the screens call it). */
    fun load(context: Context) {
        if (loaded) return
        synchronized(this) {
            if (loaded) return
            val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            _choice.value = PlaybackChoice(
                normalise = p.getBoolean(NORMALISE, false),
                pauseOnUnplug = p.getBoolean(UNPLUG, true),
                resumeAfterInterruption = p.getBoolean(RESUME, true),
            )
            loaded = true
        }
    }

    fun set(context: Context, choice: PlaybackChoice) {
        _choice.value = choice
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putBoolean(NORMALISE, choice.normalise)
            .putBoolean(UNPLUG, choice.pauseOnUnplug)
            .putBoolean(RESUME, choice.resumeAfterInterruption)
            .apply()
    }
}
