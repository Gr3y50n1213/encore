package uk.gcartee.encore.app.ui.recap

import androidx.compose.animation.core.Animatable
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearWavyProgressIndicator
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialExpressiveTheme
import androidx.compose.material3.MaterialShapes
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.MotionScheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.WavyProgressIndicatorDefaults
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.painter.Painter
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontVariation
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import kotlin.math.PI
import kotlin.math.min
import kotlin.math.sin
import kotlinx.coroutines.delay
import uk.gcartee.encore.app.R
import uk.gcartee.encore.app.recap.RecapFit
import uk.gcartee.encore.app.recap.RecapTones
import uk.gcartee.encore.app.ui.components.ConnectedButtons
import uk.gcartee.encore.app.ui.components.GroupButton
import uk.gcartee.encore.app.ui.home.PolygonShape

// --- Colour and shape ------------------------------------------------------------------------

/**
 * A screen's colours as a Material scheme, with the expressive motion scheme, so its
 * buttons, ripples, progress and springs are Material 3 Expressive's own.
 */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun RecapSkin(tones: RecapTones, content: @Composable () -> Unit) {
    val scheme = remember(tones) {
        val ground = Color(tones.ground)
        val container = Color(tones.container)
        val high = Color(tones.containerHigh)
        val text = Color(tones.text)
        val accent = Color(tones.accent)
        val onAccent = Color(tones.onAccent)
        val soft = Color(tones.soft)
        val onSoft = Color(tones.onSoft)
        darkColorScheme(
            primary = accent,
            onPrimary = onAccent,
            primaryContainer = soft,
            onPrimaryContainer = onSoft,
            secondary = soft,
            onSecondary = onSoft,
            secondaryContainer = high,
            onSecondaryContainer = text,
            tertiary = Color(tones.badge),
            onTertiary = Color(tones.onBadge),
            tertiaryContainer = Color(tones.badge),
            onTertiaryContainer = Color(tones.onBadge),
            background = ground,
            onBackground = Color.White,
            surface = ground,
            onSurface = Color.White,
            surfaceVariant = container,
            onSurfaceVariant = text,
            surfaceContainerLowest = ground,
            surfaceContainerLow = container,
            surfaceContainer = container,
            surfaceContainerHigh = high,
            surfaceContainerHighest = high,
            outline = Color(tones.track),
            outlineVariant = Color(tones.track),
        )
    }
    MaterialExpressiveTheme(colorScheme = scheme, motionScheme = MotionScheme.expressive(), typography = MaterialTheme.typography) {
        CompositionLocalProvider(LocalContentColor provides scheme.onSurface, content = content)
    }
}

/** The recap's expressive shapes (Material's own cookies). */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
object RecapShapes {
    val cookie: Shape = PolygonShape(MaterialShapes.Cookie9Sided)
    val badge: Shape = PolygonShape(MaterialShapes.Cookie12Sided)
    val round: Shape = RoundedCornerShape(percent = 50)
    fun soft(radius: Dp): Shape = RoundedCornerShape(radius)
}

// --- Type -------------------------------------------------------------------------------------

/** Inter (bundled, one variable file) up to the heaviest weight, for the expressive headlines. */
@OptIn(androidx.compose.ui.text.ExperimentalTextApi::class)
val RecapFont = FontFamily(
    listOf(400, 500, 600, 700, 800, 900).map { w ->
        Font(R.font.inter_variable, weight = FontWeight(w), variationSettings = FontVariation.Settings(FontVariation.weight(w)))
    },
)

/** Latin, Greek and Cyrillic take tight lines and spacing; other scripts need room and no spacing. */
private fun tight(text: String): Boolean {
    var i = 0
    while (i < text.length) {
        val c = text.codePointAt(i)
        when (Character.UnicodeScript.of(c)) {
            Character.UnicodeScript.LATIN, Character.UnicodeScript.GREEK, Character.UnicodeScript.CYRILLIC,
            Character.UnicodeScript.COMMON, Character.UnicodeScript.INHERITED,
            -> Unit
            else -> return false
        }
        i += Character.charCount(c)
    }
    return true
}

/** Plain words: a size in sp (the person's text size applies), wrapping as far as they need. */
@Composable
fun Words(
    text: String,
    size: Int,
    weight: Int,
    modifier: Modifier = Modifier,
    color: Color = MaterialTheme.colorScheme.onSurfaceVariant,
    align: TextAlign? = null,
    direction: TextDirection = TextDirection.ContentOrLtr,
) {
    Text(
        text,
        style = TextStyle(
            fontFamily = RecapFont,
            fontSize = size.sp,
            fontWeight = FontWeight(weight),
            lineHeight = if (tight(text)) 1.3.em else 1.45.em,
            textDirection = direction,
        ),
        color = color,
        textAlign = align ?: TextAlign.Start,
        modifier = modifier,
    )
}

