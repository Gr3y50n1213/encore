package uk.gcartee.encore.app

import android.graphics.Bitmap
import android.graphics.Canvas as AndroidCanvas
import android.os.Build
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import kotlin.math.abs
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import uk.gcartee.encore.app.recap.PackColours
import uk.gcartee.encore.app.recap.PackId
import uk.gcartee.encore.app.recap.Recap
import uk.gcartee.encore.app.recap.RecapText
import uk.gcartee.encore.app.recap.parseRecap
import uk.gcartee.encore.app.ui.recap.BeatCard
import uk.gcartee.encore.app.ui.recap.CardEnv
import uk.gcartee.encore.app.ui.recap.DesignScale
import uk.gcartee.encore.app.ui.recap.RecapTheme
import uk.gcartee.encore.app.ui.recap.drawGround
import uk.gcartee.encore.app.ui.theme.EncoreTheme

/**
 * Plan section 24, "Snapshot tests cover every pack and every beat on the extreme histories":
 * every card of the core's golden histories, and of harsher ones made from the heaviest
 * (one artist, 5,000 artists and 100,000 plays, very long names, non-Latin and right-to-left
 * names, very light and very dark art, the whole card right to left), in all four packs.
 *
 * Each card must draw, must not be blank and must draw the same twice. On API 36 it is also
 * compared with the fingerprint in androidTest/assets/recap-snapshots.txt, a coarse grid of
 * its colours (when that file is there). The fingerprints of this run and a contact sheet per
 * history and pack are left in the app's files for android/ci/device-check.sh to collect;
 * to accept a new look, copy the run's recap-snapshots.txt over the asset.
 */
@OptIn(ExperimentalTestApi::class)
@RunWith(AndroidJUnit4::class)
class RecapSnapshotTest {
    @get:Rule
    val rule = createComposeRule()

    private val instrumentation = InstrumentationRegistry.getInstrumentation()

    private data class Shot(val history: String, val recap: Recap, val pack: PackId, val index: Int, val rtl: Boolean)

    private fun asset(name: String): String? =
        runCatching { instrumentation.context.assets.open(name).bufferedReader().use { it.readText() } }.getOrNull()

    @Test
    fun everyPackAndBeatOnTheExtremeHistories() {
        var shot by mutableStateOf<Shot?>(null)
        rule.setContent {
            shot?.let { s -> key(s) { Card(s) } }
        }
        val golden = asset("recap-snapshots.txt")?.lineSequence()?.filter { it.isNotBlank() }
            ?.associate { it.substringBefore(' ') to it.substringAfter(' ') }.orEmpty()
        val compare = Build.VERSION.SDK_INT == GOLDEN_API && golden.isNotEmpty()
        val made = StringBuilder()
        val changed = mutableListOf<String>()
        val faults = mutableListOf<String>()
        val files = instrumentation.targetContext.filesDir

        for ((history, recap, rtl) in histories()) {
            for (pack in PackId.entries) {
                val thumbs = mutableListOf<Bitmap>()
                recap.story.forEachIndexed { index, beat ->
                    val name = "$history/${pack.id}/$index-${beat.id}"
                    shot = Shot(history, recap, pack, index, rtl)
                    val bitmap = capture()
                    val print = fingerprint(bitmap)
                    if (print.chunked(6).toSet().size <= 1) faults += "$name is blank"
                    if (index == 0) {
                        shot = null
                        rule.waitForIdle()
                        shot = Shot(history, recap, pack, index, rtl)
                        // Not pixel for pixel: the emulator's graphics may round an edge differently.
                        val apart = distance(print, fingerprint(capture()))
                        if (apart > REPEAT_TOLERANCE) faults += "$name drew differently the second time (by $apart)"
                    }
                    made.append(name).append(' ').append(print).append('\n')
                    if (compare) {
                        val was = golden[name]
                        if (was == null || distance(was, print) > TOLERANCE) changed += name
                    }
                    thumbs += Bitmap.createScaledBitmap(bitmap, THUMB_W, THUMB_H, true)
                }
                if (thumbs.isNotEmpty()) save(File(files, "sheet-recap-$history-${pack.id}.png"), sheet(thumbs))
            }
        }
        File(files, "recap-snapshots.txt").writeText(made.toString())
        assertTrue("cards were drawn", made.isNotEmpty())
        assertEquals(faults.joinToString("\n"), 0, faults.size)
        assertEquals("cards that no longer match their fingerprint:\n" + changed.joinToString("\n"), 0, changed.size)
    }

    @androidx.compose.runtime.Composable
    private fun Card(s: Shot) {
        val theme = RecapTheme(s.pack, PackColours(s.pack, s.recap.palette), fallback = false)
        val beat = s.recap.story[s.index]
        val env = CardEnv(
            recap = s.recap, theme = theme, ground = theme.ground(beat), beat = beat, index = s.index, count = s.recap.story.size,
            number = s.index, still = true, reveal = true, hideNames = false, names = RecapText.names(s.recap), forExport = false,
            countedThrough = "31 December", storySeconds = 90, profileName = "Alex",
        )
        EncoreTheme(dark = true) {
            // One density everywhere, so a card is the same pixels on every screen.
            CompositionLocalProvider(
                LocalDensity provides Density(DENSITY, 1f),
                LocalLayoutDirection provides if (s.rtl) LayoutDirection.Rtl else LayoutDirection.Ltr,
            ) {
                Box(Modifier.requiredSize(CARD_W.dp, CARD_H.dp).testTag(TAG)) {
                    Canvas(Modifier.fillMaxSize()) { drawGround(env.theme, env.ground, beat.shapeSeed, 0.5f, 0f) }
                    DesignScale(CARD_W.toFloat()) { BeatCard(env, PaddingValues(0.dp), closer = null) }
                }
            }
        }
    }

