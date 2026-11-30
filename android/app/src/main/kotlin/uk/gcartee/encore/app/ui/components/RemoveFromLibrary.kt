package uk.gcartee.encore.app.ui.components

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.tokens.EncoreTokens.Grid

/** What the confirm sheet says it does (ADR core-0033). */
const val REMOVE_FROM_LIBRARY_TEXT =
    "It is hidden for this profile on all its devices. You can undo this in Settings, Privacy and data, " +
        "Removed from library. The files on your server are untouched."

/**
 * Boards 06 and 13: Remove from Library's confirm sheet. The destructive button sits at
 * the top of the buttons, well apart from Cancel at the bottom.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun RemoveFromLibrarySheet(title: String, onRemove: () -> Unit, onDismiss: () -> Unit) {
    val type = LocalEncoreType.current
    val scheme = MaterialTheme.colorScheme
    val haptics = rememberHaptics()
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = scheme.surfaceContainerLow,
    ) {
        Column(
            Modifier
                .navigationBarsPadding()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = (Grid.base * 3).dp)
                .padding(bottom = (Grid.base * 2).dp),
            verticalArrangement = Arrangement.spacedBy(Grid.base.dp),
        ) {
            Text("Remove $title from your library?", style = type.sheetTitle, modifier = Modifier.semantics { heading() })
            Text(REMOVE_FROM_LIBRARY_TEXT, style = type.body, color = scheme.onSurfaceVariant)
            Spacer(Modifier.height(Grid.base.dp))
            Button(
                onClick = {
                    haptics.perform(Haptic.Confirm)
                    onDismiss()
                    onRemove()
                },
                colors = ButtonDefaults.buttonColors(containerColor = scheme.errorContainer, contentColor = scheme.onErrorContainer),
                modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp),
            ) { Text("Remove") }
            Spacer(Modifier.height((Grid.base * 3).dp))
            TextButton(onClick = onDismiss, modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)) { Text("Cancel") }
        }
    }
}