/** Headlines grow with the person's text size only this far: they are huge already. */
private const val HEADLINE_SCALE_MAX = 1.3f

/**
 * Big words: set at [size], made smaller until no word is cut in two and they fit
 * [maxLines] (never below [smallest]), and then wrapped over as many lines as they need, so
 * a long name is never cut off. [oneLine] shrinks a number until it fits across;
 * [preferOneLine] keeps a short name or title on one line if a little smaller does it.
 */
@Composable
fun Headline(
    text: String,
    size: Int,
    modifier: Modifier = Modifier,
    color: Color = MaterialTheme.colorScheme.onSurface,
    maxLines: Int = 3,
    smallest: Int = 24,
    oneLine: Boolean = false,
    preferOneLine: Boolean = false,
    align: TextAlign? = null,
    isHeading: Boolean = false,
) {
    val fontScale = LocalDensity.current.fontScale
    val latin = tight(text)
    // Other scripts' letters look larger at the same size and need taller lines.
    val design = if (latin) size.toFloat() else size * OTHER_SCRIPTS
    val big = (design * min(fontScale, HEADLINE_SCALE_MAX) / fontScale)
    val small = min(big, smallest * min(fontScale, HEADLINE_SCALE_MAX) / fontScale)
    val tracking = when {
        !latin -> 0f
        size >= 80 -> -0.05f
        size >= 40 -> -0.035f
        else -> -0.015f
    }
    val style = TextStyle(
        fontFamily = RecapFont,
        fontWeight = FontWeight(900),
        fontSize = big.sp,
        letterSpacing = tracking.em,
        lineHeight = if (latin) 1.06.em else 1.35.em,
        lineHeightStyle = LineHeightStyle(LineHeightStyle.Alignment.Center, LineHeightStyle.Trim.None),
        textDirection = TextDirection.ContentOrLtr,
    )
    val measurer = rememberTextMeasurer()
    val textAlign = align ?: TextAlign.Start
    BoxWithConstraints(modifier) {
        val bounded = constraints.hasBoundedWidth
        val width = constraints.maxWidth
        val single: TextStyle? = remember(text, style, bounded, width, preferOneLine, measurer) {
            if (!preferOneLine || !bounded) return@remember null
            var sp = big
            while (sp >= big * ONE_LINE_FROM) {
                val tried = style.copy(fontSize = sp.sp)
                if (measurer.measure(text, tried, softWrap = false, maxLines = 1).size.width <= width) return@remember tried
                sp *= RecapFit.STEP
            }
            null
        }
        val fitted = single ?: remember(text, style, bounded, width, maxLines, oneLine, measurer) {
            var sp = big
            var tried = style
            while (bounded) {
                val fits = if (oneLine) {
                    measurer.measure(text, tried, softWrap = false, maxLines = 1).size.width <= width
                } else {
                    val laid = measurer.measure(text, tried, constraints = Constraints(maxWidth = width))
                    laid.lineCount <= maxLines && !RecapFit.breaksAWord(text, List(laid.lineCount) { laid.getLineEnd(it) })
                }
                val floor = if (oneLine) MIN_NUMBER_SP else small
                if (fits || sp <= floor) break
                sp = (sp * RecapFit.STEP).coerceAtLeast(floor)
                tried = style.copy(fontSize = sp.sp)
            }
            tried
        }
        Text(
            text,
            style = fitted,
            color = color,
            softWrap = !oneLine && single == null,
            textAlign = textAlign,
            // Only centred words take the whole width: others sit at the layout's start,
            // each paragraph reading in its own direction.
            modifier = (if (align == TextAlign.Center) Modifier.fillMaxWidth() else Modifier)
                .let { if (isHeading) it.semantics { heading() } else it },
        )
    }
}

private const val MIN_NUMBER_SP = 16f
private const val OTHER_SCRIPTS = 0.82f
/** A name stays on one line if that takes no less than this share of its size. */
private const val ONE_LINE_FROM = 0.72f

// --- Art ------------------------------------------------------------------------------------

/**
 * A picture in [shape], cropped to fill it. With none (no art, or offline), shapes in the
 * screen's colours stand in, one of four by [variant].
 */
