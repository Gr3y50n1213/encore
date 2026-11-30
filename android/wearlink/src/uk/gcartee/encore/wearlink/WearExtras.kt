package uk.gcartee.encore.wearlink

import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream

/*
 * ADR android-0016: "Play on" from the watch, and songs kept on the watch. Pure Kotlin, like
 * the rest of the protocol, so the JVM tests cover it.
 */

/** A place the music can play, for the watch's Play on list. */
data class OutputChoice(
    /** [HERE], "device:<id>" or "tv:<id>": what [WearCommand.PlayOn] sends back. */
    val id: String,
    val name: String,
    val active: Boolean,
    val offline: Boolean = false,
) {
    companion object {
        const val HERE = "here"
        const val DEVICE = "device:"
        const val TV = "tv:"
    }
}

/** The DataItem [Paths.OUTPUTS]. [atUtcMs] makes each answer a change the watch hears of. */
data class Outputs(val choices: List<OutputChoice>, val searching: Boolean, val atUtcMs: Long)

object OutputsCodec {
    const val VERSION = 1L
    const val MAX = 12

    fun encode(o: Outputs): Map<String, Any> {
        val out = linkedMapOf<String, Any>("v" to VERSION, "searching" to o.searching, "at" to o.atUtcMs)
        val list = o.choices.filter { WearCommand.isSafeTarget(it.id) }.take(MAX)
        out["n"] = list.size.toLong()
        list.forEachIndexed { i, c ->
            out["id$i"] = c.id
            out["name$i"] = c.name.take(NowCodec.MAX_TEXT)
            out["active$i"] = c.active
            out["offline$i"] = c.offline
        }
        return out
    }

    fun decode(v: WireValues): Outputs? {
        if (v.long("v") != VERSION) return null
        val n = (v.long("n") ?: 0).coerceIn(0, MAX.toLong()).toInt()
        val choices = (0 until n).mapNotNull { i ->
            val id = v.string("id$i")?.takeIf(WearCommand::isSafeTarget) ?: return@mapNotNull null
            OutputChoice(id, v.string("name$i").orEmpty(), v.boolean("active$i") ?: false, v.boolean("offline$i") ?: false)
        }
        return Outputs(choices, v.boolean("searching") ?: false, v.long("at") ?: 0)
    }
}

/** The DataItem [Paths.NOTICE]: one sentence from the phone about what the watch asked. */
data class Notice(val text: String, val atUtcMs: Long)

object NoticeCodec {
    const val VERSION = 1L

    fun encode(n: Notice): Map<String, Any> = mapOf("v" to VERSION, "text" to n.text.take(NowCodec.MAX_TEXT), "at" to n.atUtcMs)

    fun decode(v: WireValues): Notice? {
        if (v.long("v") != VERSION) return null
        val text = v.string("text")?.takeIf { it.isNotBlank() } ?: return null
        return Notice(text, v.long("at") ?: 0)
    }
}

/**
 * A song kept on the watch. [key] names its files there, so it is plain letters, digits and
 * '-'. [sizeBytes] is the audio's length: a transfer that arrives short is thrown away.
 */
data class KeptSong(
    val key: String,
    val title: String,
    val artist: String,
    val album: String,
    val durationMs: Long,
    val sizeBytes: Long,
) {
    companion object {
        fun isSafeKey(key: String): Boolean =
            key.isNotEmpty() && key.length <= 64 && key.all { it in 'a'..'z' || it in '0'..'9' || it == '-' }
    }
}

/**
 * What goes over a song's channel ([Paths.SONG_CHANNEL] then the key): this header, then the
 * audio file's bytes as they are on the phone.
 */
object KeptSongCodec {
    private const val MAGIC = 0x454E4331 // "ENC1"

    fun write(out: OutputStream, song: KeptSong) {
        val data = DataOutputStream(out)
        data.writeInt(MAGIC)
        data.writeUTF(song.key)
        data.writeUTF(song.title.take(NowCodec.MAX_TEXT))
        data.writeUTF(song.artist.take(NowCodec.MAX_TEXT))
        data.writeUTF(song.album.take(NowCodec.MAX_TEXT))
        data.writeLong(song.durationMs)
        data.writeLong(song.sizeBytes)
        data.flush()
    }

    /** The header, leaving [input] at the audio's first byte; null if it isn't one of ours. */
    fun read(input: InputStream): KeptSong? = try {
        val data = DataInputStream(input)
        if (data.readInt() != MAGIC) {
            null
        } else {
            val song = KeptSong(data.readUTF(), data.readUTF(), data.readUTF(), data.readUTF(), data.readLong(), data.readLong())
            song.takeIf { KeptSong.isSafeKey(it.key) && it.sizeBytes > 0 && it.durationMs >= 0 }
        }
    } catch (e: IOException) {
        null
    }
}
