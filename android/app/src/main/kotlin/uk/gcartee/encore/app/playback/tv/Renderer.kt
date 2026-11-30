package uk.gcartee.encore.app.playback.tv

import java.io.IOException

/** What a TV is told about the song it plays: the relay's addresses, never the server's. */
data class TvMeta(
    val title: String,
    val artist: String?,
    val album: String?,
    /** The cover through the relay (`/<pass>/art/<n>`), or null. */
    val coverUrl: String?,
    val mimeType: String,
    val durationMs: Long,
    /** The queue and lyrics through the relay (`/<pass>/info/<n>`), for a TV that shows them. */
    val detailsUrl: String? = null,
    /** Where the TV's remote sends next, previous and a queue choice (`/<pass>/ctl`). */
    val controlUrl: String? = null,
    /** "<server>:<item>" of a Jellyfin song, which a TV signed in there plays itself. */
    val own: String? = null,
    /** Where to start, and whether to wait there ([Renderer.startsWhereTold]). */
    val positionMs: Long = 0,
    val paused: Boolean = false,
)

/** What the TV says it is doing. */
enum class RendererState {
    PLAYING,
    PAUSED,
    STOPPED,
    TRANSITIONING,
    NO_MEDIA,

    /** The app on the TV that was playing has been left (a Roku's channel). */
    CLOSED,
}

data class RendererStatus(
    val state: RendererState,
    val positionMs: Long,
    /** The song's length as the TV knows it; 0 when it doesn't say. */
    val durationMs: Long,
    /** The TV's volume, 0 to [Renderer.maxVolume], when this poll asked for it. */
    val volume: Int?,
)

/**
 * A TV Encore drives itself (ADR android-0007: DLNA now, Roku later), behind [TvPlayer].
 * Every call is blocking network I/O on the local network: [TvPlayer] makes them on its own
 * thread, never the main one.
 */
interface Renderer {
    /** The TV's own name, as Play on shows it. */
    val name: String

    /** The top of [setVolume]'s scale (DLNA: 100). */
    val maxVolume: Int

    @Throws(IOException::class)
    fun setUri(url: String, meta: TvMeta)

    /** [setUri] itself starts at [TvMeta.positionMs], paused if [TvMeta.paused]. */
    val startsWhereTold: Boolean get() = false

    /** The TV is playing this song already (this phone has just taken control of it). */
    @Throws(IOException::class)
    fun adopt(url: String, meta: TvMeta) {}

    /** This phone is leaving, and the TV is to carry on by itself. */
    @Throws(IOException::class)
    fun free() {}

    /** Show the TV's Sleep mode. */
    @Throws(IOException::class)
    fun sleep() {}

    /** The queue changed: a TV that shows it asks again at [detailsUrl]. */
    @Throws(IOException::class)
    fun refresh(detailsUrl: String) {}

    @Throws(IOException::class)
    fun play()

    @Throws(IOException::class)
    fun pause()

    @Throws(IOException::class)
    fun seek(positionMs: Long)

    @Throws(IOException::class)
    fun stop()

    @Throws(IOException::class)
    fun setVolume(level: Int)

    /** The state and position now; [withVolume] also asks for the volume. */
    @Throws(IOException::class)
    fun poll(withVolume: Boolean): RendererStatus
}