@Composable
fun RecapPicture(image: ImageBitmap?, shape: Shape, modifier: Modifier = Modifier, variant: Int = 0, description: String? = null) {
    Box(
        modifier
            .clip(shape)
            .clearAndSetSemantics { if (description != null) contentDescription = description },
    ) {
        if (image != null) {
            Image(bitmap = image, contentDescription = null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
        } else {
            ShapeArt(variant, Modifier.fillMaxSize())
        }
    }
}

/** Stand-in art: a few large shapes in the screen's colours. */
@Composable
private fun ShapeArt(variant: Int, modifier: Modifier) {
    val scheme = MaterialTheme.colorScheme
    val ground = scheme.surfaceContainerHigh
    val accent = scheme.primary
    val badge = scheme.tertiary
    val deep = scheme.onPrimary
    Canvas(modifier) {
        val w = size.width
        val h = size.height
        val d = size.maxDimension
        drawRect(ground)
        when (Math.floorMod(variant, 4)) {
            0 -> {
                drawCircle(accent, radius = d * 0.38f, center = Offset(w * 0.72f, h * 0.28f))
                val wave = Path().apply {
                    moveTo(0f, h * 0.76f)
                    cubicTo(w * 0.35f, h * 0.45f, w * 0.65f, h * 0.9f, w, h * 0.68f)
                    lineTo(w, h)
                    lineTo(0f, h)
                    close()
                }
                drawPath(wave, deep)
            }
            1 -> {
                drawCircle(accent, radius = d * 0.36f, center = Offset(w * 0.34f, h * 0.66f))
                drawCircle(deep, radius = d * 0.13f, center = Offset(w * 0.34f, h * 0.66f))
            }
            2 -> {
                val peak = Path().apply {
                    moveTo(-w * 0.05f, h)
                    lineTo(w * 0.52f, h * 0.16f)
                    lineTo(w * 1.05f, h)
                    close()
                }
                drawPath(peak, accent)
                drawCircle(badge, radius = d * 0.13f, center = Offset(w * 0.52f, h * 0.66f))
            }
            else -> {
                drawCircle(badge, radius = d * 0.3f, center = Offset(w * 0.5f, h * 0.5f))
                for (k in 0 until 3) {
                    val y = h * (0.68f + k * 0.11f)
                    val line = Path()
                    for (i in 0..24) {
                        val x = w * i / 24f
                        val at = y + h * 0.025f * sin(2f * PI.toFloat() * i / 12f + k)
                        if (i == 0) line.moveTo(x, at) else line.lineTo(x, at)
                    }
                    line.lineTo(w, h)
                    line.lineTo(0f, h)
                    line.close()
                    drawPath(line, if (k % 2 == 0) deep else accent)
                }
            }
        }
    }
}

// --- Motion ---------------------------------------------------------------------------------

/**
 * A piece's entrance on the expressive spatial spring, [after] milliseconds into its
 * screen: it grows and rises into place. [still] (Reduce Motion, TalkBack, a picture): none.
 */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun Modifier.enters(still: Boolean, after: Int = 0, from: Float = 0.86f, rise: Dp = 24.dp): Modifier {
    val t = remember { Animatable(if (still) 1f else 0f) }
    val spring = MaterialTheme.motionScheme.slowSpatialSpec<Float>()
    LaunchedEffect(still) {
        if (still) {
            t.snapTo(1f)
        } else {
            delay(after.toLong())
            t.animateTo(1f, spring)
        }
    }
    return graphicsLayer {
        val v = t.value
        val scale = from + (1f - from) * v
        scaleX = scale
        scaleY = scale
        translationY = (1f - v) * rise.toPx()
        alpha = v.coerceIn(0f, 1f)
    }
}

// --- Controls ---------------------------------------------------------------------------------

/** A single large button that morphs when pressed. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun RecapPill(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    container: Color = MaterialTheme.colorScheme.primary,
    content: Color = MaterialTheme.colorScheme.onPrimary,
    icon: Painter? = null,
    height: Dp = 56.dp,
    minWidth: Dp = 144.dp,
) {
    val grow = LocalDensity.current.fontScale.coerceAtLeast(1f)
    Button(
        onClick = onClick,
        shapes = ButtonDefaults.shapes(shape = RoundedCornerShape(percent = 50), pressedShape = RoundedCornerShape(16.dp)),
        colors = ButtonDefaults.buttonColors(containerColor = container, contentColor = content),
        contentPadding = PaddingValues(start = if (icon != null) 24.dp else 28.dp, end = 30.dp, top = 8.dp, bottom = 8.dp),
        modifier = modifier.heightIn(min = height * min(grow, 1.4f)).widthIn(min = minWidth),
    ) {
        if (icon != null) {
            Icon(icon, contentDescription = null, modifier = Modifier.size(24.dp))
            Spacer(Modifier.width(10.dp))
        }
        Text(label, style = TextStyle(fontFamily = RecapFont, fontSize = 17.sp, fontWeight = FontWeight(800), lineHeight = 1.25.em), textAlign = TextAlign.Center)
    }
}

/** A connected button group; with large text each button takes a row of its own. */
@Composable
fun RecapGroup(buttons: List<GroupButton>, modifier: Modifier = Modifier) {
    val scale = LocalDensity.current.fontScale
    if (scale < 1.4f) {
        ConnectedButtons(buttons.map(::heavy), height = 64.dp, modifier = modifier)
    } else {
        Column(modifier, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            // Labelled buttons one under another; the icon-only ones share the last row.
            buttons.filter { it.label != null }.forEach { ConnectedButtons(listOf(heavy(it)), height = 64.dp * min(scale, 1.6f)) }
            val icons = buttons.filter { it.label == null }
            if (icons.isNotEmpty()) ConnectedButtons(icons, height = 64.dp)
        }
    }
}

/** A labelled button with its words in the recap's heavy type. */
private fun heavy(b: GroupButton): GroupButton {
    val label = b.label ?: return b
    return GroupButton(
        label = null,
        container = b.container,
        content = b.content,
        weight = b.weight,
        enabled = b.enabled,
        custom = { colour ->
            Text(
                label,
                style = TextStyle(fontFamily = RecapFont, fontSize = 17.sp, fontWeight = FontWeight(800)),
                // A button that cannot be pressed yet says so faintly.
                color = if (b.enabled) colour else colour.copy(alpha = 0.5f),
                maxLines = 1,
                softWrap = false,
            )
        },
        onClick = b.onClick,
    )
}

/**
 * The story's progress: a bar per screen, the current one wavy (Material's own wavy
 * indicator) and twice as wide.
 */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun RecapSegments(count: Int, current: Int, progress: () -> Float, still: Boolean, modifier: Modifier = Modifier) {
    val scheme = MaterialTheme.colorScheme
    Row(
        modifier.height(14.dp).clearAndSetSemantics { contentDescription = "Screen ${current + 1} of $count" },
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        repeat(count) { i ->
            if (i == current) {
                LinearWavyProgressIndicator(
                    progress = progress,
                    color = scheme.primary,
                    trackColor = scheme.outline,
                    gapSize = 4.dp,
                    stopSize = 0.dp,
                    amplitude = { 1f },
                    wavelength = 18.dp,
                    waveSpeed = if (still) 0.dp else 18.dp,
                    modifier = Modifier.weight(2.4f),
                )
            } else {
                Box(Modifier.weight(1f).height(4.dp).background(if (i < current) scheme.primary else scheme.outline, RoundedCornerShape(2.dp)))
            }
        }
    }
}

/** The wavy line under the playing song, filling as the snippet goes. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun SnippetWave(progress: () -> Float, playing: Boolean, still: Boolean, modifier: Modifier = Modifier) {
    val scheme = MaterialTheme.colorScheme
    LinearWavyProgressIndicator(
        progress = progress,
        color = scheme.primary,
        trackColor = scheme.outline,
        gapSize = 4.dp,
        stopSize = 0.dp,
        amplitude = { if (playing) 1f else 0f },
        wavelength = 24.dp,
        waveSpeed = if (still || !playing) 0.dp else WavyProgressIndicatorDefaults.LinearDeterminateWavelength * 0.6f,
        modifier = modifier.fillMaxWidth().clearAndSetSemantics { },
    )
}

/**
 * One row of a grouped list: the group's outer corners are large, the ones between rows
 * small. [onClick] null: not a button.
 */
@Composable
fun RecapRow(
    first: Boolean,
    last: Boolean,
    modifier: Modifier = Modifier,
    selected: Boolean = false,
    height: Dp = 68.dp,
    onClick: (() -> Unit)? = null,
    content: @Composable BoxScope.() -> Unit,
) {
    val shape = RoundedCornerShape(
        topStart = if (first) 28.dp else 8.dp,
        topEnd = if (first) 28.dp else 8.dp,
        bottomStart = if (last) 28.dp else 8.dp,
        bottomEnd = if (last) 28.dp else 8.dp,
    )
    val colour = if (selected) MaterialTheme.colorScheme.secondaryContainer else MaterialTheme.colorScheme.surfaceContainer
    val body: @Composable () -> Unit = {
        Box(Modifier.fillMaxWidth().heightIn(min = height).padding(horizontal = 14.dp, vertical = 6.dp), contentAlignment = Alignment.CenterStart, content = content)
    }
    if (onClick != null) {
        Surface(onClick = onClick, shape = shape, color = colour, modifier = modifier.fillMaxWidth(), content = body)
    } else {
        Surface(shape = shape, color = colour, modifier = modifier.fillMaxWidth(), content = body)
    }
}

/** A fact about the screen's subject, in a rounded chip: the corners differ from chip to chip. */
@Composable
fun RecapChip(text: String, index: Int) {
    Box(
        Modifier
            .heightIn(min = 36.dp)
            .background(MaterialTheme.colorScheme.secondaryContainer, RoundedCornerShape(if (index % 2 == 0) 12.dp else 18.dp))
            .padding(horizontal = 16.dp, vertical = 6.dp),
        contentAlignment = Alignment.Center,
    ) {
        Words(text, 15, 700, color = MaterialTheme.colorScheme.onSecondaryContainer)
    }
}
