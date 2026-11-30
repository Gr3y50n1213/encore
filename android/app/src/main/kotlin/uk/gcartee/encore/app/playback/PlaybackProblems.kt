package uk.gcartee.encore.app.playback

import androidx.media3.common.PlaybackException

/**
 * Board 20, "Playback errors": a song that fails is tried once more; if it fails again it
 * moves to its copy on another server when there is one, and otherwise is skipped with "Couldn't play <song>" and the reason; after three songs in a row,
 * playback pauses and says why.
 */
class PlaybackProblems(private val stopAfter: Int = 3) {
    enum class Action { RETRY, MOVE, SKIP, STOP }

    private var failedUid: Long? = null
    private var failedAtMs = 0L
    private var songsInARow = 0

    /**
     * [uid] failed at [positionMs]. [canRetry]: this player can try the same song again.
     * [otherCopy]: a copy of it not tried yet is on another server.
     */
    fun failed(uid: Long?, positionMs: Long, canRetry: Boolean, otherCopy: Boolean = false): Action {
        val again = uid != null && uid == failedUid && positionMs - failedAtMs < HEARD_AGAIN_MS
        if (canRetry && uid != null && !again) {
            failedUid = uid
            failedAtMs = positionMs
            return Action.RETRY
        }
        failedUid = null
        // The other copy is the same song, so it doesn't count towards the run of failures.
        if (otherCopy && uid != null) return Action.MOVE
        songsInARow++
        return if (songsInARow >= stopAfter) Action.STOP else Action.SKIP
    }

    /** A song started: the run of failures is over. */
    fun started() {
        songsInARow = 0
    }

    private companion object {
        /** This much further into the song, a new failure counts as the first again. */
        const val HEARD_AGAIN_MS = 10_000L
    }
}

/** The sentence to show. Never carries an address: stream URLs hold the sign-in. */
fun playbackProblemText(title: String?, reason: String, stopped: Boolean): String {
    val song = title?.takeIf { it.isNotBlank() } ?: "this song"
    return if (stopped) "Paused: three songs in a row couldn't play. Couldn't play $song. $reason" else "Couldn't play $song. $reason"
}

/** A plain reason for a player error: [code] is `PlaybackException.errorCode`. */
fun playbackReason(code: Int, httpStatus: Int?, offline: Boolean): String = when {
    code == PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED ||
        code == PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT ->
        if (offline) "There is no network connection." else "The server can't be reached."
    code == PlaybackException.ERROR_CODE_IO_BAD_HTTP_STATUS -> when (httpStatus) {
        401, 403 -> "The server refused it. Sign in again."
        404, 410 -> "It is no longer on your server."
        null -> "The server answered with an error."
        else -> "The server answered with error $httpStatus."
    }
    code == PlaybackException.ERROR_CODE_IO_FILE_NOT_FOUND -> "The file is gone."
    code == PlaybackException.ERROR_CODE_IO_NO_PERMISSION -> "Encore may no longer read the file."
    code == PlaybackException.ERROR_CODE_IO_CLEARTEXT_NOT_PERMITTED -> "The server's address isn't secure."
    code in 2000..2999 -> if (offline) "There is no network connection." else "The song didn't arrive from the server."
    code in 3000..4999 -> "This device can't play the file's format."
    code in 5000..5999 -> "The audio output didn't start."
    else -> "Something went wrong."
}
