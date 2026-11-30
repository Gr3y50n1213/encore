package uk.gcartee.encore.wearlink

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import uk.gcartee.encore.wear.KeptStore

/** ADR android-0016: Play on from the watch, and songs kept on it. */
class WearExtrasTest {
    @get:Rule
    val folder = TemporaryFolder()

    private val song = KeptSong("0a1b2c-2a", "Slow Burn Season", "Marigold Ave", "Golden Hour Static", 207_000, 5)

    @Test
    fun theNewCommandsRoundTrip() {
        listOf(
            WearCommand.ListOutputs,
            WearCommand.PlayOn("here"),
            WearCommand.PlayOn("tv:dlna:uuid:1234-abcd"),
            WearCommand.KeepSong,
            WearCommand.KeepAlbum,
        ).forEach { assertEquals(it, WearCommand.parse(it.toBytes())) }
        assertNull(WearCommand.parse("on:"))
        assertNull(WearCommand.parse("on:two words"))
        assertNull(WearCommand.parse("on:" + "x".repeat(300)))
        assertNull(WearCommand.parse("keep:everything"))
    }

    @Test
    fun outputsAndNoticesRoundTrip() {
        val outputs = Outputs(
            listOf(OutputChoice("here", "This phone", active = true), OutputChoice("device:d1", "Study", active = false, offline = true)),
            searching = true,
            atUtcMs = 7,
        )
        assertEquals(outputs, OutputsCodec.decode(MapValues(OutputsCodec.encode(outputs))))
        // An ID that couldn't be sent back is dropped.
        val bad = outputs.copy(choices = listOf(OutputChoice("tv:a b", "TV", active = false)))
        assertEquals(emptyList<OutputChoice>(), OutputsCodec.decode(MapValues(OutputsCodec.encode(bad)))?.choices)
        assertEquals(Notice("Sent 1 song", 9), NoticeCodec.decode(MapValues(NoticeCodec.encode(Notice("Sent 1 song", 9)))))
        assertNull(NoticeCodec.decode(MapValues(mapOf("v" to 2L, "text" to "x"))))
    }

    private fun transfer(meta: KeptSong, audio: ByteArray): File {
        val out = ByteArrayOutputStream()
        KeptSongCodec.write(out, meta)
        out.write(audio)
        return folder.newFile().apply { writeBytes(out.toByteArray()) }
    }

    @Test
    fun aWholeSongIsKept() {
        val kept = folder.newFolder("kept")
        val incoming = transfer(song, byteArrayOf(1, 2, 3, 4, 5))
        assertEquals(song, KeptStore.take(incoming, kept))
        assertFalse(incoming.exists())
        assertEquals(listOf(song), KeptStore.read(kept))
        assertArrayEquals(byteArrayOf(1, 2, 3, 4, 5), File(kept, "${song.key}.audio").readBytes())
    }

    @Test
    fun aShortOrForeignTransferIsThrownAway() {
        val kept = folder.newFolder("kept")
        assertNull(KeptStore.take(transfer(song, byteArrayOf(1, 2)), kept))
        assertNull(KeptStore.take(folder.newFile().apply { writeText("not a song") }, kept))
        // A key that would leave the folder is refused.
        assertNull(KeptStore.take(transfer(song.copy(key = "../escape"), byteArrayOf(1, 2, 3, 4, 5)), kept))
        assertEquals(emptyList<KeptSong>(), KeptStore.read(kept))
        assertNull(KeptSongCodec.read(ByteArrayInputStream(ByteArray(0))))
    }
}
