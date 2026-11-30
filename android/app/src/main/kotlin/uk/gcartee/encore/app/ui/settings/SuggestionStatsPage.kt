package uk.gcartee.encore.app.ui.settings

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.core.ShelfStat
import uk.gcartee.encore.core.SuggestionStats

/** The core's per-1,000 numbers as a percentage: 123 is "12.3%". */
fun perThousand(n: Int): String = "${n / 10}.${n % 10}%"

/** Distinct artists per 20 songs, from the core's tenfold number; 0 means under 20 plays. */
fun artistsPerTwenty(x10: Int): String = if (x10 <= 0) "Needs 20 plays" else "${x10 / 10}.${x10 % 10}"

/** Where the app's picks were played from, in words (the core names it as the play log does). */
fun shelfName(shelf: String): String {
    val words = shelf.replace(Regex("([a-z])([A-Z])"), "$1 $2").replace('_', ' ').lowercase().trim()
    return when (words) {
        "mix" -> "Mixes"
        "radio" -> "Radio"
        "smart shuffle" -> "Smart shuffle"
        "queue", "autoplay" -> "Autoplay"
        "" -> "Other"
        else -> words.replaceFirstChar { it.uppercase() }
    }
}

/**
 * Board 38, note 7, "How suggestions are doing": the last 4 weeks, for each place the app
 * chose songs. Worked out on this device and never sent anywhere.
 */
@Composable
fun SuggestionStatsPage(host: CoreHost, onBack: () -> Unit, contentPadding: PaddingValues) {
    val stats by produceState<Result<SuggestionStats>?>(null) {
        value = withContext(Dispatchers.IO) { runCatching { host.core.suggestionStats() } }
    }
    val device = deviceNoun()
    Page("How suggestions are doing", onBack, contentPadding) {
        item { Body("The songs Encore picked for you in the last 4 weeks. Worked out on this $device; nothing leaves it.") }
        val result = stats ?: return@Page
        val shelves = result.getOrNull()?.shelves
        when {
            shelves == null -> item { Body("Couldn't read the numbers.") }
            shelves.isEmpty() -> item { Body("Nothing yet. Play a mix, a radio or Autoplay and the numbers appear here.") }
            else -> shelves.forEach { shelf -> group(shelfName(shelf.shelf), statRows(shelf)) }
        }
    }
}

private fun statRows(s: ShelfStat): List<Row0> = listOf(
    Row0("Songs played", right = s.plays.toString()),
    Row0("Skipped early", "Lower is better", right = perThousand(s.earlySkipsPer1000.toInt())),
    Row0("Played through", "Higher is better", right = perThousand(s.finishedPer1000.toInt())),
    Row0("Different artists per 20 songs", right = artistsPerTwenty(s.artistsPer20X10.toInt())),
    Row0("Repeats", right = perThousand(s.repeatsPer1000.toInt())),
)
