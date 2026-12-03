package uk.gcartee.encore.app.ui.library

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.ui.input.pointer.pointerHoverIcon
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.aspectRatio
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
import uk.gcartee.encore.app.ui.components.holdForCoverMenu
import uk.gcartee.encore.app.ui.components.topBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CornerSize
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ButtonGroupDefaults
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.FilledTonalIconToggleButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.LoadingIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.dp
import uk.gcartee.encore.app.core.CoreHost
import uk.gcartee.encore.app.core.userMessage
import uk.gcartee.encore.app.ui.components.AlbumTile
import uk.gcartee.encore.app.ui.components.ConnectedButtons
import uk.gcartee.encore.app.ui.components.GroupButton
import uk.gcartee.encore.app.ui.components.SystemBarIconsFor
import uk.gcartee.encore.app.ui.components.Artwork
import uk.gcartee.encore.app.ui.components.Haptic
import uk.gcartee.encore.app.ui.components.Icons
import uk.gcartee.encore.app.ui.components.LocalAppActions
import uk.gcartee.encore.app.ui.components.MenuExtra
import uk.gcartee.encore.app.ui.components.MenuPlace
import uk.gcartee.encore.app.ui.components.SongItem
import uk.gcartee.encore.app.ui.components.SwipeAction
import uk.gcartee.encore.app.ui.components.TILE_ART_DP
import uk.gcartee.encore.app.ui.components.describe
import uk.gcartee.encore.app.ui.components.formatLength
import uk.gcartee.encore.app.ui.components.rememberHaptics
import uk.gcartee.encore.app.ui.components.statusBarBacking
import uk.gcartee.encore.app.ui.nav.Route
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.app.ui.drag.DragPayload
import uk.gcartee.encore.app.ui.drag.DropPlace
import uk.gcartee.encore.app.ui.drag.Resolved
import uk.gcartee.encore.app.ui.drag.dropZone
import uk.gcartee.encore.app.ui.drag.insertionAt
import uk.gcartee.encore.core.ArtworkOf
import uk.gcartee.encore.core.ArtworkPalette
import uk.gcartee.encore.core.ChosenBy
import uk.gcartee.encore.core.MixPage
import uk.gcartee.encore.core.PlaylistDetail
import uk.gcartee.encore.core.Song
import uk.gcartee.encore.core.StartedFrom
import uk.gcartee.encore.tokens.EncoreTokens.AlbumGradient
import uk.gcartee.encore.tokens.EncoreTokens.Grid
import uk.gcartee.encore.tokens.EncoreTokens.Radius

/** A palette colour from the core ("3D0000" or "#3D0000"). */
fun paletteColor(hex: String): Color = Color(0xFF000000 or hex.removePrefix("#").toLong(16))

/**
 * A page's tint (board 08, item 2): the palette's base and text, else the theme. [themed]
 * is the no-artwork case, where Play takes the profile accent (board 08, States).
 */
data class PageTint(val field: Color, val content: Color, val secondary: Color, val themed: Boolean = false, val top: Color = field) {
    /**
     * Board 04, album and playlist pages: "the cover sits on one tint taken from the
     * palette, fading to the dark base". The tint is the palette's leading stop (contrast
     * clamped by the core), the base its dark field; the page is pinned, only the list scrolls.
     */
    // `this.field`: inside a getter a bare `field` is the backing field.
    val brush: Brush get() = Brush.verticalGradient(0f to top, FADE_END to this.field, 1f to this.field)
}

private const val FADE_END = 0.72f

@Composable
fun rememberTint(load: suspend () -> ArtworkPalette?, key: Any): PageTint {
    var palette by remember(key) { mutableStateOf<ArtworkPalette?>(null) }
    LaunchedEffect(key) { palette = runCatching { load() }.getOrNull() }
    val p = palette
    val field = p?.let { paletteColor(it.base) } ?: MaterialTheme.colorScheme.surface
    val top = p?.stops?.firstOrNull()?.let(::paletteColor) ?: field
    val content = p?.let { paletteColor(it.text) } ?: MaterialTheme.colorScheme.onSurface
    val secondary = if (p != null) content.copy(alpha = 0.72f) else MaterialTheme.colorScheme.onSurfaceVariant
    val fade = tween<Color>(AlbumGradient.crossfadeMs)
    return PageTint(
        animateColorAsState(field, fade, label = "field").value,
        animateColorAsState(content, fade, label = "content").value,
        animateColorAsState(secondary, fade, label = "secondary").value,
        themed = p == null,
        top = animateColorAsState(top, fade, label = "top").value,
    )
}

@Composable
fun rememberAlbumTint(host: CoreHost, albumId: Long): PageTint = rememberTint({ host.core.albumPalette(albumId) }, albumId)

