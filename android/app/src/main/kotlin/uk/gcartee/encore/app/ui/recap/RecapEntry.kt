package uk.gcartee.encore.app.ui.recap

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import java.time.LocalDate
import java.time.ZoneId
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.recap.Recap
import uk.gcartee.encore.app.recap.RecapFormat
import uk.gcartee.encore.app.recap.RecapKind
import uk.gcartee.encore.app.recap.RecapPages
import uk.gcartee.encore.app.recap.RecapPeriod
import uk.gcartee.encore.app.recap.RecapRules
import uk.gcartee.encore.app.recap.RecapSeen
import uk.gcartee.encore.app.recap.RecapStore
import uk.gcartee.encore.app.recap.RecapWords
import uk.gcartee.encore.app.recap.StoryPlace
import uk.gcartee.encore.app.ui.components.Icons
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.tokens.EncoreTokens.Grid

/**
 * Board 41, "When it is ready": on Home from 1 December ("so far") to 8 January (the final
 * run), the year's card, which opens the story. A "new" dot until the story is finished;
 * in the final run, how many plays arrived since it was last opened. Nothing for Guest, for
 * Recap off or with too few plays (kind none).
 */
@Composable
fun RecapHomeCard(host: CoreHost, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val open = LocalOpenRecap.current
    val today = remember { LocalDate.now(ZoneId.systemDefault()) }
    val year = remember(today) { RecapRules.seasonYear(today) } ?: return
    var recap by remember { mutableStateOf<Recap?>(null) }
    var place by remember { mutableStateOf<StoryPlace?>(null) }
    LaunchedEffect(year) {
        if (RecapStore.isGuest(host)) return@LaunchedEffect
        val loaded = RecapStore.load(host, year).getOrNull()
        place = RecapStore.progress(host, year)
        recap = loaded
    }
    val r = recap ?: return
    if (r.kind == RecapKind.NONE || RecapPages.of(r).isEmpty()) return
    val profile = remember { runCatching { host.core.currentProfile() }.getOrNull().orEmpty() }
    // Board 41, "Seen": the dot clears on every device once the story was finished on one.
    val fresh = place?.finished != true
    val seen = remember(profile, r) { RecapSeen(context, profile).plays(r.year) }
    val more = if (RecapRules.inFinalRun(today) && seen >= 0 && r.totals.plays > seen) r.totals.plays - seen else 0L
    val view = remember(r) { RecapView(r) }
    val counted = remember(r) { RecapFormat.countedThrough(r, ZoneId.systemDefault()) }
    val line = when {
        more > 0 -> "$more more ${if (more == 1L) "play" else "plays"} since you last looked"
        r.soFar -> "So far, to $counted"
        else -> "Your ${r.year} is ready"
    }
    RecapSkin(view.tones(RecapRole.WELCOME)) {
        val scheme = MaterialTheme.colorScheme
        Surface(
            shape = RoundedCornerShape(32.dp),
            color = scheme.surface,
            modifier = modifier
                .fillMaxWidth()
                .padding(horizontal = (Grid.base * 2).dp)
                .clip(RoundedCornerShape(32.dp))
                .clickable(role = Role.Button, onClickLabel = "Open your ${r.year}") { open(r.year) }
                .semantics { contentDescription = "Your ${r.year} in music. $line." + if (fresh) " New." else "" },
        ) {
            Column(Modifier.fillMaxWidth().padding((Grid.base * 2.5f).dp), verticalArrangement = Arrangement.spacedBy((Grid.base * 1.5f).dp)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy((Grid.base * 2).dp)) {
                    Box(Modifier.size(MARK_DP.dp).background(scheme.primary, RecapShapes.cookie), contentAlignment = Alignment.Center) {
                        Headline(RecapWords.mark(r), 30, Modifier.width((MARK_DP - 28).dp), color = scheme.onPrimary, oneLine = true, align = TextAlign.Center)
                    }
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        if (fresh) Words("New", 13, 800, color = scheme.tertiary)
                        Headline(RecapWords.welcomeTitle(r), 24, maxLines = 3, smallest = 20, isHeading = true)
                        Words(line, 14, 600)
                    }
                }
                // The whole card is the button; this shows what a tap does.
                Row(
                    Modifier.clip(RoundedCornerShape(percent = 50)).background(scheme.primary).heightIn(min = 48.dp).padding(horizontal = 22.dp, vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Icon(Icons.play(), contentDescription = null, tint = scheme.onPrimary, modifier = Modifier.size(20.dp))
                    Words(if (fresh) "Play your year" else "Play it again", 16, 800, color = scheme.onPrimary)
                }
            }
        }
    }
}

