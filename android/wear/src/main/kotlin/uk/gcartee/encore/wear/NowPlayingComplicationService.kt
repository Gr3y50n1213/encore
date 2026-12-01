package uk.gcartee.encore.wear

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import androidx.wear.watchface.complications.data.ComplicationData
import androidx.wear.watchface.complications.data.ComplicationType
import androidx.wear.watchface.complications.data.LongTextComplicationData
import androidx.wear.watchface.complications.data.MonochromaticImage
import androidx.wear.watchface.complications.data.PlainComplicationText
import androidx.wear.watchface.complications.data.ShortTextComplicationData
import androidx.wear.watchface.complications.datasource.ComplicationRequest
import androidx.wear.watchface.complications.datasource.SuspendingComplicationDataSourceService
import uk.gcartee.encore.wearlink.NowPlaying
import uk.gcartee.encore.wearlink.WatchPrivacy

/** What a watch face is given: a title and artist, or only the app's name. */
data class FaceText(val title: String, val artist: String?) {
    /** What a screen reader says. */
    val spoken: String get() = if (artist.isNullOrBlank()) title else "$title, $artist"
}

/** The song if a watch face may show it (WatchPrivacy, onWatchFace), else the app's name. */
fun faceText(context: Context, now: NowPlaying?, locked: Boolean): FaceText =
    if (now != null && WatchPrivacy.showSong(locked, now, onWatchFace = true)) {
        FaceText(now.title, now.artist)
    } else {
        FaceText(context.getString(R.string.app_name), null)
    }

/**
 * Mock-up 50, screen 5: a complication with the song playing on the phone; a tap opens Now
 * Playing. On a locked watch it says only "Encore", and with the phone's "Hide listening
 * history while locked" on it never shows the last song once it stops (WatchPrivacy).
 * Redrawn whenever the song or its play state changes (WatchStore).
 */
class NowPlayingComplicationService : SuspendingComplicationDataSourceService() {

    override suspend fun onComplicationRequest(request: ComplicationRequest): ComplicationData? {
        WatchStore.load(this)
        return data(request.complicationType, faceText(this, WatchStore.now.value, watchLocked(this)))
    }

    override fun getPreviewData(type: ComplicationType): ComplicationData? =
        // Mock-up 50's made-up song.
        data(type, FaceText("Slow Burn Season", "Marigold Ave"), tap = false)

    private fun data(type: ComplicationType, face: FaceText, tap: Boolean = true): ComplicationData? {
        val icon = MonochromaticImage.Builder(Icon.createWithResource(this, R.drawable.sym_music_note)).build()
        val open = if (tap) {
            PendingIntent.getActivity(
                this,
                0,
                Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
        } else {
            null
        }
        return when (type) {
            ComplicationType.SHORT_TEXT ->
                ShortTextComplicationData.Builder(plain(face.title), plain(face.spoken))
                    .setMonochromaticImage(icon)
                    .setTapAction(open)
                    .build()
            ComplicationType.LONG_TEXT ->
                LongTextComplicationData.Builder(plain(face.title), plain(face.spoken))
                    .apply { face.artist?.takeIf { it.isNotBlank() }?.let { setTitle(plain(it)) } }
                    .setMonochromaticImage(icon)
                    .setTapAction(open)
                    .build()
            else -> null
        }
    }

    private fun plain(s: String) = PlainComplicationText.Builder(s).build()
}
