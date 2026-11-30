package uk.gcartee.encore.app.core

import android.content.Context
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import uk.gcartee.encore.core.EncoreCore
import uk.gcartee.encore.core.ListeningState

/** The core's listening calls (CORE-API API 15); null: no profile, Guest, or refused. */
interface ListeningCore {
    fun state(): ListeningState?
    fun setLearning(on: Boolean): ListeningState?
    fun setPrivate(on: Boolean): ListeningState?
}

/** "Learn from my listening: off" as an earlier version of the app kept it. */
interface EarlierLearningChoice {
    fun isOff(profile: String): Boolean
    fun forget(profile: String)
}

/**
 * What is recorded: Learn from my listening, Private listening and Guest. The core keeps
 * all three, applies them on every opening and switch, ends Private listening after two
 * silent hours and says so (`ListeningChanged`, handed to [changed]); this shows what it
 * says and carries an earlier version's "learning off" over to it, once.
 */
class Listening(
    private val core: ListeningCore,
    private val earlier: EarlierLearningChoice,
    private val profile: () -> String?,
    /** Whether the profile records anything now: kept for plays that arrive later. */
    private val noted: (profile: String, recording: Boolean) -> Unit = { _, _ -> },
) {
    private val _privateOn = MutableStateFlow(false)
    /** Private listening is on for the open profile (the badge, the watch). */
    val privateOn: StateFlow<Boolean> = _privateOn.asStateFlow()

    private val _guestOn = MutableStateFlow(false)
    val guestOn: StateFlow<Boolean> = _guestOn.asStateFlow()

    private val _learning = MutableStateFlow(true)
    val learning: StateFlow<Boolean> = _learning.asStateFlow()

    /** After a profile opens, switches, or Guest starts or ends. */
    fun refresh() {
        carryOver()
        val state = core.state()
        if (state == null) closed() else changed(state)
    }

    /** Hands an earlier "learning off" to the core. In Guest it waits for the next time. */
    fun carryOver() {
        val p = profile() ?: return
        if (!earlier.isOff(p)) return
        val state = core.setLearning(false) ?: return
        earlier.forget(p)
        changed(state)
    }

    fun changed(state: ListeningState) {
        profile()?.let { noted(it, !state.privateListening && !state.guest && state.learning) }
        _privateOn.value = state.privateListening
        _guestOn.value = state.guest
        _learning.value = state.learning
    }

    /** False when it can't be changed (Guest, or no profile). */
    fun setPrivate(on: Boolean): Boolean {
        val state = core.setPrivate(on)
        if (state == null) {
            refresh()
            return false
        }
        changed(state)
        return true
    }

    fun learningOff(): Boolean = core.state()?.learning == false

    fun setLearningOff(off: Boolean): Boolean {
        val state = core.setLearning(!off) ?: return false
        // A choice made now beats one still waiting to be carried over.
        profile()?.let(earlier::forget)
        changed(state)
        return true
    }

    fun closed() {
        _privateOn.value = false
        _guestOn.value = false
        _learning.value = true
    }
}

/** [ListeningCore] on the real core. */
class CoreListening(private val core: EncoreCore) : ListeningCore {
    override fun state() = runCatching {
        // Asking ends an idle Guest session, which the state then shows.
        core.guestSession()
        core.listeningState()
    }.getOrNull()

    override fun setLearning(on: Boolean) = runCatching { core.setLearning(on) }.getOrNull()

    override fun setPrivate(on: Boolean) = runCatching { core.setPrivateListening(on) }.getOrNull()
}

/** The old "privacy-<id>" preference. */
class LearningPrefs(private val context: Context) : EarlierLearningChoice {
    private fun prefs(profile: String) = context.getSharedPreferences("privacy-$profile", Context.MODE_PRIVATE)

    override fun isOff(profile: String) = prefs(profile).getBoolean("learning-off", false)

    override fun forget(profile: String) = prefs(profile).edit().remove("learning-off").apply()
}
