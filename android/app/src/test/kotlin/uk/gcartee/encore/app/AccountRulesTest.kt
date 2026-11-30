package uk.gcartee.encore.app

import androidx.media3.common.PlaybackException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import uk.gcartee.encore.app.core.TvLog
import uk.gcartee.encore.app.core.UsedTv
import uk.gcartee.encore.app.core.connectionsList
import uk.gcartee.encore.app.core.keepDeletionToken
import uk.gcartee.encore.app.core.recentTvs
import uk.gcartee.encore.app.playback.CopyChoices
import uk.gcartee.encore.app.playback.PlaybackProblems
import uk.gcartee.encore.app.playback.PlaybackProblems.Action
import uk.gcartee.encore.app.playback.playbackProblemText
import uk.gcartee.encore.app.playback.playbackReason
import uk.gcartee.encore.app.ui.nav.Route
import uk.gcartee.encore.app.ui.profile.SwitchRequest
import uk.gcartee.encore.app.ui.profile.canMove
import uk.gcartee.encore.app.ui.profile.moved
import uk.gcartee.encore.app.ui.profile.pinProblem
import uk.gcartee.encore.app.ui.profile.pinTyping
import uk.gcartee.encore.app.ui.settings.deviceLine
import uk.gcartee.encore.app.ui.settings.pendingDeleteLine
import uk.gcartee.encore.core.ProfileDeletion

/** Playback problems, Manage profiles, the connections list and the Devices list. */
class AccountRulesTest {
    @Test
    fun aSongIsTriedTwiceThenSkippedAndThreeSongsStopIt() {
        val p = PlaybackProblems(stopAfter = 3)
        for (uid in 1L..2L) {
            assertEquals(Action.RETRY, p.failed(uid, 0, canRetry = true))
            assertEquals(Action.SKIP, p.failed(uid, 0, canRetry = true))
        }
        assertEquals(Action.RETRY, p.failed(3, 0, canRetry = true))
        assertEquals(Action.STOP, p.failed(3, 0, canRetry = true))
    }

    @Test
    fun aSongThatStartsEndsTheRunAndALaterFailureIsTriedAgain() {
        val p = PlaybackProblems(stopAfter = 2)
        assertEquals(Action.SKIP, p.failed(1, 0, canRetry = false))
        p.started()
        assertEquals(Action.SKIP, p.failed(2, 0, canRetry = false))
        p.started()
        assertEquals(Action.RETRY, p.failed(3, 1_000, canRetry = true))
        assertEquals(Action.RETRY, p.failed(3, 90_000, canRetry = true))
    }

    @Test
    fun aSongThatFailsTwiceMovesToItsCopiesBeforeItIsSkipped() {
        val p = PlaybackProblems(stopAfter = 1)
        val copies = CopyChoices<String> { it }
        val others = listOf("second", "third")
        for (copy in others) {
            assertEquals(Action.RETRY, p.failed(1, 0, canRetry = true, otherCopy = true))
            assertEquals(copy, copies.next(1, others))
            assertEquals(Action.MOVE, p.failed(1, 0, canRetry = true, otherCopy = true))
            copies.move(1, copy)
            assertEquals(copy, copies.of(1))
        }
        assertNull(copies.next(1, others))
        assertNull(copies.of(2))
        assertEquals(Action.RETRY, p.failed(1, 0, canRetry = true))
        assertEquals(Action.STOP, p.failed(1, 0, canRetry = true))
    }

    @Test
    fun theWordsNameTheSongAndAPlainReason() {
        assertEquals("Couldn't play Paper Lanterns. It is no longer on your server.", playbackProblemText("Paper Lanterns", playbackReason(PlaybackException.ERROR_CODE_IO_BAD_HTTP_STATUS, 404, false), stopped = false))
        assertTrue(playbackProblemText(null, "Something went wrong.", stopped = true).startsWith("Paused"))
        assertEquals("There is no network connection.", playbackReason(PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED, null, true))
        assertEquals("The server can't be reached.", playbackReason(PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED, null, false))
        assertEquals("This device can't play the file's format.", playbackReason(PlaybackException.ERROR_CODE_DECODING_FAILED, null, false))
        assertEquals("The server refused it. Sign in again.", playbackReason(PlaybackException.ERROR_CODE_IO_BAD_HTTP_STATUS, 401, false))
    }

