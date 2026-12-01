package uk.gcartee.encore.app

import android.graphics.Color as AndroidColor
import android.os.ParcelFileDescriptor
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.height
import androidx.compose.ui.unit.sp
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import uk.gcartee.encore.app.ui.components.EncoreDialog
import uk.gcartee.encore.app.ui.components.SongName
import uk.gcartee.encore.app.ui.fold.LocalPosture
import uk.gcartee.encore.app.ui.fold.Posture
import uk.gcartee.encore.app.ui.player.ScrubBar

/**
 * ADR android-0018 on a device: a name never changes its line's size, a dialog keeps below
 * a tabletop hinge, and the wavy progress bar keeps its handle clear at both ends.
 */
@RunWith(AndroidJUnit4::class)
class PanesAndNamesTest {
    @get:Rule
    val rule = createComposeRule()

    private val instrumentation = InstrumentationRegistry.getInstrumentation()

    @Test
    fun aNameNeverMovesWhatIsAroundIt() {
        val names = listOf("Short", "A very long name that cannot possibly fit on one line of this narrow column", "夜の街 🎶")
        rule.setContent {
            MaterialTheme {
                Column {
                    names.forEachIndexed { i, name ->
                        SongName(name, Modifier.width(160.dp).testTag("name$i"), style = TextStyle(fontSize = 20.sp, lineHeight = 26.sp))
                    }
                }
            }
        }
        val sizes = names.indices.map { rule.onNodeWithTag("name$it").getUnclippedBoundsInRoot() }
        sizes.forEach {
            assertEquals(sizes[0].height.value, it.height.value, 0.5f)
            assertTrue("$it", it.right.value <= 161f)
        }
    }

    @Test
    fun aDialogKeepsBelowATabletopHinge() {
        val screen = instrumentation.targetContext.resources.displayMetrics.heightPixels
        val hinge = screen / 2
        rule.setContent {
            MaterialTheme {
                CompositionLocalProvider(LocalPosture provides Posture.Tabletop(hinge - 10, hinge + 10)) {
                    EncoreDialog(
                        onDismissRequest = {},
                        confirmButton = { Text("Agreed") },
                        title = { Text("Below the fold") },
                    )
                }
            }
        }
        rule.waitUntil(5_000) {
            val node: SemanticsNode = rule.onNodeWithText("Below the fold").fetchSemanticsNode()
            node.positionOnScreen.y > hinge
        }
        shot("fold-dialog")
    }

    @Test
    fun theProgressBarKeepsItsHandleClearAtBothEnds() {
        val length = 200_000L
        val positions = listOf(0L, 900L, 3_000L, 100_000L, length - 700, length)
        shell("settings put global animator_duration_scale 1")
        try {
            rule.mainClock.autoAdvance = false
            rule.setContent {
                MaterialTheme {
                    Column(Modifier.fillMaxSize().background(Color.White).padding(top = 80.dp)) {
                        positions.forEachIndexed { i, at ->
                            ScrubBar(
                                positionMs = at,
                                durationMs = length,
                                playing = true,
                                colour = Color.Black,
                                onSeek = {},
                                onScrub = {},
                                modifier = Modifier.width(300.dp).testTag("bar$i"),
                            )
                        }
                    }
                }
            }
            // Long enough for the wave to have risen and moved.
            rule.mainClock.advanceTimeBy(2_000)
            val density = instrumentation.targetContext.resources.displayMetrics.density
            positions.forEachIndexed { i, at ->
                val image = rule.onNodeWithTag("bar$i").captureToImage().asAndroidBitmap()
                // The handle: 4 dp wide, with 2 dp clear on each side of it.
                val reach = 4 * density
                val head = (at.toFloat() / length * image.width).coerceIn(reach, image.width - reach)
                val middle = image.height / 2
                assertTrue("no handle at $at", dark(image.getPixel(head.toInt().coerceAtMost(image.width - 1), middle)))
                listOf(head - 3 * density, head + 3 * density).forEach { x ->
                    val column = x.toInt().coerceIn(0, image.width - 1)
                    assertTrue("something in the handle's gap at $at, x $column", (0 until image.height).none { dark(image.getPixel(column, it)) })
                }
            }
            shot("scrub-bar-ends")
        } finally {
            shell("settings put global animator_duration_scale 0")
        }
    }

    private fun dark(pixel: Int) = AndroidColor.red(pixel) < 128

    private fun shell(command: String) {
        val pfd = instrumentation.uiAutomation.executeShellCommand(command)
        ParcelFileDescriptor.AutoCloseInputStream(pfd).use { it.readBytes() }
    }

    private fun shot(name: String) {
        // As after a finger tap: no keyboard focus ring in the picture.
        androidx.test.platform.app.InstrumentationRegistry.getInstrumentation().setInTouchMode(true)
        shell("screencap -p /data/local/tmp/encore-shot-$name.png")
    }
}
