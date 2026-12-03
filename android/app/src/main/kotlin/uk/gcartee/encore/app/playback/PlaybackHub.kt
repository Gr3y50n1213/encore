package uk.gcartee.encore.app.playback

import android.content.ComponentName
import android.content.Context
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.ListenableFuture
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flowOf
import uk.gcartee.encore.core.RemoteCommandKind
import uk.gcartee.encore.core.SkipOrigin

/**
 * The app's screens reach the playback service through here. The service runs in the
 * same process, so screens call it directly; the MediaController exists only to start
 * and bind the service, as Media3 expects.
 */
object PlaybackHub {
    private val playback = MutableStateFlow<CorePlayback?>(null)
    private var controller: ListenableFuture<MediaController>? = null

    @OptIn(ExperimentalCoroutinesApi::class)
    val state: Flow<PlayerState> = playback.flatMapLatest { it?.state ?: flowOf(PlayerState()) }

    val isConnected: StateFlow<CorePlayback?> = playback.asStateFlow()

    internal fun attach(p: CorePlayback) {
        playback.value = p
    }

    internal fun detach() {
        playback.value = null
    }

    /** Starts and binds the service; call from the activity's onStart. */
    fun connect(context: Context) {
        if (controller != null) return
        val token = SessionToken(context, ComponentName(context, PlaybackService::class.java))
        controller = MediaController.Builder(context, token).buildAsync()
    }

    /** From the activity's onStop: playing music keeps the service in the foreground. */
    fun disconnect() {
        controller?.let(MediaController::releaseFuture)
        controller = null
    }

    /** Runs [action] once the service is up; at once when it already is. */
    fun withPlayback(context: Context, action: (CorePlayback) -> Unit) {
        playback.value?.let {
            action(it)
            return
        }
        connect(context)
        val future = controller ?: return
        future.addListener({ playback.value?.let(action) }, context.mainExecutor)
    }

    // While another device is controlled from here (RemoteControl), every control acts there.

    /** Plays the core's current song; while controlling, the new queue goes to that device. */
    fun playCurrent(context: Context) {
        if (RemoteControl.active) RemoteControl.playQueueThere { android.util.Log.w("PlaybackHub", "couldn't play there: ${it.message}") }
        else withPlayback(context) { it.playCurrent() }
    }
    /** Load the core's current song if it isn't loaded; otherwise carry on where it is. */
    fun loadCurrent(context: Context) = withPlayback(context) { it.loadCurrent() }
    /** The queue now starts on the song already playing (a radio from it): carry on. */
    fun continueCurrent(context: Context) {
        if (RemoteControl.active) RemoteControl.playQueueThere { android.util.Log.w("PlaybackHub", "couldn't play there: ${it.message}") }
        else withPlayback(context) { it.continueCurrent() }
    }
    fun togglePlay(context: Context) {
        if (RemoteControl.active) RemoteControl.toggle() else withPlayback(context) { it.togglePlay() }
    }
    fun next(context: Context) {
        if (RemoteControl.active) RemoteControl.send(RemoteCommandKind.NEXT) else withPlayback(context) { it.next(SkipOrigin.BUTTON) }
    }
    fun previous(context: Context) {
        if (RemoteControl.active) RemoteControl.send(RemoteCommandKind.PREVIOUS) else withPlayback(context) { it.previous(SkipOrigin.BUTTON) }
    }
    fun seekTo(context: Context, ms: Long) {
        if (RemoteControl.active) RemoteControl.send(RemoteCommandKind.SEEK_TO, positionMs = ms) else withPlayback(context) { it.seekTo(ms) }
    }

    /** Board 10, item 7: a tapped lyric plays from its line, whether or not it was paused. */
    fun seekAndPlay(context: Context, ms: Long) {
        if (RemoteControl.active) {
            RemoteControl.send(RemoteCommandKind.SEEK_TO, positionMs = ms)
            RemoteControl.send(RemoteCommandKind.PLAY)
            return
        }
        withPlayback(context) {
            it.seekTo(ms)
            it.play()
        }
    }

    /** Board 42: a completed swipe is a skip exactly like the button, with origin Swipe. */
    fun swipeNext(context: Context) {
        if (RemoteControl.active) RemoteControl.send(RemoteCommandKind.NEXT) else withPlayback(context) { it.next(SkipOrigin.SWIPE) }
    }
    fun swipePrevious(context: Context) {
        if (RemoteControl.active) RemoteControl.send(RemoteCommandKind.PREVIOUS, swipe = true) else withPlayback(context) { it.previous(SkipOrigin.SWIPE) }
    }
    // Holding the skip buttons scans through this device's song only.
    fun startScan(context: Context, forward: Boolean) {
        if (!RemoteControl.active) withPlayback(context) { it.startScan(forward) }
    }
    fun stopScan(context: Context) {
        if (!RemoteControl.active) withPlayback(context) { it.stopScan() }
    }
}
