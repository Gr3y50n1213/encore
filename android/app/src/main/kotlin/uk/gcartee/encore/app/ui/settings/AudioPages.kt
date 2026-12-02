package uk.gcartee.encore.app.ui.settings

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.dp
import kotlin.math.abs
import kotlin.math.roundToInt
import uk.gcartee.encore.app.playback.RemoteControl
import uk.gcartee.encore.app.playback.audio.AudioEffects
import uk.gcartee.encore.app.playback.audio.CrossfadeChoice
import uk.gcartee.encore.app.playback.audio.EqBands
import uk.gcartee.encore.app.playback.audio.EqChoice
import uk.gcartee.encore.app.playback.audio.EqCurve
import uk.gcartee.encore.app.playback.audio.EqPreset
import uk.gcartee.encore.app.playback.audio.EqSettings
import uk.gcartee.encore.app.playback.tv.TvOutput
import uk.gcartee.encore.app.ui.components.Haptic
import uk.gcartee.encore.app.ui.components.Icons
import uk.gcartee.encore.app.ui.components.rememberHaptics
import uk.gcartee.encore.tokens.EncoreTokens.Grid

/*
 * Settings > Playback and quality > Equalizer, and the crossfade controls (plan section 8,
 * board 17 item 2; ADR android-0011). Not drawn on a board yet (PLAN-UX section 17): built from
 * board 17's rows and board 19's switches, as the owner asked on 29 November 2026.
 */

/** "Off", or the preset that is on: the Equalizer row's value. */
fun eqSummary(choice: EqChoice): String = if (!choice.on) "Off" else choice.preset.label

/** "Off", or "6 s": the Crossfade row's value. */
fun crossfadeSummary(choice: CrossfadeChoice): String = if (!choice.on) "Off" else "${choice.seconds} s"

/** dB as it is said: "+3 dB", "0 dB", "−4.5 dB" (a true minus sign). */
internal fun dbText(db: Float): String {
    val r = (db * 2).roundToInt() / 2f
    val n = if (r == r.toInt().toFloat()) r.toInt().toString().removePrefix("-") else abs(r).toString()
    return when {
        r > 0 -> "+$n dB"
        r < 0 -> "−$n dB"
        else -> "0 dB"
    }
}

/** For a screen reader: "plus 3 decibels". */
private fun dbSpoken(db: Float): String {
    val r = db.roundToInt()
    return when {
        r > 0 -> "plus $r decibels"
        r < 0 -> "minus ${-r} decibels"
        else -> "0 decibels"
    }
}

private fun bandName(i: Int): String = EqBands.LABELS[i].let { if (it.endsWith("k")) "${it.dropLast(1)} kHz" else "$it Hz" }

private fun bandSpoken(i: Int): String = EqBands.LABELS[i].let { if (it.endsWith("k")) "${it.dropLast(1)} kilohertz" else "$it hertz" }

/**
 * Board 17's Crossfade row: the switch on the root page and on Playback and quality, then the
 * length (1 to 12 s) while it is on.
 */
fun LazyListScope.crossfadeRows(choice: CrossfadeChoice, note: String? = null, onChange: (CrossfadeChoice) -> Unit) {
    group(null, listOf(Row0("Crossfade", if (choice.on) "Songs overlap as one ends and the next begins" else "Off: songs follow each other with no gap", trailing = {
        val haptics = rememberHaptics()
        CheckSwitch(choice.on, onCheckedChange = { on ->
            haptics.perform(if (on) Haptic.ToggleOn else Haptic.ToggleOff)
            onChange(choice.copy(on = on))
        })
    })))
    if (choice.on) item {
        LevelSlider(
            title = "Length",
            value = choice.seconds.toFloat(),
            range = CrossfadeChoice.MIN_SECONDS.toFloat()..CrossfadeChoice.MAX_SECONDS.toFloat(),
            steps = CrossfadeChoice.MAX_SECONDS - CrossfadeChoice.MIN_SECONDS - 1,
            shown = "${choice.seconds} s",
            spoken = if (choice.seconds == 1) "1 second" else "${choice.seconds} seconds",
            onChange = { onChange(choice.copy(seconds = it.roundToInt())) },
            modifier = Modifier.testTag("crossfade-length"),
        )
    }
    // A crossfade can't be heard from a settings page: the app says what happened to the last one.
    if (choice.on && note != null) {
        item { SectionLabel("Last crossfade") }
        item { Body(note, modifier = Modifier.testTag("crossfade-note")) }
    }
    item { Body("Never between songs that follow each other on the same album, so live albums, classical works and DJ mixes stay gapless. Off with Repeat One, before the sleep timer stops, and on a TV or Cast.") }
}

