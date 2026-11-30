package uk.gcartee.encore.app.ui.profile

import android.content.Context
import android.content.Intent
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import uk.gcartee.encore.app.MainActivity
import uk.gcartee.encore.app.R
import uk.gcartee.encore.core.ProfileSummary

/**
 * Board 14: app-icon shortcuts, one for each other profile on this device. A shortcut only
 * asks to switch: a locked profile still asks for its PIN, and music still asks to be kept
 * or stopped.
 */
object ProfileShortcuts {
    const val OPEN_SWITCH = "switch-profile"
    private const val MOST = 4

    fun update(context: Context, profiles: List<ProfileSummary>) {
        // A launcher that refuses shortcuts (some TVs) is no reason to fail.
        runCatching {
            val room = minOf(MOST, ShortcutManagerCompat.getMaxShortcutCountPerActivity(context))
            val shortcuts = profiles.filterNot { it.active }.take(room).map { p ->
                ShortcutInfoCompat.Builder(context, "profile-${p.profileId}")
                    .setShortLabel(p.displayName)
                    .setLongLabel("Switch to ${p.displayName}")
                    .setIcon(IconCompat.createWithResource(context, R.mipmap.ic_launcher))
                    .setIntent(
                        Intent(context, MainActivity::class.java)
                            .setAction(Intent.ACTION_VIEW)
                            .putExtra(MainActivity.EXTRA_OPEN, OPEN_SWITCH)
                            .putExtra(MainActivity.EXTRA_PROFILE_ID, p.profileId),
                    )
                    .build()
            }
            ShortcutManagerCompat.setDynamicShortcuts(context, shortcuts)
        }
    }
}