    @Test
    fun aPinIsFourToSixDigitsTypedTwice() {
        assertNull(pinProblem("1234", "1234"))
        assertNull(pinProblem("123456", "123456"))
        assertNotNull(pinProblem("123", "123"))
        assertNotNull(pinProblem("1234", "1235"))
        assertFalse(pinTyping("1234567"))
        assertFalse(pinTyping("12a4"))
    }

    @Test
    fun profilesMoveButNeverAboveTheOpenOne() {
        assertEquals(listOf("a", "c", "b"), moved(listOf("a", "b", "c"), 2, -1))
        assertEquals(listOf("a", "b", "c"), moved(listOf("a", "b", "c"), 2, 1))
        assertFalse(canMove(0, 1, 3, activeFirst = true))
        assertFalse(canMove(1, -1, 3, activeFirst = true))
        assertTrue(canMove(1, 1, 3, activeFirst = true))
        assertFalse(canMove(2, 1, 3, activeFirst = true))
        assertTrue(canMove(1, -1, 3, activeFirst = false))
    }

    @Test
    fun theSwitchRequestAndTheNewPagesSurviveBeingSaved() {
        assertEquals("abc", SwitchRequest.parse(SwitchRequest.encode("abc")))
        assertNull(SwitchRequest.parse("downloads"))
        assertNull(SwitchRequest.parse(null))
        for (page in listOf("profiles", "devices", "server-12")) {
            val route = Route.Settings(page)
            assertEquals(route, Route.decode(route.encode()))
        }
    }

    @Test
    fun connectionsNamePlexTvAndTheTvsUsedThisWeek() {
        val day = 24L * 3_600_000
        val tvs = listOf(UsedTv("Living room", "Roku", 10 * day), UsedTv("Old one", "DLNA player", day))
        val list = connectionsList(
            listOf(Triple("plex", "Den", "https://den.example"), Triple("local", "Phone", "")),
            "https://sync.example",
            tvs,
            nowMs = 12 * day,
        )
        val titles = list.map { it.title }
        assertEquals(listOf("https://den.example", "https://sync.example", "plex.tv", "Living room"), titles.dropLast(1))
        assertFalse(connectionsList(listOf(Triple("jellyfin", "Den", "https://den.example")), null, emptyList(), 0).any { it.title == "plex.tv" })
        assertEquals(listOf("Living room"), recentTvs(tvs, 12 * day).map { it.name })
        assertEquals(tvs.first(), TvLog.decode(TvLog.encode(tvs.first())))
        assertNull(TvLog.decode("rubbish"))
    }

    @Test
    fun aWaitingDeleteKeepsItsSignInUntilTheServerHasDeleted() {
        val kept = mutableMapOf("k" to "old")
        keepDeletionToken(ProfileDeletion(finished = false, waiting = null, token = null), "k", kept::set) { kept.remove(it) }
        assertEquals("old", kept["k"])
        keepDeletionToken(ProfileDeletion(finished = false, waiting = null, token = "new"), "k", kept::set) { kept.remove(it) }
        assertEquals("new", kept["k"])
        keepDeletionToken(ProfileDeletion(finished = true, waiting = null, token = null), "k", kept::set) { kept.remove(it) }
        assertTrue(kept.isEmpty())
        assertTrue(pendingDeleteLine(signInNeeded = false, serverUrl = "https://sync.example", reason = null).startsWith("Waiting to finish on server"))
        assertTrue(pendingDeleteLine(signInNeeded = true, serverUrl = "https://sync.example", reason = null).contains("no longer takes this device"))
    }

    @Test
    fun onlineLyricsAreListedOnlyWhenOn() {
        assertTrue(connectionsList(emptyList(), null, emptyList(), 0, onlineLyrics = true).any { it.title == "LRCLIB" })
        assertFalse(connectionsList(emptyList(), null, emptyList(), 0).any { it.title == "LRCLIB" })
    }

    @Test
    fun aDevicesLineSaysWhatItIs() {
        assertEquals("This device · Android", deviceLine(thisDevice = true, signedOut = false, platform = "android", lastSeen = "today"))
        assertEquals("Android TV · last seen today", deviceLine(thisDevice = false, signedOut = false, platform = "android-tv", lastSeen = "today"))
        assertEquals("Windows · Signed out", deviceLine(thisDevice = false, signedOut = true, platform = "windows", lastSeen = "today"))
    }
}
