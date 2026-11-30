package uk.gcartee.encore.app.ui.settings

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalContext
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.playback.PlaybackChoice
import uk.gcartee.encore.app.ui.components.Haptic
import uk.gcartee.encore.app.ui.components.rememberHaptics
import uk.gcartee.encore.app.ui.player.LyricSize
import uk.gcartee.encore.app.ui.player.LyricsPrefs

/** A row whose whole width flips its switch (board 17, item 5). */
@Composable
private fun switchRow(title: String, line: String, checked: Boolean, onChange: (Boolean) -> Unit): Row0 {
    val haptics = rememberHaptics()
    return Row0(title, line, trailing = {
        CheckSwitch(checked, onCheckedChange = { on ->
            haptics.perform(if (on) Haptic.ToggleOn else Haptic.ToggleOff)
            onChange(on)
        })
    })
}

/**
 * Board 17, item 2, the rest of "Playback and quality" (ADR android-0012): gapless, loudness
 * normalization, "Pause when headphones unplug" and "Resume after interruptions".
 */
internal fun LazyListScope.playingRows(choice: PlaybackChoice, change: (PlaybackChoice) -> Unit) {
    item {
        SettingRows(
            listOf(
                switchRow("Loudness normalization", "Songs play at about the same level, from your library's gain values", choice.normalise) {
                    change(choice.copy(normalise = it))
                },
                Row0("Gapless playback", "Albums run on without a gap", right = "Always on"),
                switchRow("Pause when headphones unplug", "Or when Bluetooth audio goes away", choice.pauseOnUnplug) {
                    change(choice.copy(pauseOnUnplug = it))
                },
                switchRow("Resume after interruptions", "Carry on after a call or another app's short sound", choice.resumeAfterInterruption) {
                    change(choice.copy(resumeAfterInterruption = it))
                },
            ),
        )
    }
    if (choice.normalise) item { Body("Songs with no gain value play as they are. Music on a TV or a Cast speaker isn't changed.") }
}

/** Board 17, "Lyrics" (board 10 is the view these settings change). */
@Composable
internal fun LyricsPage(host: CoreHost, onBack: () -> Unit, contentPadding: PaddingValues) {
    val context = LocalContext.current
    remember { LyricsPrefs.load(context) }
    val choice by LyricsPrefs.choice.collectAsState()
    Page("Lyrics", onBack, contentPadding) {
        item {
            SettingRows(
                listOf(
                    switchRow("Show lyrics by default", "Now Playing opens on the lyrics", choice.showByDefault) {
                        LyricsPrefs.set(context, choice.copy(showByDefault = it))
                    },
                    switchRow("Word-by-word highlighting", "Where the lyrics time each word", choice.wordByWord) {
                        LyricsPrefs.set(context, choice.copy(wordByWord = it))
                    },
                    switchRow("Translation", "Under each line, where the lyrics have one", choice.translation) {
                        LyricsPrefs.set(context, choice.copy(translation = it))
                    },
                    switchRow("Romanization", "Under each line, where the lyrics have it", choice.romanization) {
                        LyricsPrefs.set(context, choice.copy(romanization = it))
                    },
                ),
            )
        }
        item { SectionLabel("Text size") }
        item { Choices(LyricSize.entries.map { it to it.label }, choice.size) { LyricsPrefs.set(context, choice.copy(size = it)) } }
        item { Body("Your server's lyrics come first. Online lyrics are only looked up for songs without them.") }
        item { OnlineLyricsSetting(host) }
    }
}