/**
 * One slider in a tonal card: its name and value above (they wrap at large text), the slider
 * below, a tick at every step. On a TV the remote's up and down move between sliders; left
 * and right move the value.
 */
@Composable
internal fun LevelSlider(
    title: String,
    value: Float,
    range: ClosedFloatingPointRange<Float>,
    steps: Int,
    shown: String,
    spoken: String,
    onChange: (Float) -> Unit,
    modifier: Modifier = Modifier,
    spokenTitle: String = title,
) {
    val haptics = rememberHaptics()
    val focus = LocalFocusManager.current
    Surface(
        color = MaterialTheme.colorScheme.surfaceContainer,
        shape = RoundedCornerShape(OUTER.dp),
        modifier = modifier.fillMaxWidth().padding(horizontal = (Grid.base * 2).dp, vertical = 1.dp),
    ) {
        Column(Modifier.padding(horizontal = (Grid.base * 2).dp, vertical = Grid.base.dp)) {
            Row(Modifier.fillMaxWidth().padding(top = Grid.base.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(title, style = rowTitle(), modifier = Modifier.weight(1f))
                Text(shown, style = rowValue(), color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Slider(
                value = value,
                onValueChange = { v ->
                    if (v != value) {
                        haptics.perform(Haptic.Tick)
                        onChange(v)
                    }
                },
                valueRange = range,
                steps = steps,
                modifier = Modifier
                    .fillMaxWidth()
                    .onPreviewKeyEvent { e ->
                        // A slider would take up and down as value keys; on a remote they move on.
                        if (e.type == KeyEventType.KeyDown && (e.key == Key.DirectionUp || e.key == Key.DirectionDown)) {
                            focus.moveFocus(if (e.key == Key.DirectionUp) FocusDirection.Up else FocusDirection.Down)
                        } else {
                            false
                        }
                    }
                    .semantics {
                        contentDescription = spokenTitle
                        stateDescription = spoken
                    },
            )
        }
    }
}

/** Settings > Playback and quality > Equalizer. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun EqualizerPage(onBack: () -> Unit, contentPadding: androidx.compose.foundation.layout.PaddingValues) {
    val context = LocalContext.current
    val choice by AudioEffects.eq.collectAsState()
    val tv by TvOutput.active.collectAsState()
    val remote by RemoteControl.device.collectAsState()
    val haptics = rememberHaptics()
    val device = if (uk.gcartee.encore.app.ui.tv.isTv(context)) "TV" else deviceNoun()
    fun set(c: EqChoice) = AudioEffects.setEq(context, c)
    /** Moving a band turns the equalizer on, and makes the curve Custom. */
    fun setBand(i: Int, db: Float) {
        val gains = choice.gainsDb.toMutableList().also { it[i] = db }
        set(choice.copy(on = true, preset = EqPreset.CUSTOM, custom = gains))
    }
    Page("Equalizer", onBack, contentPadding, subtitle = "For sound played on this $device") {
        // Music playing elsewhere isn't changed by this page: say so where it matters.
        val elsewhere = tv?.name ?: remote?.name
        if (elsewhere != null) item {
            Surface(
                color = MaterialTheme.colorScheme.tertiaryContainer,
                shape = RoundedCornerShape(OUTER.dp),
                modifier = Modifier.fillMaxWidth().padding(horizontal = (Grid.base * 2).dp, vertical = Grid.base.dp).testTag("eq-elsewhere"),
            ) {
                Row(Modifier.padding((Grid.base * 2).dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.info(), contentDescription = null, tint = MaterialTheme.colorScheme.onTertiaryContainer)
                    Spacer(Modifier.width((Grid.base * 2).dp))
                    Text(
                        "Music is playing on $elsewhere. The equalizer changes only what plays on this $device, so you won't hear it there.",
                        style = rowValue(),
                        color = MaterialTheme.colorScheme.onTertiaryContainer,
                    )
                }
            }
        }
        group(null, listOf(Row0("Equalizer", if (choice.on) choice.preset.label else "Off", trailing = {
            CheckSwitch(choice.on, onCheckedChange = { on ->
                haptics.perform(if (on) Haptic.ToggleOn else Haptic.ToggleOff)
                set(choice.copy(on = on))
            })
        })))
        item { EqCurveCard(choice.settings.copy(enabled = true), choice.on) }
        item { SectionLabel("Presets") }
        item {
            FlowRow(
                Modifier.fillMaxWidth().padding(horizontal = (Grid.base * 2).dp),
                horizontalArrangement = Arrangement.spacedBy(Grid.base.dp),
            ) {
                EqPreset.entries.forEach { p ->
                    val on = choice.on && choice.preset == p
                    FilterChip(
                        selected = on,
                        onClick = {
                            haptics.perform(Haptic.Tick)
                            set(choice.copy(on = true, preset = p))
                        },
                        label = { Text(p.label) },
                        leadingIcon = if (on) {
                            { Icon(Icons.check(), contentDescription = null, modifier = Modifier.size(FilterChipDefaults.IconSize)) }
                        } else {
                            null
                        },
                        shape = RoundedCornerShape(CHIP_RADIUS_DP.dp),
                    )
                }
            }
        }
        item { SectionLabel("Bands") }
        // Two columns once the page is wide enough (a tablet's pane, a TV, a phone on its side).
        item {
            BoxWithConstraints(Modifier.fillMaxWidth()) {
                val columns = if (maxWidth >= TWO_COLUMNS_DP.dp) 2 else 1
                val perColumn = (EqBands.COUNT + columns - 1) / columns
                Row(Modifier.fillMaxWidth()) {
                    repeat(columns) { col ->
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            for (i in col * perColumn until minOf(EqBands.COUNT, (col + 1) * perColumn)) {
                                val db = choice.gainsDb[i]
                                LevelSlider(
                                    title = bandName(i),
                                    spokenTitle = bandSpoken(i),
                                    value = db,
                                    range = EqBands.MIN_DB..EqBands.MAX_DB,
                                    steps = (EqBands.MAX_DB - EqBands.MIN_DB).toInt() - 1,
                                    shown = dbText(db),
                                    spoken = dbSpoken(db),
                                    onChange = { setBand(i, it.roundToInt().toFloat()) },
                                    modifier = Modifier.testTag("eq-band-$i"),
                                )
                            }
                        }
                    }
                }
            }
        }
        item { SectionLabel("Preamp") }
        item {
            LevelSlider(
                title = "Preamp",
                value = choice.preampDb,
                range = EqBands.MIN_DB..EqBands.MAX_DB,
                steps = (EqBands.MAX_DB - EqBands.MIN_DB).toInt() - 1,
                shown = dbText(choice.preampDb),
                spoken = dbSpoken(choice.preampDb),
                onChange = { set(choice.copy(on = true, preampDb = it.roundToInt().toFloat())) },
                modifier = Modifier.testTag("eq-preamp"),
            )
        }
        item {
            Row(Modifier.fillMaxWidth().padding(horizontal = (Grid.base * 2).dp, vertical = Grid.base.dp), horizontalArrangement = Arrangement.End) {
                FilledTonalButton(onClick = {
                    haptics.perform(Haptic.Tick)
                    set(choice.copy(preset = EqPreset.FLAT, custom = List(EqBands.COUNT) { 0f }, preampDb = 0f))
                }) { Text("Reset to flat") }
            }
        }
        item { Body("Changes are heard at once. When bands go up, the whole curve comes down by as much, so the music never clips. Saved on this $device.") }
    }
}

/** The curve the bands make, drawn over 20 Hz to 20 kHz with 0 dB across the middle. */
@Composable
private fun EqCurveCard(settings: EqSettings, on: Boolean) {
    val curve = remember(settings) { EqCurve(settings, CURVE_RATE) }
    val points = remember(curve) { EqBands.grid(CURVE_POINTS, CURVE_RATE).map { it to curve.responseDb(it) } }
    val line = if (on) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outline
    val zero = MaterialTheme.colorScheme.outlineVariant
    Surface(
        color = MaterialTheme.colorScheme.surfaceContainer,
        shape = RoundedCornerShape(OUTER.dp),
        modifier = Modifier.fillMaxWidth().padding(horizontal = (Grid.base * 2).dp, vertical = Grid.base.dp),
    ) {
        // Decorative: the sliders say every value.
        Canvas(Modifier.fillMaxWidth().height(CURVE_HEIGHT_DP.dp).padding((Grid.base * 2).dp).clearAndSetSemantics {}) {
            val mid = size.height / 2
            drawLine(zero, Offset(0f, mid), Offset(size.width, mid), strokeWidth = 1.dp.toPx())
            val path = Path()
            points.forEachIndexed { i, (_, db) ->
                val x = size.width * i / (points.size - 1)
                val y = mid - (db / CURVE_RANGE_DB).toFloat().coerceIn(-1f, 1f) * mid
                if (i == 0) path.moveTo(x, y) else path.lineTo(x, y)
            }
            drawPath(path, line, style = Stroke(width = 3.dp.toPx()))
        }
    }
}

private const val CHIP_RADIUS_DP = 12
private const val TWO_COLUMNS_DP = 560
private const val CURVE_HEIGHT_DP = 120
private const val CURVE_POINTS = 96
private const val CURVE_RATE = 48_000
private const val CURVE_RANGE_DB = 12.0
