package uk.gcartee.encore.wear

import android.annotation.SuppressLint
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Shader
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.InputDevice
import android.view.MotionEvent
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.annotation.OptIn
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.media3.common.Player
import androidx.media3.common.SimpleBasePlayer
import androidx.media3.common.util.UnstableApi
import androidx.wear.compose.material3.AppScaffold
import androidx.wear.compose.material3.Icon
import androidx.wear.compose.material3.MaterialTheme
import androidx.wear.compose.material3.ScreenScaffold
import androidx.wear.compose.material3.Text
import androidx.wear.tiles.TileService
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import java.io.File
import kotlinx.coroutines.flow.MutableStateFlow
import uk.gcartee.encore.wearlink.KeptSong
import uk.gcartee.encore.wearlink.KeptSongCodec
import uk.gcartee.encore.wearlink.MixChip
import uk.gcartee.encore.wearlink.Mixes
import uk.gcartee.encore.wearlink.MixesCodec
import uk.gcartee.encore.wearlink.NowCodec
import uk.gcartee.encore.wearlink.NowPlaying
import uk.gcartee.encore.wearlink.OutputChoice
import uk.gcartee.encore.wearlink.Outputs

/**
 * Debug builds only (src/debug): the watch's screens with invented music, devices and songs,
 * for CI's screenshots (android/ci/showcase.sh) on an emulator with no phone. The extra
 * `scene` names the screen; see [onCreate]. The names are made up, the first ones the demo
 * library's (ADR android-0015). It saves what the phone would have sent where WatchStore
 * keeps it, so the tile and complication draw from it too, then shows the app's own screens.
 */
class DemoActivity : ComponentActivity() {
    private val main = Handler(Looper.getMainLooper())

