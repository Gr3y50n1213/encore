package uk.gcartee.encore.app.ui.library

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import uk.gcartee.encore.app.ui.components.ActionSheet
import uk.gcartee.encore.app.ui.components.Haptic
import uk.gcartee.encore.app.ui.components.Icons
import uk.gcartee.encore.app.ui.components.SheetAction
import uk.gcartee.encore.app.ui.components.rememberHaptics

/**
 * PLAN-UX, Shuffle held: "Opens Shuffle or Smart shuffle". [content] draws the buttons and
 * gets the hold action for its Shuffle button.
 */
@Composable
fun ShuffleChoices(onShuffle: () -> Unit, onSmart: () -> Unit, content: @Composable (hold: () -> Unit) -> Unit) {
    var open by remember { mutableStateOf(false) }
    val haptics = rememberHaptics()
    content {
        haptics.perform(Haptic.LongPress)
        open = true
    }
    if (open) {
        val shuffle = Icons.shuffle()
        val spark = Icons.spark()
        ActionSheet(
            onDismiss = { open = false },
            groups = listOf(
                listOf(
                    SheetAction("Shuffle", shuffle) { onShuffle() },
                    SheetAction("Smart shuffle", spark) { onSmart() },
                ),
            ),
        )
    }
}