/** A page header (boards 08 and 15): back, the cover, title, subtitle lines, Play and Shuffle. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
internal fun Header(
    tint: PageTint,
    title: String,
    subtitle: String?,
    meta: String?,
    onBack: () -> Unit,
    onPlay: (() -> Unit)?,
    onShuffle: (() -> Unit)?,
    onSubtitle: (() -> Unit)? = null,
    trailing: (@Composable () -> Unit)? = null,
    third: GroupButton? = null,
    onSmartShuffle: (() -> Unit)? = null,
    cover: @Composable () -> Unit,
) {
    val type = LocalEncoreType.current
    val haptics = rememberHaptics()
    Column(Modifier.fillMaxWidth().topBarsPadding().padding(horizontal = (Grid.base * 2).dp)) {
        // The same 16 dp above the buttons as beside them, so they sit square in a pane's
        // rounded corner on tablets and below the status bar on phones.
        Row(Modifier.fillMaxWidth().padding(top = (Grid.base * 2).dp, bottom = Grid.base.dp), verticalAlignment = Alignment.CenterVertically) {
            // Item 1: tonal rounded-square buttons over the tinted page, rounding when pressed.
            uk.gcartee.encore.app.ui.input.HoverTip("Back (Esc)") {
                PageButton(tint, onBack) { Icon(Icons.back(), contentDescription = "Back") }
            }
            Spacer(Modifier.weight(1f))
            trailing?.invoke()
        }
        // A TV is only 540 dp tall: a small cover keeps the title above the mini player.
        val tv = uk.gcartee.encore.app.ui.tv.LocalTv.current
        Box(Modifier.align(Alignment.CenterHorizontally).widthIn(max = (if (tv) TV_COVER_DP else COVER_DP).dp).fillMaxWidth(0.72f)) { cover() }
        Spacer(Modifier.height((Grid.base * if (tv) 1.5f else 3f).dp))
        Text(title, style = type.collectionTitle, color = tint.content, modifier = Modifier.semantics { heading() })
        subtitle?.let {
            // Item 3: the artist link, the full text width plus 8 dp of padding.
            Text(
                it,
                style = type.nowPlayingSubtitle,
                color = tint.content.copy(alpha = 0.86f),
                // At least Android's 48 dp touch target (release pass, 27 November 2026: it was 40).
                modifier = Modifier
                    .let { m -> if (onSubtitle != null) m.pointerHoverIcon(androidx.compose.ui.input.pointer.PointerIcon.Hand).clickable(onClick = onSubtitle).heightIn(min = 48.dp) else m }
                    .padding(vertical = Grid.base.dp),
            )
        }
        meta?.let { Text(it, style = type.body, color = tint.secondary) }
        Spacer(Modifier.height((Grid.base * 2).dp))
        if (onPlay != null || onShuffle != null) {
            // Item 4: one connected group; the pressed button rounds fully and widens.
            ShuffleChoices(onShuffle = { onShuffle?.invoke() }, onSmart = { onSmartShuffle?.invoke() }) { hold ->
            ConnectedButtons(
                listOfNotNull(
                    // Play is the widest, Download an icon at the end (boards 08 and 24).
                    if (tint.themed) {
                        GroupButton("Play", MaterialTheme.colorScheme.primary, MaterialTheme.colorScheme.onPrimary, icon = Icons.play(), weight = PLAY_WEIGHT, enabled = onPlay != null) { onPlay?.invoke() }
                    } else {
                        GroupButton("Play", tint.content, tint.field, icon = Icons.play(), weight = PLAY_WEIGHT, enabled = onPlay != null) { onPlay?.invoke() }
                    },
                    if (tint.themed) {
                        GroupButton("Shuffle", MaterialTheme.colorScheme.secondaryContainer, MaterialTheme.colorScheme.onSecondaryContainer, icon = Icons.shuffle(), enabled = onShuffle != null, onHold = if (onSmartShuffle == null) null else hold) { onShuffle?.invoke() }
                    } else {
                        GroupButton("Shuffle", tint.content.copy(alpha = 0.16f), tint.content, icon = Icons.shuffle(), enabled = onShuffle != null, onHold = if (onSmartShuffle == null) null else hold) { onShuffle?.invoke() }
                    },
                    third,
                ),
                height = BUTTON_DP.dp,
                // Not from edge to edge of a desktop window.
                modifier = Modifier.widthIn(max = BUTTONS_MAX_DP.dp),
            )
            }
            Spacer(Modifier.height((Grid.base * 2).dp))
        }
    }
}

private const val BUTTONS_MAX_DP = 560

private fun songs(n: Int) = if (n == 1) "1 song" else "$n songs"

/** The icon-only end of a page's button group: Download (board 08) or Pin (board 15). */
@Composable
private fun iconButton(tint: PageTint, icon: androidx.compose.ui.graphics.painter.Painter, description: String, filled: Boolean = false, onClick: () -> Unit): GroupButton = when {
    filled && tint.themed -> GroupButton(null, MaterialTheme.colorScheme.primary, MaterialTheme.colorScheme.onPrimary, icon = icon, description = description, weight = ICON_WEIGHT, onClick = onClick)
    filled -> GroupButton(null, tint.content, tint.field, icon = icon, description = description, weight = ICON_WEIGHT, onClick = onClick)
    tint.themed -> GroupButton(null, MaterialTheme.colorScheme.secondaryContainer, MaterialTheme.colorScheme.onSecondaryContainer, icon = icon, description = description, weight = ICON_WEIGHT, onClick = onClick)
    else -> GroupButton(null, tint.content.copy(alpha = 0.16f), tint.content, icon = icon, description = description, weight = ICON_WEIGHT, onClick = onClick)
}

/**
 * Board 08's Download, the group's icon end: an arrow, a wavy ring that fills as songs
 * arrive (tap pauses), a filled check when saved (tap asks to remove), or the error
 * mark (tap retries). Filled like Pin once everything is here.
 */
@Composable
internal fun downloadButton(tint: PageTint, item: uk.gcartee.encore.core.DownloadedItem?, onClick: () -> Unit): GroupButton {
    val saved = item?.state == uk.gcartee.encore.core.DownloadState.SAVED
    val (container, content) = when {
        saved && tint.themed -> MaterialTheme.colorScheme.primary to MaterialTheme.colorScheme.onPrimary
        saved -> tint.content to tint.field
        tint.themed -> MaterialTheme.colorScheme.secondaryContainer to MaterialTheme.colorScheme.onSecondaryContainer
        else -> tint.content.copy(alpha = 0.16f) to tint.content
    }
    return GroupButton(
        null,
        container,
        content,
        description = uk.gcartee.encore.app.ui.components.downloadLabel(item, uk.gcartee.encore.app.ui.components.LocalDownloads.current.waitReason),
        weight = ICON_WEIGHT,
        custom = { c -> uk.gcartee.encore.app.ui.components.DownloadGlyph(item, c) },
        onClick = onClick,
    )
}

/** Board 08's quiet line under the header: "7 of 12 saved". */
@Composable
internal fun DownloadLine(item: uk.gcartee.encore.core.DownloadedItem?, tint: PageTint) {
    val line = uk.gcartee.encore.app.ui.components.downloadLine(item, uk.gcartee.encore.app.ui.components.LocalDownloads.current.waitReason) ?: return
    Text(line, style = LocalEncoreType.current.caption, color = tint.secondary, modifier = Modifier.padding(horizontal = (Grid.base * 2).dp, vertical = 4.dp))
}

