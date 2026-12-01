package uk.gcartee.encore.app

import android.graphics.Bitmap
import android.graphics.Canvas as AndroidCanvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.os.Build
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.asImageBitmap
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
import uk.gcartee.encore.app.recap.Recap
import uk.gcartee.encore.app.recap.RecapPage
import uk.gcartee.encore.app.recap.RecapPages
import uk.gcartee.encore.app.recap.SharePictureKind
import uk.gcartee.encore.app.recap.SnippetState
import uk.gcartee.encore.app.recap.parseRecap
import uk.gcartee.encore.app.ui.recap.CapturePicture
import uk.gcartee.encore.app.ui.recap.PICTURE_H
import uk.gcartee.encore.app.ui.recap.PICTURE_W
import uk.gcartee.encore.app.ui.recap.RecapActions
import uk.gcartee.encore.app.ui.recap.RecapLibrary
import uk.gcartee.encore.app.ui.recap.RecapPictures
import uk.gcartee.encore.app.ui.recap.RecapRole
import uk.gcartee.encore.app.ui.recap.RecapScreen
import uk.gcartee.encore.app.ui.recap.RecapStatus
import uk.gcartee.encore.app.ui.recap.RecapTrack
import uk.gcartee.encore.app.ui.recap.RecapView
import uk.gcartee.encore.app.ui.recap.SharePicture
import uk.gcartee.encore.app.ui.recap.seedOf
import uk.gcartee.encore.app.ui.theme.EncoreTheme
import uk.gcartee.encore.app.ui.tv.LocalTv

/**
 * Plan section 24, snapshot tests of the recap on the extreme histories: every screen of the
 * core's golden histories and of harsher ones made from the heaviest (long names, non-Latin
 * and right-to-left names, one artist and album, huge numbers, very light and very dark art,
 * no art at all, 200 % text), as a phone, a tablet and a TV, with invented pictures.
 *
 * Each screen must draw, must not be blank and must draw the same twice. On API 36 it is also
 * compared with the fingerprint in androidTest/assets/recap-snapshots.txt, a coarse grid of
 * its colours (when that file is there). The fingerprints of this run, a contact sheet per
 * history and form, and full pictures of the main history's screens are left in the app's
 * files for android/ci/device-check.sh to collect; to accept a new look, copy the run's
 * recap-snapshots.txt over the asset.
 */
@OptIn(ExperimentalTestApi::class)
@RunWith(AndroidJUnit4::class)
class RecapSnapshotTest {
    @get:Rule
    val rule = createComposeRule()

    private val instrumentation = InstrumentationRegistry.getInstrumentation()

    /** A window: its size in dp and the density it is drawn at, so it fits any emulator's screen. */
    private enum class Form(val id: String, val w: Int, val h: Int, val density: Float) {
        PHONE("phone", 360, 740, 2f),
        TABLET("tablet", 1280, 800, 0.84f),
        TV("tv", 960, 540, 1.1f),
        UPRIGHT("tablet-upright", 800, 1280, 1.1f),
    }

    private data class History(
        val name: String,
        val view: RecapView,
        val forms: List<Form> = listOf(Form.PHONE),
        val rtl: Boolean = false,
        val textScale: Float = 1f,
    )

    private data class Shot(val history: History, val form: Form, val index: Int)

    private fun asset(name: String): String? =
        runCatching { instrumentation.context.assets.open(name).bufferedReader().use { it.readText() } }.getOrNull()