    private fun capture(): Bitmap {
        rule.waitForIdle()
        // Two frames, so the picture is of this card and not still of the one before.
        rule.mainClock.advanceTimeByFrame()
        rule.mainClock.advanceTimeByFrame()
        rule.waitForIdle()
        return rule.onNodeWithTag(TAG).captureToImage().asAndroidBitmap().copy(Bitmap.Config.ARGB_8888, false)
    }

    private fun histories(): List<Triple<String, Recap, Boolean>> {
        val golden = listOf("heavy", "light", "very-new", "so-far", "cleared").map { name ->
            val json = requireNotNull(asset("recap/$name.expected.json")) { "no golden $name" }
            Triple(name, parseRecap(json), false)
        }
        val heavy = asset("recap/heavy.expected.json")!!
        // The card kinds no golden history picks, in the heavy history's pack and colours.
        val rotating = JSONObject(heavy).put("beats", JSONArray(requireNotNull(asset("recap-rotating.json")))).toString()
        fun made(name: String, rtl: Boolean = false, base: String = heavy, change: (String, Any) -> Any) =
            Triple(name, parseRecap(walk(JSONObject(base), "", change).toString()), rtl)
        fun names(name: String, rtl: Boolean = false, base: String = heavy, other: (String) -> String) =
            made(name, rtl, base) { key, value -> if (key in NAME_KEYS && value is String) other(value) else value }
        val long = " and the Exceedingly Long Name That Goes On Past Every Edge of the Card Without Stopping"
        val arabic = "أغنية الليل الطويلة שיר ארוך מאוד"
        return golden + listOf(
            names("long-names") { it + long },
            names("one-artist") { "Only One" },
            names("non-latin") { "夜に駆ける・ただ君に晴れ เพลงรัก संगीत 한국어" },
            names("rtl-names", rtl = true) { arabic },
            names("rotating", base = rotating) { it },
            names("rotating-long-names", base = rotating) { it + long },
            names("rotating-rtl", rtl = true, base = rotating) { arabic },
            made("huge") { key, value ->
                when {
                    key == "plays" && value is Number -> 100_000
                    key == "artists" && value is Number -> 5_000
                    key == "minutes" && value is Number -> 525_600
                    else -> value
                }
            },
            made("light-art") { _, value -> if (value is String && HEX.matches(value)) "#fefdf8" else value },
            made("dark-art") { _, value -> if (value is String && HEX.matches(value)) "#030204" else value },
        )
    }

    /** [value] with every leaf passed through [change], which is told the key it sits under. */
    private fun walk(value: Any, key: String, change: (String, Any) -> Any): Any = when (value) {
        is JSONObject -> JSONObject().also { out -> value.keys().forEach { k -> out.put(k, walk(value.get(k), k, change)) } }
        is JSONArray -> JSONArray().also { out -> for (i in 0 until value.length()) out.put(walk(value.get(i), key, change)) }
        else -> change(key, value)
    }

    /** The card shrunk to a 6 by 10 grid, as RRGGBB for each cell. */
    private fun fingerprint(bitmap: Bitmap): String {
        val small = Bitmap.createScaledBitmap(Bitmap.createScaledBitmap(bitmap, GRID_W * 8, GRID_H * 8, true), GRID_W, GRID_H, true)
        return buildString {
            for (y in 0 until GRID_H) for (x in 0 until GRID_W) append("%06x".format(small.getPixel(x, y) and 0xFFFFFF))
        }
    }

    /** The mean difference of two fingerprints, per colour channel (0 to 255). */
    private fun distance(a: String, b: String): Double {
        if (a.length != b.length) return Double.MAX_VALUE
        val channels = a.chunked(2).zip(b.chunked(2))
        return channels.sumOf { (x, y) -> abs(x.toInt(16) - y.toInt(16)) }.toDouble() / channels.size
    }

    private fun sheet(thumbs: List<Bitmap>): Bitmap {
        val columns = minOf(SHEET_COLUMNS, thumbs.size)
        val rows = (thumbs.size + columns - 1) / columns
        val out = Bitmap.createBitmap(columns * THUMB_W, rows * THUMB_H, Bitmap.Config.ARGB_8888)
        val canvas = AndroidCanvas(out)
        thumbs.forEachIndexed { i, t -> canvas.drawBitmap(t, (i % columns * THUMB_W).toFloat(), (i / columns * THUMB_H).toFloat(), null) }
        return out
    }

    private fun save(file: File, bitmap: Bitmap) {
        file.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }

    private companion object {
        const val TAG = "card"
        const val CARD_W = 360
        const val CARD_H = 640
        const val DENSITY = 2f
        const val GRID_W = 6
        const val GRID_H = 10
        const val THUMB_W = 180
        const val THUMB_H = 320
        const val SHEET_COLUMNS = 6
        const val GOLDEN_API = 36
        const val TOLERANCE = 2.0
        const val REPEAT_TOLERANCE = 1.0
        val NAME_KEYS = setOf("title", "artist", "name", "album", "albumTitle", "albumArtist")
        val HEX = Regex("#[0-9a-fA-F]{6}")
    }
}
