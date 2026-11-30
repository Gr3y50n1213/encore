package uk.gcartee.encore.app.core

import uk.gcartee.encore.core.ErrorKind

/** Board 18: what the screens say about servers, apart from them so it can be tested. */

/** Why a server can't be used (board 18, item 3): what is wrong in words, then the core's reason. */
fun serverTrouble(kind: ErrorKind?, reason: String?): String {
    val what = when (kind) {
        ErrorKind.SESSION_EXPIRED -> "Sign-in expired. Sign in again"
        ErrorKind.CERTIFICATE_UNTRUSTED -> "Certificate not trusted. Sign in again to check it"
        ErrorKind.UNREACHABLE -> "Can't be reached. It may be asleep, or the address is wrong"
        ErrorKind.INVALID_ADDRESS, ErrorKind.INSECURE_ADDRESS -> "Wrong address"
        else -> null
    }
    val why = reason?.trim()?.takeIf { it.isNotEmpty() }
    return when {
        what == null -> why ?: "Something went wrong"
        // The sign-in line says it all; the others add what the core saw.
        why == null || kind == ErrorKind.SESSION_EXPIRED -> what
        else -> "$what\n$why"
    }
}

/**
 * The line under a sync when some servers failed and others synced (`server_problems`,
 * ADR core-0031); null when all synced. [failed] is each one's source and reason, and
 * [names] the servers' names by source.
 */
fun partialSyncLine(failed: List<Pair<Long, String>>, names: Map<Long, String>): String? = when (failed.size) {
    0 -> null
    1 -> "Couldn't sync ${names[failed[0].first] ?: "a server"}: ${failed[0].second}"
    else -> "Couldn't sync " + failed.joinToString(" and ") { names[it.first] ?: "a server" }
}

/** Board 21, "Choose what to include": [ids] with [id] switched. */
fun toggledLibrary(ids: Set<String>, id: String): Set<String> = if (id in ids) ids - id else ids + id

/** Whether a choice of library folders can be saved: at least one, and not what it was. */
fun canSaveLibraries(chosen: Set<String>, before: Set<String>): Boolean = chosen.isNotEmpty() && chosen != before