    @Test
    fun everyScreenOnTheExtremeHistories() {
        var shot by mutableStateOf<Shot?>(null)
        var picture by mutableStateOf<Pair<RecapView, SharePictureKind>?>(null)
        var saving by mutableStateOf<RecapView?>(null)
        var saved by mutableStateOf<Bitmap?>(null)
        rule.setContent {
            shot?.let { s -> key(s) { Screen(s) } }
            picture?.let { p -> key(p) { Picture(p.first, p.second) } }
            saving?.let { v -> EncoreTheme(dark = true) { CapturePicture(v, SharePictureKind.ARTIST) { saved = it } } }
        }
        val golden = asset("recap-snapshots.txt")?.lineSequence()?.filter { it.isNotBlank() }
            ?.associate { it.substringBefore(' ') to it.substringAfter(' ') }.orEmpty()
        val compare = Build.VERSION.SDK_INT == GOLDEN_API && golden.isNotEmpty()
        val made = StringBuilder()
        val changed = mutableListOf<String>()
        val faults = mutableListOf<String>()
        val files = instrumentation.targetContext.filesDir
        val histories = histories()

        for (history in histories) {
            for (form in history.forms) {
                val thumbs = mutableListOf<Bitmap>()
                history.view.pages.forEachIndexed { index, page ->
                    val kind = page::class.simpleName.orEmpty().lowercase()
                    val name = "${history.name}/${form.id}/$index-$kind"
                    shot = Shot(history, form, index)
                    val bitmap = capture()
                    val print = fingerprint(bitmap, form)
                    if (print.chunked(6).toSet().size <= 1) faults += "$name is blank"
                    if (index == 0) {
                        shot = null
                        rule.waitForIdle()
                        shot = Shot(history, form, index)
                        // Not pixel for pixel: the emulator's graphics may round an edge differently.
                        val apart = distance(print, fingerprint(capture(), form))
                        if (apart > REPEAT_TOLERANCE) faults += "$name drew differently the second time (by $apart)"
                    }
                    made.append(name).append(' ').append(print).append('\n')
                    if (compare) {
                        val was = golden[name]
                        if (was == null || distance(was, print) > TOLERANCE) changed += name
                    }
                    if (history.name == MAIN) save(File(files, "sheet-recapshot-${form.id}-${index + 1}-$kind.png"), bitmap)
                    thumbs += Bitmap.createScaledBitmap(bitmap, bitmap.width / 2, bitmap.height / 2, true)
                }
                if (thumbs.isNotEmpty()) save(File(files, "sheet-recap-${history.name}-${form.id}.png"), sheet(thumbs, form))
            }
        }
        // The share pictures themselves, as they are saved.
        shot = null
        val main = histories.first { it.name == MAIN }.view
        for (k in SharePictureKind.entries) {
            picture = main to k
            save(File(files, "sheet-recapshot-picture-${k.name.lowercase()}.png"), capture())
        }
        File(files, "recap-snapshots.txt").writeText(made.toString())
        // The way Share and Save make a picture: drawn off screen at its full size.
        picture = null
        rule.waitForIdle()
        saving = main
        rule.waitUntil(CAPTURE_TIMEOUT) { saved != null }
        val full = requireNotNull(saved).copy(Bitmap.Config.ARGB_8888, false)
        assertEquals(1080 to 1920, full.width to full.height)
        if (fingerprint(full, Form.PHONE).chunked(6).toSet().size <= 1) faults += "the saved picture is blank"
        save(File(files, "sheet-recapshot-saved.png"), Bitmap.createScaledBitmap(full, 540, 960, true))
        assertTrue("screens were drawn", made.isNotEmpty())
        assertEquals(faults.joinToString("\n"), 0, faults.size)
        assertEquals("screens that no longer match their fingerprint:\n" + changed.joinToString("\n"), 0, changed.size)
    }

