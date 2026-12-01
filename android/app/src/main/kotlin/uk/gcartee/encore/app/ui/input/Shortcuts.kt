package uk.gcartee.encore.app.ui.input

import android.view.KeyEvent
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf

/** Board 29 "Input", board 43 and ADR android-0019: what a hardware keyboard can ask for. */
enum class Shortcut {
    PlayPause, Next, Previous, SeekBack, SeekForward, Search, SelectAll, Copy, Undo, Refresh, Back,
    Home, Mixes, Library, SearchPage, Settings,
}

/**
 * The shortcut a key press means, or null. Media keys are the media session's own, and
 * Escape is Back (MainActivity).
 */
fun shortcutFor(keyCode: Int, ctrl: Boolean, alt: Boolean, shift: Boolean, repeat: Int): Shortcut? {
    // A held key acts once.
    if (repeat > 0) return null
    if (alt) return if (!ctrl && !shift && keyCode == KeyEvent.KEYCODE_DPAD_LEFT) Shortcut.Back else null
    if (shift) {
        if (ctrl) return null
        return when (keyCode) {
            KeyEvent.KEYCODE_DPAD_LEFT -> Shortcut.SeekBack
            KeyEvent.KEYCODE_DPAD_RIGHT -> Shortcut.SeekForward
            else -> null
        }
    }
    return if (ctrl) {
        when (keyCode) {
            KeyEvent.KEYCODE_F -> Shortcut.Search
            KeyEvent.KEYCODE_DPAD_RIGHT -> Shortcut.Next
            KeyEvent.KEYCODE_DPAD_LEFT -> Shortcut.Previous
            KeyEvent.KEYCODE_A -> Shortcut.SelectAll
            KeyEvent.KEYCODE_C -> Shortcut.Copy
            KeyEvent.KEYCODE_Z -> Shortcut.Undo
            KeyEvent.KEYCODE_R -> Shortcut.Refresh
            KeyEvent.KEYCODE_1 -> Shortcut.Home
            KeyEvent.KEYCODE_2 -> Shortcut.Mixes
            KeyEvent.KEYCODE_3 -> Shortcut.Library
            KeyEvent.KEYCODE_4 -> Shortcut.SearchPage
            KeyEvent.KEYCODE_COMMA -> Shortcut.Settings
            else -> null
        }
    } else {
        when (keyCode) {
            KeyEvent.KEYCODE_SPACE -> Shortcut.PlayPause
            KeyEvent.KEYCODE_F5 -> Shortcut.Refresh
            else -> null
        }
    }
}

/** The window's [Shortcuts]; its activity provides them. */
val LocalShortcuts = staticCompositionLocalOf { Shortcuts() }

/**
 * Where one window's key presses go: the app's root sets [handler] while a profile is
 * open. The activity offers them here first, except while text is being typed. A desktop
 * can open a second window, so each has its own.
 */
class Shortcuts {
    var handler: ((Shortcut) -> Boolean)? = null

    /** Bumped by Ctrl+F; the Search page focuses its field once for each. */
    var searchRequests by mutableIntStateOf(0)
    var searchAnswered = 0

    fun handle(keyCode: Int, event: KeyEvent): Boolean {
        val s = shortcutFor(keyCode, event.isCtrlPressed, event.isAltPressed, event.isShiftPressed, event.repeatCount) ?: return false
        return handler?.invoke(s) == true
    }
}