/** The head of an album's or mix's action sheet: its cover, title and one line. */
@Composable
internal fun SheetHeader(title: String, line: String?, cover: @Composable () -> Unit) {
    val type = LocalEncoreType.current
    Row(verticalAlignment = Alignment.CenterVertically) {
        cover()
        Spacer(Modifier.width((Grid.base * 2).dp))
        Column(Modifier.weight(1f)) {
            Text(title, style = type.sectionHeader, maxLines = 2, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
            line?.let { Text(it, style = type.body, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis) }
        }
    }
}

/** Board 08, item 1: Back and More, tonal rounded squares that round fully when pressed. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun PageButton(tint: PageTint, onClick: () -> Unit, content: @Composable () -> Unit) {
    FilledTonalIconButton(
        onClick = onClick,
        shapes = IconButtonDefaults.shapes(RoundedCornerShape(PAGE_BUTTON_RADIUS_DP.dp), RoundedCornerShape(50)),
        colors = IconButtonDefaults.filledTonalIconButtonColors(containerColor = tint.content.copy(alpha = 0.14f), contentColor = tint.content),
        modifier = Modifier.size(PAGE_BUTTON_DP.dp),
    ) { content() }
}


/** Board 08. */
@Composable
fun AlbumScreen(host: CoreHost, albumId: Long, playingSongId: Long?, onBack: () -> Unit, contentPadding: PaddingValues) {
    val actions = LocalAppActions.current
    val detail = remember(albumId) { runCatching { host.core.album(albumId) }.getOrNull() }
    val tint = rememberAlbumTint(host, albumId)
    if (detail == null) {
        EmptyState("This album isn't in your library", "It may have been removed from the server.")
        return
    }
    val album = detail.album
    val ids = remember(detail) { detail.songs.map { it.id } }
    val multiDisc = remember(detail) { detail.songs.mapNotNull { it.discNumber }.distinct().size > 1 }
    SystemBarIconsFor(tint.top)
    // Mock-up 46: the whole album to a playlist in one go, or pick songs from it.
    uk.gcartee.encore.app.ui.components.SelectableSongs(detail.songs, label = album.title)
    val selection = uk.gcartee.encore.app.ui.components.LocalSongSelection.current
    var addAll by remember { mutableStateOf(false) }
    if (addAll) uk.gcartee.encore.app.ui.components.AddToPlaylistSheet(detail.songs) { addAll = false }
    val download = uk.gcartee.encore.app.ui.components.LocalDownloads.current.album(album.id)
    val target = uk.gcartee.encore.app.core.albumTarget(album.id)
    var removing by remember { mutableStateOf(false) }
    if (removing) {
        uk.gcartee.encore.app.ui.components.RemoveFromLibrarySheet(
            album.title,
            // The page is left once the songs are gone; a refusal (Guest) stays on it.
            onRemove = { actions.removeFromLibrary(detail.songs, album.title, then = onBack) },
        ) { removing = false }
    }
    var confirmRemove by remember { mutableStateOf(false) }
    // Board 08, item 2: holding the cover offers Share and Save image.
    val context = androidx.compose.ui.platform.LocalContext.current
    val tv = uk.gcartee.encore.app.ui.tv.isTv(context)
    val shareAlbum = { uk.gcartee.encore.app.ui.components.shareText(context, uk.gcartee.encore.app.ui.components.shareAlbumText(album.title, album.artist, album.year)); Unit }
    val saveCover = uk.gcartee.encore.app.ui.components.rememberCoverSaver(ArtworkOf.ALBUM, listOf(album.id))
    var coverMenu by remember { mutableStateOf(false) }
    if (coverMenu) uk.gcartee.encore.app.ui.components.CoverSheet({ coverMenu = false }, shareAlbum) { saveCover(album.title) }
    // A search of the whole library: off the main thread, so the page opens at once and the
    // row fills in when it is ready (owner, 23 November 2026: pages felt laggy).
    val more by androidx.compose.runtime.produceState(emptyList<uk.gcartee.encore.core.AlbumSummary>(), album.id) {
        value = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
            runCatching { host.core.search(album.artist).albums.filter { it.artist == album.artist && it.id != album.id }.take(12) }.getOrDefault(emptyList())
        }
    }
    val type = LocalEncoreType.current
    Box(Modifier.fillMaxSize().background(tint.brush)) {
        val list = androidx.compose.foundation.lazy.rememberLazyListState()
        LazyColumn(Modifier.statusBarBacking(list, tint.top), state = list, contentPadding = PaddingValues(bottom = contentPadding.calculateBottomPadding() + (Grid.base * 2).dp)) {
            item {
                Header(
                    tint,
                    album.title,
                    album.artist,
                    listOfNotNull(album.year?.toString(), songs(album.songCount.toInt()), formatLength(album.durationMs)).joinToString(" · "),
                    onBack,
                    onPlay = { actions.play(ids, 0, StartedFrom.ALBUM, album.id.toString(), album.title) },
                    onShuffle = { actions.play(ids, ids.indices.random(), StartedFrom.ALBUM, album.id.toString(), album.title, shuffle = true) },
                    onSubtitle = { detail.songs.firstOrNull()?.let(actions::goToArtist) },
                    onSmartShuffle = { actions.smartShuffle(ids, StartedFrom.ALBUM, album.id.toString(), album.title) },
                    // An album on this phone has nothing to download (mock-up 49).
                    third = if (album.onDevice) null else downloadButton(tint, download) { actions.tapDownload(target, album.title, download) { confirmRemove = true } },
                    trailing = {
                        var open by remember { mutableStateOf(false) }
                        Box {
                            PageButton(tint, { open = true }) { Icon(Icons.more(), contentDescription = "More") }
                            // Item 1's More, in the app's one action sheet.
                            if (open) {
                                val next = Icons.playNext()
                                val queue = Icons.queue()
                                val downloadIcon = if (download == null) Icons.download() else Icons.delete()
                                val artistIcon = Icons.artist()
                                val addIcon = Icons.playlistAdd()
                                val selectIcon = Icons.check()
                                val radioIcon = Icons.radio()
                                val sparkIcon = Icons.spark()
                                val shareIcon = Icons.share()
                                val imageIcon = Icons.download()
                                val removeIcon = Icons.delete()
                                uk.gcartee.encore.app.ui.components.ActionSheet(
                                    onDismiss = { open = false },
                                    header = { SheetHeader(album.title, album.artist) { Artwork(ArtworkOf.ALBUM, album.id, 56.dp, Modifier.size(56.dp), cornerRadius = 14.dp) } },
                                    quick = listOfNotNull(
                                        uk.gcartee.encore.app.ui.components.SheetAction("Play next", next) { actions.playNext(detail.songs) },
                                        uk.gcartee.encore.app.ui.components.SheetAction("Add to queue", queue) { actions.addToQueue(detail.songs) },
                                        // Board 13: Download becomes Remove download once kept. An album
                                        // on this phone has nothing to download (mock-up 49).
                                        if (album.onDevice) {
                                            null
                                        } else {
                                            uk.gcartee.encore.app.ui.components.SheetAction(if (download == null) "Download" else "Remove download", downloadIcon) {
                                                if (download == null) actions.download(target, album.title) else confirmRemove = true
                                            }
                                        },
                                    ),
                                    groups = listOf(
                                        listOfNotNull(
                                            uk.gcartee.encore.app.ui.components.SheetAction("Add all to a playlist", addIcon) { addAll = true },
                                            selection?.let { sel -> uk.gcartee.encore.app.ui.components.SheetAction("Select songs", selectIcon) { sel.start() } },
                                            uk.gcartee.encore.app.ui.components.SheetAction("Go to artist", artistIcon) { detail.songs.firstOrNull()?.let(actions::goToArtist) },
                                            uk.gcartee.encore.app.ui.components.SheetAction("Start radio", radioIcon) { actions.startRadio(uk.gcartee.encore.core.RadioSeed.ALBUM, album.id, album.title) },
                                            if (!uk.gcartee.encore.app.wear.WearLink.watchReachable) null else uk.gcartee.encore.app.ui.components.SheetAction("Keep on watch", queue) { actions.keepOnWatch(detail.songs) },
                                            uk.gcartee.encore.app.ui.components.SheetAction("Smart shuffle", sparkIcon) { actions.smartShuffle(ids, StartedFrom.ALBUM, album.id.toString(), album.title) },
                                            if (tv) null else uk.gcartee.encore.app.ui.components.SheetAction("Share", shareIcon) { shareAlbum() },
                                            if (tv) null else uk.gcartee.encore.app.ui.components.SheetAction("Save cover image", imageIcon) { saveCover(album.title) },
                                        ),
                                        listOf(uk.gcartee.encore.app.ui.components.SheetAction("Remove from Library", removeIcon, destructive = true) { removing = true }),
                                    ),
                                )
                            }
                        }
                    },
                ) {
                    Box(Modifier.holdForCoverMenu(!tv) { coverMenu = true }) {
                        Artwork(ArtworkOf.ALBUM, album.id, COVER_DP.dp, Modifier.fillMaxWidth(), cornerRadius = COVER_RADIUS_DP.dp)
                    }
                }
                // States: a partial album; partly downloaded ("7 of 12 saved").
                if (detail.songs.size.toUInt() < album.songCount) {
                    Text("${detail.songs.size} of ${album.songCount} songs in your library", style = type.caption, color = tint.secondary, modifier = Modifier.padding(horizontal = (Grid.base * 2).dp))
                }
                DownloadLine(download, tint)
            }
            itemsIndexed(detail.songs, key = { _, s -> s.id }) { i, song ->
                val disc = song.discNumber
                if (multiDisc && disc != null && (i == 0 || detail.songs[i - 1].discNumber != disc)) {
                    Text("Disc $disc", style = type.groupLabel, color = tint.secondary, modifier = Modifier.padding(start = (Grid.base * 2).dp, top = (Grid.base * 2).dp, bottom = 4.dp).semantics { heading() })
                }
                // Item 5: a tap plays the song and queues the rest of the album.
                SongItem(
                    song,
                    playing = song.id == playingSongId,
                    onClick = { actions.play(ids, i, StartedFrom.ALBUM, album.id.toString(), album.title) },
                    trackNumber = song.trackNumber?.toInt() ?: (i + 1),
                    place = MenuPlace(onAlbum = album.id),
                    contentColor = tint.content,
                    secondaryColor = tint.secondary,
                    rowColor = Color.Transparent,
                )
                HorizontalDivider(Modifier.padding(horizontal = (Grid.base * 2).dp), color = tint.content.copy(alpha = 0.12f))
            }
            // Footer: release info, then More by this artist.
            item {
                Text(
                    listOfNotNull(album.year?.let { "Released $it" }, songs(album.songCount.toInt()) + ", " + formatLength(album.durationMs)).joinToString("\n"),
                    style = type.caption,
                    color = tint.secondary,
                    modifier = Modifier.padding((Grid.base * 2).dp),
                )
            }
            if (more.isNotEmpty()) {
                item { SectionTitle("More by ${album.artist}", tint.content) }
                item {
                    LazyRow(contentPadding = PaddingValues(horizontal = (Grid.base * 2).dp), horizontalArrangement = Arrangement.spacedBy((Grid.base * 2).dp)) {
                        items(more, key = { it.id }) { a ->
                            var menu by remember { mutableStateOf(false) }
                            AlbumTile(a, onClick = { actions.open(Route.Album(a.id)) }, onLongClick = { menu = true }, modifier = Modifier.width(ROW_TILE_DP.dp))
                            if (menu) AlbumSheet(host, a) { menu = false }
                        }
                    }
                }
            }
        }
    }
    if (confirmRemove) {
        uk.gcartee.encore.app.ui.components.ConfirmRemoveDownload(album.title, onConfirm = { actions.removeDownload(target, album.title) }, onDismiss = { confirmRemove = false })
    }
}