    @androidx.compose.runtime.Composable
    private fun Screen(s: Shot) {
        val view = s.history.view
        val page = view.pages[s.index]
        val tv = s.form == Form.TV
        val hearing = when (page) {
            is RecapPage.Artist -> view.library.artistSong?.key
            is RecapPage.Songs -> page.top.first().key
            else -> null
        }
        val status = RecapStatus(still = true, tv = tv, hearing = hearing, sound = SnippetState.PLAYING)
        EncoreTheme(dark = true) {
            // One density everywhere, so a screen is the same pixels on every device.
            CompositionLocalProvider(
                LocalDensity provides Density(s.form.density, s.history.textScale),
                LocalLayoutDirection provides if (s.history.rtl) LayoutDirection.Rtl else LayoutDirection.Ltr,
                LocalTv provides tv,
            ) {
                Box(Modifier.requiredSize(s.form.w.dp, s.form.h.dp).testTag(TAG)) {
                    RecapScreen(
                        view = view,
                        index = s.index,
                        status = status,
                        actions = RecapActions(),
                        progress = { 0.6f },
                        snippetProgress = { 0.45f },
                        insets = if (s.form == Form.PHONE) PaddingValues(top = 28.dp, bottom = 16.dp) else PaddingValues(top = 24.dp, bottom = 12.dp),
                    )
                }
            }
        }
    }

    @androidx.compose.runtime.Composable
    private fun Picture(view: RecapView, kind: SharePictureKind) {
        EncoreTheme(dark = true) {
            CompositionLocalProvider(LocalDensity provides Density(PICTURE_DENSITY, 1f)) {
                Box(Modifier.requiredSize(PICTURE_W.dp, PICTURE_H.dp).testTag(TAG)) {
                    SharePicture(view, kind, Modifier.requiredSize(PICTURE_W.dp, PICTURE_H.dp))
                }
            }
        }
    }

    private fun capture(): Bitmap {
        rule.waitForIdle()
        // Two frames, so the picture is of this screen and not still of the one before.
        rule.mainClock.advanceTimeByFrame()
        rule.mainClock.advanceTimeByFrame()
        rule.waitForIdle()
        return rule.onNodeWithTag(TAG).captureToImage().asAndroidBitmap().copy(Bitmap.Config.ARGB_8888, false)
    }

    // --- Histories --------------------------------------------------------------------------

    private enum class Art { OWN, NONE, LIGHT, DARK }

    /** [recap] with a library that has every song, and invented pictures. */
    private fun view(recap: Recap, art: Art = Art.OWN, covers: Int = 5): RecapView {
        val bare = RecapView(recap, countedThrough = "Dec 31")
        val closer = bare.pages.filterIsInstance<RecapPage.Playlist>().firstOrNull()?.closer
        val top = bare.pages.filterIsInstance<RecapPage.Songs>().firstOrNull()?.top.orEmpty()
        val known = (top + recap.detail?.topSongs.orEmpty()).associateBy { it.key }
        val keys = (top.map { it.key } + closer?.songKeys.orEmpty()).distinct()
        val tracks = keys.mapIndexedNotNull { i, k ->
            known[k]?.let { k to RecapTrack(k, if (art == Art.NONE) null else i + 1L, it.title, it.artist) }
        }.toMap()
        val library = RecapLibrary(
            songs = tracks,
            playlist = closer?.songKeys.orEmpty().mapNotNull { tracks[it] },
            artistSong = tracks.values.firstOrNull(),
            albumId = 1L,
            albumSongs = listOf(1L, 2L),
            coverAlbums = (1L..covers).toList(),
            ready = true,
        )
        if (art == Art.NONE) return bare.with(library, RecapPictures(ready = true))
        fun picture(i: Int): ImageBitmap = when (art) {
            Art.LIGHT -> once("light") { flat(0xFFFEFDF8.toInt(), 0xFFF4F1E8.toInt()) }
            Art.DARK -> once("dark") { flat(0xFF030204.toInt(), 0xFF0A070C.toInt()) }
            else -> once("own${i % 5}") { invented(i) }
        }
        val portrait = if (art == Art.OWN) once("portrait") { portrait() } else picture(0)
        val album = picture(4)
        val first = picture(0)
        val songs = keys.mapIndexed { i, k -> k to picture(i % minOf(covers, 4)) }.toMap()
        val seeds = listOfNotNull(
            seedOf(portrait)?.let { RecapRole.ARTIST to it },
            seedOf(first)?.let { RecapRole.SONGS to it },
            seedOf(first)?.let { RecapRole.PLAYLIST to it },
            seedOf(album)?.let { RecapRole.ALBUM to it },
        ).toMap()
        val shown = List(covers) { picture(it) }
        return bare.with(library, RecapPictures(portrait, album, songs, shown, seeds, ready = true))
    }

