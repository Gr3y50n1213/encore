package uk.gcartee.encore.app

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import uk.gcartee.encore.app.ui.components.lightStatusIcons

/** Status icons over a screen's own colour are whichever of light and dark reads better. */
class SystemBarsRulesTest {
    private fun contrast(a: Float, b: Float) = (maxOf(a, b) + 0.05f) / (minOf(a, b) + 0.05f)

    @Test
    fun theIconsAreTheOnesWithMoreContrastAllAlongAFade() {
        for (step in 0..255) {
            val grey = Color(step, step, step)
            val light = contrast(1f, grey.luminance())
            val dark = contrast(0f, grey.luminance())
            val chosen = if (lightStatusIcons(grey)) light else dark
            assertTrue("grey $step: $chosen against $light and $dark", chosen >= maxOf(light, dark) - 0.05f)
        }
    }

    @Test
    fun blackTakesLightIconsAndWhiteTakesDarkOnes() {
        assertEquals(true, lightStatusIcons(Color.Black))
        assertEquals(false, lightStatusIcons(Color.White))
    }
}
