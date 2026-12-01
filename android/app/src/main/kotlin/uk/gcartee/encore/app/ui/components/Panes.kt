package uk.gcartee.encore.app.ui.components

import android.os.Build
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.Window
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.AlertDialogDefaults
import androidx.compose.material3.BottomSheetDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.SheetState
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import uk.gcartee.encore.app.ui.fold.LocalPosture
import uk.gcartee.encore.app.ui.fold.Posture
import uk.gcartee.encore.app.ui.input.WakeTouchGuard

/**
 * Where a sheet or dialog goes on a half-open foldable (board 36, "Sheets and menus": on
 * one side of the fold, never across it): the pane's centre as an offset from the window's,
 * and the pane's size, in pixels. Below a tabletop hinge, within reach; left of a book
 * hinge. Null when flat.
 */
data class PanePlace(val offsetX: Int, val offsetY: Int, val width: Int, val height: Int)

fun paneFor(posture: Posture, window: IntSize): PanePlace? = when (posture) {
    Posture.Flat -> null
    is Posture.Tabletop ->
        if (posture.bottom <= 0 || posture.bottom >= window.height) null
        else PanePlace(0, posture.bottom / 2, window.width, window.height - posture.bottom)
    is Posture.Book ->
        if (posture.left <= 0 || posture.left >= window.width) null
        else PanePlace((posture.left - window.width) / 2, 0, posture.left, window.height)
}

/**
 * Board 03 for a window of its own: a sheet or dialog open as the screen sleeps ignores
 * the touch that comes with waking it, as the app's own window does (MainActivity). It
 * wraps that window's touch dispatch for as long as the content shows. [onEscape]: what a
 * keyboard's Escape closes (ADR android-0019).
 */
@Composable
fun GuardWindow(onEscape: (() -> Unit)? = null) {
    val view = LocalView.current
    val escape by rememberUpdatedState(onEscape)
    DisposableEffect(view) {
        val window = view.dialogWindow()
        val before = window?.callback
        val guarded = before?.let { GuardedCallback(it) { escape } }
        if (guarded != null) window.callback = guarded
        onDispose { if (guarded != null && window.callback === guarded) window.callback = before }
    }
}

internal fun View.dialogWindow(): Window? =
    generateSequence(this as Any) { (it as? View)?.parent }.filterIsInstance<DialogWindowProvider>().firstOrNull()?.window

private class GuardedCallback(private val next: Window.Callback, private val escape: () -> (() -> Unit)?) : Window.Callback by next {
    private val guard = WakeTouchGuard(WakeTouchGuard.shared)
    private var escaping = false

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val close = escape()
        if (close == null || event.keyCode != KeyEvent.KEYCODE_ESCAPE || !event.hasNoModifiers()) return next.dispatchKeyEvent(event)
        // Only a press that began in this window closes it.
        if (event.action == KeyEvent.ACTION_DOWN) {
            escaping = true
        } else if (event.action == KeyEvent.ACTION_UP && escaping) {
            escaping = false
            if (!event.isCanceled) close()
        }
        return true
    }

    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        val action = event.actionMasked
        val dropped = guard.swallow(
            starts = action == MotionEvent.ACTION_DOWN,
            ends = action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL,
            downTimeMs = event.downTime,
        )
        return dropped || next.dispatchTouchEvent(event)
    }

    // Java's default methods aren't carried by delegation.
    override fun onPointerCaptureChanged(hasCapture: Boolean) = next.onPointerCaptureChanged(hasCapture)

    override fun onProvideKeyboardShortcuts(
        data: MutableList<android.view.KeyboardShortcutGroup>?,
        menu: android.view.Menu?,
        deviceId: Int,
    ) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) next.onProvideKeyboardShortcuts(data, menu, deviceId)
    }
}

/** Moves a dialog's window to its pane of a half-open foldable. */
@Composable
private fun PlaceDialog(place: PanePlace?) {
    val view = LocalView.current
    DisposableEffect(view, place) {
        view.dialogWindow()?.let { window ->
            val at = window.attributes
            at.x = place?.offsetX ?: 0
            at.y = place?.offsetY ?: 0
            window.attributes = at
        }
        onDispose { }
    }
}

/**
 * The app's bottom sheet: Material's, kept to one side of a fold and guarded on waking. It
 * opens as tall as what it holds, never half way (a half-open "Who's listening?" left its
 * last button under the gesture bar), so what a sheet holds must scroll when the screen is
 * too small for it.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun EncoreSheet(
    onDismissRequest: () -> Unit,
    modifier: Modifier = Modifier,
    sheetState: SheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
    containerColor: Color = BottomSheetDefaults.ContainerColor,
    content: @Composable ColumnScope.() -> Unit,
) {
    val place = paneFor(LocalPosture.current, LocalWindowInfo.current.containerSize)
    val density = LocalDensity.current
    // In a pane: centred on it, no wider than it, and below a tabletop hinge no taller.
    val placed = if (place == null) modifier else with(density) {
        modifier
            .offset(x = place.offsetX.toDp())
            .let { if (place.offsetY > 0) it.heightIn(max = place.height.toDp()) else it }
    }
    val widest: Dp = if (place == null) BottomSheetDefaults.SheetMaxWidth
    else with(density) { minOf(BottomSheetDefaults.SheetMaxWidth, place.width.toDp()) }
    ModalBottomSheet(
        onDismissRequest = onDismissRequest,
        modifier = placed,
        sheetState = sheetState,
        sheetMaxWidth = widest,
        containerColor = containerColor,
    ) {
        GuardWindow(onEscape = onDismissRequest)
        content()
    }
}

/** The app's dialog: Material's, kept to one side of a fold and guarded on waking. */
@Composable
fun EncoreDialog(
    onDismissRequest: () -> Unit,
    confirmButton: @Composable () -> Unit,
    modifier: Modifier = Modifier,
    dismissButton: @Composable (() -> Unit)? = null,
    icon: @Composable (() -> Unit)? = null,
    title: @Composable (() -> Unit)? = null,
    text: @Composable (() -> Unit)? = null,
    shape: Shape = AlertDialogDefaults.shape,
    containerColor: Color = AlertDialogDefaults.containerColor,
    properties: DialogProperties = DialogProperties(),
) {
    val place = paneFor(LocalPosture.current, LocalWindowInfo.current.containerSize)
    val density = LocalDensity.current
    val placed = if (place == null) modifier else with(density) {
        modifier
            .widthIn(max = (place.width.toDp() - PANE_MARGIN_DP.dp).coerceAtLeast(0.dp))
            .heightIn(max = (place.height.toDp() - PANE_MARGIN_DP.dp).coerceAtLeast(0.dp))
    }
    AlertDialog(
        onDismissRequest = onDismissRequest,
        confirmButton = {
            // Here, inside the dialog's own window.
            GuardWindow(onEscape = if (properties.dismissOnBackPress) onDismissRequest else null)
            PlaceDialog(place)
            confirmButton()
        },
        modifier = placed,
        dismissButton = dismissButton,
        icon = icon,
        title = title,
        text = text,
        shape = shape,
        containerColor = containerColor,
        properties = properties,
    )
}

private const val PANE_MARGIN_DP = 32