    private fun histories(): List<History> {
        val heavy = requireNotNull(asset("recap/heavy.expected.json")) { "no golden heavy" }
        fun golden(name: String) = parseRecap(requireNotNull(asset("recap/$name.expected.json")) { "no golden $name" })
        fun made(change: (String, Any) -> Any) = parseRecap(walk(JSONObject(heavy), "", change).toString())
        fun names(other: (String) -> String) = made { key, value -> if (key in NAME_KEYS && value is String) other(value) else value }
        // Invented names that read like names, for the pictures to be judged by.
        val readable = made { key, value ->
            when {
                key in NAME_KEYS && value is String -> INVENTED[value] ?: value
                key == "playThroughs" -> 14
                else -> value
            }
        }
        val long = " and the Exceedingly Long Name That Goes On Past Every Edge Without Stopping"
        val arabic = "أغنية الليل الطويلة שיר ארוך מאוד"
        val mixed = "夜に駆ける・ただ君に晴れ เพลงรัก संगीत 한국어"
        val few = JSONObject(walk(JSONObject(heavy), "") { _, v -> v }.toString()).also { doc ->
            val beats = doc.getJSONArray("beats")
            for (i in 0 until beats.length()) {
                val data = beats.getJSONObject(i).getJSONObject("data")
                data.optJSONArray("top")?.let { top -> data.put("top", JSONArray().put(top.get(0))) }
                data.optJSONArray("songKeys")?.let { songKeys ->
                    data.put("songKeys", JSONArray().put(songKeys.get(0)))
                    data.put("count", 1)
                    data.put("durationKnown", 1)
                    data.put("durationMs", 212_000)
                }
                if (data.optString("type") == "topAlbum") data.put("playThroughs", JSONObject.NULL)
            }
        }
        val month = JSONObject(heavy).put("month", 11).put("kind", "short").also { doc ->
            val beats = doc.getJSONArray("beats")
            val kept = JSONArray()
            for (i in 0 until beats.length()) {
                val b = beats.getJSONObject(i)
                if (b.getString("id") in setOf("minutes", "topSong", "topArtist", "topAlbum")) kept.put(b)
            }
            doc.put("beats", kept)
        }
        val every = listOf(Form.PHONE, Form.TABLET)
        return listOf(
            History(MAIN, view(readable), listOf(Form.PHONE, Form.TABLET, Form.TV)),
            History("golden-light", view(golden("light")), every),
            History("golden-so-far", view(golden("so-far"))),
            History("golden-cleared", view(golden("cleared"))),
            History("month", view(parseRecap(month.toString()))),
            History("few", view(parseRecap(few.toString()), covers = 1)),
            History("no-art", view(readable, Art.NONE), every),
            History("light-art", view(readable, Art.LIGHT)),
            History("dark-art", view(readable, Art.DARK)),
            History("long-names", view(names { (INVENTED[it] ?: it) + long }), every),
            History("non-latin", view(names { mixed })),
            History("rtl-names", view(names { arabic }), every, rtl = true),
            // A tablet held upright: one column, larger.
            History("upright", view(readable), listOf(Form.UPRIGHT)),
            History(
                "huge",
                view(
                    made { key, value ->
                        when {
                            key == "plays" && value is Number -> 100_000
                            key == "minutes" && value is Number -> 525_600
                            key == "playThroughs" && value is Number -> 12_345
                            else -> value
                        }
                    },
                ),
            ),
            History("large-text", view(readable), textScale = 2f),
            History("large-text-rtl", view(names { arabic }), rtl = true, textScale = 2f),
        ).also { all -> all.forEach { assertTrue("${it.name} has screens", RecapPages.of(it.view.recap).isNotEmpty()) } }
    }

