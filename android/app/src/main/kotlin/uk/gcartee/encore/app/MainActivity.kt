package uk.gcartee.encore.app

import android.hardware.display.DisplayManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.view.Display
import android.view.MotionEvent
import uk.gcartee.encore.app.ui.input.FocusRings
import uk.gcartee.encore.app.ui.input.LocalShortcuts
import uk.gcartee.encore.app.ui.input.Shortcut
import uk.gcartee.encore.app.ui.input.Shortcuts
import uk.gcartee.encore.app.ui.input.WakeTouchGuard
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.playback.PlaybackHub
import uk.gcartee.encore.app.ui.EncoreRoot
import uk.gcartee.encore.app.ui.theme.EncoreTheme

class MainActivity : ComponentActivity() {
    private lateinit var host: CoreHost

    override fun onCreate(savedInstanceState: Bundle?) {
        // Edge to edge cannot be turned off at API 36; every screen reads its insets. The
        // navigation bar's background follows the navigation mode
        // (NavigationBarForNavigationMode): clear for gestures, the system scrim for buttons.
        enableEdgeToEdge(
            navigationBarStyle = SystemBarStyle.auto(android.graphics.Color.TRANSPARENT, android.graphics.Color.TRANSPARENT),
        )
        super.onCreate(savedInstanceState)
        clearSystemBars()
        screenOn = getSystemService(PowerManager::class.java)?.isInteractive != false
        getSystemService(DisplayManager::class.java).registerDisplayListener(displays, Handler(Looper.getMainLooper()))
        host = CoreHost.get(this)
        // Later launches go straight to the library (board 22, "First launch only").
        if (!host.profileOpen.value) host.openLastProfile()
        if (intent?.getStringExtra(EXTRA_OPEN) == OPEN_DOWNLOADS) host.openRequest.value = OPEN_DOWNLOADS
        if (intent?.getStringExtra(EXTRA_OPEN) == OPEN_SLEEP_TIMER) host.openRequest.value = OPEN_SLEEP_TIMER
        openFromWidget(intent) // Phase 9 (WP6)
        if (savedInstanceState == null) openFromShortcut(intent)
        playFromSearch(intent)
        // Encore TV (the projector build, or any television): its layout, focus and limits.
        val tv = uk.gcartee.encore.app.ui.tv.isTv(this)
        setContent {
            androidx.compose.runtime.CompositionLocalProvider(uk.gcartee.encore.app.ui.tv.LocalTv provides tv, LocalShortcuts provides shortcuts) {
                EncoreTheme {
                    FocusRings {
                        uk.gcartee.encore.app.ui.components.CaptionBarStyle()
                        EncoreRoot(host)
                        if (tv) uk.gcartee.encore.app.ui.tv.CrashReport()
                    }
                }
            }
        }
    }

    /** Again after a rotation (this activity handles it itself): clear bar colours. */
    override fun onConfigurationChanged(newConfig: android.content.res.Configuration) {
        super.onConfigurationChanged(newConfig)
        clearSystemBars()
    }