/** A playlist. A song that left the library stays listed, dimmed (board 20, item 5). */
@Composable
fun PlaylistScreen(host: CoreHost, playlistId: Long, playingSongId: Long?, onBack: () -> Unit, contentPadding: PaddingValues) {
    val actions = LocalAppActions.current
    val type = LocalEncoreType.current
    var version by remember { mutableIntStateOf(0) }
    val remote by host.remoteChanges.collectAsState()
    val detail: PlaylistDetail? = remember(playlistId, version, remote) { runCatching { host.core.playlist(playlistId) }.getOrNull() }
    // Board 04: the page takes a tint from a palette: its first song's album, the top-left
    // of its cover.
    val firstAlbum = detail?.entries?.firstNotNullOfOrNull { it.song?.albumId }
    val tint = rememberTint({ firstAlbum?.let { host.core.albumPalette(it) } }, playlistId to firstAlbum)
    if (detail == null) {
        EmptyState("This playlist isn't in your library", "It may have been removed from the server.")
        return
    }
    var reordering by remember(playlistId) { mutableStateOf(false) }
    if (reordering) {
        ReorderPlaylist(host, detail, onChanged = { version++ }, onDone = { reordering = false }, contentPadding = contentPadding)
        return
    }
    SystemBarIconsFor(tint.top)
    val playable = remember(detail) { detail.entries.mapNotNull { it.song } }
    val ids = remember(playable) { playable.map { it.id } }
    val cover = remember(detail) { runCatching { host.core.playlistCover(playlistId) }.getOrDefault(emptyList()) }
    val name = detail.playlist.name
    // Mock-up 46: picked songs can leave this playlist together, with one Undo.
    val removePicked: (List<uk.gcartee.encore.core.Song>) -> Unit = remember(detail) {
        { picked ->
            val wanted = picked.mapTo(HashSet()) { it.id }
            val positions = detail.entries.filter { e -> e.song?.id?.let { it in wanted } == true }.map { it.position }
            if (positions.isNotEmpty()) {
                runCatching { host.core.removeFromPlaylist(playlistId, positions) }
                    .onSuccess { r ->
                        version++
                        val n = positions.size
                        actions.toaster.show(if (n == 1) "Removed 1 song from $name" else "Removed $n songs from $name") { r.editId?.let { runCatching { host.core.undo(it) } }; version++ }
                    }
                    .onFailure { actions.toaster.show(it.userMessage()) }
            }
        }
    }
    uk.gcartee.encore.app.ui.components.SelectableSongs(playable, removePicked, label = name)
    val selection = uk.gcartee.encore.app.ui.components.LocalSongSelection.current
    var addAll by remember { mutableStateOf(false) }
    if (addAll) uk.gcartee.encore.app.ui.components.AddToPlaylistSheet(playable) { addAll = false }
    val removeIcon = Icons.remove()
    val download = uk.gcartee.encore.app.ui.components.LocalDownloads.current.playlist(playlistId)
    val target = uk.gcartee.encore.app.core.playlistTarget(playlistId)
    var confirmRemove by remember { mutableStateOf(false) }
    var renaming by remember { mutableStateOf(false) }
    // Owner, 24 November 2026: "we need to be able to delete playlists". The same dialogs as
    // the playlist's press-and-hold menu (PlaylistTools.kt).
    var deleting by remember { mutableStateOf(false) }
    if (deleting) DeletePlaylistDialog(host, playlistId, name, onDismiss = { deleting = false }, onDeleted = onBack)
    if (renaming) RenamePlaylistDialog(host, playlistId, name) { renamed -> renaming = false; if (renamed) version++ }
    // Board 43: a drop between rows lands there; elsewhere on the page it adds to the end.
    val rows = androidx.compose.foundation.lazy.rememberLazyListState()
    val count = detail.entries.size
    Box(Modifier.fillMaxSize().background(tint.brush)) {
        LazyColumn(
            Modifier.dropZone("playlist-page-$playlistId", list = rows) { at, _ ->
                val gap = rows.insertionAt(at) { key -> (key as? String)?.substringAfter('-', "")?.toIntOrNull() }
                if (gap == null || gap.first >= count) {
                    Resolved(DropPlace.Playlist(playlistId, name), gap?.second)
                } else {
                    Resolved(DropPlace.Playlist(playlistId, name, detail.entries[gap.first].position.toInt()), gap.second)
                }
            }.statusBarBacking(rows, tint.top),
            state = rows,
            contentPadding = PaddingValues(bottom = contentPadding.calculateBottomPadding() + (Grid.base * 2).dp),
        ) {
            item {
                Header(
                    tint,
                    name,
                    null,
                    "${songs(detail.playlist.songCount.toInt())} · ${formatLength(detail.playlist.durationMs)}",
                    onBack,
                    onPlay = if (ids.isEmpty()) null else ({ actions.play(ids, 0, StartedFrom.PLAYLIST, playlistId.toString(), name) }),
                    onShuffle = if (ids.isEmpty()) null else ({ actions.play(ids, ids.indices.random(), StartedFrom.PLAYLIST, playlistId.toString(), name, shuffle = true) }),
                    third = downloadButton(tint, download) { actions.tapDownload(target, name, download) { confirmRemove = true } },
                    onSmartShuffle = { actions.smartShuffle(ids, StartedFrom.PLAYLIST, playlistId.toString(), name) },
                    trailing = {
                        // More: Play next, Add to queue and Rename (owner, 24 November 2026:
                        // there was no way to rename a playlist). The new name goes to the
                        // server like every playlist edit, so every device gets it.
                        var open by remember { mutableStateOf(false) }
                        Box {
                            PageButton(tint, { open = true }) { Icon(Icons.more(), contentDescription = "More") }
                            if (open) {
                                val next = Icons.playNext()
                                val queue = Icons.queue()
                                val editIcon = Icons.edit()
                                val addIcon = Icons.playlistAdd()
                                val selectIcon = Icons.check()
                                val deleteIcon = Icons.delete()
                                val orderIcon = Icons.dragHandle()
                                val radioIcon = Icons.radio()
                                val sparkIcon = Icons.spark()
                                uk.gcartee.encore.app.ui.components.ActionSheet(
                                    onDismiss = { open = false },
                                    header = { SheetHeader(name, songs(detail.playlist.songCount.toInt())) { Box(Modifier.size(56.dp).clip(RoundedCornerShape(14.dp))) { PlaylistCover(playlistId, Modifier.fillMaxSize()) } } },
                                    quick = listOf(
                                        uk.gcartee.encore.app.ui.components.SheetAction("Play next", next) { actions.playNext(playable) },
                                        uk.gcartee.encore.app.ui.components.SheetAction("Add to queue", queue) { actions.addToQueue(playable) },
                                    ),
                                    groups = listOf(
                                        listOfNotNull(
                                            if (playable.isEmpty()) null else uk.gcartee.encore.app.ui.components.SheetAction("Add all to a playlist", addIcon) { addAll = true },
                                            if (playable.isEmpty()) null else selection?.let { sel -> uk.gcartee.encore.app.ui.components.SheetAction("Select songs", selectIcon) { sel.start() } },
                                            if (playable.isEmpty()) null else uk.gcartee.encore.app.ui.components.SheetAction("Start radio", radioIcon) { actions.startRadio(uk.gcartee.encore.core.RadioSeed.PLAYLIST, playlistId, name) },
                                            if (playable.isEmpty() || !uk.gcartee.encore.app.wear.WearLink.watchReachable) null else uk.gcartee.encore.app.ui.components.SheetAction("Keep on watch", queue) { actions.keepOnWatch(playable) },
                                            if (playable.isEmpty()) null else uk.gcartee.encore.app.ui.components.SheetAction("Smart shuffle", sparkIcon) { actions.smartShuffle(ids, StartedFrom.PLAYLIST, playlistId.toString(), name) },
                                            if (detail.entries.size < 2) null else uk.gcartee.encore.app.ui.components.SheetAction("Reorder songs", orderIcon) { reordering = true },
                                            uk.gcartee.encore.app.ui.components.SheetAction("Rename", editIcon) { renaming = true },
                                        ),
                                        listOf(uk.gcartee.encore.app.ui.components.SheetAction("Delete playlist", deleteIcon, destructive = true) { deleting = true }),
                                    ),
                                )
                            }
                        }
                    },
                ) {
                    // A mix of its albums (owner, 30 November 2026), never the server's picture.
                    if (cover.isEmpty()) {
                        PlaylistCover(playlistId, Modifier.size(TV_COVER_DP.dp).clip(RoundedCornerShape(COVER_RADIUS_DP.dp)))
                    } else {
                        Mosaic(cover)
                    }
                }
                DownloadLine(download, tint)
            }
            if (detail.entries.isEmpty()) item { EmptyState("This playlist is empty", "Add songs from their menu, Add to Playlist.") }
            itemsIndexed(detail.entries, key = { i, e -> "${e.position}-$i" }) { _, entry ->
                val remove = SwipeAction("Remove", destructive = true, icon = { removeIcon }) {
                    runCatching { host.core.removeFromPlaylist(playlistId, listOf(entry.position)) }
                        .onSuccess { r ->
                            version++
                            actions.toaster.show("Removed from $name") { r.editId?.let { runCatching { host.core.undo(it) } }; version++ }
                        }
                        .onFailure { actions.toaster.show(it.userMessage()) }
                }
                val song = entry.song
                if (song == null) {
                    Text(
                        "A song that's no longer in your library",
                        style = type.body,
                        color = tint.secondary.copy(alpha = 0.6f),
                        modifier = Modifier.fillMaxWidth().padding(horizontal = (Grid.base * 2).dp, vertical = (Grid.base * 2).dp),
                    )
                } else {
                    SongItem(
                        song,
                        playing = song.id == playingSongId,
                        onClick = { actions.play(ids, playable.indexOf(song).coerceAtLeast(0), StartedFrom.PLAYLIST, playlistId.toString(), name) },
                        place = MenuPlace(extra = listOf(MenuExtra("Remove from this playlist", destructive = true) { remove.perform() })),
                        contentColor = tint.content,
                        secondaryColor = tint.secondary,
                        rowColor = Color.Transparent,
                        toStart = remove,
                        drag = { DragPayload.Songs(listOf(song), playlistId = playlistId, position = entry.position.toInt()) },
                    )
                }
            }
        }
    }
    if (confirmRemove) {
        uk.gcartee.encore.app.ui.components.ConfirmRemoveDownload(name, onConfirm = { actions.removeDownload(target, name) }, onDismiss = { confirmRemove = false })
    }
}

