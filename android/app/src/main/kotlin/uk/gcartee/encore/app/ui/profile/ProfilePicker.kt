package uk.gcartee.encore.app.ui.profile

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import uk.gcartee.encore.app.MainActivity
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.userMessage
import uk.gcartee.encore.app.ui.components.ProfileAvatar
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.core.ProfileSummary
import uk.gcartee.encore.tokens.EncoreTokens.Grid

/**
 * "Who's listening?" as a whole screen (board 14), when no profile is open but this device
 * has some: at launch when the last one is locked with a PIN, and after the open one was
 * removed. A locked profile asks for its PIN before it opens.
 */
@Composable
fun ProfilePicker(host: CoreHost, onAddAccount: () -> Unit) {
    val type = LocalEncoreType.current
    val profiles = remember { runCatching { host.core.profiles() }.getOrDefault(emptyList()) }
    val request by host.openRequest.collectAsState()
    var unlock by remember { mutableStateOf<ProfileSummary?>(null) }
    var opening by remember { mutableStateOf<ProfileSummary?>(null) }
    var problem by remember { mutableStateOf<String?>(null) }

    fun pick(p: ProfileSummary) {
        problem = null
        if (p.locked) unlock = p else opening = p
    }

    // An app-icon shortcut's profile, else the last one, asks for its PIN straight away.
    LaunchedEffect(request) {
        // A locked profile's widget asks for the switcher: this screen is it.
        if (request == MainActivity.OPEN_PROFILES) host.openRequest.value = null
        val asked = SwitchRequest.parse(request)
        val wanted = asked ?: runCatching { host.core.lastActiveProfile() }.getOrNull()
        if (asked != null) host.openRequest.value = null
        profiles.firstOrNull { it.profileId == wanted && (asked != null || it.locked) }?.let(::pick)
    }
    LaunchedEffect(opening) {
        val p = opening ?: return@LaunchedEffect
        runCatching { withContext(Dispatchers.IO) { host.core.openProfile(p.profileId, host.tokensOf(p)) } }
            .onSuccess { host.profileOpened() }
            .onFailure { problem = it.userMessage() }
        opening = null
    }

    Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.surface) {
        Box(Modifier.fillMaxSize().safeDrawingPadding(), contentAlignment = Alignment.TopCenter) {
            Column(
                Modifier.widthIn(max = PICKER_MAX_DP.dp).fillMaxWidth().verticalScroll(rememberScrollState()).padding((Grid.base * 2).dp),
                verticalArrangement = Arrangement.spacedBy(2.dp),
            ) {
                Text(
                    "Who's listening?",
                    style = type.pageTitle,
                    modifier = Modifier.padding(vertical = (Grid.base * 3).dp).semantics { heading() },
                )
                problem?.let { Text(it, color = MaterialTheme.colorScheme.error, style = type.body) }
                profiles.forEach { p ->
                    Surface(
                        onClick = { pick(p) },
                        shape = RoundedCornerShape(ROW_DP.dp),
                        color = MaterialTheme.colorScheme.surfaceContainer,
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Row(Modifier.heightIn(min = 72.dp).padding((Grid.base * 2).dp), verticalAlignment = Alignment.CenterVertically) {
                            ProfileAvatar(p.initials, p.avatarUrl, 48.dp)
                            Spacer(Modifier.width((Grid.base * 2).dp))
                            Column(Modifier.weight(1f)) {
                                Text(p.displayName, style = type.listRowTitle)
                                val line = if (p.needsSignIn) "Session ended. Sign in again" else if (p.locked) "Locked with a PIN" else null
                                line?.let {
                                    Text(it, style = type.caption, color = if (p.needsSignIn) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant)
                                }
                            }
                        }
                    }
                }
                FilledTonalButton(onClick = onAddAccount, modifier = Modifier.padding(top = (Grid.base * 2).dp).heightIn(min = 48.dp)) { Text("Add account") }
                uk.gcartee.encore.app.ui.settings.PendingDeleteRows(host)
            }
        }
    }
    unlock?.let { p ->
        UnlockDialog(host, p, onUnlocked = { unlock = null; opening = p }, onCancel = { unlock = null })
    }
}

private const val PICKER_MAX_DP = 560
private const val ROW_DP = 20
