package uk.gcartee.encore.app.playback.audio

import android.content.Context
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** The equalizer as chosen on this device: on or off, a preset (or Custom) and the preamp. */
data class EqChoice(
    val on: Boolean = false,
    val preset: EqPreset = EqPreset.FLAT,
    /** Custom's own bands, kept while a preset is chosen. */
    val custom: List<Float> = List(EqBands.COUNT) { 0f },
    val preampDb: Float = 0f,
) {
    val gainsDb: List<Float> get() = preset.gainsDb ?: custom

    val settings: EqSettings get() = EqSettings(on, gainsDb, preampDb)
}

/** Crossfade as chosen on this device: off by default, 1 to 12 seconds. */
data class CrossfadeChoice(val on: Boolean = false, val seconds: Int = DEFAULT_SECONDS) {
    companion object {
        const val MIN_SECONDS = 1
        const val MAX_SECONDS = 12
        const val DEFAULT_SECONDS = 6
    }
}

/**
 * The equalizer and crossfade settings (ADR android-0011). They belong to the device, not to a
 * profile: they describe its speakers and headphones, the way a phone's own sound settings do.
 * Kept in the device's preferences like the app's other device settings; the audio thread reads
 * [eqNow] (a volatile copy) and never touches the preferences.
 */
object AudioEffects {
    private const val PREFS = "audio-effects"
    private const val EQ_ON = "eq-on"
    private const val EQ_PRESET = "eq-preset"
    private const val EQ_CUSTOM = "eq-custom"
    private const val EQ_PREAMP = "eq-preamp"
    private const val CF_ON = "crossfade-on"
    private const val CF_SECONDS = "crossfade-seconds"

    private val _eq = MutableStateFlow(EqChoice())
    val eq: StateFlow<EqChoice> = _eq.asStateFlow()

    private val _crossfade = MutableStateFlow(CrossfadeChoice())
    val crossfade: StateFlow<CrossfadeChoice> = _crossfade.asStateFlow()

    private val _crossfadeNote = MutableStateFlow<String?>(null)

    /**
     * What happened to the last song's crossfade, in a sentence for Settings (null: nothing yet
     * since the app started). Nobody can hear a crossfade from a settings page, so the app says.
     */
    val crossfadeNote: StateFlow<String?> = _crossfadeNote.asStateFlow()

    fun noteCrossfade(text: String?) {
        _crossfadeNote.value = text
    }

    /** What the audio thread applies, updated with every change. */
    @Volatile
    var eqNow: EqSettings = EqSettings()
        private set

    @Volatile
    private var loaded = false

    /** Once per process, before the first player is built (the service and the screens call it). */
    fun load(context: Context) {
        if (loaded) return
        synchronized(this) {
            if (loaded) return
            val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val custom = parseGains(p.getString(EQ_CUSTOM, null))
            val eq = EqChoice(
                on = p.getBoolean(EQ_ON, false),
                preset = EqPreset.byId(p.getString(EQ_PRESET, null)),
                custom = custom,
                preampDb = p.getFloat(EQ_PREAMP, 0f).clampDb(),
            )
            _eq.value = eq
            eqNow = eq.settings
            _crossfade.value = CrossfadeChoice(
                on = p.getBoolean(CF_ON, false),
                seconds = p.getInt(CF_SECONDS, CrossfadeChoice.DEFAULT_SECONDS).coerceIn(CrossfadeChoice.MIN_SECONDS, CrossfadeChoice.MAX_SECONDS),
            )
            loaded = true
        }
    }

    /** A change from the equalizer page: heard at once (the next buffer), saved for next time. */
    fun setEq(context: Context, choice: EqChoice) {
        val clean = choice.copy(custom = choice.custom.map { it.clampDb() }, preampDb = choice.preampDb.clampDb())
        _eq.value = clean
        eqNow = clean.settings
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putBoolean(EQ_ON, clean.on)
            .putString(EQ_PRESET, clean.preset.id)
            .putString(EQ_CUSTOM, clean.custom.joinToString(","))
            .putFloat(EQ_PREAMP, clean.preampDb)
            .apply()
    }

    fun setCrossfade(context: Context, choice: CrossfadeChoice) {
        val clean = choice.copy(seconds = choice.seconds.coerceIn(CrossfadeChoice.MIN_SECONDS, CrossfadeChoice.MAX_SECONDS))
        _crossfade.value = clean
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putBoolean(CF_ON, clean.on)
            .putInt(CF_SECONDS, clean.seconds)
            .apply()
    }

    internal fun parseGains(text: String?): List<Float> {
        val values = text?.split(',')?.mapNotNull { it.trim().toFloatOrNull() }.orEmpty()
        return if (values.size == EqBands.COUNT) values.map { it.clampDb() } else List(EqBands.COUNT) { 0f }
    }

    private fun Float.clampDb(): Float = if (isNaN()) 0f else coerceIn(EqBands.MIN_DB, EqBands.MAX_DB)
}
