package uk.gcartee.encore.app.ui.profile

import uk.gcartee.encore.tokens.EncoreTokens.Profiles

/** Manage profiles (board 14): the checks and the order, apart from the screens. */

/** Whether [text] can be typed into a PIN field: digits, no longer than a PIN. */
fun pinTyping(text: String): Boolean = text.length <= Profiles.pinMaxDigits && text.all { it in '0'..'9' }

/** Why a new PIN and its repeat can't be saved yet; null: they can. */
fun pinProblem(pin: String, again: String): String? = when {
    pin.length < Profiles.pinMinDigits || !pinTyping(pin) -> "A PIN is ${Profiles.pinMinDigits} to ${Profiles.pinMaxDigits} digits"
    pin != again -> "The two PINs don't match"
    else -> null
}

/** A profile's longest name (CORE-API `rename_profile`). */
const val NAME_MAX = 40

/** [ids] with the one at [index] moved [by] places; the same list when it can't move there. */
fun <T> moved(ids: List<T>, index: Int, by: Int): List<T> {
    val to = index + by
    if (index !in ids.indices || to !in ids.indices) return ids
    return ids.toMutableList().apply { add(to, removeAt(index)) }
}

/** Where a row can move: the open profile is always listed first (CORE-API `profiles`). */
fun canMove(index: Int, by: Int, count: Int, activeFirst: Boolean): Boolean {
    val first = if (activeFirst) 1 else 0
    return index >= first && index + by >= first && index + by < count
}

/** The middle square of a picture: where it starts and how long its sides are. */
data class Square(val left: Int, val top: Int, val side: Int)

fun middleSquare(width: Int, height: Int): Square {
    val side = minOf(width, height)
    return Square((width - side) / 2, (height - side) / 2, side)
}

/** `CoreHost.openRequest` for "switch to this profile" (the held avatar, an app-icon shortcut). */
object SwitchRequest {
    private const val PREFIX = "switch-profile:"

    fun encode(profileId: String) = PREFIX + profileId

    fun parse(request: String?): String? = request?.takeIf { it.startsWith(PREFIX) }?.removePrefix(PREFIX)?.takeIf { it.isNotEmpty() }
}