    /** [value] with every leaf passed through [change], which is told the key it sits under. */
    private fun walk(value: Any, key: String, change: (String, Any) -> Any): Any = when (value) {
        is JSONObject -> JSONObject().also { out -> value.keys().forEach { k -> out.put(k, walk(value.get(k), k, change)) } }
        is JSONArray -> JSONArray().also { out -> for (i in 0 until value.length()) out.put(walk(value.get(i), key, change)) }
        else -> change(key, value)
    }

    // --- Invented pictures -------------------------------------------------------------------

    /** Each picture once, shared by the histories: the test's memory is small. */
    private val pictures = HashMap<String, ImageBitmap>()

    private fun once(name: String, make: () -> ImageBitmap): ImageBitmap = pictures.getOrPut(name, make)

    private fun drawn(draw: (AndroidCanvas, Paint, Float) -> Unit): ImageBitmap {
        val bitmap = Bitmap.createBitmap(ART_PX, ART_PX, Bitmap.Config.ARGB_8888)
        draw(AndroidCanvas(bitmap), Paint(Paint.ANTI_ALIAS_FLAG), ART_PX / 342f)
        return bitmap.asImageBitmap()
    }

    private fun flat(ground: Int, shape: Int) = drawn { c, p, s ->
        c.drawColor(ground)
        p.color = shape
        c.drawCircle(200 * s, 150 * s, 90 * s, p)
    }

    /** Five covers in the manner of the approved screens: suns, balls, peaks and arches. */
    private fun invented(i: Int): ImageBitmap = drawn { c, p, s ->
        fun colour(hex: Long) {
            p.color = hex.toInt()
        }
        fun ground(hex: Long) = c.drawColor(hex.toInt())
        fun path(build: Path.() -> Unit) = c.drawPath(Path().apply(build), p)
        when (i % 5) {
            0 -> {
                ground(0xFFFF8A5C)
                colour(0xFFFFD27A)
                c.drawCircle(240 * s, 100 * s, 130 * s, p)
                colour(0xFFB93E63)
                path { moveTo(0f, 260 * s); quadTo(150 * s, 150 * s, 342 * s, 250 * s); lineTo(342 * s, 342 * s); lineTo(0f, 342 * s); close() }
            }
            1 -> {
                ground(0xFF1F6F78)
                colour(0xFF4FD1A5)
                c.drawCircle(120 * s, 222 * s, 125 * s, p)
                colour(0xFF0F3A47)
                c.drawCircle(120 * s, 222 * s, 44 * s, p)
            }
            2 -> {
                ground(0xFF3A2F8F)
                colour(0xFF7D6CFF)
                path { moveTo(-12 * s, 342 * s); lineTo(172 * s, 46 * s); lineTo(362 * s, 342 * s); close() }
                colour(0xFFFFE08A)
                c.drawCircle(172 * s, 218 * s, 45 * s, p)
            }
            3 -> {
                ground(0xFFE9507A)
                colour(0xFF2B1741)
                c.drawRoundRect(RectF(84 * s, 96 * s, 262 * s, 340 * s), 89 * s, 89 * s, p)
                colour(0xFFFFB3C7)
                c.drawCircle(172 * s, 190 * s, 40 * s, p)
            }
            else -> {
                ground(0xFF0F4C5C)
                colour(0xFFE36414)
                path { moveTo(0f, 110 * s); cubicTo(95 * s, 30 * s, 232 * s, 232 * s, 342 * s, 132 * s); lineTo(342 * s, 342 * s); lineTo(0f, 342 * s); close() }
                colour(0xFFFB8B24)
                path { moveTo(0f, 226 * s); cubicTo(118 * s, 164 * s, 204 * s, 330 * s, 342 * s, 248 * s); lineTo(342 * s, 342 * s); lineTo(0f, 342 * s); close() }
                colour(0xFFFFE08A)
                c.drawCircle(250 * s, 86 * s, 48 * s, p)
            }
        }
    }

