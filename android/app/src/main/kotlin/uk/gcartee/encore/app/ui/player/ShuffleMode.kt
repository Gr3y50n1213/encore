package uk.gcartee.encore.app.ui.player

/** What the one shuffle button shows; a tap goes to the next. */
enum class ShuffleMode(val said: String) {
    OFF("Shuffle off"),
    ON("Shuffle on"),
    SMART("Smart shuffle on"),
}

fun shuffleMode(shuffle: Boolean, smart: Boolean): ShuffleMode = when {
    !shuffle -> ShuffleMode.OFF
    smart -> ShuffleMode.SMART
    else -> ShuffleMode.ON
}

/** Off, shuffle, Smart shuffle, off. With nothing up next there is nothing to mix into. */
fun nextShuffle(now: ShuffleMode, anyUpNext: Boolean): ShuffleMode = when {
    now == ShuffleMode.OFF -> ShuffleMode.ON
    now == ShuffleMode.ON && anyUpNext -> ShuffleMode.SMART
    else -> ShuffleMode.OFF
}
