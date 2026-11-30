package uk.gcartee.encore.app.ui.library

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import kotlinx.coroutines.launch
import uk.gcartee.encore.app.ui.components.AppActions
import uk.gcartee.encore.app.ui.settings.NameDialog
import uk.gcartee.encore.core.MixKind
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import uk.gcartee.encore.app.core.userMessage
import uk.gcartee.encore.app.ui.components.ActionSheet
import uk.gcartee.encore.app.ui.components.GroupRow
import uk.gcartee.encore.app.ui.components.IconDisc
import uk.gcartee.encore.app.ui.components.Icons
import uk.gcartee.encore.app.ui.components.LocalAppActions
import uk.gcartee.encore.app.ui.components.SHEET_ROW_GAP_DP
import uk.gcartee.encore.app.ui.components.SheetAction
import uk.gcartee.encore.app.ui.components.shareListText
import uk.gcartee.encore.app.ui.components.shareText
import uk.gcartee.encore.app.ui.home.HomeData
import uk.gcartee.encore.app.ui.home.shapeFor
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.core.MixPage
import uk.gcartee.encore.core.MixSummary
import uk.gcartee.encore.core.ReasonKind
import uk.gcartee.encore.core.StartedFrom
import uk.gcartee.encore.tokens.EncoreTokens.Grid

/**
 * Board 15, item 6, "Why these songs": the signals behind a mix in words, from each song's
 * reason. [reasons] has one entry per song (null: none given), the commonest first.
 */
fun mixSignals(reasons: List<ReasonKind?>, newToYou: Int): List<String> {
    val counted = reasons.filterNotNull().groupingBy { it }.eachCount().entries
        .sortedWith(compareByDescending<Map.Entry<ReasonKind, Int>> { it.value }.thenBy { it.key.name })
        .map { (kind, n) -> signalLine(kind, n) }
    val fresh = if (newToYou > 0) listOf(if (newToYou == 1) "1 song is new to you" else "$newToYou songs are new to you") else emptyList()
    return (counted + fresh).distinct()
}

private fun signalLine(kind: ReasonKind, n: Int): String {
    val songs = if (n == 1) "1 song" else "$n songs"
    return when (kind) {
        ReasonKind.FINISHED_OFTEN -> "$songs you usually play to the end"
        ReasonKind.PLAYED_TOGETHER -> "$songs you often play together"
        ReasonKind.TIME_OF_DAY -> "$songs you play at this time of day"
        ReasonKind.YOU_LIKED_IT -> "$songs you liked"
        ReasonKind.REDISCOVER -> "$songs you loved and haven't played lately"
        ReasonKind.SAME_ARTIST -> "$songs by artists you play"
        ReasonKind.SAME_GENRE -> "$songs from genres you play"
        else -> "$songs that fit what you've been playing"
    }
}

/**
 * A mix's menu, held on Home or the Mixes tab (boards 05 and 23): Play, Shuffle, Pin, Why
 * these songs, Share, new mixes and Hide.
 */
@Composable
fun MixMenu(data: HomeData, mix: MixSummary, onDismiss: () -> Unit) {
    val actions = LocalAppActions.current
    val host = actions.host
    val context = LocalContext.current
    val page by produceState<MixPage?>(null, mix.mixId) {
        value = withContext(Dispatchers.IO) { runCatching { host.core.mix(mix.mixId) }.getOrNull() }
    }
    var sheet by remember { mutableStateOf(true) }
    var why by remember { mutableStateOf(false) }
    var renaming by remember { mutableStateOf(false) }
    val tv = uk.gcartee.encore.app.ui.tv.isTv(context)
    val loaded = page ?: return
    if (sheet) {
        val songs = loaded.songs.map { it.song }
        val ids = songs.map { it.id }
        val play = Icons.play()
        val shuffle = Icons.shuffle()
        val pin = Icons.pin(mix.pinned)
        val info = Icons.info()
        val spark = Icons.spark()
        val share = Icons.share()
        val refresh = Icons.refresh()
        val hide = Icons.block()
        val edit = Icons.edit()
        val again = Icons.sync()
        ActionSheet(
            onDismiss = { sheet = false },
            header = { SheetHeader(mix.title, mix.subtitle) { Box(Modifier.size(56.dp).clip(shapeFor(mix.mixId))) { MosaicFill(mix.coverSongIds, Modifier.fillMaxSize()) } } },
            quick = listOf(
                SheetAction("Play", play) { actions.play(ids, 0, StartedFrom.MIX, mix.mixId, mix.title) },
                SheetAction("Shuffle", shuffle) { if (ids.isNotEmpty()) actions.play(ids, ids.indices.random(), StartedFrom.MIX, mix.mixId, mix.title, shuffle = true) },
                SheetAction(if (mix.pinned) "Unpin" else "Pin", pin) {
                    runCatching { host.core.pinMix(mix.mixId, !mix.pinned) }
                        .onSuccess { actions.background { data.load() } }
                        .onFailure { actions.toaster.show(it.userMessage()) }
                },
            ),
            groups = listOf(
                listOfNotNull(
                    SheetAction("Why these songs", info) { why = true },
                    SheetAction("Smart shuffle", spark) { actions.smartShuffle(ids, StartedFrom.MIX, mix.mixId, mix.title) },
                    if (tv) null else SheetAction("Share", share) { shareText(context, shareListText(mix.title, songs.map { it.title to it.artist })) },
                    SheetAction("Rename", edit) { renaming = true },
                    if (mix.kind == MixKind.CAPSULE) null else SheetAction("Regenerate this mix", again) { refreshOneMix(actions, mix.mixId) { data.load() } },
                    SheetAction("Make new mixes", refresh) { actions.background { data.load(regenerate = true) } },
                ),
                listOfNotNull(
                    // A time capsule is a record of its season, not one of today's mixes.
                    if (mix.kind == MixKind.CAPSULE) null else SheetAction("Hide this mix", hide, destructive = true) {
                        runCatching { host.core.hideMix(mix.mixId) }
                            .onSuccess {
                                actions.toaster.show("Hidden from today's mixes")
                                actions.background { data.load() }
                            }
                            .onFailure { actions.toaster.show(it.userMessage()) }
                    },
                ),
            ),
        )
    }
    LaunchedEffect(sheet, why, renaming) { if (!sheet && !why && !renaming) onDismiss() }
    if (why) WhyTheseSongsSheet(loaded) { why = false }
    if (renaming) RenameMixDialog(actions, mix.mixId, loaded.summary.title, onRenamed = { actions.background { data.load() } }) { renaming = false }
}

