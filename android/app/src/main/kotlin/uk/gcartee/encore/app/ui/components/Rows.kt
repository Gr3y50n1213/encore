package uk.gcartee.encore.app.ui.components

import androidx.compose.runtime.remember
import uk.gcartee.encore.app.ui.drag.ALBUMS_REFUSE
import uk.gcartee.encore.app.ui.drag.DropPlace
import uk.gcartee.encore.app.ui.drag.Resolved
import uk.gcartee.encore.app.ui.drag.dropZone
import uk.gcartee.encore.app.ui.onboarding.reduceMotion
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.pointer.isCtrlPressed
import androidx.compose.ui.input.pointer.isShiftPressed
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.semantics.onLongClick
import androidx.compose.foundation.interaction.collectIsHoveredAsState
import uk.gcartee.encore.app.ui.drag.DragPayload
import uk.gcartee.encore.app.ui.drag.LocalDrag
import uk.gcartee.encore.app.ui.drag.dragSource
import uk.gcartee.encore.app.ui.input.onRightClick
import androidx.compose.ui.input.key.type
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.sp
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import uk.gcartee.encore.app.ui.theme.LocalEncoreType
import uk.gcartee.encore.core.AlbumSummary
import uk.gcartee.encore.core.ArtworkOf
import uk.gcartee.encore.core.Song
import uk.gcartee.encore.tokens.EncoreTokens.Grid
import uk.gcartee.encore.tokens.EncoreTokens.TouchTarget

/** 3:42, or 1:02:05 past an hour. */
fun formatDuration(ms: Long): String {
    val s = (ms / 1000).coerceAtLeast(0)
    return if (s >= 3600) "%d:%02d:%02d".format(s / 3600, s / 60 % 60, s % 60) else "%d:%02d".format(s / 60, s % 60)
}

/** "46 min", or "1 hr 12 min". */
fun formatLength(ms: Long): String {
    val min = (ms / 60_000).coerceAtLeast(0)
    return if (min >= 60) "${min / 60} hr ${min % 60} min" else "$min min"
}

/**
 * A song row (board 08, item 5). [leading] is the track number on an album, the cover
 * elsewhere. The playing row shows level bars instead of its number.
 */
