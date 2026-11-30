package uk.gcartee.encore.app.ui.player

import android.content.Context
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** How big the lyric lines are drawn, against the app's own lyric size. */
enum class LyricSize(val id: String, val label: String, val scale: Float) {
    SMALL("small", "Small", 0.85f),
    STANDARD("standard", "Standard", 1f),
    LARGE("large", "Large", 1.2f);

    companion object {
        fun byId(id: String?): LyricSize = entries.firstOrNull { it.id == id } ?: STANDARD
    }
}

/** Board 17, "Lyrics": what the lyrics view shows. */
data class LyricsChoice(
    /** Now Playing opens on the lyrics. */
    val showByDefault: Boolean = false,
    val wordByWord: Boolean = true,
    /** A translation under each line, where the lyrics have one. */
    val translation: Boolean = true,
    /** Romanization (the core's "pronunciation") under each line, where the lyrics have it. */
    val romanization: Boolean = true,
    val size: LyricSize = LyricSize.STANDARD,
)

/** The lyrics view's settings, kept on the device like the app's other display settings. */
object LyricsPrefs {
    private const val PREFS = "lyrics-view"
    private const val SHOW = "show-by-default"
    private const val WORDS = "word-by-word"
    private const val TRANSLATION = "translation"
    private const val ROMANIZATION = "romanization"
    private const val SIZE = "size"

    private val _choice = MutableStateFlow(LyricsChoice())
    val choice: StateFlow<LyricsChoice> = _choice.asStateFlow()

    @Volatile
    private var loaded = false

    fun load(context: Context) {
        if (loaded) return
        synchronized(this) {
            if (loaded) return
            val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            _choice.value = LyricsChoice(
                showByDefault = p.getBoolean(SHOW, false),
                wordByWord = p.getBoolean(WORDS, true),
                translation = p.getBoolean(TRANSLATION, true),
                romanization = p.getBoolean(ROMANIZATION, true),
                size = LyricSize.byId(p.getString(SIZE, null)),
            )
            loaded = true
        }
    }

    fun set(context: Context, choice: LyricsChoice) {
        _choice.value = choice
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putBoolean(SHOW, choice.showByDefault)
            .putBoolean(WORDS, choice.wordByWord)
            .putBoolean(TRANSLATION, choice.translation)
            .putBoolean(ROMANIZATION, choice.romanization)
            .putString(SIZE, choice.size.id)
            .apply()
    }
}