    /** A stand-in for an artist's photo: a figure before a sun. */
    private fun portrait(): ImageBitmap = drawn { c, p, s ->
        c.drawColor(0xFF2F7F8F.toInt())
        p.color = 0xFFF0A868.toInt()
        c.drawCircle(260 * s, 90 * s, 140 * s, p)
        p.color = 0xFF1B2A41.toInt()
        c.drawCircle(171 * s, 150 * s, 70 * s, p)
        c.drawPath(
            Path().apply {
                moveTo(55 * s, 342 * s)
                cubicTo(70 * s, 250 * s, 115 * s, 218 * s, 171 * s, 218 * s)
                cubicTo(227 * s, 218 * s, 272 * s, 250 * s, 290 * s, 342 * s)
                close()
            },
            p,
        )
    }

    // --- Comparing ----------------------------------------------------------------------------

    /** The screen shrunk to a small grid, as RRGGBB for each cell. */
    private fun fingerprint(bitmap: Bitmap, form: Form): String {
        val w = if (form.w < form.h) GRID_SHORT else GRID_LONG
        val h = if (form.w < form.h) GRID_LONG else GRID_SHORT
        val small = Bitmap.createScaledBitmap(Bitmap.createScaledBitmap(bitmap, w * 8, h * 8, true), w, h, true)
        return buildString {
            for (y in 0 until h) for (x in 0 until w) append("%06x".format(small.getPixel(x, y) and 0xFFFFFF))
        }
    }

    /** The mean difference of two fingerprints, per colour channel (0 to 255). */
    private fun distance(a: String, b: String): Double {
        if (a.length != b.length) return Double.MAX_VALUE
        val channels = a.chunked(2).zip(b.chunked(2))
        return channels.sumOf { (x, y) -> abs(x.toInt(16) - y.toInt(16)) }.toDouble() / channels.size
    }

    /** The screens side by side, with a gap between. */
    private fun sheet(thumbs: List<Bitmap>, form: Form): Bitmap {
        val columns = if (form.w < form.h) thumbs.size else minOf(2, thumbs.size)
        val rows = (thumbs.size + columns - 1) / columns
        val w = thumbs.first().width
        val h = thumbs.first().height
        val out = Bitmap.createBitmap(columns * (w + GAP) - GAP, rows * (h + GAP) - GAP, Bitmap.Config.ARGB_8888)
        val canvas = AndroidCanvas(out)
        canvas.drawColor(android.graphics.Color.WHITE)
        thumbs.forEachIndexed { i, t -> canvas.drawBitmap(t, (i % columns * (w + GAP)).toFloat(), (i / columns * (h + GAP)).toFloat(), null) }
        return out
    }

    private fun save(file: File, bitmap: Bitmap) {
        file.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }

    private companion object {
        const val TAG = "recap"
        const val MAIN = "art"
        const val GRID_SHORT = 8
        const val GRID_LONG = 12
        const val GAP = 12
        const val ART_PX = 684
        const val PICTURE_DENSITY = 2f
        const val GOLDEN_API = 36
        const val CAPTURE_TIMEOUT = 15_000L
        const val TOLERANCE = 2.0
        const val REPEAT_TOLERANCE = 1.0
        val NAME_KEYS = setOf("title", "artist", "name", "album", "albumTitle", "albumArtist")
        /** The golden history's made-up words, as made-up names that read like names. */
        val INVENTED = mapOf(
            "Klonugu Rumaepir" to "Mara Quill",
            "Raedonos" to "The Tin Lanterns",
            "Gupas Stonynas" to "Orchard Relay",
            "Staefund" to "Small Weather",
            "Drurebous Vromaend Klenilour" to "Low Water",
            "Depepi Rivribru" to "Paper Harbour",
            "Drimou Rufaeri Fedralal" to "Night Greenhouse",
            "Zelirex" to "Salt and Wire",
            "Duraebund Vrodix Kybaekaex" to "A Map of the Evening",
        )
    }
}