/**
 * Board 15, a Made for you mix: a 2x2 mosaic of four of its songs' covers, tinted from
 * the first; a plain description and when it was made; Play and Shuffle; Pin (the button
 * fills); each song with one reason; swipe left is Not in this mix, right Play Next.
 */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
fun MixScreen(host: CoreHost, mixId: String, playingSongId: Long?, onBack: () -> Unit, contentPadding: PaddingValues) {
    val actions = LocalAppActions.current
    var version by remember { mutableIntStateOf(0) }
    // A mix can be made as it opens (a mood's): off the main thread. Until the first answer the
    // page is blank, then it keeps the last one while a change reloads it.
    var loaded by remember(mixId) { mutableStateOf(false) }
    val latest: MixPage? by androidx.compose.runtime.produceState<MixPage?>(null, mixId, version) {
        value = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { runCatching { host.core.mix(mixId) }.getOrNull() }
        loaded = true
    }
    if (!loaded) {
        Box(Modifier.fillMaxSize())
        return
    }
    val page = latest
    if (page == null) {
        EmptyState("This mix has been replaced", "Today's mixes are on the Mixes tab.")
        return
    }
    val summary = page.summary
    val first = summary.coverSongIds.firstOrNull()
    val firstSong = remember(first) { first?.let { runCatching { host.core.song(it) }.getOrNull() } }
    val tint = rememberTint({ firstSong?.albumId?.let { host.core.albumPalette(it) } }, first ?: 0L)
    // Board 15: the page sits on the same moving field as Now Playing, from the cover's palette.
    val field = uk.gcartee.encore.app.ui.player.rememberFieldColours(host, firstSong?.albumId)
    SystemBarIconsFor(field.base)
    val ids = remember(page) { page.songs.map { it.song.id } }
    val mixSongs = remember(page) { page.songs.map { it.song } }
    uk.gcartee.encore.app.ui.components.SelectableSongs(mixSongs, label = summary.title)
    var pinned by remember(summary.pinned) { mutableStateOf(summary.pinned) }
    val notIcon = Icons.block()
    val download = uk.gcartee.encore.app.ui.components.LocalDownloads.current.mix(mixId)
    val target = uk.gcartee.encore.app.core.mixTarget(mixId)
    var confirmRemove by remember { mutableStateOf(false) }
    val context = androidx.compose.ui.platform.LocalContext.current
    val tv = uk.gcartee.encore.app.ui.tv.isTv(context)
    val shareMix = { uk.gcartee.encore.app.ui.components.shareText(context, uk.gcartee.encore.app.ui.components.shareListText(summary.title, mixSongs.map { it.title to it.artist })); Unit }
    val saveCover = uk.gcartee.encore.app.ui.components.rememberCoverSaver(ArtworkOf.SONG, summary.coverSongIds)
    var coverMenu by remember { mutableStateOf(false) }
    if (coverMenu) uk.gcartee.encore.app.ui.components.CoverSheet({ coverMenu = false }, shareMix) { saveCover(summary.title) }
    var why by remember { mutableStateOf(false) }
    if (why) WhyTheseSongsSheet(page) { why = false }
    var renaming by remember { mutableStateOf(false) }
    if (renaming) RenameMixDialog(actions, mixId, summary.title, onRenamed = { version++ }) { renaming = false }
    val capsule = summary.kind == uk.gcartee.encore.core.MixKind.CAPSULE
    Box(Modifier.fillMaxSize().background(field.base)) {
        uk.gcartee.encore.app.ui.player.AlbumField(field, Modifier.matchParentSize())
        val list = androidx.compose.foundation.lazy.rememberLazyListState()
        LazyColumn(Modifier.statusBarBacking(list, field.base), state = list, contentPadding = PaddingValues(bottom = contentPadding.calculateBottomPadding() + (Grid.base * 2).dp)) {
            item {
                Header(
                    tint,
                    summary.title,
                    summary.subtitle,
                    "${songs(summary.songCount.toInt())} · ${madeWhen(summary.madeUtcMs)}",
                    onBack,
                    onPlay = { actions.play(ids, 0, StartedFrom.MIX, mixId, summary.title) },
                    onShuffle = { actions.play(ids, ids.indices.random(), StartedFrom.MIX, mixId, summary.title, shuffle = true) },
                    onSmartShuffle = { actions.smartShuffle(ids, StartedFrom.MIX, mixId, summary.title) },
                    // Item 4: Pin ends the group and fills when pinned.
                    third = iconButton(tint, Icons.pin(pinned), if (pinned) "Unpin" else "Pin", filled = pinned) {
                        val on = !pinned
                        runCatching { host.core.pinMix(mixId, on) }
                            .onSuccess { pinned = on }
                            .onFailure { actions.toaster.show(it.userMessage()) }
                    },
                    trailing = {
                        // Item 6: More.
                        var open by remember { mutableStateOf(false) }
                        Box {
                            PageButton(tint, { open = true }) { Icon(Icons.more(), contentDescription = "More") }
                            if (open) {
                                val save = Icons.playlistAdd()
                                val hide = Icons.block()
                                val downloadIcon = if (download == null) Icons.download() else Icons.delete()
                                val infoIcon = Icons.info()
                                val sparkIcon = Icons.spark()
                                val shareIcon = Icons.share()
                                val imageIcon = Icons.download()
                                val editIcon = Icons.edit()
                                val againIcon = Icons.sync()
                                uk.gcartee.encore.app.ui.components.ActionSheet(
                                    onDismiss = { open = false },
                                    header = { SheetHeader(summary.title, summary.subtitle) { Box(Modifier.size(56.dp).clip(uk.gcartee.encore.app.ui.home.shapeFor(mixId))) { MosaicFill(summary.coverSongIds, Modifier.fillMaxSize()) } } },
                                    groups = listOf(
                                        listOfNotNull(
                                            uk.gcartee.encore.app.ui.components.SheetAction("Why these songs", infoIcon) { why = true },
                                            uk.gcartee.encore.app.ui.components.SheetAction("Rename", editIcon) { renaming = true },
                                            if (capsule) null else uk.gcartee.encore.app.ui.components.SheetAction("Regenerate this mix", againIcon) { refreshOneMix(actions, mixId) { version++ } },
                                            uk.gcartee.encore.app.ui.components.SheetAction("Smart shuffle", sparkIcon) { actions.smartShuffle(ids, StartedFrom.MIX, mixId, summary.title) },
                                            if (tv) null else uk.gcartee.encore.app.ui.components.SheetAction("Share", shareIcon) { shareMix() },
                                            if (tv) null else uk.gcartee.encore.app.ui.components.SheetAction("Save cover image", imageIcon) { saveCover(summary.title) },
                                            // A downloaded mix is pinned, so it keeps its songs (CORE-API).
                                            uk.gcartee.encore.app.ui.components.SheetAction(if (download == null) "Download" else "Remove download", downloadIcon) {
                                                if (download == null) {
                                                    actions.download(target, summary.title)
                                                    pinned = true
                                                } else {
                                                    confirmRemove = true
                                                }
                                            },
                                            uk.gcartee.encore.app.ui.components.SheetAction("Save as playlist", save) {
                                                runCatching { host.core.saveMixAsPlaylist(mixId) }
                                                    .onSuccess { actions.toaster.show("Saved as a playlist") }
                                                    .onFailure { actions.toaster.show(it.userMessage()) }
                                            },
                                        ),
                                        listOfNotNull(if (capsule) null else uk.gcartee.encore.app.ui.components.SheetAction("Hide this mix", hide, destructive = true) {
                                            runCatching { host.core.hideMix(mixId) }.onSuccess { onBack(); actions.toaster.show("Hidden from today's mixes") }
                                        }),
                                    ),
                                )
                            }
                        }
                    },
                ) {
                    // Item 1: the mosaic in this mix's own Material shape, as on the Mixes tab.
                    val shape = uk.gcartee.encore.app.ui.home.shapeFor(mixId)
                    Box(Modifier.fillMaxWidth().aspectRatio(1f).holdForCoverMenu(!tv) { coverMenu = true }.clip(shape).background(tint.content.copy(alpha = 0.22f)).padding(MIX_RING_DP.dp).clip(shape)) {
                        MosaicFill(summary.coverSongIds, Modifier.fillMaxSize())
                    }
                }
                DownloadLine(download, tint)
                if (!uk.gcartee.encore.app.ui.components.LocalDownloads.current.online) {
                    // Board 37: offline, a mix plays only what is downloaded.
                    Text("Only downloaded songs", style = LocalEncoreType.current.caption, color = tint.secondary, modifier = Modifier.padding(horizontal = (Grid.base * 2).dp, vertical = 4.dp))
                }
            }
            items(page.songs, key = { it.song.id }) { ms ->
                val notInMix = SwipeAction("Not in this mix", destructive = true, icon = { notIcon }) {
                    runCatching { host.core.notInThisMix(mixId, ms.song.id) }
                        .onSuccess {
                            version++
                            actions.toaster.show("Removed from ${summary.title}")
                        }
                        .onFailure { actions.toaster.show(it.userMessage()) }
                }
                // Item 5: one short reason under the title.
                SongItem(
                    ms.song,
                    playing = ms.song.id == playingSongId,
                    onClick = { actions.play(ids, ids.indexOf(ms.song.id), StartedFrom.MIX, mixId, summary.title) },
                    subtitle = ms.reason?.let(::describe) ?: if (ms.newToYou) "New to you" else ms.song.artist,
                    place = MenuPlace(chosenBy = ChosenBy.APP, extra = listOf(MenuExtra("Not in this mix", destructive = true) { notInMix.perform() })),
                    contentColor = field.text,
                    secondaryColor = field.secondary,
                    rowColor = Color.Transparent,
                    toStart = notInMix,
                )
            }
        }
    }
    if (confirmRemove) {
        uk.gcartee.encore.app.ui.components.ConfirmRemoveDownload(summary.title, onConfirm = { actions.removeDownload(target, summary.title) }, onDismiss = { confirmRemove = false })
    }
}