    @Suppress("DEPRECATION")
    private fun clearSystemBars() {
        window.navigationBarColor = android.graphics.Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) window.navigationBarDividerColor = android.graphics.Color.TRANSPARENT
    }

    /**
     * The app's shortcuts (board 29), before the screen's focus can take the keys: Space
     * plays or pauses even with a button focused (Enter presses it). While text is being
     * typed every key is the field's. Escape goes back a step and never closes the app (ADR
     * android-0019); sheets, dialogs and menus have windows of their own and take it there.
     */
    // Lint takes the platform's Activity.dispatchKeyEvent for AndroidX's restricted one.
    @android.annotation.SuppressLint("RestrictedApi")
    override fun dispatchKeyEvent(event: android.view.KeyEvent): Boolean {
        val typing = currentFocus?.onCheckIsTextEditor() == true
        if (!typing) {
            val down = event.action == android.view.KeyEvent.ACTION_DOWN
            if (event.keyCode == android.view.KeyEvent.KEYCODE_ESCAPE && event.hasNoModifiers()) {
                if (down && event.repeatCount == 0) {
                    onUserInteraction()
                    // Only where there is somewhere to go back to inside the app.
                    if (onBackPressedDispatcher.hasEnabledCallbacks()) onBackPressedDispatcher.onBackPressed()
                }
                return true
            }
            if (down && shortcuts.handle(event.keyCode, event)) {
                takenKeys.add(event.keyCode)
                onUserInteraction()
                return true
            }
            // Its release too, or a focused button would act on it.
            if (event.action == android.view.KeyEvent.ACTION_UP && takenKeys.remove(event.keyCode)) return true
        }
        return super.dispatchKeyEvent(event)
    }

    private val takenKeys = HashSet<Int>()
    private val shortcuts = Shortcuts()

    /** Meta+/ lists them. */
    override fun onProvideKeyboardShortcuts(data: MutableList<android.view.KeyboardShortcutGroup>, menu: android.view.Menu?, deviceId: Int) {
        super.onProvideKeyboardShortcuts(data, menu, deviceId)
        val ctrl = android.view.KeyEvent.META_CTRL_ON
        val shift = android.view.KeyEvent.META_SHIFT_ON
        fun item(label: String, key: Int, meta: Int = ctrl) = android.view.KeyboardShortcutInfo(label, key, meta)
        data.add(
            android.view.KeyboardShortcutGroup(
                getString(R.string.app_name),
                listOf(
                    item("Play or pause", android.view.KeyEvent.KEYCODE_SPACE, 0),
                    item("Next song", android.view.KeyEvent.KEYCODE_DPAD_RIGHT),
                    item("Previous song", android.view.KeyEvent.KEYCODE_DPAD_LEFT),
                    item("Forward 10 seconds", android.view.KeyEvent.KEYCODE_DPAD_RIGHT, shift),
                    item("Back 10 seconds", android.view.KeyEvent.KEYCODE_DPAD_LEFT, shift),
                    item("Search", android.view.KeyEvent.KEYCODE_F),
                    item("Go to Home", android.view.KeyEvent.KEYCODE_1),
                    item("Go to Mixes", android.view.KeyEvent.KEYCODE_2),
                    item("Go to Library", android.view.KeyEvent.KEYCODE_3),
                    item("Go to Search", android.view.KeyEvent.KEYCODE_4),
                    item("Settings", android.view.KeyEvent.KEYCODE_COMMA),
                    item("Refresh the library", android.view.KeyEvent.KEYCODE_R),
                    item("Back", android.view.KeyEvent.KEYCODE_ESCAPE, 0),
                    item("Open an item's menu", android.view.KeyEvent.KEYCODE_F10, shift),
                    item("Select all", android.view.KeyEvent.KEYCODE_A),
                    item("Copy the picked songs", android.view.KeyEvent.KEYCODE_C),
                    item("Undo the last drop", android.view.KeyEvent.KEYCODE_Z),
                ),
            ),
        )
    }

    /** Board 03: a touch that lands as the screen wakes doesn't act. */
    private val wakeGuard = WakeTouchGuard(WakeTouchGuard.shared)
    private var screenOn = true
    private val displays = object : DisplayManager.DisplayListener {
        override fun onDisplayAdded(displayId: Int) = Unit
        override fun onDisplayRemoved(displayId: Int) = Unit
        override fun onDisplayChanged(displayId: Int) {
            if (displayId != Display.DEFAULT_DISPLAY) return
            val state = getSystemService(DisplayManager::class.java).getDisplay(displayId)?.state ?: return
            val on = state == Display.STATE_ON
            if (on && !screenOn) wakeGuard.woke(SystemClock.uptimeMillis())
            screenOn = on
        }
    }

    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        val action = ev.actionMasked
        val dropped = wakeGuard.swallow(
            starts = action == MotionEvent.ACTION_DOWN,
            ends = action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL,
            downTimeMs = ev.downTime,
        )
        return dropped || super.dispatchTouchEvent(ev)
    }

    override fun onDestroy() {
        getSystemService(DisplayManager::class.java).unregisterDisplayListener(displays)
        super.onDestroy()
    }

    override fun onStart() {
        super.onStart()
        // Guest may have ended while the app was away.
        host.checkGuest()
        windowsStarted++
        if (host.profileOpen.value) PlaybackHub.connect(this)
        host.sync.onForeground()
        // Sync that was waiting to try again tries as the app comes forward.
        if (host.profileOpen.value) host.connectivity.report()
    }

    /** The download notification opens Settings › Downloads. */
    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.getStringExtra(EXTRA_OPEN) == OPEN_DOWNLOADS) host.openRequest.value = OPEN_DOWNLOADS
        if (intent.getStringExtra(EXTRA_OPEN) == OPEN_SLEEP_TIMER) host.openRequest.value = OPEN_SLEEP_TIMER
        openFromWidget(intent) // Phase 9 (WP6)
        openFromShortcut(intent)
        playFromSearch(intent)
    }

    /** Board 14: an app-icon shortcut asks to switch to its profile (EncoreRoot asks for the PIN). */
    private fun openFromShortcut(intent: android.content.Intent?) {
        if (intent?.getStringExtra(EXTRA_OPEN) != uk.gcartee.encore.app.ui.profile.ProfileShortcuts.OPEN_SWITCH) return
        val profileId = intent.getStringExtra(EXTRA_PROFILE_ID) ?: return
        host.openRequest.value = uk.gcartee.encore.app.ui.profile.SwitchRequest.encode(profileId)
    }

    // --- Phase 9 (WP6): a widget's cover or text opens Now Playing; a widget set to
    // another profile, or one with a PIN, opens the profile switcher (EncoreRoot handles
    // both requests). ---
    private fun openFromWidget(intent: android.content.Intent?) {
        // Phase 9 (WP8): touch and hold on the Start a mix tile opens the Mixes tab.
        if (intent?.action == ACTION_QS_TILE_PREFERENCES) host.openRequest.value = OPEN_MIXES
        when (val open = intent?.getStringExtra(EXTRA_OPEN)) {
            OPEN_NOW_PLAYING, OPEN_PROFILES -> host.openRequest.value = open
            // The Recap widget's year; the same rule as a cover below.
            OPEN_RECAP -> {
                val profileId = intent.getStringExtra(EXTRA_PROFILE_ID)
                if (profileId != null) {
                    val request = uk.gcartee.encore.app.widgets.RecapOpenRequest.encode(intent.getIntExtra(EXTRA_YEAR, 0), profileId)
                    if (uk.gcartee.encore.app.widgets.RecapOpenRequest.parse(request) != null) host.openRequest.value = request
                }
            }
            // Phase 9 (WP7): a Recently played cover. A request without a valid album or
            // profile ID opens the app and nothing else.
            OPEN_ALBUM -> if (intent?.hasExtra(EXTRA_ALBUM_ID) == true) {
                val profileId = intent.getStringExtra(EXTRA_PROFILE_ID)
                if (profileId != null) {
                    val request = uk.gcartee.encore.app.widgets.AlbumOpenRequest.encode(intent.getLongExtra(EXTRA_ALBUM_ID, 0L), profileId)
                    if (uk.gcartee.encore.app.widgets.AlbumOpenRequest.parse(request) != null) host.openRequest.value = request
                }
            }
        }
    }
    // --- End Phase 9 (WP6). ---

    /** "Play <name> on Encore" from the assistant (Phase 8): the core queues it, then it plays. */
    private fun playFromSearch(intent: android.content.Intent?) {
        if (intent?.action != android.provider.MediaStore.INTENT_ACTION_MEDIA_PLAY_FROM_SEARCH) return
        if (!host.profileOpen.value) return
        val query = intent.getStringExtra(android.app.SearchManager.QUERY)
        if (uk.gcartee.encore.app.playback.VoicePlay.queue(host, query)) PlaybackHub.loadCurrent(this)
    }

    companion object {
        /** How many of the app's windows are started. Only the main thread touches it. */
        private var windowsStarted = 0

        const val EXTRA_OPEN = "uk.gcartee.encore.app.OPEN"
        const val OPEN_DOWNLOADS = "downloads"

        /** The sleep timer's notification opens the sleep timer sheet (EncoreRoot). */
        const val OPEN_SLEEP_TIMER = "sleep-timer"

        /** Phase 9 (WP8): the Start a mix tile's touch and hold (EncoreRoot opens the Mixes tab). */
        const val OPEN_MIXES = "mixes"
        private const val ACTION_QS_TILE_PREFERENCES = "android.service.quicksettings.action.QS_TILE_PREFERENCES"

        /** Phase 9 (WP6): the Now Playing widget's cover or text. */
        const val OPEN_NOW_PLAYING = "now-playing"

        /** Phase 9 (WP6): a widget set to another profile or one with a PIN. */
        const val OPEN_PROFILES = "profiles"

        /** Phase 9 (WP7): a Recently played cover opens that album (with [EXTRA_ALBUM_ID], [EXTRA_PROFILE_ID]). */
        const val OPEN_ALBUM = "album"
        const val EXTRA_ALBUM_ID = "uk.gcartee.encore.app.ALBUM_ID"
        const val EXTRA_PROFILE_ID = "uk.gcartee.encore.app.PROFILE_ID"

        /** The Recap widget opens a year's story (with [EXTRA_YEAR], [EXTRA_PROFILE_ID]). */
        const val OPEN_RECAP = "recap"
        const val EXTRA_YEAR = "uk.gcartee.encore.app.YEAR"
    }

    /** Any key or touch: Encore TV's "Sleep mode by itself" starts its wait again. */
    override fun onUserInteraction() {
        super.onUserInteraction()
        uk.gcartee.encore.app.ui.tv.IdleSleep.touched()
    }

    override fun onStop() {
        // Music that is playing keeps the service in the foreground on its own. A second
        // window (a desktop can open one) that still shows keeps the connection.
        if (--windowsStarted <= 0) {
            windowsStarted = 0
            PlaybackHub.disconnect()
            host.sync.onBackground()
        }
        super.onStop()
    }
}
