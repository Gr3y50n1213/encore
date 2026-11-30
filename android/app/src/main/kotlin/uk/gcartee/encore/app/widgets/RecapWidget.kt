package uk.gcartee.encore.app.widgets

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.GlanceTheme
import androidx.glance.LocalContext
import androidx.glance.LocalSize
import androidx.glance.action.Action
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.provideContent
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.padding
import androidx.glance.semantics.contentDescription
import androidx.glance.semantics.semantics
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import java.text.NumberFormat
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import uk.gcartee.encore.app.R
import uk.gcartee.encore.app.recap.RecapColour
import uk.gcartee.encore.app.recap.RecapSwitch

/**
 * Board 34, item 3: the Recap widget, this year's minutes and top artist so far, on the
 * year's own colour once the app has opened the recap, and "Your recap builds as you
 * listen" until there is enough. A tap opens the story. Like the other history widgets it
 * reads the profile's snapshot file and never starts the core, shows the same cards for a
 * PIN, Guest or a removed profile, and is declared `not_keyguard`.
 */
class RecapWidget : GlanceAppWidget() {
    override val sizeMode: SizeMode = SizeMode.Responsive(RecapSizing.buckets.map { DpSize(it.w.dp, it.h.dp) }.toSet())

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val appWidgetId = GlanceAppWidgetManager(context).getAppWidgetId(id)
        android.util.Log.i(WidgetRefresh.TAG, "provideGlance RecapWidget for appWidgetId $appWidgetId")
        val first = withContext(Dispatchers.IO) { RecapLoader.load(context, appWidgetId) }
        provideContent {
            val stamp by WidgetRedraws.stamp.collectAsState()
            val loaded by produceState(first, stamp) {
                value = withContext(Dispatchers.IO) { RecapLoader.load(context, appWidgetId) }
            }
            val view = RecapStates.view(loaded.read, loaded.recapOn, loaded.canControl, System.currentTimeMillis())
            GlanceTheme(colors = widgetColors()) {
                RecapUi(view)
            }
        }
    }
}

class RecapWidgetReceiver : DrawnOnceWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = RecapWidget()

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        WidgetConfig.forget(context, appWidgetIds)
        super.onDeleted(context, appWidgetIds)
    }
}

data class RecapLoaded(val read: SnapshotRead?, val recapOn: Boolean, val canControl: Boolean)

object RecapLoader {
    fun load(context: Context, appWidgetId: Int): RecapLoaded {
        val state = WidgetConfig.profileState(context)
        val profileId = WidgetConfig.resolve(WidgetConfig.choice(context, appWidgetId), state)
            ?: return RecapLoaded(null, recapOn = true, canControl = false)
        val read = SnapshotReader.read(SnapshotReader.widgetsDir(context.filesDir), profileId)
        return RecapLoaded(read, RecapSwitch.on(context, profileId), WidgetConfig.canControl(profileId, state))
    }
}

/** One size of the Recap widget: how big the minutes are and which lines fit. */
data class RecapLayout(val w: Int, val h: Int, val numberSp: Int, val title: Boolean, val artist: Boolean)

/** From 2×1 up (board 34, item 1). */
object RecapSizing {
    val buckets = listOf(
        RecapLayout(110, 48, numberSp = 18, title = false, artist = false),
        RecapLayout(110, 110, numberSp = 28, title = true, artist = false),
        RecapLayout(180, 110, numberSp = 32, title = true, artist = true),
        RecapLayout(250, 180, numberSp = 48, title = true, artist = true),
    )

    fun of(width: Int, height: Int): RecapLayout =
        buckets.filter { it.w <= width && it.h <= height }.maxByOrNull { it.w * it.h } ?: buckets.first()
}

/** The number with the locale's separators; a widget is drawn once, so nothing observes the locale. */
private fun grouped(n: Long): String = NumberFormat.getIntegerInstance(Locale.getDefault()).format(n)

@Composable
private fun RecapUi(view: RecapView) {
    val context = LocalContext.current
    val size = LocalSize.current
    val layout = RecapSizing.of(size.width.value.toInt(), size.height.value.toInt())
    val app = context.getString(R.string.app_name)
    when (view) {
        is RecapView.Card -> {
            val collection = CollectionLayout(layout.w, layout.h, cols = 1, rows = 1)
            CollectionFrame(null, null, view.tap) { CollectionCard(view.kind, collection, fontScale()) }
        }
        is RecapView.Message -> {
            val ink = inkOf(null)
            val words = when (view.words) {
                RecapView.Words.OPEN_APP -> context.getString(R.string.widget_open_app, app)
                RecapView.Words.OFF -> context.getString(R.string.widget_recap_off)
                RecapView.Words.NOT_YET -> context.getString(R.string.widget_recap_not_yet)
            }
            CollectionFrame(null, null, view.tap) {
                Column(GlanceModifier.fillMaxSize().padding(10.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(words, style = titleStyle(ink, 14), maxLines = 3)
                }
            }
        }
        is RecapView.Year -> {
            val h = view.recap
            // The year's colour, made deep enough for white words; the theme's until there is one.
            val colour = h.colors.firstNotNullOfOrNull(RecapColour::hex)?.let { RecapColour.darkForWhite(it) }?.let { Color(it) }
            val text = colour?.let { ColorProvider(Color.White) } ?: GlanceTheme.colors.onSurface
            val minutes = grouped(h.minutes)
            val title = context.getString(R.string.widget_recap_so_far, h.year)
            val line = if (view.stale) {
                context.getString(R.string.widget_open_to_refresh, app)
            } else {
                h.topArtist?.let { context.getString(R.string.widget_recap_top_artist, it) }
            }
            val action = actionStartActivity(
                view.open?.let { WidgetIntents.open(context, it) } ?: WidgetIntents.openRecap(context, h.year, view.profileId),
            )
            val label = listOfNotNull(title, context.getString(R.string.widget_recap_minutes_label, minutes), line).joinToString(". ")
            RecapFrame(colour, action, label) {
                Column(GlanceModifier.fillMaxSize().padding(10.dp), verticalAlignment = Alignment.CenterVertically) {
                    if (layout.title) {
                        Text(title, style = TextStyle(color = text, fontSize = 13.sp, fontWeight = FontWeight.Medium), maxLines = 1)
                    }
                    Text(minutes, style = TextStyle(color = text, fontSize = layout.numberSp.sp, fontWeight = FontWeight.Bold), maxLines = 1)
                    Text(context.getString(R.string.widget_recap_minutes), style = TextStyle(color = text, fontSize = 12.sp), maxLines = 1)
                    if (layout.artist && line != null) {
                        Text(line, style = TextStyle(color = text, fontSize = 14.sp, fontWeight = FontWeight.Medium), maxLines = 2)
                    }
                }
            }
        }
    }
}

/** The widget's tile on the year's colour (the theme's surface without one); a tap anywhere is [action]. */
@Composable
private fun RecapFrame(colour: Color?, action: Action, label: String, content: @Composable () -> Unit) {
    WidgetFrame(null, null, action) {
        val base = GlanceModifier.fillMaxSize().semantics { contentDescription = label }
        Box(if (colour != null) base.tileBackground(ColorProvider(colour)) else base) { content() }
    }
}
