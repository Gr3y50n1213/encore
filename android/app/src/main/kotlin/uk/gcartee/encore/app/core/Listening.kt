package uk.gcartee.encore.app.core

import android.content.Context
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import uk.gcartee.encore.core.ListeningMode
import uk.gcartee.encore.tokens.EncoreTokens.SmartPicks

/** What a profile chose about being recorded, kept on this device only. */
interface ListeningMemory {
    fun learningOff(profile: String): Boolean
    fun setLearningOff(profile: String, off: Boolean)
    /** When Private listening last had music (or was turned on); null: it is off. */
    fun privateSinceMs(profile: String): Long?
    fun setPrivateSince(profile: String, ms: Long?)
}

/**
 * The one place that decides the core's listening mode (CORE-API `set_listening_mode`).
 * The core opens every profile in Normal, forgets Private listening when the process
 * restarts, ends it after two silent hours without saying so, and has no call to read the
 * mode back. So the app keeps the profile's own choices and applies them whenever a profile
 * opens and before every play:
 *
 * - Private listening wins over "Learn from my listening: off", which wins over Normal, so
 *   turning one switch never undoes the other.
 * - In Guest the core's mode is never touched (Guest records nothing, and any other mode
 *   would record the guest's plays into the profile).
 * - Private listening ends after two hours of silence; playing keeps it going.
 *
 * Main thread only. Once the core has a mode getter and a change event, read them here.
 */
class Listening(
    private val memory: ListeningMemory,
    private val profile: () -> String?,
    private val guest: () -> Boolean,
    private val apply: (ListeningMode) -> Boolean,
    private val now: () -> Long = System::currentTimeMillis,
    private val privateEndsAfterMs: Long = SmartPicks.privateListeningEndsAfterHoursSilent * HOUR_MS,
) {
    private val _privateOn = MutableStateFlow(false)
    /** Private listening is on for the open profile (the badge, the watch). */
    val privateOn: StateFlow<Boolean> = _privateOn.asStateFlow()

    private val _guestOn = MutableStateFlow(false)
    val guestOn: StateFlow<Boolean> = _guestOn.asStateFlow()

    /** After a profile opens, switches, or Guest starts or ends: read the choices and apply them. */
    fun refresh() {
        val p = profile()
        if (p == null) {
            closed()
            return
        }
        val isGuest = guest()
        _guestOn.value = isGuest
        if (isGuest) {
            _privateOn.value = false
            return
        }
        if (expired(p)) memory.setPrivateSince(p, null)
        _privateOn.value = memory.privateSinceMs(p) != null
        apply(wanted(p))
    }

    /** Just before `playback_started`, so the play is recorded exactly as chosen. */
    fun beforePlay() {
        refresh()
        touch(0)
    }

    /** About once a second while music plays: it isn't silence. */
    fun playing() = touch(TOUCH_EVERY_MS)

    /** Now and then, and when the app comes forward: has Private listening or Guest ended? */
    fun check() {
        val p = profile() ?: return
        val isGuest = guest()
        if (isGuest != _guestOn.value || (!isGuest && expired(p))) refresh()
    }

    /** False when it can't be changed: no profile, Guest, or the core refused. */
    fun setPrivate(on: Boolean): Boolean {
        val p = profile() ?: return false
        if (guest()) {
            _guestOn.value = true
            return false
        }
        val mode = if (on) ListeningMode.PRIVATE else withoutPrivate(p)
        if (!apply(mode)) return false
        memory.setPrivateSince(p, if (on) now() else null)
        _privateOn.value = on
        return true
    }

    fun learningOff(): Boolean = profile()?.let(memory::learningOff) ?: false

    fun setLearningOff(off: Boolean) {
        val p = profile() ?: return
        memory.setLearningOff(p, off)
        if (!guest()) apply(wanted(p))
    }

    fun closed() {
        _privateOn.value = false
        _guestOn.value = false
    }

    private fun touch(atMostEveryMs: Long) {
        if (!_privateOn.value || _guestOn.value) return
        val p = profile() ?: return
        val last = memory.privateSinceMs(p) ?: return
        val t = now()
        if (t - last >= atMostEveryMs) memory.setPrivateSince(p, t)
    }

    private fun expired(p: String): Boolean {
        val last = memory.privateSinceMs(p) ?: return false
        return now() - last > privateEndsAfterMs
    }

    private fun wanted(p: String): ListeningMode =
        if (memory.privateSinceMs(p) != null) ListeningMode.PRIVATE else withoutPrivate(p)

    private fun withoutPrivate(p: String): ListeningMode =
        if (memory.learningOff(p)) ListeningMode.LEARNING_OFF else ListeningMode.NORMAL

    private companion object {
        const val HOUR_MS = 3_600_000L
        const val TOUCH_EVERY_MS = 60_000L
    }
}

/** [ListeningMemory] in the per-profile "privacy-<id>" preferences. */
class ListeningPrefs(private val context: Context) : ListeningMemory {
    private fun prefs(profile: String) = context.getSharedPreferences("privacy-$profile", Context.MODE_PRIVATE)

    override fun learningOff(profile: String) = prefs(profile).getBoolean("learning-off", false)

    override fun setLearningOff(profile: String, off: Boolean) = prefs(profile).edit().putBoolean("learning-off", off).apply()

    override fun privateSinceMs(profile: String) = prefs(profile).getLong("private-since", 0L).takeIf { it > 0 }

    override fun setPrivateSince(profile: String, ms: Long?) =
        prefs(profile).edit().apply { if (ms == null) remove("private-since") else putLong("private-since", ms) }.apply()
}
