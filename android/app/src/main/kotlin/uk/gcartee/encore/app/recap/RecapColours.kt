package uk.gcartee.encore.app.recap

import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cbrt
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import uk.gcartee.encore.tokens.EncoreTokens.Recap.Variation

/** Colour arithmetic on opaque ARGB ints, plain Kotlin so the contrast rules are tested. */
object RecapColour {
    /** Board 40, item 9: text passes a 4.5:1 contrast check. */
    const val MIN_CONTRAST: Double = Variation.textContrastMin

    const val WHITE: Int = 0xFFFFFFFF.toInt()

    fun hex(s: String?): Int? {
        val t = s?.trim()?.removePrefix("#") ?: return null
        if (t.length != 6) return null
        val v = t.toLongOrNull(16) ?: return null
        return (0xFF000000L or v).toInt()
    }

    fun red(c: Int) = (c shr 16) and 0xFF
    fun green(c: Int) = (c shr 8) and 0xFF
    fun blue(c: Int) = c and 0xFF
    fun rgb(r: Int, g: Int, b: Int): Int = (0xFF shl 24) or (r.coerceIn(0, 255) shl 16) or (g.coerceIn(0, 255) shl 8) or b.coerceIn(0, 255)

    /** An sRGB channel (0 to 255) in linear light. */
    internal fun linear(v: Int): Double {
        val s = v / 255.0
        return if (s <= 0.04045) s / 12.92 else ((s + 0.055) / 1.055).pow(2.4)
    }

    /** WCAG relative luminance. */
    fun luminance(c: Int): Double = 0.2126 * linear(red(c)) + 0.7152 * linear(green(c)) + 0.0722 * linear(blue(c))

    /** WCAG contrast ratio, 1 to 21. */
    fun contrast(a: Int, b: Int): Double {
        val la = luminance(a)
        val lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /** Hue (0 to 360), saturation and lightness (0 to 1). */
    fun hsl(c: Int): FloatArray {
        val r = red(c) / 255f
        val g = green(c) / 255f
        val b = blue(c) / 255f
        val mx = max(r, max(g, b))
        val mn = min(r, min(g, b))
        val l = (mx + mn) / 2f
        if (mx == mn) return floatArrayOf(0f, 0f, l)
        val d = mx - mn
        val s = if (l > 0.5f) d / (2f - mx - mn) else d / (mx + mn)
        val h = when (mx) {
            r -> ((g - b) / d + (if (g < b) 6f else 0f))
            g -> ((b - r) / d + 2f)
            else -> ((r - g) / d + 4f)
        } * 60f
        return floatArrayOf(h, s, l)
    }

    fun fromHsl(h: Float, s: Float, l: Float): Int {
        val ss = s.coerceIn(0f, 1f)
        val ll = l.coerceIn(0f, 1f)
        val c = (1f - abs(2f * ll - 1f)) * ss
        val hp = ((h % 360f) + 360f) % 360f / 60f
        val x = c * (1f - abs(hp % 2f - 1f))
        val (r1, g1, b1) = when {
            hp < 1f -> Triple(c, x, 0f)
            hp < 2f -> Triple(x, c, 0f)
            hp < 3f -> Triple(0f, c, x)
            hp < 4f -> Triple(0f, x, c)
            hp < 5f -> Triple(x, 0f, c)
            else -> Triple(c, 0f, x)
        }
        val m = ll - c / 2f
        return rgb(((r1 + m) * 255f + 0.5f).toInt(), ((g1 + m) * 255f + 0.5f).toInt(), ((b1 + m) * 255f + 0.5f).toInt())
    }

    /**
     * [c] darkened until white text reads on it (the Recap widget's ground), keeping its hue;
     * null when it would have to pass [limit] of lightness to get there.
     */
    fun darkForWhite(c: Int, limit: Float = 0.04f): Int? {
        val h = hsl(c)
        var l = h[2]
        while (true) {
            val x = fromHsl(h[0], h[1], l)
            if (contrast(x, WHITE) >= MIN_CONTRAST) return x
            l -= 0.01f
            if (l < limit) return null
        }
    }
}

/**
 * A colour as CIELAB lightness ("tone", 0 to 100), chroma and hue. The tone fixes the
 * relative luminance, so two tones far enough apart have a readable contrast whatever the
 * hue: the recap's roles are picked by tone, as Material's tonal palettes are.
 */
object RecapLab {
    private const val XN = 0.95047
    private const val ZN = 1.08883
    private const val E = 216.0 / 24389.0
    private const val K = 24389.0 / 27.0