/** Board 15, item 1: the mix's cover, a 2x2 mosaic of four of its songs' covers. */
@Composable
fun Mosaic(songIds: List<Long>, modifier: Modifier = Modifier, size: Int = COVER_DP) {
    val ids = songIds.take(4)
    if (ids.size == 1) {
        Artwork(ArtworkOf.SONG, ids[0], size.dp, modifier.fillMaxWidth(), cornerRadius = COVER_RADIUS_DP.dp)
        return
    }
    Column(modifier.fillMaxWidth().clip(RoundedCornerShape(COVER_RADIUS_DP.dp))) {
        ids.chunked(2).forEach { row ->
            Row(Modifier.fillMaxWidth()) {
                row.forEach { id -> Artwork(ArtworkOf.SONG, id, (size / 2).dp, Modifier.weight(1f), cornerRadius = 0.dp) }
                if (row.size == 1) Box(Modifier.weight(1f))
            }
        }
    }
}

/** The same mosaic filling any frame (a carousel item), each cell cropped to fit. */
@Composable
fun MosaicFill(songIds: List<Long>, modifier: Modifier = Modifier) {
    val ids = songIds.take(4)
    if (ids.size == 1) {
        Artwork(ArtworkOf.SONG, ids[0], 160.dp, modifier, cornerRadius = 0.dp, fill = true)
        return
    }
    Column(modifier) {
        ids.chunked(2).forEach { row ->
            Row(Modifier.weight(1f).fillMaxWidth()) {
                row.forEach { id -> Artwork(ArtworkOf.SONG, id, 160.dp, Modifier.weight(1f).fillMaxSize(), cornerRadius = 0.dp, fill = true) }
                if (row.size == 1) Box(Modifier.weight(1f))
            }
        }
    }
}

