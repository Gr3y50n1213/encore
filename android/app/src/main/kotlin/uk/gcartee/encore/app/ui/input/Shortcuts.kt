package uk.gcartee.encore.app.ui.input

import android.view.KeyEvent
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue

/** Board 29 "Input" and board 43: what a hardware keyboard can ask for. */
enum class Shortcut { PlayPause, Next, Previous, Search, SelectAll, Undo }

/** The shortcut a key press means, or null. Media keys are the media session's own. */
fun shortcutFor(keyCode: Int, ctrl: Boolean, alt: Boolean, shift: Boolean, repeat: Int): Shortcut? {
    if (repeat > 0 || alt || shift) return null
    return if (ctrl) {
        when (keyCode) {
            KeyEvent.KEYCODE_F -> Shortcut.Search
            KeyEvent.KEYCODE_DPAD_RIGHT -> Shortcut.Next
            KeyEvent.KEYCODE_DPAD_LEFT -> Shortcut.Previous
            KeyEvent.KEYCODE_A -> Shortcut.SelectAll
            KeyEvent.KEYCODE_Z -> Shortcut.Undo
            else -> null
        }
    } else if (keyCode == KeyEvent.KEYCODE_SPACE) {
        Shortcut.PlayPause
    } else {
        null
    }
}

/**
 * Where key presses go: the app's root sets [handler] while a profile is open. A focused
 * text field or button takes its keys first (the activity sees only what is left over).
 */
object Shortcuts {
    var handler: ((Shortcut) -> Boolean)? = null

    /** Bumped by Ctrl+F; the Search page focuses its field once for each. */
    var searchRequests by mutableIntStateOf(0)
    var searchAnswered = 0

    fun handle(keyCode: Int, event: KeyEvent): Boolean {
        val s = shortcutFor(keyCode, event.isCtrlPressed, event.isAltPressed, event.isShiftPressed, event.repeatCount) ?: return false
        return handler?.invoke(s) == true
    }
}
