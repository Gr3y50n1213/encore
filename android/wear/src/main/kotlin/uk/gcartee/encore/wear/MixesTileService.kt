package uk.gcartee.encore.wear

import android.os.SystemClock
import androidx.wear.protolayout.DimensionBuilders.expand
import androidx.wear.protolayout.LayoutElementBuilders
import androidx.wear.protolayout.ResourceBuilders
import androidx.wear.protolayout.TimelineBuilders
import androidx.wear.protolayout.material3.ButtonColors
import androidx.wear.protolayout.material3.ButtonGroupDefaults.DEFAULT_SPACER_BETWEEN_BUTTON_GROUPS
import androidx.wear.protolayout.material3.ColorScheme
import androidx.wear.protolayout.material3.MaterialScope
import androidx.wear.protolayout.material3.Typography
import androidx.wear.protolayout.material3.buttonGroup
import androidx.wear.protolayout.material3.materialScope
import androidx.wear.protolayout.material3.primaryLayout
import androidx.wear.protolayout.material3.text
import androidx.wear.protolayout.material3.textButton
import androidx.wear.protolayout.modifiers.clickable
import androidx.wear.protolayout.modifiers.padding
import androidx.wear.protolayout.types.argb
import androidx.wear.protolayout.types.layoutString
import androidx.wear.tiles.RequestBuilders
import androidx.wear.tiles.TileBuilders
import androidx.wear.tiles.TileService
import com.google.common.util.concurrent.ListenableFuture
import java.util.concurrent.Executor
import java.util.concurrent.TimeUnit
import uk.gcartee.encore.wearlink.TileChip
import uk.gcartee.encore.wearlink.WatchPrivacy
import uk.gcartee.encore.wearlink.WearCommand

/**
 * Mock-up 50, screen 5: the Mixes tile. Up to four chips, the pinned mixes then Liked Songs,
 * and "Tap a mix to play". A tap sends `mix:<id>` (or `liked`) to the phone, which starts
 * it the way its own Quick Settings tile does. On a locked watch it shows no mix names.
 * Laid out with Material 3 Expressive for tiles, so the chips fill small and large screens.
 */
open class MixesTileService : TileService() {

    /** Whether the watch is locked (the debug build's screenshots also draw the locked tile). */
    protected open fun locked(): Boolean = watchLocked(this)

    override fun onTileRequest(requestParams: RequestBuilders.TileRequest): ListenableFuture<TileBuilders.Tile> {
        clicked(requestParams.currentState.lastClickableId)
        WatchStore.load(this)
        val isLocked = locked()
        val chips = WatchStore.mixes.value.chips()
        val name = getString(R.string.app_name)
        val device = requestParams.deviceConfiguration
        val layout = materialScope(
            this,
            device,
            // Encore's own colours, as the app and the phone's widgets wear them.
            allowDynamicTheme = false,
            defaultColorScheme = ColorScheme(
                primary = LILAC.argb,
                onPrimary = INK.argb,
                onSurface = WORDS.argb,
                onSurfaceVariant = HINT.argb,
                onBackground = WORDS.argb,
            ),
        ) {
            val showMixes = WatchPrivacy.showMixes(isLocked) && chips.isNotEmpty()
            val small = device.screenWidthDp < SMALL_DP
            // A small watch, or large text, gives the hint's room to the chips.
            val hint = showMixes && !small && resources.configuration.fontScale <= LARGE_TEXT
            primaryLayout(
                titleSlot = { text(name.layoutString) },
                mainSlot = {
                    when {
                        !WatchPrivacy.showMixes(isLocked) -> message(getString(R.string.tile_locked))
                        chips.isEmpty() -> message(getString(R.string.tile_empty, name))
                        else -> grid(chips, small)
                    }
                },
                bottomSlot = if (hint) {
                    {
                        text(
                            getString(R.string.tile_hint).layoutString,
                            typography = Typography.BODY_SMALL,
                            color = colorScheme.onSurfaceVariant,
                        )
                    }
                } else {
                    null
                },
            )
        }
        val tile = TileBuilders.Tile.Builder()
            .setResourcesVersion(RESOURCES_VERSION)
            .setTileTimeline(TimelineBuilders.Timeline.fromLayoutElement(layout))
            .build()
        return Done(tile)
    }