@Composable
fun SongRow(
    song: Song,
    playing: Boolean,
    onClick: () -> Unit,
    onLongClick: (() -> Unit)? = null,
    trackNumber: Int? = null,
    showArtwork: Boolean = trackNumber == null,
    subtitle: String? = song.artist,
    contentColor: Color = MaterialTheme.colorScheme.onSurface,
    secondaryColor: Color = MaterialTheme.colorScheme.onSurfaceVariant,
    selection: SongSelection? = null,
    // Board 43: what dragging this row carries, when it isn't just this song (a playlist
    // row, a queue row).
    drag: (() -> DragPayload)? = null,
) {
    val type = LocalEncoreType.current
    val haptics = rememberHaptics()
    // Mock-up 46: while picking, a tap or a long press picks the song instead.
    val picking = selection?.active == true
    val picked = picking && selection?.isPicked(song.id) == true
    // Mock-up 47: picked songs next to each other join into one rounded group (round outer
    // corners, tight inner ones), tinted from the page's own text colour so it suits an
    // album's colours too.
    val pickedTint by androidx.compose.animation.animateColorAsState(
        if (picked) contentColor.copy(alpha = PICKED_TINT) else Color.Transparent,
        tween(PICK_TINT_MS),
        label = "picked",
    )
    val joined = if (picked && selection != null) selection.neighbours(song.id) else (false to false)
    val rowShape = androidx.compose.foundation.shape.RoundedCornerShape(
        topStart = if (joined.first) JOIN_RADIUS_DP.dp else PICKED_RADIUS_DP.dp,
        topEnd = if (joined.first) JOIN_RADIUS_DP.dp else PICKED_RADIUS_DP.dp,
        bottomStart = if (joined.second) JOIN_RADIUS_DP.dp else PICKED_RADIUS_DP.dp,
        bottomEnd = if (joined.second) JOIN_RADIUS_DP.dp else PICKED_RADIUS_DP.dp,
    )
    if (selection != null) {
        androidx.compose.runtime.DisposableEffect(selection, song.id) { onDispose { selection.rows.remove(song.id) } }
    }
    val tv = uk.gcartee.encore.app.ui.tv.LocalTv.current
    // Phase 8 (boards 08, 11, 20): a downloaded song carries a quiet mark; offline, a
    // song that can't play dims and a tap shakes with the reason instead of playing.
    val downloads = LocalDownloads.current
    val playable = downloads.canPlay(song.id)
    val saved = song.id in downloads.saved
    val shake = rememberShake()
    val actions = LocalAppActions.current
    val holdAction: (() -> Unit)? =
        if (picking) ({ selection?.toggle(song); haptics.perform(Haptic.ToggleOn); Unit }) else onLongClick
    // Where rows can be lifted (large windows), the long press is the drag's: letting go
    // without moving still opens the menu (dragSource).
    val lifts = LocalDrag.current?.touchDrags == true
    val keys = LocalWindowInfo.current
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = (TouchTarget.android + Grid.base).dp)
            // Encore TV: a remote's Menu key opens the song's menu, as holding OK does.
            .onKeyEvent { e ->
                if (onLongClick != null && e.key == androidx.compose.ui.input.key.Key.Menu && e.type == androidx.compose.ui.input.key.KeyEventType.KeyUp) {
                    onLongClick()
                    true
                } else {
                    false
                }
            }
            .padding(horizontal = Grid.base.dp)
            .selectableRow(selection, song)
            .clip(rowShape)
            .background(pickedTint)
            .onRightClick(holdAction)
            .dragSource(
                payload = {
                    when {
                        !playable -> null
                        picking && picked && selection != null -> DragPayload.Songs(selection.songs())
                        else -> drag?.invoke() ?: DragPayload.Songs(listOf(song))
                    }
                },
                onHold = holdAction,
            )
            .combinedClickable(
                onClick = {
                    // Board 43, item 2: Ctrl picks or unpicks a row, Shift picks a run.
                    if (selection != null && keys.keyboardModifiers.isCtrlPressed) {
                        if (picking) selection.toggle(song) else selection.start(song)
                    } else if (selection != null && picking && keys.keyboardModifiers.isShiftPressed) {
                        selection.extendTo(song)
                    } else if (picking) {
                        selection?.toggle(song)
                        haptics.perform(Haptic.ToggleOn)
                    } else if (playable) {
                        onClick()
                    } else {
                        haptics.perform(Haptic.Reject)
                        shake.go()
                        actions.toaster.show(downloads.whyNot())
                        // A server may be back: ask it again, so the song undims by itself.
                        if (song.id in downloads.outOfReach) actions.recheckServer(song.sourceId)
                    }
                },
                onLongClick = if (lifts) null else if (picking) holdAction else onLongClick?.let { { haptics.perform(Haptic.LongPress); it() } },
                onLongClickLabel = if (lifts) null else if (picking) "Select" else onLongClick?.let { "More options" },
            )
            .semantics {
                // TalkBack keeps the long-press action where the drag has taken the gesture.
                if (lifts) holdAction?.let { hold -> this.onLongClick(if (picking) "Select" else "More options") { hold(); true } }
                if (picking) stateDescription = if (picked) "Selected" else "Not selected"
                else if (playing) stateDescription = "Playing"
                else if (!playable) stateDescription = if (song.id in downloads.outOfReach) "Server not reachable" else "Not downloaded"
            }
            .graphicsLayer { alpha = if (playable || picking) 1f else OFFLINE_DIM }
            .shaking(shake)
            .padding(horizontal = Grid.base.dp, vertical = Grid.base.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        when {
            picking && selection != null -> SelectMark(
                selection,
                song,
                if (showArtwork) ROW_ART_DP.dp else NUMBER_DP.dp,
                cover = if (showArtwork) ({ Artwork(ArtworkOf.SONG, song.id, ROW_ART_DP.dp, Modifier.size(ROW_ART_DP.dp)) }) else null,
            )
            // The cover is held to its row size; without it, it fills the row width. A tap on
            // it starts picking songs, as in Gmail (not on a TV, where it would be one more stop).
            showArtwork -> Artwork(
                ArtworkOf.SONG,
                song.id,
                ROW_ART_DP.dp,
                Modifier.size(ROW_ART_DP.dp).let { m ->
                    if (selection != null && !tv) {
                        m.clip(androidx.compose.foundation.shape.RoundedCornerShape(12.dp)).clickable(onClickLabel = "Select") {
                            haptics.perform(Haptic.LongPress)
                            selection.start(song)
                        }
                    } else {
                        m
                    }
                },
            )
            else -> Column(Modifier.width(NUMBER_DP.dp), horizontalAlignment = Alignment.Start) {
                if (playing) LevelBars(contentColor) else Text(
                    trackNumber?.toString().orEmpty(),
                    style = type.rowValue,
                    color = secondaryColor,
                    textAlign = TextAlign.Start,
                )
            }
        }
        Spacer(Modifier.width((Grid.base * 2).dp))
        Column(Modifier.weight(1f)) {
            Text(song.title, style = type.songRowTitle, color = contentColor, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (subtitle != null && showArtwork) {
                Text(subtitle, style = type.body, color = secondaryColor, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        // A long title ends in its ellipsis with room to spare, never against the time.
        Spacer(Modifier.width(Grid.base.dp))
        if (showArtwork && playing) {
            LevelBars(contentColor)
            Spacer(Modifier.width(Grid.base.dp))
        }
        if (saved) {
            SavedMark(secondaryColor)
            Spacer(Modifier.width(Grid.base.dp))
        }
        Text(formatDuration(song.durationMs), style = type.rowValue, color = secondaryColor)
    }
}

/** Whether music is playing, for decorations that move only while it does. */
val LocalPlaying = androidx.compose.runtime.compositionLocalOf { true }

/**
 * True for a part of the screen that something else covers completely (the pages under Now
 * Playing or Sleep mode). Endless decorations there stand still: unseen, they still drew every
 * frame, and that made Sleep mode drop frames (measured on the Tab A7 Lite, 24 November 2026).
 */
val LocalCovered = androidx.compose.runtime.compositionLocalOf { false }

/**
 * Three bars that move while a song plays (board 08, item 5) and stand still while it is
 * paused, out of sight or with animations off. Decorative.
 */
@Composable
fun LevelBars(colour: Color, size: Dp = 16.dp) {
    if (LocalPlaying.current && !LocalCovered.current && !reduceMotion()) MovingBars(colour, size) else Bars(colour, size, 0.6f, 1f, 0.75f)
}

@Composable
private fun MovingBars(colour: Color, size: Dp) {
    val t = rememberInfiniteTransition(label = "bars")
    val a by t.animateFloat(0.3f, 1f, infiniteRepeatable(tween(420), RepeatMode.Reverse), label = "a")
    val b by t.animateFloat(1f, 0.4f, infiniteRepeatable(tween(530), RepeatMode.Reverse), label = "b")
    val c by t.animateFloat(0.5f, 0.9f, infiniteRepeatable(tween(370), RepeatMode.Reverse), label = "c")
    Bars(colour, size, a, b, c)
}

@Composable
private fun Bars(colour: Color, size: Dp, a: Float, b: Float, c: Float) {
    Canvas(Modifier.size(size)) {
        val w = this.size.width / 5f
        listOf(a, b, c).forEachIndexed { i, h ->
            val bar = this.size.height * h
            drawRoundRect(
                colour,
                topLeft = Offset(i * 2 * w, this.size.height - bar),
                size = Size(w, bar),
                cornerRadius = CornerRadius(w / 2),
            )
        }
    }
}

/** An album tile in a grid or a row (boards 05 and 06). */
@Composable
fun AlbumTile(album: AlbumSummary, onClick: () -> Unit, onLongClick: (() -> Unit)? = null, modifier: Modifier = Modifier, card: Boolean = false) {
    val type = LocalEncoreType.current
    val haptics = rememberHaptics()
    // Phase 8 (board 06, item 5): the badge, and offline an album with nothing
    // downloaded dims (it still opens, so songs downloaded on their own can play).
    val downloads = LocalDownloads.current
    val download = downloads.album(album.id)
    // An album on this phone (mock-up 49) always plays, so it never dims.
    val dim = !downloads.online && download == null && !album.onDevice
    // Board 05: a tile presses to 0.97 on a spring instead of a flat ripple over it.
    val press = androidx.compose.runtime.remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    val pressed = press.collectIsPressedAsState().value
    val scale = androidx.compose.animation.core.animateFloatAsState(if (pressed) TILE_PRESSED else 1f, androidx.compose.animation.core.spring(dampingRatio = 0.6f, stiffness = androidx.compose.animation.core.Spring.StiffnessMedium), label = "press").value
    // Board 29 "Input": a pointer over a tile shows it, as a ripple would.
    val hovered = press.collectIsHoveredAsState().value
    val lifts = LocalDrag.current?.touchDrags == true
    Column(
        modifier
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
                alpha = if (dim) OFFLINE_DIM else 1f
            }
            .background(
                if (hovered) MaterialTheme.colorScheme.onSurface.copy(alpha = HOVER_TINT) else Color.Transparent,
                androidx.compose.foundation.shape.RoundedCornerShape(TILE_RADIUS_DP.dp),
            )
            .onRightClick(onLongClick)
            // Board 43, item 8: an album takes no drop; it dims and says why.
            .dropZone(remember { Any() }) { _, p ->
                if (p is DragPayload.Album && p.id == album.id) null else Resolved(DropPlace.Refused(ALBUMS_REFUSE))
            }
            .dragSource({ DragPayload.Album(album.id, album.title, album.artist) }, onHold = onLongClick)
            .combinedClickable(
                interactionSource = press,
                // A press scales the tile; on a TV the remote's focus ring shows too.
                indication = tvIndication(),
                onClick = onClick,
                onLongClick = if (lifts) null else onLongClick?.let { { haptics.perform(Haptic.LongPress); it() } },
            )
            .semantics { if (lifts) onLongClick?.let { hold -> this.onLongClick("More options") { hold(); true } } },
    ) {
        if (card) {
            // The Library grid: a tonal card, the cover inset with concentric corners and
            // the words inside it, so each album reads as one object.
            androidx.compose.material3.Surface(
                shape = androidx.compose.foundation.shape.RoundedCornerShape(CARD_RADIUS_DP.dp),
                color = MaterialTheme.colorScheme.surfaceContainerLow,
            ) {
                Column(Modifier.padding(CARD_INSET_DP.dp)) {
                    androidx.compose.foundation.layout.Box {
                        Artwork(ArtworkOf.ALBUM, album.id, TILE_ART_DP.dp, Modifier.fillMaxWidth(), cornerRadius = (CARD_RADIUS_DP - CARD_INSET_DP).dp)
                        DownloadBadge(download, Modifier.align(Alignment.BottomEnd).padding(BADGE_INSET_DP.dp))
                    }
                    Column(Modifier.padding(start = 6.dp, end = 6.dp, top = 10.dp, bottom = 6.dp)) {
                        Text(album.title, style = type.tileTitle.copy(fontSize = 14.sp, lineHeight = 18.sp), color = MaterialTheme.colorScheme.onSurface, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        AlbumArtistLine(album, type.tileSubtitle.copy(fontSize = 13.sp, lineHeight = 17.sp))
                    }
                }
            }
        } else {
            androidx.compose.foundation.layout.Box {
                Artwork(ArtworkOf.ALBUM, album.id, TILE_ART_DP.dp, Modifier.fillMaxWidth(), cornerRadius = TILE_RADIUS_DP.dp)
                DownloadBadge(download, Modifier.align(Alignment.BottomEnd).padding(BADGE_INSET_DP.dp))
            }
            Spacer(Modifier.size(TILE_TEXT_GAP_DP.dp))
            Text(album.title, style = type.tileTitle, color = MaterialTheme.colorScheme.onSurface, maxLines = 1, overflow = TextOverflow.Ellipsis)
            AlbumArtistLine(album, type.tileSubtitle)
        }
    }
}

/**
 * An album's artist, with the phone mark when the album is only on this phone
 * (mock-up 49, screen 4), in the place downloaded albums show theirs.
 */
@Composable
private fun AlbumArtistLine(album: AlbumSummary, style: androidx.compose.ui.text.TextStyle) {
    val color = MaterialTheme.colorScheme.onSurfaceVariant
    Row(verticalAlignment = Alignment.CenterVertically) {
        if (album.onDevice) {
            Icon(Icons.phone(), contentDescription = "On this ${uk.gcartee.encore.app.ui.settings.deviceNoun()}", tint = color, modifier = Modifier.size(PHONE_MARK_DP.dp).padding(end = 3.dp))
        }
        Text(album.artist, style = style, color = color, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

private const val PHONE_MARK_DP = 16

/** A plain list row: artists, playlists, genres. */
@Composable
fun ListRow(title: String, subtitle: String?, onClick: () -> Unit, onLongClick: (() -> Unit)? = null, drag: DragPayload? = null, leading: @Composable (() -> Unit)? = null) {
    val type = LocalEncoreType.current
    val lifts = drag != null && LocalDrag.current?.touchDrags == true
    val zone = remember { Any() }
    // A rounded press highlight inset from the edges, larger type, room to breathe.
    Row(
        Modifier
            .fillMaxWidth()
            .padding(horizontal = Grid.base.dp)
            .clip(androidx.compose.foundation.shape.RoundedCornerShape(LIST_ROW_RADIUS_DP.dp))
            .onRightClick(onLongClick)
            // Board 43, item 8: an album's row takes no drop either.
            .let {
                if (drag !is DragPayload.Album) it else it.dropZone(zone) { _, p ->
                    if (p is DragPayload.Album && p.id == drag.id) null else Resolved(DropPlace.Refused(ALBUMS_REFUSE))
                }
            }
            .let { if (drag == null) it else it.dragSource({ drag }, onHold = onLongClick) }
            .combinedClickable(onClick = onClick, onLongClick = if (lifts) null else onLongClick)
            .semantics { if (lifts) onLongClick?.let { hold -> this.onLongClick("More options") { hold(); true } } }
            .heightIn(min = LIST_ROW_DP.dp)
            .padding(horizontal = Grid.base.dp, vertical = Grid.base.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        leading?.let {
            it()
            Spacer(Modifier.width((Grid.base * 2).dp))
        }
        Column(Modifier.weight(1f)) {
            Text(title, style = type.listRowTitle.copy(fontSize = 16.sp, lineHeight = 22.sp, fontWeight = androidx.compose.ui.text.font.FontWeight.Medium), color = MaterialTheme.colorScheme.onSurface, maxLines = 1, overflow = TextOverflow.Ellipsis)
            subtitle?.let { Text(it, style = type.body.copy(fontSize = 14.sp, lineHeight = 20.sp), color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis) }
        }
    }
}

// Sizes measured from boards 06 and 08 (Android phone).
const val ROW_ART_DP = 48
private const val PICKED_TINT = 0.12f
private const val HOVER_TINT = 0.08f
private const val PICKED_RADIUS_DP = 22
private const val JOIN_RADIUS_DP = 6
private const val PICK_TINT_MS = 180
const val NUMBER_DP = 28
const val TILE_ART_DP = 172
const val TILE_RADIUS_DP = 20
private const val TILE_PRESSED = 0.97f
private const val BADGE_INSET_DP = 8
private const val TILE_TEXT_GAP_DP = 8
private const val CARD_RADIUS_DP = 24
private const val CARD_INSET_DP = 8
private const val LIST_ROW_DP = 72
private const val LIST_ROW_RADIUS_DP = 16
/** List rows' art: 56 dp, 12 dp corners (a circle for artists). */
const val LIST_ART_DP = 56
const val LIST_ART_RADIUS_DP = 12

/** Encore TV: the theme's ripple, which draws the remote's focus ring; none on a phone. */
@Composable
fun tvIndication(): androidx.compose.foundation.Indication? =
    if (uk.gcartee.encore.app.ui.tv.LocalTv.current) androidx.compose.foundation.LocalIndication.current else null
