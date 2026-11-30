package uk.gcartee.encore.app.ui.components

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import uk.gcartee.encore.app.ui.library.ChoiceGroup
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.core.NotInterestedReason
import uk.gcartee.encore.core.Song
import uk.gcartee.encore.tokens.EncoreTokens.Grid

/** Board 38, note 2: each reason and what it changes, in plain words. */
fun reasonLabel(reason: NotInterestedReason): Pair<String, String> = when (reason) {
    NotInterestedReason.NOT_MY_TASTE -> "Not my taste" to "Suggest less like this"
    NotInterestedReason.HEARD_TOO_MUCH -> "Heard it too much" to "Rest it for 30 days"
    NotInterestedReason.WRONG_MOMENT -> "Wrong moment" to "Less at this time of day"
}

/**
 * Board 38, note 2, Not interested: this song or this artist, and why. Picking a reason
 * confirms, with the warning haptic and Undo for 5 s. [song] null: the artist only (the
 * artist page). A song still plays when picked by hand.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun NotInterestedSheet(song: Song?, artist: String, onDone: () -> Unit) {
    val actions = LocalAppActions.current
    val type = LocalEncoreType.current
    val haptics = rememberHaptics()
    val scheme = MaterialTheme.colorScheme
    var wholeArtist by remember { mutableStateOf(song == null) }
    ModalBottomSheet(
        onDismissRequest = onDone,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = scheme.surfaceContainerLow,
    ) {
        Column(
            Modifier
                .navigationBarsPadding()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = (Grid.base * 2).dp)
                .padding(bottom = (Grid.base * 3).dp),
        ) {
            Text("Not interested", style = type.sheetTitle, modifier = Modifier.padding(horizontal = Grid.base.dp).semantics { heading() })
            Text(
                if (wholeArtist || song == null) artist else "${song.title} · ${song.artist}",
                style = type.body,
                color = scheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = Grid.base.dp),
            )
            Spacer(Modifier.height((Grid.base * 2).dp))
            if (song != null && artist.isNotBlank()) {
                ChoiceGroup(listOf(false to "This song", true to "This artist"), wholeArtist, { wholeArtist = it })
                Spacer(Modifier.height((Grid.base * 2).dp))
            }
            val reasons = NotInterestedReason.entries
            Column(verticalArrangement = Arrangement.spacedBy(SHEET_ROW_GAP_DP.dp)) {
                reasons.forEachIndexed { i, reason ->
                    val (label, line) = reasonLabel(reason)
                    GroupRow(
                        first = i == 0,
                        last = i == reasons.lastIndex,
                        onClick = {
                            haptics.perform(Haptic.Reject)
                            actions.hide(song.takeUnless { wholeArtist }, artist, reason)
                            onDone()
                        },
                    ) {
                        IconDisc(Icons.block())
                        Spacer(Modifier.width((Grid.base * 2).dp))
                        Column(Modifier.weight(1f)) {
                            Text(label, style = type.listRowTitle.copy(fontSize = 16.sp))
                            Text(line, style = type.caption, color = scheme.onSurfaceVariant)
                        }
                    }
                }
            }
        }
    }
}