    // A small cover and a few files written on the main thread, before the app reads them:
    // debug builds only.
    @SuppressLint("WrongThread", "ThreadConstraint")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val scene = intent.getStringExtra("scene") ?: "now"
        save(scene)
        WatchStore.reload(this)
        WatchStore.invent(outputs(scene))
        TileService.getUpdater(this).requestUpdate(MixesTileService::class.java)
        setContent { EncoreWatchTheme { Scene(scene) } }
        // The crown turning, and the phone's sentence, again and again while the picture is taken.
        if (scene == "volume") every(CROWN_MS) { turnCrown() }
        if (scene == "notice") every(SENTENCE_MS) { WatchStore.say("Sending 12 songs to your watch") }
    }

    override fun onDestroy() {
        main.removeCallbacksAndMessages(null)
        super.onDestroy()
    }

    private fun every(ms: Long, action: () -> Unit) {
        main.postDelayed(
            object : Runnable {
                override fun run() {
                    action()
                    main.postDelayed(this, ms)
                }
            },
            ms,
        )
    }

    @Composable
    private fun Scene(scene: String) {
        val locked = remember { MutableStateFlow(scene.endsWith("locked")) }
        when {
            scene.startsWith("player") -> AppScaffold {
                ScreenScaffold(timeText = {}) {
                    val playing = scene != "player-paused"
                    val player = remember { DemoPlayer(playing) }
                    KeptNowPlaying(KEPT.first(), playing, scene == "player-locked", player, onPlayPause = {})
                }
            }
            scene == "complication" -> AppScaffold(timeText = {}) { ComplicationPreview() }
            else -> {
                val start = when {
                    scene.startsWith("playon") -> Screen.PlayOn
                    scene.startsWith("kept") -> Screen.Kept
                    else -> Screen.NowPlaying
                }
                NowPlayingApp(locked = locked, checkLocked = {}, send = {}, start = start)
            }
        }
    }

    private fun song(scene: String): NowPlaying? {
        val demo = NowPlaying(
            title = "Low Water",
            artist = "The Tin Lanterns",
            album = "Paper Harbour",
            line = "We fold the map and let it lie",
            isPlaying = true,
            positionMs = 74_000,
            positionAtUtcMs = System.currentTimeMillis(),
            durationMs = 214_000,
            liked = true,
            upNext = "Kite String",
            isPrivate = false,
        )
        return when {
            scene.startsWith("never") -> null
            scene.startsWith("empty") -> NowPlaying.EMPTY.copy(isPrivate = false)
            scene == "paused" -> demo.copy(isPlaying = false)
            scene == "long" -> demo.copy(
                title = "The Long Way Home Past the Harbour Lights (Extended Evening Mix)",
                artist = "The Tin Lanterns and the Quiet Orchestra of Small Places",
                line = "We fold the map and let it lie beside the road that leads us home again tonight",
                upNext = "Everything the Tide Brought Back to the Old Stone Steps",
                liked = false,
            )
            scene == "intl" -> demo.copy(title = "静かな港で — Тихая гавань", artist = "Ñandú y los Faroles", line = "こころはまだ海のそば", upNext = "Ξημέρωμα στο λιμάνι")
            scene == "rtl" -> demo.copy(title = "נמל שקט", artist = "פנסי הערב", line = "מקפלים את המפה ונותנים לה לנוח", upNext = "חוט עפיפון")
            else -> demo
        }
    }

    private fun mixes(scene: String): Mixes {
        if (scene.startsWith("never") || scene == "empty-bare" || scene == "tile-empty") return Mixes.EMPTY
        val white = 0xFFFFFFFF.toInt()
        return Mixes(
            listOf(
                MixChip("demo-morning", "Morning Drift", 0xFF0F6E78.toInt(), white),
                MixChip("demo-night", "Night Greenhouse", 0xFF2D1B69.toInt(), white),
                MixChip("demo-weather", "Small Weather", 0xFFB23A48.toInt(), white),
            ),
            likedSongs = true,
        )
    }

    private fun outputs(scene: String): Outputs? {
        if (!scene.startsWith("playon")) return null
        val here = OutputChoice(OutputChoice.HERE, "This phone", active = true)
        val at = System.currentTimeMillis()
        if (scene == "playon-search") return Outputs(listOf(here), searching = true, atUtcMs = at)
        return Outputs(
            listOf(
                here,
                OutputChoice(OutputChoice.DEVICE + "demo-kitchen", "Kitchen speaker", active = false),
                OutputChoice(OutputChoice.DEVICE + "demo-study", "Study laptop", active = false, offline = true),
                OutputChoice(OutputChoice.TV + "demo-front", "Front room television", active = false),
            ),
            searching = false,
            atUtcMs = at,
        )
    }

    @SuppressLint("WrongThread", "ThreadConstraint", "ApplySharedPref")
    private fun save(scene: String) {
        val edit = getSharedPreferences("wear-link", MODE_PRIVATE).edit().clear()
        val now = song(scene)
        if (now != null) put(edit, "now.", NowCodec.encode(now))
        put(edit, "mixes.", MixesCodec.encode(mixes(scene)))
        edit.commit()
        val cover = File(filesDir, "cover.jpg")
        if (now == null || now.isEmpty) {
            cover.delete()
        } else {
            val picture = Bitmap.createBitmap(COVER_PX, COVER_PX, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(picture)
            canvas.drawPaint(
                Paint().apply {
                    shader = LinearGradient(0f, 0f, 0f, COVER_PX.toFloat(), 0xFF0F6E78.toInt(), 0xFFF2B880.toInt(), Shader.TileMode.CLAMP)
                },
            )
            canvas.drawCircle(COVER_PX * 0.68f, COVER_PX * 0.32f, COVER_PX * 0.14f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFFFFE9A8.toInt() })
            cover.outputStream().use { picture.compress(Bitmap.CompressFormat.JPEG, 90, it) }
        }
        val kept = File(filesDir, "kept").apply { mkdirs() }
        kept.listFiles().orEmpty().forEach { it.delete() }
        if (scene != "kept-empty" && scene != "never" && scene != "empty-bare") {
            for (song in KEPT) {
                File(kept, "${song.key}.meta").outputStream().use { KeptSongCodec.write(it, song) }
                File(kept, "${song.key}.audio").writeBytes(ByteArray(song.sizeBytes.toInt()))
            }
        }
    }

    private fun put(edit: SharedPreferences.Editor, prefix: String, values: Map<String, Any>) {
        for ((key, value) in values) {
            when (value) {
                is String -> edit.putString(prefix + key, value)
                is Long -> edit.putLong(prefix + key, value)
                is Boolean -> edit.putBoolean(prefix + key, value)
            }
        }
    }

    /** One notch of the crown, clockwise, sent the way the watch's own crown sends it. */
    private fun turnCrown() {
        val at = SystemClock.uptimeMillis()
        val pointer = MotionEvent.PointerProperties().apply { id = 0 }
        val coords = MotionEvent.PointerCoords().apply { setAxisValue(MotionEvent.AXIS_SCROLL, -2f) }
        val event = MotionEvent.obtain(
            at, at, MotionEvent.ACTION_SCROLL, 1, arrayOf(pointer), arrayOf(coords),
            0, 0, 1f, 1f, 0, 0, InputDevice.SOURCE_ROTARY_ENCODER, 0,
        )
        window.decorView.dispatchGenericMotionEvent(event)
        event.recycle()
    }

    /**
     * Not a watch face: what the complication hands one (the text it may show, playing, paused
     * and locked), set out like a long and two short slots. An emulator can't be told to put
     * a complication on a face.
     */
    @Composable
    private fun ComplicationPreview() {
        val playing = faceText(this, song("now"), locked = false)
        val paused = faceText(this, song("paused")?.copy(isPrivate = true), locked = false)
        val locked = faceText(this, song("now"), locked = true)
        Column(
            Modifier.fillMaxSize().padding(horizontal = 24.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterVertically),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text("Complication preview", style = MaterialTheme.typography.labelSmall, color = Muted)
            LongSlot(playing)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                ShortSlot(paused, "Stopped")
                ShortSlot(locked, "Locked")
            }
        }
    }

    @Composable
    private fun LongSlot(face: FaceText) {
        Row(
            Modifier.fillMaxWidth().background(Panel, RoundedCornerShape(28.dp)).padding(horizontal = 14.dp, vertical = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(painterResource(R.drawable.sym_music_note), contentDescription = null, modifier = Modifier.size(20.dp))
            Column {
                face.artist?.let { Text(it, style = MaterialTheme.typography.bodyExtraSmall, color = Muted, maxLines = 1, overflow = TextOverflow.Ellipsis) }
                Text(face.title, style = MaterialTheme.typography.titleSmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
    }

    @Composable
    private fun ShortSlot(face: FaceText, caption: String) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Column(
                Modifier.size(60.dp).background(Panel, CircleShape).padding(horizontal = 6.dp),
                verticalArrangement = Arrangement.Center,
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Icon(painterResource(R.drawable.sym_music_note), contentDescription = null, modifier = Modifier.size(18.dp))
                Text(face.title, style = MaterialTheme.typography.bodyExtraSmall, maxLines = 1, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center)
            }
            Text(caption, style = MaterialTheme.typography.bodyExtraSmall, color = Muted)
        }
    }

    /** A kept song's player that stands still at 1:14, with nothing to hear. */
    @OptIn(UnstableApi::class)
    private class DemoPlayer(private val playing: Boolean) : SimpleBasePlayer(Looper.getMainLooper()) {
        override fun getState(): State = State.Builder()
            .setAvailableCommands(Player.Commands.Builder().addAllCommands().build())
            .setPlaylist(listOf(MediaItemData.Builder(KEPT.first().key).setDurationUs(KEPT.first().durationMs * 1_000).build()))
            .setPlayWhenReady(playing, Player.PLAY_WHEN_READY_CHANGE_REASON_USER_REQUEST)
            .setPlaybackState(Player.STATE_READY)
            .setContentPositionMs(74_000)
            .build()

        override fun handleSetPlayWhenReady(playWhenReady: Boolean): ListenableFuture<*> = Futures.immediateVoidFuture()
    }

    private companion object {
        const val COVER_PX = 240
        const val CROWN_MS = 700L
        const val SENTENCE_MS = 2_500L
        val KEPT = listOf(
            KeptSong("demo-1", "Low Water", "The Tin Lanterns", "Paper Harbour", 214_000, 64),
            KeptSong("demo-2", "Kite String", "The Tin Lanterns", "Paper Harbour", 188_000, 64),
            KeptSong("demo-3", "The Long Way Home Past the Harbour Lights", "The Tin Lanterns", "Paper Harbour", 262_000, 64),
            KeptSong("demo-4", "静かな港で", "Ñandú y los Faroles", "Paper Harbour", 201_000, 64),
        )
    }
}
