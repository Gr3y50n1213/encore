package uk.gcartee.encore.app.ui.tv

import android.content.Context
import android.os.SystemClock
import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.delay
import uk.gcartee.encore.app.ui.library.ChoiceGroup
import uk.gcartee.encore.tokens.EncoreTokens.Grid

/** How often the wait is looked at. */
private const val CHECK_MS = 5_000L

/**
 * "Sleep mode by itself" on Encore TV: after the chosen minutes with the remote untouched,
 * while music plays. Off until chosen, as on Encore for Roku.
 */
object IdleSleep {
    /** Minutes offered; 0 is off. */
    val CHOICES = listOf(0, 2, 5, 15)

    @Volatile
    private var touchedAt = 0L

    /** A key or a touch reached the app. */
    fun touched(nowMs: Long = SystemClock.elapsedRealtime()) {
        touchedAt = nowMs
    }

    fun idleMs(nowMs: Long): Long = nowMs - touchedAt

    /** It is time: [minutes] chosen, music playing and nothing pressed for that long. */
    fun due(minutes: Int, playing: Boolean, idleMs: Long): Boolean = minutes > 0 && playing && idleMs >= minutes * 60_000L

    private fun prefs(context: Context) = context.getSharedPreferences("idle-sleep", Context.MODE_PRIVATE)

    fun minutes(context: Context): Int = prefs(context).getInt("minutes", 0)

    fun setMinutes(context: Context, minutes: Int) = prefs(context).edit().putInt("minutes", minutes).apply()
}

/**
 * Opens Sleep mode when it is due. [covered]: Sleep mode, the recap or a sheet is already in
 * front, so the wait starts again once it is gone. Counts only while the app is on screen.
 */
@Composable
fun IdleSleepWatcher(playing: Boolean, covered: Boolean, onSleep: () -> Unit) {
    val context = LocalContext.current
    val tv = LocalTv.current
    val sleep by rememberUpdatedState(onSleep)
    LaunchedEffect(tv, playing, covered) {
        if (!tv || !playing || covered) return@LaunchedEffect
        val lifecycle = (context as? ComponentActivity)?.lifecycle ?: return@LaunchedEffect
        lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            IdleSleep.touched()
            while (true) {
                delay(CHECK_MS)
                if (IdleSleep.due(IdleSleep.minutes(context), true, IdleSleep.idleMs(SystemClock.elapsedRealtime()))) {
                    sleep()
                    IdleSleep.touched()
                }
            }
        }
    }
}

/** The choice, on Playback and quality (TVs only). */
@Composable
fun IdleSleepSetting() {
    val context = LocalContext.current
    var minutes by remember { mutableIntStateOf(IdleSleep.minutes(context)) }
    val side = (Grid.base * 3).dp
    Column(Modifier.padding(vertical = Grid.base.dp)) {
        Text(
            "While music plays and the remote is untouched",
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(start = side, end = side, bottom = Grid.base.dp),
        )
        ChoiceGroup(
            IdleSleep.CHOICES.map { it to if (it == 0) "Off" else "$it min" },
            minutes,
            { minutes = it; IdleSleep.setMinutes(context, it) },
            edge = (Grid.base * 2).dp,
        )
    }
}