/** The listener's own name for a mix (`rename_mix`); an empty one brings the old name back. */
@Composable
internal fun RenameMixDialog(actions: AppActions, mixId: String, title: String, onRenamed: () -> Unit, onDismiss: () -> Unit) {
    val scope = rememberCoroutineScope()
    NameDialog(title = "Rename mix", initial = title, max = MIX_NAME_MAX, reset = "Use its own name", onDismiss = onDismiss) { name ->
        scope.launch {
            runCatching { withContext(Dispatchers.IO) { actions.host.core.renameMix(mixId, name.orEmpty()) } }
                .onSuccess { onRenamed() }
                .onFailure { actions.toaster.show(it.userMessage()) }
            onDismiss()
        }
    }
}

/** Regenerate on one mix (`refresh_mix`): other songs, the same name; the rest of the set stays. */
internal fun refreshOneMix(actions: AppActions, mixId: String, then: suspend () -> Unit) {
    actions.background {
        withContext(Dispatchers.IO) { runCatching { actions.host.core.refreshMix(mixId) } }
            .onSuccess {
                then()
                actions.toaster.show("Other songs in this mix")
            }
            .onFailure { actions.toaster.show(it.userMessage()) }
    }
}

/** Board 15, item 6: the signals in words and the songs that anchor the mix. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun WhyTheseSongsSheet(page: MixPage, onDone: () -> Unit) {
    val type = LocalEncoreType.current
    val scheme = MaterialTheme.colorScheme
    val lines = remember(page) { mixSignals(page.songs.map { it.reason?.kind }, page.songs.count { it.newToYou }) }
        .ifEmpty { listOf("Songs that fit what you've been playing") }
    // The songs it is built around: the first ones that are not new to you.
    val anchors = remember(page) { page.songs.filter { !it.newToYou }.take(ANCHORS).map { it.song } }
    ModalBottomSheet(onDismissRequest = onDone, containerColor = scheme.surfaceContainerLow) {
        Column(
            Modifier
                .navigationBarsPadding()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = (Grid.base * 2).dp)
                .padding(bottom = (Grid.base * 3).dp),
        ) {
            Text("Why these songs", style = type.sheetTitle, modifier = Modifier.padding(horizontal = Grid.base.dp).semantics { heading() })
            Text(page.summary.title, style = type.body, color = scheme.onSurfaceVariant, modifier = Modifier.padding(horizontal = Grid.base.dp))
            Spacer(Modifier.height((Grid.base * 2).dp))
            Column(verticalArrangement = Arrangement.spacedBy(SHEET_ROW_GAP_DP.dp)) {
                lines.forEachIndexed { i, line ->
                    GroupRow(first = i == 0, last = i == lines.lastIndex) {
                        IconDisc(Icons.spark())
                        Spacer(Modifier.width((Grid.base * 2).dp))
                        Text(line, style = type.listRowTitle.copy(fontSize = 16.sp), modifier = Modifier.weight(1f))
                    }
                }
            }
            if (anchors.isNotEmpty()) {
                Text("Built around", style = type.groupLabel, color = scheme.onSurfaceVariant, modifier = Modifier.padding(start = Grid.base.dp, top = (Grid.base * 2.5f).dp, bottom = Grid.base.dp))
                anchors.forEach { s -> Text("${s.title} · ${s.artist}", style = type.body, modifier = Modifier.padding(horizontal = Grid.base.dp, vertical = 2.dp)) }
            }
            Text("Nothing here is sent anywhere.", style = type.caption, color = scheme.onSurfaceVariant, modifier = Modifier.padding(start = Grid.base.dp, top = (Grid.base * 2).dp))
        }
    }
}

private const val ANCHORS = 3
private const val MIX_NAME_MAX = 60