private const val MARK_DP = 88

/**
 * Board 23: below the mixes, "Your recap" with every year this device keeps (locked past
 * years) and, in the season, this year's. Each opens its story.
 */
@Composable
fun RecapYearsSection(host: CoreHost, modifier: Modifier = Modifier) {
    val open = LocalOpenRecap.current
    val today = remember { LocalDate.now(ZoneId.systemDefault()) }
    var years by remember { mutableStateOf<List<Int>>(emptyList()) }
    // The monthly recaps: the month running and the one before.
    var months by remember { mutableStateOf<List<Int>>(emptyList()) }
    LaunchedEffect(Unit) {
        if (RecapStore.isGuest(host)) return@LaunchedEffect
        val kept = RecapStore.pastYears(host)
        suspend fun has(code: Int) =
            RecapStore.load(host, code).getOrNull()?.let { RecapPages.of(it).isNotEmpty() } == true
        val season = RecapRules.seasonYear(today)?.takeIf { has(it) }
        // This year's is offered in its season only, whatever a server keeps meanwhile.
        years = (listOfNotNull(season) + kept.filter { it < today.year }).distinct().sortedDescending()
        months = RecapPeriod.recentMonths(today).filter { has(it) }
    }
    if (years.isEmpty() && months.isEmpty()) return
    val type = LocalEncoreType.current
    val scheme = MaterialTheme.colorScheme
    Column(modifier.fillMaxWidth()) {
        Text("Your recap", style = type.sectionHeader, color = scheme.onSurface, modifier = Modifier.padding(vertical = Grid.base.dp).semantics { heading() })
        months.forEach { code ->
            val name = RecapPeriod.label(code)
            val running = RecapPeriod.monthOf(code) == today.monthValue
            RecapOpenRow(name.take(3), "Your $name", if (running) "So far" else "Your month in music") { open(code) }
        }
        years.forEach { y ->
            val soFar = y == RecapRules.seasonYear(today) && today.year == y
            RecapOpenRow("${y % 100}".padStart(2, '0'), "Your $y", if (soFar) "So far" else "Your year in music") { open(y) }
        }
    }
}

/** One recap to open: a short mark, its name and what it is. */
@Composable
private fun RecapOpenRow(mark: String, title: String, line: String, onOpen: () -> Unit) {
    val type = LocalEncoreType.current
    val scheme = MaterialTheme.colorScheme
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 64.dp)
            .clip(RoundedCornerShape(20.dp))
            .clickable(role = Role.Button, onClickLabel = "Open ${title.replaceFirstChar { it.lowercase() }}", onClick = onOpen)
            .padding(vertical = Grid.base.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(52.dp).background(scheme.primaryContainer, RecapShapes.cookie), contentAlignment = Alignment.Center) {
            Text(mark, style = type.sectionHeader, color = scheme.onPrimaryContainer)
        }
        Spacer(Modifier.width((Grid.base * 2).dp))
        Column(Modifier.weight(1f)) {
            Text(title, style = type.listRowTitle, color = scheme.onSurface)
            Text(line, style = type.caption, color = scheme.onSurfaceVariant)
        }
        Icon(Icons.chevron(), contentDescription = null, tint = scheme.onSurfaceVariant)
    }
}