fun madeWhen(utcMs: Long?): String {
    if (utcMs == null || utcMs <= 0) return "Made today"
    val mins = (System.currentTimeMillis() - utcMs) / 60_000
    return when {
        mins < 60 -> "Made just now"
        mins < 24 * 60 -> "Made ${mins / 60} h ago"
        else -> "Made ${mins / (24 * 60)} days ago"
    }
}

@Composable
fun SectionTitle(text: String, colour: Color = MaterialTheme.colorScheme.onSurface) {
    Text(
        text,
        style = LocalEncoreType.current.sectionHeader,
        color = colour,
        modifier = Modifier.padding(start = (Grid.base * 2).dp, end = (Grid.base * 2).dp, top = (Grid.base * 3).dp, bottom = Grid.base.dp).semantics { heading() },
    )
}

private const val COVER_DP = 280
private const val TV_COVER_DP = 104
private const val COVER_RADIUS_DP = 28
private const val BUTTON_DP = 56
private const val ROW_TILE_DP = TILE_ART_DP * 3 / 4
private const val PAGE_BUTTON_DP = 48
// Concentric with a 28 dp pane corner 16 dp away: 28 - 16.
private const val PAGE_BUTTON_RADIUS_DP = 12
private const val PLAY_WEIGHT = 1.3f
private const val ICON_WEIGHT = 0.5f

/**
 * Downloads and offline play are Phase 8 and the core has no download calls yet
 * (CORE-API "Not available yet"), so the button is drawn as the boards show it and says so.
 */
private const val MIX_RING_DP = 8
