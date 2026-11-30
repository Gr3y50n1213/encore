package uk.gcartee.encore.wear

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Shader
import android.os.Bundle
import uk.gcartee.encore.wearlink.MixChip
import uk.gcartee.encore.wearlink.Mixes
import uk.gcartee.encore.wearlink.MixesCodec
import uk.gcartee.encore.wearlink.NowCodec
import uk.gcartee.encore.wearlink.NowPlaying
import java.io.File

/**
 * Debug builds only (src/debug): saves an invented Now Playing, cover and mixes where
 * WatchStore keeps what the phone sent, then opens the app, so an emulator with no phone
 * has something to show. The names are the demo library's (ADR android-0015). Start it in
 * a fresh process (after a force-stop): WatchStore reads the saved values once.
 */
class DemoActivity : Activity() {
    // A small cover written on the main thread, before the app reads it: debug builds only.
    @SuppressLint("WrongThread")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val now = NowPlaying(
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
        val white = 0xFFFFFFFF.toInt()
        val mixes = Mixes(
            listOf(
                MixChip("demo-morning", "Morning Drift", 0xFF0F6E78.toInt(), white),
                MixChip("demo-night", "Night Greenhouse", 0xFF2D1B69.toInt(), white),
                MixChip("demo-weather", "Small Weather", 0xFFB23A48.toInt(), white),
            ),
            likedSongs = true,
        )
        val edit = getSharedPreferences("wear-link", MODE_PRIVATE).edit().clear()
        put(edit, "now.", NowCodec.encode(now))
        put(edit, "mixes.", MixesCodec.encode(mixes))
        edit.commit()
        val cover = Bitmap.createBitmap(COVER_PX, COVER_PX, Bitmap.Config.ARGB_8888)
        val paint = Paint().apply {
            shader = LinearGradient(0f, 0f, 0f, COVER_PX.toFloat(), 0xFF0F6E78.toInt(), 0xFFF2B880.toInt(), Shader.TileMode.CLAMP)
        }
        Canvas(cover).drawPaint(paint)
        File(filesDir, "cover.jpg").outputStream().use { cover.compress(Bitmap.CompressFormat.JPEG, 90, it) }
        startActivity(Intent(this, MainActivity::class.java))
        finish()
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

    private companion object {
        const val COVER_PX = 240
    }
}