    /** Tone, chroma and hue (0 to 360) of [c]. */
    fun of(c: Int): DoubleArray {
        val r = RecapColour.linear(RecapColour.red(c))
        val g = RecapColour.linear(RecapColour.green(c))
        val b = RecapColour.linear(RecapColour.blue(c))
        fun f(t: Double) = if (t > E) cbrt(t) else (K * t + 16.0) / 116.0
        val x = f((0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / XN)
        val y = f(0.2126729 * r + 0.7151522 * g + 0.0721750 * b)
        val z = f((0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / ZN)
        val aa = 500.0 * (x - y)
        val bb = 200.0 * (y - z)
        val hue = Math.toDegrees(atan2(bb, aa))
        return doubleArrayOf(116.0 * y - 16.0, hypot(aa, bb), (hue + 360.0) % 360.0)
    }

    /**
     * The colour of [tone] and [hue] with [chroma], or with as much of it as the screen can
     * show: the chroma gives way, the tone and hue stay.
     */
    fun colour(tone: Double, chroma: Double, hue: Double): Int {
        var low = 0.0
        var high = chroma.coerceAtLeast(0.0)
        solve(tone, high, hue)?.let { return it }
        repeat(20) {
            val mid = (low + high) / 2
            if (solve(tone, mid, hue) != null) low = mid else high = mid
        }
        return solve(tone, low, hue) ?: grey(tone)
    }

    private fun grey(tone: Double): Int {
        val v = encode(lightness(tone))
        return RecapColour.rgb(v, v, v)
    }

    private fun lightness(tone: Double): Double {
        val t = tone.coerceIn(0.0, 100.0)
        return if (t > K * E) ((t + 16.0) / 116.0).pow(3) else t / K
    }

    private fun encode(linear: Double): Int {
        val v = linear.coerceIn(0.0, 1.0)
        val s = if (v <= 0.0031308) v * 12.92 else 1.055 * v.pow(1.0 / 2.4) - 0.055
        return (s * 255.0 + 0.5).toInt()
    }

    /** Null when the colour lies outside sRGB. */
    private fun solve(tone: Double, chroma: Double, hue: Double): Int? {
        val a = chroma * cos(Math.toRadians(hue))
        val b = chroma * sin(Math.toRadians(hue))
        val fy = (tone + 16.0) / 116.0
        val fx = fy + a / 500.0
        val fz = fy - b / 200.0
        fun inverse(f: Double) = if (f * f * f > E) f * f * f else (116.0 * f - 16.0) / K
        val x = inverse(fx) * XN
        val y = lightness(tone)
        val z = inverse(fz) * ZN
        val r = 3.2404542 * x - 1.5371385 * y - 0.4985314 * z
        val g = -0.9692660 * x + 1.8760108 * y + 0.0415560 * z
        val bl = 0.0556434 * x - 0.2040259 * y + 1.0572252 * z
        val range = -0.0008..1.0008
        if (r !in range || g !in range || bl !in range) return null
        return RecapColour.rgb(encode(r), encode(g), encode(bl))
    }
}

/** A picture's leading colour, and a second one well away from it when there is one. */
data class RecapSeed(val main: Int, val second: Int? = null) {
    companion object {
        private const val BINS = 24
        private const val GREY_CHROMA = 8.0
        /** Past this chroma a pixel counts no more, so a wide ground can outweigh a vivid detail. */
        private const val WEIGHT_CHROMA_MAX = 30.0
        /** Under this share of coloured pixels a picture counts as black and white. */
        private const val COLOURED_SHARE = 0.03
        /** The second colour is at least this many bins (60 degrees) from the first. */
        private const val APART = 4
        private const val SECOND_SHARE = 0.15

        /**
         * The colour a picture leads with: its coloured pixels gathered by hue and weighted
         * by how coloured they are (up to a limit), so area counts and greys do not. A
         * picture with next to no colour gives its average (a neutral palette).
         * [pixels] are ARGB, best a small copy of the picture; null when there are none.
         */
        fun of(pixels: IntArray): RecapSeed? {
            if (pixels.isEmpty()) return null
            val weight = DoubleArray(BINS)
            val sums = Array(BINS) { DoubleArray(3) }
            val all = DoubleArray(3)
            var coloured = 0
            for (p in pixels) {
                val (tone, chroma, hue) = RecapLab.of(p)
                all[0] += RecapColour.red(p).toDouble()
                all[1] += RecapColour.green(p).toDouble()
                all[2] += RecapColour.blue(p).toDouble()
                if (chroma < GREY_CHROMA || tone < 8.0 || tone > 96.0) continue
                coloured++
                val bin = (hue / 360.0 * BINS).toInt().coerceIn(0, BINS - 1)
                val counts = min(chroma, WEIGHT_CHROMA_MAX)
                weight[bin] += counts
                sums[bin][0] += RecapColour.red(p) * counts
                sums[bin][1] += RecapColour.green(p) * counts
                sums[bin][2] += RecapColour.blue(p) * counts
            }
            if (coloured < pixels.size * COLOURED_SHARE) {
                return RecapSeed(RecapColour.rgb((all[0] / pixels.size).toInt(), (all[1] / pixels.size).toInt(), (all[2] / pixels.size).toInt()))
            }
            // A hue and its two neighbours count together, so one colour split by a bin's
            // edge is not beaten by a smaller one.
            fun around(i: Int) = weight[(i + BINS - 1) % BINS] * 0.5 + weight[i] + weight[(i + 1) % BINS] * 0.5
            fun colourAt(i: Int): Int {
                var r = 0.0
                var g = 0.0
                var b = 0.0
                var w = 0.0
                for (d in -1..1) {
                    val j = (i + d + BINS) % BINS
                    r += sums[j][0]
                    g += sums[j][1]
                    b += sums[j][2]
                    w += weight[j]
                }
                return RecapColour.rgb((r / w).toInt(), (g / w).toInt(), (b / w).toInt())
            }
            val first = (0 until BINS).maxBy { around(it) }
            val second = (0 until BINS)
                .filter { weight[it] > 0 && min(abs(it - first), BINS - abs(it - first)) >= APART }
                .maxByOrNull { around(it) }
                ?.takeIf { around(it) >= around(first) * SECOND_SHARE }
            return RecapSeed(colourAt(first), second?.let(::colourAt))
        }
    }
}

/**
 * One recap screen's colour roles, made from its artwork. Always dark, as the approved
 * screens are: a deep ground, two containers, a light accent with dark words on it, a soft
 * fill for the quieter button, and a badge in a second colour. A grey picture gives grey
 * roles. Every pair of text and ground passes [RecapColour.MIN_CONTRAST] (tested).
 */
data class RecapTones(
    val ground: Int,
    /** Grouped rows. */
    val container: Int,
    /** Chips, the snippet card, secondary buttons. */
    val containerHigh: Int,
    /** The part of a progress bar still to come. */
    val track: Int,
    val accent: Int,
    val onAccent: Int,
    val soft: Int,
    val onSoft: Int,
    /** Secondary words on the ground and containers. Titles are white. */
    val text: Int,
    val badge: Int,
    val onBadge: Int,
) {
    companion object {
        /** A seed this colourful or more gives the full palette; a greyer one less of it. */
        private const val FULL_CHROMA = 30.0

        fun of(seed: RecapSeed): RecapTones {
            val (_, chroma, hue) = RecapLab.of(seed.main)
            val strength = (chroma / FULL_CHROMA).coerceIn(0.0, 1.0)
            fun tone(t: Double, c: Double) = RecapLab.colour(t, c * strength, hue)
            val other = seed.second?.let { RecapLab.of(it)[2] } ?: ((hue + 150.0) % 360.0)
            return RecapTones(
                ground = tone(10.0, 20.0),
                container = tone(18.0, 26.0),
                containerHigh = tone(25.0, 28.0),
                track = tone(30.0, 28.0),
                accent = tone(82.0, 44.0),
                onAccent = tone(15.0, 30.0),
                soft = tone(91.0, 18.0),
                onSoft = tone(15.0, 30.0),
                text = tone(91.0, 14.0),
                badge = RecapLab.colour(90.0, 48.0 * strength, other),
                onBadge = RecapLab.colour(14.0, 24.0 * strength, other),
            )
        }

        /** The core's own year colours, else these: one for each screen, in order. */
        val DEFAULTS: List<Int> = listOf(0xFF7C5CD6, 0xFF1F8AA8, 0xFFC4466F, 0xFF1F9580, 0xFF3F74C4, 0xFFD2622F).map { it.toInt() }

        /**
         * The year's colours for screens without a picture of their own: the document's
         * coloured ones (near-greys left out), then the defaults.
         */
        fun yearColours(palette: RecapPalette?): List<Int> {
            val mine = palette?.colours?.mapNotNull(RecapColour::hex)?.filter { RecapLab.of(it)[1] >= 20.0 }.orEmpty()
            return mine + DEFAULTS
        }
    }
}
