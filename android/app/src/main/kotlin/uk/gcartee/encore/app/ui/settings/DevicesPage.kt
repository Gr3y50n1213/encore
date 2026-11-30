package uk.gcartee.encore.app.ui.settings

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import java.text.DateFormat
import java.util.Date
import kotlinx.coroutines.launch
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.userMessage
import uk.gcartee.encore.app.ui.components.ActionSheet
import uk.gcartee.encore.app.ui.components.Icons
import uk.gcartee.encore.app.ui.components.LocalAppActions
import uk.gcartee.encore.app.ui.components.SheetAction
import uk.gcartee.encore.app.ui.profile.ConfirmDialog
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.core.CompanionDevice

/** A platform as people know it (CORE-API `CompanionDevice.platform`). */
fun platformName(platform: String): String = when (platform) {
    "android" -> "Android"
    "android-tv" -> "Android TV"
    "ios" -> "iPhone"
    "ipados" -> "iPad"
    "macos" -> "Mac"
    "windows" -> "Windows"
    "linux" -> "Linux"
    "roku" -> "Roku"
    "web" -> "Web"
    "webos" -> "LG TV"
    "tizen" -> "Samsung TV"
    else -> platform
}

/** A device's line in the list; [lastSeen] is already formatted. */
fun deviceLine(thisDevice: Boolean, signedOut: Boolean, platform: String, lastSeen: String): String = listOfNotNull(
    if (thisDevice) "This device" else null,
    platformName(platform).takeIf { it.isNotBlank() },
    if (signedOut) "Signed out" else if (thisDevice) null else "last seen $lastSeen",
).joinToString(" · ")

/**
 * The companion server's Devices list (CORE-API `companion_devices`, `revoke_device`,
 * `forget_device`): the way to sign out a lost phone, and to let a found one back.
 */
@Composable
internal fun DevicesPage(host: CoreHost, onBack: () -> Unit, contentPadding: PaddingValues) {
    val actions = LocalAppActions.current
    val scope = rememberCoroutineScope()
    val type = LocalEncoreType.current
    var version by remember { mutableIntStateOf(0) }
    var devices by remember { mutableStateOf<List<CompanionDevice>?>(null) }
    var problem by remember { mutableStateOf<String?>(null) }
    var menu by remember { mutableStateOf<CompanionDevice?>(null) }
    var renaming by remember { mutableStateOf<CompanionDevice?>(null) }
    var revoking by remember { mutableStateOf<CompanionDevice?>(null) }
    var forgetting by remember { mutableStateOf<CompanionDevice?>(null) }
    val fmt = remember { DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT) }
    LaunchedEffect(version) {
        problem = null
        runCatching { host.core.companionDevices() }
            .onSuccess { devices = it }
            .onFailure { problem = it.userMessage() }
    }
    Page("Devices", onBack, contentPadding) {
        item { Body("Everything signed in to this profile on your companion server. Sign out a device you no longer have.") }
        val why = problem
        val list = devices
        if (why != null) {
            group(null, listOf(Row0("Try again", why, { Icons.refresh() }) { version++ }))
        } else if (list == null) {
            item { Body("Looking for your devices…") }
        } else {
            group(null, list.map { d ->
                Row0(
                    d.name,
                    deviceLine(d.thisDevice, d.signedOut, d.platform, fmt.format(Date(d.lastSeenUtcMs))),
                    { Icons.devices() },
                    onClick = { menu = d },
                )
            })
        }
    }
    menu?.let { d ->
        ActionSheet(
            onDismiss = { menu = null },
            header = { Text(d.name, style = type.sectionHeader) },
            groups = if (d.signedOut) {
                // A found phone: forgetting it lets it sign in again.
                listOf(listOf(SheetAction("Remove from the list", Icons.remove()) { forgetting = d }))
            } else {
                listOf(
                    listOf(SheetAction("Rename", Icons.edit()) { renaming = d }),
                    listOf(
                        SheetAction(
                            "Sign out",
                            Icons.logout(),
                            destructive = true,
                            reason = if (d.thisDevice) "To sign this one out, choose Disconnect on the Servers page" else null,
                        ) { revoking = d },
                    ),
                )
            },
        )
    }
    renaming?.let { d ->
        NameDialog("Rename ${d.name}", d.name, DEVICE_NAME_MAX, onDismiss = { renaming = null }) { name ->
            renaming = null
            if (name == null) return@NameDialog
            scope.launch {
                runCatching { host.core.renameDevice(d.deviceId, name) }
                    .onSuccess { version++ }
                    .onFailure { actions.toaster.show(it.userMessage()) }
            }
        }
    }
    revoking?.let { d ->
        ConfirmDialog(
            "Sign out ${d.name}?",
            "It stops syncing and can't connect to your companion server again until you remove it from this list. Your media server's own sign-in is separate: sign that device out on the media server too.",
            "Sign out",
            onConfirm = {
                revoking = null
                scope.launch {
                    runCatching { host.core.revokeDevice(d.deviceId) }
                        .onSuccess {
                            actions.toaster.show("${d.name} is signed out")
                            version++
                        }
                        .onFailure { actions.toaster.show(it.userMessage()) }
                }
            },
            onDismiss = { revoking = null },
        )
    }
    forgetting?.let { d ->
        ConfirmDialog(
            "Remove ${d.name}?",
            "Do this when the device is yours again: it may then connect to your companion server once more.",
            "Remove",
            onConfirm = {
                forgetting = null
                scope.launch {
                    runCatching { host.core.forgetDevice(d.deviceId) }
                        .onSuccess { version++ }
                        .onFailure { actions.toaster.show(it.userMessage()) }
                }
            },
            onDismiss = { forgetting = null },
        )
    }
}

/** CORE-API `rename_device`: 1 to 100 characters. */
private const val DEVICE_NAME_MAX = 100
