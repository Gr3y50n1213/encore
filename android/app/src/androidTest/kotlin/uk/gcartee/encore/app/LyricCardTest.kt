package uk.gcartee.encore.app

import android.graphics.Bitmap
import android.graphics.Color
import androidx.core.content.FileProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import uk.gcartee.encore.app.ui.player.CardColours
import uk.gcartee.encore.app.ui.player.LyricCard

/** Board 10, item 7 (ADR android-0012): the shared lyric's image card, drawn on the device. */
@RunWith(AndroidJUnit4::class)
class LyricCardTest {
    private val colours = CardColours(Color.rgb(40, 10, 20), listOf(Color.RED, Color.BLUE, Color.GREEN, Color.YELLOW), Color.WHITE)

    @Test
    fun fiveLongLinesFitOnOneCardThatCanBeShared() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val lines = List(5) { "A made-up line that runs on long enough to wrap more than once, number $it" }
        val cover = Bitmap.createBitmap(64, 64, Bitmap.Config.ARGB_8888).apply { eraseColor(Color.CYAN) }
        val card = LyricCard.draw(lines, "A very long made-up song title that has to be cut short somewhere", "An Artist", cover, colours, null)
        assertEquals(LyricCard.WIDTH, card.width)
        assertEquals(LyricCard.HEIGHT, card.height)
        // The words are on it, and the cover at its foot.
        var white = 0
        for (x in 0 until card.width step 4) for (y in 0 until card.height * 3 / 4 step 4) {
            val p = card.getPixel(x, y)
            if (Color.red(p) > 230 && Color.green(p) > 230 && Color.blue(p) > 230) white++
        }
        assertTrue("the lines are drawn ($white)", white > 200)
        assertEquals(Color.CYAN, card.getPixel(96 + 80, LyricCard.HEIGHT - 96 - 80))
        // The export folder it is shared from is one the file provider serves.
        val dir = File(context.cacheDir, "exports").apply { mkdirs() }
        val file = File(dir, "lyric-test.png")
        try {
            file.outputStream().use { card.compress(Bitmap.CompressFormat.PNG, 100, it) }
            val uri = FileProvider.getUriForFile(context, context.packageName + ".exports", file)
            assertEquals("content", uri.scheme)
        } finally {
            file.delete()
        }
    }
}