    override fun onTileResourcesRequest(requestParams: RequestBuilders.ResourcesRequest): ListenableFuture<ResourceBuilders.Resources> =
        Done(ResourceBuilders.Resources.Builder().setVersion(RESOURCES_VERSION).build())

    /** A chip's tap comes back as a tile request with its ID; each tap is sent once. */
    private fun clicked(id: String) {
        if (id.isEmpty()) return
        val at = SystemClock.elapsedRealtime()
        if (id == lastClick && at - lastClickAt < SAME_TAP_MS) return
        lastClick = id
        lastClickAt = at
        val command = WearCommand.parse(id)
        if (command is WearCommand.PlayMix || command == WearCommand.PlayLiked) PhoneLink.send(this, command)
    }

    private fun MaterialScope.message(words: String): LayoutElementBuilders.LayoutElement =
        text(
            words.layoutString,
            typography = Typography.BODY_MEDIUM,
            maxLines = 3,
        )

    /** Two to a row; a row with one chip gives it the whole width. */
    private fun MaterialScope.grid(chips: List<TileChip>, small: Boolean): LayoutElementBuilders.LayoutElement {
        val column = LayoutElementBuilders.Column.Builder()
            .setWidth(expand())
            .setHeight(expand())
        chips.chunked(2).forEachIndexed { row, pair ->
            if (row > 0) column.addContent(DEFAULT_SPACER_BETWEEN_BUTTON_GROUPS)
            column.addContent(
                buttonGroup {
                    pair.forEachIndexed { i, chip -> buttonGroupItem { mixChip(chip, row * 2 + i, small) } }
                },
            )
        }
        return column.build()
    }

    private fun MaterialScope.mixChip(chip: TileChip, index: Int, small: Boolean): LayoutElementBuilders.LayoutElement {
        val (title, colour, ink) = when (chip) {
            is TileChip.Mix -> Triple(
                chip.mix.title.ifBlank { getString(R.string.tile_label) },
                chip.mix.colour.takeIf { it != 0 } ?: FALLBACK[index % FALLBACK.size],
                chip.mix.text.takeIf { it != 0 && chip.mix.colour != 0 } ?: INK_ON_CHIP,
            )
            TileChip.Liked -> Triple(getString(R.string.liked_songs), LILAC, INK_ON_CHIP)
        }
        return textButton(
            onClick = clickable(id = chip.command.wire),
            width = expand(),
            height = expand(),
            shape = shapes.large,
            colors = ButtonColors(containerColor = colour.argb, labelColor = ink.argb),
            contentPadding = padding(CHIP_PADDING_DP),
            labelContent = {
                text(
                    title.layoutString,
                    typography = if (small) Typography.BODY_EXTRA_SMALL else Typography.LABEL_SMALL,
                    // A chip can't grow, so its words keep their size: a name stays readable
                    // in two lines before it is cut short.
                    scalable = false,
                    maxLines = 2,
                )
            },
        )
    }

    /** The tile is built from what is saved already, so its future is done at once. */
    private class Done<T>(private val value: T) : ListenableFuture<T> {
        override fun addListener(listener: Runnable, executor: Executor) = executor.execute(listener)
        override fun cancel(mayInterruptIfRunning: Boolean): Boolean = false
        override fun isCancelled(): Boolean = false
        override fun isDone(): Boolean = true
        override fun get(): T = value
        override fun get(timeout: Long, unit: TimeUnit): T = value
    }

    private companion object {
        const val RESOURCES_VERSION = "1"
        const val SAME_TAP_MS = 2_000L
        const val SMALL_DP = 210
        const val LARGE_TEXT = 1.1f
        const val CHIP_PADDING_DP = 2f
        const val INK = 0xFF2A1A73.toInt()
        const val INK_ON_CHIP = 0xFF1B1530.toInt()
        const val HINT = 0xFFB9B2CF.toInt()
        const val WORDS = 0xFFF1ECFF.toInt()
        const val LILAC = 0xFFE8DDFF.toInt()
        val FALLBACK = intArrayOf(0xFFFFB59C.toInt(), 0xFFA9D7FF.toInt(), 0xFFC8F0A8.toInt(), LILAC)

        @Volatile var lastClick: String? = null
        @Volatile var lastClickAt = 0L
    }
}
